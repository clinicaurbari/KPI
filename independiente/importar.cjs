'use strict';
// Importación inicial hacia una base independiente VACÍA. No modifica el origen.
// Las credenciales llegan únicamente por variables de entorno y nunca se imprimen.
const {Client,types}=require('pg');
// Evita truncar microsegundos al copiar timestamps por JavaScript.
types.setTypeParser(1114,value=>value);types.setTypeParser(1184,value=>value);
const tablas=['perfiles_acceso','areas','usuarios','perfil_permisos','usuario_acceso_area','area_responsables','objetivos','objetivo_areas_apoyo','tareas_objetivo','bitacora_avances','actas','auditoria_administrativa'];
const columnasAuth=['id','email','encrypted_password','raw_user_meta_data','email_confirmed_at','invited_at','created_at','updated_at'];
const nombreSeguro=x=>/^[a-z][a-z0-9_]*$/.test(x);
const identificador=x=>'"'+x+'"';
const normalizar=valor=>typeof valor==='string'?valor.replace(/\r\n/g,'\n'):Array.isArray(valor)?valor.map(normalizar):valor&&typeof valor==='object'?Object.fromEntries(Object.keys(valor).sort().map(k=>[k,normalizar(valor[k])])):valor;
const inventario=filas=>filas.map(x=>JSON.stringify(normalizar(x))).sort().join('\n');
async function ejecutar(){
 const origenUrl=process.env.COMITE_ORIGEN_URL,destinoUrl=process.env.COMITE_DESTINO_ADMIN_URL;
 if(!origenUrl||!destinoUrl||process.env.COMITE_DESTINO_INDEPENDIENTE!=='SI')throw new Error('configuracion');
 const o=new URL(origenUrl),d=new URL(destinoUrl);
 if(o.host===d.host&&o.pathname===d.pathname||/\.supabase\.(co|com)$/i.test(d.hostname))throw new Error('destino');
 const origen=new Client({connectionString:origenUrl}),destino=new Client({connectionString:destinoUrl});
 let fase='conexión';
 try{
  await origen.connect();await destino.connect();
  await origen.query('begin isolation level repeatable read read only');
  await destino.query('begin');
  fase='validación';
  const existentes=await destino.query("select tablename from pg_tables where schemaname='public' order by tablename");
  const origenTablas=await origen.query("select tablename from pg_tables where schemaname='public' order by tablename");
  if(origenTablas.rows.map(x=>x.tablename).sort().join(',')!==[...tablas].sort().join(',')||existentes.rows.map(x=>x.tablename).sort().join(',')!==[...tablas].sort().join(','))throw new Error('esquema');
  // Rechaza una copia si funciones, políticas, restricciones o disparadores
  // cambiaron desde la exportación. No imprime definiciones ni datos.
  const inventarios=[
   "select p.oid::regprocedure::text as nombre,pg_get_functiondef(p.oid) as definicion from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and not exists(select 1 from pg_depend d where d.classid='pg_proc'::regclass and d.objid=p.oid and d.deptype='e') order by 1",
   "select tablename,policyname,permissive,roles::text,cmd,qual,with_check from pg_policies where schemaname='public' order by tablename,policyname",
   "select c.relname,t.tgname,t.tgenabled,pg_get_triggerdef(t.oid) as definicion from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and not t.tgisinternal order by c.relname,t.tgname",
   "select c.relname,k.conname,k.contype,pg_get_constraintdef(k.oid) as definicion from pg_constraint k join pg_class c on c.oid=k.conrelid join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' order by c.relname,k.conname",
  ];
  for(const sql of inventarios){const [a,b]=await Promise.all([origen.query(sql),destino.query(sql)]);if(inventario(a.rows)!==inventario(b.rows))throw new Error('estructura_distinta');}

  // ENABLE TRIGGER USER restauraría todos a modo normal, incluso los que
  // estaban deshabilitados o configurados para REPLICA/ALWAYS. Detener la
  // copia hasta que exista un procedimiento que conserve esos estados.
  const estados=await destino.query("select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname=any($1::text[]) and not t.tgisinternal and t.tgenabled<>'O' limit 1",[tablas]);
  if(estados.rowCount)throw new Error('estado_disparador');

  await destino.query('lock table '+tablas.map(x=>'public.'+identificador(x)).join(',')+', auth.users in access exclusive mode');
  for(const tabla of tablas){
   const consulta="select column_name,data_type from information_schema.columns where table_schema='public' and table_name=$1 order by ordinal_position";
   const [a,b]=await Promise.all([origen.query(consulta,[tabla]),destino.query(consulta,[tabla])]);
   if(JSON.stringify(a.rows)!==JSON.stringify(b.rows)||a.rows.some(x=>!nombreSeguro(x.column_name)))throw new Error('columnas');
   const count=await destino.query('select count(*)::int as cantidad from public.'+identificador(tabla));if(count.rows[0].cantidad!==0)throw new Error('destino_no_vacio');
  }
  if((await destino.query('select count(*)::int as cantidad from auth.users')).rows[0].cantidad!==0)throw new Error('destino_no_vacio');
  for(const tabla of tablas)await destino.query('alter table public.'+identificador(tabla)+' disable trigger user');
  async function copiar(tabla,columnas,sql){
   fase=tabla;
   const tipos=new Map(columnas.map(c=>[c.column_name,c.data_type]));
   await origen.query('declare copia cursor for '+sql);
   let total=0;
   for(;;){const bloque=await origen.query('fetch forward 200 from copia');if(!bloque.rows.length)break;
    for(const row of bloque.rows){const valores=columnas.map(c=>{const v=row[c.column_name];return v!==null&&['json','jsonb'].includes(tipos.get(c.column_name))?JSON.stringify(v):v});const nombres=columnas.map(c=>identificador(c.column_name)).join(',');const parametros=columnas.map((_,i)=>'$'+(i+1)).join(',');await destino.query('insert into '+tabla+' ('+nombres+') values ('+parametros+')',valores);total++;}
   }
   await origen.query('close copia');return total;
  }
  const resumen={};
  resumen.identidades=await copiar('auth."users"',columnasAuth.map(column_name=>({column_name,data_type:column_name==='raw_user_meta_data'?'jsonb':'text'})),"select id,email,encrypted_password,raw_user_meta_data,email_confirmed_at,invited_at,created_at,updated_at from auth.users where id in(select id from public.usuarios)");
  for(const tabla of tablas){const cols=(await origen.query("select column_name,data_type from information_schema.columns where table_schema='public' and table_name=$1 order by ordinal_position",[tabla])).rows;resumen[tabla]=await copiar('public.'+identificador(tabla),cols,'select '+cols.map(c=>identificador(c.column_name)).join(',')+' from public.'+identificador(tabla));}
  for(const tabla of tablas)await destino.query('alter table public.'+identificador(tabla)+' enable trigger user');
  await destino.query('commit');await origen.query('rollback');console.log('Importación inicial completada. Cantidades:',JSON.stringify(resumen));
 }catch(error){try{await destino.query('rollback')}catch{}try{await origen.query('rollback')}catch{}console.error('No se importaron cambios. Revise la fase:',fase,'y la configuración del origen y destino.');process.exitCode=1;}
 finally{await Promise.allSettled([origen.end(),destino.end()]);}
}
ejecutar();
