// Solo instancia local aislada. Claves y contraseñas ficticias en memoria.
const {execFileSync,spawnSync}=require('node:child_process');
const {randomBytes}=require('node:crypto');
const {createClient}=require('@supabase/supabase-js');
const workdir='C:\\Users\\Jonathan\\Documents\\ChatGPT\\KPI comite\\supabase-aislado';
function sql(input){const r=spawnSync('docker',['exec','-i','supabase_db_supabase-aislado','psql','-q','-X','-v','ON_ERROR_STOP=1','-U','postgres','-d','postgres'],{input,encoding:'utf8'});if(r.status!==0)throw Error(r.stderr)}
async function main(){
 const local=JSON.parse(execFileSync('powershell.exe',['-NoProfile','-Command',`npx supabase status --workdir '${workdir}' -o json`],{encoding:'utf8',stdio:['ignore','pipe','ignore']}));
 if(new URL(local.API_URL).hostname!=='127.0.0.1'||new URL(local.API_URL).port!=='56321')throw Error('Instancia no aislada');
 const opts={auth:{persistSession:false,autoRefreshToken:false}},admin=createClient(local.API_URL,local.SERVICE_ROLE_KEY,opts);
 const email=`sesion-${randomBytes(6).toString('hex')}@test.local`,password=randomBytes(24).toString('base64url');
 const created=await admin.auth.admin.createUser({email,password,email_confirm:true});if(created.error)throw created.error;
 sql(`update public.usuarios set activo=true,perfil_id=(select id from public.perfiles_acceso where nombre='Administrador') where id='${created.data.user.id}'`);
 const loginClient=createClient(local.API_URL,local.ANON_KEY,opts),login=await loginClient.auth.signInWithPassword({email,password});if(login.error)throw login.error;
 const token=login.data.session.access_token;
 const oldClient=createClient(local.API_URL,local.ANON_KEY,{...opts,global:{headers:{Authorization:`Bearer ${token}`}}});
 const before=await oldClient.rpc('tiene_permiso',{p_recurso:'usuarios',p_accion:'administrar'});if(before.error||before.data!==true)throw Error('Sesión activa rechazada');
 const logout=await loginClient.auth.signOut({scope:'global'});if(logout.error)throw logout.error;
 const after=await oldClient.rpc('tiene_permiso',{p_recurso:'usuarios',p_accion:'administrar'});if(after.error||after.data!==false)throw Error('Token de sesión revocada conserva permisos');
 console.log('OK: Auth real acepta sesión activa y deniega JWT de sesión revocada');
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
