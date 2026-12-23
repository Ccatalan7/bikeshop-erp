begin;
select no_plan();
-- Esencial, Recomendado y Completo desde una misma hoja. Precios sintéticos.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Qué tan necesario es, sin leer nada ------------------------------------------------------
create function pg_temp.need(p_key text, p_seen jsonb, p_cogs integer default null, p_drive boolean default false, p_hydraulic boolean default null)
returns text language sql as $$ select w->>'need' || coalesce(' ' || (w->>'only_if'), '') from public.finding_work_internal(p_key, p_seen, p_cogs, p_drive, p_hydraulic) w $$;
select is(pg_temp.need(k, s::jsonb, cogs, drive), said, what) from (values
  ('brake:brakes', '{"symptom_keys":["low_power","noise"]}', null, false, 'vital', 'frena poco no espera, aunque además suene'),
  ('brake:brakes', '{"symptom_keys":["rubbing"]}', null, false, 'soon', 'roza: conviene'),
  ('brake:brakes', '{"symptom_keys":["noise"]}', null, false, 'later', 'sólo suena: puede esperar'),
  ('pads:brakes', '{"pad_wear_percent":80}', null, false, 'vital', 'pastilla en cambio urgente'),
  ('pads:brakes', '{"pad_wear_percent":0.8}', null, false, 'vital', 'la barra que guardó de 0 a 1'),
  ('pads:brakes', '{"pad_wear_percent":60}', null, false, 'soon', 'pastilla gastada'),
  ('pads:brakes', '{"pad_wear_percent":10,"pad_contamination_status":"contaminated"}', null, false, 'vital', 'contaminada no frena, tenga la pasta que tenga'),
  ('chain:chain', '{"chain_wear_percent":100}', 7, true, 'vital', 'cadena de 1 y vino porque salta'),
  ('chain:chain', '{"chain_wear_percent":100}', 7, false, 'soon', 'cadena de 1 sin queja: conviene'),
  ('chain:chain', '{"chain_wear_percent":75}', 7, true, 'soon', 'la de 0,75 conviene'),
  ('chain:chain', '{"chain_wear_percent":50}', 7, true, 'later', 'la de 0,50 espera hasta diez piñones'),
  ('chain:chain', '{"chain_wear_percent":50}', 11, false, 'soon', 'y desde once ya conviene'),
  ('chain:chain', '{"chain_wear_band":"over_75"}', 7, false, 'soon', 'también si se anotó sin medir'),
  ('sprockets:sprockets', '{"cassette_condition":"worn","chain_wear_percent":100}', 7, true, 'vital skips', 'el piñón gastado se sabe al probar la cadena nueva'),
  ('sprockets:sprockets', '{"cassette_condition":"worn","chain_wear_percent":75}', 7, false, 'soon skips', 'y sin queja también'),
  ('sprockets:sprockets', '{"cassette_condition":"worn"}', 7, false, 'later', 'gastado y con la cadena buena, espera'),
  ('sprockets:sprockets', '{"cassette_condition":"replace","chain_wear_percent":100}', 7, false, 'soon', 'el que hay que cambiar no se prueba'),
  ('tire:tires', '{"tire_condition":"worn"}', null, false, 'soon', 'neumático gastado: anda un rato más'),
  ('tire:tires', '{"tire_condition":"damaged"}', null, false, 'vital', 'dañado, no'),
  ('wheel:truing', '{"spoke_condition":"broken"}', null, false, 'vital', 'rayo cortado'),
  ('wheel:truing', '{"rim_condition":"cracked","spoke_condition":"uneven"}', null, false, 'vital', 'llanta trizada'),
  ('wheel:truing', '{"spoke_condition":"uneven"}', null, false, 'soon', 'descentrada'),
  ('bearing:hubs', '{"hub_bearing_condition":"play"}', null, false, 'soon', 'maza con juego'),
  ('bearing:hubs', '{"hub_bearing_condition":"rough"}', null, false, 'later', 'maza áspera'),
  ('bearing:headset', '{"headset_bearing_condition":"play"}', null, false, 'vital', 'dirección con juego'),
  ('cables:shifting', '{"rear_derailleur_condition":"bent"}', null, false, 'vital', 'pata doblada: se mete en los rayos'),
  ('cables:shifting', '{"cable_condition":"corroded"}', null, false, 'later', 'piola oxidada'),
  ('dirt:cleaning', '{"chain_lubrication_status":"dry"}', null, false, 'soon', 'transmisión seca')
) cases(k, s, cogs, drive, said, what);
select is((select string_agg(public.finding_work_internal('pads:brakes', v::jsonb, null, false, false)->>'need', ' ' order by n) from unnest(array['{"pad_wear_percent":60}', '{"pad_wear_percent":60,"symptom_keys":["low_power"]}', '{"pad_wear_percent":50,"symptom_keys":["low_power"]}']) with ordinality x(v, n)),
          'soon vital later', 'gastadas y frenando poco no esperan');
select is(public.finding_work_internal('wheel:truing', '{"spoke_condition":"broken"}', null, false, false)->'works', '["true_wheel","true_wheel","true_wheel"]'::jsonb, 'un rayo cortado se cobra con el centrado');
select ok(not public.finding_work_internal('wheel:truing', '{"spoke_condition":"broken","rim_condition":"bent"}', null, false, false) ? 'works', 'y con la llanta doblada lo decide quien la mira');
select is(public.finding_work_internal('brake:brakes', '{"symptom_keys":["spongy_lever"]}', null, false, true)->'works'->>0, 'bleed_brake', 'la manilla esponjosa de un hidráulico se purga');
select is(public.finding_work_internal('brake:brakes', '{"symptom_keys":["spongy_lever"]}', null, false, false)->'works'->>0, 'adjust_brake', 'la de uno de piola se regula');
select ok(not public.finding_work_internal('brake:brakes', '{"symptom_keys":["spongy_lever"]}', null, false, null) ? 'works', 'y sin saber cuál es, lo decide quien la mira');

select is(public.quote_kind_asked_internal(said), kind, coalesce(said, 'sin pedido')) from (values
  ('Realizar diagnóstico para dejar operativa', 'essential'), ('DIAGNOSTICO GENERAL Y ENFOCADO EN LO CRITICO', 'essential'),
  ('Que quede funcional y segura', 'essential'), ('DIAGNOSTICO GENERAL PARA VENDER', 'essential'),
  ('Diagnóstico completo', 'recommended'), ('Revisión completa de la bici', 'recommended'), ('Revisar frenos', 'recommended'), (null, 'recommended'),
  ('Mantención completa', 'complete'), ('Dejarla impecable', 'complete'), ('Cliente solicita mantención general', 'complete'),
  ('Reposición básica de la bicicleta', 'essential'), ('Dejar bicicleta funcional', 'essential'), ('Para uso seguro de niño', 'essential'),
  ('Diagnóstico enfocado en su seguridad', 'essential'), ('Hacer lo más urgente', 'essential'), ('Busca algo más barato', 'essential'),
  -- Con las mismas palabras y sin pedir menos.
  ('Evaluar si es necesario cambio de eje', 'recommended'), ('Limpieza básica de transmisión', 'recommended'), ('Quedó rota pero está funcional', 'recommended'),
  ('Ejes sólidos para mejor seguridad', 'recommended'), ('No está seguro de la medida', 'recommended'), ('Dos presupuestos [barato-caro]', 'recommended')) asked(said, kind);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a5d00000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Sombra', 'sombra@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-sombra@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-sombra@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Sombra', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 36) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas'),
  (pg_temp.id(102), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'),
  (pg_temp.id(103), pg_temp.id(1), 'Limpieza', 'Servicio / Limpieza'),
  (pg_temp.id(104), pg_temp.id(1), 'Mantenciones', 'Servicio / Mantenciones');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Transmisión / Cadenas'), (102, 'Servicio / Frenos'), (103, 'Servicio / Limpieza'),
               (104, 'Servicio / Mantenciones')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'SOM-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'Cadena 8 velocidades', 9000, false, 101, 4),
               (211, 'Regular freno', 4100, true, 102, null), (212, 'Mantener freno', 9200, true, 102, null),
               (213, 'Ajustar maza', 4300, true, null, null), (214, 'Mantener maza', 8400, true, null, null),
               (215, 'Limpiar transmisión', 5500, true, 103, null), (216, 'Limpiar entera', 8600, true, 103, null),
               (217, 'Regular cambio', 4700, true, null, null), (218, 'Mantener cambio', 8800, true, null, null)) v(n, name, price, service, cat, stock);
create function pg_temp.job(p_n integer, p_bike integer, p_request text) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-SOM-' || p_n, pg_temp.id(21), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
    'DIAGNOSTICO', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'DIAGNOSTICO'), 'NORMAL',
    p_request, 0, pg_temp.id(11));
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id)
  values (pg_temp.id(p_n + 300), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_bike))
  on conflict (job_id, bike_id) do nothing;
$$;
-- La bici del trabajo, se haya creado sola o no.
create function pg_temp.jb(p_job integer) returns uuid language sql as $$
  select job_bike.id from public.mechanic_job_bikes job_bike where job_bike.job_id = pg_temp.id(p_job) $$;
create function pg_temp.sheet(p_job integer, p_sheet jsonb) returns void language sql as $$
  update public.mechanic_job_bikes set diagnosis_sheet_data = p_sheet where id = pg_temp.jb(p_job) $$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, item_type,
    quantity, unit_price, total_price, location_key)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), pg_temp.jb(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.session(n integer) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('role','authenticated','sub',pg_temp.id(n))::text,true);
  select set_config('request.jwt.claim.sub',pg_temp.id(n)::text,true);
$$;
create function pg_temp.propose(sheet jsonb, request text default null) returns jsonb language sql as $$
  select public.job_quote_proposal_internal(pg_temp.id(1), pg_temp.id(31), request, sheet)->'items'
$$;
create function pg_temp.lines(j integer) returns jsonb language sql as $$
  select coalesce(jsonb_agg(to_jsonb(i) order by i.id),'[]') from public.mechanic_job_items i where i.job_id = pg_temp.id(j)
$$;

insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quick_review', 'on');
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id)
select pg_temp.id(1), v.k, pg_temp.id(v.n) from (values ('adjust_brake', 211), ('service_brake', 212), ('tighten_hub', 213), ('service_hub', 214),
  ('clean_drivetrain', 215), ('full_cleaning', 216), ('adjust_shifting', 217), ('stiff_shift_cable', 218)) v(k, n);
create function pg_temp.quote(j integer, kind text default null, remove text[] default '{}', restore text[] default '{}', choose jsonb default '{}', preview boolean default false)
returns jsonb language sql as $$ select public.quick_review_to_quote_v1(pg_temp.jb(j), remove, restore, preview, choose, kind) $$;
create function pg_temp.said(j integer) returns text language sql as $$
  select coalesce(string_agg(i.product_name || case i.location_key when 'front' then ' adelante' when 'rear' then ' atrás' else '' end, ', ' order by i.product_name, i.location_key), '')
    from public.mechanic_job_items i where i.job_id = pg_temp.id(j) $$;
create function pg_temp.sums(p jsonb) returns text language sql as $$
  select string_agg((k->>'kind') || ' ' || round((k->>'total')::numeric) || case when (k->>'about')::boolean then '≈' else '' end, ', ' order by n) from jsonb_array_elements(p->'kinds') with ordinality x(k, n) $$;
create function pg_temp.pending(j integer) returns text language sql as $$
  select coalesce(string_agg(p.name, ', ' order by p.name), '') from public.bike_pending_work_internal(pg_temp.id(1),
    (select array_agg(b.bike_id) from public.mechanic_job_bikes b where b.job_id = pg_temp.id(j)), pg_temp.id(j)) p where p.same_job $$;

select pg_temp.job(41, 31, 'Diagnóstico completo para dejar operativa');
select pg_temp.job(42, 32, 'Los cambios saltan');
select pg_temp.job(43, 33, null);
select pg_temp.session(11);
-- Frena poco atrás, maza trasera con juego y transmisión sucia; la maza delantera, áspera.
create function pg_temp.hoja() returns jsonb language sql immutable as $$ select
  '{"rear_brake":{"symptom_keys":["low_power"]},"rear_wheel":{"hub_bearing_condition":"play","rim_condition":"ok"},
    "front_wheel":{"hub_bearing_condition":"rough","rim_condition":"ok"},"drivetrain":{"chain_lubrication_status":"dirty"}}'::jsonb $$;
select pg_temp.sheet(41, pg_temp.hoja());
set constraints quick_review_follow_sheet immediate;

-- Apagado, la propuesta de siempre --------------------------------------------------------
select ok(not pg_temp.quote(41, preview => true) ? 'kinds' and not pg_temp.quote(41, preview => true) @> '{"items":[{"need":"vital"}]}', 'apagado no hay presupuestos que elegir');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quote_kinds', 'on');

select is(pg_temp.sums(pg_temp.quote(41, preview => true)), 'essential 4100, recommended 18000, complete 34600', 'tres montos desde la misma hoja');
select is(pg_temp.quote(41, preview => true)->>'kind', 'essential', 'pidió dejarla operativa: parte por el esencial');
select is(pg_temp.said(41), '', 'mirar no escribe nada');
select throws_ok($$select pg_temp.quote(41, 'gratis')$$, '22023', null, 'sólo hay tres');

select is(pg_temp.quote(41, 'essential')->>'status', 'draft', 'pasar el esencial');
select is(pg_temp.said(41), 'Regular freno atrás', 'lleva sólo lo que no espera, con el trabajo que alcanza');
select pg_temp.quote(41, 'recommended');
select is(pg_temp.said(41), 'Limpiar transmisión, Mantener maza atrás, Regular freno atrás', 'recomendado suma lo que conviene');
select pg_temp.quote(41, 'complete');
select is(pg_temp.said(41), 'Limpiar entera, Mantener freno atrás, Mantener maza adelante, Mantener maza atrás', 'completo hace todo, con mantención donde bastaba ajustar');
select pg_temp.quote(41, 'essential');
select is(pg_temp.said(41), 'Regular freno atrás', 'y se vuelve al esencial');
select is(pg_temp.pending(41), '', 'probar uno y otro no deja nada como rechazado por el cliente');
select is((select total_cost from public.mechanic_jobs where id = pg_temp.id(41)), 4100::numeric, 'el trabajo suma lo elegido');

-- Lo que espera no se reclama como olvidado, y al entregar sí se dice ------------------------
create function pg_temp.asks(j integer) returns text language sql as $$
  select coalesce(string_agg(g.key, ', ' order by g.key), '') from public.job_diagnosis_gaps_v1(
    (select b.diagnosis_sheet_data from public.mechanic_job_bikes b where b.id = pg_temp.jb(j)),
    (select jsonb_agg(jsonb_build_object('product_id', i.service_product_id, 'item_type', i.item_type, 'system_key', i.system_key, 'name', i.product_name, 'side', i.location_key))
       from public.mechanic_job_items i where i.job_id = pg_temp.id(j)),
    pg_temp.id(j), (select b.bike_id from public.mechanic_job_bikes b where b.id = pg_temp.jb(j))) g $$;
create function pg_temp.left_out(j integer, later boolean) returns text language sql as $$
  select coalesce(string_agg(g.key, ', ' order by g.key), '') from public.job_gaps_internal(pg_temp.id(1), array[pg_temp.id(j)], later) g $$;
select is(pg_temp.asks(41), '', 'el formulario no pide lo que quedó para después');
select is(pg_temp.left_out(41, false), '', 'tampoco «Hoy»');
select is(pg_temp.left_out(41, true), 'bearing:hubs, dirt:cleaning', 'al entregarla se dice que quedó sin hacer');
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'quote_kinds';
select is(pg_temp.asks(41), 'bearing:hubs, dirt:cleaning', 'con el interruptor apagado se pide, como siempre');
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(1) and key = 'quote_kinds';
-- El completo estuvo toda la mañana y el cliente prefirió el esencial.
select pg_temp.quote(41, 'complete');
update public.mechanic_job_items set created_at = now() - interval '3 hours' where job_id = pg_temp.id(41);
select pg_temp.quote(41);
select pg_temp.quote(41, 'essential');
select is(pg_temp.pending(41), 'Limpiar entera, Mantener maza, Mantener maza', 'lo que estuvo puesto queda anotado para ofrecerlo después');
select is(pg_temp.said(41) || ' / ' || pg_temp.asks(41), 'Regular freno atrás / ', 'y no se pide dos veces');
delete from public.mechanic_job_declined_items where job_id = pg_temp.id(41);

-- Lo que espera se agrega de a uno ---------------------------------------------------------
select ok(pg_temp.quote(41, preview => true)->'items' @> '[{"slot":"bearing:hubs:rear","out":true,"service_name":"Ajustar maza","unit_price":4300}]', 'lo que espera se ve con el trabajo que se agregaría');
select pg_temp.quote(41, restore => array['bearing:hubs:rear']);
select is(pg_temp.said(41), 'Ajustar maza atrás, Regular freno atrás', 'agregada con el ajuste, que es lo que lleva el esencial');
select ok(pg_temp.quote(41, preview => true) @> '{"added":["bearing:hubs:rear"],"removed":[]}', 'queda anotado que se agregó');
select is(pg_temp.sums(pg_temp.quote(41, preview => true)), 'essential 8400, recommended 18000, complete 34600', 'y el esencial suma lo agregado');
select pg_temp.quote(41, remove => array['bearing:hubs:rear']);
select is(pg_temp.said(41), 'Regular freno atrás', 'sacarla la devuelve a la espera');
select ok(pg_temp.quote(41, preview => true) @> '{"added":[]}' and pg_temp.quote(41, preview => true)->'removed' = '[]', 'sin dejarla como quitada');

-- Lo que alguien quita sigue quitado con cualquiera ----------------------------------------
select pg_temp.quote(41, 'recommended');
select pg_temp.quote(41, remove => array['dirt:cleaning:none']);
select pg_temp.quote(41, 'complete');
select is(pg_temp.said(41), 'Mantener freno atrás, Mantener maza adelante, Mantener maza atrás', 'la limpieza quitada no vuelve al cambiar de presupuesto');
select pg_temp.quote(41, restore => array['dirt:cleaning:none']);
select is(pg_temp.said(41), 'Limpiar entera, Mantener freno atrás, Mantener maza adelante, Mantener maza atrás', 'vuelve cuando la reponen');

-- Más o menos trabajo en una línea ---------------------------------------------------------
select pg_temp.quote(41, choose => jsonb_build_object('brake:brakes:rear', pg_temp.id(211)));
select is(pg_temp.said(41), 'Limpiar entera, Mantener maza adelante, Mantener maza atrás, Regular freno atrás', 'el freno se regula aunque el resto vaya completo');
select pg_temp.sheet(41, jsonb_set(pg_temp.hoja(), '{front_brake}', '{"symptom_keys":["rubbing"]}'));
select is(pg_temp.said(41), 'Limpiar entera, Mantener freno adelante, Mantener maza adelante, Mantener maza atrás, Regular freno atrás', 'y otra marca en la hoja lo respeta, con el presupuesto elegido');
select pg_temp.quote(41, 'recommended');
select is(pg_temp.said(41), 'Limpiar transmisión, Mantener maza atrás, Regular freno adelante, Regular freno atrás', 'también al cambiar de presupuesto');
select pg_temp.quote(41, 'complete', choose => '{"brake:brakes:rear":null}');
select ok(pg_temp.said(41) like '%Mantener freno atrás%', 'soltarlo vuelve al del presupuesto');
select throws_ok($$select pg_temp.quote(41, choose => jsonb_build_object('brake:brakes:rear', pg_temp.id(214)))$$, '22023', null, 'una maza no arregla un freno');

-- El piñón que se sabe al probar, y lo que pidió ------------------------------------------
select pg_temp.sheet(42, '{"drivetrain":{"chain_wear_percent":100,"cassette_condition":"worn","rear_derailleur_condition":"attention"}}');
select ok(pg_temp.quote(42, preview => true)->'items' @> '[{"key":"sprockets:sprockets","only_if":"skips","kinds":["complete"]},{"key":"chain:chain","need":"vital"},{"key":"cables:shifting","asked":true}]',
  'cadena y cambio entran; el piñón, sólo si salta');
select is(pg_temp.sums(pg_temp.quote(42, preview => true)), 'recommended 13700≈, complete 17800≈', 'la cadena sin elegir entra con el precio de la que se ofrece, y dos iguales no se repiten');
select is(pg_temp.quote(42, preview => true)->'kinds'->0->>'open', '0', 'sin nada por cotizar');
select is(pg_temp.quote(42, preview => true)->'kinds'->1->>'open', '1', 'el piñón no tiene con qué');

select ok(public.quote_plan_internal(pg_temp.id(1), pg_temp.propose('{"drivetrain":{"chain_wear_percent":100,"cassette_condition":"worn"}}', 'Cambiar cadena y piñón'),
    '{"drivetrain":{"chain_wear_percent":100,"cassette_condition":"worn"}}', '[{"key":"sprockets:sprockets","kind":"part","side":"none"}]', 'Cambiar cadena y piñón', 7, null)
  @> '[{"key":"sprockets:sprockets","asked":true,"kinds":["essential","recommended","complete"]}]', 'si pidió cambiar el piñón, no depende de que salte');

-- Si no hay nada que no pueda esperar -----------------------------------------------------
select pg_temp.sheet(43, '{"front_wheel":{"hub_bearing_condition":"rough"}}');
select is(pg_temp.quote(43, 'essential', preview => true)->>'kind', 'complete', 'el primero que lleva algo');
select is(pg_temp.sums(pg_temp.quote(43, preview => true)), 'complete 8400', 'y uno solo no se elige');
select pg_temp.quote(43);
select is(pg_temp.said(43), 'Mantener maza adelante', 'sin elegir ninguno pasa lo que hay');

-- Una app de antes, que no manda cuál ------------------------------------------------------
create function pg_temp.before(j integer, restore text[] default '{}', preview boolean default false) returns jsonb language sql as $$
  select public.quick_review_to_quote_v1(p_job_bike_id => pg_temp.jb(j), p_restore => restore, p_preview => preview) $$;
select pg_temp.job(49, 31, 'Diagnóstico completo para dejar operativa');
select pg_temp.sheet(49, pg_temp.hoja());
select ok(not pg_temp.before(49, preview => true) ? 'kinds' and not pg_temp.before(49, preview => true)->'items' @> '[{"out":true}]', 've la lista de siempre');
select pg_temp.before(49);
select is(pg_temp.said(49), 'Limpiar transmisión, Mantener maza adelante, Regular freno atrás', 'y pasa todo lo que tiene servicio, con los de siempre');
select pg_temp.sheet(49, jsonb_set(pg_temp.hoja(), '{front_brake}', '{"symptom_keys":["rubbing"]}'));
select is(pg_temp.said(49), 'Limpiar transmisión, Mantener maza adelante, Regular freno adelante, Regular freno atrás',
  'a un borrador sin presupuesto elegido no se le cae ni se le cambia nada solo');
select ok(not pg_temp.quote(49, preview => true) ? 'kinds', 'tampoco al abrirlo con la app nueva');
select pg_temp.quote(49, 'essential');
select is(pg_temp.said(49), 'Regular freno atrás', 'hasta que alguien elige uno');
select ok(pg_temp.before(49, preview => true)->'removed' @> '["bearing:hubs:rear","dirt:cleaning:none"]' and not pg_temp.before(49, preview => true) ? 'kinds',
  'en la app de antes, lo que espera se ve quitado');
select ok(pg_temp.before(49, restore => array['bearing:hubs:rear'])->'removed' @> '["dirt:cleaning:none"]' and pg_temp.said(49) = 'Ajustar maza atrás, Regular freno atrás',
  'y al volver a ponerlo se agrega');

-- Un trabajo que ya tiene líneas puestas a mano ---------------------------------------------
create function pg_temp.kinds(j integer, up_to numeric default null) returns jsonb language sql as $$ select public.job_quote_kinds_v1(pg_temp.id(j), up_to) $$;
create function pg_temp.totals(p jsonb) returns text language sql as $$
  select string_agg((k->>'label') || ' ' || round((k->>'total')::numeric) || case when (k->>'about')::boolean then '≈' else '' end, ', ' order by n) from jsonb_array_elements(p->'kinds') with ordinality x(k, n) $$;
create function pg_temp.does(p jsonb, one jsonb) returns text language sql as $$
  select string_agg(w->>'work', ', ' order by w->>'work') from jsonb_array_elements(p->'works') w where one->'does' @> jsonb_build_array(w->'n') $$;
select pg_temp.job(44, 34, 'Revisar la maza trasera');
select pg_temp.sheet(44, '{"rear_brake":{"symptom_keys":["low_power"]},"rear_wheel":{"hub_bearing_condition":"play"},"front_wheel":{"spoke_condition":"uneven"},"drivetrain":{"chain_wear_percent":75}}');
insert into public.mechanic_job_items (tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, item_type, quantity, unit_price, total_price, location_key, system_key)
select pg_temp.id(1), pg_temp.id(44), pg_temp.jb(44), p.id, case when p.is_service then p.id end, p.name, case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, v.side, v.place
  from (values (212, 'rear', null), (214, 'rear', null), (201, 'none', 'drivetrain')) v(n, side, place) join public.products p on p.id = pg_temp.id(v.n);
select is(pg_temp.totals(pg_temp.kinds(44)), 'Esencial 8400, Recomendado 26600, Completo 26600', 'los tres de lo que ya está puesto');
select is(pg_temp.kinds(44)->'kinds'->1->>'open', '1', 'el centrado sin servicio elegido queda por cotizar');
select is(pg_temp.kinds(44)->>'suggested', 'recommended', 'pidió revisar algo: el recomendado primero');
select ok(pg_temp.kinds(44)->'works' @> '[{"work":"Mantener freno, atrás","why":"Frena poco","need":"vital","risky_to_wait":true,"amount":9200,"lowest":4100,"lowest_work":"Regular freno"}]', 'dice por qué, que dejarlo es peligroso y qué alcanza');
select ok(pg_temp.kinds(44)->'works' @> '[{"need":"soon","asked":true,"amount":8400,"lowest":4300}]', 'lo que pidió va en el esencial aunque pudiera esperar');
select ok(exists (select from jsonb_array_elements(pg_temp.kinds(44)->'works') w where w ? 'missing' and w->>'why' = 'Descentrada'), 'y lo que pide la hoja y nadie puso, aparte');
select is(pg_temp.kinds(44, 9000)#>>'{with_up_to,total}', '8400', 'con 9.000 se hace lo esencial, ajustando');
select is(pg_temp.kinds(44, 18000)#>>'{with_up_to,total}', '17400', 'con 18.000 además la cadena');
select is(pg_temp.kinds(44, 5000)#>'{with_up_to,short_for_essential}', '3400'::jsonb, 'con 5.000 no alcanza lo esencial, y dice cuánto falta');
select is(pg_temp.totals(pg_temp.kinds(43)), 'Esencial 0, Recomendado 0, Completo 8400', 'sin nada urgente no lo inventa');
-- «Ajustar» lo dice en cada línea
create function pg_temp.adjust(j integer) returns text language sql as $$
  select string_agg((l->>'name') || ' ' || coalesce(l->>'kind', '—'), ', ' order by l->>'name') from jsonb_array_elements(public.job_quote_adjust_v1(pg_temp.id(j))->'lines') l $$;
select is(pg_temp.adjust(44), 'Cadena recommended, Mantener freno essential, Mantener maza essential', 'cada línea sabe desde cuál va');
select is((select string_agg(l->>'name', ', ' order by (l->>'place')::integer) from jsonb_array_elements(public.job_quote_adjust_v1(pg_temp.id(44))->'lines') l),
  'Mantener freno, Mantener maza, Cadena', 'y en qué lugar entra si no alcanza para todo: el freno, lo que pidió y después lo demás');
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'quote_kinds';
select is(pg_temp.adjust(44), 'Cadena —, Mantener freno —, Mantener maza —', 'apagado, la hoja de antes');
select ok(not exists (select from jsonb_array_elements(public.job_quote_adjust_v1(pg_temp.id(44))->'lines') l where l ? 'place'), 'sin lugares');
select ok(pg_temp.kinds(44) ? 'kinds', 'el cálculo sigue para quien pregunta');
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(1) and key = 'quote_kinds';
select pg_temp.session(12);
select is(pg_temp.kinds(44), null, 'el vecino no lo ve');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select throws_ok($$select pg_temp.kinds(44)$$, '42501', null, 'sin sesión tampoco');
select ok(exists (select from assistant_runtime.data_calculations_internal_v1() c where c.name = 'job_quote_kinds_v1' and c.what like '%algo más barato%'), 'el asistente lo encuentra solo');

select ok(not has_function_privilege('anon', 'public.quick_review_to_quote_v1(uuid,text[],text[],boolean,jsonb,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.quote_plan_internal(uuid,jsonb,jsonb,jsonb,text,integer,boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public.finding_work_internal(text,jsonb,integer,boolean,boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public.job_quote_kinds_internal(uuid,uuid,numeric)', 'execute')
  and not has_function_privilege('anon', 'public.job_quote_kinds_v1(uuid,numeric)', 'execute'), 'nadie llama las de adentro');
select * from finish();
rollback;
