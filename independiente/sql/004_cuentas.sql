-- Operaciones de cuentas para la copia independiente; no ejecutar en Supabase activo.
begin;
create or replace function public.configurar_usuario_creado(p_usuario uuid,p_perfil uuid,p_accesos jsonb)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare x jsonb; v_area uuid; v_consultar boolean; v_registrar boolean;
begin
 perform pg_advisory_xact_lock(2048461921);
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 if not exists(select 1 from public.usuarios where id=p_usuario and not activo) then raise exception 'La cuenta no está pendiente de configuración.'; end if;
 if not exists(select 1 from public.comite_auth_usuarios u join public.comite_auth_cuentas c on c."userId"=u.id and c."providerId"='credential' where u.id=p_usuario::text and nullif(c.password,'') is not null) then raise exception 'La cuenta de acceso no está lista.'; end if;
 if not exists(select 1 from public.perfiles_acceso where id=p_perfil and activo) then raise exception 'Perfil inexistente o inactivo.'; end if;
 if p_accesos is null or jsonb_typeof(p_accesos)<>'array' then raise exception 'Lista de áreas inválida.'; end if;
 update public.usuarios set perfil_id=p_perfil,activo=true,contrasena_temporal=true where id=p_usuario and not activo;
 for x in select value from jsonb_array_elements(p_accesos) loop
  if jsonb_typeof(x)<>'object' or jsonb_typeof(x->'consultar')<>'boolean' or jsonb_typeof(x->'registrar')<>'boolean' then raise exception 'Acceso inválido.'; end if;
  v_area:=(x->>'area_id')::uuid;v_consultar:=(x->>'consultar')::boolean;v_registrar:=(x->>'registrar')::boolean;
  if v_area is null or (v_registrar and not v_consultar) or not exists(select 1 from public.areas where id=v_area and activa) then raise exception 'Área o acceso inválido.'; end if;
  insert into public.usuario_acceso_area(usuario_id,area_id,consultar,registrar) values(p_usuario,v_area,v_consultar,v_registrar);
 end loop;
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion,datos_nuevos) values(auth.uid(),'usuarios',p_usuario::text,'CREAR_CUENTA',jsonb_build_object('perfil_id',p_perfil));
end $$;
create function public.crear_cuenta_independiente(p_nombre text,p_email text,p_perfil uuid,p_accesos jsonb,p_hash text) returns uuid
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid:=gen_random_uuid(); v_correo text:=lower(trim(p_email));
begin
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 if length(trim(coalesce(p_nombre,''))) not between 1 and 200 or length(v_correo) not between 3 and 254 or v_correo !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or length(coalesce(p_hash,'')) not between 40 and 1024 then raise exception 'Datos de cuenta inválidos.'; end if;
 if p_accesos is null or jsonb_typeof(p_accesos)<>'array' or jsonb_array_length(p_accesos)>1000 then raise exception 'Accesos inválidos.'; end if;
 insert into auth.users(id,email,raw_user_meta_data,email_confirmed_at) values(v_id,v_correo,jsonb_build_object('nombre',trim(p_nombre)),now());
 insert into public.comite_auth_usuarios(id,name,email,"emailVerified","createdAt","updatedAt") values(v_id::text,trim(p_nombre),v_correo,true,now(),now());
 insert into public.comite_auth_cuentas(id,"accountId","providerId","userId",password,"createdAt","updatedAt") values(gen_random_uuid()::text,v_id::text,'credential',v_id::text,p_hash,now(),now());
 perform public.configurar_usuario_creado(v_id,p_perfil,p_accesos);
 return v_id;
end $$;
create function public.restablecer_cuenta_independiente(p_usuario uuid,p_hash text) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('usuarios','administrar') then raise exception 'Sin permiso para administrar usuarios.'; end if;
 if length(coalesce(p_hash,'')) not between 40 and 1024 then raise exception 'Datos de cuenta inválidos.'; end if;
 -- Serializa restablecimientos simultáneos y permite asignar una primera
 -- contraseña a identidades importadas que aún no tienen credencial.
 perform 1 from public.comite_auth_usuarios where id=p_usuario::text for update;
 if not found then raise exception 'Cuenta no encontrada.'; end if;
 update public.comite_auth_cuentas set password=p_hash,"updatedAt"=now() where "userId"=p_usuario::text and "providerId"='credential';
 if not found then
  insert into public.comite_auth_cuentas(id,"accountId","providerId","userId",password,"createdAt","updatedAt")
  values(gen_random_uuid()::text,p_usuario::text,'credential',p_usuario::text,p_hash,now(),now());
 end if;
 update public.usuarios set contrasena_temporal=true where id=p_usuario;
 delete from public.comite_auth_sesiones where "userId"=p_usuario::text;
 insert into public.auditoria_administrativa(actor_id,entidad,entidad_id,accion) values(auth.uid(),'usuarios',p_usuario::text,'RESTABLECIMIENTO_COMPLETADO');
end $$;
create function public.cambiar_clave_independiente(p_hash text) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if length(coalesce(p_hash,'')) not between 40 and 1024 then raise exception 'Datos de cuenta inválidos.'; end if;
 if not exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id join public.comite_auth_sesiones s on s."userId"=u.id::text where u.id=auth.uid() and u.activo and p.activo and s.id=auth.jwt()->>'session_id' and s."expiresAt">now()) then raise exception 'Sesión no válida.'; end if;
 update public.comite_auth_cuentas set password=p_hash,"updatedAt"=now() where "userId"=auth.uid()::text and "providerId"='credential';
 if not found then raise exception 'Cuenta no encontrada.'; end if;
 update public.usuarios set contrasena_temporal=false where id=auth.uid();
 delete from public.comite_auth_sesiones where "userId"=auth.uid()::text and id<>auth.jwt()->>'session_id';
end $$;
revoke all on function public.crear_cuenta_independiente(text,text,uuid,jsonb,text),public.restablecer_cuenta_independiente(uuid,text),public.cambiar_clave_independiente(text) from public,anon;
grant execute on function public.crear_cuenta_independiente(text,text,uuid,jsonb,text),public.restablecer_cuenta_independiente(uuid,text),public.cambiar_clave_independiente(text) to authenticated;
commit;
