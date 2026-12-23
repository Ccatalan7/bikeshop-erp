-- Sólo lectura, después de 20261223090000. Queda apagado: nada cambia hasta escribir `quote_kinds`.
with inner_ones(name) as (
  values ('finding_work_internal'), ('quote_kind_asked_internal'), ('quote_kinds_on_internal'), ('quote_plan_internal'),
         ('quote_kind_applied_internal'), ('quote_kinds_internal'), ('job_quote_works_internal'), ('job_quote_kinds_internal'),
         ('quick_review_quote_internal'), ('quick_review_chosen_internal'), ('quote_left_for_later_internal')
), asked(name) as (
  values ('quick_review_to_quote_v1'), ('job_quote_kinds_v1'), ('job_quote_adjust_v1')
), found as (
  select p.oid, p.proname::text as name, inner_ones.name is not null as closed
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    left join inner_ones on inner_ones.name = p.proname left join asked on asked.name = p.proname
   where n.nspname = 'public' and coalesce(inner_ones.name, asked.name) is not null
)
select 1 / (case when
    -- Una sola versión de cada una: la anterior, sin el presupuesto elegido, ya no está.
    (select count(*) from found) = 14 and (select count(distinct name) from found) = 14
    and not exists (select from found cross join (values ('anon'), ('authenticated'), ('service_role')) who(role)
                     where has_function_privilege(who.role, found.oid, 'execute') is distinct from (not found.closed and who.role = 'authenticated'))
    and public.finding_work_internal('brake:brakes', '{"symptom_keys":["low_power"]}', null, false, false) = '{"need":"vital","works":["adjust_brake","adjust_brake","service_brake"]}'
    and public.quote_kind_asked_internal('Dejar operativa') = 'essential' and public.quote_kind_asked_internal('Diagnóstico completo') = 'recommended'
    and (select count(*) from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'quick_review_quotes' and c.column_name in ('kind', 'added', 'waits')) = 3
    -- Cada trabajo de más o de menos tiene su servicio en el catálogo.
    and (select count(*) from public.quick_review_interventions v where v.tenant_id = '5443b130-cc28-45af-a420-cd500b288890') = 18
    and strpos(pg_get_functiondef('public.job_quote_adjust_v1(uuid,uuid,jsonb)'::regprocedure), 'quote_kinds_on_internal') > 0
    -- Lo que quedó para después no se pide como olvidado.
    and strpos(pg_get_functiondef('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)'::regprocedure), 'quote_left_for_later_internal') > 0
    and strpos(pg_get_functiondef('public.job_sheet_gaps_saved_internal(uuid,uuid[],boolean)'::regprocedure), 'quote_left_for_later_internal') > 0
    -- El asistente la encuentra solo.
    and exists (select from assistant_runtime.data_calculations_internal_v1() c where to_jsonb(c)::text like '%job_quote_kinds_v1%')
    and not public.quote_kinds_on_internal('5443b130-cc28-45af-a420-cd500b288890')
  then 1 else 0 end) as tres_presupuestos;
