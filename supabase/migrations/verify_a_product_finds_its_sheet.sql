-- Lectura de 20261223570000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when (select count(*) from public.spec_templates t where t.tenant_id is null and t.key in ('shifter', 'brake_shift_combined_control')
    and t.form_contract#>'{required_when,shifter_indexed_positions,rows,0,0,value}' = '["Derecho (trasero)", "Par"]'
    and t.form_contract#>'{required_when,shifter_front_positions,rows,0,0,value}' = '["Izquierdo (delantero)", "Par"]') = 2 then 1 else 0 end) as cada_lado_lo_suyo;
select 1 / (case when not exists (select from public.spec_facts f join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'shifter_indexed_positions'
    join public.product_spec_bindings_internal_v1 b on b.product_id = f.subject_id join public.spec_templates t on t.id = b.template_id
   where f.subject_type = 'product' and f.subject_scope is null and t.key in ('shifter', 'brake_shift_combined_control')
     and public.spec_active_product_values_internal_v1(f.subject_id, t.id)->>'shifter_position' = 'Izquierdo (delantero)') then 1 else 0 end) as ninguna_izquierda_con_pinones;
select 1 / (case when pg_get_functiondef('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)'::regprocedure) like '%product_sheet_follows_reading_internal%' then 1 else 0 end) as la_lectura_encuentra_la_ficha;
select 1 / (case when not has_function_privilege('authenticated', 'public.product_sheet_follows_reading_internal(uuid,uuid,text)', 'EXECUTE') then 1 else 0 end) as queda_adentro;
