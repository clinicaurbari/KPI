// Solo Supabase local; no envía correos reales ni muestra credenciales.
const {execFileSync}=require('node:child_process');
const {randomBytes}=require('node:crypto');
const {createClient}=require('@supabase/supabase-js');
const root='C:\\Users\\Jonathan\\Documents\\ChatGPT\\KPI comite\\supabase-sin-correo';
async function main(){
 const s=JSON.parse(execFileSync('powershell.exe',['-NoProfile','-Command',`npx supabase status --workdir '${root}' -o json`],{encoding:'utf8',stdio:['ignore','pipe','ignore']}));
 const url=new URL(s.API_URL);if(url.hostname!=='127.0.0.1'||url.port!=='57321')throw Error('Instancia no aislada');
 const options={auth:{persistSession:false,autoRefreshToken:false}};
 const admin=createClient(s.API_URL,s.SERVICE_ROLE_KEY,options),user=createClient(s.API_URL,s.ANON_KEY,options);
 const email=`no-mail-${randomBytes(5).toString('hex')}@test.local`,password=randomBytes(20).toString('base64url');
 const created=await admin.auth.admin.createUser({email,password,email_confirm:true});if(created.error)throw Error('Falló alta administrativa');
 const login=await user.auth.signInWithPassword({email,password});if(login.error)throw Error('Falló ingreso por contraseña');
 const recovery=await user.auth.resetPasswordForEmail(email);if(!recovery.error)throw Error('Recuperación por correo no fue bloqueada');
 const invite=await admin.auth.admin.inviteUserByEmail(`inv-${randomBytes(5).toString('hex')}@test.local`);if(!invite.error)throw Error('Invitación por correo no fue bloqueada');
 const updated=await admin.auth.admin.updateUserById(created.data.user.id,{password:randomBytes(20).toString('base64url')});if(updated.error)throw Error('Falló restablecimiento administrativo');
 const mail=await (await fetch('http://127.0.0.1:57324/api/v1/messages')).json();if(mail.total!==0)throw Error('Se generó un correo inesperado');
 console.log('OK: sin correos de Auth; alta, acceso y restablecimiento administrativos funcionan');
}
main().catch(error=>{console.error(error.message);process.exitCode=1});
