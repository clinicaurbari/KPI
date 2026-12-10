'use client';
import {createContext,useCallback,useContext,useEffect,useRef,useState} from 'react';
import {AlertTriangle,Info,X} from 'lucide-react';

type Opciones={titulo:string;mensaje:string;confirmar?:string;riesgo?:boolean};
type Dialogos={avisar:(mensaje:string)=>void;confirmar:(opciones:Opciones)=>Promise<boolean>};
type Dialogo=Opciones&{esConfirmacion:boolean};
const Contexto=createContext<Dialogos|null>(null);
export function ProveedorDialogos({children}:{children:React.ReactNode}){
 const [dialogo,setDialogo]=useState<Dialogo|null>(null);const resolver=useRef<((valor:boolean)=>void)|null>(null);const anterior=useRef<HTMLElement|null>(null);const modal=useRef<HTMLDivElement>(null);const cancelar=useRef<HTMLButtonElement>(null);
 const cerrar=useCallback((valor:boolean)=>{const fn=resolver.current;resolver.current=null;setDialogo(null);fn?.(valor);requestAnimationFrame(()=>anterior.current?.focus());},[]);
 const abrir=useCallback((opciones:Dialogo)=>{resolver.current?.(false);resolver.current=null;anterior.current=document.activeElement instanceof HTMLElement?document.activeElement:null;setDialogo(opciones);},[]);
 const avisar=useCallback((mensaje:string)=>abrir({titulo:'Aviso',mensaje,esConfirmacion:false}),[abrir]);
 const confirmar=useCallback((opciones:Opciones)=>new Promise<boolean>(resolve=>{abrir({...opciones,esConfirmacion:true});resolver.current=resolve;}),[abrir]);
 useEffect(()=>{if(!dialogo)return;cancelar.current?.focus();const tecla=(e:KeyboardEvent)=>{if(e.key==='Escape'){e.preventDefault();cerrar(false);}if(e.key==='Tab'&&modal.current){const elementos=Array.from(modal.current.querySelectorAll<HTMLButtonElement>('button:not(:disabled)'));if(!elementos.length)return;const primero=elementos[0],ultimo=elementos[elementos.length-1];if(e.shiftKey&&document.activeElement===primero){e.preventDefault();ultimo.focus();}else if(!e.shiftKey&&document.activeElement===ultimo){e.preventDefault();primero.focus();}}};document.addEventListener('keydown',tecla);return()=>document.removeEventListener('keydown',tecla);},[dialogo,cerrar]);
 useEffect(()=>()=>{resolver.current?.(false);},[]);
 return <Contexto.Provider value={{avisar,confirmar}}>{children}{dialogo&&<div className="modal-backdrop aviso-backdrop"><div ref={modal} className="modal aviso-modal" role="alertdialog" aria-modal="true" aria-labelledby="aviso-titulo" aria-describedby="aviso-mensaje"><div className="aviso-head"><span className={'aviso-icono'+(dialogo.riesgo?' riesgo':'')}>{dialogo.riesgo?<AlertTriangle size={21}/>:<Info size={21}/>}</span><button type="button" className="icon-btn" aria-label="Cerrar" onClick={()=>cerrar(false)}><X size={18}/></button></div><h3 id="aviso-titulo">{dialogo.titulo}</h3><p id="aviso-mensaje">{dialogo.mensaje}</p><div className="modal-actions">{dialogo.esConfirmacion&&<button ref={cancelar} type="button" className="secondary" onClick={()=>cerrar(false)}>Cancelar</button>}<button ref={dialogo.esConfirmacion?undefined:cancelar} type="button" className={dialogo.riesgo?'aviso-peligro':'primary'} onClick={()=>cerrar(true)}>{dialogo.confirmar||'Entendido'}</button></div></div></div>}</Contexto.Provider>;
}
export function useDialogos(){const contexto=useContext(Contexto);if(!contexto)throw new Error('Proveedor de diálogos no disponible');return contexto;}
