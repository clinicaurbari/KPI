import 'server-only';
import type { PoolClient } from 'pg';
import { crearAuthIndependiente } from './auth';
import { postgresIndependiente, validarRolBackend } from './postgres';

export class AccesoNoAutorizado extends Error {
 constructor() { super('Sesión no autorizada.'); }
}

/**
 * Ejecuta consultas internas dentro de una transacción con un rol limitado.
 * La identidad se obtiene de la sesión validada en el servidor, nunca del cliente.
 * No acepta SQL desde peticiones HTTP.
 */
export async function conSesion<T>(headers: Headers, operacion: (cliente: PoolClient, usuarioId: string) => Promise<T>): Promise<T> {
 await validarRolBackend();
 const actual = await crearAuthIndependiente().api.getSession({headers});
 if (!actual?.user?.id || !actual.session.id) throw new AccesoNoAutorizado();
 const cliente = await postgresIndependiente().connect();
 let iniciada = false;
 try {
  await cliente.query('begin');
  iniciada = true;
  // El rol no puede ser propietario de las tablas ni disponer de BYPASSRLS.
  await cliente.query('set local role authenticated');
  const {rows} = await cliente.query("select r.rolsuper,r.rolbypassrls,exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname=any(array['objetivos','areas','usuarios','perfiles_acceso','perfil_permisos','usuario_acceso_area','objetivo_areas_apoyo','bitacora_avances','tareas_objetivo','actas','auditoria_administrativa','tareas_independientes','indicadores_kpi','mediciones_kpi']) and c.relowner=r.oid) as propietario from pg_roles r where r.rolname=current_user");
  if (!rows[0] || rows[0].rolsuper || rows[0].rolbypassrls || rows[0].propietario) throw new Error('El rol de aplicación no cumple las restricciones de seguridad.');
  const claims = JSON.stringify({sub:actual.user.id,role:'authenticated',session_id:actual.session.id});
  await cliente.query("select set_config('request.jwt.claims',$1,true)",[claims]);
  const resultado = await operacion(cliente, actual.user.id);
  await cliente.query('commit');
  iniciada = false;
  return resultado;
 } catch (error) {
  if (iniciada) await cliente.query('rollback');
  throw error;
 } finally {
  cliente.release();
 }
}
