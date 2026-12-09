-- Ejecutar únicamente en el PostgreSQL independiente con una cuenta administradora.
-- La contraseña del rol se configura por un canal seguro, nunca en este archivo.
begin;
do $$ begin
 if not exists(select 1 from pg_roles where rolname='comite_backend') then
  create role comite_backend login noinherit nosuperuser nocreatedb nocreaterole nobypassrls;
 end if;
 if exists(select 1 from pg_roles where rolname='comite_backend' and (rolsuper or rolbypassrls or rolcreatedb or rolcreaterole or not rolcanlogin)) then raise exception 'El rol comite_backend existente tiene privilegios incompatibles.'; end if;
end $$;
grant authenticated to comite_backend;
grant usage on schema public to comite_backend;
grant select,insert,update,delete on public.comite_auth_usuarios,public.comite_auth_sesiones,public.comite_auth_cuentas,public.comite_auth_verificaciones,public.comite_auth_limites to comite_backend;
create or replace function public.independiente_usuario_activo(p_usuario text) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id where u.id::text=p_usuario and u.activo and p.activo)
$$;
revoke all on function public.independiente_usuario_activo(text) from public,anon,authenticated;
grant execute on function public.independiente_usuario_activo(text) to comite_backend;
commit;
