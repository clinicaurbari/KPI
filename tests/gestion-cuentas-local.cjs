// Solo Auth y base locales. Contraseñas y tokens ficticios permanecen en memoria.
const {execFileSync,spawnSync,spawn}=require('node:child_process');
const {randomBytes}=require('node:crypto');
const {createClient}=require('@supabase/supabase-js');
const root='C:\\Users\\Jonathan\\Documents\\ChatGPT\\KPI comite\\supabase-aislado';
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
function assert(v,m){if(!v)throw Error(m)}
function sql(input){const r=spawnSync('docker',['exec','-i','supabase_db_supabase-aislado','psql','-X','-q','-t','-A','-v','ON_ERROR_STOP=1','-U','postgres','-d','postgres'],{input,encoding:'utf8'});if(r.status!==0)throw Error(r.stderr);return r.stdout.trim()}
async function main(){
 const local=JSON.parse(execFileSync('powershell.exe',['-NoProfile','-Command',`npx supabase status --workdir '${root}' -o json`],{encoding:'utf8',stdio:['ignore','pipe','ignore']}));
 assert(new URL(local.API_URL).hostname==='127.0.0.1'&&new URL(local.API_URL).port==='56321','Instancia no aislada');
 const mailBefore=(await (await fetch('http://127.0.0.1:56324/api/v1/messages')).json()).total;
 const options={auth:{persistSession:false,autoRefreshToken:false}},admin=createClient(local.API_URL,local.SERVICE_ROLE_KEY,options);
 const adminEmail=`admin-prueba-${randomBytes(5).toString('hex')}@test.local`,adminPassword=randomBytes(20).toString('base64url');
 const createdAdmin=await admin.auth.admin.createUser({email:adminEmail,password:adminPassword,email_confirm:true});if(createdAdmin.error)throw createdAdmin.error;
 sql(`update public.usuarios set activo=true,perfil_id=(select id from public.perfiles_acceso where nombre='Administrador') where id='${createdAdmin.data.user.id}'`);
 const caller=createClient(local.API_URL,local.ANON_KEY,options),login=await caller.auth.signInWithPassword({email:adminEmail,password:adminPassword});if(login.error)throw login.error;
 const token=login.data.session.access_token,profile=sql("select id from public.perfiles_acceso where nombre='Jefatura'"),area=sql("select id from public.areas where codigo='TES'");
 const env={...process.env,SUPABASE_URL:local.API_URL,SUPABASE_ANON_KEY:local.ANON_KEY,SUPABASE_SERVICE_ROLE_KEY:local.SERVICE_ROLE_KEY};
 const server=spawn('cmd.exe',['/d','/s','/c','npx --yes deno run --no-lock --allow-net --allow-env supabase/functions/admin-gestionar-usuario/index.ts'],{env,stdio:'ignore',windowsHide:true});
 try{
  let ready=false;for(let i=0;i<40;i++){try{const r=await fetch('http://127.0.0.1:8000',{method:'OPTIONS'});if(r.ok){ready=true;break}}catch{}await sleep(500)}assert(ready,'Deno no inició');
  const send=(authorization,body)=>fetch('http://127.0.0.1:8000',{method:'POST',headers:{'content-type':'application/json',...(authorization?{authorization}:{})},body:JSON.stringify(body)});
  const email=`usuario-prueba-${randomBytes(5).toString('hex')}@test.local`,password=randomBytes(20).toString('base64url');
  const request={accion:'crear',nombre:'Usuario de ensayo',email,password,perfilId:profile,accesos:[{area_id:area,consultar:true,registrar:true}]};
  assert((await send(null,request)).status===401,'Una solicitud sin sesión fue aceptada');
  let response=await send(`Bearer ${token}`,request),body=await response.json();assert(response.ok&&body.ok,'No se pudo crear la cuenta: '+body.error);
  const result=await admin.from('usuarios').select('id,activo,contrasena_temporal,perfil_id').eq('email',email).single();if(result.error)throw result.error;
  assert(result.data.activo&&result.data.contrasena_temporal&&result.data.perfil_id===profile,'Estado inicial incorrecto');
  assert(sql(`select (consultar and registrar)::text from public.usuario_acceso_area where usuario_id='${result.data.id}' and area_id='${area}'`)==='true','Acceso por área incorrecto');
  const target=createClient(local.API_URL,local.ANON_KEY,options),targetLogin=await target.auth.signInWithPassword({email,password});if(targetLogin.error)throw targetLogin.error;
  const oldToken=targetLogin.data.session.access_token;
  const forbidden=await send(`Bearer ${oldToken}`,request);assert(forbidden.status===403,'Un usuario sin permiso pudo crear cuentas');
  const secondPassword=randomBytes(20).toString('base64url');
  response=await send(`Bearer ${token}`,{accion:'restablecer',usuarioId:result.data.id,password:secondPassword});body=await response.json();assert(response.ok&&body.ok,'No se pudo restablecer la contraseña: '+body.error);
  const oldClient=createClient(local.API_URL,local.ANON_KEY,{...options,global:{headers:{Authorization:`Bearer ${oldToken}`}}});
  const oldAccess=await oldClient.rpc('tiene_permiso',{p_recurso:'objetivos',p_accion:'consultar'});assert(!oldAccess.error&&oldAccess.data===false,'La sesión anterior sigue autorizada');
  const previousPasswordClient=createClient(local.API_URL,local.ANON_KEY,options),previousLogin=await previousPasswordClient.auth.signInWithPassword({email,password});assert(!!previousLogin.error,'La contraseña anterior sigue permitiendo el ingreso');
  const second=createClient(local.API_URL,local.ANON_KEY,options),secondLogin=await second.auth.signInWithPassword({email,password:secondPassword});if(secondLogin.error)throw secondLogin.error;
  const finalPassword=randomBytes(20).toString('base64url'),changed=await second.auth.updateUser({password:finalPassword});if(changed.error)throw changed.error;
  const marked=await second.rpc('marcar_contrasena_actualizada');if(marked.error)throw marked.error;
  assert(sql(`select (not contrasena_temporal)::text from public.usuarios where id='${result.data.id}'`)==='true','El aviso no se retiró tras cambiar la contraseña');
  assert(Number(sql(`select count(*) from public.auditoria_administrativa where entidad='usuarios' and entidad_id='${result.data.id}' and accion in ('CREAR_CUENTA','RESTABLECIMIENTO_SOLICITADO')`))===2,'Falta auditoría de creación o restablecimiento');
  assert(Number(sql(`select count(*) from public.auditoria_administrativa where entidad='usuarios' and entidad_id='${result.data.id}' and accion='RESTABLECIMIENTO_COMPLETADO'`))===1,'Falta el resultado del restablecimiento');
  const mailAfter=(await (await fetch('http://127.0.0.1:56324/api/v1/messages')).json()).total;
  assert(mailAfter===mailBefore,'La operación generó un correo inesperado');
  console.log('OK: creación sin correo, permisos, contraseña temporal, rechazo de sesión antigua y auditoría');
 }finally{spawnSync('taskkill',['/PID',String(server.pid),'/T','/F'],{stdio:'ignore'});}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
