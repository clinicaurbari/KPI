import { NextRequest, NextResponse } from 'next/server';
import { conSesion } from '@/lib/independiente/contexto';
import { backendActivo, fechaValida, responderError, uuidValido, verificarOrigen } from '@/lib/independiente/http';

export const runtime='nodejs';
export const dynamic='force-dynamic';
type Validador=(x:unknown)=>boolean;
type Operacion={sql:string;campos:Record<string,Validador>;lista?:boolean};
const texto=(max:number):Validador=>x=>typeof x==='string'&&x.length<=max;
const opcional=(validar:Validador):Validador=>x=>x===null||x===undefined||validar(x);
const booleano:Validador=x=>typeof x==='boolean';
const numero:Validador=x=>typeof x==='number'&&Number.isFinite(x);
const modo:Validador=x=>x===null||x===undefined||['no_iniciado','en_proceso','en_riesgo','concluido_pendiente_validacion'].includes(String(x));
// Solo operaciones explícitas; nunca se reciben nombres de tablas o SQL del navegador.
const operaciones:Record<string,Operacion>={
 editar_area_responsable:{sql:'select public.editar_area_responsable($1,$2,$3,$4,$5,$6) as valor',campos:{p_area:uuidValido,p_nombre:texto(200),p_codigo:texto(8),p_descripcion:opcional(texto(10000)),p_color:texto(7),p_responsable:opcional(uuidValido)}},
 editar_usuario_independiente:{sql:'select public.editar_usuario_independiente($1,$2,$3,$4,$5) as valor',campos:{p_usuario:uuidValido,p_nombre:texto(200),p_email:texto(254),p_perfil:uuidValido,p_activo:booleano}},
 eliminar_area_independiente:{sql:'select public.eliminar_area_independiente($1) as valor',campos:{p_area:uuidValido}},
 eliminar_usuario_independiente:{sql:'select public.eliminar_usuario_independiente($1) as valor',campos:{p_usuario:uuidValido}},
 eliminar_tarea_independiente:{sql:'select public.eliminar_tarea_independiente($1) as valor',campos:{p_tarea:uuidValido}},
 eliminar_tarea_objetivo:{sql:'select public.eliminar_tarea_objetivo($1) as valor',campos:{p_tarea:uuidValido}},
 tiene_permiso:{sql:'select public.tiene_permiso($1,$2) as valor',campos:{p_recurso:texto(40),p_accion:texto(40)}},
 responsables_area:{sql:'select * from public.responsables_area($1)',campos:{p_area:uuidValido},lista:true},
 historial_objetivo:{sql:'select * from public.historial_objetivo($1)',campos:{p_objetivo:uuidValido},lista:true},
 historial_tareas_objetivo:{sql:'select * from public.historial_tareas_objetivo($1)',campos:{p_objetivo:uuidValido},lista:true},
 validar_objetivo:{sql:'select public.validar_objetivo($1) as valor',campos:{p_objetivo:uuidValido}},
 reabrir_objetivo:{sql:'select public.reabrir_objetivo($1) as valor',campos:{p_objetivo:uuidValido}},
 registrar_medicion:{
  sql:'select public.registrar_medicion($1,$2,$3,$4,$5,$6,$7,$8,$9) as valor',
  campos:{p_objetivo:uuidValido,p_tipo:texto(40),p_valor:numero,p_horas:numero,p_comentario:texto(10000),
   p_causa_raiz:opcional(texto(10000)),p_plan_accion:opcional(texto(10000)),p_evidencia_url:opcional(texto(2000)),p_estado:modo}
 },
 registrar_avance:{sql:'select public.registrar_avance($1,$2,$3,$4,$5,$6,$7,$8) as valor',campos:{p_objetivo:uuidValido,p_porcentaje:numero,p_horas:numero,p_comentario:texto(10000),p_causa_raiz:opcional(texto(10000)),p_plan_accion:opcional(texto(10000)),p_evidencia_url:opcional(texto(2000)),p_estado:modo}},
 cambiar_perfil_usuario:{sql:'select public.cambiar_perfil_usuario($1,$2,$3) as valor',campos:{p_usuario:uuidValido,p_perfil:uuidValido,p_activo:booleano}},
 definir_acceso_area:{sql:'select public.definir_acceso_area($1,$2,$3,$4) as valor',campos:{p_usuario:uuidValido,p_area:uuidValido,p_consultar:booleano,p_registrar:booleano}},
 definir_permiso_perfil:{sql:'select public.definir_permiso_perfil($1,$2,$3,$4) as valor',campos:{p_perfil:uuidValido,p_recurso:texto(40),p_accion:texto(40),p_habilitado:booleano}},
 crear_perfil_acceso:{sql:'select public.crear_perfil_acceso($1,$2) as valor',campos:{p_nombre:texto(200),p_global:booleano}},
 actualizar_perfil_acceso:{sql:'select public.actualizar_perfil_acceso($1,$2,$3,$4) as valor',campos:{p_perfil:uuidValido,p_nombre:texto(200),p_global:booleano,p_activo:booleano}},
 marcar_contrasena_actualizada:{sql:'select public.marcar_contrasena_actualizada() as valor',campos:{}},
 registrar_avance_tarea_con_horas:{sql:'select public.registrar_avance_tarea_con_horas($1,$2,$3,$4,$5,$6) as valor',campos:{p_tarea:uuidValido,p_estado:x=>['pendiente','en_proceso','bloqueada','completada'].includes(String(x)),p_comentario:texto(2000),p_horas:numero,p_causa:opcional(texto(10000)),p_plan:opcional(texto(10000))}},
 registrar_avance_tarea:{sql:'select public.registrar_avance_tarea($1,$2,$3,$4,$5) as valor',campos:{p_tarea:uuidValido,p_estado:x=>['pendiente','en_proceso','bloqueada','completada'].includes(String(x)),p_comentario:texto(2000),p_causa:opcional(texto(10000)),p_plan:opcional(texto(10000))}},
 guardar_tarea:{sql:'select public.guardar_tarea($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) as valor',campos:{p_objetivo:uuidValido,p_tarea:opcional(uuidValido),p_titulo:texto(200),p_descripcion:opcional(texto(10000)),p_responsable:uuidValido,p_fecha:fechaValida,p_estado:x=>['pendiente','en_proceso','bloqueada','completada'].includes(String(x)),p_causa:opcional(texto(10000)),p_plan:opcional(texto(10000)),p_evidencia:opcional(texto(2000))}},
};
export async function POST(request:NextRequest,{params}:{params:Promise<{accion:string}>}) {
 if(!backendActivo())return new NextResponse(null,{status:404});
 if(!verificarOrigen(request))return NextResponse.json({error:'Origen no permitido.'},{status:403});
 const {accion}=await params;const op=Object.hasOwn(operaciones,accion)?operaciones[accion]:undefined;
 if(!op)return NextResponse.json({error:'Operación no disponible.'},{status:404});
 let body:Record<string,unknown>;try{const value:unknown=await request.json();if(!value||typeof value!=='object'||Array.isArray(value))throw new Error();body=value as Record<string,unknown>;}catch{return NextResponse.json({error:'Datos inválidos.'},{status:400});}
 const campos=Object.keys(op.campos);
 if(Object.keys(body).some(k=>!Object.hasOwn(op.campos,k))||campos.some(k=>!op.campos[k](body[k])))return NextResponse.json({error:'Revisa los datos enviados.'},{status:400});
 try {const data=await conSesion(request.headers,async db=>{const result=await db.query(op.sql,campos.map(k=>body[k]??null));return op.lista?result.rows:result.rows[0]?.valor??null;});return NextResponse.json({data},{headers:{'Cache-Control':'no-store'}});}catch(error){return responderError(error);}
}
