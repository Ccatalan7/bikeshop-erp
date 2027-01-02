-- Lo que tiene que quedar después de 20270102180000.
select 1 / (case when to_regprocedure('public.spec_definitions_adjust_internal_v1(jsonb)') is not null
  and to_regprocedure('public.spec_sheets_adjust_internal_v1(jsonb)') is not null and to_regprocedure('public.spec_cells_problem_internal_v1(jsonb,jsonb)') is not null then 1 else 0 end) as funciones;
select 1 / (case when (select count(*) from public.spec_templates t where t.key in ('rim', 'tire', 'wheel', 'rim_strip', 'tire_liner') and t.tenant_id is null
  and t.form_contract->'allowed_options'->'bead_seat_diameter_mm' ? '622' and not t.form_contract->'allowed_options'->'bead_seat_diameter_mm' ? '600') = 5 then 1 else 0 end) as diametro_de_lista;
select 1 / (case when (select validation_rules#>'{cells,bead_seat_diameter_mm,one_of}' ? '584' from public.spec_definitions where key = 'tube_fit_rows' and tenant_id is null) then 1 else 0 end) as camara_de_lista;
select 1 / (case when (select validation_rules->>'example' = '54-622' from public.spec_definitions where key = 'tire_etrto' and tenant_id is null) then 1 else 0 end) as costado_con_forma;
select 1 / (case when (select count(*) from public.spec_definitions where tenant_id is null and data_type in ('single_select', 'multi_select')
  and key in ('spoke_gauge_designation', 'spoke_material_declared', 'fits_wheel_sizes', 'pedal_intended_rider', 'spindle_designation')) = 5 then 1 else 0 end) as textos_a_lista;
select 1 / (case when not exists (select from public.spec_facts f join public.spec_definitions d on d.id = f.spec_definition_id
  where d.key in ('spoke_gauge_designation', 'spoke_material_declared', 'spoke_finish_declared', 'spoke_thread_standard', 'fits_wheel_sizes', 'pedal_intended_rider',
    'spindle_designation') and not exists (select from public.spec_fact_values w where w.fact_id = f.id)) then 1 else 0 end) as nada_vacio;
select 1 / (case when not exists (select from pg_trigger where tgname = 'catalog_search_documents_forget_all' and tgenabled <> 'O') then 1 else 0 end) as avisos_encendidos;
