BEGIN;
CREATE OR REPLACE FUNCTION public.editar_area_responsable(p_area uuid,p_nombre text,p_codigo text,p_descripcion text,p_color text,p_responsable uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF NOT public.tiene_permiso('areas','administrar') OR NOT public.tiene_permiso('usuarios','consultar') THEN RAISE EXCEPTION 'Sin permiso para administrar áreas.'; END IF;
 IF length(trim(coalesce(p_nombre,''))) NOT BETWEEN 1 AND 200 OR length(trim(coalesce(p_codigo,''))) NOT BETWEEN 1 AND 8 OR coalesce(p_color,'') !~ '^#[0-9a-fA-F]{6}$' OR length(coalesce(p_descripcion,''))>10000 THEN RAISE EXCEPTION 'Revisa los datos del área.'; END IF;
 IF p_responsable IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.usuarios WHERE id=p_responsable AND activo) THEN RAISE EXCEPTION 'El responsable debe ser un usuario activo.'; END IF;
 PERFORM 1 FROM public.areas WHERE id=p_area FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Área no encontrada.'; END IF;
 UPDATE public.areas SET nombre=trim(p_nombre),codigo=upper(trim(p_codigo)),descripcion=nullif(trim(p_descripcion),''),color=p_color WHERE id=p_area;
 IF (SELECT count(*) FROM public.area_responsables WHERE area_id=p_area AND asignado_hasta IS NULL)<>(CASE WHEN p_responsable IS NULL THEN 0 ELSE 1 END) OR (p_responsable IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.area_responsables WHERE area_id=p_area AND usuario_id=p_responsable AND asignado_hasta IS NULL)) THEN
  UPDATE public.area_responsables SET asignado_hasta=now() WHERE area_id=p_area AND asignado_hasta IS NULL;
  IF p_responsable IS NOT NULL THEN INSERT INTO public.area_responsables(area_id,usuario_id,es_principal,created_by) VALUES(p_area,p_responsable,true,auth.uid()); END IF;
 END IF;
END $$;
REVOKE ALL ON FUNCTION public.editar_area_responsable(uuid,text,text,text,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.editar_area_responsable(uuid,text,text,text,text,uuid) TO authenticated;
COMMIT;
