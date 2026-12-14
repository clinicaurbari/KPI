// Solo Supabase local y cuentas ficticias. Los enlaces y claves quedan en memoria.
const {execFileSync,spawn,spawnSync}=require('node:child_process');
const {randomBytes}=require('node:crypto');
const {createClient}=require('@supabase/supabase-js');
const {chromium}=require('C:/Users/Jonathan/Documents/ChatGPT/KPI comite/supabase-aislado/node_modules/playwright');
const workdir='C:\\Users\\Jonathan\\Documents\\ChatGPT\\KPI comite\\supabase-aislado';
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
function assert(value,message){if(!value)throw Error(message)}
async function main(){
 const local=JSON.parse(execFileSync('powershell.exe',['-NoProfile','-Command',`npx supabase status --workdir '${workdir}' -o json`],{encoding:'utf8',stdio:['ignore','pipe','ignore']}));
 assert(new URL(local.API_URL).hostname==='127.0.0.1'&&new URL(local.API_URL).port==='56321','Instancia no aislada');
 const admin=createClient(local.API_URL,local.SERVICE_ROLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
 const email=`recuperacion-${randomBytes(5).toString('hex')}@test.local`;
 const password=randomBytes(24).toString('base64url');
 const created=await admin.auth.admin.createUser({email,email_confirm:true});if(created.error)throw created.error;
 const generated=await admin.auth.admin.generateLink({type:'recovery',email});if(generated.error)throw generated.error;
 // El enlace se consume contra Auth real local. La instancia aislada usa una
 // URL de sitio distinta: se adapta solo el destino local, conservando el fragmento.
 const verification=await fetch(generated.data.properties.action_link,{redirect:'manual'});
 const location=verification.headers.get('location');assert(location,'Auth no devolvió redirección');
 const callback=new URL(location);assert(callback.hash.includes('type=recovery'),'No se generó sesión de recuperación');
 const env={...process.env,NEXT_PUBLIC_SUPABASE_URL:local.API_URL,NEXT_PUBLIC_SUPABASE_ANON_KEY:local.ANON_KEY};
 const server=spawn('cmd.exe',['/d','/s','/c','npx next dev -p 3109'],{env,stdio:'ignore',windowsHide:true});let browser;
 try{
  let ready=false;for(let i=0;i<90;i++){try{if((await fetch('http://127.0.0.1:3109/recuperar')).ok){ready=true;break}}catch{}await sleep(1000)}assert(ready,'Next no inició');
  browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
  const context=await browser.newContext(),requestPage=await context.newPage();
  await requestPage.goto('http://127.0.0.1:3109/recuperar');await requestPage.getByRole('heading',{name:'Recuperar contraseña'}).waitFor();await requestPage.close();
  const page=await context.newPage();
  await page.goto('http://127.0.0.1:3109/recuperar'+callback.hash);
  try{await page.getByRole('heading',{name:'Crear contraseña nueva'}).waitFor({timeout:20000});}catch{throw Error('Pantalla de recuperación: '+(await page.locator('body').innerText()).slice(0,500));}
  await page.getByLabel('Contraseña nueva',{exact:true}).fill(password);
  await page.getByLabel('Confirmar contraseña',{exact:true}).fill(password);
  await page.getByRole('button',{name:'Guardar contraseña'}).click();
  await page.getByRole('heading',{name:'Contraseña actualizada'}).waitFor({timeout:20000});
  assert(new URL(page.url()).hash==='','El fragmento de recuperación no se limpió');
  const user=createClient(local.API_URL,local.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
  const login=await user.auth.signInWithPassword({email,password});assert(!login.error,'La nueva contraseña no permite ingresar');
  const reused=await fetch(generated.data.properties.action_link,{redirect:'manual'});
  assert(!(reused.headers.get('location')||'').includes('access_token='),'El enlace se pudo usar dos veces');
  const inviteEmail=`invitacion-${randomBytes(5).toString('hex')}@test.local`;
  const invite=await admin.auth.admin.generateLink({type:'invite',email:inviteEmail});if(invite.error)throw invite.error;
  const inviteResponse=await fetch(invite.data.properties.action_link,{redirect:'manual'});
  const inviteLocation=inviteResponse.headers.get('location');assert(inviteLocation,'Auth no devolvió redirección de invitación');
  const inviteCallback=new URL(inviteLocation);assert(inviteCallback.hash.includes('type=invite'),'No se generó sesión de invitación');
  const invitedPage=await context.newPage();await invitedPage.goto('http://127.0.0.1:3109/recuperar'+inviteCallback.hash);
  await invitedPage.getByRole('heading',{name:'Crear contraseña nueva'}).waitFor({timeout:20000});
  await invitedPage.getByLabel('Contraseña nueva',{exact:true}).fill(password);await invitedPage.getByLabel('Confirmar contraseña',{exact:true}).fill(password);
  await invitedPage.getByRole('button',{name:'Guardar contraseña'}).click();await invitedPage.getByRole('heading',{name:'Contraseña actualizada'}).waitFor({timeout:20000});
  const invitedClient=createClient(local.API_URL,local.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
  const invitedLogin=await invitedClient.auth.signInWithPassword({email:inviteEmail,password});assert(!invitedLogin.error,'La contraseña de invitación no permite ingresar');
  console.log('OK: recuperación e invitación reales locales, enlace de un solo uso y contraseña nueva');
 }finally{if(browser)await browser.close();spawnSync('taskkill',['/PID',String(server.pid),'/T','/F'],{stdio:'ignore'});}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
