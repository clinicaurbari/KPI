'use client';

type Resultado={data:any;error:{message:string;code?:string;context?:Response}|null};
type Filtro={columna:string;valor:unknown};
const base='/api/independiente';
async function peticion(url:string,body?:unknown):Promise<Resultado>{
 try{const response=await fetch(base+url,{method:body===undefined?'GET':'POST',credentials:'same-origin',cache:'no-store',headers:body===undefined?undefined:{'Content-Type':'application/json'},body:body===undefined?undefined:JSON.stringify(body)});const copia=response.clone();let json:any=null;try{json=await response.json()}catch{}if(!response.ok)return {data:null,error:{message:json?.error?.message||json?.error||'No se pudo completar la operación.',code:json?.error?.code,context:copia}};return {data:json&&typeof json==='object'&&Object.hasOwn(json,'data')?json.data:json,error:null};}catch{return {data:null,error:{message:'No se pudo conectar con el servidor.'}};}
}
class Consulta implements PromiseLike<Resultado>{
 private operacion:'select'|'insert'|'update'='select';private columnas='*';private filtros:Filtro[]=[];private orden?:{columna:string;ascendente:boolean};private limite?:number;private unico=false;private retornar=false;private valores?:Record<string,unknown>;
 constructor(private tabla:string){}
 select(columnas='*'){this.columnas=columnas;if(this.operacion==='update')this.retornar=true;return this;}
 insert(valores:Record<string,unknown>){this.operacion='insert';this.valores=valores;return this;}
 update(valores:Record<string,unknown>){this.operacion='update';this.valores=valores;return this;}
 eq(columna:string,valor:unknown){this.filtros.push({columna,valor});return this;}
 order(columna:string,opciones?:{ascending?:boolean}){this.orden={columna,ascendente:opciones?.ascending!==false};return this;}
 limit(limite:number){this.limite=limite;return this;}
 single(){this.unico=true;return this;}
 then<TResult1=Resultado,TResult2=never>(onfulfilled?:((value:Resultado)=>TResult1|PromiseLike<TResult1>)|null,onrejected?:((reason:any)=>TResult2|PromiseLike<TResult2>)|null):PromiseLike<TResult1|TResult2>{
  return peticion('/datos/consulta',{tabla:this.tabla,operacion:this.operacion,columnas:this.columnas,filtros:this.filtros,orden:this.orden,limite:this.limite,unico:this.unico,retornar:this.retornar,valores:this.valores}).then(onfulfilled,onrejected);
 }
}
type CambioSesion=(event:string,session:any)=>void;
const oyentes=new Set<CambioSesion>();
function avisar(event:string,session:any){for(const fn of oyentes)fn(event,session);}
async function sesion(){const result=await peticion('/auth/get-session');const dato=result.data;return {data:{session:dato?.session&&dato?.user?{...dato.session,user:dato.user}:null},error:result.error};}
const cliente={
 from:(tabla:string)=>new Consulta(tabla),
 rpc:(accion:string,args:Record<string,unknown>={})=>peticion('/operaciones/'+encodeURIComponent(accion),args),
 functions:{invoke:(nombre:string,opciones:{body:Record<string,unknown>})=>nombre==='admin-gestionar-usuario'?peticion('/cuentas',opciones.body):Promise.resolve({data:null,error:{message:'Operación no disponible.'}})},
 auth:{
  getSession:sesion,
  onAuthStateChange:(fn:CambioSesion)=>{oyentes.add(fn);return {data:{subscription:{unsubscribe:()=>oyentes.delete(fn)}}};},
  signInWithPassword:async({email,password}:{email:string;password:string})=>{const r=await peticion('/auth/sign-in/email',{email,password});if(!r.error){const s=await sesion();avisar('SIGNED_IN',s.data.session);}return r;},
  signOut:async()=>{const r=await peticion('/auth/sign-out',{});if(!r.error)avisar('SIGNED_OUT',null);return r;},
  updateUser:async({password}:{password:string})=>peticion('/cuentas',{accion:'cambiar',password}),
 },
};
export function clienteIndependiente(){return cliente;}
