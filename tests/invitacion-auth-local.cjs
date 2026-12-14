// Prueba de integración: exclusivamente en la instancia Supabase local dedicada.
// Obtiene las credenciales efímeras por la CLI en memoria y no las imprime.
const { execFileSync, spawnSync, spawn } = require('node:child_process');
const { randomBytes } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { createClient } = require('@supabase/supabase-js');
const workdir = 'C:\\Users\\Jonathan\\Documents\\ChatGPT\\KPI comite\\supabase-aislado';
const container = 'supabase_db_supabase-aislado';
const pause = ms => new Promise(r => setTimeout(r, ms));
function assert(value, message) { if (!value) throw Error(message); }
function sql(source) {
 const result = spawnSync('docker', ['exec','-i',container,'psql','-X','-q','-t','-A','-v','ON_ERROR_STOP=1','-U','postgres','-d','postgres'], {input:source,encoding:'utf8'});
 if (result.status !== 0) throw Error(`SQL local: ${result.stderr}`);
 return result.stdout.trim();
}
function status() {
 const output = execFileSync('powershell.exe',['-NoProfile','-Command',`npx supabase status --workdir '${workdir}' -o json`],{encoding:'utf8',stdio:['ignore','pipe','ignore']});
 return JSON.parse(output);
}
async function main() {
 const local = status();
 assert(new URL(local.API_URL).hostname === '127.0.0.1' && new URL(local.API_URL).port === '56321', 'Se requiere la instancia local dedicada');
 const admin = createClient(local.API_URL,local.SERVICE_ROLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
 const password = randomBytes(24).toString('base64url');
 const adminEmail=`admin-kpi-${randomBytes(5).toString('hex')}@test.local`;
 const {data:created,error:createError} = await admin.auth.admin.createUser({email:adminEmail,password,email_confirm:true});
 if(createError) throw createError;
 const id=created.user.id;
 if(sql("select to_regclass('public.perfiles_acceso') is not null") === 't'){
  sql(`update public.usuarios set activo=true,perfil_id=(select id from public.perfiles_acceso where nombre='Administrador') where id='${id}';`);
 } else {
  const draft=readFileSync('supabase/drafts/20261208_rbac_integral_WIP.sql','utf8');
  sql(`select set_config('app.admin_inicial','${id}',false);\n${draft}`);
 }
 const caller=createClient(local.API_URL,local.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
 const login=await caller.auth.signInWithPassword({email:adminEmail,password});
 if(login.error) throw login.error;
 const token=login.data.session.access_token;
 const jefe=sql("select id from public.perfiles_acceso where nombre='Jefatura'");
 const area=sql("select id from public.areas where codigo='TES'");
 const env={...process.env,SUPABASE_URL:local.API_URL,SUPABASE_ANON_KEY:local.ANON_KEY,SUPABASE_SERVICE_ROLE_KEY:local.SERVICE_ROLE_KEY,INVITE_REDIRECT_URL:'http://127.0.0.1:3000/recuperar'};
 const proc=spawn('cmd.exe',['/d','/s','/c','npx --yes deno run --no-lock --allow-net --allow-env supabase/functions/admin-invite-user/index.ts'],{env,stdio:'ignore',windowsHide:true});
 try {
  let ready=false;
  for(let i=0;i<40;i++){try {await fetch('http://127.0.0.1:8000',{method:'OPTIONS'});ready=true;break;}catch{await pause(500);}}
  assert(ready,'Deno no inició');
  const send=(authorization,body)=>fetch('http://127.0.0.1:8000',{method:'POST',headers:{'content-type':'application/json',...(authorization?{authorization}: {})},body:JSON.stringify(body)});
  const request={nombre:'Jefatura Prueba',email:`invitado-kpi-${randomBytes(5).toString('hex')}@test.local`,perfilId:jefe,accesos:[{area_id:area,consultar:true,registrar:true}]};
  let response=await send(null,request); assert(response.status===401,'La solicitud sin sesión no fue rechazada');
  response=await send(`Bearer ${token}`,request); const body=await response.json();
  assert(response.ok && body.ok===true && body.userId,'La invitación real falló: '+JSON.stringify(body));
  const actual=sql(`select (u.activo and p.nombre='Jefatura' and a.consultar and a.registrar)::text from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id join public.usuario_acceso_area a on a.usuario_id=u.id where u.id='${body.userId}' and a.area_id='${area}'`);
  assert(actual==='true','No se configuraron perfil y área');
  const invited=await admin.auth.admin.getUserById(body.userId); assert(!invited.error && invited.data.user.invited_at,'Auth no registró la invitación');
  response=await send(`Bearer ${token}`,request); assert(response.status===409,'El correo duplicado no fue rechazado');
  console.log('OK: Auth real local, invitación, permisos, área, sesión ausente y correo duplicado');
 } finally { spawnSync('taskkill',['/PID',String(proc.pid),'/T','/F'],{stdio:'ignore'}); }
}
main().catch(error=>{console.error(error.message);process.exitCode=1;});
