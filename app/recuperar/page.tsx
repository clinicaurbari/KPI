'use client';

import { useEffect, useState } from 'react';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';

type Phase = 'loading' | 'request' | 'ready' | 'done';
let recoveryContext:{client:SupabaseClient;isRecovery:boolean;callbackError:boolean}|null=null;

function getRecoveryContext(url:string,key:string){
 if(recoveryContext)return recoveryContext;
 const params=new URLSearchParams(window.location.hash.slice(1));
 recoveryContext={client:createClient(url,key,{auth:{flowType:'implicit',persistSession:false,autoRefreshToken:false,detectSessionInUrl:true}}),isRecovery:['recovery','invite'].includes(params.get('type')||'')&&!!params.get('access_token')&&!!params.get('refresh_token'),callbackError:params.has('error')||params.has('error_code')};
 return recoveryContext;
}

export default function RecuperarContrasena() {
 const [client,setClient]=useState<SupabaseClient|null>(null);
 const [phase,setPhase]=useState<Phase>('loading');
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[confirmation,setConfirmation]=useState('');
 const [message,setMessage]=useState(''),[error,setError]=useState(''),[busy,setBusy]=useState(false);

 useEffect(()=>{
  const url=process.env.NEXT_PUBLIC_SUPABASE_URL, key=process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if(!url||!key){setError('No se pudo conectar al servicio de acceso.');setPhase('request');return;}
  const {client:auth,isRecovery,callbackError}=getRecoveryContext(url,key);
  setClient(auth);
  let mounted=true;
  const {data:{subscription}}=auth.auth.onAuthStateChange((event,session)=>{
   if(mounted&&event==='PASSWORD_RECOVERY'&&session){setError('');setPhase('ready');}
  });
  void auth.auth.getSession().then(({data,error:sessionError})=>{
   if(!mounted)return;
   if(isRecovery&&data.session&&!sessionError){setPhase('ready');return;}
   if(callbackError||isRecovery){setError('El enlace no es válido o ha vencido. Solicita uno nuevo.');window.history.replaceState(null,'',window.location.pathname);}
   setPhase('request');
  }).catch(()=>{if(mounted){setError('No se pudo comprobar el enlace. Solicita uno nuevo.');setPhase('request');}});
  return()=>{mounted=false;subscription.unsubscribe();};
 },[]);

 async function solicitar(event:React.FormEvent){
  event.preventDefault();if(!client||busy)return;setBusy(true);setError('');setMessage('');
  const {error:requestError}=await client.auth.resetPasswordForEmail(email.trim(),{redirectTo:`${window.location.origin}/recuperar`});
  setBusy(false);
  if(requestError){setError('No se pudo procesar la solicitud. Inténtalo de nuevo más tarde.');return;}
  setMessage('Si existe una cuenta con ese correo, recibirás un enlace para restablecer la contraseña.');
 }
 async function guardar(event:React.FormEvent){
  event.preventDefault();if(!client||busy)return;setError('');
  if(password.length<12){setError('La contraseña debe tener al menos 12 caracteres.');return;}
  if(password!==confirmation){setError('Las contraseñas no coinciden.');return;}
  setBusy(true);const {error:updateError}=await client.auth.updateUser({password});
  if(updateError){setError('No se pudo actualizar la contraseña. Solicita otro enlace e inténtalo de nuevo.');setBusy(false);return;}
  setPassword('');setConfirmation('');await client.auth.signOut();setBusy(false);setPhase('done');
 }

 return <main className="login-shell"><div className="login-visual"><div className="brand"><div className="brand-mark">U</div><div><b>CLÍNICA URBARÍ</b><small>COMITÉ OPERATIVO</small></div></div><div className="login-copy"><h1>Recuperar acceso</h1><p>Protege tu cuenta con una contraseña que solo tú conozcas.</p></div></div><div className="login-panel"><div className="login-card">
  {phase==='loading'&&<p>Comprobando enlace…</p>}
  {phase==='request'&&<form onSubmit={solicitar}><h2>Recuperar contraseña</h2><p>Escribe tu correo para solicitar un enlace.</p><label>Correo electrónico<input type="email" autoComplete="email" required value={email} onChange={e=>setEmail(e.target.value)}/></label>{error&&<div className="error-msg" role="alert">{error}</div>}{message&&<p role="status">{message}</p>}<button className="primary full" disabled={busy||!client}>{busy?'Enviando…':'Enviar enlace'}</button></form>}
  {phase==='ready'&&<form onSubmit={guardar}><h2>Crear contraseña nueva</h2><p>Utiliza al menos 12 caracteres y no compartas tu contraseña.</p><label>Contraseña nueva<input type="password" autoComplete="new-password" minLength={12} required value={password} onChange={e=>setPassword(e.target.value)}/></label><label>Confirmar contraseña<input type="password" autoComplete="new-password" minLength={12} required value={confirmation} onChange={e=>setConfirmation(e.target.value)}/></label>{error&&<div className="error-msg" role="alert">{error}</div>}<button className="primary full" disabled={busy}>{busy?'Guardando…':'Guardar contraseña'}</button></form>}
  {phase==='done'&&<><h2>Contraseña actualizada</h2><p>Ya puedes iniciar sesión con tu nueva contraseña.</p></>}
  {phase!=='loading'&&<p><a href="/">Volver al inicio de sesión</a></p>}
 </div></div></main>;
}
