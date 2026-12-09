-- Borrador: publicar únicamente con autorización para modificar Supabase.
begin;
create or replace function public.historial_tareas_objetivo(p_objetivo uuid)
returns table(id uuid,usuario text,accion text,fecha timestamptz,tarea text,antes jsonb,despues jsonb)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not public.tiene_permiso('avances','consultar') or not public.puede_consultar_objetivo(p_objetivo) then
  raise exception 'Sin permiso para consultar el historial.';
 end if;
 return query
 select a.id,coalesce(actor.nombre,'Usuario no disponible'),a.accion,a.created_at,
  coalesce(a.datos_nuevos->>'titulo',a.datos_anteriores->>'titulo','Tarea'),
  case when a.datos_anteriores is null then null else
   jsonb_build_object('titulo',a.datos_anteriores->'titulo','descripcion',a.datos_anteriores->'descripcion',
    'responsable',coalesce(ant.nombre,a.datos_anteriores->>'responsable_id'),'fecha_limite',a.datos_anteriores->'fecha_limite',
    'estado',a.datos_anteriores->'estado','causa',a.datos_anteriores->'causa','plan_accion',a.datos_anteriores->'plan_accion','evidencia_url',a.datos_anteriores->'evidencia_url') end,
  case when a.datos_nuevos is null then null else
   jsonb_build_object('titulo',a.datos_nuevos->'titulo','descripcion',a.datos_nuevos->'descripcion',
    'responsable',coalesce(nue.nombre,a.datos_nuevos->>'responsable_id'),'fecha_limite',a.datos_nuevos->'fecha_limite',
    'estado',a.datos_nuevos->'estado','causa',a.datos_nuevos->'causa','plan_accion',a.datos_nuevos->'plan_accion','evidencia_url',a.datos_nuevos->'evidencia_url') end
 from public.auditoria_administrativa a
 left join public.usuarios actor on actor.id=a.actor_id
 left join public.usuarios ant on ant.id::text=a.datos_anteriores->>'responsable_id'
 left join public.usuarios nue on nue.id::text=a.datos_nuevos->>'responsable_id'
 where a.entidad='tareas_objetivo' and coalesce(a.datos_nuevos->>'objetivo_id',a.datos_anteriores->>'objetivo_id')=p_objetivo::text
 order by a.created_at desc,a.id desc;
end $$;
revoke all on function public.historial_tareas_objetivo(uuid) from public,anon;
grant execute on function public.historial_tareas_objetivo(uuid) to authenticated;
commit;
