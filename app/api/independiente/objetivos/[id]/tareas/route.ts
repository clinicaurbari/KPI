import { NextRequest, NextResponse } from 'next/server';
import { conSesion } from '@/lib/independiente/contexto';
import { backendActivo, fechaValida, responderError, uuidValido, verificarOrigen } from '@/lib/independiente/http';

export const runtime='nodejs';
export const dynamic='force-dynamic';
type Contexto={params:Promise<{id:string}>};
export async function GET(request:NextRequest,{params}:Contexto){
 if(!backendActivo())return new NextResponse(null,{status:404});
 const {id}=await params;if(!uuidValido(id))return NextResponse.json({error:'Objetivo inválido.'},{status:400});
 try {const datos=await conSesion(request.headers,async db=>(await db.query('select id,objetivo_id,titulo,descripcion,responsable_id,fecha_limite,estado,causa,plan_accion,evidencia_url from public.tareas_objetivo where objetivo_id=$1 order by fecha_limite,id',[id])).rows);return NextResponse.json({datos},{headers:{'Cache-Control':'no-store'}});}catch(error){return responderError(error);}
}
export async function POST(request:NextRequest,{params}:Contexto){
 if(!backendActivo())return new NextResponse(null,{status:404});
 if(!verificarOrigen(request))return NextResponse.json({error:'Origen no permitido.'},{status:403});
 const {id}=await params;if(!uuidValido(id))return NextResponse.json({error:'Objetivo inválido.'},{status:400});
 let b:Record<string,unknown>;try{const value:unknown=await request.json();if(!value||typeof value!=='object'||Array.isArray(value))throw new Error();b=value as Record<string,unknown>;}catch{return NextResponse.json({error:'Datos inválidos.'},{status:400});}
 const {tarea_id,titulo,descripcion,responsable_id,fecha_limite,estado,causa,plan_accion,evidencia_url}=b;
 const texto=(x:unknown,max:number)=>x===null||x===undefined||(typeof x==='string'&&x.length<=max);
 if((tarea_id!==null&&tarea_id!==undefined&&!uuidValido(tarea_id))||typeof titulo!=='string'||!titulo.trim()||titulo.length>200||!texto(descripcion,10000)||!uuidValido(responsable_id)||!fechaValida(fecha_limite)||!['pendiente','en_proceso','bloqueada','completada'].includes(String(estado))||!texto(causa,10000)||!texto(plan_accion,10000)||!texto(evidencia_url,2000))return NextResponse.json({error:'Revisa los datos de la tarea.'},{status:400});
 try {const result=await conSesion(request.headers,async db=>(await db.query('select public.guardar_tarea($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) as id',[id,tarea_id||null,titulo.trim(),descripcion||'',responsable_id,fecha_limite,estado,causa||null,plan_accion||null,evidencia_url||null])).rows[0]);return NextResponse.json({ok:true,id:result.id});}catch(error){return responderError(error);}
}
