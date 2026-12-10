BEGIN;
CREATE OR REPLACE FUNCTION public.crear_cuenta_con_responsabilidad(p_nombre text,p_email text,p_perfil uuid,p_accesos jsonb,p_hash text,p_area uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_id uuid;
BEGIN
 IF p_area IS NOT NULL THEN
  IF NOT public.tiene_permiso('areas','administrar') THEN RAISE EXCEPTION 'Sin permiso para asignar responsables.'; END IF;
  PERFORM 1 FROM public.areas WHERE id=p_area AND activa FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Área no encontrada o inactiva.'; END IF;
  IF EXISTS(SELECT 1 FROM public.area_responsables WHERE area_id=p_area AND asignado_hasta IS NULL) THEN RAISE EXCEPTION 'El área ya tiene responsable. Cambia la asignación desde Áreas.'; END IF;
 END IF;
 v_id:=public.crear_cuenta_independiente(p_nombre,p_email,p_perfil,p_accesos,p_hash);
 IF p_area IS NOT NULL THEN INSERT INTO public.area_responsables(area_id,usuario_id,es_principal,created_by) VALUES(p_area,v_id,true,auth.uid()); END IF;
 RETURN v_id;
END $$;
CREATE OR REPLACE FUNCTION public.editar_usuario_independiente(p_usuario uuid,p_nombre text,p_email text,p_perfil uuid,p_activo boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_email text:=lower(trim(p_email));
BEGIN
 IF NOT public.tiene_permiso('usuarios','administrar') THEN RAISE EXCEPTION 'Sin permiso para administrar usuarios.'; END IF;
 IF length(trim(coalesce(p_nombre,''))) NOT BETWEEN 1 AND 200 OR length(v_email) NOT BETWEEN 3 AND 254 OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN RAISE EXCEPTION 'Revisa el nombre y el correo.'; END IF;
 PERFORM public.cambiar_perfil_usuario(p_usuario,p_perfil,p_activo);
 UPDATE public.usuarios SET nombre=trim(p_nombre),email=v_email WHERE id=p_usuario;
 UPDATE public.comite_auth_usuarios SET name=trim(p_nombre),email=v_email,"updatedAt"=now() WHERE id=p_usuario::text;
 IF NOT FOUND THEN RAISE EXCEPTION 'Cuenta de acceso no encontrada.'; END IF;
 UPDATE auth.users SET email=v_email,raw_user_meta_data=coalesce(raw_user_meta_data,'{}'::jsonb)||jsonb_build_object('nombre',trim(p_nombre)) WHERE id=p_usuario;
 IF NOT FOUND THEN RAISE EXCEPTION 'Identidad de usuario no encontrada.'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.crear_cuenta_con_responsabilidad(text,text,uuid,jsonb,text,uuid),public.editar_usuario_independiente(uuid,text,text,uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.crear_cuenta_con_responsabilidad(text,text,uuid,jsonb,text,uuid),public.editar_usuario_independiente(uuid,text,text,uuid,boolean) TO authenticated;
COMMIT;
