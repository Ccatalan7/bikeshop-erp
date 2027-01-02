-- Lo normal en una bici así: las normas están, se examinaron y entran sólo donde nadie midió.
select 1 / (case when (select count(*) from public.bike_norms) = 30 and (select bool_and(checked_at is not null) from public.bike_norms) then 1 else 0 end) as normas;
select 1 / (case when public.fit_usual_internal('mountain_hardtail', '{}') #>> '{controlsBarDiameterMm,0,v}' = '22.2'
                   and public.fit_usual_internal('mountain_hardtail', '{"controlsBarDiameterMm":[{"v":19,"c":"declared"}]}') #>> '{controlsBarDiameterMm,0,v}' = '19'
                   and not public.fit_usual_internal('mountain_hardtail', '{"brakeType":[{"v":"mechanical_disc"}]}') ?| array['rearBrakeCablePull', 'rearBrakeFluidType', 'rearRotorSizeMm'] then 1 else 0 end) as supone;
select 1 / (case when public.bike_fact_valid_internal('rearBrakePadShape', '"Shimano K05S"') and public.bike_fact_valid_internal('frontSpokeLengthMm', '262')
                   and not public.bike_fact_valid_internal('frontSpokeLengthMm', '900') then 1 else 0 end) as listas;
select 1 / (case when (select count(*) from public.fit_unions where is_active) = 84
                   and (select fact from public.fit_unions where key = 'tija-cuadro-diametro') = 'seatpostDiameterMm'
                   and (select reads ? 'SRAM Code' from public.fit_unions where key = 'pastilla-forma') then 1 else 0 end) as uniones;
select 1 / (case when public.fit_fact_label_internal('rearSpokeLengthMm') = 'Largo del rayo' and public.fit_origin_internal('{"s":"usual","c":"suggested"}') = 'Lo normal' then 1 else 0 end) as palabras;
select 1 / (case when not has_table_privilege('authenticated', 'public.bike_norms', 'select') and not has_function_privilege('authenticated', 'public.fit_usual_internal(text,jsonb)', 'execute')
                   and not has_function_privilege('authenticated', 'public.fit_sources_internal(uuid,uuid,uuid,timestamptz,jsonb)', 'execute')
                   and not has_function_privilege('authenticated', 'public.fit_told_internal(uuid,jsonb)', 'execute')
                   and not has_function_privilege('authenticated', 'public.bike_norms_exam_internal()', 'execute') then 1 else 0 end) as cerradas;
select 1 / (case when (select count(*) from cron.job where jobname = 'vinabike_bike_norms') = 1 then 1 else 0 end) as cada_noche;
select 1 / (case when (select not reading_terms && array['k03s', 'l03a'] from public.spec_definition_values where code = 'shimano_g03s_y_j04c' and tenant_id is null) then 1 else 0 end) as la_k_aparte;
