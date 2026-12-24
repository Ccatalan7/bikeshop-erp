-- 20261223060000 a 20261223080000. ¿Calza?: el cálculo nuevo de cámaras y cadenas. Los casos de BIKE_WORKSHOP_MASTER_SCHEMA.md §6.7,
-- los que salieron de trabajos reales y de dónde saca los hechos.
begin;
select plan(90);

create function pg_temp.fact(v jsonb, c text default 'verified') returns jsonb language sql as
$$ select jsonb_build_array(jsonb_build_object('v', v, 'c', c, 's', 'prueba')) $$;
create function pg_temp.tube(rows jsonb, c text default 'verified', valve text default 'schrader', stem numeric default 48) returns jsonb language sql as $$
  select jsonb_build_object('rows', jsonb_build_object('c', c, 'v', (select jsonb_agg(jsonb_build_object('bsd', r->0, 'lo', r->1, 'hi', r->2)) from jsonb_array_elements(rows) r)),
    'valve', pg_temp.fact(to_jsonb(valve), c), 'stem', pg_temp.fact(to_jsonb(stem), c)) $$;
create function pg_temp.judge(wheel jsonb, part jsonb) returns jsonb language sql as
$$ select public.fit_judge_internal(jsonb_build_object('family', 'tube', 'wheel', wheel, 'part', part)) $$;
create function pg_temp.says(answer jsonb, what text) returns text language sql as
$$ select x->>'says' from jsonb_array_elements(answer->'checks') x where x->>'check' = what $$;
create function pg_temp.wheel(size jsonb, width jsonb default null, valve text default 'schrader', stem numeric default null) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('size', case when size is not null then pg_temp.fact(size) end, 'width', case when width is not null then pg_temp.fact(width) end,
    'valve', case when valve is not null then pg_temp.fact(to_jsonb(valve)) end, 'stem', case when stem is not null then pg_temp.fact(to_jsonb(stem)) end)) $$;

-- Los diez casos -----------------------------------------------------------------------------
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]'))->>'verdict', 'fits', '28-622 en una cámara 622 de 25 a 32');
select is(pg_temp.judge(pg_temp.wheel('622', '32'), pg_temp.tube('[[622,25,32]]'))->>'verdict', 'fits', 'el límite entra');
select is(pg_temp.judge(pg_temp.wheel('622', '45'), pg_temp.tube('[[622,25,32],[584,40,50]]'))->>'verdict', 'no', 'el ancho de otra fila no sirve');
select is(pg_temp.judge(pg_temp.wheel('622'), pg_temp.tube('[[622,25,32]]'))->>'verdict', 'unknown', 'sólo se sabe el aro');
select is(pg_temp.judge(pg_temp.wheel('622'), pg_temp.tube('[[622,25,32]]'))->>'ask', 'tire_size', 'y pregunta la medida del neumático');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]', valve => 'presta'))->>'verdict', 'conditional', 'válvula fina en agujero de auto');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]', valve => 'presta'))->'needs', '["valve_reducer"]', 'y dice qué lleva');
select is(pg_temp.judge(pg_temp.wheel('622', '28', 'presta'), pg_temp.tube('[[622,25,32]]'))->>'verdict', 'no', 'al revés no pasa');
select is(pg_temp.judge(pg_temp.wheel('622', '28', stem => 60), pg_temp.tube('[[622,25,32]]', stem => 40))->>'verdict', 'no', 'la válvula no asoma');
select is(pg_temp.judge(pg_temp.wheel('622', '54'), pg_temp.tube('[[584,50,60]]'))->>'verdict', 'no', 'cámara 27,5 en rueda 29');
select is(pg_temp.judge(jsonb_build_object('size', pg_temp.fact('622'), 'valve', pg_temp.fact('"schrader"'), 'width', pg_temp.fact('54') || pg_temp.fact('57')), pg_temp.tube('[[622,50,60]]'))->>'verdict',
  'conflict', 'dos fuentes que valen dicen anchos distintos');
select is(jsonb_array_length(pg_temp.judge(jsonb_build_object('size', pg_temp.fact('622'), 'width', pg_temp.fact('54') || pg_temp.fact('57')), pg_temp.tube('[[622,50,60]]'))#>'{checks,1,bike}'), 2, 'y se muestran las dos');

-- Es de goma ---------------------------------------------------------------------------------
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('630', '32'), pg_temp.tube('[[622,25,32]]')), 'size'), 'maybe', '27 pulgadas y 700c comparten cámara');
select is(pg_temp.judge(pg_temp.wheel('630', '32'), pg_temp.tube('[[622,25,32]]'))->>'verdict', 'unknown', 'sin darlo por bueno');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('590', '32'), pg_temp.tube('[[584,25,40]]')), 'size'), 'no', 'y no se generaliza a otros saltos');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('559', '59.7'), pg_temp.tube('[[559,38.1,55.9]]')), 'width'), 'maybe', 'unos milímetros de más se estiran');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('622', '38'), pg_temp.tube('[[622,25,25]]')), 'width'), 'no', 'trece, no');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('622', '36'), pg_temp.tube('[[622,38,45]]')), 'width'), 'maybe', 'un poco angosto para esa cámara');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('622', '25'), pg_temp.tube('[[622,38,45]]')), 'width'), 'no', 'mucho más angosto: se dobla adentro');
select is(pg_temp.says(pg_temp.judge(jsonb_build_object('size', pg_temp.fact('622'), 'width', jsonb_build_array(jsonb_build_object('v', 53.34, 'c', 'verified', 'approximate', true))), pg_temp.tube('[[622,45,53]]')), 'width'),
  'yes', 'una medida pasada de pulgadas no rechaza por décimas');

-- Cuánto se puede afirmar --------------------------------------------------------------------
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]', 'declared'))->>'verdict', 'unknown', 'una ficha declarada no alcanza para decir que calza');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]', 'declared'))->>'agrees', 'true', 'pero coincide');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[584,25,32]]', 'declared'))->>'verdict', 'unknown', 'ni para decir que no');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[584,25,32]]', 'declared'))->>'agrees', 'false', 'y no coincide');
select is(pg_temp.judge(jsonb_build_object('size', pg_temp.fact('[559,571,584]', 'suggested')), pg_temp.tube('[[559,45,55]]'))#>>'{checks,0,says}', 'maybe', 'un 26 puede ser varios');
select is(pg_temp.judge(jsonb_build_object('size', pg_temp.fact('[559,571,584]', 'suggested')), pg_temp.tube('[[622,45,55]]'))->>'verdict', 'unknown', 'que no calce ninguno tampoco descarta si nadie lo midió');
select is(pg_temp.judge(jsonb_build_object('size', pg_temp.fact('584', 'suggested') || pg_temp.fact('622')), pg_temp.tube('[[622,45,55]]'))#>>'{checks,0,says}', 'yes', 'lo medido manda sobre lo supuesto');
select is(pg_temp.judge(jsonb_build_object('size', pg_temp.fact('584', 'suggested') || pg_temp.fact('622', 'suggested')), pg_temp.tube('[[622,45,55]]'))#>>'{checks,0,says}', 'no', 'dos sospechas no hacen un conflicto: manda la primera');
select is(pg_temp.judge('{}', '{}')->>'verdict', 'unknown', 'sin nada, no contesta');
select is(public.fit_judge_internal('{"family":"saddle"}'), null, 'una familia que todavía no juzga');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]'))->>'rule', 'tube@1', 'cada respuesta dice con qué regla');

-- Coincidir no es ofrecer: hace falta que coincida todo lo que importa.
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]', 'declared'))->'offer', 'true'::jsonb, 'con el aro, el ancho y la válvula, se puede ofrecer');
select is(pg_temp.judge(pg_temp.wheel('622'), pg_temp.tube('[[622,25,32]]'))->'offer', 'false'::jsonb, 'sólo con el aro, no');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]', 'suggested'))->'offer', 'false'::jsonb, 'ni con lo que dice el nombre');
select is(pg_temp.judge(pg_temp.wheel('622', '28'), pg_temp.tube('[[622,25,32]]', 'declared'))->'ask', null, 'lo que ya se midió no se vuelve a preguntar');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('622', '[50,54,57,60]'), pg_temp.tube('[[622,44,61]]')), 'width'), 'yes', 'un ancho que puede ser varios: entran todos');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('622', '[50,54,57,60]'), pg_temp.tube('[[622,50,54]]')), 'width'), 'maybe', 'entran algunos');
select is(pg_temp.says(pg_temp.judge(pg_temp.wheel('622', '[50,54,57,60]'), pg_temp.tube('[[622,18,25]]')), 'width'), 'no', 'no entra ninguno');

-- Cómo está escrito --------------------------------------------------------------------------
select is(public.fit_wheel_sizes_internal('29"'), '[622]', 'un 29 es 622');
select is(public.fit_wheel_sizes_internal('700C'), '[622]', 'un 700c también');
select is(public.fit_wheel_sizes_internal('27,5"'), '[584]', 'un 27,5 es 584');
select ok(jsonb_array_length(public.fit_wheel_sizes_internal('26')) > 3, 'un 26 no es uno');
select is(public.fit_wheel_sizes_internal('raro'), null, 'lo que no se entiende no se inventa');
select is(public.fit_tire_widths_internal('29"')->0, '50'::jsonb, 'un 29 lleva neumático ancho');
select is(public.fit_tire_widths_internal('700C')->0, '25'::jsonb, 'un 700c, angosto');
select is(public.fit_tire_size_internal('Maxxis Ardent 54-622', 'verified', 'x')#>>'{size,v}', '622', 'el costado: diámetro');
select is(public.fit_tire_size_internal('Maxxis Ardent 54-622', 'verified', 'x')#>>'{width,v}', '54', 'y ancho');
select is(public.fit_tire_size_internal('Specialized Ground Control 29x2.1', 'suggested', 'x')#>>'{size,v}', '622', 'en pulgadas también');
select is(public.fit_tire_size_internal('Specialized Ground Control 29x2.1', 'suggested', 'x')#>>'{width,approximate}', 'true', 'con su ancho aproximado');
select is(public.fit_tire_size_internal('WTB Ranger', 'suggested', 'x'), null, 'sin medida no hay medida');

-- La cadena ----------------------------------------------------------------------------------
create function pg_temp.chain(rear numeric, speeds jsonb, cog text default null, c text default 'verified') returns jsonb language sql as $$
  select public.fit_judge_internal(jsonb_build_object('family', 'chain', 'part', jsonb_build_object('speeds', jsonb_build_object('v', speeds, 'c', c)),
    'drive', jsonb_strip_nulls(jsonb_build_object('rear', case when rear is not null then pg_temp.fact(to_jsonb(rear)) end, 'cog_width', case when cog is not null then pg_temp.fact(to_jsonb(cog)) end)))) $$;
select is(pg_temp.chain(7, '["6","7","8"]')->>'verdict', 'fits', 'una 6-7-8 con 7 piñones');
select is(pg_temp.chain(8, '["6"]')->>'verdict', 'fits', 'la que dice 6 es la misma de 7 y de 8');
select is(pg_temp.chain(9, '["8"]')->>'verdict', 'no', 'una más ancha no entra entre los piñones');
select is(pg_temp.chain(8, '["9"]')->>'verdict', 'unknown', 'una más angosta anda, sin darla por buena');
select is(pg_temp.chain(8, '["9"]')#>>'{checks,0,says}', 'maybe', 'y tampoco es un no');
select is(pg_temp.chain(7, '["1"]')->>'verdict', 'no', 'una de 1/8 en una bici con cambios');
select is(pg_temp.chain(1, '["1"]')->>'verdict', 'fits', 'una de 1/8 con un piñón, sin saber el ancho');
select is(pg_temp.chain(1, '["8"]')->>'ask', 'cog_width', 'una de 3/32 con un piñón: depende de su ancho');
select is(pg_temp.chain(1, '["8"]', '3/32')->>'verdict', 'fits', 'en uno de 3/32 entra');
select is(pg_temp.chain(1, '["8"]', '1/8')->>'verdict', 'no', 'en uno de 1/8 no');
select is(pg_temp.chain(null, '["8"]')->>'ask', 'rear_cogs', 'sin los piñones, los pregunta');
select is(pg_temp.chain(12, '["12"]')->>'ask', 'drivetrain_platform', 'con 12 falta saber de qué sistema');
select is(pg_temp.chain(9, '["9"]', null, 'declared')->'offer', 'true'::jsonb, 'con 9 se puede ofrecer la de 9');
select is(pg_temp.chain(12, '["12"]')->'offer', 'false'::jsonb, 'con 12 todavía no');
select is(pg_temp.chain(7, '["6"]', null, 'declared')->'offer', 'true'::jsonb, 'con 7 sí se puede ofrecer');
select is(pg_temp.chain(7, '["6"]', null, 'declared')->'ask', null, 'y no pregunta los piñones que ya contó el mecánico');
select is(pg_temp.chain(12, '["11"]')->>'verdict', 'no', 'una de 11 no pasa en 12');
select is(pg_temp.chain(7, '["7"]', null, 'declared')->>'verdict', 'unknown', 'con una ficha declarada no se afirma');
select is(pg_temp.chain(7, '["7"]', null, 'declared')->>'agrees', 'true', 'y se sabe que coincide');

-- La rueda de una bici, con sus trabajos ------------------------------------------------------
create function pg_temp.id(n integer) returns uuid language sql immutable as $$ select ('9f1d0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone) values (pg_temp.id(1), 'Calce', 'calce@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.id(11), 'authenticated', 'authenticated', 'calce@example.invalid', '', now(), '{}', '{}', now(), now());
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = pg_temp.id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(101), pg_temp.id(1), 'Persona', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size) values (pg_temp.id(301), pg_temp.id(1), pg_temp.id(101), 'Prueba', 'Calce', '29"');
insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (pg_temp.id(1), pg_temp.id(301),
  '{"values":{"valveType":"presta"},"sources":{"valveType":"mechanic"},"confirmed":{"valveType":true},"photoObservations":{"tires":"Specialized Ground Control 29x2.1"},"sheetObservations":["tires"]}');
create function pg_temp.template(family text) returns uuid language sql as
$$ select id from public.spec_templates where technical_family = family and is_active and tenant_id is null order by key limit 1 $$;
insert into public.products (id, tenant_id, name, sku, price, spec_template_id) values
  (pg_temp.id(601), pg_temp.id(1), 'Cámara 29', 'CAL-1', 7000, pg_temp.template('tube')),
  (pg_temp.id(602), pg_temp.id(1), 'Cámara 26', 'CAL-2', 7000, pg_temp.template('tube')),
  (pg_temp.id(603), pg_temp.id(1), 'Neumático 26', 'CAL-3', 17000, pg_temp.template('tire'));
create function pg_temp.sheet(product integer, field text, made jsonb default null, said text default null, source text default 'supplier_text') returns void language sql as $$
  insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_json, value_text, source)
  select pg_temp.id(1), 'product', pg_temp.id(product), d.id, made, said, source from public.spec_definitions d where d.key = field and d.tenant_id is null limit 1
$$;
select pg_temp.sheet(601, 'tube_fit_rows', '{"rows":[{"id":"a","values":{"bead_seat_diameter_mm":"622","width_min_mm":"44.4","width_max_mm":"61"},"sources":[]}],"schema_version":1}');
select pg_temp.sheet(602, 'tube_fit_rows', '{"rows":[{"id":"a","values":{"bead_seat_diameter_mm":"559","width_min_mm":"44.4","width_max_mm":"56"},"sources":[]}],"schema_version":1}');
select pg_temp.sheet(603, 'tire_etrto', null, '52-559', 'research');
create function pg_temp.of_bike(job integer default null) returns jsonb language sql as
$$ select public.fit_wheel_internal(pg_temp.id(1), pg_temp.id(301), null, case when job is not null then pg_temp.id(200 + job) end, now()) $$;

select is(pg_temp.of_bike()#>>'{size,0,s}', 'photo', 'primero lo que se vio en la foto');
select is(pg_temp.of_bike()#>>'{size,0,c}', 'suggested', 'que nadie ha confirmado');
select is(round((pg_temp.of_bike()#>>'{width,0,v}')::numeric), 53::numeric, 'con su ancho');
select is(pg_temp.of_bike()#>>'{size,1,raw}', '29"', 'después el aro escrito');
select is(pg_temp.of_bike()#>>'{width,1,s}', 'wheel_size', 'que también dice un ancho, al final');
select is(pg_temp.of_bike()#>>'{valve,0,c}', 'declared', 'la válvula dice el agujero sin haberlo medido');
update public.bike_profiles set technical_profile = technical_profile || '{"confirmedObservations":["tires"]}' where bike_id = pg_temp.id(301);
select is(pg_temp.of_bike()#>>'{size,0,c}', 'verified', 'confirmado por una persona, vale');
select is((select facts#>>'{tire_etrto,c}' from public.product_fit_facts_internal(pg_temp.id(1), array[pg_temp.id(603)])), 'declared', 'la ficha de un producto dice cuánto vale cada dato');

-- Un trabajo cambia el neumático y le pone cámara: manda el nuevo.
create function pg_temp.job(n integer) returns void language plpgsql as $$
declare finished uuid := (select id from public.job_statuses where tenant_id = pg_temp.id(1) and code = 'FINALIZADO');
begin
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority, total_cost, created_by, arrival_date, completed_at)
  values (pg_temp.id(200 + n), pg_temp.id(1), 'PG-CAL-' || n, pg_temp.id(101), pg_temp.id(301), 'work_order', 'FINALIZADO', finished, 'NORMAL', 0, pg_temp.id(11), now(), now());
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id) values (pg_temp.id(400 + n), pg_temp.id(1), pg_temp.id(200 + n), pg_temp.id(301)) on conflict do nothing;
end $$;
create function pg_temp.line(n integer, job integer, product integer) returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, product_name, quantity, unit_price, item_type)
  values (pg_temp.id(700 + n), pg_temp.id(1), pg_temp.id(200 + job), (select id from public.mechanic_job_bikes where job_id = pg_temp.id(200 + job)), pg_temp.id(product), 'Línea', 1, 1, 'product')
$$;
select pg_temp.job(1); select pg_temp.line(1, 1, 601);
select is((select answer->>'agrees' from public.fit_exam_internal(pg_temp.id(1), 'tube', now() - interval '1 day') where line_id = pg_temp.id(701)), 'true', 'la cámara 29 en la bici 29 coincide');
select is((select (better, against)::text from public.fit_exam_internal(pg_temp.id(1), 'tube', now() - interval '1 day') where line_id = pg_temp.id(701)), '(0,1)', 'y ninguna otra iría antes');
select pg_temp.line(2, 1, 603);
select is(pg_temp.of_bike(1)#>>'{size,0,v}', '559', 'con un neumático nuevo en el trabajo, manda el nuevo');
select is(jsonb_array_length(pg_temp.of_bike(1)->'size'), 1, 'y lo que se sabía de la rueda ya no la describe');
select is((select answer->>'agrees' from public.fit_exam_internal(pg_temp.id(1), 'tube', now() - interval '1 day') where line_id = pg_temp.id(701)), 'false', 'la cámara 29 ya no va');

-- La transmisión: lo que contó el mecánico, y el cassette nuevo del mismo trabajo.
update public.bike_profiles set technical_profile = jsonb_set(jsonb_set(jsonb_set(technical_profile, '{values,drivetrainConfig}', '"3x7"'), '{sources,drivetrainConfig}', '"mechanic"'), '{confirmed,drivetrainConfig}', 'true')
 where bike_id = pg_temp.id(301);
insert into public.products (id, tenant_id, name, sku, price, spec_template_id) values
  (pg_temp.id(604), pg_temp.id(1), 'Cadena 8', 'CAL-4', 9000, pg_temp.template('chain')),
  (pg_temp.id(605), pg_temp.id(1), 'Cassette 9', 'CAL-5', 19000, pg_temp.template('cassette'));
create function pg_temp.chosen(product integer, field text, option text) returns void language sql as $$
  with fact as (
    insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, source)
    select pg_temp.id(1), 'product', pg_temp.id(product), d.id, 'research' from public.spec_definitions d where d.key = field and d.tenant_id is null limit 1
    returning id, spec_definition_id)
  insert into public.spec_fact_values (fact_id, value_id, position)
  select fact.id, v.id, 0 from fact join public.spec_definition_values v on v.spec_definition_id = fact.spec_definition_id and v.label = option
$$;
select pg_temp.chosen(604, 'chain_speeds', '8');
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, source, value_number)
select pg_temp.id(1), 'product', pg_temp.id(605), d.id, 'research', 9 from public.spec_definitions d where d.key = 'sprocket_count' and d.tenant_id is null;
create function pg_temp.drive(job integer) returns jsonb language sql as
$$ select public.fit_drive_internal(pg_temp.id(1), pg_temp.id(301), pg_temp.id(200 + job), now()) $$;
select pg_temp.job(2); select pg_temp.line(3, 2, 604);
select is((pg_temp.drive(2)#>>'{rear,0,v}')::numeric, 7::numeric, '«3x7» son siete atrás, no veintiuno');
select is(pg_temp.drive(2)#>>'{rear,0,c}', 'verified', 'los contó una persona');
select is((select (answer->>'agrees', better)::text from public.fit_exam_internal(pg_temp.id(1), 'chain', now() - interval '1 day') where line_id = pg_temp.id(703)), '(true,0)', 'la cadena de 8 coincide');
insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, product_name, quantity, unit_price, item_type)
values (pg_temp.id(704), pg_temp.id(1), pg_temp.id(202), null, pg_temp.id(605), 'Línea', 1, 1, 'product');
select is((pg_temp.drive(2)#>>'{rear,0,v}')::numeric, 7::numeric, 'un cassette en General no es de esta bici');
select pg_temp.line(5, 2, 605);
select is((pg_temp.drive(2)#>>'{rear,0,v}')::numeric, 9::numeric, 'con cassette nuevo manda el nuevo');
select is((select answer->>'agrees' from public.fit_exam_internal(pg_temp.id(1), 'chain', now() - interval '1 day') where line_id = pg_temp.id(703)), 'false', 'y la cadena de 8 ya no va');
select is(public.fit_wheel_internal(pg_temp.id(2), pg_temp.id(301), null, null, now()), '{"side": null}', 'otro taller no ve esta rueda');
select ok(not has_function_privilege('authenticated', 'public.fit_judge_internal(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.fit_exam_internal(uuid, text, timestamptz)', 'execute'), 'nadie lo ve todavía');

select * from finish();
rollback;
