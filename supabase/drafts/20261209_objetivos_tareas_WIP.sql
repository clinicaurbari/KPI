-- BORRADOR: requiere revisión, respaldo y autorización expresa antes de aplicar.
begin;
alter table public.objetivos add column responsable_id uuid references public.usuarios(id);
create table public.tareas_objetivo (
 id uuid primary key default gen_random_uuid(),
 objetivo_id uuid not null references public.objetivos(id),
 titulo text not null check (length(trim(titulo)) between 1 and 200),
 descripcion text not null default '',
 responsable_id uuid not null references public.usuarios(id),
 fecha_limite date not null,
 estado text not null default 'pendiente' check (estado in ('pendiente','en_proceso','bloqueada','completada')),
 causa text, plan_accion text, evidencia_url text,
 creado_por uuid not null references public.usuarios(id),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 check (estado <> 'bloqueada' or (length(trim(coalesce(causa,'')))>0 and length(trim(coalesce(plan_accion,'')))>0))
);
create index tareas_objetivo_objetivo_idx on public.tareas_objetivo(objetivo_id);
create index tareas_objetivo_responsable_idx on public.tareas_objetivo(responsable_id);
alter table public.tareas_objetivo enable row level security;
create policy tareas_consultar on public.tareas_objetivo for select to authenticated using (public.puede_consultar_objetivo(objetivo_id));
revoke all on public.tareas_objetivo from public, anon, authenticated;
grant select on public.tareas_objetivo to authenticated;

-- La pertenencia al área se acredita con acceso de registro explícito y usuario/perfil activos.
create function public.responsable_habilitado_area(p_usuario uuid,p_area uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
 join public.usuario_acceso_area a on a.usuario_id=u.id and a.area_id=p_area
 join public.areas ar on ar.id=a.area_id
 where u.id=p_usuario and u.activo and p.activo and ar.activa and a.registrar and exists(select 1 from public.perfil_permisos pp where pp.perfil_id=p.id and pp.recurso='avances' and pp.accion='registrar'))
$$;
create function public.responsables_area(p_area uuid) returns table(id uuid,nombre text)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('objetivos','consultar') or not public.puede_acceder_area(p_area,false) then raise exception 'Sin acceso al área.'; end if;
 return query select u.id,u.nombre from public.usuarios u where public.responsable_habilitado_area(u.id,p_area) order by u.nombre;
end $$;

create function public.proteger_responsable_objetivo() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 perform pg_advisory_xact_lock(2048461932);
 if tg_op='INSERT' and new.responsable_id is null then raise exception 'Seleccione un responsable del área.'; end if;
 if tg_op='UPDATE' and old.responsable_id is not null and new.responsable_id is null then raise exception 'El objetivo debe conservar un responsable.'; end if;
 if new.responsable_id is not null and (tg_op='INSERT' or new.responsable_id is distinct from old.responsable_id or new.area_principal_id is distinct from old.area_principal_id) and not public.responsable_habilitado_area(new.responsable_id,new.area_principal_id) then raise exception 'El responsable debe estar habilitado para registrar en el área.'; end if;
 if tg_op='UPDATE' and new.area_principal_id is distinct from old.area_principal_id and exists(select 1 from public.tareas_objetivo where objetivo_id=old.id) then raise exception 'No se puede cambiar el área de un objetivo que tiene tareas.'; end if;
 return new;
end $$;
create trigger objetivos_responsable before insert or update of responsable_id,area_principal_id on public.objetivos for each row execute function public.proteger_responsable_objetivo();
-- No retirar el acceso que sostiene una responsabilidad activa; reasignar primero.
create function public.proteger_acceso_responsable() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 perform pg_advisory_xact_lock(2048461932);
 if old.registrar and (tg_op='DELETE' or not new.registrar or old.area_id is distinct from new.area_id or old.usuario_id is distinct from new.usuario_id) and
 (exists(select 1 from public.objetivos o where o.area_principal_id=old.area_id and o.responsable_id=old.usuario_id and o.activo and o.estado<>'validado_cerrado') or
  exists(select 1 from public.tareas_objetivo t join public.objetivos o on o.id=t.objetivo_id where o.area_principal_id=old.area_id and t.responsable_id=old.usuario_id and o.activo and o.estado<>'validado_cerrado')) then
  raise exception 'Reasigne los objetivos y tareas activos antes de retirar el acceso de registro.';
 end if;
 if tg_op='DELETE' then return old; end if; return new;
end $$;
create trigger acceso_proteger_responsable before update or delete on public.usuario_acceso_area for each row execute function public.proteger_acceso_responsable();
create function public.tiene_responsabilidad_activa(p_usuario uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.objetivos o where o.responsable_id=p_usuario and o.activo and o.estado<>'validado_cerrado') or exists(select 1 from public.tareas_objetivo t join public.objetivos o on o.id=t.objetivo_id where t.responsable_id=p_usuario and o.activo and o.estado<>'validado_cerrado')
$$;
create function public.proteger_usuario_responsable() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 perform pg_advisory_xact_lock(2048461932);
 if public.tiene_responsabilidad_activa(old.id) and (not new.activo or not exists(select 1 from public.perfiles_acceso p join public.perfil_permisos pp on pp.perfil_id=p.id where p.id=new.perfil_id and p.activo and pp.recurso='avances' and pp.accion='registrar')) then
  raise exception 'Reasigne los objetivos y tareas activos antes de desactivar al usuario o retirar su permiso de registro.';
 end if;
 return new;
end $$;
create trigger usuario_proteger_responsable before update of activo,perfil_id on public.usuarios for each row execute function public.proteger_usuario_responsable();
create function public.proteger_perfil_responsable() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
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
create trigger perfil_proteger_responsables before update of activo on public.perfiles_acceso for each row execute function public.proteger_perfil_responsable();
create trigger permiso_proteger_responsables before delete on public.perfil_permisos for each row execute function public.proteger_perfil_responsable();
create trigger auditoria_tareas after insert or update on public.tareas_objetivo for each row execute function public.auditar_acceso_perfiles();

-- Conserva la operación anterior para objetivos sin tareas, pero no permite que
-- el registro manual contradiga el avance automático de objetivos con tareas.
alter function public.registrar_avance(uuid,numeric,numeric,text,text,text,text,public.objective_status) rename to registrar_avance_manual_legacy;
revoke all on function public.registrar_avance_manual_legacy(uuid,numeric,numeric,text,text,text,text,public.objective_status) from public,anon,authenticated;
create function public.registrar_avance(p_objetivo uuid,p_porcentaje numeric,p_horas numeric,p_comentario text,p_causa_raiz text default null,p_plan_accion text default null,p_evidencia_url text default null,p_estado public.objective_status default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('avances','registrar') or not public.puede_consultar_objetivo(p_objetivo) then raise exception 'Sin permiso para registrar avances.'; end if;
 perform 1 from public.objetivos where id=p_objetivo for update;
 if exists(select 1 from public.tareas_objetivo where objetivo_id=p_objetivo) then raise exception 'El avance de este objetivo se calcula con sus tareas.'; end if;
 return public.registrar_avance_manual_legacy(p_objetivo,p_porcentaje,p_horas,p_comentario,p_causa_raiz,p_plan_accion,p_evidencia_url,p_estado);
end $$;

create function public.guardar_tarea(p_objetivo uuid,p_tarea uuid,p_titulo text,p_descripcion text,p_responsable uuid,p_fecha date,p_estado text,p_causa text default null,p_plan text default null,p_evidencia text default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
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
revoke all on function public.responsable_habilitado_area(uuid,uuid),public.responsables_area(uuid),public.guardar_tarea(uuid,uuid,text,text,uuid,date,text,text,text,text),public.registrar_avance(uuid,numeric,numeric,text,text,text,text,public.objective_status),public.proteger_responsable_objetivo(),public.proteger_acceso_responsable(),public.tiene_responsabilidad_activa(uuid),public.proteger_usuario_responsable(),public.proteger_perfil_responsable() from public,anon;
grant execute on function public.responsables_area(uuid),public.guardar_tarea(uuid,uuid,text,text,uuid,date,text,text,text,text),public.registrar_avance(uuid,numeric,numeric,text,text,text,text,public.objective_status) to authenticated;
commit;
