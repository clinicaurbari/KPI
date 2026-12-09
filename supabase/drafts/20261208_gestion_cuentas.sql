-- BORRADOR: ensayar en aislamiento; no aplicar a producción sin autorización.
begin;
alter table public.usuarios add column contrasena_temporal boolean not null default false;

-- Crea la configuración después del alta en Auth. La identidad queda inactiva
-- si esta transacción falla; no se registra ni se recibe ninguna contraseña.
create or replace function public.configurar_usuario_creado(p_usuario uuid,p_perfil uuid,p_accesos jsonb)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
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

-- Registrar el intento antes de llamar a Auth; si Auth falla, el aviso se
-- conserva y la auditoría no afirma que se haya cambiado la contraseña.
create or replace function public.preparar_restablecimiento(p_usuario uuid) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 update public.usuarios set contrasena_temporal=true where id=p_usuario;
 if not found then raise exception 'Usuario inexistente.'; end if;
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion)
 values(auth.uid(),'usuarios',p_usuario::text,'RESTABLECIMIENTO_SOLICITADO');
end $$;

create or replace function public.marcar_contrasena_actualizada() returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id where u.id=auth.uid() and u.activo and p.activo)
  or not exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid()) then raise exception 'Sesión no válida.'; end if;
 update public.usuarios set contrasena_temporal=false where id=auth.uid();
end $$;

-- Solo la función de servidor con service_role registra el resultado de Auth.
create or replace function public.registrar_resultado_restablecimiento(p_actor uuid,p_usuario uuid,p_exito boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if p_actor is null or p_usuario is null or p_exito is null then raise exception 'Resultado inválido.'; end if;
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion)
 values(p_actor,'usuarios',p_usuario::text,case when p_exito then 'RESTABLECIMIENTO_COMPLETADO' else 'RESTABLECIMIENTO_FALLIDO' end);
end $$;

revoke all on function public.configurar_usuario_creado(uuid,uuid,jsonb),public.preparar_restablecimiento(uuid),public.marcar_contrasena_actualizada() from public,anon;
grant execute on function public.configurar_usuario_creado(uuid,uuid,jsonb),public.preparar_restablecimiento(uuid),public.marcar_contrasena_actualizada() to authenticated;
revoke all on function public.registrar_resultado_restablecimiento(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.registrar_resultado_restablecimiento(uuid,uuid,boolean) to service_role;
-- La API anterior deja de habilitar accesos por invitación.
revoke all on function public.configurar_usuario_invitado(uuid,uuid,jsonb) from authenticated;
commit;
