-- Ejecutar solo en la copia independiente, antes del corte y con fuente detenida.
-- Las contraseñas no se descifran ni se muestran: se copian sus hashes existentes.
-- No ejecutar contra el proyecto Supabase de producción.
begin;
-- Abortamos ante colisiones para no mezclar identidades ni cambiar claves silenciosamente.
do $$
begin
 if exists(select 1 from public.comite_auth_usuarios) or exists(select 1 from public.comite_auth_cuentas) then
  raise exception 'El destino de autenticación no está vacío; revisar antes de importar.';
 end if;
 if exists(select 1 from public.usuarios u join auth.users a on a.id=u.id group by lower(a.email) having count(*)>1) then
  raise exception 'Hay correos duplicados que requieren revisión.';
 end if;
 if exists(select 1 from public.usuarios u left join auth.users a on a.id=u.id where a.id is null or a.email is null or trim(a.email)='') then
  raise exception 'Hay usuarios sin identidad o correo; revisar antes de importar.';
 end if;
end $$;
insert into public.comite_auth_usuarios(id,name,email,"emailVerified","createdAt","updatedAt")
select u.id::text,u.nombre,lower(trim(a.email)),a.email_confirmed_at is not null,coalesce(a.created_at,now()),coalesce(a.updated_at,now())
from public.usuarios u join auth.users a on a.id=u.id;
insert into public.comite_auth_cuentas(id,"accountId","providerId","userId",password,"createdAt","updatedAt")
select gen_random_uuid()::text,u.id::text,'credential',u.id::text,a.encrypted_password,now(),now()
from public.usuarios u join auth.users a on a.id=u.id
where a.encrypted_password is not null and a.encrypted_password<>'';
commit;
