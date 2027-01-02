-- Lo que tiene que quedar después de 20270102240000.
select 1 / (case when (select count(*) from public.fit_unions where is_active and if_known) = 1 and (select count(*) from public.fit_unions where is_active) = 83 then 1 else 0 end) as uniones;
select 1 / (case when public.fit_told_internal(null, '{"wheel":"29"}') #>> '{rearTireWidthMm,0,approximate}' = 'true' then 1 else 0 end) as ancho;
select 1 / (case when public.fit_origin_internal('{"c":"suggested","s":"catalog"}') = 'Modelo' and not has_function_privilege('authenticated', 'public.fit_origin_internal(jsonb)', 'execute') then 1 else 0 end) as origen;
-- Un ancho que no se sabe no deja el calce pendiente.
select 1 / (case when jsonb_array_length(public.fit_by_union_internal('{"family":"x","unions":[{"family":"x","key":"a","field":"a","fact":"a","compares":"same","weight":"warns","if_known":true,"reads":{}}],"part":{},"bike":{}}') -> 'checks') = 0 then 1 else 0 end) as ayuda;
