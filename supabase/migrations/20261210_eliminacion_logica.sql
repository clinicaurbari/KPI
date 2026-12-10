BEGIN;
ALTER TABLE public.usuarios ADD COLUMN IF NOT EXISTS eliminado boolean NOT NULL DEFAULT false;
ALTER TABLE public.areas ADD COLUMN IF NOT EXISTS eliminado boolean NOT NULL DEFAULT false;
INSERT INTO public.perfil_permisos(perfil_id,recurso,accion) SELECT id,'areas','eliminar' FROM public.perfiles_acceso WHERE es_administrador ON CONFLICT DO NOTHING;
CREATE OR REPLACE FUNCTION public.eliminar_usuario_independiente(p_usuario uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE u public.usuarios%rowtype;
BEGIN
 PERFORM pg_advisory_xact_lock(2048461921);
 IF NOT public.tiene_permiso('usuarios','eliminar') THEN RAISE EXCEPTION 'Sin permiso para eliminar usuarios.'; END IF;
 IF p_usuario=auth.uid() THEN RAISE EXCEPTION 'No puedes eliminar tu propia cuenta.'; END IF;
 SELECT * INTO u FROM public.usuarios WHERE id=p_usuario AND NOT eliminado FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Usuario inexistente.'; END IF;
 UPDATE public.usuarios SET activo=false,eliminado=true WHERE id=p_usuario;
 IF NOT public.hay_administrador_operativo() THEN RAISE EXCEPTION 'Debe conservarse un administrador operativo.'; END IF;
 DELETE FROM public.comite_auth_sesiones WHERE "userId"=p_usuario::text;
END $$;
CREATE OR REPLACE FUNCTION public.eliminar_area_independiente(p_area uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF NOT public.tiene_permiso('areas','eliminar') THEN RAISE EXCEPTION 'Sin permiso para eliminar áreas.'; END IF;
 PERFORM 1 FROM public.areas WHERE id=p_area AND NOT eliminado FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Área inexistente.'; END IF;
 IF EXISTS(SELECT 1 FROM public.objetivos WHERE area_principal_id=p_area AND activo AND estado<>'validado_cerrado') THEN RAISE EXCEPTION 'El área tiene objetivos activos. Ciérralos o reasígnalos antes de eliminarla.'; END IF;
 UPDATE public.areas SET activa=false,eliminado=true WHERE id=p_area AND NOT eliminado;
 IF NOT FOUND THEN RAISE EXCEPTION 'Área inexistente.'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.eliminar_usuario_independiente(uuid),public.eliminar_area_independiente(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.eliminar_usuario_independiente(uuid),public.eliminar_area_independiente(uuid) TO authenticated;
COMMIT;
