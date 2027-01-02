-- 20270102150000. La ficha de la bici se llena con la pieza que lleva puesta, el servicio que se le hizo, su aro y su modelo.
begin;
select no_plan();

create function pg_temp.i(n integer) returns uuid language sql immutable as $$ select ('9f270150-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.i(1), 'Taller Prado', 'prado@example.invalid', 'America/Santiago'), (pg_temp.i(2), 'Taller del Sur', 'sur@example.invalid', 'America/Santiago');
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.i(101), pg_temp.i(1), 'Persona', true), (pg_temp.i(102), pg_temp.i(2), 'Otra', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size, bike_type) values
  (pg_temp.i(301), pg_temp.i(1), pg_temp.i(101), 'Prueba', 'Cerro', '29"', 'mountain_hardtail'),
  (pg_temp.i(302), pg_temp.i(1), pg_temp.i(101), 'Prueba', 'Paseo', '26"', 'paseo'),
  (pg_temp.i(303), pg_temp.i(1), pg_temp.i(101), 'Prueba', 'Cerro', '27.5"', 'mountain_hardtail'),
  (pg_temp.i(304), pg_temp.i(1), pg_temp.i(101), 'Prueba', 'Callada', null, null),
  (pg_temp.i(305), pg_temp.i(2), pg_temp.i(102), 'Prueba', 'Cerro', '29"', 'mountain_hardtail');
insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (pg_temp.i(1), pg_temp.i(301),
  '{"values":{"brakeType":"mechanical_disc","valveType":"presta","suspensionLayout":"rigid"},"sources":{"brakeType":"mechanic","valveType":"photo","suspensionLayout":"bike_type"},"confirmed":{"brakeType":true}}');
create function pg_temp.template(k text) returns uuid language sql as
$$ select id from public.spec_templates where key = k and is_active and tenant_id is null limit 1 $$;
insert into public.products (id, tenant_id, name, sku, price, spec_template_id) values
  (pg_temp.i(601), pg_temp.i(1), 'Cámara 29', 'BF-1', 7000, pg_temp.template('tube')),
  (pg_temp.i(602), pg_temp.i(1), 'Cámara 26', 'BF-2', 7000, pg_temp.template('tube')),
  (pg_temp.i(603), pg_temp.i(1), 'Piñón 7', 'BF-3', 9000, pg_temp.template('freewheel')),
  (pg_temp.i(604), pg_temp.i(1), 'Volante 3', 'BF-4', 19000, pg_temp.template('crankset')),
  (pg_temp.i(605), pg_temp.i(1), 'Maza trasera', 'BF-5', 19000, pg_temp.template('hub')),
  (pg_temp.i(606), pg_temp.i(1), 'Cámara de dos aros', 'BF-6', 7000, pg_temp.template('tube'));
create function pg_temp.dato(product integer, field text, made jsonb) returns void language plpgsql as $$
declare d record; f uuid;
begin
  select x.id, x.data_type into d from public.spec_definitions x where x.key = field and x.tenant_id is null limit 1;
  insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_json, value_number, source)
  values (pg_temp.i(1), 'product', pg_temp.i(product), d.id, case when d.data_type = 'json' then made end, case when d.data_type = 'number' then (made #>> '{}')::numeric end, 'supplier_text')
  returning id into f;
  if d.data_type = 'single_select' then
    insert into public.spec_fact_values (fact_id, value_id, position)
    select f, v.id, 0 from public.spec_definition_values v where v.spec_definition_id = d.id and v.label = made #>> '{}' limit 1;
  end if;
end $$;
create function pg_temp.filas(variadic bsd integer[]) returns jsonb language sql as $$
  select jsonb_build_object('schema_version', 1, 'rows', jsonb_agg(jsonb_build_object('id', 'f' || b, 'sources', '[]'::jsonb,
    'values', jsonb_build_object('bead_seat_diameter_mm', b::text, 'width_min_mm', '44', 'width_max_mm', '56')))) from unnest(bsd) b $$;
select pg_temp.dato(601, 'tube_fit_rows', pg_temp.filas(622)), pg_temp.dato(601, 'valve_standard', '"Auto (Schrader / americana)"');
select pg_temp.dato(602, 'tube_fit_rows', pg_temp.filas(559)), pg_temp.dato(602, 'valve_standard', '"Auto (Schrader / americana)"');
select pg_temp.dato(606, 'tube_fit_rows', pg_temp.filas(584, 622));
select pg_temp.dato(603, 'sprocket_count', '7'), pg_temp.dato(604, 'included_chainring_count', '3'), pg_temp.dato(604, 'spindle_interface', '"Cuadrado JIS"');
select pg_temp.dato(605, 'hub_package_position', '"Trasera"'), pg_temp.dato(605, 'spoke_hole_count', '36'), pg_temp.dato(605, 'hub_old_mm', '135'),
       pg_temp.dato(605, 'hub_drive_receiver_kind', '"Rosca para piñón (rueda libre)"');

set local session_replication_role = replica;
create function pg_temp.trabajo(n integer, bici integer, dia date, estado text, variadic piezas integer[]) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, status, arrival_date, completed_at, created_at)
  values (pg_temp.i(700 + n), pg_temp.i(1), 'PB-' || n, pg_temp.i(101), pg_temp.i(bici), estado, dia, dia, dia);
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, product_name, quantity, unit_price, total_price, item_type, created_at)
  select gen_random_uuid(), pg_temp.i(1), pg_temp.i(700 + n), p.id, p.name, 1, 1000, 1000, 'product', dia from unnest(piezas) x join public.products p on p.id = pg_temp.i(x);
$$;
select pg_temp.trabajo(1, 302, '2026-03-02', 'ENTREGADO', 602, 603, 604, 605);
select pg_temp.trabajo(2, 303, '2026-03-02', 'ENTREGADO', 606);
select pg_temp.trabajo(3, 304, '2026-03-02', 'EN_CURSO', 601);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, quantity, unit_price, total_price, item_type)
values (gen_random_uuid(), pg_temp.i(1), pg_temp.i(702), 'Purgado de Freno Hidráulicos', 1, 1000, 1000, 'service');
set local session_replication_role = origin;

create function pg_temp.v(bici integer, k text) returns text language sql as
$$ select technical_profile #>> array['values', k] from public.bike_profiles where bike_id = pg_temp.i(bici) $$;
create function pg_temp.s(bici integer, k text) returns text language sql as
$$ select technical_profile #>> array['sources', k] from public.bike_profiles where bike_id = pg_temp.i(bici) $$;

select isnt(public.fill_bike_sheets_internal(pg_temp.i(1)) ->> 'facts', '0', 'llena algo');
select is(pg_temp.v(301, 'rearWheelBsdMm'), '622', 'un 29 es 622, atrás');
select is(pg_temp.v(301, 'frontWheelBsdMm'), '622', 'y adelante');
select is(pg_temp.s(301, 'rearWheelBsdMm'), 'record', 'dice que salió del aro');
select is((select technical_profile #>> '{confirmed,rearWheelBsdMm}' from public.bike_profiles where bike_id = pg_temp.i(301)), 'false', 'y que nadie lo confirmó');
select is(pg_temp.v(301, 'brakeType'), 'mechanical_disc', 'lo que confirmó una persona no se toca');
select is(pg_temp.v(301, 'valveType'), 'presta', 'ni lo que leyó la foto');
select is(pg_temp.v(302, 'rearWheelBsdMm'), '559', 'un 26 de paseo puede ser varios: lo dice la cámara que se le puso');
select is(pg_temp.s(302, 'rearWheelBsdMm'), 'history', 'y dice que salió de sus trabajos');
select is(pg_temp.v(302, 'valveType'), 'schrader', 'la misma cámara dice la válvula');
select is(pg_temp.v(302, 'drivetrainConfig'), '3x7', 'el volante y el piñón puestos dicen la transmisión');
select is(pg_temp.v(302, 'freehubType'), 'threaded_freewheel', 'y la maza, qué recibe');
select is(pg_temp.v(302, 'spindleInterface'), 'square_jis', 'el eje que pide el volante');
select is(pg_temp.v(302, 'rearSpokeHoles'), '36', 'los rayos de atrás, porque la maza es trasera');
select is(pg_temp.v(302, 'frontSpokeHoles'), null, 'los de adelante no se suponen');
select is((select rear_hub_spacing_mm from public.bikes where id = pg_temp.i(302)), 135::numeric, 'el ancho de la maza va a la bici');
select is(pg_temp.v(303, 'rearWheelBsdMm'), '584', 'una cámara para dos aros no decide: queda el aro anotado');
select is(pg_temp.v(303, 'brakeType'), 'hydraulic_disc', 'si se le purgó el freno, es hidráulico');
select is((select count(*) from public.bike_profiles where bike_id = pg_temp.i(304)), 0::bigint, 'lo que todavía no se instala no cuenta');
select is((select count(*) from public.bike_profiles where bike_id = pg_temp.i(305)), 0::bigint, 'la bici de otro taller no se toca');
select is((select because ->> 'job' from public.bike_fact_reasons where bike_id = pg_temp.i(302) and fact_key = 'valveType'), pg_temp.i(701)::text, 'queda de qué trabajo salió');
select is(public.fill_bike_sheets_internal(pg_temp.i(1)) ->> 'bikes', '0', 'otra pasada no cambia nada');

-- Dos piezas que se contradicen.
set local session_replication_role = replica;
select pg_temp.trabajo(4, 302, '2026-04-02', 'ENTREGADO', 601);
set local session_replication_role = origin;
select public.fill_bike_sheets_internal(pg_temp.i(1));
select is(pg_temp.v(302, 'rearWheelBsdMm'), '559', 'una cámara de otro aro en un 26 está mal anotada: no cambia la ficha');

-- Se corrige la ficha de la pieza y la bici la sigue; lo que dijo una persona, no.
update public.bike_profiles set technical_profile = jsonb_set(jsonb_set(technical_profile, '{confirmed,freehubType}', 'true'), '{sources,freehubType}', '"mechanic"') where bike_id = pg_temp.i(302);
update public.spec_facts set value_number = 32 where subject_id = pg_temp.i(605) and value_number = 36;
delete from public.spec_facts f using public.spec_definitions d where d.id = f.spec_definition_id and f.subject_id = pg_temp.i(605) and d.key in ('hub_drive_receiver_kind', 'hub_old_mm');
select public.fill_bike_sheets_internal(pg_temp.i(1), array[pg_temp.i(302)]);
select is(pg_temp.v(302, 'rearSpokeHoles'), '32', 'la bici sigue a la ficha corregida de su maza');
select is((select rear_hub_spacing_mm from public.bikes where id = pg_temp.i(302)), null, 'lo que ya nadie dice se retira');
select is(pg_temp.v(302, 'freehubType'), 'threaded_freewheel', 'lo confirmado se queda');

-- El modelo de fábrica llena lo que falta.
insert into public.bike_model_sheets (model_id, wheel_size, facts) select distinct b.model_id, '', '{"rearHubSpacingMm":{"v":141,"f":["https://example.invalid/a"]},"brakeType":{"v":"rim"},"seatpostDiameterMm":{"v":27.2},"rearWheelBsdMm":{"v":585}}'::jsonb
  from public.bikes b where b.id = pg_temp.i(301);
insert into public.bike_model_sheets (model_id, wheel_size, facts) select b.model_id, '27.5"', '{"rearHubSpacingMm":{"v":135}}' from public.bikes b where b.id = pg_temp.i(301);
select public.fill_bike_sheets_internal(pg_temp.i(1));
select is(pg_temp.v(301, 'seatpostDiameterMm') || ' ' || pg_temp.s(301, 'seatpostDiameterMm'), '27.2 catalog', 'la tija de fábrica');
select is((select rear_hub_spacing_mm from public.bikes where id = pg_temp.i(301)), 141::numeric, 'la maza de fábrica');
select is((select rear_hub_spacing_mm from public.bikes where id = pg_temp.i(303)), 135::numeric, 'en el 27,5, la suya');
select is(pg_temp.v(301, 'brakeType'), 'mechanical_disc', 'el modelo no pisa a la persona');
select is(pg_temp.v(301, 'rearWheelBsdMm'), '622', 'ni entra una medida que no existe');

-- Lo que ya se sabe dice qué versión es (20270102160000).
update public.bike_model_sheets set varies = '{
  "drivetrainConfig":[{"v":"3x7","in":["2019","2020"]},{"v":"2x8","in":["2022"]},{"v":"1x9","in":["Gen 3"]}],
  "steererFit":[{"v":"straight_1_1_8","in":["2019","2020","2022"]},{"v":"tapered_1_1_8_1_5","in":["Gen 3"]}],
  "handlebarClampMm":[{"v":31.8,"in":["2022"]},{"v":25.4,"in":["2019"]}],
  "spindleInterface":[{"v":"square_jis","in":["2019"]}]}' where wheel_size = '';
select public.fill_bike_sheets_internal(pg_temp.i(1));
select is(pg_temp.v(301, 'steererFit'), null, 'sin saber nada más, las versiones no se ponen de acuerdo');
update public.bike_profiles set technical_profile = jsonb_set(jsonb_set(technical_profile, '{values,drivetrainConfig}', '"2x8"'), '{sources,drivetrainConfig}', '"mechanic"') where bike_id = pg_temp.i(301);
select public.fill_bike_sheets_internal(pg_temp.i(1));
select is(pg_temp.v(301, 'steererFit') || ' ' || pg_temp.v(301, 'handlebarClampMm'), 'straight_1_1_8 31.8', 'contados dos platos y ocho piñones, es la de 2022');
select is((select because -> 'versions' from public.bike_fact_reasons where bike_id = pg_temp.i(301) and fact_key = 'handlebarClampMm'), '["2022"]'::jsonb, 'y queda de qué versión salió');
update public.bike_profiles set technical_profile = jsonb_set(technical_profile, '{values,drivetrainConfig}', '"3x7"') where bike_id = pg_temp.i(301);
select public.fill_bike_sheets_internal(pg_temp.i(1));
select is(pg_temp.v(301, 'steererFit'), 'straight_1_1_8', 'dos versiones de acuerdo también sirven');
select is(pg_temp.v(301, 'handlebarClampMm') || pg_temp.v(301, 'spindleInterface'), null, 'lo que dice una sola de las dos que quedan, no');
update public.bike_profiles set technical_profile = jsonb_set(technical_profile, '{values,drivetrainConfig}', '"1x12"') where bike_id = pg_temp.i(301);
select public.fill_bike_sheets_internal(pg_temp.i(1));
select is(pg_temp.v(301, 'steererFit'), null, 'si no es ninguna de las versiones, no se inventa');

select ok(not public.bike_fact_valid_internal('rearWheelBsdMm', '585'), 'no hay llanta de 585');
select ok(not public.bike_fact_valid_internal('spindleInterface', '"cuadrado"'), 'ni un eje fuera de la lista');
select ok(not public.bike_fact_valid_internal('inventado', '1'), 'ni un dato que la ficha no tiene');
set local role authenticated;
select throws_ok($$select * from public.bike_model_sheets$$, '42501', null, 'las tablas son del servidor');
select throws_ok($$select public.fill_bike_sheets_internal('9f270150-0000-4000-8000-000000000001')$$, '42501', null, 'y la función también');
reset role;
select is((select count(*) from cron.job where jobname = 'vinabike_bike_sheets'), 1::bigint, 'se repite cada madrugada');
select * from finish();
rollback;
