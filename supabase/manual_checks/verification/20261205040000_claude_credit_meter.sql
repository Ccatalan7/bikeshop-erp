-- Read-back de 20261205040000_claude_credit_meter.
select 1 / (case when (select relrowsecurity from pg_class where oid = 'public.ai_usage_events'::regclass)
  and (select relrowsecurity from pg_class where oid = 'public.ai_credit_settings'::regclass)
  and not has_table_privilege('authenticated', 'public.ai_usage_events', 'select')
  and not has_table_privilege('authenticated', 'public.ai_credit_settings', 'select')
  and not has_table_privilege('anon', 'public.ai_credit_settings', 'select')
then 1 else 0 end) as las_tablas_del_medidor_no_se_leen_directo;

select 1 / (case when has_function_privilege('service_role',
    'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint)', 'execute')
  and not has_function_privilege('authenticated',
    'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint)', 'execute')
  and not has_function_privilege('anon',
    'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint)', 'execute')
then 1 else 0 end) as solo_el_servidor_anota_gasto;

select 1 / (case when has_function_privilege('authenticated', 'public.ai_credit_status_v1()', 'execute')
  and has_function_privilege('authenticated', 'public.ai_credit_settings_set_v1(numeric,integer)', 'execute')
  and has_function_privilege('authenticated', 'public.ai_credit_anchor_set_v1(numeric)', 'execute')
  and has_function_privilege('authenticated', 'public.assistant_run_meta_v1(uuid[])', 'execute')
  and not has_function_privilege('anon', 'public.ai_credit_status_v1()', 'execute')
  and not has_function_privilege('anon', 'public.assistant_run_meta_v1(uuid[])', 'execute')
then 1 else 0 end) as la_app_lee_el_medidor_con_sesion;

select 1 / (case when (select cycle_start from private.ai_credit_cycle(25, '2026-12-04 12:00:00-03', 'America/Santiago'))
    = '2026-11-25 00:00:00-03'::timestamptz
  and (select next_credit_at from private.ai_credit_cycle(31, '2027-02-15 12:00:00-03', 'America/Santiago'))
    = '2027-02-28 00:00:00-03'::timestamptz
then 1 else 0 end) as el_ciclo_va_de_dia_de_credito_a_dia_de_credito;

select 1 / (case when exists (
  select 1 from pg_indexes
   where schemaname = 'public' and tablename = 'assistant_provider_attempts'
     and indexname = 'assistant_provider_attempts_tenant_created_idx'
) then 1 else 0 end) as sumar_un_ciclo_usa_indice;
