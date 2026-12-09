-- BORRADOR: al activar el hook se bloquean TODOS los correos de Auth,
-- incluidos cambios de correo y confirmaciones, no solo invitaciones.
begin;
create or replace function public.bloquear_correos_auth(event jsonb) returns jsonb
language sql immutable set search_path=public,pg_temp as $$
 select jsonb_build_object('error',jsonb_build_object('http_code',403,'message','Solicita acceso al administrador.'))
$$;
revoke all on function public.bloquear_correos_auth(jsonb) from public,anon,authenticated,service_role;
grant usage on schema public to supabase_auth_admin;
grant execute on function public.bloquear_correos_auth(jsonb) to supabase_auth_admin;
commit;
