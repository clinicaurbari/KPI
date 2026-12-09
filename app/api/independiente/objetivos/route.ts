import { NextRequest, NextResponse } from 'next/server';
import { conSesion } from '@/lib/independiente/contexto';
import { backendActivo, fechaValida, responderError, uuidValido, verificarOrigen } from '@/lib/independiente/http';

export const runtime='nodejs';
export const dynamic='force-dynamic';

export async function GET(request:NextRequest) {
 if(!backendActivo())return new NextResponse(null,{status:404});
 try {
  const datos=await conSesion(request.headers,async db=>{
   const result=await db.query('select v.*,o.responsable_id from public.v_objetivos_metricas v join public.objetivos o on o.id=v.id where v.activo=true order by v.fecha_limite, v.id');
   return result.rows;
  });
  return NextResponse.json({datos},{headers:{'Cache-Control':'no-store'}});
 } catch(error){return responderError(error);}
}

export async function POST(request:NextRequest) {
 if(!backendActivo())return new NextResponse(null,{status:404});
 if(!verificarOrigen(request))return NextResponse.json({error:'Origen no permitido.'},{status:403});
 let body:Record<string,unknown>;
 try {const value:unknown=await request.json();if(!value||typeof value!=='object'||Array.isArray(value))throw new Error();body=value as Record<string,unknown>;}catch{return NextResponse.json({error:'Datos inválidos.'},{status:400});}
 const {titulo,descripcion,area_principal_id,responsable_id,prioridad,fecha_inicio,fecha_limite,kpi_meta}=body;
 if(typeof titulo!=='string'||!titulo.trim()||titulo.length>200||typeof descripcion!=='string'||!descripcion.trim()||descripcion.length>10000||!uuidValido(area_principal_id)||!uuidValido(responsable_id)||!['critica','alta','media'].includes(String(prioridad))||!fechaValida(fecha_inicio)||!fechaValida(fecha_limite)||fecha_limite<fecha_inicio||(kpi_meta!==null&&kpi_meta!==undefined&&(typeof kpi_meta!=='string'||kpi_meta.length>2000)))return NextResponse.json({error:'Revisa los datos del objetivo.'},{status:400});
 try {
  await conSesion(request.headers,async(db,usuarioId)=>{await db.query('insert into public.objetivos(titulo,descripcion,area_principal_id,responsable_id,prioridad,fecha_inicio,fecha_limite,kpi_meta,creado_por) values($1,$2,$3,$4,$5,$6,$7,$8,$9)',[titulo.trim(),descripcion.trim(),area_principal_id,responsable_id,prioridad,fecha_inicio,fecha_limite,kpi_meta||null,usuarioId]);});
  return NextResponse.json({ok:true},{status:201});
 } catch(error){return responderError(error);}
}
