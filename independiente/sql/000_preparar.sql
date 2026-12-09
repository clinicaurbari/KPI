-- Preparación mínima de compatibilidad para la copia independiente PostgreSQL.
-- Roles sin inicio de sesión; no ejecutarlo en la base Supabase activa.
begin;
do $$ begin
 if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
 if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
 if not exists(select 1 from pg_roles where rolname='supabase_auth_admin') then create role supabase_auth_admin nologin; end if;
end $$;
create extension if not exists pgcrypto;
create schema auth;
-- Registro de identidad heredado: no aloja un servicio Supabase.
create table auth.users (
 id uuid primary key, email text, encrypted_password text,
 raw_user_meta_data jsonb default '{}'::jsonb, email_confirmed_at timestamptz,
 invited_at timestamptz, created_at timestamptz, updated_at timestamptz
);
-- Compatibilidad para crear las funciones existentes antes de sustituir sus sesiones.
create table auth.sessions(id uuid primary key,user_id uuid references auth.users(id));
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb) $$;
create function auth.uid() returns uuid language sql stable as $$ select nullif(auth.jwt()->>'sub','')::uuid $$;
grant usage on schema auth to anon,authenticated;
grant execute on function auth.uid(),auth.jwt() to anon,authenticated;
commit;
