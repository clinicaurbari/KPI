'use client';
import { useEffect, useState } from 'react';
import type { SupabaseClient } from '@supabase/supabase-js';
import { RestablecerContrasena } from './Cuentas';

type Perfil = { id: string; nombre: string; activo: boolean; alcance_global: boolean };
type Usuario = { id: string; nombre: string; email: string; perfil_id: string; activo: boolean };
type Area = { id: string; nombre: string; activa: boolean };
type Permiso = { perfil_id: string; recurso: string; accion: string };
type Acceso = { usuario_id: string; area_id: string; consultar: boolean; registrar: boolean };
type Auditoria = { id: string; actor_id: string | null; entidad: string; entidad_id: string; accion: string; datos_anteriores: unknown; datos_nuevos: unknown; created_at: string };
const permisosDisponibles: [string, string, string][] = [
 ['objetivos','consultar','Consultar objetivos'], ['objetivos','crear','Crear objetivos'],
 ['objetivos','editar','Editar objetivos'], ['objetivos','retirar','Retirar objetivos'],
 ['objetivos','validar','Validar objetivos'], ['objetivos','reabrir','Reabrir objetivos'],
 ['avances','consultar','Consultar avances'], ['avances','registrar','Registrar avances'],
 ['actas','consultar','Consultar actas'], ['actas','crear','Generar actas'],
 ['areas','consultar','Consultar áreas'], ['areas','administrar','Administrar áreas'],
 ['usuarios','consultar','Consultar usuarios'], ['usuarios','administrar','Administrar usuarios'],
 ['perfiles','consultar','Consultar perfiles'], ['perfiles','administrar','Administrar perfiles'],
 ['auditoria','consultar','Consultar auditoría'],
];

export default function AdministracionAccesos({client, usuarios, vista, puedeUsuarios, puedePerfiles, puedeAuditoria, revision, onUpdated}: {
 client: SupabaseClient; usuarios: Usuario[]; vista: 'users'|'profiles'|'audit'; puedeUsuarios: boolean; puedePerfiles: boolean; puedeAuditoria: boolean; revision: number; onUpdated: () => void;
}) {
 const [perfiles,setPerfiles]=useState<Perfil[]>([]);
 const [areas,setAreas]=useState<Area[]>([]), [permisos,setPermisos]=useState<Permiso[]>([]);
 const [accesos,setAccesos]=useState<Acceso[]>([]), [auditoria,setAuditoria]=useState<Auditoria[]>([]);
 const [perfil,setPerfil]=useState(''), [usuario,setUsuario]=useState(''), [error,setError]=useState(''), [busy,setBusy]=useState(false);
 const [restablecer,setRestablecer]=useState(false);
 const [nuevoNombre,setNuevoNombre]=useState(''), [nuevoGlobal,setNuevoGlobal]=useState(false), [nombrePerfil,setNombrePerfil]=useState(''), [globalPerfil,setGlobalPerfil]=useState(false), [activoPerfil,setActivoPerfil]=useState(true);
 async function cargar() {
  setError('');
  const requests = [client.from('perfiles_acceso').select('id,nombre,activo,alcance_global').order('nombre'),client.from('areas').select('id,nombre,activa').order('nombre'),client.from('perfil_permisos').select('perfil_id,recurso,accion'),client.from('usuario_acceso_area').select('usuario_id,area_id,consultar,registrar')];
  const results=await Promise.all(requests);
  const failed=results.find(r=>r.error); if(failed?.error){setError(failed.error.message);return;}
  setPerfiles((results[0].data||[]) as Perfil[]);
  setAreas((results[1].data||[]) as Area[]); setPermisos((results[2].data||[]) as Permiso[]); setAccesos((results[3].data||[]) as Acceso[]);
  if(puedeAuditoria){const r=await client.from('auditoria_administrativa').select('id,actor_id,entidad,entidad_id,accion,datos_anteriores,datos_nuevos,created_at').order('created_at',{ascending:false}).limit(100); if(r.error)setError(r.error.message); else setAuditoria((r.data||[]) as Auditoria[]);}
 }
 useEffect(()=>{void cargar();},[client,puedeAuditoria,revision]);
 async function ejecutar(nombre:string,args:Record<string,unknown>) {setBusy(true);setError('');const {error}=await client.rpc(nombre,args);if(error)setError(error.message);else {await cargar();onUpdated();}setBusy(false);return !error;}
 const seleccionado=usuarios.find(u=>u.id===usuario);
 return <div>
  {error&&<div className="error-msg" role="alert">{error}</div>}
  {vista==='users'&&puedeUsuarios&&<section className="panel"><h3>Usuarios y acceso por área</h3>
   <label>Usuario<select value={usuario} onChange={e=>{setUsuario(e.target.value);setBusy(true);void cargar().finally(()=>setBusy(false));}}><option value="">Seleccionar usuario</option>{usuarios.map(u=><option key={u.id} value={u.id}>{u.nombre} · {u.email}</option>)}</select></label>
   {seleccionado&&<><label>Perfil<select disabled={busy} value={seleccionado.perfil_id} onChange={e=>void ejecutar('cambiar_perfil_usuario',{p_usuario:usuario,p_perfil:e.target.value,p_activo:seleccionado.activo})}>{perfiles.filter(p=>p.activo).map(p=><option key={p.id} value={p.id}>{p.nombre}</option>)}</select></label>
   <button className="secondary" disabled={busy} onClick={()=>void ejecutar('cambiar_perfil_usuario',{p_usuario:usuario,p_perfil:seleccionado.perfil_id,p_activo:!seleccionado.activo})}>{seleccionado.activo?'Desactivar usuario':'Activar usuario'}</button>
   <button className="secondary" disabled={busy} onClick={()=>setRestablecer(true)}>Restablecer contraseña</button>
   <div className="table-scroll"><table><thead><tr><th>Área</th><th>Consultar</th><th>Registrar</th></tr></thead><tbody>{areas.map(a=>{const acceso=accesos.find(x=>x.usuario_id===usuario&&x.area_id===a.id);return <tr key={a.id}><td>{a.nombre}{a.activa?'':' (inactiva)'}</td><td><input aria-label={`Consultar ${a.nombre}`} type="checkbox" disabled={busy} checked={!!acceso?.consultar} onChange={e=>void ejecutar('definir_acceso_area',{p_usuario:usuario,p_area:a.id,p_consultar:e.target.checked,p_registrar:e.target.checked?!!acceso?.registrar:false})}/></td><td><input aria-label={`Registrar ${a.nombre}`} type="checkbox" disabled={busy} checked={!!acceso?.registrar} onChange={e=>void ejecutar('definir_acceso_area',{p_usuario:usuario,p_area:a.id,p_consultar:e.target.checked||!!acceso?.consultar,p_registrar:e.target.checked})}/></td></tr>})}</tbody></table></div></>}
  </section>}
  {vista==='profiles'&&puedePerfiles&&<section className="panel"><h3>Perfiles y permisos</h3>
   <form onSubmit={async e=>{e.preventDefault();if(await ejecutar('crear_perfil_acceso',{p_nombre:nuevoNombre.trim(),p_global:nuevoGlobal})){setNuevoNombre('');setNuevoGlobal(false);}}}>
    <label>Nuevo perfil<input required value={nuevoNombre} onChange={e=>setNuevoNombre(e.target.value)} placeholder="Nombre del perfil"/></label>
    <label><input type="checkbox" checked={nuevoGlobal} onChange={e=>setNuevoGlobal(e.target.checked)}/> Acceso a todas las áreas</label>
    <button className="secondary" disabled={busy}>Crear perfil</button>
   </form>
   <label>Perfil<select value={perfil} onChange={e=>{const id=e.target.value;setPerfil(id);const p=perfiles.find(x=>x.id===id);setNombrePerfil(p?.nombre||'');setGlobalPerfil(!!p?.alcance_global);setActivoPerfil(p?.activo??true);}}><option value="">Seleccionar perfil</option>{perfiles.map(p=><option key={p.id} value={p.id}>{p.nombre}{p.activo?'':' (inactivo)'}</option>)}</select></label>
   {perfil&&<form onSubmit={e=>{e.preventDefault();void ejecutar('actualizar_perfil_acceso',{p_perfil:perfil,p_nombre:nombrePerfil.trim(),p_global:globalPerfil,p_activo:activoPerfil});}}>
    <label>Nombre<input required value={nombrePerfil} onChange={e=>setNombrePerfil(e.target.value)}/></label>
    <label><input type="checkbox" checked={globalPerfil} onChange={e=>setGlobalPerfil(e.target.checked)}/> Acceso a todas las áreas</label>
    <label><input type="checkbox" checked={activoPerfil} onChange={e=>setActivoPerfil(e.target.checked)}/> Perfil activo</label>
    <button className="secondary" disabled={busy}>Guardar perfil</button>
   </form>}
   {perfil&&<div className="table-scroll"><table><thead><tr><th>Acción</th><th>Permitida</th></tr></thead><tbody>{permisosDisponibles.map(([recurso,accion,label])=><tr key={`${recurso}:${accion}`}><td>{label}</td><td><input type="checkbox" aria-label={label} disabled={busy} checked={permisos.some(p=>p.perfil_id===perfil&&p.recurso===recurso&&p.accion===accion)} onChange={e=>void ejecutar('definir_permiso_perfil',{p_perfil:perfil,p_recurso:recurso,p_accion:accion,p_habilitado:e.target.checked})}/></td></tr>)}</tbody></table></div>}
  </section>}
  {vista==='audit'&&puedeAuditoria&&<section className="panel"><h3>Bitácora administrativa</h3><div className="table-scroll"><table><thead><tr><th>Fecha</th><th>Usuario</th><th>Acción</th><th>Objeto</th><th>Valores</th></tr></thead><tbody>{auditoria.map(a=><tr key={a.id}><td>{new Date(a.created_at).toLocaleString('es-BO')}</td><td>{usuarios.find(u=>u.id===a.actor_id)?.nombre||a.actor_id||'Sistema'}</td><td>{a.accion}</td><td>{a.entidad} · {a.entidad_id}</td><td><details><summary>Ver cambios</summary><pre>{JSON.stringify({antes:a.datos_anteriores,despues:a.datos_nuevos},null,2)}</pre></details></td></tr>)}</tbody></table></div></section>}
  {vista==='users'&&puedeUsuarios&&restablecer&&seleccionado&&<RestablecerContrasena client={client} usuarioId={seleccionado.id} nombre={seleccionado.nombre} onClose={()=>{setRestablecer(false);void cargar();onUpdated();}}/>}
 </div>;
}
