'use client';
import { useState } from 'react';
import {useDialogos} from './Dialogos';
import type { SupabaseClient } from '@supabase/supabase-js';

type Perfil={id:string;nombre:string;activo:boolean};
type Area={id:string;nombre:string;activa:boolean};
type Acceso={consultar:boolean;registrar:boolean};

async function gestionar(client:SupabaseClient,body:Record<string,unknown>):Promise<{ok?:boolean;error?:string;message?:string}>{
 const {data,error}=await client.functions.invoke('admin-gestionar-usuario',{body});
 if(error){
  try{const response=(error as {context?:Response}).context;if(response){const result=await response.json();if(typeof result?.error==='string')return {error:result.error};}}catch{/* Mensaje genérico si no hay respuesta JSON. */}
  return {error:'No se pudo completar la operación. Inténtalo de nuevo.'};
 }
 return (data||{}) as {ok?:boolean;error?:string;message?:string};
}

export function CrearUsuario({client,perfiles,areas,puedeAsignarResponsable,onClose,onCreated}:{client:SupabaseClient;perfiles:Perfil[];areas:Area[];puedeAsignarResponsable:boolean;onClose:()=>void;onCreated:()=>void}){
 const [nombre,setNombre]=useState(''),[email,setEmail]=useState(''),[perfil,setPerfil]=useState(''),[password,setPassword]=useState(''),[confirmation,setConfirmation]=useState('');
 const [areaResponsable,setAreaResponsable]=useState('');
 const [accesos,setAccesos]=useState<Record<string,Acceso>>({}),[error,setError]=useState(''),[busy,setBusy]=useState(false),[done,setDone]=useState(false);
 async function guardar(e:React.FormEvent){
  e.preventDefault();if(busy)return;setError('');if(password!==confirmation){setError('Las contraseñas no coinciden.');return;}
  setBusy(true);const selected=Object.entries(accesos).filter(([,a])=>a.consultar||a.registrar).map(([area_id,a])=>({area_id,...a}));
  const result=await gestionar(client,{accion:'crear',nombre,email,perfilId:perfil,password,accesos:selected,areaResponsable:areaResponsable||null});setBusy(false);setPassword('');setConfirmation('');
  if(result.error||!result.ok){setError(result.error||'No se pudo crear el usuario.');return;}setDone(true);onCreated();
 }
 return <div className="modal-backdrop"><form className="modal wide-modal form-modal" role="dialog" aria-modal="true" aria-label="Crear usuario" onSubmit={guardar}>
  <div className="modal-head"><div><span className="eyebrow">ADMINISTRACIÓN DE EQUIPO</span><h3>Crear usuario</h3><p>Entrega la contraseña temporal a la persona por un medio seguro.</p></div><button type="button" className="icon-btn modal-close" aria-label="Cerrar" onClick={onClose}>×</button></div>
  {done?<p role="status">Usuario creado. Entrégale la contraseña temporal por un medio seguro.</p>:<>
   <label>Nombre completo<input required maxLength={200} value={nombre} onChange={e=>setNombre(e.target.value)}/></label>
   <label>Correo electrónico<input type="email" required maxLength={254} value={email} onChange={e=>setEmail(e.target.value)}/></label>
   <label>Perfil<select required value={perfil} onChange={e=>setPerfil(e.target.value)}><option value="">Seleccionar perfil</option>{perfiles.filter(p=>p.activo).map(p=><option key={p.id} value={p.id}>{p.nombre}</option>)}</select></label>
   {puedeAsignarResponsable&&<label>Responsable de área (opcional)<select value={areaResponsable} onChange={e=>setAreaResponsable(e.target.value)}><option value="">No asignar</option>{areas.filter(a=>a.activa).map(a=><option key={a.id} value={a.id}>{a.nombre}</option>)}</select><small>Si el área ya tiene responsable, cámbialo desde Áreas.</small></label>}
   <label>Contraseña temporal<input type="password" autoComplete="new-password" required minLength={12} maxLength={128} value={password} onChange={e=>setPassword(e.target.value)}/></label>
   <label>Confirmar contraseña temporal<input type="password" autoComplete="new-password" required minLength={12} maxLength={128} value={confirmation} onChange={e=>setConfirmation(e.target.value)}/></label>
   <p>La contraseña debe tener al menos 12 caracteres.</p>
   <div className="table-scroll"><table><thead><tr><th>Área</th><th>Consultar</th><th>Registrar</th></tr></thead><tbody>{areas.filter(a=>a.activa).map(a=>{const value=accesos[a.id]||{consultar:false,registrar:false};return <tr key={a.id}><td>{a.nombre}</td><td><input type="checkbox" aria-label={'Consultar '+a.nombre} checked={value.consultar} onChange={e=>setAccesos(v=>({...v,[a.id]:{consultar:e.target.checked,registrar:e.target.checked?value.registrar:false}}))}/></td><td><input type="checkbox" aria-label={'Registrar '+a.nombre} checked={value.registrar} onChange={e=>setAccesos(v=>({...v,[a.id]:{consultar:e.target.checked||value.consultar,registrar:e.target.checked}}))}/></td></tr>})}</tbody></table></div>
  </>}
  {error&&<div className="error-msg" role="alert">{error}</div>}<div className="modal-actions"><button type="button" className="secondary" onClick={onClose}>Cerrar</button>{!done&&<button className="primary" disabled={busy}>{busy?'Creando…':'Crear usuario'}</button>}</div>
 </form></div>;
}

export function RestablecerContrasena({client,usuarioId,nombre,onClose}:{client:SupabaseClient;usuarioId:string;nombre:string;onClose:()=>void}){
 const [password,setPassword]=useState(''),[confirmation,setConfirmation]=useState(''),[error,setError]=useState(''),[busy,setBusy]=useState(false),[done,setDone]=useState('');
 async function guardar(e:React.FormEvent){e.preventDefault();if(busy)return;setError('');if(password!==confirmation){setError('Las contraseñas no coinciden.');return;}setBusy(true);const result=await gestionar(client,{accion:'restablecer',usuarioId,password});setBusy(false);setPassword('');setConfirmation('');if(result.error||!result.ok){setError(result.error||'No se pudo cambiar la contraseña.');return;}setDone(result.message||'Contraseña temporal asignada.');}
 return <div className="modal-backdrop"><form className="modal form-modal" role="dialog" aria-modal="true" aria-label="Restablecer contraseña" onSubmit={guardar}><div className="modal-head"><div><h3>Restablecer contraseña</h3><p>{nombre}</p></div></div>{done?<p role="status">{done} Entrégala por un medio seguro.</p>:<><label>Contraseña temporal<input type="password" autoComplete="new-password" required minLength={12} maxLength={128} value={password} onChange={e=>setPassword(e.target.value)}/></label><label>Confirmar contraseña temporal<input type="password" autoComplete="new-password" required minLength={12} maxLength={128} value={confirmation} onChange={e=>setConfirmation(e.target.value)}/></label><p>La contraseña debe tener al menos 12 caracteres.</p></>}{error&&<div className="error-msg" role="alert">{error}</div>}<div className="modal-actions"><button type="button" className="secondary" onClick={onClose}>Cerrar</button>{!done&&<button className="primary" disabled={busy}>{busy?'Guardando…':'Asignar contraseña'}</button>}</div></form></div>;
}

export function CambiarContrasena({client,onClose,onChanged}:{client:SupabaseClient;onClose:()=>void;onChanged:()=>void}){
 const [password,setPassword]=useState(''),[confirmation,setConfirmation]=useState(''),[error,setError]=useState(''),[busy,setBusy]=useState(false),[done,setDone]=useState(false);
 async function guardar(e:React.FormEvent){e.preventDefault();if(busy)return;setError('');if(password!==confirmation){setError('Las contraseñas no coinciden.');return;}setBusy(true);const {error:updateError}=await client.auth.updateUser({password});setPassword('');setConfirmation('');if(updateError){setError('No se pudo cambiar la contraseña. Inténtalo de nuevo.');setBusy(false);return;}const {error:markError}=await client.rpc('marcar_contrasena_actualizada');setBusy(false);if(markError){setError('La contraseña cambió, pero no se pudo actualizar el aviso.');return;}setDone(true);onChanged();}
 return <div className="modal-backdrop"><form className="modal form-modal" role="dialog" aria-modal="true" aria-label="Cambiar contraseña" onSubmit={guardar}><div className="modal-head"><h3>Cambiar contraseña</h3></div>{done?<p role="status">Contraseña actualizada.</p>:<><label>Contraseña nueva<input type="password" autoComplete="new-password" required minLength={12} maxLength={128} value={password} onChange={e=>setPassword(e.target.value)}/></label><label>Confirmar contraseña<input type="password" autoComplete="new-password" required minLength={12} maxLength={128} value={confirmation} onChange={e=>setConfirmation(e.target.value)}/></label><p>La contraseña debe tener al menos 12 caracteres.</p></>}{error&&<div className="error-msg" role="alert">{error}</div>}<div className="modal-actions"><button type="button" className="secondary" onClick={onClose}>Cerrar</button>{!done&&<button className="primary" disabled={busy}>{busy?'Guardando…':'Guardar contraseña'}</button>}</div></form></div>;
}

export function EditarUsuario({client,usuario,perfiles,puedeEliminar,onClose,onSaved}:{client:SupabaseClient;puedeEliminar:boolean;usuario:{id:string;nombre:string;email:string;perfil_id:string;activo:boolean};perfiles:Perfil[];onClose:()=>void;onSaved:()=>void}){
 const {confirmar}=useDialogos();
 const [nombre,setNombre]=useState(usuario.nombre),[email,setEmail]=useState(usuario.email),[perfil,setPerfil]=useState(usuario.perfil_id),[activo,setActivo]=useState(usuario.activo),[error,setError]=useState(''),[busy,setBusy]=useState(false);
 async function eliminar(){if(busy)return;if(!await confirmar({titulo:'Eliminar usuario',mensaje:`¿Deseas eliminar a ${usuario.nombre} de los listados? Se conservará su historial.`,confirmar:'Eliminar usuario',riesgo:true}))return;setBusy(true);setError('');const r=await client.rpc('eliminar_usuario_independiente',{p_usuario:usuario.id});setBusy(false);if(r.error){setError('No se pudo eliminar. Revisa si tiene objetivos o tareas activas asignadas.');return;}onSaved();onClose();}
 async function guardar(e:React.FormEvent){e.preventDefault();if(busy)return;setBusy(true);setError('');const r=await client.rpc('editar_usuario_independiente',{p_usuario:usuario.id,p_nombre:nombre,p_email:email,p_perfil:perfil,p_activo:activo});setBusy(false);if(r.error){setError(r.error.message);return;}onSaved();onClose();}
 return <div className="modal-backdrop"><form className="modal form-modal" role="dialog" aria-modal="true" aria-label="Editar usuario" onSubmit={guardar}><div className="modal-head"><h3>Editar usuario</h3><button type="button" className="icon-btn modal-close" aria-label="Cerrar" onClick={onClose}>×</button></div><label>Nombre completo<input required maxLength={200} value={nombre} onChange={e=>setNombre(e.target.value)}/></label><label>Correo electrónico<input type="email" required maxLength={254} value={email} onChange={e=>setEmail(e.target.value)}/></label><label>Perfil<select required value={perfil} onChange={e=>setPerfil(e.target.value)}>{perfiles.filter(p=>p.activo||p.id===perfil).map(p=><option key={p.id} value={p.id}>{p.nombre}{p.activo?'':' (inactivo)'}</option>)}</select></label><label>Estado<select value={activo?'activo':'inactivo'} onChange={e=>setActivo(e.target.value==='activo')}><option value="activo">Activo</option><option value="inactivo">Deshabilitado</option></select></label><p>Los permisos por área se administran en la sección de accesos.</p>{error&&<div className="error-msg" role="alert">{error}</div>}<div className="modal-actions">{puedeEliminar&&<button type="button" className="secondary" disabled={busy} onClick={()=>void eliminar()}>Eliminar usuario</button>}<button type="button" className="secondary" onClick={onClose}>Cancelar</button><button className="primary" disabled={busy}>{busy?'Guardando…':'Guardar cambios'}</button></div></form></div>;
}
