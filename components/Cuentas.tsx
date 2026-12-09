'use client';
import { useState } from 'react';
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

export function CrearUsuario({client,perfiles,areas,onClose,onCreated}:{client:SupabaseClient;perfiles:Perfil[];areas:Area[];onClose:()=>void;onCreated:()=>void}){
 const [nombre,setNombre]=useState(''),[email,setEmail]=useState(''),[perfil,setPerfil]=useState(''),[password,setPassword]=useState(''),[confirmation,setConfirmation]=useState('');
 const [accesos,setAccesos]=useState<Record<string,Acceso>>({}),[error,setError]=useState(''),[busy,setBusy]=useState(false),[done,setDone]=useState(false);
 async function guardar(e:React.FormEvent){
  e.preventDefault();if(busy)return;setError('');if(password!==confirmation){setError('Las contraseñas no coinciden.');return;}
  setBusy(true);const selected=Object.entries(accesos).filter(([,a])=>a.consultar||a.registrar).map(([area_id,a])=>({area_id,...a}));
  const result=await gestionar(client,{accion:'crear',nombre,email,perfilId:perfil,password,accesos:selected});setBusy(false);setPassword('');setConfirmation('');
  if(result.error||!result.ok){setError(result.error||'No se pudo crear el usuario.');return;}setDone(true);onCreated();
 }
 return <div className="modal-backdrop"><form className="modal wide-modal form-modal" role="dialog" aria-modal="true" aria-label="Crear usuario" onSubmit={guardar}>
  <div className="modal-head"><div><span className="eyebrow">ADMINISTRACIÓN DE EQUIPO</span><h3>Crear usuario</h3><p>Entrega la contraseña temporal a la persona por un medio seguro.</p></div><button type="button" className="icon-btn modal-close" aria-label="Cerrar" onClick={onClose}>×</button></div>
  {done?<p role="status">Usuario creado. Entrégale la contraseña temporal por un medio seguro.</p>:<>
   <label>Nombre completo<input required maxLength={200} value={nombre} onChange={e=>setNombre(e.target.value)}/></label>
   <label>Correo electrónico<input type="email" required maxLength={254} value={email} onChange={e=>setEmail(e.target.value)}/></label>
   <label>Perfil<select required value={perfil} onChange={e=>setPerfil(e.target.value)}><option value="">Seleccionar perfil</option>{perfiles.filter(p=>p.activo).map(p=><option key={p.id} value={p.id}>{p.nombre}</option>)}</select></label>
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
