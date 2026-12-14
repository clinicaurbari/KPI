// Ejecutar solo con Supabase dedicado en localhost:56321. No borra datos.
const {execFileSync,spawnSync,spawn}=require('node:child_process');
const {randomBytes}=require('node:crypto');
const {createClient}=require('@supabase/supabase-js');
const {chromium}=require('C:/Users/Jonathan/Documents/ChatGPT/KPI comite/supabase-aislado/node_modules/playwright');
const workdir='C:\\Users\\Jonathan\\Documents\\ChatGPT\\KPI comite\\supabase-aislado';
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
const assert=(x,m)=>{if(!x)throw Error(m)};
const sql=s=>{const r=spawnSync('docker',['exec','-i','supabase_db_supabase-aislado','psql','-X','-q','-t','-A','-v','ON_ERROR_STOP=1','-U','postgres','-d','postgres'],{input:s,encoding:'utf8'});if(r.status!==0)throw Error(r.stderr);return r.stdout.trim()};
async function main(){
 const local=JSON.parse(execFileSync('powershell.exe',['-NoProfile','-Command',`npx supabase status --workdir '${workdir}' -o json`],{encoding:'utf8',stdio:['ignore','pipe','ignore']}));
 assert(new URL(local.API_URL).hostname==='127.0.0.1'&&new URL(local.API_URL).port==='56321','Instancia incorrecta');
 const service=createClient(local.API_URL,local.SERVICE_ROLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
 const password=randomBytes(24).toString('base64url');
 const profiles=['Administrador','Presidencia','Secretaría','Jefatura'], users=[];
 for(let i=0;i<profiles.length;i++){
  const email=`ui-${i}-${randomBytes(4).toString('hex')}@test.local`;
  const {data,error}=await service.auth.admin.createUser({email,password,email_confirm:true,user_metadata:{nombre:`Usuario UI ${i}`}});if(error)throw error;
  const id=data.user.id;
  sql(`update public.usuarios set activo=true,perfil_id=(select id from public.perfiles_acceso where nombre='${profiles[i]}') where id='${id}';`);
  users.push({email,id,profile:profiles[i]});
 }
 const inactiveName=`Perfil inactivo ${randomBytes(4).toString('hex')}`;
 const inactiveEmail=`ui-inactivo-${randomBytes(4).toString('hex')}@test.local`;
 const inactiveUser=await service.auth.admin.createUser({email:inactiveEmail,password,email_confirm:true});if(inactiveUser.error)throw inactiveUser.error;
 sql(`insert into public.perfiles_acceso(nombre,activo) values('${inactiveName}',false); insert into public.perfil_permisos select id,'objetivos','consultar' from public.perfiles_acceso where nombre='${inactiveName}'; update public.usuarios set activo=true,perfil_id=(select id from public.perfiles_acceso where nombre='${inactiveName}') where id='${inactiveUser.data.user.id}';`);
 users.push({email:inactiveEmail,id:inactiveUser.data.user.id,profile:inactiveName,inactive:true});
 sql(`insert into public.usuario_acceso_area(usuario_id,area_id,consultar,registrar) select '${users[3].id}',id,true,true from public.areas where codigo='TES';`);
 const president=createClient(local.API_URL,local.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
 const login=await president.auth.signInWithPassword({email:users[1].email,password});if(login.error)throw login.error;
 const areas=await president.from('areas').select('id,codigo');if(areas.error)throw areas.error;
 const tes=areas.data.find(a=>a.codigo==='TES').id,liq=areas.data.find(a=>a.codigo==='LIQ').id;
 const goals=await president.from('objetivos').insert([{titulo:'UI objetivo Tes',descripcion:'Prueba',area_principal_id:tes,fecha_inicio:'2026-01-01',fecha_limite:'2030-01-01',creado_por:users[1].id},{titulo:'UI objetivo Liq',descripcion:'Prueba',area_principal_id:liq,fecha_inicio:'2026-01-01',fecha_limite:'2030-01-01',creado_por:users[1].id}]);if(goals.error)throw goals.error;
 const env={...process.env,NEXT_PUBLIC_SUPABASE_URL:local.API_URL,NEXT_PUBLIC_SUPABASE_ANON_KEY:local.ANON_KEY};
 const server=spawn('cmd.exe',['/d','/s','/c','npx next dev -p 3109'],{env,stdio:'ignore',windowsHide:true});
 let browser;
 try{
  let ready=false;for(let i=0;i<90;i++){try{if((await fetch('http://127.0.0.1:3109')).ok){ready=true;break}}catch{}await sleep(1000)}assert(ready,'Next no inició');
  browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
  for(const u of users){
   const context=await browser.newContext();const page=await context.newPage();
   await page.goto('http://127.0.0.1:3109');await page.locator('input[type=email]').fill(u.email);await page.locator('input[type=password]').fill(password);await page.getByRole('button',{name:'Ingresar al sistema'}).click();
   await page.locator('.sidebar').waitFor({timeout:25000});
   await page.locator('.user-meta small').getByText(u.profile,{exact:true}).waitFor({timeout:25000});
   const admin=await page.getByRole('button',{name:'Áreas y equipo'}).count();
   const dashboard=await page.getByRole('button',{name:'Dashboard ejecutivo'}).count();
   const minutes=await page.getByRole('button',{name:'Actas de comité'}).count();
   assert(admin===(u.profile==='Administrador'?1:0),u.profile+': navegación de administración');
   assert(dashboard===(u.profile==='Administrador'||u.inactive?0:1),u.profile+': navegación de objetivos');
   assert(minutes===(u.profile==='Presidencia'||u.profile==='Secretaría'?1:0),u.profile+': navegación de actas');
   if(u.inactive){
    await page.getByText('Sin acceso asignado').waitFor();
   } else if(u.profile==='Administrador'){
    await page.getByText('Usuarios y acceso por área').waitFor();await page.getByText('Bitácora administrativa').waitFor();
   } else {
    await page.getByRole('button',{name:/Objetivos operativos/}).click();
    await page.getByText('UI objetivo Tes').first().waitFor();
    assert(((await page.getByText('UI objetivo Liq').count())>0)===(u.profile!=='Jefatura'),u.profile+': aislamiento de área');
    assert((await page.getByRole('button',{name:'Crear objetivo'}).count())===(u.profile==='Presidencia'?1:0),u.profile+': crear objetivo');
   }
   console.log('OK interfaz:',u.profile);await context.close();
  }
  const adminContext=await browser.newContext(), chiefContext=await browser.newContext();
  const adminPage=await adminContext.newPage(), chiefPage=await chiefContext.newPage();
  async function signIn(page,user){await page.goto('http://127.0.0.1:3109');await page.locator('input[type=email]').fill(user.email);await page.locator('input[type=password]').fill(password);await page.getByRole('button',{name:'Ingresar al sistema'}).click();await page.locator('.user-meta small').getByText(user.profile,{exact:true}).waitFor({timeout:25000});}
  await signIn(adminPage,users[0]);await signIn(chiefPage,users[3]);
  await chiefPage.getByRole('button',{name:/Objetivos operativos/}).click();
  await chiefPage.getByRole('button',{name:'Actualizar'}).first().click();
  const dialog=chiefPage.getByRole('dialog',{name:'Registrar avance'});await dialog.waitFor();
  const profileSection=adminPage.locator('section').filter({has:adminPage.getByRole('heading',{name:'Perfiles y permisos'})});
  await profileSection.locator('select').first().selectOption({label:'Jefatura'});
  const permission=profileSection.getByLabel('Registrar avances');await permission.click();
  await adminPage.waitForFunction(()=>{const box=document.querySelector('input[aria-label="Registrar avances"]');return box&&!box.checked},{timeout:20000});
  await dialog.waitFor({state:'hidden',timeout:20000});
  assert(await chiefPage.getByRole('button',{name:'Actualizar'}).count()===0,'La sesión conserva botones de registro');
  const chief=createClient(local.API_URL,local.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
  const chiefLogin=await chief.auth.signInWithPassword({email:users[3].email,password});if(chiefLogin.error)throw chiefLogin.error;
  const objective=await chief.from('objetivos').select('id').eq('area_principal_id',tes).limit(1).single();if(objective.error)throw objective.error;
  const denied=await chief.rpc('registrar_avance',{p_objetivo:objective.data.id,p_porcentaje:10,p_horas:0,p_comentario:''});assert(!!denied.error,'Backend aceptó un permiso retirado');
  await permission.click();await adminPage.waitForFunction(()=>document.querySelector('input[aria-label="Registrar avances"]')?.checked,{timeout:20000});await chiefPage.getByRole('button',{name:'Actualizar'}).first().waitFor({timeout:20000});
  const userSection=adminPage.locator('section').filter({has:adminPage.getByRole('heading',{name:'Usuarios y acceso por área'})});
  await userSection.locator('select').first().selectOption(users[3].id);
  await chiefPage.getByRole('button',{name:'Actualizar'}).first().click();await dialog.waitFor();
  const areaPermission=userSection.getByLabel('Registrar Tesorería');await areaPermission.click();
  await adminPage.waitForFunction(()=>{const box=document.querySelector('input[aria-label="Registrar Tesorería"]');return box&&!box.checked},{timeout:20000});
  await dialog.waitFor({state:'hidden',timeout:20000});assert(await chiefPage.getByRole('button',{name:'Actualizar'}).count()===0,'La sesión conserva registro tras retirar acceso de área');
  await areaPermission.click();await adminPage.waitForFunction(()=>document.querySelector('input[aria-label="Registrar Tesorería"]')?.checked,{timeout:20000});
  await chiefPage.getByRole('button',{name:'Actualizar'}).first().waitFor({timeout:20000});
  console.log('OK dos sesiones: retirada y devolución de permiso, cierre de diálogo y rechazo en backend');
  await adminContext.close();await chiefContext.close();
 }finally{if(browser)await browser.close();spawnSync('taskkill',['/PID',String(server.pid),'/T','/F'],{stdio:'ignore'});}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
