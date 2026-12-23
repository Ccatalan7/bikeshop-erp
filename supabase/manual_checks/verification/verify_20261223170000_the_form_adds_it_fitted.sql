-- Sólo lectura, después de 20261223170000. Quien dice qué falta trae también lo que se suma por ponerlo.
select 1 / (case when
    pg_get_function_result('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)'::regprocedure) ~ 'job_bike_id uuid, install numeric\)$'
    and has_function_privilege('authenticated', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute')
    and not has_function_privilege('anon', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute')
    and not exists (select from unnest(array['install_price_internal(uuid,text)', 'brake_serviced_internal(uuid,uuid,uuid,text,uuid[])', 'install_prices_v1()',
      'set_install_price_v1(text,numeric)', 'quote_kind_applied_internal(jsonb,text,text[],jsonb,text[])', 'job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)']) f
      where has_function_privilege('service_role', ('public.' || f)::regprocedure, 'execute'))
  then 1 else 0 end) as el_formulario_lo_agrega_puesto;
