-- Sustituye la comprobación de sesión de Supabase en una copia independiente.
-- Requiere datos, roles y autenticación importados. NO aplicar al Supabase activo.
begin;
create schema if not exists auth;
create or replace function auth.jwt() returns jsonb language sql stable as $$
 select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb)
$$;
create or replace function auth.uid() returns uuid language sql stable as $$
 select nullif(auth.jwt()->>'sub','')::uuid
$$;
create or replace function public.tiene_permiso(p_recurso text,p_accion text) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
 join public.perfil_permisos pp on pp.perfil_id=p.id
 join public.comite_auth_sesiones s on s."userId"=u.id::text
 where u.id=auth.uid() and u.activo and p.activo and pp.recurso=p_recurso and pp.accion=p_accion
 and s.id=auth.jwt()->>'session_id' and s."expiresAt">now())
$$;
create or replace function public.marcar_contrasena_actualizada() returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id
  join public.comite_auth_sesiones s on s."userId"=u.id::text
  where u.id=auth.uid() and u.activo and p.activo and s.id=auth.jwt()->>'session_id' and s."expiresAt">now())
 then raise exception 'Sesión no válida.'; end if;
 update public.usuarios set contrasena_temporal=false where id=auth.uid();
end $$;
revoke all on function public.tiene_permiso(text,text),public.marcar_contrasena_actualizada() from public,anon;
grant execute on function public.tiene_permiso(text,text),public.marcar_contrasena_actualizada() to authenticated;
commit;
