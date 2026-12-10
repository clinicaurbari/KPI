BEGIN;
ALTER TABLE public.tareas_objetivo ADD COLUMN IF NOT EXISTS horas_ejecutadas numeric(10,2) NOT NULL DEFAULT 0 CHECK(horas_ejecutadas>=0);
CREATE OR REPLACE FUNCTION public.registrar_avance_tarea_con_horas(p_tarea uuid,p_estado text,p_comentario text,p_horas numeric,p_causa text DEFAULT NULL,p_plan text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE t public.tareas_objetivo%rowtype; o public.objetivos%rowtype; v_comentario text:=trim(coalesce(p_comentario,''));
BEGIN
 IF NOT public.tiene_permiso('avances','registrar') THEN RAISE EXCEPTION 'Sin permiso para registrar avances.'; END IF;
 IF p_estado NOT IN ('pendiente','en_proceso','bloqueada','completada') OR length(v_comentario) NOT BETWEEN 1 AND 2000 THEN RAISE EXCEPTION 'Indica el estado y un comentario de hasta 2000 caracteres.'; END IF;
 IF p_horas IS NULL OR p_horas<0 OR p_horas>99999999.99 OR p_horas<>round(p_horas,2) THEN RAISE EXCEPTION 'Indica horas válidas, con hasta dos decimales.'; END IF;
 IF p_estado='bloqueada' AND (length(trim(coalesce(p_causa,'')))=0 OR length(trim(coalesce(p_plan,'')))=0) THEN RAISE EXCEPTION 'Indica la causa del bloqueo y el plan de acción.'; END IF;
 PERFORM pg_advisory_xact_lock(2048461932);
 SELECT * INTO t FROM public.tareas_objetivo WHERE id=p_tarea;
 IF NOT FOUND THEN RAISE EXCEPTION 'Tarea no disponible.'; END IF;
 SELECT * INTO o FROM public.objetivos WHERE id=t.objetivo_id AND activo FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Objetivo no disponible.'; END IF;
 SELECT * INTO t FROM public.tareas_objetivo WHERE id=p_tarea AND objetivo_id=o.id FOR UPDATE;
 IF NOT FOUND OR t.responsable_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'Solo puedes actualizar tus tareas asignadas.'; END IF;
 PERFORM public.guardar_tarea(o.id,t.id,t.titulo,t.descripcion,t.responsable_id,t.fecha_limite,p_estado,CASE WHEN p_estado='bloqueada' THEN p_causa ELSE t.causa END,CASE WHEN p_estado='bloqueada' THEN p_plan ELSE t.plan_accion END,t.evidencia_url);
 UPDATE public.tareas_objetivo SET horas_ejecutadas=horas_ejecutadas+p_horas WHERE id=t.id;
 INSERT INTO public.bitacora_avances(objetivo_id,usuario_id,horas_ejecutadas,comentario) VALUES(o.id,auth.uid(),p_horas,'Tarea «'||t.titulo||'»: '||v_comentario);
END $$;
REVOKE ALL ON FUNCTION public.registrar_avance_tarea_con_horas(uuid,text,text,numeric,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.registrar_avance_tarea_con_horas(uuid,text,text,numeric,text,text) TO authenticated;
COMMIT;
