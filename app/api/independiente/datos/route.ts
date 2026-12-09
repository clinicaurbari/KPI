import { NextRequest, NextResponse } from 'next/server';
import { conSesion } from '@/lib/independiente/contexto';
import { backendActivo, responderError } from '@/lib/independiente/http';

export const runtime='nodejs';
export const dynamic='force-dynamic';

/** Carga inicial del comité; todas las consultas usan el rol y sesión del usuario. */
export async function GET(request:NextRequest) {
 if(!backendActivo())return new NextResponse(null,{status:404});
 try {
  const datos=await conSesion(request.headers,async(db,usuarioId)=>{
   const perfil=(await db.query('select id,nombre,email,rol,perfil_id,activo,contrasena_temporal from public.usuarios where id=$1',[usuarioId])).rows[0]||null;
   const objetivos=(await db.query('select v.*,o.responsable_id from public.v_objetivos_metricas v join public.objetivos o on o.id=v.id where v.activo=true order by v.fecha_limite,v.id')).rows;
   const areas=(await db.query('select id,nombre,codigo,color,activa from public.areas order by nombre')).rows;
   const usuarios=(await db.query('select id,nombre,email,perfil_id,activo from public.usuarios order by nombre')).rows;
   const perfiles=(await db.query('select id,nombre,activo,alcance_global from public.perfiles_acceso order by nombre')).rows;
   const permisos=(await db.query('select perfil_id,recurso,accion from public.perfil_permisos')).rows;
   const accesos=(await db.query('select usuario_id,area_id,consultar,registrar from public.usuario_acceso_area where usuario_id=$1',[usuarioId])).rows;
   const apoyos=(await db.query('select objetivo_id,area_id from public.objetivo_areas_apoyo')).rows;
   const tareas=(await db.query('select id,objetivo_id,titulo,responsable_id,fecha_limite,estado from public.tareas_objetivo order by fecha_limite,id')).rows;
   return {perfil,objetivos,areas,usuarios,perfiles,permisos,accesos,apoyos,tareas};
  });
  return NextResponse.json(datos,{headers:{'Cache-Control':'no-store'}});
 } catch(error){return responderError(error);}
}
