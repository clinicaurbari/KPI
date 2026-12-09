import 'server-only';
import { Pool } from 'pg';

let pool: Pool | undefined;

/** Pool utilizado solamente por el servidor independiente. */
export function postgresIndependiente(): Pool {
 if (process.env.COMITE_BACKEND !== 'independiente') throw new Error('El backend independiente no está activado.');
 const connectionString = process.env.COMITE_DATABASE_URL;
 if (!connectionString) throw new Error('Falta configurar la conexión PostgreSQL independiente.');
 if (!pool) pool = new Pool({connectionString, max: 10, idleTimeoutMillis: 30000, connectionTimeoutMillis: 10000});
 return pool;
}

/** Rechaza conexiones administrativas o roles distintos al preparado para la aplicación. */
export async function validarRolBackend(): Promise<void> {
 const {rows}=await postgresIndependiente().query("select current_user as nombre,rolsuper,rolbypassrls,rolcreatedb,rolcreaterole,pg_has_role(current_user,'authenticated','MEMBER') as miembro, exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('public','auth') and c.relkind in ('r','p','v','m','S','f') and c.relowner=(select oid from pg_roles where rolname=current_user)) as propietario, exists(select 1 from pg_roles r where r.rolname<>current_user and (r.rolsuper or r.rolbypassrls or r.rolcreatedb or r.rolcreaterole) and pg_has_role(current_user,r.oid,'MEMBER')) as miembro_privilegiado from pg_roles where rolname=current_user");
 const r=rows[0];
 if(!r||r.nombre!=='comite_backend'||r.rolsuper||r.rolbypassrls||r.rolcreatedb||r.rolcreaterole||r.propietario||r.miembro_privilegiado||!r.miembro)throw new Error('El rol PostgreSQL del backend no es válido.');
}
