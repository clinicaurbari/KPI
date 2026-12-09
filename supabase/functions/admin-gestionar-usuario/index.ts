import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';

const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...corsHeaders,'Content-Type':'application/json','Cache-Control':'no-store'}});

Deno.serve(async req=>{
 if(req.method==='OPTIONS')return new Response('ok',{headers:corsHeaders});
 if(req.method!=='POST')return json({error:'Método no permitido.'},405);
 const url=Deno.env.get('SUPABASE_URL'),anon=Deno.env.get('SUPABASE_ANON_KEY'),service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
 if(!url||!anon||!service)return json({error:'El servicio de usuarios no está configurado.'},500);
 const caller=createClient(url,anon,{global:{headers:{Authorization:req.headers.get('Authorization')??''}},auth:{persistSession:false,autoRefreshToken:false}});
 const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
 try{
  const {data:{user},error:authError}=await caller.auth.getUser();
  if(authError||!user)return json({error:'Sesión no válida.'},401);
  const permiso=await caller.rpc('tiene_permiso',{p_recurso:'usuarios',p_accion:'administrar'});
  if(permiso.error)return json({error:'No se pudieron verificar los permisos.'},500);
  if(permiso.data!==true)return json({error:'No tienes permiso para administrar usuarios.'},403);
  let body:Record<string,unknown>;
  try{const parsed:unknown=await req.json();if(!parsed||typeof parsed!=='object'||Array.isArray(parsed))throw new Error();body=parsed as Record<string,unknown>;}catch{return json({error:'La solicitud no es válida.'},400);}
  const password=typeof body.password==='string'?body.password:'';
  if(password.length<12||password.length>128)return json({error:'La contraseña debe tener entre 12 y 128 caracteres.'},400);

  if(body.accion==='restablecer'){
   const usuarioId=typeof body.usuarioId==='string'?body.usuarioId:'';
   if(!uuid.test(usuarioId))return json({error:'Selecciona un usuario válido.'},400);
   const {error:prepareError}=await caller.rpc('preparar_restablecimiento',{p_usuario:usuarioId});
   if(prepareError)return json({error:'No se pudo autorizar el restablecimiento.'},403);
   const check=await caller.rpc('tiene_permiso',{p_recurso:'usuarios',p_accion:'administrar'});
   if(check.error||check.data!==true)return json({error:'Ya no tienes permiso para administrar usuarios.'},403);
   const {error:updateError}=await admin.auth.admin.updateUserById(usuarioId,{password});
   let auditFailed=false;
   try{const audit=await admin.rpc('registrar_resultado_restablecimiento',{p_actor:user.id,p_usuario:usuarioId,p_exito:!updateError});auditFailed=!!audit.error;}catch{auditFailed=true;}
   if(updateError)return json({error:'No se pudo cambiar la contraseña. Revisa el usuario e inténtalo de nuevo.'},400);
   return json({ok:true,message:auditFailed?'Contraseña asignada; revisa el registro de auditoría.':'Contraseña temporal asignada.'});
  }
  if(body.accion!=='crear')return json({error:'Acción no válida.'},400);
  const nombre=typeof body.nombre==='string'?body.nombre.trim():'';
  const email=typeof body.email==='string'?body.email.trim().toLowerCase():'';
  const perfilId=typeof body.perfilId==='string'?body.perfilId:'';
  if(!nombre||nombre.length>200||!email||email.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))return json({error:'Nombre y correo válido son obligatorios.'},400);
  if(!uuid.test(perfilId)||!Array.isArray(body.accesos))return json({error:'Selecciona un perfil y proporciona los accesos por área.'},400);
  const accesos:{area_id:string;consultar:boolean;registrar:boolean}[]=[],seen=new Set<string>();
  for(const item of body.accesos){
   if(!item||typeof item!=='object'||Array.isArray(item))return json({error:'Los accesos por área no son válidos.'},400);
   const row=item as Record<string,unknown>;
   if(typeof row.area_id!=='string'||!uuid.test(row.area_id)||typeof row.consultar!=='boolean'||typeof row.registrar!=='boolean'||(row.registrar&&!row.consultar)||seen.has(row.area_id.toLowerCase()))return json({error:'Los accesos deben ser únicos y el registro requiere consulta.'},400);
   seen.add(row.area_id.toLowerCase());accesos.push({area_id:row.area_id,consultar:row.consultar,registrar:row.registrar});
  }
  if(accesos.length>1000)return json({error:'Demasiadas áreas seleccionadas.'},400);
  const [{data:perfil,error:perfilError},{data:existente,error:existenciaError}]=await Promise.all([
   admin.from('perfiles_acceso').select('id').eq('id',perfilId).eq('activo',true).maybeSingle(),
   admin.from('usuarios').select('id').eq('email',email).maybeSingle(),
  ]);
  if(perfilError||existenciaError)return json({error:'No se pudo comprobar el perfil o el correo.'},500);
  if(!perfil)return json({error:'El perfil seleccionado no existe o está inactivo.'},400);
  if(existente)return json({error:'Ya existe un usuario con ese correo.'},409);
  if(accesos.length){
   const {data:areas,error:areaError}=await admin.from('areas').select('id').in('id',accesos.map(a=>a.area_id)).eq('activa',true);
   if(areaError)return json({error:'No se pudieron comprobar las áreas.'},500);
   if((areas?.length??0)!==accesos.length)return json({error:'Una o más áreas no existen o están inactivas.'},400);
  }
  const {data:created,error:createError}=await admin.auth.admin.createUser({email,password,email_confirm:true,user_metadata:{nombre}});
  if(createError||!created.user)return json({error:'No se pudo crear la cuenta. Comprueba que el correo no esté registrado.'},400);
  try{
   const configured=await caller.rpc('configurar_usuario_creado',{p_usuario:created.user.id,p_perfil:perfilId,p_accesos:accesos});
   if(configured.error)throw configured.error;
  }catch{return json({ok:false,usuarioCreado:true,error:'La cuenta fue creada, pero quedó inactiva porque no se completó su configuración. Revisa Administración.'},500);}
  return json({ok:true,message:'Usuario creado. Entrega la contraseña temporal por un medio seguro.'});
 }catch{return json({error:'No se pudo completar la operación.'},500);}
});
