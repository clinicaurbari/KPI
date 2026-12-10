import { NextRequest, NextResponse } from 'next/server';
import { hashPassword } from 'better-auth/crypto';
import { conSesion } from '@/lib/independiente/contexto';
import { backendActivo, responderError, uuidValido, verificarOrigen } from '@/lib/independiente/http';

export const runtime='nodejs';
export const dynamic='force-dynamic';
export async function POST(request:NextRequest){
 if(!backendActivo())return new NextResponse(null,{status:404});
 if(!verificarOrigen(request))return NextResponse.json({error:'Origen no permitido.'},{status:403});
 let b:Record<string,unknown>;try{const value:unknown=await request.json();if(!value||typeof value!=='object'||Array.isArray(value))throw new Error();b=value as Record<string,unknown>;}catch{return NextResponse.json({error:'Datos inválidos.'},{status:400});}
 const {accion,password}=b;
 if(!['crear','restablecer','cambiar'].includes(String(accion))||typeof password!=='string'||password.length<12||password.length>128)return NextResponse.json({error:'La contraseña debe tener entre 12 y 128 caracteres.'},{status:400});
 if(accion==='restablecer'&&!uuidValido(b.usuarioId))return NextResponse.json({error:'Selecciona un usuario válido.'},{status:400});
 if(accion==='crear'){
  if(b.areaResponsable!==null&&b.areaResponsable!==undefined&&!uuidValido(b.areaResponsable))return NextResponse.json({error:'Selecciona un área válida.'},{status:400});
  if(typeof b.nombre!=='string'||!b.nombre.trim()||b.nombre.length>200||typeof b.email!=='string'||b.email.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(b.email)||!uuidValido(b.perfilId)||!Array.isArray(b.accesos)||b.accesos.length>1000)return NextResponse.json({error:'Revisa los datos del usuario.'},{status:400});
  const vistos=new Set<string>();
  for(const valor of b.accesos){if(!valor||typeof valor!=='object'||Array.isArray(valor))return NextResponse.json({error:'Acceso inválido.'},{status:400});const a=valor as Record<string,unknown>;if(!uuidValido(a.area_id)||typeof a.consultar!=='boolean'||typeof a.registrar!=='boolean'||(a.registrar&&!a.consultar)||vistos.has(a.area_id.toLowerCase()))return NextResponse.json({error:'Acceso inválido.'},{status:400});vistos.add(a.area_id.toLowerCase());}
 }
 try{
  await conSesion(request.headers,async db=>{
   if(accion!=='cambiar') {const autorizacion=await db.query("select public.tiene_permiso('usuarios','administrar') as permitido");if(!autorizacion.rows[0]?.permitido)throw new Error('Sin permiso.');}
   const hash=await hashPassword(password);
   if(accion==='crear')await db.query('select public.crear_cuenta_con_responsabilidad($1,$2,$3,$4::jsonb,$5,$6)',[b.nombre,b.email,b.perfilId,JSON.stringify(b.accesos),hash,b.areaResponsable||null]);
   else if(accion==='restablecer')await db.query('select public.restablecer_cuenta_independiente($1,$2)',[b.usuarioId,hash]);
   else await db.query('select public.cambiar_clave_independiente($1)',[hash]);
  });
  return NextResponse.json({ok:true},{headers:{'Cache-Control':'no-store'}});
 }catch(error){return responderError(error);}
}
