-- 20261213010000: pantallazos en el asistente. Falla si falta la tabla de
-- imágenes o su RLS forzado, si algún rol la lee o escribe directo, si
-- quien conversa no puede adjuntar ni leer las de su hilo o la llave pública
-- sí puede, si falta la función que entrega un pantallazo del reporte o
-- alguien de afuera la alcanza, si el resumen de la corrida no dice cuántas
-- imágenes trae cada mensaje, o si el reporte no lista sus pantallazos.
--   scripts/db/query.sh production --file supabase/manual_checks/verify_assistant_screenshots.sql

select 1 / (count(*) = 1)::integer as afirma_tabla_con_rls_forzado
  from pg_class class
  join pg_namespace namespace on namespace.oid = class.relnamespace
 where namespace.nspname = 'public'
   and class.relname = 'assistant_message_images'
   and class.relrowsecurity
   and class.relforcerowsecurity;

select 1 / (not exists (
  select 1
    from unnest(array['anon', 'authenticated', 'service_role']) role_name
   cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) privilege
   where has_table_privilege(role_name, 'public.assistant_message_images', privilege)
))::integer as afirma_nadie_entra_directo;

select 1 / (
  has_function_privilege('authenticated',
    'public.assistant_attach_message_images_v1(uuid,jsonb)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.assistant_thread_images_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_attach_message_images_v1(uuid,jsonb)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_thread_images_v1(uuid)', 'EXECUTE')
)::integer as afirma_funciones_de_quien_conversa;

select 1 / (
  to_regprocedure('private.problem_report_image_v1(uuid,uuid,integer)') is not null
  and not has_function_privilege('authenticated',
    'private.problem_report_image_v1(uuid,uuid,integer)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'private.problem_report_image_v1(uuid,uuid,integer)', 'EXECUTE')
)::integer as afirma_pantallazo_del_reporte_sin_acceso_externo;

select 1 / (position('imageCount' in pg_get_functiondef(
  'public.assistant_run_snapshot_internal_v1(uuid,boolean,uuid,bigint,timestamptz)'::regprocedure
)) > 0)::integer as afirma_resumen_cuenta_imagenes;

select 1 / (position('''images''' in pg_get_functiondef(
  'private.problem_report_get_v1(uuid,uuid)'::regprocedure
)) > 0)::integer as afirma_reporte_lista_pantallazos;
