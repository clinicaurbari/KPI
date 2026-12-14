import {NextRequest, NextResponse} from 'next/server';
import {conSesion} from '@/lib/independiente/contexto';
import {backendActivo, fechaValida, responderError, uuidValido, verificarOrigen} from '@/lib/independiente/http';

export const runtime='nodejs';
export const dynamic='force-dynamic';
const texto=(x:unknown,max:number)=>typeof x==='string' && x.trim().length>0 && x.length<=max;
const estados=['pendiente','en_proceso','bloqueada','completada'];
const comparaciones=['menor','menor_igual','mayor','mayor_igual','igual'];
const frecuencias=['mensual','trimestral','anual'];
function fechaReal(valor:unknown):valor is string {
 if(!fechaValida(valor))return false;
 const fecha=new Date(`${valor}T00:00:00.000Z`);
 return !Number.isNaN(fecha.getTime()) && fecha.toISOString().slice(0,10)===valor;
}

export async function GET(request:NextRequest) {
 if(!backendActivo() || process.env.NEXT_PUBLIC_PLANIFICACION_KPI!=='si')return new NextResponse(null,{status:404});
 try {
  const data=await conSesion(request.headers,async db=>{
   const tareas=await db.query('select id,area_id,responsable_id,titulo,descripcion,fecha_limite,estado from public.tareas_independientes order by fecha_limite,id');
   const indicadores=await db.query('select id,nombre,area_id,responsable_id,objetivo_id,metodo,unidad,meta,frecuencia,fuente,comparacion from public.indicadores_kpi order by nombre,id');
   const mediciones=await db.query('select id,indicador_id,periodo_inicio,periodo_fin,valor,meta_aplicada,comparacion_aplicada from public.mediciones_kpi order by periodo_inicio desc,id');
   return {tareas:tareas.rows,indicadores:indicadores.rows,mediciones:mediciones.rows};
  });
  return NextResponse.json({data},{headers:{'Cache-Control':'no-store'}});
 } catch(error){return responderError(error);}
}

export async function POST(request:NextRequest) {
 if(!backendActivo() || process.env.NEXT_PUBLIC_PLANIFICACION_KPI!=='si')return new NextResponse(null,{status:404});
 if(!verificarOrigen(request))return NextResponse.json({error:'Origen no permitido.'},{status:403});
 let b:Record<string,unknown>;
 try{const x:unknown=await request.json();if(!x||typeof x!=='object'||Array.isArray(x))throw new Error();b=x as Record<string,unknown>;}catch{return NextResponse.json({error:'Datos inválidos.'},{status:400});}
 let sql='';let valores:unknown[]=[];
 if(b.accion==='crear_tarea' && uuidValido(b.area_id) && uuidValido(b.responsable_id) && texto(b.titulo,200) && typeof b.descripcion==='string' && b.descripcion.length<=10000 && fechaReal(b.fecha_limite)){
  sql='insert into public.tareas_independientes (area_id,responsable_id,titulo,descripcion,fecha_limite,creado_por) values ($1,$2,$3,$4,$5,$6) returning id';
  valores=[b.area_id,b.responsable_id,(b.titulo as string).trim(),b.descripcion,b.fecha_limite];
 } else if(b.accion==='estado_tarea' && uuidValido(b.id) && typeof b.estado==='string' && estados.includes(b.estado)){
  sql='update public.tareas_independientes set estado=$1 where id=$2 returning id';valores=[b.estado,b.id];
 } else if(b.accion==='crear_kpi' && uuidValido(b.area_id) && uuidValido(b.responsable_id) && (b.objetivo_id===null||uuidValido(b.objetivo_id)) && texto(b.nombre,200) && texto(b.metodo,10000) && texto(b.unidad,100) && texto(b.fuente,10000) && typeof b.meta==='number' && Number.isFinite(b.meta) && typeof b.frecuencia==='string' && frecuencias.includes(b.frecuencia) && typeof b.comparacion==='string' && comparaciones.includes(b.comparacion)){
  sql='insert into public.indicadores_kpi (area_id,responsable_id,objetivo_id,nombre,metodo,unidad,meta,frecuencia,fuente,comparacion,creado_por) values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) returning id';
  valores=[b.area_id,b.responsable_id,b.objetivo_id,(b.nombre as string).trim(),b.metodo,b.unidad,b.meta,b.frecuencia,b.fuente,b.comparacion];
 } else if(b.accion==='medir' && uuidValido(b.indicador_id) && fechaReal(b.periodo_inicio) && fechaReal(b.periodo_fin) && typeof b.valor==='number' && Number.isFinite(b.valor)){
  sql="insert into public.mediciones_kpi (indicador_id,periodo_inicio,periodo_fin,valor,meta_aplicada,comparacion_aplicada,registrado_por) values ($1,$2,$3,$4,0,'igual',$5) returning id";
  valores=[b.indicador_id,b.periodo_inicio,b.periodo_fin,b.valor];
 } else return NextResponse.json({error:'Revisa los datos enviados.'},{status:400});
 try{
  const data=await conSesion(request.headers,async(db,usuario)=>{
   const parametros=b.accion==='estado_tarea'?valores:[...valores,usuario];
   const r=await db.query(sql,parametros);return r.rows[0]||null;
  });
  if(!data)return NextResponse.json({error:'No se encontró el registro o no tienes acceso.'},{status:404});
  return NextResponse.json({data},{headers:{'Cache-Control':'no-store'}});
 }catch(error){
  const codigo=error&&typeof error==='object'&&'code' in error?String(error.code):'';
  if(codigo==='23505')return NextResponse.json({error:'Ya existe una medición para ese período.'},{status:409});
  if(codigo==='P0001'&&b.accion==='medir')return NextResponse.json({error:'El período debe coincidir con la frecuencia completa del indicador.'},{status:400});
  if(codigo==='42501')return NextResponse.json({error:'No tienes permiso para realizar esta operación en el área o para asignar ese responsable.'},{status:403});
  return responderError(error);
 }
}
