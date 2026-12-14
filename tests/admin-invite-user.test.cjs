/* Pruebas aisladas del controlador; no sustituyen pruebas con Deno y Supabase. */
const ts = require('typescript');
const fs = require('fs');
const vm = require('vm');
const assert = require('assert/strict');
const path = require('path');
const source = fs.readFileSync(path.join(__dirname, '../supabase/functions/admin-invite-user/index.ts'), 'utf8').replace(/^import .*;\r?\n/gm, '');
const compiled = ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  reportDiagnostics: true,
});
assert.equal((compiled.diagnostics || []).filter(d => d.category === ts.DiagnosticCategory.Error).length, 0);
let handler;
let scenario = {};
let calls = [];
const query = (table) => ({
  select() { return this; }, eq() { return this; }, in() { return this; },
  async maybeSingle() {
    if (table === 'perfiles_acceso') return { data: scenario.inactiveProfile ? null : { id: 'perfil' }, error: null };
    return { data: scenario.existingUser ? { id: 'existing' } : null, error: null };
  },
  then(resolve) { resolve({ data: scenario.inactiveArea ? [] : [{ id: 'area' }], error: null }); },
});
const caller = {
  auth: { getUser: async () => ({ data: { user: scenario.anon ? null : { id: 'caller' } }, error: scenario.anon ? new Error() : null }) },
  rpc: async (name, args) => {
    calls.push([name, args]);
    if (name === 'configurar_usuario_invitado' && scenario.throwConfig) throw new Error('network');
    return name === 'tiene_permiso' ? { data: !scenario.forbidden, error: null } : { error: scenario.failConfig ? { message: 'failure' } : null };
  },
};
const admin = {
  from: query,
  auth: { admin: { inviteUserByEmail: async (_, options) => { calls.push(['invite', options]); return { data: { user: { id: 'invited' } }, error: null }; } } },
};
const context = {
  Request, Response, JSON, Set, console, corsHeaders: {},
  createClient: (_, key) => key === 'anon' ? caller : admin,
  Deno: { env: { get: k => ({ SUPABASE_URL: 'url', SUPABASE_ANON_KEY: 'anon', SUPABASE_SERVICE_ROLE_KEY: 'service', INVITE_REDIRECT_URL: scenario.noRedirect ? undefined : 'https://example.test/recuperar' })[k] }, serve: fn => { handler = fn; } },
  exports: {},
};
vm.runInNewContext(compiled.outputText, context);
const send = body => handler(new Request('http://localhost/', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }));
const id = '12345678-1234-1234-1234-123456789abc';
const body = { nombre: 'Usuario', email: 'usuario@example.com', perfilId: id, accesos: [] };
async function run() {
  scenario = { anon: true }; calls = []; assert.equal((await send(body)).status, 401); assert.equal(calls.length, 0);
  scenario = { forbidden: true }; calls = []; assert.equal((await send(body)).status, 403); assert(!calls.some(c => c[0] === 'invite'));
  scenario = {}; calls = []; assert.equal((await send({ ...body, email: 'correo invalido' })).status, 400);
  assert.equal((await send({ ...body, accesos: [{ area_id: id, consultar: false, registrar: true }] })).status, 400);
  assert.equal((await send({ ...body, accesos: [{ area_id: id, consultar: true, registrar: false }, { area_id: id, consultar: true, registrar: false }] })).status, 400);
  scenario = { inactiveProfile: true }; assert.equal((await send(body)).status, 400);
  scenario = { existingUser: true }; assert.equal((await send(body)).status, 409);
  scenario = { inactiveArea: true }; assert.equal((await send({ ...body, accesos: [{ area_id: id, consultar: true, registrar: true }] })).status, 400);
  scenario = { noRedirect: true }; calls = []; assert.equal((await send(body)).status, 500); assert(!calls.some(c => c[0] === 'invite'));
  scenario = {}; calls = []; let r = await send(body); assert.equal((await r.json()).ok, true);
  assert(calls.some(c => c[0] === 'invite' && c[1].redirectTo === 'https://example.test/recuperar'));
  assert(calls.some(c => c[0] === 'configurar_usuario_invitado' && c[1].p_usuario === 'invited'));
  scenario = { failConfig: true }; r = await send(body); const out = await r.json(); assert.equal(out.ok, false); assert.equal(out.invitacionEnviada, true);
  scenario = { throwConfig: true }; r = await send(body); const transport = await r.json(); assert.equal(transport.ok, false); assert.equal(transport.invitacionEnviada, true);
  console.log('OK: validación, autorización, invitación y manejo de configuración fallida');
}
run().catch(error => { console.error(error); process.exitCode = 1; });


