BEGIN;
CREATE TABLE public.tipos_metrica (
 codigo text PRIMARY KEY,
 nombre text NOT NULL,
 unidad text,
 maximo numeric,
 orden integer NOT NULL
);
INSERT INTO public.tipos_metrica VALUES
 ('manual','Manual',null,null,1),
 ('monto','Monto','Bs',null,2),
 ('porcentaje','Porcentaje','%',100,3),
 ('tareas','Tareas realizadas',null,null,4);
REVOKE ALL ON public.tipos_metrica FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.tipos_metrica TO authenticated;
ALTER TABLE public.tipos_metrica ENABLE ROW LEVEL SECURITY;
CREATE POLICY lectura_tipos_metrica ON public.tipos_metrica
 FOR SELECT TO authenticated USING (true);
ALTER TABLE public.objetivos
 ADD COLUMN tipo_metrica text NOT NULL DEFAULT 'manual' REFERENCES public.tipos_metrica(codigo),
 ADD COLUMN valor_actual numeric;
GRANT UPDATE(tipo_metrica,meta_valor,meta_unidad) ON public.objetivos TO authenticated;
ALTER TABLE public.objetivos DISABLE TRIGGER USER;
UPDATE public.objetivos o SET tipo_metrica='tareas'
 WHERE EXISTS (SELECT 1 FROM public.tareas_objetivo t WHERE t.objetivo_id=o.id);
ALTER TABLE public.objetivos ENABLE TRIGGER USER;

CREATE FUNCTION public.configurar_metrica() RETURNS trigger LANGUAGE plpgsql
SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE m public.tipos_metrica; total integer; listas integer;
BEGIN
 IF TG_OP='UPDATE' AND (NEW.tipo_metrica,NEW.meta_valor,NEW.meta_unidad)
   IS NOT DISTINCT FROM (OLD.tipo_metrica,OLD.meta_valor,OLD.meta_unidad) THEN RETURN NEW; END IF;
 SELECT * INTO STRICT m FROM public.tipos_metrica WHERE codigo=NEW.tipo_metrica;
 IF m.unidad IS NOT NULL AND (NEW.meta_valor IS NULL OR NEW.meta_valor<=0 OR
    NEW.meta_valor>999999999999.99 OR NEW.meta_valor<>round(NEW.meta_valor,2)
    OR NEW.meta_valor>m.maximo OR NEW.meta_unidad IS DISTINCT FROM m.unidad) THEN
   RAISE EXCEPTION 'Revisa la meta y su unidad.';
 END IF;
 IF TG_OP='INSERT' THEN
   IF NEW.valor_actual IS NOT NULL THEN RAISE EXCEPTION 'Registre el valor desde Actualizar.'; END IF;
   RETURN NEW;
 END IF;
 IF NOT public.tiene_permiso('objetivos','editar') THEN RAISE EXCEPTION 'Sin permiso para cambiar la métrica.'; END IF;
 IF NEW.tipo_metrica<>OLD.tipo_metrica THEN NEW.valor_actual:=NULL; END IF;
 IF NEW.tipo_metrica='manual' THEN RETURN NEW; END IF;
 IF NEW.tipo_metrica='tareas' THEN
   SELECT count(*),count(*) FILTER (WHERE estado='completada') INTO total,listas
   FROM public.tareas_objetivo WHERE objetivo_id=NEW.id;
   NEW.porcentaje_avance:=coalesce(round(100.0*listas/nullif(total,0),2),0);
 ELSIF NEW.valor_actual IS NOT NULL THEN
   NEW.porcentaje_avance:=least(100,round(100*NEW.valor_actual/NEW.meta_valor,2));
 ELSE
   RETURN NEW;
 END IF;
 NEW.estado:=CASE WHEN NEW.porcentaje_avance=100 THEN 'concluido_pendiente_validacion'::public.objective_status
   WHEN NEW.porcentaje_avance>0 THEN 'en_proceso'::public.objective_status ELSE 'no_iniciado'::public.objective_status END;
 NEW.fecha_finalizacion_real:=CASE WHEN NEW.porcentaje_avance=100 THEN coalesce(OLD.fecha_finalizacion_real,now()) END;
 IF NEW.porcentaje_avance<>OLD.porcentaje_avance THEN
   INSERT INTO public.bitacora_avances(objetivo_id,usuario_id,porcentaje_anterior,porcentaje_nuevo,comentario)
   VALUES(NEW.id,auth.uid(),OLD.porcentaje_avance,NEW.porcentaje_avance,'Cambio de métrica o meta');
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER z_configurar_metrica BEFORE INSERT OR UPDATE OF tipo_metrica,meta_valor,meta_unidad
 ON public.objetivos FOR EACH ROW EXECUTE FUNCTION public.configurar_metrica();

CREATE FUNCTION public.registrar_medicion(p_objetivo uuid,p_tipo text,p_valor numeric,p_horas numeric,
 p_comentario text,p_causa_raiz text,p_plan_accion text,p_evidencia_url text,p_estado public.objective_status)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE o public.objetivos; m public.tipos_metrica; resultado uuid;
BEGIN
 SELECT * INTO o FROM public.objetivos WHERE id=p_objetivo FOR UPDATE;
 IF NOT FOUND OR o.tipo_metrica IS DISTINCT FROM p_tipo OR p_tipo IN ('manual','tareas') THEN
   RAISE EXCEPTION 'Revise el tipo de métrica del objetivo.';
 END IF;
 SELECT * INTO STRICT m FROM public.tipos_metrica WHERE codigo=p_tipo;
 IF p_valor IS NULL OR p_valor<0 OR p_valor>999999999999.99 OR p_valor<>round(p_valor,2)
    OR p_valor>m.maximo THEN RAISE EXCEPTION 'Valor actual fuera de rango.'; END IF;
 resultado:=public.registrar_avance_manual_legacy(p_objetivo,least(100,round(100*p_valor/o.meta_valor,2)),
   p_horas,concat(p_valor,' ',m.unidad,' / ',o.meta_valor,' ',m.unidad,' · ',p_comentario),
   p_causa_raiz,p_plan_accion,p_evidencia_url,p_estado);
 UPDATE public.objetivos SET valor_actual=p_valor WHERE id=p_objetivo;
 RETURN resultado;
END $$;
REVOKE ALL ON FUNCTION public.registrar_medicion(uuid,text,numeric,numeric,text,text,text,text,public.objective_status) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.registrar_medicion(uuid,text,numeric,numeric,text,text,text,text,public.objective_status) TO authenticated;

CREATE OR REPLACE FUNCTION "public"."registrar_avance"("p_objetivo" "uuid", "p_porcentaje" numeric, "p_horas" numeric, "p_comentario" "text", "p_causa_raiz" "text" DEFAULT NULL::"text", "p_plan_accion" "text" DEFAULT NULL::"text", "p_evidencia_url" "text" DEFAULT NULL::"text", "p_estado" "public"."objective_status" DEFAULT NULL::"public"."objective_status") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
 if not public.tiene_permiso('avances','registrar') or not public.puede_consultar_objetivo(p_objetivo) then raise exception 'Sin permiso para registrar avances.'; end if;
 perform 1 from public.objetivos where id=p_objetivo for update;
 if exists(select 1 from public.objetivos where id=p_objetivo and tipo_metrica<>'manual') then raise exception 'El avance de este objetivo requiere su métrica configurada.'; end if;
 return public.registrar_avance_manual_legacy(p_objetivo,p_porcentaje,p_horas,p_comentario,p_causa_raiz,p_plan_accion,p_evidencia_url,p_estado);
end $$;

CREATE OR REPLACE FUNCTION "public"."guardar_tarea"("p_objetivo" "uuid", "p_tarea" "uuid", "p_titulo" "text", "p_descripcion" "text", "p_responsable" "uuid", "p_fecha" "date", "p_estado" "text", "p_causa" "text" DEFAULT NULL::"text", "p_plan" "text" DEFAULT NULL::"text", "p_evidencia" "text" DEFAULT NULL::"text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare o public.objetivos%rowtype; t public.tareas_objetivo%rowtype; v_id uuid; v_total integer; v_listas integer; v_avance numeric; v_estado public.objective_status;
begin
 perform pg_advisory_xact_lock(2048461932);
 select * into o from public.objetivos where id=p_objetivo and activo for update;
 if not found or not public.puede_consultar_objetivo(p_objetivo) then raise exception 'Objetivo no disponible.'; end if;
 if o.estado='validado_cerrado' then raise exception 'El objetivo está cerrado; debe reabrirse.'; end if;
 if not public.tiene_permiso('avances','registrar') or not public.puede_acceder_area(o.area_principal_id,true) then raise exception 'Sin permiso de registro en el área.'; end if;
 if o.responsable_id is null then raise exception 'Asigne primero un responsable al objetivo.'; end if;
 if not public.responsable_habilitado_area(p_responsable,o.area_principal_id) then raise exception 'El responsable debe estar habilitado para registrar en el área.'; end if;
 if p_fecha is null or p_fecha>o.fecha_limite then raise exception 'La fecha de la tarea debe ser igual o anterior al límite del objetivo.'; end if;
 if p_tarea is null then
  insert into public.tareas_objetivo(objetivo_id,titulo,descripcion,responsable_id,fecha_limite,estado,causa,plan_accion,evidencia_url,creado_por)
  values(p_objetivo,trim(p_titulo),coalesce(trim(p_descripcion),''),p_responsable,p_fecha,p_estado,nullif(trim(p_causa),''),nullif(trim(p_plan),''),nullif(trim(p_evidencia),''),auth.uid()) returning id into v_id;
 else
  select * into t from public.tareas_objetivo where id=p_tarea and objetivo_id=p_objetivo for update;
  if not found then raise exception 'Tarea inexistente.'; end if;
  update public.tareas_objetivo set titulo=trim(p_titulo),descripcion=coalesce(trim(p_descripcion),''),responsable_id=p_responsable,fecha_limite=p_fecha,estado=p_estado,causa=nullif(trim(p_causa),''),plan_accion=nullif(trim(p_plan),''),evidencia_url=nullif(trim(p_evidencia),''),updated_at=now() where id=p_tarea;
  v_id:=p_tarea;
 end if;
 if o.tipo_metrica<>'tareas' then return v_id; end if;
 select count(*),count(*) filter(where estado='completada') into v_total,v_listas from public.tareas_objetivo where objetivo_id=p_objetivo;
 v_avance:=round(v_listas::numeric*100/v_total,2);
 v_estado:=case when v_listas=v_total then 'concluido_pendiente_validacion'::public.objective_status when exists(select 1 from public.tareas_objetivo where objetivo_id=p_objetivo and estado='bloqueada') then 'en_riesgo'::public.objective_status when exists(select 1 from public.tareas_objetivo where objetivo_id=p_objetivo and estado<>'pendiente') then 'en_proceso'::public.objective_status else 'no_iniciado'::public.objective_status end;
 perform set_config('app.operacion_ejecucion','autorizada',true);
 update public.objetivos set porcentaje_avance=v_avance,estado=v_estado,fecha_finalizacion_real=case when v_listas=v_total then coalesce(fecha_finalizacion_real,now()) else null end where id=p_objetivo;
 perform set_config('app.operacion_ejecucion','',true);
 insert into public.bitacora_avances(objetivo_id,usuario_id,porcentaje_anterior,porcentaje_nuevo,comentario) values(p_objetivo,auth.uid(),o.porcentaje_avance,v_avance,'Actualización de tareas');
 return v_id;
end $$;

CREATE FUNCTION public.recalcular_al_eliminar_tarea() RETURNS trigger LANGUAGE plpgsql
SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE o public.objetivos; total integer; listas integer; avance numeric; estado_nuevo public.objective_status;
BEGIN
 SELECT * INTO o FROM public.objetivos WHERE id=OLD.objetivo_id AND tipo_metrica='tareas' FOR UPDATE;
 IF NOT FOUND THEN RETURN OLD; END IF;
 SELECT count(*),count(*) FILTER (WHERE estado='completada'),
   CASE WHEN bool_and(estado='completada') THEN 'concluido_pendiente_validacion'::public.objective_status
        WHEN bool_or(estado='bloqueada') THEN 'en_riesgo'::public.objective_status
        WHEN bool_or(estado<>'pendiente') THEN 'en_proceso'::public.objective_status
        ELSE 'no_iniciado'::public.objective_status END
 INTO total,listas,estado_nuevo FROM public.tareas_objetivo WHERE objetivo_id=o.id;
 avance:=coalesce(round(100.0*listas/nullif(total,0),2),0);
 PERFORM set_config('app.operacion_ejecucion','autorizada',true);
 UPDATE public.objetivos SET porcentaje_avance=avance,estado=estado_nuevo,
   fecha_finalizacion_real=CASE WHEN avance=100 THEN coalesce(o.fecha_finalizacion_real,now()) END WHERE id=o.id;
 PERFORM set_config('app.operacion_ejecucion','',true);
 INSERT INTO public.bitacora_avances(objetivo_id,usuario_id,porcentaje_anterior,porcentaje_nuevo,comentario)
 VALUES(o.id,auth.uid(),o.porcentaje_avance,avance,'Eliminación de tarea');
 RETURN OLD;
END $$;
CREATE TRIGGER recalcular_al_eliminar_tarea AFTER DELETE ON public.tareas_objetivo
 FOR EACH ROW EXECUTE FUNCTION public.recalcular_al_eliminar_tarea();
NOTIFY pgrst, 'reload schema';
COMMIT;
