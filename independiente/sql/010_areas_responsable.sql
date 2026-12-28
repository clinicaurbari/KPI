BEGIN;
CREATE POLICY areas_responsable_vigente ON public.areas
 FOR SELECT TO authenticated USING (
  activa AND EXISTS (
   SELECT 1 FROM public.area_responsables r
   WHERE r.area_id=areas.id AND r.usuario_id=auth.uid() AND r.asignado_hasta IS NULL
  )
 );
COMMIT;
