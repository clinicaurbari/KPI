import { NextRequest, NextResponse } from 'next/server';
import { conSesion } from '@/lib/independiente/contexto';
import { backendActivo, responderError, verificarOrigen } from '@/lib/independiente/http';

export const runtime='nodejs';
export const dynamic='force-dynamic';
// Columnas y operaciones permitidas explícitamente. Las políticas de PostgreSQL
// y las funciones de negocio se aplican además a cada petición autenticada.
const tablas:Record<string,{columnas:string[];insertar?:string[];actualizar?:string[]}>= {
 usuarios:{columnas:['eliminado','id','nombre','email','rol','perfil_id','activo','contrasena_temporal','created_at','updated_at']},
 areas:{columnas:['eliminado','id','nombre','codigo','color','descripcion','activa','created_at','updated_at'],insertar:['nombre','codigo','color','descripcion'],actualizar:['activa']},
 tipos_metrica:{columnas:['codigo','nombre','unidad','maximo','orden']},
 objetivos:{columnas:['tipo_metrica','valor_actual','id','titulo','descripcion','area_principal_id','responsable_id','prioridad','kpi_meta','meta_valor','meta_unidad','fecha_inicio','fecha_limite','porcentaje_avance','estado','fecha_finalizacion_real','creado_por','validado_por','validado_en','activo','created_at','updated_at'],insertar:['titulo','descripcion','area_principal_id','responsable_id','prioridad','fecha_inicio','fecha_limite','kpi_meta','tipo_metrica','meta_valor','meta_unidad','creado_por'],actualizar:['titulo','descripcion','area_principal_id','responsable_id','prioridad','fecha_inicio','fecha_limite','kpi_meta','tipo_metrica','meta_valor','meta_unidad','activo']},
 v_objetivos_metricas:{columnas:['id','titulo','descripcion','area_principal_id','prioridad','kpi_meta','meta_valor','meta_unidad','fecha_inicio','fecha_limite','porcentaje_avance','estado','fecha_finalizacion_real','creado_por','validado_por','validado_en','activo','created_at','updated_at','area_nombre','area_codigo','area_color','dias_estimados','horas_ejecutadas','dias_transcurridos','ultima_actualizacion','semaforo','desviacion_dias','eficiencia_tiempo_pct']},
 perfiles_acceso:{columnas:['id','nombre','activo','alcance_global']},
 perfil_permisos:{columnas:['perfil_id','recurso','accion']},
 area_responsables:{columnas:['usuario_id','area_id','asignado_hasta']},
 usuario_acceso_area:{columnas:['usuario_id','area_id','consultar','registrar']},
 objetivo_areas_apoyo:{columnas:['objetivo_id','area_id']},
 tareas_objetivo:{columnas:['id','objetivo_id','titulo','descripcion','responsable_id','fecha_limite','estado','causa','plan_accion','evidencia_url','horas_ejecutadas']},
 auditoria_administrativa:{columnas:['id','actor_id','entidad','entidad_id','accion','datos_anteriores','datos_nuevos','created_at']},
 actas:{columnas:['id','titulo','fecha_reunion','periodo_desde','periodo_hasta','contenido','compromisos','generado_por','created_at'],insertar:['titulo','fecha_reunion','periodo_desde','periodo_hasta','contenido','compromisos','generado_por']},
};
const simple=(x:unknown)=>x===null||typeof x==='boolean'||typeof x==='number'||typeof x==='string'&&x.length<=10000;
const ident=(s:string)=>'"'+s+'"'; // Solo se usa después de validar contra las listas anteriores.
export async function POST(request:NextRequest) {
 if(!backendActivo())return new NextResponse(null,{status:404});
 if(!verificarOrigen(request))return NextResponse.json({error:'Origen no permitido.'},{status:403});
 let b:Record<string,unknown>;try{const x:unknown=await request.json();if(!x||typeof x!=='object'||Array.isArray(x))throw new Error();b=x as Record<string,unknown>;}catch{return NextResponse.json({error:'Datos inválidos.'},{status:400});}
 const tabla=typeof b.tabla==='string'&&Object.hasOwn(tablas,b.tabla)?b.tabla:'';const spec=tablas[tabla];const operacion=b.operacion;
 if(!spec||!['select','insert','update'].includes(String(operacion)))return NextResponse.json({error:'Consulta no permitida.'},{status:400});
 const columnas=b.columnas==='*'?spec.columnas:typeof b.columnas==='string'?b.columnas.split(',').map(x=>x.trim()):[];
 if(!columnas.length||columnas.some(c=>!spec.columnas.includes(c)))return NextResponse.json({error:'Columnas no permitidas.'},{status:400});
 const filtros=Array.isArray(b.filtros)?b.filtros:[];if(filtros.length>8||filtros.some(f=>!f||typeof f!=='object'||Array.isArray(f)||!spec.columnas.includes((f as {columna:string}).columna)||!simple((f as {valor:unknown}).valor)))return NextResponse.json({error:'Filtro no permitido.'},{status:400});
 const orden=b.orden as {columna?:unknown;ascendente?:unknown}|undefined;if(orden&&(!spec.columnas.includes(String(orden.columna))||typeof orden.ascendente!=='boolean'))return NextResponse.json({error:'Orden no permitido.'},{status:400});
 const limite=b.limite===undefined?10000:b.limite;if(typeof limite!=='number'||!Number.isInteger(limite)||limite<1||limite>10000)return NextResponse.json({error:'Límite inválido.'},{status:400});
 const parametros:unknown[]=[];let sql='';
 if(operacion==='select')sql='select '+columnas.map(ident).join(',')+' from public.'+ident(tabla);
 else {
  const permitido=operacion==='insert'?spec.insertar:spec.actualizar;const valores=b.valores;
  if(!permitido||!valores||typeof valores!=='object'||Array.isArray(valores))return NextResponse.json({error:'Operación no permitida.'},{status:400});
  const entradas=Object.entries(valores as Record<string,unknown>);
  if(!entradas.length||entradas.some(([k,v])=>!permitido.includes(k)||(!simple(v)&&!(tabla==='actas'&&(k==='contenido'||k==='compromisos')&&typeof v==='object'))))return NextResponse.json({error:'Valores no permitidos.'},{status:400});
  if(operacion==='insert'){sql='insert into public.'+ident(tabla)+' ('+entradas.map(([k])=>ident(k)).join(',')+') values ('+entradas.map(([,v])=>{parametros.push(v);return '$'+parametros.length}).join(',')+')';}
  else {if(!filtros.some(f=>(f as {columna:string}).columna==='id'))return NextResponse.json({error:'Selecciona el registro.'},{status:400});sql='update public.'+ident(tabla)+' set '+entradas.map(([k,v])=>{parametros.push(v);return ident(k)+'=$'+parametros.length}).join(',');}
 }
 if(operacion!=='insert'&&filtros.length)sql+=' where '+filtros.map(f=>{const {columna,valor}=f as {columna:string;valor:unknown};parametros.push(valor);return ident(columna)+'=$'+parametros.length}).join(' and ');
 if(operacion==='select'){if(orden)sql+=' order by '+ident(String(orden.columna))+(orden.ascendente?' asc':' desc');sql+=' limit '+limite;}
 if(operacion==='update'&&b.retornar===true)sql+=' returning '+columnas.map(ident).join(',');
 try {const rows=await conSesion(request.headers,async db=>(await db.query(sql,parametros)).rows);if(b.unico===true&&rows.length!==1)return NextResponse.json({data:null,error:{message:'No se encontró un único registro.'}},{status:404});return NextResponse.json({data:operacion==='insert'||operacion==='update'&&b.retornar!==true?null:b.unico===true?rows[0]:rows,error:null},{headers:{'Cache-Control':'no-store'}});}catch(error){return responderError(error);}
}
