-- Lo normal en una bici así: entra sólo donde nadie midió, ordena sin confirmar y se apaga solo si lo medido no le da la razón.
begin;
select no_plan();

create function pg_temp.i(n integer) returns uuid language sql immutable strict as $$ select ('9f280199-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone) values (pg_temp.i(1), 'Taller Peumo', 'normal@example.invalid', 'America/Santiago');
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.i(101), pg_temp.i(1), 'Cliente', true);
create function pg_temp.bici(n integer, tipo text, ficha jsonb, aro text default null, trasera numeric default null) returns void language plpgsql as $$
begin
  insert into public.bikes (id, tenant_id, customer_id, brand, model, bike_type, wheel_size, rear_hub_spacing_mm)
  values (pg_temp.i(n), pg_temp.i(1), pg_temp.i(101), 'Prueba', 'Normal', tipo, aro, trasera);
  insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (pg_temp.i(1), pg_temp.i(n), jsonb_build_object(
    'values', ficha, 'sources', (select coalesce(jsonb_object_agg(k, 'mechanic'), '{}') from jsonb_object_keys(ficha) k)));
end $$;
-- Un dato que sabe: su valor, de dónde y con qué certeza.
create function pg_temp.sabe(n integer, dato text) returns text language sql as $$
  select (d #>> '{0,v}') || ' · ' || (d #>> '{0,s}') || ' · ' || (d #>> '{0,c}')
    from (select public.fit_sources_internal(pg_temp.i(1), pg_temp.i(n), null, now(), null) -> dato as d) x
$$;

-- Las normas de la prueba son las suyas: las del taller cambian con el tiempo.
update public.bike_norms set is_active = false;
insert into public.bike_norms (id, needs, fact, value, same_as, says, source, place) values
  ('prueba-mandos', '{"bikeType":["mountain_hardtail"]}', 'controlsBarDiameterMm', '22.2', null, 'En una de cerro los mandos van en 22,2 mm.', 'prueba', 1),
  ('prueba-pernos', '{"brakeType":["mechanical_disc"],"rearCogCount":[7,8]}', '{side}RotorMount', '"six_bolt"', null, 'Con 7 u 8 piñones el disco va con seis pernos.', 'prueba', 2),
  ('prueba-tija', '{}', 'seatTubeBoreMm', null, 'seatpostDiameterMm', 'El cuadro mide por dentro lo que mide su tija.', 'prueba', 3),
  ('prueba-collarin', '{"seatpostDiameterMm":[27.2]}', 'seatTubeOuterDiameterMm', '[28.6,31.8]', null, 'Con tija de 27,2 el collarín es de 28,6 o de 31,8.', 'prueba', 4),
  ('prueba-collarin-general', '{}', 'seatTubeOuterDiameterMm', '34.9', null, 'El collarín más común es de 34,9 mm.', 'prueba', 5);

select pg_temp.bici(301, 'mountain_hardtail', '{"brakeType":"mechanical_disc","drivetrainConfig":"3x8","seatpostDiameterMm":27.2}', null, 135);
select pg_temp.bici(302, 'mountain_hardtail', '{"controlsBarDiameterMm":23.8,"brakeType":"mechanical_disc"}');
select pg_temp.bici(303, 'road', '{}');

select is(pg_temp.sabe(301, 'controlsBarDiameterMm'), '22.2 · usual · suggested', 'nadie lo midió: lo normal en una de cerro, como supuesto');
select is(pg_temp.sabe(302, 'controlsBarDiameterMm'), '23.8 · mechanic · declared', 'lo medido manda sobre lo normal');
select is(pg_temp.sabe(303, 'controlsBarDiameterMm'), null, 'en otro tipo de bici no se supone');
select is(pg_temp.sabe(301, 'frontRotorMount') || ' / ' || pg_temp.sabe(301, 'rearRotorMount'), 'six_bolt · usual · suggested / six_bolt · usual · suggested', 'una norma por rueda vale para las dos');
select is(pg_temp.sabe(302, 'rearRotorMount'), null, 'sin saber los piñones, la norma que los pide no se aplica');
select is(pg_temp.sabe(301, 'seatTubeBoreMm'), '27.2 · usual · suggested', 'el cuadro mide lo que su tija');
select is(pg_temp.sabe(302, 'seatTubeBoreMm'), null, 'sin tija medida no hay de dónde copiar');
select is(pg_temp.sabe(301, 'seatTubeOuterDiameterMm'), '[28.6, 31.8] · usual · suggested', 'dos medidas posibles quedan las dos, y manda la norma más precisa');
select is(pg_temp.sabe(302, 'seatTubeOuterDiameterMm'), '34.9 · usual · suggested', 'la general vale donde la precisa no alcanza');
select is(pg_temp.sabe(301, 'rearHubSpacingMm'), '135.0 · profile · suggested', 'el ancho de la maza que dice la bici también cuenta');

-- Una contraparte nueva sin medida deja el dato pendiente: lo normal no lo completa.
select is(public.fit_usual_internal('mountain_hardtail', '{"controlsBarDiameterMm":[{"pending":true,"turn":1}]}') -> 'controlsBarDiameterMm', '[{"pending":true,"turn":1}]'::jsonb,
  'lo que falta medir de una pieza nueva no se supone');

-- Una bici contada con palabras también tiene su normal.
select is(public.fit_told_internal(pg_temp.i(1), '{"facts":{"bikeType":"mountain_hardtail"}}') #>> '{controlsBarDiameterMm,0,v}', '22.2', 'también una bici que no está en el ERP');
select is(public.fit_told_internal(pg_temp.i(1), '{"facts":{"bikeType":"mountain_hardtail","controlsBarDiameterMm":19}}') #>> '{controlsBarDiameterMm,0,s}', 'told', 'y lo que dijo la persona manda');

-- Lo que se ve dice que es un supuesto.
select is(public.fit_origin_internal('{"s":"usual","c":"suggested"}'), 'Lo normal', 'la ficha dice de dónde salió');

-- El examen: diez bicis medidas, cuatro no le dan la razón.
select pg_temp.bici(400 + n, 'mountain_hardtail', jsonb_build_object('controlsBarDiameterMm', case when n <= 4 then 23.8 else 22.2 end)) from generate_series(1, 10) n;
update public.bike_norms set is_active = id like 'prueba-%';
select public.bike_norms_exam_internal();
select ok((select seen >= 11 and agreed < seen * 0.9 and not holds from public.bike_norms where id = 'prueba-mandos'), 'bajo nueve de cada diez, la norma se apaga sola');
select is(pg_temp.sabe(301, 'controlsBarDiameterMm'), null, 'y deja de suponerse');
update public.bike_profiles set technical_profile = jsonb_set(technical_profile, '{values,controlsBarDiameterMm}', '22.2')
 where tenant_id = pg_temp.i(1) and technical_profile #>> '{values,controlsBarDiameterMm}' = '23.8';
select public.bike_norms_exam_internal();
select ok((select holds and agreed = seen from public.bike_norms where id = 'prueba-mandos'), 'si las medidas vuelven a darle la razón, se prende de nuevo');
select ok((select holds and seen < 8 from public.bike_norms where id = 'prueba-collarin'), 'con pocas medidas todavía no se juzga');

-- Lo de una rueda no descarta la pieza de la otra.
create function pg_temp.maza(pieza jsonb, bici jsonb, lado text default null) returns text language sql as $$
  select string_agg((c ->> 'says') || coalesce(' · ' || (c ->> 'who'), ''), ', ') from jsonb_array_elements(public.fit_by_union_internal(jsonb_build_object('family', 'hub', 'side', lado,
    'unions', (select jsonb_agg(to_jsonb(u)) from public.fit_unions u where u.key = 'maza-ancho'), 'part', pieza, 'bike', bici)) -> 'checks') c
$$;
select is(pg_temp.maza('{"hub_old_mm":{"v":135,"c":"declared"}}', '{"frontHubSpacingMm":[{"v":100,"c":"declared"}]}'), 'missing · bike', 'sin saber la de atrás, los 100 de adelante no descartan una de 135');
select is(pg_temp.maza('{"hub_old_mm":{"v":100,"c":"declared"}}', '{"frontHubSpacingMm":[{"v":100,"c":"declared"}]}'), 'yes', 'y sí le dan la razón a una de 100');
select is(pg_temp.maza('{"hub_old_mm":{"v":135,"c":"declared"},"hub_package_position":{"v":"Trasera","c":"declared"}}', '{"frontHubSpacingMm":[{"v":100,"c":"declared"}],"rearHubSpacingMm":[{"v":142,"c":"declared"}]}'), 'no',
  'una que dice Trasera se mira sólo contra la de atrás');
select is(pg_temp.maza('{"hub_old_mm":{"v":135,"c":"declared"},"hub_package_position":{"v":"Trasera","c":"declared"}}', '{"frontHubSpacingMm":[{"v":135,"c":"declared"}]}', 'front'), 'no, yes', 'y si la piden para adelante, lo dice');

select ok(not has_table_privilege('authenticated', 'public.bike_norms', 'select') and not has_table_privilege('anon', 'public.bike_norms', 'select')
  and not has_function_privilege('authenticated', 'public.fit_usual_internal(text,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_sources_internal(uuid,uuid,uuid,timestamptz,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_noted_sources_internal(uuid,uuid,uuid,timestamptz,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_told_noted_internal(uuid,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.bike_norms_exam_internal()', 'execute'), 'nada de esto se abre a una cuenta');

select * from finish();
rollback;
