BEGIN;
ALTER TABLE public.perfil_permisos DROP CONSTRAINT perfil_permisos_accion_check;
ALTER TABLE public.perfil_permisos ADD CONSTRAINT perfil_permisos_accion_check CHECK (accion IN ('consultar','crear','editar','retirar','registrar','validar','reabrir','administrar','eliminar'));
INSERT INTO public.perfil_permisos(perfil_id,recurso,accion) SELECT id,'usuarios','eliminar' FROM public.perfiles_acceso WHERE es_administrador ON CONFLICT DO NOTHING;
COMMIT;
