


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE TYPE "public"."app_role" AS ENUM (
    'presidente',
    'secretaria',
    'jefe_area'
);


ALTER TYPE "public"."app_role" OWNER TO "postgres";


CREATE TYPE "public"."objective_status" AS ENUM (
    'no_iniciado',
    'en_proceso',
    'en_riesgo',
    'concluido_pendiente_validacion',
    'validado_cerrado'
);


ALTER TYPE "public"."objective_status" OWNER TO "postgres";


CREATE TYPE "public"."priority_level" AS ENUM (
    'critica',
    'alta',
    'media'
);


ALTER TYPE "public"."priority_level" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."actualizar_perfil_acceso"("p_perfil" "uuid", "p_nombre" "text", "p_global" boolean, "p_activo" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare v_nombre text;
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('perfiles','administrar') then raise exception 'Sin permiso para administrar perfiles.'; end if;
 if nullif(trim(p_nombre),'') is null or p_global is null or p_activo is null then raise exception 'Datos de perfil inválidos.'; end if;
 select nombre into v_nombre from public.perfiles_acceso where id=p_perfil for update;
 if not found then raise exception 'Perfil inexistente.'; end if;
 if v_nombre='Jefatura' and (trim(p_nombre)<>'Jefatura' or not p_activo) then raise exception 'El perfil inicial Jefatura debe permanecer activo y conservar su nombre.'; end if;
 update public.perfiles_acceso set nombre=trim(p_nombre),alcance_global=p_global,activo=p_activo where id=p_perfil;
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse un administrador operativo.'; end if;
end $$;


ALTER FUNCTION "public"."actualizar_perfil_acceso"("p_perfil" "uuid", "p_nombre" "text", "p_global" boolean, "p_activo" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."alcance_global"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id where u.id=auth.uid() and u.activo and p.activo and p.alcance_global)
$$;


ALTER FUNCTION "public"."alcance_global"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."area_principal_visible_por_apoyo"("p_area" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select public.tiene_permiso('objetivos','consultar') and exists (
  select 1 from public.objetivos o join public.objetivo_areas_apoyo oa on oa.objetivo_id=o.id
  where o.area_principal_id=p_area and public.puede_acceder_area(oa.area_id,false))
$$;


ALTER FUNCTION "public"."area_principal_visible_por_apoyo"("p_area" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."auditar_acceso_perfiles"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare v_old jsonb; v_new jsonb; v_record jsonb; v_id text;
begin
 if tg_op<>'INSERT' then v_old:=to_jsonb(old); end if;
 if tg_op<>'DELETE' then v_new:=to_jsonb(new); end if;
 v_record:=coalesce(v_new,v_old);
 v_id:=coalesce(v_record->>'id',concat_ws(':',v_record->>'perfil_id',v_record->>'recurso',v_record->>'accion',v_record->>'usuario_id',v_record->>'area_id'));
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion,datos_anteriores,datos_nuevos)
 values(auth.uid(),tg_table_name,v_id,tg_op,v_old,v_new);
 if tg_op='DELETE' then return old; end if;
 return new;
end; $$;


ALTER FUNCTION "public"."auditar_acceso_perfiles"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."auditar_cambio_administrativo"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare v_id text; v_old jsonb; v_new jsonb; v_action text;
begin
  if tg_op='INSERT' then v_new=to_jsonb(new); v_id=coalesce(v_new->>'id',v_new->>'usuario_id'); v_action='INSERT';
  elsif tg_op='UPDATE' then v_old=to_jsonb(old); v_new=to_jsonb(new); v_id=coalesce(v_new->>'id',v_new->>'usuario_id'); v_action='UPDATE';
  else v_old=to_jsonb(old); v_id=coalesce(v_old->>'id',v_old->>'usuario_id'); v_action='DELETE'; end if;
  insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion,datos_anteriores,datos_nuevos)
  values(auth.uid(),tg_table_name,v_id,v_action,v_old,v_new);
  if tg_op='DELETE' then return old; else return new; end if;
end; $$;


ALTER FUNCTION "public"."auditar_cambio_administrativo"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."auditar_objetivo"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
 if tg_op='INSERT' then
  insert into public.bitacora_avances(objetivo_id,usuario_id,tipo_evento,comentario)
  values(new.id,coalesce(auth.uid(),new.creado_por),'creacion','Objetivo creado: '||new.titulo);
  return new;
 elsif tg_op='UPDATE' then
  if row(new.titulo,new.descripcion,new.area_principal_id,new.prioridad,new.kpi_meta,new.meta_valor,new.meta_unidad,new.fecha_inicio,new.fecha_limite,new.activo)
     is distinct from row(old.titulo,old.descripcion,old.area_principal_id,old.prioridad,old.kpi_meta,old.meta_valor,old.meta_unidad,old.fecha_inicio,old.fecha_limite,old.activo) then
   insert into public.bitacora_avances(objetivo_id,usuario_id,tipo_evento,comentario)
   values(new.id,coalesce(auth.uid(),new.creado_por),'modificacion_plan','Planificación del objetivo modificada por usuario autorizado');
  end if;
  return new;
 end if;
 return null;
end; $$;


ALTER FUNCTION "public"."auditar_objetivo"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."bloquear_correos_auth"("event" "jsonb") RETURNS "jsonb"
    LANGUAGE "sql" IMMUTABLE
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select jsonb_build_object('error',jsonb_build_object('http_code',403,'message','Solicita acceso al administrador.'))
$$;


ALTER FUNCTION "public"."bloquear_correos_auth"("event" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."bloquear_edicion_auditoria"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
begin raise exception 'El registro de auditoría es inmutable.'; end; $$;


ALTER FUNCTION "public"."bloquear_edicion_auditoria"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."bloquear_guardia_admin"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 perform pg_advisory_xact_lock(2048461921);
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;


ALTER FUNCTION "public"."bloquear_guardia_admin"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cambiar_perfil_usuario"("p_usuario" "uuid", "p_perfil" "uuid", "p_activo" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 if not exists(select 1 from public.perfiles_acceso where id=p_perfil and activo) then raise exception 'Perfil inexistente o inactivo.'; end if;
 update public.usuarios set perfil_id=p_perfil,activo=p_activo where id=p_usuario;
 if not found then raise exception 'Usuario inexistente.'; end if;
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse al menos un administrador activo con permisos de administración.'; end if;
end; $$;


ALTER FUNCTION "public"."cambiar_perfil_usuario"("p_usuario" "uuid", "p_perfil" "uuid", "p_activo" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."comprobar_guardia_admin"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse un administrador operativo.'; end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;


ALTER FUNCTION "public"."comprobar_guardia_admin"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."configurar_usuario_creado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare x jsonb; v_area uuid; v_consultar boolean; v_registrar boolean;
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 if not exists(select 1 from public.usuarios where id=p_usuario and not activo) then raise exception 'La cuenta no está pendiente de configuración.'; end if;
 if not exists(select 1 from auth.users where id=p_usuario and email_confirmed_at is not null and nullif(encrypted_password,'') is not null) then raise exception 'La cuenta de acceso no está lista.'; end if;
 if not exists(select 1 from public.perfiles_acceso where id=p_perfil and activo) then raise exception 'Perfil inexistente o inactivo.'; end if;
 if p_accesos is null or jsonb_typeof(p_accesos)<>'array' then raise exception 'Lista de áreas inválida.'; end if;
 update public.usuarios set perfil_id=p_perfil,activo=true,contrasena_temporal=true where id=p_usuario and not activo;
 if not found then raise exception 'La cuenta no está pendiente de configuración.'; end if;
 for x in select value from jsonb_array_elements(p_accesos) loop
  if jsonb_typeof(x)<>'object' or jsonb_typeof(x->'consultar')<>'boolean' or jsonb_typeof(x->'registrar')<>'boolean' then raise exception 'Acceso inválido.'; end if;
  v_area:=(x->>'area_id')::uuid; v_consultar:=(x->>'consultar')::boolean; v_registrar:=(x->>'registrar')::boolean;
  if v_area is null or (v_registrar and not v_consultar) then raise exception 'Registrar exige consulta y área válida.'; end if;
  if not exists(select 1 from public.areas where id=v_area and activa) then raise exception 'Área inexistente o inactiva.'; end if;
  insert into public.usuario_acceso_area(usuario_id,area_id,consultar,registrar) values(p_usuario,v_area,v_consultar,v_registrar);
 end loop;
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion,datos_nuevos)
 values(auth.uid(),'usuarios',p_usuario::text,'CREAR_CUENTA',jsonb_build_object('perfil_id',p_perfil));
end $$;


ALTER FUNCTION "public"."configurar_usuario_creado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."configurar_usuario_invitado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare x jsonb; v_area uuid; v_consultar boolean; v_registrar boolean;
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 if not exists(select 1 from auth.users where id=p_usuario and invited_at is not null and email_confirmed_at is null) then raise exception 'La cuenta no es una invitación pendiente.'; end if;
 if not exists(select 1 from public.perfiles_acceso where id=p_perfil and activo) then raise exception 'Perfil inexistente o inactivo.'; end if;
 if p_accesos is null or jsonb_typeof(p_accesos)<>'array' then raise exception 'Lista de áreas inválida.'; end if;
 update public.usuarios set perfil_id=p_perfil,activo=true where id=p_usuario;
 if not found then raise exception 'Perfil de usuario inexistente.'; end if;
 for x in select value from jsonb_array_elements(p_accesos) loop
  if jsonb_typeof(x)<>'object' or jsonb_typeof(x->'consultar')<>'boolean' or jsonb_typeof(x->'registrar')<>'boolean' then raise exception 'Acceso inválido.'; end if;
  v_area:=(x->>'area_id')::uuid; v_consultar:=(x->>'consultar')::boolean; v_registrar:=(x->>'registrar')::boolean;
  if v_area is null or (v_registrar and not v_consultar) then raise exception 'Registrar exige consulta y área válida.'; end if;
  if not exists(select 1 from public.areas where id=v_area and activa) then raise exception 'Área inexistente o inactiva.'; end if;
  insert into public.usuario_acceso_area(usuario_id,area_id,consultar,registrar) values(p_usuario,v_area,v_consultar,v_registrar);
 end loop;
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse un administrador operativo.'; end if;
end $$;


ALTER FUNCTION "public"."configurar_usuario_invitado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."crear_perfil_acceso"("p_nombre" "text", "p_global" boolean) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare v_id uuid;
begin
 if not public.tiene_permiso('perfiles','administrar') then raise exception 'Sin permiso para administrar perfiles.'; end if;
 if nullif(trim(p_nombre),'') is null or p_global is null then raise exception 'Datos de perfil inválidos.'; end if;
 insert into public.perfiles_acceso(nombre,alcance_global,es_administrador) values(trim(p_nombre),p_global,false) returning id into v_id;
 return v_id;
end $$;


ALTER FUNCTION "public"."crear_perfil_acceso"("p_nombre" "text", "p_global" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."definir_acceso_area"("p_usuario" "uuid", "p_area" "uuid", "p_consultar" boolean, "p_registrar" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar accesos.'; end if;
 if p_consultar is null or p_registrar is null or (p_registrar and not p_consultar) then raise exception 'Registrar requiere acceso de consulta.'; end if;
 insert into public.usuario_acceso_area(usuario_id,area_id,consultar,registrar)
 values(p_usuario,p_area,p_consultar,p_registrar)
 on conflict(usuario_id,area_id) do update set consultar=excluded.consultar,registrar=excluded.registrar;
end; $$;


ALTER FUNCTION "public"."definir_acceso_area"("p_usuario" "uuid", "p_area" "uuid", "p_consultar" boolean, "p_registrar" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."definir_permiso_perfil"("p_perfil" "uuid", "p_recurso" "text", "p_accion" "text", "p_habilitado" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('perfiles','administrar') then raise exception 'Sin permiso para administrar perfiles.'; end if;
 if p_habilitado is null then raise exception 'Debe indicar si se habilita el permiso.'; end if;
 if p_habilitado then
  insert into public.perfil_permisos(perfil_id,recurso,accion) values(p_perfil,p_recurso,p_accion) on conflict do nothing;
  if p_recurso='objetivos' and p_accion='reabrir' then
   insert into public.perfil_permisos values(p_perfil,'objetivos','consultar') on conflict do nothing;
  elsif p_recurso='avances' and p_accion='registrar' then
   insert into public.perfil_permisos values(p_perfil,'objetivos','consultar'),(p_perfil,'avances','consultar') on conflict do nothing;
  elsif p_recurso in ('usuarios','perfiles') and p_accion='administrar' then
   insert into public.perfil_permisos values(p_perfil,p_recurso,'consultar') on conflict do nothing;
  end if;
 else
  if p_recurso='objetivos' and p_accion='consultar' and exists(select 1 from public.perfil_permisos where perfil_id=p_perfil and ((recurso='objetivos' and accion='reabrir') or (recurso='avances' and accion='registrar'))) then raise exception 'Retire primero los permisos que requieren consultar objetivos.'; end if;
  if p_recurso='avances' and p_accion='consultar' and exists(select 1 from public.perfil_permisos where perfil_id=p_perfil and recurso='avances' and accion='registrar') then raise exception 'Retire primero el permiso de registrar avances.'; end if;
  if p_recurso in ('usuarios','perfiles') and p_accion='consultar' and exists(select 1 from public.perfil_permisos where perfil_id=p_perfil and recurso=p_recurso and accion='administrar') then raise exception 'Retire primero el permiso de administrar este recurso.'; end if;
  delete from public.perfil_permisos where perfil_id=p_perfil and recurso=p_recurso and accion=p_accion;
 end if;
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse al menos un administrador activo con permisos de administración.'; end if;
end $$;


ALTER FUNCTION "public"."definir_permiso_perfil"("p_perfil" "uuid", "p_recurso" "text", "p_accion" "text", "p_habilitado" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."es_admin"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
 select coalesce(public.mi_rol() in ('presidente','secretaria'),false);
$$;


ALTER FUNCTION "public"."es_admin"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."gestiona_area"("p_area" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
 select exists(select 1 from public.area_responsables ar join public.usuarios u on u.id=ar.usuario_id
 where ar.area_id=p_area and ar.usuario_id=auth.uid() and ar.asignado_hasta is null and u.activo=true);
$$;


ALTER FUNCTION "public"."gestiona_area"("p_area" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guardar_tarea"("p_objetivo" "uuid", "p_tarea" "uuid", "p_titulo" "text", "p_descripcion" "text", "p_responsable" "uuid", "p_fecha" "date", "p_estado" "text", "p_causa" "text" DEFAULT NULL::"text", "p_plan" "text" DEFAULT NULL::"text", "p_evidencia" "text" DEFAULT NULL::"text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare o public.objetivos%rowtype; t public.tareas_objetivo%rowtype; v_id uuid; v_total integer; v_listas integer; v_avance numeric; v_estado public.objective_status;
begin
 perform pg_advisory_xact_lock(2048461932);
 select * into o from public.objetivos where id=p_objetivo and activo for update;
 if not found or not public.puede_consultar_objetivo(p_objetivo) then raise exception 'Objetivo no disponible.'; end if;
 if o.estado='validado_cerrado' then raise exception 'El objetivo está cerrado; debe reabrirse.'; end if;
 if not public.tiene_permiso('avances','registrar') or not public.puede_acceder_area(o.area_principal_id,true) then raise exception 'Sin permiso de registro en el área.'; end if;
 if o.responsable_id is null then raise exception 'Asigne primero un responsable al objetivo.'; end if;
 if not public.responsable_habilitado_area(p_responsable,o.area_principal_id) then raise exception 'El responsable debe estar habilitado para registrar en el área.'; end if;
 if p_fecha is null or p_fecha>o.fecha_limite then raise exception 'La fecha de la tarea debe ser igual o anterior al límite del objetivo.'; end if;
 if p_tarea is null then
  insert into public.tareas_objetivo(objetivo_id,titulo,descripcion,responsable_id,fecha_limite,estado,causa,plan_accion,evidencia_url,creado_por)
  values(p_objetivo,trim(p_titulo),coalesce(trim(p_descripcion),''),p_responsable,p_fecha,p_estado,nullif(trim(p_causa),''),nullif(trim(p_plan),''),nullif(trim(p_evidencia),''),auth.uid()) returning id into v_id;
 else
  select * into t from public.tareas_objetivo where id=p_tarea and objetivo_id=p_objetivo for update;
  if not found then raise exception 'Tarea inexistente.'; end if;
  update public.tareas_objetivo set titulo=trim(p_titulo),descripcion=coalesce(trim(p_descripcion),''),responsable_id=p_responsable,fecha_limite=p_fecha,estado=p_estado,causa=nullif(trim(p_causa),''),plan_accion=nullif(trim(p_plan),''),evidencia_url=nullif(trim(p_evidencia),''),updated_at=now() where id=p_tarea;
  v_id:=p_tarea;
 end if;
 select count(*),count(*) filter(where estado='completada') into v_total,v_listas from public.tareas_objetivo where objetivo_id=p_objetivo;
 v_avance:=round(v_listas::numeric*100/v_total,2);
 v_estado:=case when v_listas=v_total then 'concluido_pendiente_validacion'::public.objective_status when exists(select 1 from public.tareas_objetivo where objetivo_id=p_objetivo and estado='bloqueada') then 'en_riesgo'::public.objective_status when exists(select 1 from public.tareas_objetivo where objetivo_id=p_objetivo and estado<>'pendiente') then 'en_proceso'::public.objective_status else 'no_iniciado'::public.objective_status end;
 perform set_config('app.operacion_ejecucion','autorizada',true);
 update public.objetivos set porcentaje_avance=v_avance,estado=v_estado,fecha_finalizacion_real=case when v_listas=v_total then coalesce(fecha_finalizacion_real,now()) else null end where id=p_objetivo;
 perform set_config('app.operacion_ejecucion','',true);
 insert into public.bitacora_avances(objetivo_id,usuario_id,porcentaje_anterior,porcentaje_nuevo,comentario) values(p_objetivo,auth.uid(),o.porcentaje_avance,v_avance,'Actualización de tareas');
 return v_id;
end $$;


ALTER FUNCTION "public"."guardar_tarea"("p_objetivo" "uuid", "p_tarea" "uuid", "p_titulo" "text", "p_descripcion" "text", "p_responsable" "uuid", "p_fecha" "date", "p_estado" "text", "p_causa" "text", "p_plan" "text", "p_evidencia" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_new_user"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare v_perfil uuid;
begin
 select id into strict v_perfil from public.perfiles_acceso where nombre='Jefatura' and activo;
 insert into public.usuarios(id,nombre,email,rol,perfil_id,activo)
 values(new.id,coalesce(new.raw_user_meta_data->>'nombre',split_part(new.email,'@',1)),new.email,'jefe_area',v_perfil,false)
 on conflict(id) do nothing;
 return new;
end; $$;


ALTER FUNCTION "public"."handle_new_user"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."hay_administrador_operativo"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select exists (
  select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
  where u.activo and p.activo and p.es_administrador
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='usuarios' and x.accion='administrar')
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='perfiles' and x.accion='administrar')
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='usuarios' and x.accion='consultar')
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='perfiles' and x.accion='consultar')
 )
$$;


ALTER FUNCTION "public"."hay_administrador_operativo"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."historial_objetivo"("p_objetivo" "uuid") RETURNS TABLE("id" "uuid", "usuario" "text", "accion" "text", "anterior" numeric, "nuevo" numeric, "comentario" "text", "fecha" timestamp with time zone)
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('avances','consultar') or not public.puede_consultar_objetivo(p_objetivo) then
  raise exception 'Sin permiso para consultar el historial.';
 end if;
 return query select b.id,u.nombre,b.tipo_evento,b.porcentaje_anterior,b.porcentaje_nuevo,b.comentario,b.created_at
 from public.bitacora_avances b join public.usuarios u on u.id=b.usuario_id
 where b.objetivo_id=p_objetivo order by b.created_at desc,b.id desc;
end $$;


ALTER FUNCTION "public"."historial_objetivo"("p_objetivo" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."historial_tareas_objetivo"("p_objetivo" "uuid") RETURNS TABLE("id" "uuid", "usuario" "text", "accion" "text", "fecha" timestamp with time zone, "tarea" "text", "antes" "jsonb", "despues" "jsonb")
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('avances','consultar') or not public.puede_consultar_objetivo(p_objetivo) then
  raise exception 'Sin permiso para consultar el historial.';
 end if;
 return query
 select a.id,coalesce(actor.nombre,'Usuario no disponible'),a.accion,a.created_at,
  coalesce(a.datos_nuevos->>'titulo',a.datos_anteriores->>'titulo','Tarea'),
  case when a.datos_anteriores is null then null else
   jsonb_build_object('titulo',a.datos_anteriores->'titulo','descripcion',a.datos_anteriores->'descripcion',
    'responsable',coalesce(ant.nombre,a.datos_anteriores->>'responsable_id'),'fecha_limite',a.datos_anteriores->'fecha_limite',
    'estado',a.datos_anteriores->'estado','causa',a.datos_anteriores->'causa','plan_accion',a.datos_anteriores->'plan_accion','evidencia_url',a.datos_anteriores->'evidencia_url') end,
  case when a.datos_nuevos is null then null else
   jsonb_build_object('titulo',a.datos_nuevos->'titulo','descripcion',a.datos_nuevos->'descripcion',
    'responsable',coalesce(nue.nombre,a.datos_nuevos->>'responsable_id'),'fecha_limite',a.datos_nuevos->'fecha_limite',
    'estado',a.datos_nuevos->'estado','causa',a.datos_nuevos->'causa','plan_accion',a.datos_nuevos->'plan_accion','evidencia_url',a.datos_nuevos->'evidencia_url') end
 from public.auditoria_administrativa a
 left join public.usuarios actor on actor.id=a.actor_id
 left join public.usuarios ant on ant.id::text=a.datos_anteriores->>'responsable_id'
 left join public.usuarios nue on nue.id::text=a.datos_nuevos->>'responsable_id'
 where a.entidad='tareas_objetivo' and coalesce(a.datos_nuevos->>'objetivo_id',a.datos_anteriores->>'objetivo_id')=p_objetivo::text
 order by a.created_at desc,a.id desc;
end $$;


ALTER FUNCTION "public"."historial_tareas_objetivo"("p_objetivo" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."marcar_contrasena_actualizada"() RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id where u.id=auth.uid() and u.activo and p.activo)
  or not exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid()) then raise exception 'Sesión no válida.'; end if;
 update public.usuarios set contrasena_temporal=false where id=auth.uid();
end $$;


ALTER FUNCTION "public"."marcar_contrasena_actualizada"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."mi_rol"() RETURNS "public"."app_role"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
 select rol from public.usuarios where id=auth.uid() and activo=true limit 1;
$$;


ALTER FUNCTION "public"."mi_rol"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."preparar_restablecimiento"("p_usuario" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 update public.usuarios set contrasena_temporal=true where id=p_usuario;
 if not found then raise exception 'Usuario inexistente.'; end if;
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion)
 values(auth.uid(),'usuarios',p_usuario::text,'RESTABLECIMIENTO_SOLICITADO');
end $$;


ALTER FUNCTION "public"."preparar_restablecimiento"("p_usuario" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_acceso_responsable"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 perform pg_advisory_xact_lock(2048461932);
 if old.registrar and (tg_op='DELETE' or not new.registrar or old.area_id is distinct from new.area_id or old.usuario_id is distinct from new.usuario_id) and
 (exists(select 1 from public.objetivos o where o.area_principal_id=old.area_id and o.responsable_id=old.usuario_id and o.activo and o.estado<>'validado_cerrado') or
  exists(select 1 from public.tareas_objetivo t join public.objetivos o on o.id=t.objetivo_id where o.area_principal_id=old.area_id and t.responsable_id=old.usuario_id and o.activo and o.estado<>'validado_cerrado')) then
  raise exception 'Reasigne los objetivos y tareas activos antes de retirar el acceso de registro.';
 end if;
 if tg_op='DELETE' then return old; end if; return new;
end $$;


ALTER FUNCTION "public"."proteger_acceso_responsable"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_bitacora"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
begin raise exception 'La bitácora es inmutable: no se permite modificar ni eliminar registros.'; end; $$;


ALTER FUNCTION "public"."proteger_bitacora"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_historial_asignacion"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
begin
  if tg_op = 'DELETE' then raise exception 'El historial de responsables no se elimina; cierre la asignación.'; end if;
  if new.area_id is distinct from old.area_id or new.usuario_id is distinct from old.usuario_id
     or new.asignado_desde is distinct from old.asignado_desde or new.created_by is distinct from old.created_by then
    raise exception 'No se puede reescribir una asignación histórica. Cierre y cree una nueva.';
  end if;
  return new;
end; $$;


ALTER FUNCTION "public"."proteger_historial_asignacion"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_objetivo_nuevo"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if new.creado_por is distinct from auth.uid() or new.estado<>'no_iniciado'
  or new.porcentaje_avance<>0 or new.fecha_finalizacion_real is not null
  or new.validado_por is not null or new.validado_en is not null or not new.activo then
  raise exception 'Un objetivo nuevo debe iniciar sin ejecución ni validación.';
 end if;
 return new;
end $$;


ALTER FUNCTION "public"."proteger_objetivo_nuevo"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_perfil_responsable"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare v_perfil uuid; v_restringe boolean;
begin
 perform pg_advisory_xact_lock(2048461932);
 if tg_table_name='perfiles_acceso' then v_perfil:=old.id;v_restringe:=old.activo and not new.activo;
 else v_perfil:=old.perfil_id;v_restringe:=old.recurso='avances' and old.accion='registrar'; end if;
 if v_restringe and exists(select 1 from public.usuarios u where u.perfil_id=v_perfil and public.tiene_responsabilidad_activa(u.id)) then
  raise exception 'Reasigne las responsabilidades activas antes de desactivar el perfil o retirar el permiso de registro.';
 end if;
 if tg_op='DELETE' then return old; end if;return new;
end $$;


ALTER FUNCTION "public"."proteger_perfil_responsable"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_planificacion"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if new.id is distinct from old.id or new.creado_por is distinct from old.creado_por or new.created_at is distinct from old.created_at then raise exception 'No se puede modificar identidad o autoría.'; end if;
 if old.estado='validado_cerrado' and (new.estado='validado_cerrado' or current_setting('app.operacion_ejecucion',true) is distinct from 'autorizada') then raise exception 'Reabra el objetivo antes de modificarlo.'; end if;
 if (new.porcentaje_avance is distinct from old.porcentaje_avance or new.estado is distinct from old.estado
  or new.fecha_finalizacion_real is distinct from old.fecha_finalizacion_real or new.validado_por is distinct from old.validado_por
  or new.validado_en is distinct from old.validado_en)
  and current_setting('app.operacion_ejecucion',true) is distinct from 'autorizada' then
   raise exception 'La ejecución solo puede cambiarse mediante una operación autorizada.';
 end if;
 if new.activo is distinct from old.activo and not public.tiene_permiso('objetivos','retirar') then raise exception 'Sin permiso para retirar objetivos.'; end if;
 new.updated_at=now(); return new;
end $$;


ALTER FUNCTION "public"."proteger_planificacion"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_responsable_objetivo"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 perform pg_advisory_xact_lock(2048461932);
 if tg_op='INSERT' and new.responsable_id is null then raise exception 'Seleccione un responsable del área.'; end if;
 if tg_op='UPDATE' and old.responsable_id is not null and new.responsable_id is null then raise exception 'El objetivo debe conservar un responsable.'; end if;
 if new.responsable_id is not null and (tg_op='INSERT' or new.responsable_id is distinct from old.responsable_id or new.area_principal_id is distinct from old.area_principal_id) and not public.responsable_habilitado_area(new.responsable_id,new.area_principal_id) then raise exception 'El responsable debe estar habilitado para registrar en el área.'; end if;
 if tg_op='UPDATE' and new.area_principal_id is distinct from old.area_principal_id and exists(select 1 from public.tareas_objetivo where objetivo_id=old.id) then raise exception 'No se puede cambiar el área de un objetivo que tiene tareas.'; end if;
 return new;
end $$;


ALTER FUNCTION "public"."proteger_responsable_objetivo"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_rol_usuario"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
 if new.rol is distinct from old.rol and public.mi_rol()<>'presidente' then
  raise exception 'Solo Presidencia puede asignar o modificar roles del sistema.';
 end if;
 new.updated_at=now();
 return new;
end; $$;


ALTER FUNCTION "public"."proteger_rol_usuario"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_usuario_responsable"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 perform pg_advisory_xact_lock(2048461932);
 if public.tiene_responsabilidad_activa(old.id) and (not new.activo or not exists(select 1 from public.perfiles_acceso p join public.perfil_permisos pp on pp.perfil_id=p.id where p.id=new.perfil_id and p.activo and pp.recurso='avances' and pp.accion='registrar')) then
  raise exception 'Reasigne los objetivos y tareas activos antes de desactivar al usuario o retirar su permiso de registro.';
 end if;
 return new;
end $$;


ALTER FUNCTION "public"."proteger_usuario_responsable"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."puede_acceder_area"("p_area" "uuid", "p_registrar" boolean DEFAULT false) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
 where u.id=auth.uid() and u.activo and p.activo and
 (p.alcance_global or exists(select 1 from public.usuario_acceso_area a where a.usuario_id=u.id and a.area_id=p_area
 and case when p_registrar then a.registrar else a.consultar end)))
$$;


ALTER FUNCTION "public"."puede_acceder_area"("p_area" "uuid", "p_registrar" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."puede_consultar_objetivo"("p_objetivo" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select public.tiene_permiso('objetivos','consultar') and exists (
  select 1 from public.objetivos o where o.id=p_objetivo and (public.puede_acceder_area(o.area_principal_id,false)
   or exists(select 1 from public.objetivo_areas_apoyo oa where oa.objetivo_id=o.id and public.puede_acceder_area(oa.area_id,false)))
 )
$$;


ALTER FUNCTION "public"."puede_consultar_objetivo"("p_objetivo" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."puede_ver_objetivo"("p_objetivo" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
 select public.es_admin() or exists(select 1 from public.objetivos o where o.id=p_objetivo and
 (public.gestiona_area(o.area_principal_id) or exists(select 1 from public.objetivo_areas_apoyo oa where oa.objetivo_id=o.id and public.gestiona_area(oa.area_id))));
$$;


ALTER FUNCTION "public"."puede_ver_objetivo"("p_objetivo" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."reabrir_objetivo"("p_objetivo" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare v_avance numeric;
begin
 if not public.tiene_permiso('objetivos','reabrir') then raise exception 'Sin permiso para reabrir objetivos.'; end if;
 select porcentaje_avance into v_avance from public.objetivos where id=p_objetivo and activo and estado='validado_cerrado' and public.puede_acceder_area(area_principal_id,false) for update;
 if not found then raise exception 'Objetivo no disponible para reapertura.'; end if;
 perform set_config('app.operacion_ejecucion','autorizada',true);
 update public.objetivos set estado='concluido_pendiente_validacion',validado_por=null,validado_en=null where id=p_objetivo;
 perform set_config('app.operacion_ejecucion','',true);
 insert into public.bitacora_avances(objetivo_id,usuario_id,tipo_evento,porcentaje_anterior,porcentaje_nuevo,comentario) values(p_objetivo,auth.uid(),'reapertura',v_avance,v_avance,'Objetivo reabierto');
end $$;


ALTER FUNCTION "public"."reabrir_objetivo"("p_objetivo" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."registrar_avance"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text" DEFAULT NULL::"text", "p_plan_accion" "text" DEFAULT NULL::"text", "p_evidencia_url" "text" DEFAULT NULL::"text", "p_estado" "public"."objective_status" DEFAULT NULL::"public"."objective_status") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('avances','registrar') or not public.puede_consultar_objetivo(p_objetivo) then raise exception 'Sin permiso para registrar avances.'; end if;
 perform 1 from public.objetivos where id=p_objetivo for update;
 if exists(select 1 from public.tareas_objetivo where objetivo_id=p_objetivo) then raise exception 'El avance de este objetivo se calcula con sus tareas.'; end if;
 return public.registrar_avance_manual_legacy(p_objetivo,p_porcentaje,p_horas,p_comentario,p_causa_raiz,p_plan_accion,p_evidencia_url,p_estado);
end $$;


ALTER FUNCTION "public"."registrar_avance"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text", "p_plan_accion" "text", "p_evidencia_url" "text", "p_estado" "public"."objective_status") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."registrar_avance_manual_legacy"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text" DEFAULT NULL::"text", "p_plan_accion" "text" DEFAULT NULL::"text", "p_evidencia_url" "text" DEFAULT NULL::"text", "p_estado" "public"."objective_status" DEFAULT NULL::"public"."objective_status") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare v_old numeric; v_status public.objective_status; v_previous_status public.objective_status; v_log uuid; v_deadline date;
begin
 if not public.tiene_permiso('avances','registrar') then raise exception 'Sin permiso para registrar avances.'; end if;
 if not exists(select 1 from public.objetivos o where o.id=p_objetivo and (public.puede_acceder_area(o.area_principal_id,true) or exists(select 1 from public.objetivo_areas_apoyo oa where oa.objetivo_id=o.id and public.puede_acceder_area(oa.area_id,true)))) then raise exception 'Sin acceso de registro al área.'; end if;
 if p_porcentaje is null or p_porcentaje<0 or p_porcentaje>100 or p_horas is null or p_horas<0 then raise exception 'Datos de avance inválidos.'; end if;
 select porcentaje_avance, fecha_limite, estado into v_old,v_deadline,v_previous_status from public.objetivos where id=p_objetivo and activo=true for update;
 if not found then raise exception 'Objetivo inexistente o inactivo.'; end if;
 if v_previous_status='validado_cerrado' then raise exception 'El objetivo está cerrado. Debe reabrirse antes de registrar avances.'; end if;
 v_status:=coalesce(p_estado,case when p_porcentaje=100 then 'concluido_pendiente_validacion'::public.objective_status when p_porcentaje>0 then 'en_proceso'::public.objective_status else 'no_iniciado'::public.objective_status end);
 if v_status='validado_cerrado' then raise exception 'Solo se puede cerrar mediante validación.'; end if;
 if p_porcentaje=100 and v_status<>'concluido_pendiente_validacion' then raise exception 'Al alcanzar 100%%, debe solicitarse validación.'; end if;
 if v_status='concluido_pendiente_validacion' and p_porcentaje<100 then raise exception 'Para solicitar validación, el avance debe ser 100%%.'; end if;
 if (v_status='en_riesgo' or (current_date>v_deadline and p_porcentaje<100)) and
    (length(trim(coalesce(p_causa_raiz,'')))=0 or length(trim(coalesce(p_plan_accion,'')))=0) then
   raise exception 'En situación de riesgo o vencimiento, causa raíz y plan de acción son obligatorios.';
 end if;
 insert into public.bitacora_avances(objetivo_id,usuario_id,porcentaje_anterior,porcentaje_nuevo,horas_ejecutadas,comentario,causa_raiz,plan_accion,evidencia_url)
 values(p_objetivo,auth.uid(),v_old,p_porcentaje,p_horas,trim(coalesce(p_comentario,'')),nullif(trim(p_causa_raiz),''),nullif(trim(p_plan_accion),''),nullif(trim(p_evidencia_url),'')) returning id into v_log;
 perform set_config('app.operacion_ejecucion','autorizada',true);
 update public.objetivos set porcentaje_avance=p_porcentaje,estado=v_status,
  fecha_finalizacion_real=case when p_porcentaje=100 then coalesce(fecha_finalizacion_real,now()) else null end,updated_at=now() where id=p_objetivo;
 perform set_config('app.operacion_ejecucion','',true);
 return v_log;
end; $$;


ALTER FUNCTION "public"."registrar_avance_manual_legacy"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text", "p_plan_accion" "text", "p_evidencia_url" "text", "p_estado" "public"."objective_status") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."registrar_resultado_restablecimiento"("p_actor" "uuid", "p_usuario" "uuid", "p_exito" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if p_actor is null or p_usuario is null or p_exito is null then raise exception 'Resultado inválido.'; end if;
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion)
 values(p_actor,'usuarios',p_usuario::text,case when p_exito then 'RESTABLECIMIENTO_COMPLETADO' else 'RESTABLECIMIENTO_FALLIDO' end);
end $$;


ALTER FUNCTION "public"."registrar_resultado_restablecimiento"("p_actor" "uuid", "p_usuario" "uuid", "p_exito" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."responsable_habilitado_area"("p_usuario" "uuid", "p_area" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
 join public.usuario_acceso_area a on a.usuario_id=u.id and a.area_id=p_area
 join public.areas ar on ar.id=a.area_id
 where u.id=p_usuario and u.activo and p.activo and ar.activa and a.registrar and exists(select 1 from public.perfil_permisos pp where pp.perfil_id=p.id and pp.recurso='avances' and pp.accion='registrar'))
$$;


ALTER FUNCTION "public"."responsable_habilitado_area"("p_usuario" "uuid", "p_area" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."responsables_area"("p_area" "uuid") RETURNS TABLE("id" "uuid", "nombre" "text")
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('objetivos','consultar') or not public.puede_acceder_area(p_area,false) then raise exception 'Sin acceso al área.'; end if;
 return query select u.id,u.nombre from public.usuarios u where public.responsable_habilitado_area(u.id,p_area) order by u.nombre;
end $$;


ALTER FUNCTION "public"."responsables_area"("p_area" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."tiene_permiso"("p_recurso" "text", "p_accion" "text") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
 join public.perfil_permisos pp on pp.perfil_id=p.id
 where u.id=auth.uid() and u.activo and p.activo and pp.recurso=p_recurso and pp.accion=p_accion
 and exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=u.id))
$$;


ALTER FUNCTION "public"."tiene_permiso"("p_recurso" "text", "p_accion" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."tiene_responsabilidad_activa"("p_usuario" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
 select exists(select 1 from public.objetivos o where o.responsable_id=p_usuario and o.activo and o.estado<>'validado_cerrado') or exists(select 1 from public.tareas_objetivo t join public.objetivos o on o.id=t.objetivo_id where t.responsable_id=p_usuario and o.activo and o.estado<>'validado_cerrado')
$$;


ALTER FUNCTION "public"."tiene_responsabilidad_activa"("p_usuario" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."validar_objetivo"("p_objetivo" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('objetivos','validar') then raise exception 'Sin permiso para validar objetivos.'; end if;
 perform 1 from public.objetivos where id=p_objetivo and activo and estado='concluido_pendiente_validacion' and public.puede_acceder_area(area_principal_id,false) for update;
 if not found then raise exception 'Objetivo no disponible para validación.'; end if;
 perform set_config('app.operacion_ejecucion','autorizada',true);
 update public.objetivos set estado='validado_cerrado',validado_por=auth.uid(),validado_en=now(),porcentaje_avance=100,fecha_finalizacion_real=coalesce(fecha_finalizacion_real,now()) where id=p_objetivo;
 perform set_config('app.operacion_ejecucion','',true);
 insert into public.bitacora_avances(objetivo_id,usuario_id,tipo_evento,porcentaje_anterior,porcentaje_nuevo,comentario) values(p_objetivo,auth.uid(),'validacion',100,100,'Objetivo validado y cerrado');
end $$;


ALTER FUNCTION "public"."validar_objetivo"("p_objetivo" "uuid") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."actas" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "titulo" "text" NOT NULL,
    "fecha_reunion" timestamp with time zone DEFAULT "now"() NOT NULL,
    "periodo_desde" "date" NOT NULL,
    "periodo_hasta" "date" NOT NULL,
    "contenido" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "compromisos" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "generado_por" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "actas_check" CHECK (("periodo_hasta" >= "periodo_desde"))
);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "id" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "titulo" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "fecha_reunion" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "periodo_desde" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "periodo_hasta" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "contenido" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "compromisos" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "generado_por" SET (pg_attver=100987656);
ALTER TABLE ONLY "public"."actas" ALTER COLUMN "created_at" SET (pg_attver=100987656);


ALTER TABLE "public"."actas" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."area_responsables" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "area_id" "uuid" NOT NULL,
    "usuario_id" "uuid" NOT NULL,
    "es_principal" boolean DEFAULT false NOT NULL,
    "asignado_desde" timestamp with time zone DEFAULT "now"() NOT NULL,
    "asignado_hasta" timestamp with time zone,
    "created_by" "uuid"
);
ALTER TABLE ONLY "public"."area_responsables" ALTER COLUMN "id" SET (pg_attver=100816912);
ALTER TABLE ONLY "public"."area_responsables" ALTER COLUMN "area_id" SET (pg_attver=100816912);
ALTER TABLE ONLY "public"."area_responsables" ALTER COLUMN "usuario_id" SET (pg_attver=100816912);
ALTER TABLE ONLY "public"."area_responsables" ALTER COLUMN "es_principal" SET (pg_attver=100816912);
ALTER TABLE ONLY "public"."area_responsables" ALTER COLUMN "asignado_desde" SET (pg_attver=100816912);
ALTER TABLE ONLY "public"."area_responsables" ALTER COLUMN "asignado_hasta" SET (pg_attver=100816912);
ALTER TABLE ONLY "public"."area_responsables" ALTER COLUMN "created_by" SET (pg_attver=100816912);


ALTER TABLE "public"."area_responsables" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."areas" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "nombre" "text" NOT NULL,
    "codigo" "text" NOT NULL,
    "color" "text" DEFAULT '#2878A8'::"text" NOT NULL,
    "descripcion" "text",
    "activa" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "id" SET (pg_attver=100781368);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "nombre" SET (pg_attver=100781368);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "codigo" SET (pg_attver=100781368);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "color" SET (pg_attver=100781368);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "descripcion" SET (pg_attver=100781368);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "activa" SET (pg_attver=100781368);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "created_at" SET (pg_attver=100781368);
ALTER TABLE ONLY "public"."areas" ALTER COLUMN "updated_at" SET (pg_attver=100781368);


ALTER TABLE "public"."areas" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."auditoria_administrativa" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "actor_id" "uuid",
    "entidad" "text" NOT NULL,
    "entidad_id" "text" NOT NULL,
    "accion" "text" NOT NULL,
    "datos_anteriores" "jsonb",
    "datos_nuevos" "jsonb",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "id" SET (pg_attver=101280856);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "actor_id" SET (pg_attver=101280856);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "entidad" SET (pg_attver=101280856);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "entidad_id" SET (pg_attver=101280856);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "accion" SET (pg_attver=101280856);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "datos_anteriores" SET (pg_attver=101280856);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "datos_nuevos" SET (pg_attver=101280856);
ALTER TABLE ONLY "public"."auditoria_administrativa" ALTER COLUMN "created_at" SET (pg_attver=101280856);


ALTER TABLE "public"."auditoria_administrativa" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."bitacora_avances" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "objetivo_id" "uuid" NOT NULL,
    "usuario_id" "uuid" NOT NULL,
    "tipo_evento" "text" DEFAULT 'avance'::"text" NOT NULL,
    "porcentaje_anterior" numeric(5,2),
    "porcentaje_nuevo" numeric(5,2),
    "horas_ejecutadas" numeric(10,2) DEFAULT 0 NOT NULL,
    "comentario" "text" NOT NULL,
    "causa_raiz" "text",
    "plan_accion" "text",
    "evidencia_url" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "bitacora_avances_horas_ejecutadas_check" CHECK (("horas_ejecutadas" >= (0)::numeric))
);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "id" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "objetivo_id" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "usuario_id" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "tipo_evento" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "porcentaje_anterior" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "porcentaje_nuevo" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "horas_ejecutadas" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "comentario" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "causa_raiz" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "plan_accion" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "evidencia_url" SET (pg_attver=100945312);
ALTER TABLE ONLY "public"."bitacora_avances" ALTER COLUMN "created_at" SET (pg_attver=100945312);


ALTER TABLE "public"."bitacora_avances" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."objetivo_areas_apoyo" (
    "objetivo_id" "uuid" NOT NULL,
    "area_id" "uuid" NOT NULL
);
ALTER TABLE ONLY "public"."objetivo_areas_apoyo" ALTER COLUMN "objetivo_id" SET (pg_attver=100918864);
ALTER TABLE ONLY "public"."objetivo_areas_apoyo" ALTER COLUMN "area_id" SET (pg_attver=100918864);


ALTER TABLE "public"."objetivo_areas_apoyo" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."objetivos" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "titulo" "text" NOT NULL,
    "descripcion" "text" NOT NULL,
    "area_principal_id" "uuid" NOT NULL,
    "prioridad" "public"."priority_level" DEFAULT 'media'::"public"."priority_level" NOT NULL,
    "kpi_meta" "text",
    "meta_valor" numeric,
    "meta_unidad" "text",
    "fecha_inicio" "date" NOT NULL,
    "fecha_limite" "date" NOT NULL,
    "porcentaje_avance" numeric(5,2) DEFAULT 0 NOT NULL,
    "estado" "public"."objective_status" DEFAULT 'no_iniciado'::"public"."objective_status" NOT NULL,
    "fecha_finalizacion_real" timestamp with time zone,
    "creado_por" "uuid" NOT NULL,
    "validado_por" "uuid",
    "validado_en" timestamp with time zone,
    "activo" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "responsable_id" "uuid",
    CONSTRAINT "objetivos_check" CHECK (("fecha_limite" >= "fecha_inicio")),
    CONSTRAINT "objetivos_porcentaje_avance_check" CHECK ((("porcentaje_avance" >= (0)::numeric) AND ("porcentaje_avance" <= (100)::numeric)))
);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "id" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "titulo" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "descripcion" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "area_principal_id" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "prioridad" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "kpi_meta" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "meta_valor" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "meta_unidad" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "fecha_inicio" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "fecha_limite" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "porcentaje_avance" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "estado" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "fecha_finalizacion_real" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "creado_por" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "validado_por" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "validado_en" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "activo" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "created_at" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "updated_at" SET (pg_attver=100856736);
ALTER TABLE ONLY "public"."objetivos" ALTER COLUMN "responsable_id" SET (pg_attver=4932520912);


ALTER TABLE "public"."objetivos" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."perfil_permisos" (
    "perfil_id" "uuid" NOT NULL,
    "recurso" "text" NOT NULL,
    "accion" "text" NOT NULL,
    CONSTRAINT "perfil_permisos_accion_check" CHECK (("accion" = ANY (ARRAY['consultar'::"text", 'crear'::"text", 'editar'::"text", 'retirar'::"text", 'registrar'::"text", 'validar'::"text", 'reabrir'::"text", 'administrar'::"text"]))),
    CONSTRAINT "perfil_permisos_recurso_check" CHECK (("recurso" = ANY (ARRAY['objetivos'::"text", 'avances'::"text", 'actas'::"text", 'areas'::"text", 'usuarios'::"text", 'perfiles'::"text", 'auditoria'::"text"])))
);
ALTER TABLE ONLY "public"."perfil_permisos" ALTER COLUMN "perfil_id" SET (pg_attver=4026636048);
ALTER TABLE ONLY "public"."perfil_permisos" ALTER COLUMN "recurso" SET (pg_attver=4026636048);
ALTER TABLE ONLY "public"."perfil_permisos" ALTER COLUMN "accion" SET (pg_attver=4026636048);


ALTER TABLE "public"."perfil_permisos" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."perfiles_acceso" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "nombre" "text" NOT NULL,
    "alcance_global" boolean DEFAULT false NOT NULL,
    "es_administrador" boolean DEFAULT false NOT NULL,
    "activo" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);
ALTER TABLE ONLY "public"."perfiles_acceso" ALTER COLUMN "id" SET (pg_attver=4026582160);
ALTER TABLE ONLY "public"."perfiles_acceso" ALTER COLUMN "nombre" SET (pg_attver=4026582160);
ALTER TABLE ONLY "public"."perfiles_acceso" ALTER COLUMN "alcance_global" SET (pg_attver=4026582160);
ALTER TABLE ONLY "public"."perfiles_acceso" ALTER COLUMN "es_administrador" SET (pg_attver=4026582160);
ALTER TABLE ONLY "public"."perfiles_acceso" ALTER COLUMN "activo" SET (pg_attver=4026582160);
ALTER TABLE ONLY "public"."perfiles_acceso" ALTER COLUMN "created_at" SET (pg_attver=4026582160);


ALTER TABLE "public"."perfiles_acceso" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."tareas_objetivo" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "objetivo_id" "uuid" NOT NULL,
    "titulo" "text" NOT NULL,
    "descripcion" "text" DEFAULT ''::"text" NOT NULL,
    "responsable_id" "uuid" NOT NULL,
    "fecha_limite" "date" NOT NULL,
    "estado" "text" DEFAULT 'pendiente'::"text" NOT NULL,
    "causa" "text",
    "plan_accion" "text",
    "evidencia_url" "text",
    "creado_por" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "tareas_objetivo_check" CHECK ((("estado" <> 'bloqueada'::"text") OR (("length"(TRIM(BOTH FROM COALESCE("causa", ''::"text"))) > 0) AND ("length"(TRIM(BOTH FROM COALESCE("plan_accion", ''::"text"))) > 0)))),
    CONSTRAINT "tareas_objetivo_estado_check" CHECK (("estado" = ANY (ARRAY['pendiente'::"text", 'en_proceso'::"text", 'bloqueada'::"text", 'completada'::"text"]))),
    CONSTRAINT "tareas_objetivo_titulo_check" CHECK ((("length"(TRIM(BOTH FROM "titulo")) >= 1) AND ("length"(TRIM(BOTH FROM "titulo")) <= 200)))
);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "id" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "objetivo_id" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "titulo" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "descripcion" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "responsable_id" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "fecha_limite" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "estado" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "causa" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "plan_accion" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "evidencia_url" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "creado_por" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "created_at" SET (pg_attver=4932573072);
ALTER TABLE ONLY "public"."tareas_objetivo" ALTER COLUMN "updated_at" SET (pg_attver=4932573072);


ALTER TABLE "public"."tareas_objetivo" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."usuario_acceso_area" (
    "usuario_id" "uuid" NOT NULL,
    "area_id" "uuid" NOT NULL,
    "consultar" boolean DEFAULT true NOT NULL,
    "registrar" boolean DEFAULT false NOT NULL,
    CONSTRAINT "usuario_acceso_area_check" CHECK (((NOT "registrar") OR "consultar"))
);
ALTER TABLE ONLY "public"."usuario_acceso_area" ALTER COLUMN "usuario_id" SET (pg_attver=4026688472);
ALTER TABLE ONLY "public"."usuario_acceso_area" ALTER COLUMN "area_id" SET (pg_attver=4026688472);
ALTER TABLE ONLY "public"."usuario_acceso_area" ALTER COLUMN "consultar" SET (pg_attver=4026688472);
ALTER TABLE ONLY "public"."usuario_acceso_area" ALTER COLUMN "registrar" SET (pg_attver=4026688472);


ALTER TABLE "public"."usuario_acceso_area" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."usuarios" (
    "id" "uuid" NOT NULL,
    "nombre" "text" NOT NULL,
    "email" "text" NOT NULL,
    "rol" "public"."app_role" DEFAULT 'jefe_area'::"public"."app_role" NOT NULL,
    "activo" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "perfil_id" "uuid" NOT NULL,
    "contrasena_temporal" boolean DEFAULT false NOT NULL
);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "id" SET (pg_attver=100709400);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "nombre" SET (pg_attver=100709400);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "email" SET (pg_attver=100709400);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "rol" SET (pg_attver=100709400);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "activo" SET (pg_attver=100709400);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "created_at" SET (pg_attver=100709400);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "updated_at" SET (pg_attver=100709400);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "perfil_id" SET (pg_attver=4026672808);
ALTER TABLE ONLY "public"."usuarios" ALTER COLUMN "contrasena_temporal" SET (pg_attver=4378853944);


ALTER TABLE "public"."usuarios" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."v_objetivos_metricas" AS
SELECT
    NULL::"uuid" AS "id",
    NULL::"text" AS "titulo",
    NULL::"text" AS "descripcion",
    NULL::"uuid" AS "area_principal_id",
    NULL::"public"."priority_level" AS "prioridad",
    NULL::"text" AS "kpi_meta",
    NULL::numeric AS "meta_valor",
    NULL::"text" AS "meta_unidad",
    NULL::"date" AS "fecha_inicio",
    NULL::"date" AS "fecha_limite",
    NULL::numeric(5,2) AS "porcentaje_avance",
    NULL::"public"."objective_status" AS "estado",
    NULL::timestamp with time zone AS "fecha_finalizacion_real",
    NULL::"uuid" AS "creado_por",
    NULL::"uuid" AS "validado_por",
    NULL::timestamp with time zone AS "validado_en",
    NULL::boolean AS "activo",
    NULL::timestamp with time zone AS "created_at",
    NULL::timestamp with time zone AS "updated_at",
    NULL::"text" AS "area_nombre",
    NULL::"text" AS "area_codigo",
    NULL::"text" AS "area_color",
    NULL::numeric AS "dias_estimados",
    NULL::numeric AS "horas_ejecutadas",
    NULL::numeric AS "dias_transcurridos",
    NULL::timestamp with time zone AS "ultima_actualizacion",
    NULL::"text" AS "semaforo",
    NULL::numeric AS "desviacion_dias",
    NULL::numeric AS "eficiencia_tiempo_pct";


ALTER VIEW "public"."v_objetivos_metricas" OWNER TO "postgres";


ALTER TABLE ONLY "public"."actas"
    ADD CONSTRAINT "actas_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."area_responsables"
    ADD CONSTRAINT "area_responsables_area_id_usuario_id_asignado_desde_key" UNIQUE ("area_id", "usuario_id", "asignado_desde");



ALTER TABLE ONLY "public"."area_responsables"
    ADD CONSTRAINT "area_responsables_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."areas"
    ADD CONSTRAINT "areas_codigo_key" UNIQUE ("codigo");



ALTER TABLE ONLY "public"."areas"
    ADD CONSTRAINT "areas_nombre_key" UNIQUE ("nombre");



ALTER TABLE ONLY "public"."areas"
    ADD CONSTRAINT "areas_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."auditoria_administrativa"
    ADD CONSTRAINT "auditoria_administrativa_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."bitacora_avances"
    ADD CONSTRAINT "bitacora_avances_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."objetivo_areas_apoyo"
    ADD CONSTRAINT "objetivo_areas_apoyo_pkey" PRIMARY KEY ("objetivo_id", "area_id");



ALTER TABLE ONLY "public"."objetivos"
    ADD CONSTRAINT "objetivos_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."perfil_permisos"
    ADD CONSTRAINT "perfil_permisos_pkey" PRIMARY KEY ("perfil_id", "recurso", "accion");



ALTER TABLE ONLY "public"."perfiles_acceso"
    ADD CONSTRAINT "perfiles_acceso_nombre_key" UNIQUE ("nombre");



ALTER TABLE ONLY "public"."perfiles_acceso"
    ADD CONSTRAINT "perfiles_acceso_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."tareas_objetivo"
    ADD CONSTRAINT "tareas_objetivo_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."usuario_acceso_area"
    ADD CONSTRAINT "usuario_acceso_area_pkey" PRIMARY KEY ("usuario_id", "area_id");



ALTER TABLE ONLY "public"."usuarios"
    ADD CONSTRAINT "usuarios_email_key" UNIQUE ("email");



ALTER TABLE ONLY "public"."usuarios"
    ADD CONSTRAINT "usuarios_pkey" PRIMARY KEY ("id");



CREATE UNIQUE INDEX "one_active_primary_per_area" ON "public"."area_responsables" USING "btree" ("area_id") WHERE ("es_principal" AND ("asignado_hasta" IS NULL));



CREATE INDEX "tareas_objetivo_objetivo_idx" ON "public"."tareas_objetivo" USING "btree" ("objetivo_id");



CREATE INDEX "tareas_objetivo_responsable_idx" ON "public"."tareas_objetivo" USING "btree" ("responsable_id");



CREATE OR REPLACE VIEW "public"."v_objetivos_metricas" WITH ("security_invoker"='true') AS
 SELECT "o"."id",
    "o"."titulo",
    "o"."descripcion",
    "o"."area_principal_id",
    "o"."prioridad",
    "o"."kpi_meta",
    "o"."meta_valor",
    "o"."meta_unidad",
    "o"."fecha_inicio",
    "o"."fecha_limite",
    "o"."porcentaje_avance",
    "o"."estado",
    "o"."fecha_finalizacion_real",
    "o"."creado_por",
    "o"."validado_por",
    "o"."validado_en",
    "o"."activo",
    "o"."created_at",
    "o"."updated_at",
    "a"."nombre" AS "area_nombre",
    "a"."codigo" AS "area_codigo",
    "a"."color" AS "area_color",
    (GREATEST(0, ("o"."fecha_limite" - "o"."fecha_inicio")))::numeric AS "dias_estimados",
    "round"(COALESCE("sum"("b"."horas_ejecutadas"), (0)::numeric), 2) AS "horas_ejecutadas",
        CASE
            WHEN ("o"."fecha_finalizacion_real" IS NOT NULL) THEN "round"((EXTRACT("epoch" FROM ((("o"."fecha_finalizacion_real")::"date")::timestamp without time zone - ("o"."fecha_inicio")::timestamp without time zone)) / (86400)::numeric), 2)
            ELSE "round"((EXTRACT("epoch" FROM ("now"() - (("o"."fecha_inicio")::timestamp without time zone)::timestamp with time zone)) / (86400)::numeric), 2)
        END AS "dias_transcurridos",
    "max"("b"."created_at") AS "ultima_actualizacion",
        CASE
            WHEN ("o"."fecha_finalizacion_real" IS NOT NULL) THEN
            CASE
                WHEN ((EXTRACT("epoch" FROM ((("o"."fecha_finalizacion_real")::"date")::timestamp without time zone - ("o"."fecha_inicio")::timestamp without time zone)) / (86400)::numeric) <= (GREATEST(1, ("o"."fecha_limite" - "o"."fecha_inicio")))::numeric) THEN 'verde'::"text"
                ELSE 'rojo'::"text"
            END
            WHEN (CURRENT_DATE > "o"."fecha_limite") THEN 'rojo'::"text"
            WHEN (("max"("b"."created_at") < ("now"() - '7 days'::interval)) OR (("max"("b"."created_at") IS NULL) AND ("o"."created_at" < ("now"() - '7 days'::interval)))) THEN 'amarillo'::"text"
            WHEN ("o"."porcentaje_avance" < (GREATEST((0)::numeric, LEAST((100)::numeric, ((((CURRENT_DATE - "o"."fecha_inicio"))::numeric / (NULLIF(("o"."fecha_limite" - "o"."fecha_inicio"), 0))::numeric) * (100)::numeric))) - (15)::numeric)) THEN 'amarillo'::"text"
            ELSE 'verde'::"text"
        END AS "semaforo",
    (
        CASE
            WHEN ("o"."fecha_finalizacion_real" IS NOT NULL) THEN "round"((EXTRACT("epoch" FROM ((("o"."fecha_finalizacion_real")::"date")::timestamp without time zone - ("o"."fecha_inicio")::timestamp without time zone)) / (86400)::numeric), 2)
            ELSE "round"((EXTRACT("epoch" FROM ("now"() - (("o"."fecha_inicio")::timestamp without time zone)::timestamp with time zone)) / (86400)::numeric), 2)
        END - (GREATEST(1, ("o"."fecha_limite" - "o"."fecha_inicio")))::numeric) AS "desviacion_dias",
        CASE
            WHEN (
            CASE
                WHEN ("o"."fecha_finalizacion_real" IS NOT NULL) THEN (EXTRACT("epoch" FROM ((("o"."fecha_finalizacion_real")::"date")::timestamp without time zone - ("o"."fecha_inicio")::timestamp without time zone)) / (86400)::numeric)
                ELSE (EXTRACT("epoch" FROM ("now"() - (("o"."fecha_inicio")::timestamp without time zone)::timestamp with time zone)) / (86400)::numeric)
            END <= (0)::numeric) THEN NULL::numeric
            ELSE "round"((((GREATEST(1, ("o"."fecha_limite" - "o"."fecha_inicio")))::numeric / NULLIF(
            CASE
                WHEN ("o"."fecha_finalizacion_real" IS NOT NULL) THEN (EXTRACT("epoch" FROM ((("o"."fecha_finalizacion_real")::"date")::timestamp without time zone - ("o"."fecha_inicio")::timestamp without time zone)) / (86400)::numeric)
                ELSE (EXTRACT("epoch" FROM ("now"() - (("o"."fecha_inicio")::timestamp without time zone)::timestamp with time zone)) / (86400)::numeric)
            END, (0)::numeric)) * (100)::numeric), 2)
        END AS "eficiencia_tiempo_pct"
   FROM (("public"."objetivos" "o"
     JOIN "public"."areas" "a" ON (("a"."id" = "o"."area_principal_id")))
     LEFT JOIN "public"."bitacora_avances" "b" ON (("b"."objetivo_id" = "o"."id")))
  GROUP BY "o"."id", "a"."id";



CREATE OR REPLACE TRIGGER "acceso_proteger_responsable" BEFORE DELETE OR UPDATE ON "public"."usuario_acceso_area" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_acceso_responsable"();



CREATE OR REPLACE TRIGGER "area_responsables_inmutables" BEFORE DELETE OR UPDATE ON "public"."area_responsables" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_historial_asignacion"();



CREATE OR REPLACE TRIGGER "auditoria_accesos_area" AFTER INSERT OR DELETE OR UPDATE ON "public"."usuario_acceso_area" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_acceso_perfiles"();



CREATE OR REPLACE TRIGGER "auditoria_actas" AFTER INSERT OR DELETE OR UPDATE ON "public"."actas" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_cambio_administrativo"();



CREATE OR REPLACE TRIGGER "auditoria_areas" AFTER INSERT OR UPDATE ON "public"."areas" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_cambio_administrativo"();



CREATE OR REPLACE TRIGGER "auditoria_asignaciones" AFTER INSERT OR UPDATE ON "public"."area_responsables" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_cambio_administrativo"();



CREATE OR REPLACE TRIGGER "auditoria_objetivos" AFTER INSERT OR DELETE OR UPDATE ON "public"."objetivos" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_cambio_administrativo"();



CREATE OR REPLACE TRIGGER "auditoria_perfiles" AFTER INSERT OR DELETE OR UPDATE ON "public"."perfiles_acceso" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_acceso_perfiles"();



CREATE OR REPLACE TRIGGER "auditoria_permisos" AFTER INSERT OR DELETE OR UPDATE ON "public"."perfil_permisos" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_acceso_perfiles"();



CREATE OR REPLACE TRIGGER "auditoria_solo_append" BEFORE DELETE OR UPDATE ON "public"."auditoria_administrativa" FOR EACH ROW EXECUTE FUNCTION "public"."bloquear_edicion_auditoria"();



CREATE OR REPLACE TRIGGER "auditoria_tareas" AFTER INSERT OR UPDATE ON "public"."tareas_objetivo" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_acceso_perfiles"();



CREATE OR REPLACE TRIGGER "auditoria_usuarios" AFTER INSERT OR UPDATE ON "public"."usuarios" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_cambio_administrativo"();



CREATE OR REPLACE TRIGGER "bitacora_no_update" BEFORE DELETE OR UPDATE ON "public"."bitacora_avances" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_bitacora"();



CREATE OR REPLACE TRIGGER "objetivos_auditoria" AFTER INSERT OR UPDATE ON "public"."objetivos" FOR EACH ROW EXECUTE FUNCTION "public"."auditar_objetivo"();



CREATE OR REPLACE TRIGGER "objetivos_proteger_alta" BEFORE INSERT ON "public"."objetivos" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_objetivo_nuevo"();



CREATE OR REPLACE TRIGGER "objetivos_proteger_plan" BEFORE UPDATE ON "public"."objetivos" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_planificacion"();



CREATE OR REPLACE TRIGGER "objetivos_responsable" BEFORE INSERT OR UPDATE OF "responsable_id", "area_principal_id" ON "public"."objetivos" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_responsable_objetivo"();



CREATE OR REPLACE TRIGGER "perfil_proteger_responsables" BEFORE UPDATE OF "activo" ON "public"."perfiles_acceso" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_perfil_responsable"();



CREATE OR REPLACE TRIGGER "perfiles_bloqueo_admin" BEFORE DELETE OR UPDATE ON "public"."perfiles_acceso" FOR EACH ROW EXECUTE FUNCTION "public"."bloquear_guardia_admin"();



CREATE OR REPLACE TRIGGER "perfiles_guardia_admin" AFTER DELETE OR UPDATE ON "public"."perfiles_acceso" FOR EACH ROW EXECUTE FUNCTION "public"."comprobar_guardia_admin"();



CREATE OR REPLACE TRIGGER "permiso_proteger_responsables" BEFORE DELETE ON "public"."perfil_permisos" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_perfil_responsable"();



CREATE OR REPLACE TRIGGER "permisos_bloqueo_admin" BEFORE DELETE OR UPDATE ON "public"."perfil_permisos" FOR EACH ROW EXECUTE FUNCTION "public"."bloquear_guardia_admin"();



CREATE OR REPLACE TRIGGER "permisos_guardia_admin" AFTER DELETE OR UPDATE ON "public"."perfil_permisos" FOR EACH ROW EXECUTE FUNCTION "public"."comprobar_guardia_admin"();



CREATE OR REPLACE TRIGGER "usuario_proteger_responsable" BEFORE UPDATE OF "activo", "perfil_id" ON "public"."usuarios" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_usuario_responsable"();



CREATE OR REPLACE TRIGGER "usuarios_bloqueo_admin" BEFORE DELETE OR UPDATE ON "public"."usuarios" FOR EACH ROW EXECUTE FUNCTION "public"."bloquear_guardia_admin"();



CREATE OR REPLACE TRIGGER "usuarios_guardia_admin" AFTER DELETE OR UPDATE ON "public"."usuarios" FOR EACH ROW EXECUTE FUNCTION "public"."comprobar_guardia_admin"();



CREATE OR REPLACE TRIGGER "usuarios_proteger_rol" BEFORE UPDATE ON "public"."usuarios" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_rol_usuario"();



ALTER TABLE ONLY "public"."actas"
    ADD CONSTRAINT "actas_generado_por_fkey" FOREIGN KEY ("generado_por") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."area_responsables"
    ADD CONSTRAINT "area_responsables_area_id_fkey" FOREIGN KEY ("area_id") REFERENCES "public"."areas"("id");



ALTER TABLE ONLY "public"."area_responsables"
    ADD CONSTRAINT "area_responsables_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."area_responsables"
    ADD CONSTRAINT "area_responsables_usuario_id_fkey" FOREIGN KEY ("usuario_id") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."auditoria_administrativa"
    ADD CONSTRAINT "auditoria_administrativa_actor_id_fkey" FOREIGN KEY ("actor_id") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."bitacora_avances"
    ADD CONSTRAINT "bitacora_avances_objetivo_id_fkey" FOREIGN KEY ("objetivo_id") REFERENCES "public"."objetivos"("id");



ALTER TABLE ONLY "public"."bitacora_avances"
    ADD CONSTRAINT "bitacora_avances_usuario_id_fkey" FOREIGN KEY ("usuario_id") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."objetivo_areas_apoyo"
    ADD CONSTRAINT "objetivo_areas_apoyo_area_id_fkey" FOREIGN KEY ("area_id") REFERENCES "public"."areas"("id");



ALTER TABLE ONLY "public"."objetivo_areas_apoyo"
    ADD CONSTRAINT "objetivo_areas_apoyo_objetivo_id_fkey" FOREIGN KEY ("objetivo_id") REFERENCES "public"."objetivos"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."objetivos"
    ADD CONSTRAINT "objetivos_area_principal_id_fkey" FOREIGN KEY ("area_principal_id") REFERENCES "public"."areas"("id");



ALTER TABLE ONLY "public"."objetivos"
    ADD CONSTRAINT "objetivos_creado_por_fkey" FOREIGN KEY ("creado_por") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."objetivos"
    ADD CONSTRAINT "objetivos_responsable_id_fkey" FOREIGN KEY ("responsable_id") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."objetivos"
    ADD CONSTRAINT "objetivos_validado_por_fkey" FOREIGN KEY ("validado_por") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."perfil_permisos"
    ADD CONSTRAINT "perfil_permisos_perfil_id_fkey" FOREIGN KEY ("perfil_id") REFERENCES "public"."perfiles_acceso"("id");



ALTER TABLE ONLY "public"."tareas_objetivo"
    ADD CONSTRAINT "tareas_objetivo_creado_por_fkey" FOREIGN KEY ("creado_por") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."tareas_objetivo"
    ADD CONSTRAINT "tareas_objetivo_objetivo_id_fkey" FOREIGN KEY ("objetivo_id") REFERENCES "public"."objetivos"("id");



ALTER TABLE ONLY "public"."tareas_objetivo"
    ADD CONSTRAINT "tareas_objetivo_responsable_id_fkey" FOREIGN KEY ("responsable_id") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."usuario_acceso_area"
    ADD CONSTRAINT "usuario_acceso_area_area_id_fkey" FOREIGN KEY ("area_id") REFERENCES "public"."areas"("id");



ALTER TABLE ONLY "public"."usuario_acceso_area"
    ADD CONSTRAINT "usuario_acceso_area_usuario_id_fkey" FOREIGN KEY ("usuario_id") REFERENCES "public"."usuarios"("id");



ALTER TABLE ONLY "public"."usuarios"
    ADD CONSTRAINT "usuarios_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."usuarios"
    ADD CONSTRAINT "usuarios_perfil_id_fkey" FOREIGN KEY ("perfil_id") REFERENCES "public"."perfiles_acceso"("id");



CREATE POLICY "acceso_area_read" ON "public"."usuario_acceso_area" FOR SELECT TO "authenticated" USING ((("usuario_id" = "auth"."uid"()) OR "public"."tiene_permiso"('usuarios'::"text", 'consultar'::"text")));



ALTER TABLE "public"."actas" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "actas_insertar" ON "public"."actas" FOR INSERT TO "authenticated" WITH CHECK (("public"."tiene_permiso"('actas'::"text", 'crear'::"text") AND "public"."alcance_global"() AND ("generado_por" = "auth"."uid"())));



CREATE POLICY "actas_lectura" ON "public"."actas" FOR SELECT TO "authenticated" USING (("public"."tiene_permiso"('actas'::"text", 'consultar'::"text") AND "public"."alcance_global"()));



CREATE POLICY "apoyo_lectura" ON "public"."objetivo_areas_apoyo" FOR SELECT TO "authenticated" USING ("public"."puede_consultar_objetivo"("objetivo_id"));



ALTER TABLE "public"."area_responsables" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."areas" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "areas_actualizar" ON "public"."areas" FOR UPDATE TO "authenticated" USING ("public"."tiene_permiso"('areas'::"text", 'administrar'::"text")) WITH CHECK ("public"."tiene_permiso"('areas'::"text", 'administrar'::"text"));



CREATE POLICY "areas_insertar" ON "public"."areas" FOR INSERT TO "authenticated" WITH CHECK ("public"."tiene_permiso"('areas'::"text", 'administrar'::"text"));



CREATE POLICY "areas_lectura" ON "public"."areas" FOR SELECT TO "authenticated" USING (("public"."tiene_permiso"('areas'::"text", 'consultar'::"text") OR "public"."puede_acceder_area"("id", false) OR "public"."area_principal_visible_por_apoyo"("id")));



ALTER TABLE "public"."auditoria_administrativa" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "auditoria_lectura" ON "public"."auditoria_administrativa" FOR SELECT TO "authenticated" USING ("public"."tiene_permiso"('auditoria'::"text", 'consultar'::"text"));



ALTER TABLE "public"."bitacora_avances" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "bitacora_lectura" ON "public"."bitacora_avances" FOR SELECT TO "authenticated" USING (("public"."tiene_permiso"('avances'::"text", 'consultar'::"text") AND "public"."puede_consultar_objetivo"("objetivo_id")));



ALTER TABLE "public"."objetivo_areas_apoyo" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."objetivos" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "objetivos_actualizar" ON "public"."objetivos" FOR UPDATE TO "authenticated" USING (("public"."tiene_permiso"('objetivos'::"text", 'editar'::"text") AND "public"."puede_acceder_area"("area_principal_id", false))) WITH CHECK (("public"."tiene_permiso"('objetivos'::"text", 'editar'::"text") AND "public"."puede_acceder_area"("area_principal_id", false)));



CREATE POLICY "objetivos_insertar" ON "public"."objetivos" FOR INSERT TO "authenticated" WITH CHECK (("public"."tiene_permiso"('objetivos'::"text", 'crear'::"text") AND ("creado_por" = "auth"."uid"()) AND "public"."puede_acceder_area"("area_principal_id", false)));



CREATE POLICY "objetivos_lectura" ON "public"."objetivos" FOR SELECT TO "authenticated" USING ("public"."puede_consultar_objetivo"("id"));



ALTER TABLE "public"."perfil_permisos" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."perfiles_acceso" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "perfiles_read" ON "public"."perfiles_acceso" FOR SELECT TO "authenticated" USING ((("id" = ( SELECT "usuarios"."perfil_id"
   FROM "public"."usuarios"
  WHERE ("usuarios"."id" = "auth"."uid"()))) OR "public"."tiene_permiso"('perfiles'::"text", 'consultar'::"text")));



CREATE POLICY "permisos_read" ON "public"."perfil_permisos" FOR SELECT TO "authenticated" USING ((("perfil_id" = ( SELECT "usuarios"."perfil_id"
   FROM "public"."usuarios"
  WHERE ("usuarios"."id" = "auth"."uid"()))) OR "public"."tiene_permiso"('perfiles'::"text", 'consultar'::"text")));



CREATE POLICY "responsables_lectura" ON "public"."area_responsables" FOR SELECT TO "authenticated" USING (("public"."tiene_permiso"('usuarios'::"text", 'consultar'::"text") OR ("usuario_id" = "auth"."uid"())));



CREATE POLICY "tareas_consultar" ON "public"."tareas_objetivo" FOR SELECT TO "authenticated" USING ("public"."puede_consultar_objetivo"("objetivo_id"));



ALTER TABLE "public"."tareas_objetivo" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."usuario_acceso_area" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."usuarios" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "usuarios_lectura" ON "public"."usuarios" FOR SELECT TO "authenticated" USING ((("id" = "auth"."uid"()) OR "public"."tiene_permiso"('usuarios'::"text", 'consultar'::"text")));



GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";
GRANT USAGE ON SCHEMA "public" TO "supabase_auth_admin";



REVOKE ALL ON FUNCTION "public"."actualizar_perfil_acceso"("p_perfil" "uuid", "p_nombre" "text", "p_global" boolean, "p_activo" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."actualizar_perfil_acceso"("p_perfil" "uuid", "p_nombre" "text", "p_global" boolean, "p_activo" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."actualizar_perfil_acceso"("p_perfil" "uuid", "p_nombre" "text", "p_global" boolean, "p_activo" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."alcance_global"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."alcance_global"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."alcance_global"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."area_principal_visible_por_apoyo"("p_area" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."area_principal_visible_por_apoyo"("p_area" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."area_principal_visible_por_apoyo"("p_area" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."auditar_acceso_perfiles"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."auditar_acceso_perfiles"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."auditar_cambio_administrativo"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."auditar_cambio_administrativo"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."auditar_objetivo"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."auditar_objetivo"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."bloquear_correos_auth"("event" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."bloquear_correos_auth"("event" "jsonb") TO "supabase_auth_admin";



REVOKE ALL ON FUNCTION "public"."bloquear_edicion_auditoria"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."bloquear_edicion_auditoria"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."bloquear_guardia_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."bloquear_guardia_admin"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."cambiar_perfil_usuario"("p_usuario" "uuid", "p_perfil" "uuid", "p_activo" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cambiar_perfil_usuario"("p_usuario" "uuid", "p_perfil" "uuid", "p_activo" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."cambiar_perfil_usuario"("p_usuario" "uuid", "p_perfil" "uuid", "p_activo" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."comprobar_guardia_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."comprobar_guardia_admin"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."configurar_usuario_creado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."configurar_usuario_creado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") TO "authenticated";
GRANT ALL ON FUNCTION "public"."configurar_usuario_creado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") TO "service_role";



REVOKE ALL ON FUNCTION "public"."configurar_usuario_invitado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."configurar_usuario_invitado"("p_usuario" "uuid", "p_perfil" "uuid", "p_accesos" "jsonb") TO "service_role";



REVOKE ALL ON FUNCTION "public"."crear_perfil_acceso"("p_nombre" "text", "p_global" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."crear_perfil_acceso"("p_nombre" "text", "p_global" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."crear_perfil_acceso"("p_nombre" "text", "p_global" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."definir_acceso_area"("p_usuario" "uuid", "p_area" "uuid", "p_consultar" boolean, "p_registrar" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."definir_acceso_area"("p_usuario" "uuid", "p_area" "uuid", "p_consultar" boolean, "p_registrar" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."definir_acceso_area"("p_usuario" "uuid", "p_area" "uuid", "p_consultar" boolean, "p_registrar" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."definir_permiso_perfil"("p_perfil" "uuid", "p_recurso" "text", "p_accion" "text", "p_habilitado" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."definir_permiso_perfil"("p_perfil" "uuid", "p_recurso" "text", "p_accion" "text", "p_habilitado" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."definir_permiso_perfil"("p_perfil" "uuid", "p_recurso" "text", "p_accion" "text", "p_habilitado" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."es_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."es_admin"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."es_admin"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."gestiona_area"("p_area" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."gestiona_area"("p_area" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gestiona_area"("p_area" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."guardar_tarea"("p_objetivo" "uuid", "p_tarea" "uuid", "p_titulo" "text", "p_descripcion" "text", "p_responsable" "uuid", "p_fecha" "date", "p_estado" "text", "p_causa" "text", "p_plan" "text", "p_evidencia" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guardar_tarea"("p_objetivo" "uuid", "p_tarea" "uuid", "p_titulo" "text", "p_descripcion" "text", "p_responsable" "uuid", "p_fecha" "date", "p_estado" "text", "p_causa" "text", "p_plan" "text", "p_evidencia" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."guardar_tarea"("p_objetivo" "uuid", "p_tarea" "uuid", "p_titulo" "text", "p_descripcion" "text", "p_responsable" "uuid", "p_fecha" "date", "p_estado" "text", "p_causa" "text", "p_plan" "text", "p_evidencia" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."handle_new_user"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."hay_administrador_operativo"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."hay_administrador_operativo"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."historial_objetivo"("p_objetivo" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."historial_objetivo"("p_objetivo" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."historial_objetivo"("p_objetivo" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."historial_tareas_objetivo"("p_objetivo" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."historial_tareas_objetivo"("p_objetivo" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."historial_tareas_objetivo"("p_objetivo" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."marcar_contrasena_actualizada"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."marcar_contrasena_actualizada"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."marcar_contrasena_actualizada"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."mi_rol"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."mi_rol"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."mi_rol"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."preparar_restablecimiento"("p_usuario" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."preparar_restablecimiento"("p_usuario" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."preparar_restablecimiento"("p_usuario" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_acceso_responsable"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_acceso_responsable"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."proteger_acceso_responsable"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_bitacora"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_bitacora"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_historial_asignacion"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_historial_asignacion"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_objetivo_nuevo"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_objetivo_nuevo"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_perfil_responsable"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_perfil_responsable"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."proteger_perfil_responsable"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_planificacion"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_planificacion"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_responsable_objetivo"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_responsable_objetivo"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."proteger_responsable_objetivo"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_rol_usuario"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_rol_usuario"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."proteger_usuario_responsable"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."proteger_usuario_responsable"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."proteger_usuario_responsable"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."puede_acceder_area"("p_area" "uuid", "p_registrar" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."puede_acceder_area"("p_area" "uuid", "p_registrar" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."puede_acceder_area"("p_area" "uuid", "p_registrar" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."puede_consultar_objetivo"("p_objetivo" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."puede_consultar_objetivo"("p_objetivo" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."puede_consultar_objetivo"("p_objetivo" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."puede_ver_objetivo"("p_objetivo" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."puede_ver_objetivo"("p_objetivo" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."puede_ver_objetivo"("p_objetivo" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."reabrir_objetivo"("p_objetivo" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."reabrir_objetivo"("p_objetivo" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."reabrir_objetivo"("p_objetivo" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."registrar_avance"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text", "p_plan_accion" "text", "p_evidencia_url" "text", "p_estado" "public"."objective_status") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."registrar_avance"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text", "p_plan_accion" "text", "p_evidencia_url" "text", "p_estado" "public"."objective_status") TO "authenticated";
GRANT ALL ON FUNCTION "public"."registrar_avance"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text", "p_plan_accion" "text", "p_evidencia_url" "text", "p_estado" "public"."objective_status") TO "service_role";



REVOKE ALL ON FUNCTION "public"."registrar_avance_manual_legacy"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text", "p_plan_accion" "text", "p_evidencia_url" "text", "p_estado" "public"."objective_status") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."registrar_avance_manual_legacy"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text", "p_plan_accion" "text", "p_evidencia_url" "text", "p_estado" "public"."objective_status") TO "service_role";



REVOKE ALL ON FUNCTION "public"."registrar_resultado_restablecimiento"("p_actor" "uuid", "p_usuario" "uuid", "p_exito" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."registrar_resultado_restablecimiento"("p_actor" "uuid", "p_usuario" "uuid", "p_exito" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."responsable_habilitado_area"("p_usuario" "uuid", "p_area" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."responsable_habilitado_area"("p_usuario" "uuid", "p_area" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."responsable_habilitado_area"("p_usuario" "uuid", "p_area" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."responsables_area"("p_area" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."responsables_area"("p_area" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."responsables_area"("p_area" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."tiene_permiso"("p_recurso" "text", "p_accion" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."tiene_permiso"("p_recurso" "text", "p_accion" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."tiene_permiso"("p_recurso" "text", "p_accion" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."tiene_responsabilidad_activa"("p_usuario" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."tiene_responsabilidad_activa"("p_usuario" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."tiene_responsabilidad_activa"("p_usuario" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."validar_objetivo"("p_objetivo" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."validar_objetivo"("p_objetivo" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."validar_objetivo"("p_objetivo" "uuid") TO "service_role";



GRANT ALL ON TABLE "public"."actas" TO "service_role";
GRANT SELECT,INSERT ON TABLE "public"."actas" TO "authenticated";



GRANT ALL ON TABLE "public"."area_responsables" TO "service_role";
GRANT SELECT ON TABLE "public"."area_responsables" TO "authenticated";



GRANT ALL ON TABLE "public"."areas" TO "service_role";
GRANT SELECT,INSERT ON TABLE "public"."areas" TO "authenticated";



GRANT UPDATE("nombre") ON TABLE "public"."areas" TO "authenticated";



GRANT UPDATE("codigo") ON TABLE "public"."areas" TO "authenticated";



GRANT UPDATE("color") ON TABLE "public"."areas" TO "authenticated";



GRANT UPDATE("descripcion") ON TABLE "public"."areas" TO "authenticated";



GRANT UPDATE("activa") ON TABLE "public"."areas" TO "authenticated";



GRANT ALL ON TABLE "public"."auditoria_administrativa" TO "service_role";
GRANT SELECT ON TABLE "public"."auditoria_administrativa" TO "authenticated";



GRANT ALL ON TABLE "public"."bitacora_avances" TO "service_role";
GRANT SELECT ON TABLE "public"."bitacora_avances" TO "authenticated";



GRANT ALL ON TABLE "public"."objetivo_areas_apoyo" TO "service_role";
GRANT SELECT ON TABLE "public"."objetivo_areas_apoyo" TO "authenticated";



GRANT ALL ON TABLE "public"."objetivos" TO "service_role";
GRANT SELECT,INSERT ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("titulo") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("descripcion") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("area_principal_id") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("prioridad") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("kpi_meta") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("meta_valor") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("meta_unidad") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("fecha_inicio") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("fecha_limite") ON TABLE "public"."objetivos" TO "authenticated";



GRANT UPDATE("activo") ON TABLE "public"."objetivos" TO "authenticated";



GRANT ALL ON TABLE "public"."perfil_permisos" TO "service_role";
GRANT SELECT ON TABLE "public"."perfil_permisos" TO "authenticated";



GRANT ALL ON TABLE "public"."perfiles_acceso" TO "service_role";
GRANT SELECT ON TABLE "public"."perfiles_acceso" TO "authenticated";



GRANT ALL ON TABLE "public"."tareas_objetivo" TO "service_role";
GRANT SELECT ON TABLE "public"."tareas_objetivo" TO "authenticated";



GRANT ALL ON TABLE "public"."usuario_acceso_area" TO "service_role";
GRANT SELECT ON TABLE "public"."usuario_acceso_area" TO "authenticated";



GRANT ALL ON TABLE "public"."usuarios" TO "service_role";
GRANT SELECT ON TABLE "public"."usuarios" TO "authenticated";



GRANT ALL ON TABLE "public"."v_objetivos_metricas" TO "service_role";
GRANT SELECT ON TABLE "public"."v_objetivos_metricas" TO "authenticated";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";
