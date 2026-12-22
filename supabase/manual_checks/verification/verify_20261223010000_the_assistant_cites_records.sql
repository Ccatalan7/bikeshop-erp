-- 20261223010000: citar registros en el asistente. Falla si falta la columna
-- del mensaje, si quien conversa no puede buscar ni citar o la llave pública sí,
-- si alguien alcanza las piezas que reciben el taller como argumento, si alguna
-- función con privilegios queda sin su `search_path`, o si «PG 764» deja de ser
-- el mismo número que «PG-00764».
--   scripts/db/query.sh production --file supabase/manual_checks/verification/verify_20261223010000_the_assistant_cites_records.sql

select 1 / (count(*) = 1)::integer as afirma_columna_del_mensaje
  from information_schema.columns
 where table_schema = 'public' and table_name = 'assistant_messages'
   and column_name = 'record_refs' and data_type = 'jsonb' and is_nullable = 'NO';

select 1 / (
  has_function_privilege('authenticated',
    'public.assistant_reference_search_v1(text,jsonb,integer)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.assistant_turn_references_v1(uuid,jsonb)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_reference_search_v1(text,jsonb,integer)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_turn_references_v1(uuid,jsonb)', 'EXECUTE')
)::integer as afirma_quien_busca_y_cita;

select 1 / (not exists (
  select 1 from unnest(array[
    'public.assistant_reference_rows_internal_v1(uuid,jsonb,jsonb)',
    'public.assistant_references_numbered_internal_v1(uuid,jsonb,text,text)',
    'public.assistant_reference_facts_internal_v1(uuid,jsonb,text,uuid)']) piece
  cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
  where has_function_privilege(role_name, piece, 'EXECUTE')
))::integer as afirma_piezas_cerradas;

select 1 / (count(*) = 2)::integer as afirma_privilegio_con_su_camino
  from pg_proc
 where pronamespace = 'public'::regnamespace and prosecdef
   and proname in ('assistant_reference_search_v1', 'assistant_turn_references_v1')
   and exists (select 1 from unnest(proconfig) setting where setting like 'search_path=%');

select 1 / (
  public.assistant_document_key_internal_v1('PG 764') = 'PG-764'
  and public.assistant_document_key_internal_v1('PG-00764') = 'PG-764'
)::integer as afirma_mismo_numero;
