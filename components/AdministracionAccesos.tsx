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
 ['objetivos','editar','Editar objetivos'], ['objetivos','retirar','Retirar objetivos'], ['objetivos','eliminar','Eliminar tareas'],
 ['objetivos','administrar','Ver objetivos retirados y todas las tareas de las ?reas autorizadas'],
 ['objetivos','validar','Validar objetivos'], ['objetivos','reabrir','Reabrir objetivos'],
 ['avances','consultar','Consultar avances'], ['avances','registrar','Registrar avances'],
 ['actas','consultar','Consultar actas'], ['actas','crear','Generar actas'],
 ['areas','consultar','Consultar áreas'], ['areas','administrar','Administrar áreas'], ['areas','eliminar','Eliminar áreas'],
 ['usuarios','consultar','Consultar usuarios'], ['usuarios','administrar','Administrar usuarios'], ['usuarios','eliminar','Eliminar usuarios'],
 ['perfiles','consultar','Consultar perfiles'], ['perfiles','administrar','Administrar perfiles'],
 ['auditoria','consultar','Consultar auditoría'],
];

const accionesAuditoria:Record<string,string>={INSERT:'Creación',UPDATE:'Actualización',DELETE:'Eliminación',CREAR_CUENTA:'Cuenta creada',RESTABLECIMIENTO_SOLICITADO:'Restablecimiento solicitado',RESTABLECIMIENTO_COMPLETADO:'Contraseña restablecida',RESTABLECIMIENTO_FALLIDO:'Restablecimiento fallido'};
const entidadesAuditoria:Record<string,string>={usuarios:'Usuario',usuario_acceso_area:'Acceso por área',perfiles_acceso:'Perfil',perfil_permisos:'Permiso de perfil',areas:'Área',area_responsables:'Responsable de área',objetivos:'Objetivo',tareas_objetivo:'Tarea de objetivo',tareas_independientes:'Tarea independiente',actas:'Acta'};
const camposAuditoria:Record<string,string>={nombre:'Nombre',email:'Correo',activo:'Estado',activa:'Estado',perfil_id:'Perfil',usuario_id:'Usuario',area_id:'Área',consultar:'Consultar',registrar:'Registrar',alcance_global:'Acceso a todas las áreas',recurso:'Recurso',accion:'Acción',contrasena_temporal:'Contraseña temporal',codigo:'Código',descripcion:'Descripción',color:'Color'};
function datosAuditoria(valor:unknown):Record<string,unknown>{return valor!==null&&typeof valor==='object'&&!Array.isArray(valor)?valor as Record<string,unknown>:{};}

export default function AdministracionAccesos({client, usuarios, vista, puedeUsuarios, puedePerfiles, puedeAuditoria, revision, onUpdated, usuarioInicial}: {
 client: SupabaseClient; usuarios: Usuario[]; vista: 'users'|'profiles'|'audit'; puedeUsuarios: boolean; puedePerfiles: boolean; puedeAuditoria: boolean; revision: number; onUpdated: () => void; usuarioInicial?: string;
}) {
 const [perfiles,setPerfiles]=useState<Perfil[]>([]);
 const [areas,setAreas]=useState<Area[]>([]), [permisos,setPermisos]=useState<Permiso[]>([]);
 const [accesos,setAccesos]=useState<Acceso[]>([]), [auditoria,setAuditoria]=useState<Auditoria[]>([]);
 const [perfil,setPerfil]=useState(''), [usuario,setUsuario]=useState(''), [error,setError]=useState(''), [busy,setBusy]=useState(false);
 const [restablecer,setRestablecer]=useState(false);
 const [nuevoNombre,setNuevoNombre]=useState(''), [nuevoGlobal,setNuevoGlobal]=useState(false), [nombrePerfil,setNombrePerfil]=useState(''), [globalPerfil,setGlobalPerfil]=useState(false), [activoPerfil,setActivoPerfil]=useState(true);
 async function cargar() {
  setError('');
  const requests = [client.from('perfiles_acceso').select('id,nombre,activo,alcance_global').order('nombre'),client.from('areas').select('id,nombre,activa').eq('eliminado',false).order('nombre'),client.from('perfil_permisos').select('perfil_id,recurso,accion'),client.from('usuario_acceso_area').select('usuario_id,area_id,consultar,registrar')];
  const results=await Promise.all(requests);
  const failed=results.find(r=>r.error); if(failed?.error){setError(failed.error.message);return;}
  setPerfiles((results[0].data||[]) as Perfil[]);
  setAreas((results[1].data||[]) as Area[]); setPermisos((results[2].data||[]) as Permiso[]); setAccesos((results[3].data||[]) as Acceso[]);
  if(puedeAuditoria){const r=await client.from('auditoria_administrativa').select('id,actor_id,entidad,entidad_id,accion,datos_anteriores,datos_nuevos,created_at').order('created_at',{ascending:false}).limit(100); if(r.error)setError(r.error.message); else setAuditoria((r.data||[]) as Auditoria[]);}
 }
 useEffect(()=>{void cargar();},[client,puedeAuditoria,revision]);
 useEffect(()=>{if(usuarioInicial)setUsuario(usuarioInicial);},[usuarioInicial]);
 async function ejecutar(nombre:string,args:Record<string,unknown>) {setBusy(true);setError('');const {error}=await client.rpc(nombre,args);if(error)setError(error.message);else {await cargar();onUpdated();}setBusy(false);return !error;}
 const seleccionado=usuarios.find(u=>u.id===usuario);
 return <div>
  {error&&<div className="error-msg" role="alert">{error}</div>}
  {vista==='users'&&puedeUsuarios&&<section className="panel perfiles-card usuarios-acceso">
   <div className="perfiles-card-head"><div><span className="perfiles-step">GESTIÓN DE ACCESOS</span><h3>Perfil y acceso por área</h3><p>Selecciona un usuario para administrar su perfil, su cuenta y sus áreas.</p></div></div>
   <label className="perfiles-field usuarios-selector">Usuario<select value={usuario} onChange={e=>{setUsuario(e.target.value);setBusy(true);void cargar().finally(()=>setBusy(false));}}><option value="">Seleccionar usuario</option>{usuarios.map(u=><option key={u.id} value={u.id}>{u.nombre} · {u.email}</option>)}</select></label>
   {!seleccionado&&<div className="perfiles-empty">Selecciona un usuario para ver y modificar sus accesos.</div>}
   {seleccionado&&<><div className="usuarios-detalle"><div className="usuarios-identidad"><span className="usuarios-avatar">{seleccionado.nombre?.slice(0,1).toUpperCase()||'U'}</span><div><strong>{seleccionado.nombre}</strong><small>{seleccionado.email}</small></div><span className={`usuarios-estado ${seleccionado.activo?'activo':'inactivo'}`}>{seleccionado.activo?'Activo':'Inactivo'}</span></div>
    <div className="usuarios-controles"><label className="perfiles-field">Perfil asignado<select disabled={busy} value={seleccionado.perfil_id} onChange={e=>void ejecutar('cambiar_perfil_usuario',{p_usuario:usuario,p_perfil:e.target.value,p_activo:seleccionado.activo})}>{perfiles.filter(p=>p.activo).map(p=><option key={p.id} value={p.id}>{p.nombre}</option>)}</select></label>
     <div className="usuarios-acciones"><button className="secondary" disabled={busy} onClick={()=>void ejecutar('cambiar_perfil_usuario',{p_usuario:usuario,p_perfil:seleccionado.perfil_id,p_activo:!seleccionado.activo})}>{seleccionado.activo?'Desactivar usuario':'Activar usuario'}</button><button className="secondary" disabled={busy} onClick={()=>setRestablecer(true)}>Restablecer contraseña</button></div>
    </div></div>
    <div className="usuarios-areas"><div className="perfiles-edit-heading"><h4>Acceso por área</h4><p>Indica las áreas que puede consultar o en las que puede registrar. Los cambios se guardan al marcar cada casilla.</p></div>
     {perfiles.find(p=>p.id===seleccionado.perfil_id)?.alcance_global&&<p className="usuarios-global">El perfil asignado tiene acceso a todas las áreas. Las acciones disponibles también dependen de sus permisos.</p>}
     <div className="table-scroll usuarios-tabla"><table><thead><tr><th>Área</th><th>Consultar</th><th>Registrar</th></tr></thead><tbody>{areas.map(a=>{const acceso=accesos.find(x=>x.usuario_id===usuario&&x.area_id===a.id);return <tr key={a.id}><td>{a.nombre}{a.activa?'':' (inactiva)'}</td><td><input aria-label={`Consultar ${a.nombre}`} type="checkbox" disabled={busy} checked={!!acceso?.consultar} onChange={e=>void ejecutar('definir_acceso_area',{p_usuario:usuario,p_area:a.id,p_consultar:e.target.checked,p_registrar:e.target.checked?!!acceso?.registrar:false})}/></td><td><input aria-label={`Registrar ${a.nombre}`} type="checkbox" disabled={busy} checked={!!acceso?.registrar} onChange={e=>void ejecutar('definir_acceso_area',{p_usuario:usuario,p_area:a.id,p_consultar:e.target.checked||!!acceso?.consultar,p_registrar:e.target.checked})}/></td></tr>})}</tbody></table></div>
    </div></>}
  </section>}
  {vista==='profiles'&&puedePerfiles&&<div className="perfiles-layout">
   <section className="panel perfiles-card"><div className="perfiles-card-head"><div><span className="perfiles-step">01 · CREAR</span><h3>Crear un perfil</h3><p>Define un perfil para un grupo de usuarios. Después podrás elegir sus permisos.</p></div></div>
    <form className="perfiles-create" onSubmit={async e=>{e.preventDefault();if(await ejecutar('crear_perfil_acceso',{p_nombre:nuevoNombre.trim(),p_global:nuevoGlobal})){setNuevoNombre('');setNuevoGlobal(false);}}}>
     <label className="perfiles-field">Nombre del nuevo perfil<input required value={nuevoNombre} onChange={e=>setNuevoNombre(e.target.value)} placeholder="Ej. Supervisor"/></label>
     <label className="perfiles-check"><input type="checkbox" checked={nuevoGlobal} onChange={e=>setNuevoGlobal(e.target.checked)}/><span><strong>Acceso a todas las áreas</strong><small>El perfil tendrá alcance sobre todas las áreas.</small></span></label>
     <button className="primary" disabled={busy}>Crear perfil</button>
    </form>
   </section>
   <section className="panel perfiles-card"><div className="perfiles-card-head"><div><span className="perfiles-step">02 · CONFIGURAR</span><h3>Configurar un perfil</h3><p>Selecciona un perfil para editar sus datos y acciones permitidas.</p></div></div>
    <label className="perfiles-field perfiles-select">Perfil<select value={perfil} onChange={e=>{const id=e.target.value;setPerfil(id);const p=perfiles.find(x=>x.id===id);setNombrePerfil(p?.nombre||'');setGlobalPerfil(!!p?.alcance_global);setActivoPerfil(p?.activo??true);}}><option value="">Seleccionar perfil</option>{perfiles.map(p=><option key={p.id} value={p.id}>{p.nombre}{p.activo?'':' (inactivo)'}</option>)}</select></label>
    {!perfil&&<div className="perfiles-empty">Selecciona un perfil para ver y modificar su configuración.</div>}
    {perfil&&<><form className="perfiles-edit" onSubmit={e=>{e.preventDefault();void ejecutar('actualizar_perfil_acceso',{p_perfil:perfil,p_nombre:nombrePerfil.trim(),p_global:globalPerfil,p_activo:activoPerfil});}}>
     <div className="perfiles-edit-heading"><div><h4>Datos del perfil</h4><p>Los cambios se aplican a los usuarios con este perfil.</p></div></div>
     <div className="perfiles-edit-fields"><label className="perfiles-field">Nombre del perfil<input required value={nombrePerfil} onChange={e=>setNombrePerfil(e.target.value)}/></label>
      <label className="perfiles-check"><input type="checkbox" checked={globalPerfil} onChange={e=>setGlobalPerfil(e.target.checked)}/><span><strong>Acceso a todas las áreas</strong><small>Alcance global para este perfil.</small></span></label>
      <label className="perfiles-check"><input type="checkbox" checked={activoPerfil} onChange={e=>setActivoPerfil(e.target.checked)}/><span><strong>Perfil activo</strong><small>Disponible para los usuarios asignados.</small></span></label></div>
     <button className="secondary" disabled={busy}>Guardar perfil</button>
    </form>
    <div className="perfiles-permissions"><div className="perfiles-edit-heading"><div><h4>Acciones permitidas</h4><p>Marca las acciones que pueden realizar los usuarios con este perfil. Cada cambio se guarda al marcarlo.</p></div></div>
     <div className="perfiles-permission-list">{permisosDisponibles.map(([recurso,accion,label])=><label className="perfiles-permission" key={`${recurso}:${accion}`}><span>{label}</span><input type="checkbox" aria-label={label} disabled={busy} checked={permisos.some(p=>p.perfil_id===perfil&&p.recurso===recurso&&p.accion===accion)} onChange={e=>void ejecutar('definir_permiso_perfil',{p_perfil:perfil,p_recurso:recurso,p_accion:accion,p_habilitado:e.target.checked})}/></label>)}</div>
    </div></>}
   </section>
  </div>}
  {vista==='audit'&&puedeAuditoria&&<section className="panel perfiles-card bitacora-card"><div className="bitacora-head"><div><span className="perfiles-step">HISTORIAL DE ACTIVIDAD</span><h3>Movimientos recientes</h3><p>Consulta quién realizó cada cambio y revisa sus detalles.</p></div><span className="bitacora-count">{auditoria.length} {auditoria.length===1?'registro':'registros'}</span></div>
   {auditoria.length===0?<div className="perfiles-empty">Todavía no hay movimientos para mostrar.</div>:<div className="bitacora-list">{auditoria.map(a=>{const antes=datosAuditoria(a.datos_anteriores),despues=datosAuditoria(a.datos_nuevos),datos={...antes,...despues};const usuarioObjetivo=usuarios.find(u=>u.id===(datos.usuario_id||((a.entidad==='usuarios')?a.entidad_id:null)));const areaObjetivo=areas.find(area=>area.id===datos.area_id||a.entidad==='areas'&&area.id===a.entidad_id);const perfilObjetivo=perfiles.find(p=>p.id===(datos.perfil_id||((a.entidad==='perfiles_acceso')?a.entidad_id:null)));const objetivo=[usuarioObjetivo?.nombre,areaObjetivo?.nombre,perfilObjetivo?.nombre].filter(Boolean).join(' · ');const claves=Array.from(new Set([...Object.keys(antes),...Object.keys(despues)])).filter(k=>JSON.stringify(antes[k])!==JSON.stringify(despues[k])&&!['id','created_at','updated_at'].includes(k));const valor=(v:unknown,k:string):string=>{if(v===undefined||v===null)return '—';if(typeof v==='boolean')return v?'Sí':'No';if(typeof v==='string'){if(k==='usuario_id')return usuarios.find(u=>u.id===v)?.nombre||v;if(k==='area_id')return areas.find(area=>area.id===v)?.nombre||v;if(k==='perfil_id')return perfiles.find(p=>p.id===v)?.nombre||v;return v;}return typeof v==='object'?JSON.stringify(v):String(v);};return <article className="bitacora-item" key={a.id}><div className="bitacora-dot" aria-hidden="true"/><div className="bitacora-content"><div className="bitacora-item-head"><div><strong>{accionesAuditoria[a.accion]||a.accion}</strong><span className="bitacora-entity">{entidadesAuditoria[a.entidad]||a.entidad}</span></div><time dateTime={a.created_at}>{new Date(a.created_at).toLocaleString('es-BO',{timeZone:'America/La_Paz',dateStyle:'medium',timeStyle:'short'})}</time></div><p>Por <b>{usuarios.find(u=>u.id===a.actor_id)?.nombre||(a.actor_id?'Usuario no disponible':'Sistema')}</b>{objetivo&&<> · {objetivo}</>}</p><details className="bitacora-details"><summary>Ver detalles del cambio</summary>{claves.length?<div className="bitacora-changes">{claves.map(k=><div className="bitacora-change" key={k}><strong>{camposAuditoria[k]||k.replace(/_/g,' ')}</strong><span>{valor(antes[k],k)} <span aria-hidden="true">→</span> {valor(despues[k],k)}</span></div>)}</div>:<p>No hay valores de cambio registrados para este movimiento.</p>}<details className="bitacora-raw"><summary>Ver datos originales</summary><p>Identificador: {a.entidad_id}</p><pre>{JSON.stringify({antes:a.datos_anteriores,despues:a.datos_nuevos},null,2)}</pre></details></details></div></article>})}</div>}
   <p className="bitacora-limit">Se muestran hasta los 100 movimientos más recientes.</p>
  </section>}
  {vista==='users'&&puedeUsuarios&&restablecer&&seleccionado&&<RestablecerContrasena client={client} usuarioId={seleccionado.id} nombre={seleccionado.nombre} onClose={()=>{setRestablecer(false);void cargar();onUpdated();}}/>}
 </div>;
}
