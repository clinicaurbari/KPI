-- BORRADOR INTEGRAL. NO APLICAR HASTA REVISIÓN Y APROBACIÓN DE DESPLIEGUE.
-- En la misma sesión que ejecuta este archivo, establecer antes el UUID de
-- un usuario existente y activo con set_config(..., false); el ajuste local a
-- una transacción anterior no sobrevive al BEGIN de este borrador.
begin;
-- BORRADOR: no aplicar. No sustituye todavía las políticas y RPC existentes.
-- Catálogo propuesto: un perfil por usuario, permisos por recurso y acción.
create table public.perfiles_acceso (
 id uuid primary key default gen_random_uuid(),
 nombre text not null unique,
 alcance_global boolean not null default false,
 es_administrador boolean not null default false,
 activo boolean not null default true,
 created_at timestamptz not null default now()
);
create table public.perfil_permisos (
 perfil_id uuid not null references public.perfiles_acceso(id),
 recurso text not null,
 accion text not null,
 primary key(perfil_id,recurso,accion),
 check (recurso in ('objetivos','avances','actas','areas','usuarios','perfiles','auditoria')),
 check (accion in ('consultar','crear','editar','retirar','registrar','validar','reabrir','administrar'))
);
alter table public.usuarios add column perfil_id uuid references public.perfiles_acceso(id);
create table public.usuario_acceso_area (
 usuario_id uuid not null references public.usuarios(id),
 area_id uuid not null references public.areas(id),
 consultar boolean not null default true,
 registrar boolean not null default false,
 primary key(usuario_id,area_id),
 check (not registrar or consultar)
);
insert into public.perfiles_acceso(nombre,alcance_global,es_administrador) values
 ('Administrador',true,true),('Presidencia',true,false),('Secretaría',true,false),('Jefatura',false,false);
insert into public.perfil_permisos(perfil_id,recurso,accion)
select p.id, x.recurso,x.accion from public.perfiles_acceso p join (values
 ('Administrador','areas','consultar'),('Administrador','areas','administrar'),
 ('Administrador','usuarios','consultar'),('Administrador','usuarios','administrar'),
 ('Administrador','perfiles','consultar'),('Administrador','perfiles','administrar'),
 ('Administrador','auditoria','consultar'),
 ('Presidencia','objetivos','consultar'),('Presidencia','objetivos','crear'),
 ('Presidencia','objetivos','editar'),('Presidencia','objetivos','retirar'),
 ('Presidencia','objetivos','validar'),('Presidencia','objetivos','reabrir'),
 ('Presidencia','avances','consultar'),('Presidencia','actas','consultar'),('Presidencia','actas','crear'),
 ('Secretaría','objetivos','consultar'),('Secretaría','avances','consultar'),
 ('Secretaría','actas','consultar'),('Secretaría','actas','crear'),
 ('Jefatura','objetivos','consultar'),('Jefatura','avances','consultar'),('Jefatura','avances','registrar')
) as x(perfil,recurso,accion) on p.nombre=x.perfil;
update public.usuarios u set perfil_id=p.id from public.perfiles_acceso p
where p.nombre=case u.rol when 'presidente' then 'Presidencia' when 'secretaria' then 'Secretaría' else 'Jefatura' end;
alter table public.usuarios alter column perfil_id set not null;
insert into public.usuario_acceso_area(usuario_id,area_id,consultar,registrar)
select distinct usuario_id,area_id,true,true from public.area_responsables where asignado_hasta is null
on conflict(usuario_id,area_id) do nothing;
create or replace function public.tiene_permiso(p_recurso text,p_accion text) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
 join public.perfil_permisos pp on pp.perfil_id=p.id
 where u.id=auth.uid() and u.activo and p.activo and pp.recurso=p_recurso and pp.accion=p_accion
 and exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=u.id))
$$;
create or replace function public.puede_acceder_area(p_area uuid,p_registrar boolean default false) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
 where u.id=auth.uid() and u.activo and p.activo and
 (p.alcance_global or exists(select 1 from public.usuario_acceso_area a where a.usuario_id=u.id and a.area_id=p_area
 and case when p_registrar then a.registrar else a.consultar end)))
$$;
alter table public.perfiles_acceso enable row level security;
alter table public.perfil_permisos enable row level security;
alter table public.usuario_acceso_area enable row level security;
create policy perfiles_read on public.perfiles_acceso for select to authenticated using (id=(select perfil_id from public.usuarios where id=auth.uid()) or public.tiene_permiso('perfiles','consultar'));
create policy permisos_read on public.perfil_permisos for select to authenticated using (perfil_id=(select perfil_id from public.usuarios where id=auth.uid()) or public.tiene_permiso('perfiles','consultar'));
create policy acceso_area_read on public.usuario_acceso_area for select to authenticated using (usuario_id=auth.uid() or public.tiene_permiso('usuarios','consultar'));
revoke all on public.perfiles_acceso,public.perfil_permisos,public.usuario_acceso_area from anon;
grant select on public.perfiles_acceso,public.perfil_permisos,public.usuario_acceso_area to authenticated;
-- Pendiente: RPC atómicas de administración con serialización y protección del último administrador,
-- migración explícita del administrador inicial, RLS completas, triggers, Edge Function y UI.

-- Compatibilidad del trigger de Auth con la columna obligatoria. La asignación
-- inicial permanece inactiva hasta completar la configuración. El perfil de
-- Jefatura es configurable y por sí solo no garantiza mínimo privilegio.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_perfil uuid;
begin
 select id into strict v_perfil from public.perfiles_acceso where nombre='Jefatura' and activo;
 insert into public.usuarios(id,nombre,email,rol,perfil_id,activo)
 values(new.id,coalesce(new.raw_user_meta_data->>'nombre',split_part(new.email,'@',1)),new.email,'jefe_area',v_perfil,false)
 on conflict(id) do nothing;
 return new;
end; $$;

-- El ejecutor elige un usuario existente y activo para el administrador inicial.
do $$ declare v_admin uuid; begin
 begin v_admin:=nullif(current_setting('app.admin_inicial',true),'')::uuid;
 exception when others then raise exception 'Identificador de administrador inicial inválido.'; end;
 if v_admin is null then raise exception 'Configure app.admin_inicial con el UUID del administrador antes de la migración.'; end if;
 update public.usuarios set perfil_id=(select id from public.perfiles_acceso where nombre='Administrador') where id=v_admin and activo;
 if not found then raise exception 'El administrador inicial no existe o está inactivo.'; end if;
end $$;
-- BORRADOR: requiere sustituir políticas anteriores antes de utilizarse.
-- La comprobación y la modificación comparten un bloqueo transaccional para
-- serializar intentos concurrentes de retirar el último administrador.
create or replace function public.hay_administrador_operativo() returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select exists (
  select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
  where u.activo and p.activo and p.es_administrador
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='usuarios' and x.accion='administrar')
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='perfiles' and x.accion='administrar')
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='usuarios' and x.accion='consultar')
   and exists(select 1 from public.perfil_permisos x where x.perfil_id=p.id and x.recurso='perfiles' and x.accion='consultar')
 )
$$;
create or replace function public.cambiar_perfil_usuario(p_usuario uuid,p_perfil uuid,p_activo boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 if not exists(select 1 from public.perfiles_acceso where id=p_perfil and activo) then raise exception 'Perfil inexistente o inactivo.'; end if;
 update public.usuarios set perfil_id=p_perfil,activo=p_activo where id=p_usuario;
 if not found then raise exception 'Usuario inexistente.'; end if;
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse al menos un administrador activo con permisos de administración.'; end if;
end; $$;
create or replace function public.definir_permiso_perfil(p_perfil uuid,p_recurso text,p_accion text,p_habilitado boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('perfiles','administrar') then raise exception 'Sin permiso para administrar perfiles.'; end if;
 if p_habilitado then
  insert into public.perfil_permisos(perfil_id,recurso,accion) values(p_perfil,p_recurso,p_accion) on conflict do nothing;
 else
  delete from public.perfil_permisos where perfil_id=p_perfil and recurso=p_recurso and accion=p_accion;
 end if;
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse al menos un administrador activo con permisos de administración.'; end if;
end; $$;
create or replace function public.definir_acceso_area(p_usuario uuid,p_area uuid,p_consultar boolean,p_registrar boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar accesos.'; end if;
 if p_consultar is null or p_registrar is null or (p_registrar and not p_consultar) then raise exception 'Registrar requiere acceso de consulta.'; end if;
 insert into public.usuario_acceso_area(usuario_id,area_id,consultar,registrar)
 values(p_usuario,p_area,p_consultar,p_registrar)
 on conflict(usuario_id,area_id) do update set consultar=excluded.consultar,registrar=excluded.registrar;
end; $$;
revoke all on function public.hay_administrador_operativo() from public;
revoke all on function public.cambiar_perfil_usuario(uuid,uuid,boolean) from public;
revoke all on function public.definir_permiso_perfil(uuid,text,text,boolean) from public;
revoke all on function public.definir_acceso_area(uuid,uuid,boolean,boolean) from public;
grant execute on function public.cambiar_perfil_usuario(uuid,uuid,boolean), public.definir_permiso_perfil(uuid,text,text,boolean), public.definir_acceso_area(uuid,uuid,boolean,boolean) to authenticated;
create or replace function public.auditar_acceso_perfiles() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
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
create trigger auditoria_perfiles after insert or update or delete on public.perfiles_acceso for each row execute function public.auditar_acceso_perfiles();
create trigger auditoria_permisos after insert or update or delete on public.perfil_permisos for each row execute function public.auditar_acceso_perfiles();
create trigger auditoria_accesos_area after insert or update or delete on public.usuario_acceso_area for each row execute function public.auditar_acceso_perfiles();

-- BORRADOR: no aplicar hasta completar pruebas e integración con la interfaz.
create or replace function public.puede_consultar_objetivo(p_objetivo uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select public.tiene_permiso('objetivos','consultar') and exists (
  select 1 from public.objetivos o where o.id=p_objetivo and (public.puede_acceder_area(o.area_principal_id,false)
   or exists(select 1 from public.objetivo_areas_apoyo oa where oa.objetivo_id=o.id and public.puede_acceder_area(oa.area_id,false)))
 )
$$;
-- Permite leer el área principal en la vista de un objetivo visible por apoyo.
create or replace function public.area_principal_visible_por_apoyo(p_area uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select public.tiene_permiso('objetivos','consultar') and exists (
  select 1 from public.objetivos o join public.objetivo_areas_apoyo oa on oa.objetivo_id=o.id
  where o.area_principal_id=p_area and public.puede_acceder_area(oa.area_id,false))
$$;
-- Eliminar todas las políticas antiguas de las tablas gestionadas para evitar
-- que una política permisiva anterior amplíe los nuevos permisos por OR.
do $$ declare p record; begin
 for p in select schemaname,tablename,policyname from pg_policies where schemaname='public'
  and tablename in ('usuarios','areas','area_responsables','objetivos','objetivo_areas_apoyo','bitacora_avances','actas','auditoria_administrativa')
 loop execute format('drop policy %I on %I.%I',p.policyname,p.schemaname,p.tablename); end loop;
end $$;
create policy usuarios_lectura on public.usuarios for select to authenticated using (id=auth.uid() or public.tiene_permiso('usuarios','consultar'));
create policy areas_lectura on public.areas for select to authenticated using (public.tiene_permiso('areas','consultar') or public.puede_acceder_area(id,false) or public.area_principal_visible_por_apoyo(id));
create policy areas_insertar on public.areas for insert to authenticated with check (public.tiene_permiso('areas','administrar'));
create policy areas_actualizar on public.areas for update to authenticated using (public.tiene_permiso('areas','administrar')) with check (public.tiene_permiso('areas','administrar'));
create policy responsables_lectura on public.area_responsables for select to authenticated using (public.tiene_permiso('usuarios','consultar') or usuario_id=auth.uid());
create policy objetivos_lectura on public.objetivos for select to authenticated using (public.puede_consultar_objetivo(id));
create policy objetivos_insertar on public.objetivos for insert to authenticated with check (public.tiene_permiso('objetivos','crear') and creado_por=auth.uid() and public.puede_acceder_area(area_principal_id,false));
create policy objetivos_actualizar on public.objetivos for update to authenticated using (public.tiene_permiso('objetivos','editar') and public.puede_acceder_area(area_principal_id,false)) with check (public.tiene_permiso('objetivos','editar') and public.puede_acceder_area(area_principal_id,false));
create policy apoyo_lectura on public.objetivo_areas_apoyo for select to authenticated using (public.puede_consultar_objetivo(objetivo_id));
create policy bitacora_lectura on public.bitacora_avances for select to authenticated using (public.tiene_permiso('avances','consultar') and public.puede_consultar_objetivo(objetivo_id));
create policy actas_lectura on public.actas for select to authenticated using (public.tiene_permiso('actas','consultar'));
create policy actas_insertar on public.actas for insert to authenticated with check (public.tiene_permiso('actas','crear') and generado_por=auth.uid());
create policy auditoria_lectura on public.auditoria_administrativa for select to authenticated using (public.tiene_permiso('auditoria','consultar'));
-- Las modificaciones de ejecución solo se permiten desde RPC autorizadas.
create or replace function public.proteger_planificacion() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if (new.porcentaje_avance is distinct from old.porcentaje_avance or new.estado is distinct from old.estado
  or new.fecha_finalizacion_real is distinct from old.fecha_finalizacion_real or new.validado_por is distinct from old.validado_por
  or new.validado_en is distinct from old.validado_en)
  and current_setting('app.operacion_ejecucion',true) is distinct from 'autorizada' then
   raise exception 'La ejecución solo puede cambiarse mediante una operación autorizada.';
 end if;
 if new.activo is distinct from old.activo and not public.tiene_permiso('objetivos','retirar') then raise exception 'Sin permiso para retirar objetivos.'; end if;
 new.updated_at=now(); return new;
end $$;

-- Trabajo en curso: no desplegar independientemente de la migración integral de permisos.
-- Mantiene la bitácora acumulativa y exige reabrir antes de registrar un nuevo avance.
create or replace function public.registrar_avance(
 p_objetivo uuid, p_porcentaje numeric, p_horas numeric, p_comentario text,
 p_causa_raiz text default null, p_plan_accion text default null, p_evidencia_url text default null,
 p_estado public.objective_status default null
) returns uuid language plpgsql security definer set search_path=public as $$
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
revoke all on function public.registrar_avance(uuid,numeric,numeric,text,text,text,text,public.objective_status) from public;
grant execute on function public.registrar_avance(uuid,numeric,numeric,text,text,text,text,public.objective_status) to authenticated;
-- La bitácora solo admite inserciones internas de funciones y disparadores.
drop policy if exists bitacora_insert on public.bitacora_avances;

create or replace function public.validar_objetivo(p_objetivo uuid) returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('objetivos','validar') then raise exception 'Sin permiso para validar objetivos.'; end if;
 perform 1 from public.objetivos where id=p_objetivo and activo and estado='concluido_pendiente_validacion' and public.puede_acceder_area(area_principal_id,false) for update;
 if not found then raise exception 'Objetivo no disponible para validación.'; end if;
 perform set_config('app.operacion_ejecucion','autorizada',true);
 update public.objetivos set estado='validado_cerrado',validado_por=auth.uid(),validado_en=now(),porcentaje_avance=100,fecha_finalizacion_real=coalesce(fecha_finalizacion_real,now()) where id=p_objetivo;
 perform set_config('app.operacion_ejecucion','',true);
 insert into public.bitacora_avances(objetivo_id,usuario_id,tipo_evento,porcentaje_anterior,porcentaje_nuevo,comentario) values(p_objetivo,auth.uid(),'validacion',100,100,'Objetivo validado y cerrado');
end $$;
create or replace function public.reabrir_objetivo(p_objetivo uuid) returns void language plpgsql security definer set search_path=public,pg_temp as $$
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
revoke all on function public.validar_objetivo(uuid), public.reabrir_objetivo(uuid) from public;
grant execute on function public.validar_objetivo(uuid), public.reabrir_objetivo(uuid) to authenticated;
create or replace function public.historial_objetivo(p_objetivo uuid)
returns table(id uuid,usuario text,accion text,anterior numeric,nuevo numeric,comentario text,fecha timestamptz)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('avances','consultar') or not public.puede_consultar_objetivo(p_objetivo) then
  raise exception 'Sin permiso para consultar el historial.';
 end if;
 return query select b.id,u.nombre,b.tipo_evento,b.porcentaje_anterior,b.porcentaje_nuevo,b.comentario,b.created_at
 from public.bitacora_avances b join public.usuarios u on u.id=b.usuario_id
 where b.objetivo_id=p_objetivo order by b.created_at desc,b.id desc;
end $$;
revoke all on function public.historial_objetivo(uuid) from public;
grant execute on function public.historial_objetivo(uuid) to authenticated;

-- Serializar cambios por cualquier vía y conservar al menos un administrador
-- operativo incluso para escrituras no efectuadas mediante las RPC de la UI.
create or replace function public.bloquear_guardia_admin() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 perform pg_advisory_xact_lock(2048461921);
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;
create or replace function public.comprobar_guardia_admin() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.hay_administrador_operativo() then raise exception 'Debe conservarse un administrador operativo.'; end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;
create trigger usuarios_bloqueo_admin before update or delete on public.usuarios for each row execute function public.bloquear_guardia_admin();
create trigger usuarios_guardia_admin after update or delete on public.usuarios for each row execute function public.comprobar_guardia_admin();
create trigger perfiles_bloqueo_admin before update or delete on public.perfiles_acceso for each row execute function public.bloquear_guardia_admin();
create trigger perfiles_guardia_admin after update or delete on public.perfiles_acceso for each row execute function public.comprobar_guardia_admin();
create trigger permisos_bloqueo_admin before update or delete on public.perfil_permisos for each row execute function public.bloquear_guardia_admin();
create trigger permisos_guardia_admin after update or delete on public.perfil_permisos for each row execute function public.comprobar_guardia_admin();
-- El alta de objetivos no acepta valores de ejecución ni identidad de otra persona.
create or replace function public.proteger_objetivo_nuevo() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.creado_por is distinct from auth.uid() or new.estado<>'no_iniciado'
  or new.porcentaje_avance<>0 or new.fecha_finalizacion_real is not null
  or new.validado_por is not null or new.validado_en is not null or not new.activo then
  raise exception 'Un objetivo nuevo debe iniciar sin ejecución ni validación.';
 end if;
 return new;
end $$;
create trigger objetivos_proteger_alta before insert on public.objetivos for each row execute function public.proteger_objetivo_nuevo();
create or replace function public.proteger_planificacion() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.id is distinct from old.id or new.creado_por is distinct from old.creado_por or new.created_at is distinct from old.created_at then raise exception 'No se puede modificar identidad o autoría.'; end if;
 if (new.porcentaje_avance is distinct from old.porcentaje_avance or new.estado is distinct from old.estado
  or new.fecha_finalizacion_real is distinct from old.fecha_finalizacion_real or new.validado_por is distinct from old.validado_por
  or new.validado_en is distinct from old.validado_en)
  and current_setting('app.operacion_ejecucion',true) is distinct from 'autorizada' then
   raise exception 'La ejecución solo puede cambiarse mediante una operación autorizada.';
 end if;
 if new.activo is distinct from old.activo and not public.tiene_permiso('objetivos','retirar') then raise exception 'Sin permiso para retirar objetivos.'; end if;
 new.updated_at=now(); return new;
end $$;
-- El rol expuesto no debe poder TRUNCATE, alterar, insertar bitácoras o
-- reescribir perfiles fuera de las operaciones de autorización controladas.
revoke all on public.usuarios,public.areas,public.area_responsables,public.objetivos,public.objetivo_areas_apoyo,public.bitacora_avances,public.actas,public.auditoria_administrativa,public.perfiles_acceso,public.perfil_permisos,public.usuario_acceso_area from anon,authenticated;
grant select on public.usuarios,public.areas,public.area_responsables,public.objetivos,public.objetivo_areas_apoyo,public.bitacora_avances,public.actas,public.auditoria_administrativa,public.perfiles_acceso,public.perfil_permisos,public.usuario_acceso_area to authenticated;
-- La vista conserva security_invoker: sus tablas y políticas se evalúan con
-- el usuario que consulta. No depender de privilegios por defecto del entorno.
revoke all on public.v_objetivos_metricas from public,anon,authenticated;
grant select on public.v_objetivos_metricas to authenticated;
grant insert on public.areas,public.objetivos to authenticated;
grant update(nombre,codigo,color,descripcion,activa) on public.areas to authenticated;
grant update(titulo,descripcion,area_principal_id,prioridad,kpi_meta,meta_valor,meta_unidad,fecha_inicio,fecha_limite,activo) on public.objetivos to authenticated;
grant insert on public.actas to authenticated;
-- Reuniones guardan un resumen global: no son accesibles por usuarios de
-- alcance parcial incluso si se les concede el permiso de consulta.
drop policy actas_lectura on public.actas;
drop policy actas_insertar on public.actas;
create or replace function public.alcance_global() returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id where u.id=auth.uid() and u.activo and p.activo and p.alcance_global)
$$;
create policy actas_lectura on public.actas for select to authenticated using (public.tiene_permiso('actas','consultar') and public.alcance_global());
create policy actas_insertar on public.actas for insert to authenticated with check (public.tiene_permiso('actas','crear') and public.alcance_global() and generado_por=auth.uid());
-- Auditoría detallada de operaciones administrativas sobre objetivos y actas.
create trigger auditoria_objetivos after insert or update or delete on public.objetivos for each row execute function public.auditar_cambio_administrativo();
create trigger auditoria_actas after insert or update or delete on public.actas for each row execute function public.auditar_cambio_administrativo();
create or replace function public.configurar_usuario_invitado(p_usuario uuid,p_perfil uuid,p_accesos jsonb) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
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
revoke all on function public.configurar_usuario_invitado(uuid,uuid,jsonb) from public;
grant execute on function public.configurar_usuario_invitado(uuid,uuid,jsonb) to authenticated;
-- Permisos dependientes: una acción que se hace desde un objetivo debe
-- incluir la capacidad de ver ese objetivo y, en registro, su historial.
create or replace function public.definir_permiso_perfil(p_perfil uuid,p_recurso text,p_accion text,p_habilitado boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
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
create or replace function public.actualizar_perfil_acceso(p_perfil uuid,p_nombre text,p_global boolean,p_activo boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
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
revoke all on function public.actualizar_perfil_acceso(uuid,text,boolean,boolean) from public;
grant execute on function public.actualizar_perfil_acceso(uuid,text,boolean,boolean) to authenticated;
-- Rechazar modificaciones de planificación o retiro mientras esté cerrado.
create or replace function public.proteger_planificacion() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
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
-- No exponer funciones privilegiadas por el permiso implícito PUBLIC.
revoke all on function public.tiene_permiso(text,text),public.puede_acceder_area(uuid,boolean),public.puede_consultar_objetivo(uuid),public.area_principal_visible_por_apoyo(uuid),public.alcance_global() from public,anon;
grant execute on function public.tiene_permiso(text,text),public.puede_acceder_area(uuid,boolean),public.puede_consultar_objetivo(uuid),public.area_principal_visible_por_apoyo(uuid),public.alcance_global() to authenticated;
revoke all on function public.mi_rol(),public.es_admin(),public.gestiona_area(uuid),public.puede_ver_objetivo(uuid) from public,anon;
-- Las funciones antiguas solo se usan internamente por disparadores heredados.
-- Funciones internas de disparadores y utilidades no forman parte de la API.
revoke all on function public.handle_new_user(),public.auditar_cambio_administrativo(),public.auditar_objetivo(),public.auditar_acceso_perfiles(),public.proteger_planificacion(),public.proteger_objetivo_nuevo(),public.proteger_rol_usuario(),public.proteger_historial_asignacion(),public.proteger_bitacora(),public.bloquear_edicion_auditoria(),public.bloquear_guardia_admin(),public.comprobar_guardia_admin(),public.hay_administrador_operativo() from public,anon,authenticated;
create or replace function public.crear_perfil_acceso(p_nombre text,p_global boolean) returns uuid
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid;
begin
 if not public.tiene_permiso('perfiles','administrar') then raise exception 'Sin permiso para administrar perfiles.'; end if;
 if nullif(trim(p_nombre),'') is null or p_global is null then raise exception 'Datos de perfil inválidos.'; end if;
 insert into public.perfiles_acceso(nombre,alcance_global,es_administrador) values(trim(p_nombre),p_global,false) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.crear_perfil_acceso(text,boolean) from public;
grant execute on function public.crear_perfil_acceso(text,boolean) to authenticated;
-- Supabase puede conceder EXECUTE directamente a anon mediante privilegios
-- predeterminados; revocar PUBLIC por sí solo no elimina esa concesión.
revoke all on function public.actualizar_perfil_acceso(uuid,text,boolean,boolean),
 public.cambiar_perfil_usuario(uuid,uuid,boolean),public.configurar_usuario_invitado(uuid,uuid,jsonb),
 public.crear_perfil_acceso(text,boolean),public.definir_acceso_area(uuid,uuid,boolean,boolean),
 public.definir_permiso_perfil(uuid,text,text,boolean),public.historial_objetivo(uuid),
 public.reabrir_objetivo(uuid),public.registrar_avance(uuid,numeric,numeric,text,text,text,text,public.objective_status),
 public.validar_objetivo(uuid) from anon;
commit;





