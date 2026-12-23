begin;
select no_plan();
select ok(exists (select from pg_policies where schemaname='public'
    and tablename='quick_review_interventions' and policyname='edit_review_services'
    and qual like '%rls_settings_tenant_ids%' and with_check like '%rls_settings_tenant_ids%'),
  'el mapa de revisión consulta los permisos de configuración una vez por sentencia');
-- Revisión rápida y borrador. Precios sintéticos para detectar importes fijos.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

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
               (211, 'Servicio A', 4123, true, 102, null),
               (212, 'Servicio B', 5678, true, 103, null),
               (213, 'Servicio C', 3789, true, null, null),
               (214, 'Servicio D', 8234, true, null, null),
               (215, 'Servicio E', 25000, true, 104, null)) v(n, name, price, service, cat, stock);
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

select ok(pg_temp.propose('{"drivetrain":{"rear_derailleur_condition":"attention"}}')
   @> '[{"intervention":"adjust_shifting","service":true,"needs_quote":true,"unit_price":null}]',
   'el cambio desajustado pide regular, sin inventar precio');
select is((select count(*) from public.job_sheet_asks_internal(
  '{"drivetrain":{"chain_wear_band":"below_50","shifting_condition":"ok"},"front_brake":{"symptom_keys":["none"]}}',null)
  where seen and reason is null),3::bigint,'las tres respuestas positivas quedan vistas y sin trabajo');
select is(pg_temp.propose('{"drivetrain":{"chain_wear_band":"below_50","shifting_condition":"ok"},
  "front_brake":{"symptom_keys":["none"]},"rear_brake":{"symptom_keys":["none"]}}','Revisar frenos y cambios'),
  '[]'::jsonb,'las respuestas positivas resuelven la revisión y no se cobran');
select is((select count(*) from public.job_sheet_asks_internal(
  '{"drivetrain":{"chain_wear_percent":"","cable_condition":"unknown"},"rear_brake":{"symptom_keys":[]}}',null)
  where seen),0::bigint,'la hoja vacía sigue sin contar');
select is((select count(*) from public.job_sheet_asks_internal(
  '{"drivetrain":{"chain_wear_band":"otra","shifting_condition":"sin_dato"}}',null)
   where seen),0::bigint,'una opción desconocida tampoco acredita revisión');
select is(pg_temp.propose('{"drivetrain":{"chain_wear_percent":0.75}}') #- '{0,answer}',
          pg_temp.propose('{"drivetrain":{"chain_wear_percent":75}}') #- '{0,answer}', 'el 0,75 histórico conserva su significado');
select ok(pg_temp.propose('{"drivetrain":{"chain_wear_percent":50,"cassette_condition":"worn"}}')
    @> '[{"required_part":{"key":"chain:chain"},"labor_required":true,"needs_quote":true,"unit_price":null},
         {"required_part":{"key":"sprockets:sprockets"},"labor_required":true,"needs_quote":true,"unit_price":null}]',
    'cadena desde 0,50 y piñones pendientes de repuesto más mano de obra');
select ok(pg_temp.propose('{"front_wheel":{"spoke_condition":"uneven","hub_bearing_condition":"play"},
  "rear_wheel":{"spoke_condition":"loose","hub_bearing_condition":"rough"}}')
  @> '[{"side":"front","intervention":"true_wheel"},{"side":"rear","intervention":"true_wheel"},
       {"side":"front","intervention":"adjust_hub"},{"side":"rear","intervention":"service_hub"}]',
  'dos ruedas, dos mazas y distintos servicios por lado');
select ok(pg_temp.propose('{"front_wheel":{"spoke_condition":"uneven","rim_condition":"cracked"}}')
  @> '[{"intervention":null,"needs_quote":true}]','una llanta trizada requiere criterio');
select ok(pg_temp.propose('{"drivetrain":{"cable_condition":"high_friction","chain_lubrication_status":"dry"}}')
  @> '[{"intervention":"stiff_shift_cable"},{"intervention":"clean_drivetrain"}]','piola dura y transmisión seca');
select is(jsonb_array_length(pg_temp.propose('{"drivetrain":{"cable_condition":"frayed","rear_derailleur_condition":"attention"}}')),
  1,'la regulación incluida en el cambio de piola no se vuelve a sumar');
with sample(sheet) as (values ('{"front_brake":{"symptom_keys":["noise"]},
    "rear_brake":{"symptom_keys":["rubbing"]},"drivetrain":{"rear_derailleur_condition":"attention"}}'::jsonb))
select ok(public.job_quote_shadow_score_internal(pg_temp.id(1), pg_temp.id(341), '', sheet,
          public.job_quote_proposal_internal(pg_temp.id(1),pg_temp.id(31),'',sheet),'[]')
          @> '{"proposed":3,"resolved":0,"extra":3}',
          'en sombra no se dan por resueltos dos frenos y un cambio sin líneas')
  from sample;

select pg_temp.job(41,31,'Diagnóstico completo');
select pg_temp.job(42,32,'Una cadena');
select pg_temp.job(43,33,'Revisar frenos');
select pg_temp.job(44,34,null);
select throws_ok($$select public.quick_review_to_quote_v1(pg_temp.jb(41))$$,'42501',null,'sin sesión no hay presupuesto');
select pg_temp.session(11);
select is(public.quick_review_to_quote_v1(pg_temp.jb(41))->>'status','off','apagado de partida');
create function pg_temp.mark(j integer, op text, seen jsonb, sheet jsonb) returns jsonb language sql as $$
  select public.save_mechanic_job_lines_v1('quick-review:' || op, b.job_id, null, null, '[]', null,
    jsonb_build_array(jsonb_build_object('id',b.id,'client_key',b.id,'bike_id',b.bike_id,
      'diagnosis_sheet_data',sheet,'expected',jsonb_build_object('diagnosis_sheet_data',seen))))
    from public.mechanic_job_bikes b where b.id = pg_temp.jb(j)
$$;
select throws_ok($$select pg_temp.mark(41,'off','{}','{"front_brake":{"symptom_keys":["none"]}}')$$,
 '42501',null,'el interruptor también protege el guardado rápido desde una pantalla que quedó abierta');
select ok(not exists(select from public.quick_review_quotes),'ni siquiera vincula');
set local role authenticated;
insert into public.quick_review_interventions (tenant_id,intervention,service_product_id)
select pg_temp.id(1),v.k,pg_temp.id(v.n) from (values ('adjust_brake',211),('clean_drivetrain',212),
  ('adjust_shifting',213),('frayed_shift_cable',214)) v(k,n);
select throws_ok($$insert into public.quick_review_interventions values(pg_temp.id(1),'true_wheel',pg_temp.id(201))$$,
  '23514',null,'no se vincula un repuesto como servicio');
select pg_temp.session(12);
select is((select count(*) from public.quick_review_interventions),0::bigint,'el otro taller no lee el mapa');
select throws_ok($$insert into public.quick_review_interventions values(pg_temp.id(2),'adjust_brake',pg_temp.id(211))$$,
  '23514',null,'un servicio ajeno no se puede elegir');
reset role;
insert into public.company_settings (tenant_id,key,value)
  values (pg_temp.id(1),'quick_review','on'),(pg_temp.id(2),'quick_review','on');
select is(public.quick_review_to_quote_v1(pg_temp.jb(41))->>'status','not_found','el vecino no ve la bici');
select pg_temp.session(11);
select is(public.quick_review_to_quote_v1(pg_temp.jb(42))->>'status','no_review','un pedido directo sigue su flujo normal');
select ok(public.quick_review_to_quote_v1(pg_temp.jb(44),p_preview=>true)
  @> jsonb_build_object('job_id',pg_temp.id(44),'bike_id',pg_temp.id(34),'bike_name','Oxford Bici 34',
    'diagnosis_sheet_data','{}'::jsonb,'progress',jsonb_build_object('total',3)), 'leer el ingreso sin cambiarlo');
select ok(pg_temp.mark(44,'partial','{}','{"front_brake":{"symptom_keys":["none"]}}')
  @> '{"job_bikes_updated":1}', 'guardar sólo un lado sin líneas');
select ok(pg_temp.mark(44,'partial','{}','{"front_brake":{"symptom_keys":["none"]}}')
  @> '{"replayed":true}', 'recuperar el recibo del mismo toque');
select throws_ok($$select pg_temp.mark(44,'stale','{}','{"rear_brake":{"symptom_keys":["noise"]}}')$$,
  'PT409',null,'la hoja que cambió en otra pantalla queda intacta');
select ok(public.quick_review_to_quote_v1(pg_temp.jb(44),p_preview=>true)
  @> '{"diagnosis_sheet_data":{"front_brake":{"symptom_keys":["none"]}},
        "progress":{"parts":[{"key":"brake","done":false,"missing_sides":["rear"]}]}}','retomar la misma hoja');

create function pg_temp.xc() returns jsonb language sql immutable as $$
  select '{"drivetrain":{"chain_lubrication_status":"dirty","rear_derailleur_condition":"attention",
              "chain_wear_percent":75,"cassette_condition":"worn"},
           "front_brake":{"symptom_keys":["none"]},"rear_brake":{"symptom_keys":["rubbing","noise"]},
           "front_wheel":{"rim_condition":"ok"},"rear_wheel":{"spoke_condition":"loose"}}'::jsonb
$$;
select pg_temp.sheet(41,pg_temp.xc());
set constraints quick_review_follow_sheet immediate;
select is(public.quick_review_to_quote_v1(pg_temp.jb(41),p_preview=>true)->>'status','preview','consulta sin vincular');
select is(pg_temp.lines(41),'[]'::jsonb,'anotar y consultar aún no escribe líneas');
select is(public.quick_review_to_quote_v1(pg_temp.jb(41))->>'status','draft','pasar al borrador');
select is(jsonb_array_length(pg_temp.lines(41)),3,'dos síntomas atrás dan un servicio, quedan por cotizar rueda y repuestos');
select ok(public.quick_review_to_quote_v1(pg_temp.jb(41),p_preview=>true)->'lines' ? 'brake:brakes:rear',
  'al volver se distinguen las líneas vinculadas de las manuales');
select is((select total_cost from public.mechanic_jobs where id = pg_temp.id(41)),13590::numeric,
  'el total toma los tres precios del catálogo');
select ok(pg_temp.lines(41) @> '[{"product_name":"Servicio A","unit_price":4123,"quantity":1,"location_key":"rear",
  "quick_review_origin":{"answer":{"seat":"rear_brake","values":{"symptom_keys":["rubbing","noise"]}}}},
  {"product_name":"Servicio C","unit_price":3789,"quick_review_origin":{"intervention":"adjust_shifting"}}]',
  'cada línea lleva servicio, precio y respuesta original');
create temp table first_pass as select pg_temp.lines(41) as lines;
select public.quick_review_to_quote_v1(pg_temp.jb(41));
select is(pg_temp.lines(41),(select lines from first_pass),'repetir conserva líneas e identidades');

select ok(public.quick_review_to_quote_v1(pg_temp.jb(41),array['chain:chain:none'])
  @> '{"removed":["chain:chain:none"]}', 'también se puede apartar lo que falta cotizar');
select ok(public.quick_review_to_quote_v1(pg_temp.jb(41),p_restore=>array['chain:chain:none'])->'removed'
  = '[]'::jsonb,'restaurar la cadena la deja por cotizar');
select public.quick_review_to_quote_v1(pg_temp.jb(41),array['brake:brakes:rear']);
select pg_temp.sheet(41,jsonb_set(pg_temp.xc(),'{rear_brake,symptom_keys}','["low_power"]'));
select public.quick_review_to_quote_v1(pg_temp.jb(41));
select is(jsonb_array_length(pg_temp.lines(41)),2,'no reaparece lo quitado aunque cambie el motivo');
select public.quick_review_to_quote_v1(pg_temp.jb(41),p_restore=>array['brake:brakes:rear']);
select public.quick_review_to_quote_v1(pg_temp.jb(41),p_restore=>array['brake:brakes:rear']);
select is(jsonb_array_length(pg_temp.lines(41)),3,'restaurar dos veces repone sólo una');
update public.products set price = 4311 where id = pg_temp.id(211);
select pg_temp.sheet(41,jsonb_set(pg_temp.xc(),'{drivetrain,cable_condition}','"frayed"'));
select ok(pg_temp.lines(41) @> '[{"unit_price":4311},{"unit_price":8234,"quick_review_origin":{"intervention":"frayed_shift_cable"}}]'
    and jsonb_array_length(pg_temp.lines(41)) = 3,'la hoja actualiza precios y sustituye la regulación por el servicio que la incluye');
select pg_temp.sheet(41,'{"front_brake":{"symptom_keys":["noise"]},"rear_brake":{"symptom_keys":["low_power"]}}');
select is(jsonb_array_length(pg_temp.lines(41)),2,'ahora solamente un servicio por lado');
delete from public.mechanic_job_items where job_id = pg_temp.id(41) and location_key = 'front';
select public.quick_review_to_quote_v1(pg_temp.jb(41));
select is(jsonb_array_length(pg_temp.lines(41)),1,'la baja en el formulario también se respeta');
select public.quick_review_to_quote_v1(pg_temp.jb(41),p_restore=>array['brake:brakes:front']);
select is(jsonb_array_length(pg_temp.lines(41)),2,'se puede deshacer la baja del formulario');

-- La hoja y las líneas del formulario viajan juntas. El recibo se relee
-- antes de terminar la transacción, sin forzar el disparador desde la prueba.
set constraints quick_review_follow_sheet deferred;
create temp table saved as
select public.save_mechanic_job_lines_v1('rapid-41', pg_temp.id(41),
  (select jsonb_agg(jsonb_build_object('id',i.id,'updated_at',i.updated_at))
     from public.mechanic_job_items i where i.job_id = pg_temp.id(41)),
  (select jsonb_agg(jsonb_build_object(
     'client_key',i.id,'id',i.id,'job_bike_id',i.job_bike_id,'product_id',i.product_id,
     'service_product_id',i.service_product_id,'product_name',i.product_name,'product_sku',i.product_sku,
     'quantity',i.quantity,'unit_price',i.unit_price,'item_type',i.item_type,'location_key',i.location_key,
     'creates_lifecycle',i.creates_lifecycle,'service_configuration_data',i.service_configuration_data))
     from public.mechanic_job_items i where i.job_id = pg_temp.id(41)),
  '[]', null,
  (select jsonb_agg(jsonb_build_object('id',b.id,'bike_id',b.bike_id,'client_key',b.id,
      'diagnosis_sheet_data',b.diagnosis_sheet_data #- '{front_brake}',
      'expected',jsonb_build_object('diagnosis_sheet_data',b.diagnosis_sheet_data)))
     from public.mechanic_job_bikes b where b.job_id = pg_temp.id(41))
) as receipt;
select is((select jsonb_array_length(receipt->'lines') from saved),1,'el recibo ya refleja la baja que pidió la hoja');
select is((select receipt->>'quick_review_synced' from saved),'true','un recibo pendiente avisa que hay que releer las líneas');
select is((select total_cost from public.mechanic_jobs where id = pg_temp.id(41)),4311::numeric,
  'el subtotal se ajustó al guardar el formulario');
set constraints quick_review_follow_sheet immediate;

-- El envío se reconoce por la versión, incluso sin captura en sombra.
insert into public.company_settings (tenant_id,key,value) values (pg_temp.id(1),'quote_shadow','off');
select ok((public.mechanic_job_record_quote_version_internal(pg_temp.id(1),pg_temp.id(41),null,null,pg_temp.id(11),now())).version = 1,'primer envío');
create temp table sent as select pg_temp.lines(41) as lines;
select pg_temp.sheet(41,'{"drivetrain":{"chain_lubrication_status":"dry"}}');
select ok(public.quick_review_to_quote_v1(pg_temp.jb(41),array['brake:brakes:rear'])
   @> '{"status":"sent","items":[{"intervention":"clean_drivetrain","unit_price":5678}]}','ya enviado sólo propone');
select is(pg_temp.lines(41),(select lines from sent),'ni la hoja ni pasar ni quitar modifican el enviado');

-- Antes de las versiones se registraba el envío en la ficha.
set local session_replication_role = replica;
update public.mechanic_jobs set diagnostic_sent_at = now() where id = pg_temp.id(42);
set local session_replication_role = origin;
select is(public.quick_review_to_quote_v1(pg_temp.jb(42))->>'status','sent',
  'un envío antiguo, sin versiones, también cierra la escritura');

select pg_temp.line(503,43,211,'front');
select pg_temp.sheet(43,'{"front_brake":{"symptom_keys":["rubbing"]},"rear_brake":{"symptom_keys":["noise"]}}');
select is(public.quick_review_to_quote_v1(pg_temp.jb(43),p_preview=>true)->'covered','["brake:brakes:front"]'::jsonb,
  'antes de pasar se ve qué servicio ya está en el presupuesto');
select public.quick_review_to_quote_v1(pg_temp.jb(43));
select is(jsonb_array_length(pg_temp.lines(43)),2,'la línea manual cubre sólo su lado');
update public.mechanic_job_items set notes = 'Acordado con cliente' where job_id = pg_temp.id(43) and location_key = 'rear';
select ok(p->'covered' @> '["brake:brakes:front","brake:brakes:rear"]' and p->'lines' = '{}','una línea cambiada a mano sigue en el presupuesto, ya sin la revisión')
  from public.quick_review_to_quote_v1(pg_temp.jb(43),p_preview=>true) p;
select pg_temp.sheet(43,'{}');
select is(jsonb_array_length(pg_temp.lines(43)),2,'no se borran líneas manuales ni editadas');
select pg_temp.sheet(44,'{"drivetrain":{"chain_lubrication_status":"dirty"}}');
select public.quick_review_to_quote_v1(pg_temp.jb(44));
select pg_temp.sheet(44,'{}');
select is(pg_temp.lines(44),'[]'::jsonb,'al deshacer la última marca se retira su servicio');
update public.products set is_active = false where id = pg_temp.id(212);
select pg_temp.sheet(44,'{"drivetrain":{"chain_lubrication_status":"dry"}}');
select is(pg_temp.lines(44),'[]'::jsonb,'un servicio desactivado vuelve a por cotizar');
-- Un repuesto agregado en el trabajo deja de estar por cotizar y un pack trae
-- sus servicios: ninguno de los dos se suma de nuevo.
select pg_temp.job(45,36,null);
select pg_temp.sheet(45,'{"drivetrain":{"chain_wear_percent":75},"rear_brake":{"symptom_keys":["rubbing"]}}');
select is(public.quick_review_to_quote_v1(pg_temp.jb(45),p_preview=>true)->'covered','[]'::jsonb,'sin líneas todo está pendiente');
select pg_temp.line(504,45,201);
select is(public.quick_review_to_quote_v1(pg_temp.jb(45),p_preview=>true)->'covered','["chain:chain:none"]'::jsonb,
  'la cadena puesta a mano ya no queda por cotizar');
select pg_temp.line(505,45,215);
select is(public.quick_review_to_quote_v1(pg_temp.jb(45))->'covered' @> '["brake:brakes:rear","chain:chain:none"]',true,
  'la mantención completa trae la regulación');
select is(jsonb_array_length(pg_temp.lines(45)),2,'con el pack no se suma un servicio suelto');
delete from public.mechanic_job_items where id = pg_temp.id(505);
select is(public.quick_review_to_quote_v1(pg_temp.jb(45))->'covered','["chain:chain:none"]'::jsonb,'sin el pack vuelve a hacer falta');
select is(jsonb_array_length(pg_temp.lines(45)),2,'y su servicio entra una sola vez');
-- Dos bicis del mismo trabajo pueden pedir el mismo servicio.
insert into public.mechanic_job_bikes (id,tenant_id,job_id,bike_id,order_index,work_requested,diagnosis_sheet_data)
values (pg_temp.id(399),pg_temp.id(1),pg_temp.id(43),pg_temp.id(35),2,'Revisar frenos',
  '{"front_brake":{"symptom_keys":["noise"]},"rear_brake":{"symptom_keys":["none"]}}');
select public.quick_review_to_quote_v1(pg_temp.id(399));
select is((select count(*) from public.mechanic_job_items where job_bike_id = pg_temp.id(399)),1::bigint,
  'un servicio en la otra bici no resuelve ésta');

-- El repuesto elegido en la revisión (20261223080000).
insert into public.bikes (id,tenant_id,customer_id,brand,model,wheel_size) values (pg_temp.id(37),pg_temp.id(1),pg_temp.id(21),'Oxford','Bici 37','29');
insert into public.products (id,tenant_id,name,sku,price,cost,is_service,product_type,is_active,category_id,inventory_qty,spec_template_id)
select pg_temp.id(v.n),pg_temp.id(v.shop),v.name,'SOM-' || v.n,v.price,0,false,'product',true,case when v.shop = 1 then pg_temp.id(101) end,v.stock,
       (select t.id from public.spec_templates t where t.technical_family = 'chain' and t.is_active and t.tenant_id is null order by t.key limit 1)
  from (values (221,1,'Cadena  plateada',9100,3),(222,1,'Cadena dorada',12000,9),(223,1,'Cadena negra',8000,0),(224,2,'Cadena vecina',7000,5)) v(n,shop,name,price,stock);
create function pg_temp.speeds(product integer, option text) returns void language sql as $$
  with fact as (
    insert into public.spec_facts (tenant_id,subject_type,subject_id,spec_definition_id,source)
    select pg_temp.id(1),'product',pg_temp.id(product),d.id,'research' from public.spec_definitions d where d.key = 'chain_speeds' and d.tenant_id is null
    returning id,spec_definition_id)
  insert into public.spec_fact_values (fact_id,value_id,position)
  select fact.id,v.id,0 from fact join public.spec_definition_values v on v.spec_definition_id = fact.spec_definition_id and v.label = option
$$;
select pg_temp.speeds(221,'6'), pg_temp.speeds(222,'9');
select pg_temp.job(46,37,'Diagnóstico completo');
select pg_temp.sheet(46,'{"drivetrain":{"chain_wear_percent":75}}');
create function pg_temp.pick(product integer) returns jsonb language sql as $$
  select public.quick_review_to_quote_v1(pg_temp.jb(46),p_choose=>jsonb_build_object('chain:chain:none',case when product is not null then pg_temp.id(product) end))
$$;
create function pg_temp.offers() returns text language sql as $$
  select concat_ws(' | ',o->>'drivetrain',o->>'ask',(select string_agg((x->>'name') || case when (x->>'offer')::boolean then ' *' else '' end,', ' order by n) from jsonb_array_elements(o->'options') with ordinality y(x,n)))
    from public.job_part_options_v1('chain:chain','cadena',pg_temp.id(37),'none',1,pg_temp.id(46)) o
$$;
select is(public.quick_review_to_quote_v1(pg_temp.jb(46),p_preview=>true)->'chooses','false'::jsonb,'apagado, la revisión no ofrece elegir');
insert into public.company_settings (tenant_id,key,value) values (pg_temp.id(1),'fit_families','chain, tube');
select is(public.quick_review_to_quote_v1(pg_temp.jb(46),p_preview=>true)->'chooses','true'::jsonb,'encendido, sí');
select is(pg_temp.offers(),'drivetrain | Cadena 8 velocidades, Cadena plateada, Cadena dorada, Cadena negra','sin la transmisión no recomienda ninguna: van las que hay, por uso y precio, y la pregunta');
select throws_ok($$select public.say_bike_drivetrain_v1('t0',pg_temp.id(37),pg_temp.id(46),'muchas')$$,'22023',null,'lo que no es una transmisión no se guarda');
select ok(public.say_bike_drivetrain_v1('t1',pg_temp.id(37),pg_temp.id(46),'3x7') is not null,'la dice quien tiene la bici al frente');
select is((select technical_profile#>>'{values,drivetrainConfig}' || ' ' || (technical_profile#>>'{values,drivetrainSpeeds}') || ' ' || (technical_profile#>>'{confirmed,drivetrainConfig}')
             from public.bike_profiles where bike_id = pg_temp.id(37)),'3x7 21 true','queda en la ficha de la bici, confirmada');
select ok(public.say_bike_drivetrain_v1('t1',pg_temp.id(37),pg_temp.id(46),'3x7') @> '{"replayed":true}','repetir el toque no escribe otra vez');
select is(pg_temp.offers(),'3x7 | Cadena plateada *, Cadena 8 velocidades, Cadena dorada, Cadena negra','con siete piñones, primero la que calza; la de nueve no se esconde');
select is(pg_temp.pick(221)->>'status','draft','elegirla arma el presupuesto');
select ok(pg_temp.lines(46) @> jsonb_build_array(jsonb_build_object('product_id',pg_temp.id(221),'service_product_id',null,'product_name','Cadena plateada','unit_price',9100,'quantity',1,
    'item_type','product','location_key','none','system_key','drivetrain','component_slot_key','chain','intervention_type','replacement','creates_lifecycle',true))
    and jsonb_array_length(pg_temp.lines(46)) = 1,'como la habría puesto el formulario');
select is((pg_temp.lines(46)#>'{0,quick_review_origin,picked}') - array['answer','shown'],jsonb_build_object('place',1,'of',4,'first',pg_temp.id(221)),'queda anotado en qué lugar iba');
create temp table picked as select pg_temp.lines(46) as lines;
select public.quick_review_to_quote_v1(pg_temp.jb(46));
select is(pg_temp.lines(46),(select lines from picked),'volver a pasar no la toca');
select pg_temp.sheet(46,'{"drivetrain":{"chain_wear_percent":75,"rear_derailleur_condition":"attention"}}');
select is((select string_agg(product_name,', ' order by product_name) from public.mechanic_job_items where job_id = pg_temp.id(46)),'Cadena plateada, Servicio C','y otra marca en la hoja no la saca');
select is((select total_cost from public.mechanic_jobs where id = pg_temp.id(46)),12889::numeric,'suma con su precio');
select ok(public.quick_review_to_quote_v1(pg_temp.jb(46),p_preview=>true)->'items' @> jsonb_build_array(jsonb_build_object('slot','chain:chain:none','product_id',pg_temp.id(221),
    'product_name','Cadena plateada','unit_price',9100,'stock',3,'needs_quote',false)),'la propuesta la muestra con su stock');
select pg_temp.pick(222);
select is((select string_agg(product_name,', ' order by product_name) from public.mechanic_job_items where job_id = pg_temp.id(46)),'Cadena dorada, Servicio C','elegir otra la reemplaza');
select is((select count(*) from public.mechanic_job_declined_items where job_id = pg_temp.id(46) and dismissed_at is null and restored_at is null),0::bigint,'y la anterior no queda como pendiente del cliente');
select ok(pg_temp.pick(null)->'items' @> '[{"slot":"chain:chain:none","needs_quote":true,"unit_price":null}]','soltarla la deja por cotizar');
select is((select count(*) from public.mechanic_job_items where job_id = pg_temp.id(46)),1::bigint,'sin su línea');
select pg_temp.pick(221);
select public.quick_review_to_quote_v1(pg_temp.jb(46),array['chain:chain:none']);
select is((select count(*) from public.mechanic_job_items where job_id = pg_temp.id(46)),1::bigint,'quitarla la saca');
select public.quick_review_to_quote_v1(pg_temp.jb(46),p_restore=>array['chain:chain:none']);
select is((select string_agg(product_name,', ' order by product_name) from public.mechanic_job_items where job_id = pg_temp.id(46)),'Cadena plateada, Servicio C','volver a ponerla trae la misma');
select throws_ok($$select pg_temp.pick(211)$$,'22023',null,'un servicio no es un repuesto');
select throws_ok($$select pg_temp.pick(224)$$,'22023',null,'el de otro taller tampoco');
select throws_ok($$select public.quick_review_to_quote_v1(pg_temp.jb(46),p_choose=>jsonb_build_object('rotor:brakes:front',pg_temp.id(221)))$$,'22023',null,'ni para algo que la hoja no pide');
select pg_temp.sheet(46,'{"drivetrain":{"chain_wear_band":"below_50","rear_derailleur_condition":"attention"}}');
select is((select string_agg(product_name,', ' order by product_name) from public.mechanic_job_items where job_id = pg_temp.id(46)),'Servicio C','si la cadena estaba bien, sale');
-- Entre dos que sirven, primero la hecha para esos piñones (20261223150000).
insert into public.products (id,tenant_id,name,sku,price,cost,is_service,product_type,is_active,category_id,inventory_qty,spec_template_id)
select pg_temp.id(225),tenant_id,'Cadena de ocho','SOM-225',15000,0,false,product_type,true,category_id,2,spec_template_id from public.products where id = pg_temp.id(221);
select pg_temp.speeds(225,'8');
select is(split_part(pg_temp.offers(),', ',1),'3x7 | Cadena plateada *','con siete piñones sigue primero la de siempre');
select public.say_bike_drivetrain_v1('t2',pg_temp.id(37),pg_temp.id(46),'3x8');
select is(split_part(pg_temp.offers(),', ',1),'3x8 | Cadena de ocho *','con ocho, la de ocho');
update public.products set inventory_qty = 0 where id = pg_temp.id(225);
select is(split_part(pg_temp.offers(),', ',1),'3x8 | Cadena plateada *','y si no está en la bodega, la otra que sirve');
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'quick_review';
update public.mechanic_job_bikes set diagnosis_sheet_data = '{}' where id = pg_temp.id(399);
select is((select count(*) from public.mechanic_job_items where job_bike_id = pg_temp.id(399)),1::bigint,
  'apagar también detiene el seguimiento de una bici ya vinculada');
select ok(not exists(select from public.job_quote_capture_failures where tenant_id = pg_temp.id(1)),
  'ningún fallo oculto de la captura anterior');
select ok(not has_function_privilege('anon','public.quick_review_to_quote_v1(uuid,text[],text[],boolean,jsonb,text)','execute')
  and not has_function_privilege('authenticated','public.quick_review_quote_internal(uuid,uuid,boolean,text[],text[],jsonb,text)','execute')
  and not has_function_privilege('anon','public.job_part_options_v1(text,text,uuid,text,numeric,uuid)','execute')
  and not has_function_privilege('anon','public.say_bike_drivetrain_v1(text,uuid,uuid,text)','execute')
  and not has_table_privilege('authenticated','public.quick_review_quotes','update'),'la vinculación es privada');
select * from finish();
rollback;
