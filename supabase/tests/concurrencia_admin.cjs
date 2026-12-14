// Solo para una base ficticia dedicada y ya migrada; no elimina recursos.
const { spawn, spawnSync } = require('node:child_process');
const [container, database] = process.argv.slice(2);
if (!container || !database) throw Error('Indique contenedor y base de pruebas');
const args = ['exec','-i',container,'psql','-X','-q','-t','-A','-v','ON_ERROR_STOP=1','-U','postgres','-d',database];
function run(sql) {
  const r = spawnSync('docker', args, { input: sql, encoding: 'utf8' });
  if (r.status !== 0) throw Error(r.stderr);
  return r.stdout.trim();
}
function transaction(sql) {
  return new Promise(resolve => {
    const p = spawn('docker', args); let stderr = '';
    p.stderr.on('data', d => stderr += d); p.on('close', code => resolve({code,stderr}));
    p.stdin.end(sql);
  });
}
(async () => {
  run("insert into auth.users(id,email) values ('00000000-0000-0000-0000-000000000005','admin2@test.local'); update public.usuarios set activo=true,perfil_id=(select id from public.perfiles_acceso where nombre='Administrador') where id='00000000-0000-0000-0000-000000000005';");
  const first = transaction("begin; update public.usuarios set activo=false where id='00000000-0000-0000-0000-000000000001'; select pg_sleep(3); commit;");
  await new Promise(r => setTimeout(r, 1000));
  const second = transaction("begin; update public.usuarios set activo=false where id='00000000-0000-0000-0000-000000000005'; commit;");
  const [a,b] = await Promise.all([first,second]);
  const remaining = run("select count(*) from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id where u.activo and p.activo and p.es_administrador;");
  console.log({primera:a,segunda:b,administradores:remaining});
  if (a.code !== 0 || b.code === 0 || remaining !== '1') throw Error('No se conservó un administrador operativo');
})().catch(e => { console.error(e); process.exitCode = 1; });
