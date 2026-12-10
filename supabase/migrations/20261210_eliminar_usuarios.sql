BEGIN;
ALTER TABLE public.perfil_permisos DROP CONSTRAINT perfil_permisos_accion_check;
ALTER TABLE public.perfil_permisos ADD CONSTRAINT perfil_permisos_accion_check CHECK (accion IN ('consultar','crear','editar','retirar','registrar','validar','reabrir','administrar','eliminar'));
INSERT INTO public.perfil_permisos(perfil_id,recurso,accion) SELECT id,'usuarios','eliminar' FROM public.perfiles_acceso WHERE es_administrador ON CONFLICT DO NOTHING;
CREATE OR REPLACE FUNCTION public.eliminar_usuario_independiente(p_usuario uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_id uuid;
BEGIN
 PERFORM pg_advisory_xact_lock(2048461921);
 IF NOT public.tiene_permiso('usuarios','eliminar') THEN RAISE EXCEPTION 'Sin permiso para eliminar usuarios.'; END IF;
 IF p_usuario=auth.uid() THEN RAISE EXCEPTION 'No puedes eliminar tu propia cuenta.'; END IF;
 SELECT id INTO v_id FROM public.usuarios WHERE id=p_usuario FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Usuario inexistente.'; END IF;
 IF EXISTS (SELECT 1 FROM public.area_responsables WHERE usuario_id=p_usuario OR created_by=p_usuario) OR EXISTS (SELECT 1 FROM public.objetivos WHERE creado_por=p_usuario OR responsable_id=p_usuario OR validado_por=p_usuario) OR EXISTS (SELECT 1 FROM public.tareas_objetivo WHERE creado_por=p_usuario OR responsable_id=p_usuario) OR EXISTS (SELECT 1 FROM public.bitacora_avances WHERE usuario_id=p_usuario) OR EXISTS (SELECT 1 FROM public.actas WHERE generado_por=p_usuario) OR EXISTS (SELECT 1 FROM public.auditoria_administrativa WHERE actor_id=p_usuario) THEN RAISE EXCEPTION 'El usuario tiene historial relacionado. Deshabilítalo para conservarlo.'; END IF;
 DELETE FROM public.usuario_acceso_area WHERE usuario_id=p_usuario;
 DELETE FROM public.comite_auth_usuarios WHERE id=p_usuario::text;
 DELETE FROM auth.users WHERE id=p_usuario;
 IF EXISTS(SELECT 1 FROM public.usuarios WHERE id=p_usuario) THEN DELETE FROM public.usuarios WHERE id=p_usuario; END IF;
 IF NOT public.hay_administrador_operativo() THEN RAISE EXCEPTION 'Debe conservarse un administrador operativo.'; END IF;
 EXCEPTION WHEN foreign_key_violation THEN RAISE EXCEPTION 'El usuario tiene registros relacionados. Deshabilítalo para conservarlos.';
END $$;
REVOKE ALL ON FUNCTION public.eliminar_usuario_independiente(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.eliminar_usuario_independiente(uuid) TO authenticated;
COMMIT;
