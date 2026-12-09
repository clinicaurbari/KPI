'use strict';
// Configura la clave del rol limitado sin incluirla en argumentos ni archivos.
const {Client}=require('pg');
(async()=>{
 const url=process.env.COMITE_DESTINO_ADMIN_URL,clave=process.env.COMITE_BACKEND_PASSWORD,baseEsperada=process.env.COMITE_BASE_ESPERADA;
 if(!url||!clave||clave.length<32||!baseEsperada||process.env.COMITE_DESTINO_INDEPENDIENTE!=='SI')throw new Error('configuración');
 const destino=new URL(url);if(/\.supabase\.(co|com)$/i.test(destino.hostname))throw new Error('destino');
 const db=new Client({connectionString:url});try{
  await db.connect();const info=await db.query("select current_database() as base, exists(select 1 from pg_roles where rolname='comite_backend' and rolcanlogin and not rolsuper and not rolbypassrls and not rolcreatedb and not rolcreaterole) as rol_seguro");
  if(info.rows[0]?.base!==baseEsperada||!info.rows[0]?.rol_seguro)throw new Error('validación');
  const ddl=(await db.query("select format('alter role comite_backend password %L',$1::text) as sentencia",[clave])).rows[0].sentencia;
  await db.query(ddl);console.log('Rol limitado preparado para la base indicada.');
 }finally{await db.end();}
})().catch(()=>{console.error('No se configuró el rol. Revisa la base indicada y las variables de entorno.');process.exitCode=1});
