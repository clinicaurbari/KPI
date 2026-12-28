'use client';

import { useEffect, useRef, useState } from 'react';
import { Bell, CalendarDays, KeyRound, LogOut, UserRound } from 'lucide-react';

type Objetivo={responsable_id?:string|null;id:string;titulo:string;area_nombre:string;fecha_limite:string;estado:string};
type Tarea={id:string;objetivo_id:string;titulo:string;responsable_id:string;fecha_limite:string;estado:string};
type Area={id:string;nombre:string;activa:boolean};
type Acceso={area_id:string;consultar:boolean;registrar:boolean};
type Perfil={nombre:string;email:string;contrasena_temporal:boolean};
type Aviso={id:string;titulo:string;detalle:string;tipo:'vencido'|'proximo'|'validacion'|'contrasena';objetivo?:Objetivo};

function diaBolivia(){
 const partes=new Intl.DateTimeFormat('en-CA',{timeZone:'America/La_Paz',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());
 const valor=(tipo:string)=>partes.find(p=>p.type===tipo)?.value||'00';
 return Date.UTC(Number(valor('year')),Number(valor('month'))-1,Number(valor('day')));
}

function avisosActuales(objetivos:Objetivo[],puedeValidar:boolean,contrasenaTemporal:boolean):Aviso[]{
 const avisos:Aviso[]=[];
 if(contrasenaTemporal)avisos.push({id:'contrasena',tipo:'contrasena',titulo:'Cambia tu contraseña temporal',detalle:'Puedes hacerlo desde tu perfil.'});
 const hoy=diaBolivia();
 for(const objetivo of objetivos){
  if(objetivo.estado==='validado_cerrado')continue;
  if(objetivo.estado==='concluido_pendiente_validacion'){
   if(puedeValidar)avisos.push({id:`validacion-${objetivo.id}`,tipo:'validacion',titulo:'Pendiente de validación',detalle:`${objetivo.titulo} · ${objetivo.area_nombre}`,objetivo});
   continue;
  }
  const [a,m,d]=objetivo.fecha_limite.split('-').map(Number),fecha=Date.UTC(a,m-1,d);
  if(!Number.isFinite(fecha))continue;
  const dias=Math.round((fecha-hoy)/86400000);
  if(dias<0)avisos.push({id:`vencido-${objetivo.id}`,tipo:'vencido',titulo:'Objetivo vencido',detalle:`${objetivo.titulo} · ${objetivo.area_nombre}`,objetivo});
  else if(dias<=3)avisos.push({id:`proximo-${objetivo.id}`,tipo:'proximo',titulo:dias===0?'Vence hoy':`Vence en ${dias} ${dias===1?'día':'días'}`,detalle:`${objetivo.titulo} · ${objetivo.area_nombre}`,objetivo});
 }
 return avisos;
}

export default function BarraSuperior({perfil,nombrePerfil,alcanceGlobal,areas,accesos,areasResponsable,objetivos,puedeValidar,tareas,usuarioId,onVerObjetivo,onCambiarContrasena,onCerrarSesion}:{
 perfil:Perfil|null;nombrePerfil:string;alcanceGlobal:boolean;areas:Area[];accesos:Acceso[];areasResponsable:string[];objetivos:Objetivo[];puedeValidar:boolean;tareas:Tarea[];usuarioId:string;
 onVerObjetivo:(id:string)=>void;onCambiarContrasena:()=>void;onCerrarSesion:()=>void;
}){
 const [panel,setPanel]=useState<'avisos'|'perfil'|null>(null),contenedor=useRef<HTMLDivElement>(null);
 const avisos=avisosActuales(objetivos,puedeValidar,!!perfil?.contrasena_temporal);
 for(const tarea of tareas){const objetivo=objetivos.find(o=>o.id===tarea.objetivo_id);if(!objetivo||tarea.estado==='completada'||(tarea.responsable_id!==usuarioId&&!(tarea.estado==='bloqueada'&&objetivo.responsable_id===usuarioId)))continue;const [a,m,d]=tarea.fecha_limite.split('-').map(Number);const dias=Math.round((Date.UTC(a,m-1,d)-diaBolivia())/86400000);if(tarea.estado==='bloqueada')avisos.push({id:'tarea-bloqueada-'+tarea.id,tipo:'vencido',titulo:'Tarea bloqueada',detalle:tarea.titulo,objetivo});else if(dias<0)avisos.push({id:'tarea-vencida-'+tarea.id,tipo:'vencido',titulo:'Tarea vencida',detalle:tarea.titulo,objetivo});else if(dias<=3)avisos.push({id:'tarea-proxima-'+tarea.id,tipo:'proximo',titulo:dias===0?'Tarea vence hoy':`Tarea vence en ${dias} ${dias===1?'día':'días'}`,detalle:tarea.titulo,objetivo});}

 const misAreas=areas.filter(a=>a.activa&&(alcanceGlobal||areasResponsable.includes(a.id)||accesos.some(x=>x.area_id===a.id&&x.consultar)));
 useEffect(()=>{
  function cerrarFuera(event:MouseEvent){if(contenedor.current&&!contenedor.current.contains(event.target as Node))setPanel(null);}
  function cerrarEscape(event:KeyboardEvent){if(event.key==='Escape')setPanel(null);}
  document.addEventListener('pointerdown',cerrarFuera);document.addEventListener('keydown',cerrarEscape);
  return()=>{document.removeEventListener('pointerdown',cerrarFuera);document.removeEventListener('keydown',cerrarEscape);};
 },[]);
 return <div className="top-actions top-actions-menu" ref={contenedor}>
  <div className="date-chip"><CalendarDays size={16}/>{new Intl.DateTimeFormat('es-BO',{dateStyle:'medium',timeZone:'America/La_Paz'}).format(new Date())}</div>
  <div className="top-menu-anchor"><button type="button" className="notification" aria-label={`Notificaciones${avisos.length?`, ${avisos.length} pendientes`:''}`} aria-expanded={panel==='avisos'} onClick={()=>setPanel(panel==='avisos'?null:'avisos')}><Bell size={18}/>{avisos.length>0&&<i/>}</button>
   {panel==='avisos'&&<div className="top-popover notifications-popover"><div className="popover-head"><strong>Notificaciones</strong><span>{avisos.length} {avisos.length===1?'aviso':'avisos'}</span></div>
    {avisos.length===0?<p className="popover-empty">No tienes avisos pendientes.</p>:<div className="notification-list">{avisos.map(aviso=><button type="button" className={`notification-item notification-${aviso.tipo}`} key={aviso.id} onClick={()=>{setPanel(null);if(aviso.tipo==='contrasena')onCambiarContrasena();else if(aviso.objetivo)onVerObjetivo(aviso.objetivo.id);}}><span className="notification-dot"/><span><strong>{aviso.titulo}</strong><small>{aviso.detalle}</small></span></button>)}</div>}
   </div>}
  </div>
  <div className="top-menu-anchor"><button type="button" className="top-avatar avatar-button" aria-label="Abrir mi perfil" aria-expanded={panel==='perfil'} onClick={()=>setPanel(panel==='perfil'?null:'perfil')}>{perfil?.nombre?.slice(0,1)||'U'}</button>
   {panel==='perfil'&&<div className="top-popover profile-popover"><div className="profile-popover-head"><span className="profile-popover-avatar"><UserRound size={19}/></span><div><strong>{perfil?.nombre||'Usuario'}</strong><small>{perfil?.email}</small></div></div><dl className="profile-details"><div><dt>Perfil</dt><dd>{nombrePerfil||'Sin perfil'}</dd></div><div><dt>Áreas asignadas</dt><dd>{alcanceGlobal?'Todas las áreas':misAreas.length?misAreas.map(a=>a.nombre).join(', '):'Sin áreas asignadas'}</dd></div></dl><button type="button" className="profile-action" onClick={()=>{setPanel(null);onCambiarContrasena();}}><KeyRound size={16}/> Cambiar contraseña</button><button type="button" className="profile-action" onClick={()=>{setPanel(null);onCerrarSesion();}}><LogOut size={16}/> Cerrar sesión</button></div>}
  </div>
 </div>;
}
