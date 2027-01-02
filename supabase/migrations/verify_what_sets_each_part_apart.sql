-- Lo que tiene que quedar después de 20270102250000.
select 1 / (case when public.fit_part_says_internal('bottom_bracket', '{"check":"motor-largo-eje","fact":"spindleLengthMm","part":{"v":122.5,"c":"declared"}}') = '122,5 mm' then 1 else 0 end) as medida;
select 1 / (case when public.fit_part_says_internal('cassette', '{"check":"cassette-pinones","fact":"rearCogCount"}') is null then 1 else 0 end) as sin_medida;
select 1 / (case when has_function_privilege('authenticated', 'public.bike_fit_board_v1(uuid,text,jsonb,uuid[])', 'execute') and not has_function_privilege('anon', 'public.bike_fit_board_v1(uuid,text,jsonb,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_part_says_internal(text,jsonb)', 'execute') then 1 else 0 end) as permisos;
