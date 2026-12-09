-- Esquema de autenticación independiente: solo para una base aislada de migración.
-- No aplicar en el proyecto Supabase ni en producción sin un plan de corte.
begin;
create table public.comite_auth_usuarios (
 id text primary key default gen_random_uuid()::text, name text not null, email text not null unique,
 "emailVerified" boolean not null default false, image text,
 "createdAt" timestamptz not null, "updatedAt" timestamptz not null
);
create table public.comite_auth_sesiones (
 id text primary key default gen_random_uuid()::text, "expiresAt" timestamptz not null, token text not null unique,
 "createdAt" timestamptz not null, "updatedAt" timestamptz not null,
 "ipAddress" text, "userAgent" text,
 "userId" text not null references public.comite_auth_usuarios(id) on delete cascade
);
create index comite_auth_sesiones_usuario_idx on public.comite_auth_sesiones("userId");
create table public.comite_auth_cuentas (
 id text primary key default gen_random_uuid()::text, "accountId" text not null, "providerId" text not null,
 "userId" text not null references public.comite_auth_usuarios(id) on delete cascade,
 "accessToken" text, "refreshToken" text, "idToken" text,
 "accessTokenExpiresAt" timestamptz, "refreshTokenExpiresAt" timestamptz,
 scope text, password text, "createdAt" timestamptz not null, "updatedAt" timestamptz not null,
 unique("providerId", "accountId")
);
create index comite_auth_cuentas_usuario_idx on public.comite_auth_cuentas("userId");
create table public.comite_auth_verificaciones (
 id text primary key default gen_random_uuid()::text, identifier text not null, value text not null,
 "expiresAt" timestamptz not null, "createdAt" timestamptz not null, "updatedAt" timestamptz not null
);
create index comite_auth_verificaciones_identificador_idx on public.comite_auth_verificaciones(identifier);
create table public.comite_auth_limites (
 id text primary key default gen_random_uuid()::text, key text not null unique, count integer not null, "lastRequest" bigint not null
);
-- Las credenciales y sesiones no forman parte de los datos consultables por el navegador.
revoke all on public.comite_auth_usuarios,public.comite_auth_sesiones,public.comite_auth_cuentas,public.comite_auth_verificaciones,public.comite_auth_limites from public, anon, authenticated;
commit;
