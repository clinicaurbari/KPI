// Prueba de navegador con Auth local; nunca imprime credenciales ficticias.
const {execFileSync,spawnSync,spawn}=require('node:child_process');
const {randomBytes}=require('node:crypto');
const {createClient}=require('@supabase/supabase-js');
const {chromium}=require('C:/Users/Jonathan/Documents/ChatGPT/KPI comite/supabase-aislado/node_modules/playwright');
const root='C:\\Users\\Jonathan\\Documents\\ChatGPT\\KPI comite\\supabase-aislado',sleep=ms=>new Promise(r=>setTimeout(r,ms));
let stage='inicio';
function assert(v,m){if(!v)throw Error(m)}
function sql(input){const r=spawnSync('docker',['exec','-i','supabase_db_supabase-aislado','psql','-X','-q','-t','-A','-v','ON_ERROR_STOP=1','-U','postgres','-d','postgres'],{input,encoding:'utf8'});if(r.status!==0)throw Error('SQL local');return r.stdout.trim()}
async function main(){
 const local=JSON.parse(execFileSync('powershell.exe',['-NoProfile','-Command',`npx supabase status --workdir '${root}' -o json`],{encoding:'utf8',stdio:['ignore','pipe','ignore']}));
 assert(new URL(local.API_URL).hostname==='127.0.0.1'&&new URL(local.API_URL).port==='56321','Instancia no aislada');
 const opts={auth:{persistSession:false,autoRefreshToken:false}},admin=createClient(local.API_URL,local.SERVICE_ROLE_KEY,opts);
 const adminEmail=`ui-admin-${randomBytes(5).toString('hex')}@test.local`,adminPassword=randomBytes(20).toString('base64url');
 const created=await admin.auth.admin.createUser({email:adminEmail,password:adminPassword,email_confirm:true});if(created.error)throw created.error;
 sql(`update public.usuarios set activo=true,perfil_id=(select id from public.perfiles_acceso where nombre='Administrador') where id='${created.data.user.id}'`);
 const env={...process.env,NEXT_PUBLIC_SUPABASE_URL:local.API_URL,NEXT_PUBLIC_SUPABASE_ANON_KEY:local.ANON_KEY,SUPABASE_URL:local.API_URL,SUPABASE_ANON_KEY:local.ANON_KEY,SUPABASE_SERVICE_ROLE_KEY:local.SERVICE_ROLE_KEY};
 const edge=spawn('cmd.exe',['/d','/s','/c','npx --yes deno run --no-lock --allow-net --allow-env supabase/functions/admin-gestionar-usuario/index.ts'],{env,stdio:'ignore',windowsHide:true});
 const web=spawn('cmd.exe',['/d','/s','/c','npx next dev -p 3109'],{env,stdio:'ignore',windowsHide:true});let browser;
 try{
  stage='arranque';let ready=false;for(let i=0;i<90;i++){try{const [a,b]=await Promise.all([fetch('http://127.0.0.1:3109'),fetch('http://127.0.0.1:8000',{method:'OPTIONS'})]);if(a.ok&&b.ok){ready=true;break}}catch{}await sleep(1000)}assert(ready,'No iniciaron los servicios');
  browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
  const adminContext=await browser.newContext();
  await adminContext.route('**/functions/v1/admin-gestionar-usuario',async route=>{
   const request=route.request(),method=request.method(),body=request.postData();
   const response=await fetch('http://127.0.0.1:8000',{method,headers:request.headers(),...(body?{body}:{})});
   await route.fulfill({status:response.status,headers:{'content-type':'application/json','access-control-allow-origin':'*'},body:await response.text()});
  });
  const a=await adminContext.newPage();
  async function login(page,email,password){await page.goto('http://127.0.0.1:3109');await page.locator('input[type=email]').fill(email);await page.locator('input[type=password]').fill(password);await page.getByRole('button',{name:'Ingresar al sistema'}).click();await page.locator('.sidebar').waitFor({timeout:30000});}
  stage='ingreso administrador';await login(a,adminEmail,adminPassword);await a.getByText('Usuarios y acceso por área').waitFor({timeout:30000});assert((await a.getByRole('button',{name:/Invitar usuario/}).count())===0,'La invitación sigue visible');
  stage='abrir creación';await a.getByRole('button',{name:'Crear usuario',exact:true}).click();
  const form=a.getByRole('dialog',{name:'Crear usuario'}),email=`ui-persona-${randomBytes(5).toString('hex')}@test.local`,initial=randomBytes(20).toString('base64url');
  stage='datos de cuenta';await form.getByLabel('Nombre completo').fill('Cuenta de prueba');await form.getByLabel('Correo electrónico').fill(email);await form.locator('select').first().selectOption({label:'Jefatura'});
  stage='contraseña y área';await form.getByLabel('Contraseña temporal',{exact:true}).fill(initial);await form.getByLabel('Confirmar contraseña temporal').fill(initial);await form.getByLabel('Registrar Tesorería').check();
  stage='guardar cuenta';await form.getByRole('button',{name:'Crear usuario'}).click();await form.getByText('Usuario creado.',{exact:false}).waitFor({timeout:30000});await form.getByRole('button',{name:'Cerrar',exact:true}).last().click();
  const personContext=await browser.newContext(),u=await personContext.newPage();
  stage='aviso opcional';await login(u,email,initial);await u.getByText('Estás usando una contraseña temporal.',{exact:false}).waitFor({timeout:30000});await u.getByRole('button',{name:'Dashboard ejecutivo'}).waitFor();
  stage='cambio voluntario';await u.locator('.notice').getByRole('button',{name:'Cambiar contraseña'}).click();const change=u.getByRole('dialog',{name:'Cambiar contraseña'}),personal=randomBytes(20).toString('base64url');
  await change.getByLabel('Contraseña nueva').fill(personal);await change.getByLabel('Confirmar contraseña').fill(personal);await change.getByRole('button',{name:'Guardar contraseña'}).click();await change.getByText('Contraseña actualizada.').waitFor();await change.getByRole('button',{name:'Cerrar'}).click();await u.getByText('Estás usando una contraseña temporal.',{exact:false}).waitFor({state:'hidden',timeout:30000});
  stage='seleccionar usuario creado';const section=a.locator('section').filter({has:a.getByRole('heading',{name:'Usuarios y acceso por área'})});await section.locator('select').first().selectOption({label:`Cuenta de prueba · ${email}`});await section.getByRole('button',{name:'Restablecer contraseña'}).click();
  stage='asignar contraseña temporal';const reset=a.getByRole('dialog',{name:'Restablecer contraseña'}),temporary=randomBytes(20).toString('base64url');await reset.getByLabel('Contraseña temporal',{exact:true}).fill(temporary);await reset.getByLabel('Confirmar contraseña temporal').fill(temporary);await reset.getByRole('button',{name:'Asignar contraseña'}).click();await reset.getByText('Contraseña temporal asignada.',{exact:false}).waitFor();await reset.getByRole('button',{name:'Cerrar'}).click();
  const freshContext=await browser.newContext(),fresh=await freshContext.newPage();stage='ingreso con contraseña temporal';await login(fresh,email,temporary);await fresh.getByText('Estás usando una contraseña temporal.',{exact:false}).waitFor({timeout:30000});
  console.log('OK: crear usuario, aviso opcional, cambio propio y restablecimiento desde administrador');
 }finally{if(browser)await browser.close();spawnSync('taskkill',['/PID',String(web.pid),'/T','/F'],{stdio:'ignore'});spawnSync('taskkill',['/PID',String(edge.pid),'/T','/F'],{stdio:'ignore'});}
}
main().catch(()=>{console.error('Fallo de la prueba local en: '+stage);process.exitCode=1});
