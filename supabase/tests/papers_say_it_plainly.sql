begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Los papeles del cliente (20261217230000): el repuesto por lo que es, nada de lo que el taller
-- escribió para sí mismo, cómo está cada cosa y lo que quedó para más adelante. Sintético.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('7a9e0000-0000-4000-8000-000000000001', 'Papeles A', 'papeles-a@example.invalid', 'America/Santiago', true),
  ('7a9e0000-0000-4000-8000-000000000002', 'Papeles B', 'papeles-b@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('7a9e0000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'papeles-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array['91', '92', '93']) n;
delete from public.user_profiles where user_id::text like '7a9e0000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('7a9e0000-0000-4000-8000-000000000091', '7a9e0000-0000-4000-8000-000000000001', 'admin', '{}', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable strict as $$
  select format('7a9e0000-0000-4000-8001-%s', lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.a() returns uuid language sql immutable as $$ select '7a9e0000-0000-4000-8000-000000000001'::uuid $$;

insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select pg_temp.a(), v.code, v.code, v.phase, v.n, false, true
  from (values ('PENDIENTE', 'todo', 1), ('ESPERANDO_APROBACION', 'in_progress', 12), ('EN_CURSO', 'in_progress', 13), ('ENTREGADO', 'complete', 20)) v(code, phase, n)
on conflict (tenant_id, code) do nothing;
insert into public.customers (id, tenant_id, name, phone, is_active, auth_user_id) values
  (pg_temp.id(11), pg_temp.a(), 'Dora Pérez', '+56 9 3000 0001', true, '7a9e0000-0000-4000-8000-000000000092'),
  (pg_temp.id(12), pg_temp.a(), 'Elena Rojas', '+56 9 3000 0002', true, '7a9e0000-0000-4000-8000-000000000093');
insert into public.bikes (id, tenant_id, customer_id, brand, model, notes, purchase_price) values
  (pg_temp.id(21), pg_temp.a(), pg_temp.id(11), 'Generica', 'Rutera', 'pedales flojos', 99000),
  (pg_temp.id(22), pg_temp.a(), pg_temp.id(12), 'Marca', 'Modelo', null, null);

insert into public.product_brands (id, tenant_id, name) values
  (pg_temp.id(31), pg_temp.a(), 'Marcauno'), (pg_temp.id(32), pg_temp.a(), 'Genérico');
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, brand_id, merged_into_product_id)
select pg_temp.id(v.n), pg_temp.a(), v.name, 'PAPEL-' || v.n, 1000, 0, false, 'product', true, pg_temp.id(v.brand), pg_temp.id(v.into_n)
  from (values (41, 'CAMARA MARCAUNO 29X1.75/2.40 A/V 48MM', 31, null::integer), (42, 'EJE SOLO DELANTERO (min.10pcs) ECONOM.', 32, null),
               (43, 'CAMARA 29 REPETIDA', null, 41), (44, 'CANASTILLO MARCAUNO BC-110 COLORES', 31, null), (45, 'CADENA 1V', 31, null),
               (46, 'CADENA 1/2 X 3/32 116 E 6 VEL ARCHIVADA', 31, null)) v(n, name, brand, into_n)
 order by v.into_n nulls first;
insert into public.stock_needs (tenant_id, need_key, label, family, rhythm) values
  (pg_temp.a(), 'camara:29:auto', 'Cámara 29, válvula auto', 'Cámaras', 'always'),
  (pg_temp.a(), 'eje:delantero', 'Eje delantero perforado', 'Ejes', 'always'),
  (pg_temp.a(), 'cadena:1', 'Cadena de 1 v', 'Cadenas', 'always');
insert into public.stock_need_products (tenant_id, product_id, need_key) values
  (pg_temp.a(), pg_temp.id(41), 'camara:29:auto'), (pg_temp.a(), pg_temp.id(42), 'eje:delantero'), (pg_temp.a(), pg_temp.id(45), 'cadena:1');

-- Cómo se llama
create function pg_temp.called(p_type text, p_product integer, p_text text, p_short text) returns text language sql as $$
  select concat_ws(' · ', one.name, one.brand) from public.job_line_paper_name_internal(pg_temp.a(), p_type, pg_temp.id(p_product), p_text, p_short) one $$;
select is(pg_temp.called('product', 41, 'CAMARA MARCAUNO 29X1.75/2.40 A/V 48MM', 'Cámara'), 'Cámara 29, válvula auto · Marcauno', 'el repuesto, por lo que es y su medida; la marca, aparte');
select is(pg_temp.called('product', 43, 'CAMARA 29 REPETIDA', 'Cámara'), 'Cámara 29, válvula auto · Marcauno', 'la ficha que se unió a otra se llama como la que quedó');
select is(pg_temp.called('product', 42, 'EJE SOLO DELANTERO (min.10pcs) ECONOM.', 'Eje'), 'Eje delantero perforado', '«Genérico» no es una marca');
select is(pg_temp.called('product', 45, 'CADENA 1V', 'Cadena'), 'Cadena de 1 velocidad · Marcauno', 'sin abreviar, y en singular');
select is(pg_temp.called('product', 44, 'CANASTILLO MARCAUNO BC-110 COLORES', 'Canastillo marcauno bc-110 -'), 'Canastillo Marcauno bc-110', 'la marca que ya va en el nombre no se repite, y se escribe como es');
select is(pg_temp.called('product', null, 'CADENA 1/2 X 3/32 116 E 6 VEL EN CAJA C/U', 'Cadena 1/2 x 3/32'), 'Cadena de 6 a 8 velocidades', 'una línea que perdió su ficha se lee por el texto');
select is(pg_temp.called('product', 46, 'CADENA 1/2 X 3/32 116 E 6 VEL ARCHIVADA', 'Cadena 1/2 x 3/32'), 'Cadena de 6 a 8 velocidades · Marcauno', 'y una ficha que no se compra por necesidad, también');
select is(pg_temp.called('product', null, 'ADAPTADOR DISCO DE FRENO 160MM/180MM', 'Adaptador disco de freno'), 'Adaptador disco de freno', 'si los dos parten por la misma palabra: un adaptador no es un disco');
select is(pg_temp.called('service', null, 'Centrado de rueda (c/u)', 'Centrado de rueda'), 'Centrado de rueda', 'un servicio, como en el mensaje');
select is(pg_temp.called('adhoc', null, 'cámara 29 marcadós', 'cámara 29 marcadós'), 'Cámara 29 marcadós', 'lo escrito a mano no se adivina: sólo parte con mayúscula');
select is((select count(*)::integer from public.job_line_paper_name_internal('7a9e0000-0000-4000-8000-000000000002', 'product', pg_temp.id(41), 'x', 'Cámara') one where one.brand is not null), 0, 'la ficha de otro taller no se lee');

-- Un presupuesto enviado, del que se sacaron dos cosas, con notas del taller
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind, quotation_status, quotation_valid_until, status, status_id,
  client_request, diagnosis, work_performed, notes, total_cost)
select pg_temp.id(v.n), pg_temp.a(), 'PG-PAPEL-' || v.n, pg_temp.id(v.customer), pg_temp.id(v.bike), 'quotation', 'quotation', 'bike', 'pending', now() + interval '10 days', v.status,
       (select s.id from public.job_statuses s where s.tenant_id = pg_temp.a() and s.code = v.status), 'OJO CON EL PRECIO', 'nota interna del diagnóstico', 'recado del mecánico', 'nota', 0
  from (values (51, 11, 21, 'ESPERANDO_APROBACION'), (52, 11, 21, 'PENDIENTE'), (53, 12, 22, 'EN_CURSO')) v(n, customer, bike, status);
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index, work_requested, work_performed, diagnosis_sheet_data)
select pg_temp.id(60 + v.n), pg_temp.a(), pg_temp.id(50 + v.n), pg_temp.id(v.bike), 0, 'otra nota', 'y otra',
       '{"front_brake": {"symptom_keys": ["low_power"]}, "rear_brake": {"symptom_keys": ["low_power"]}}'
  from (values (1, 21), (2, 21), (3, 22)) v(n, bike) on conflict do nothing;
update public.mechanic_job_bikes set work_requested = 'otra nota', work_performed = 'y otra',
       diagnosis_sheet_data = '{"front_brake": {"symptom_keys": ["low_power"]}, "rear_brake": {"symptom_keys": ["low_power"]}}'
 where tenant_id = pg_temp.a();
create function pg_temp.line(p_n integer, p_job integer, p_type text, p_name text, p_product integer, p_q numeric, p_price numeric, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at, updated_at)
  values (pg_temp.id(p_n), pg_temp.a(), pg_temp.id(p_job), (select jb.id from public.mechanic_job_bikes jb where jb.job_id = pg_temp.id(p_job) limit 1), pg_temp.id(p_product), p_name, p_type, p_q, p_price, p_q * p_price, p_side,
          now() - interval '5 hours' + make_interval(secs => p_n), now() - interval '5 hours') $$;
select pg_temp.line(101, 51, 'product', 'CAMARA MARCAUNO 29X1.75/2.40 A/V 48MM', 41, 1, 7000);
select pg_temp.line(102, 51, 'service', 'Mantención de freno', null, 2, 9000);
select pg_temp.line(103, 51, 'adhoc', 'RAYOS', null, 5, 500);
select pg_temp.line(104, 51, 'adhoc', 'CADENA 8V', null, 1, 15000);
select pg_temp.line(105, 51, 'service', 'Mantención de motor', null, 1, 8000);
select pg_temp.line(106, 51, 'product', 'EJE SOLO DELANTERO (min.10pcs) ECONOM.', 42, 1, 1500);
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at, sends, source)
values (pg_temp.a(), pg_temp.id(51), 1, 52000, '{}', 'papel', now() - interval '3 hours', now() - interval '3 hours', 1, 'envio');
delete from public.mechanic_job_items where id in (pg_temp.id(104), pg_temp.id(105));

create temporary table papel on commit drop as select public.job_quote_document_projection_internal(pg_temp.id(51), pg_temp.a()) as q;
select is((select string_agg(concat_ws('|', l.value->>'name', l.value->>'detail', l.value->>'each_one', l.value->>'total'), E'\n' order by l.value->>'name') from papel, jsonb_array_elements(q->'lines') l),
  E'Cámara 29, válvula auto|Marcauno|7000.00\nEje delantero perforado|1500.00\nMantención de freno|Adelante y atrás|18000.00\nRayos|5 × $500|2500.00', 'el presupuesto dice cada cosa como se conversa');
select is((select q #>> '{lines,0,name}' from papel), 'Mantención de freno', 'lo de seguridad va primero');
select is((select concat_ws('|', q #>> '{lines,0,reason}', q #>> '{lines,0,safety}') from papel), 'Frena poco|true', 'con cómo está y que no conviene dejarlo');
select ok((select not (q ? 'client_request') and not (q ? 'diagnosis') and q::text !~ 'OJO CON|nota interna|recado|otra nota' from papel), 'ninguna nota del taller');
select is((select string_agg(l.value->>'name' || ' ' || (l.value->>'amount'), ', ' order by l.value->>'name') from papel, jsonb_array_elements(q->'later') l), 'Cadena 8v 15000, Mantención de motor 8000', 'y lo que quedó para más adelante');
select is((select (q->>'total')::numeric from papel), public.workshop_notice_quote_total_internal((select j from public.mechanic_jobs j where j.id = pg_temp.id(51))), 'el total es el de siempre');

-- Lo que ya se envió con los nombres de antes no se ve cambiado por los de ahora
create temporary table enviado on commit drop as
  select q, jsonb_build_object('total', q->'total', 'discount', 0, 'lines', (
           select jsonb_agg(jsonb_build_object('name', i.product_name, 'quantity', i.quantity, 'unit_price', i.unit_price, 'total', i.total_price) order by i.created_at, i.id)
             from public.mechanic_job_items i where i.job_id = pg_temp.id(51))) as antes from papel;
select is((select public.mechanic_job_quote_content_hash_internal(antes) from enviado), (select public.mechanic_job_quote_content_hash_internal(q) from enviado), 'el mismo presupuesto, aunque el papel lo diga con otras palabras y en otro orden');
select is(public.mechanic_job_quote_content_hash_internal(public.job_quote_compare_internal(pg_temp.a(), pg_temp.id(51))),
  (select public.mechanic_job_quote_content_hash_internal(q) from enviado), 'y la comparación liviana, la que se pregunta por todos a la vez, da lo mismo');
select is((select public.mechanic_job_quote_diff_internal(antes, q)->'lines' from enviado), '[]'::jsonb, 'sin diferencias');
select is((select string_agg(concat_ws(' ', l->>'kind', l->>'name', l->>'amount'), ', ') from enviado, jsonb_array_elements(public.mechanic_job_quote_diff_internal(jsonb_set(antes, '{lines}', (antes->'lines') - 0), q)->'lines') l),
  'added Cámara 29, válvula auto 7000', 'y una línea de verdad nueva se dice con el nombre del papel');
select isnt((select public.mechanic_job_quote_content_hash_internal(q) from enviado),
  (select public.mechanic_job_quote_content_hash_internal(jsonb_set(q, '{lines,0,total}', '1')) from enviado), 'un precio distinto sí es un cambio');

-- Lo que nadie le ofreció no va en el papel
select pg_temp.line(111, 53, 'adhoc', 'CADENA 8V', null, 1, 15000), pg_temp.line(112, 53, 'service', 'Mantención de freno', null, 1, 9000);
delete from public.mechanic_job_items where id = pg_temp.id(111);
select is((select count(*)::integer from public.bike_pending_work_internal(pg_temp.a(), array[pg_temp.id(22)], pg_temp.id(53)) w where w.same_job and w.basis = 'job'), 1, 'salió de un trabajo sin haberse enviado');
select is(public.job_paper_later_internal(pg_temp.a(), pg_temp.id(53)), '[]'::jsonb, 'eso se dice en el mesón, no en el papel');

-- El comprobante
insert into public.mechanic_job_delivery_events (id, tenant_id, job_id, event_kind, occurred_at, recorded_at, actor_id, source, operation_key, starts_warranty_window, warranty_started_at, warranty_days_snapshot, warranty_expires_at)
select pg_temp.id(71), pg_temp.a(), pg_temp.id(51), 'delivered', now(), now(), '7a9e0000-0000-4000-8000-000000000091', 'status_transition', 'papel-51', true, now(), 14, now() + interval '14 days';
-- En su propia sentencia: la misma no ve lo que escribe la función.
select public.create_job_delivery_document_internal(pg_temp.id(71));
create temporary table entrega on commit drop as
  select document.id, document.snapshot, public.job_delivery_document_projection_internal(document.id) as p
    from public.mechanic_job_delivery_documents document where document.job_id = pg_temp.id(51);
select is((select string_agg(concat_ws('|', l->>'kind', l->>'name', l->>'detail', l->>'quantity'), E'\n' order by l->>'name') from entrega, jsonb_array_elements(p #> '{snapshot,lines}') l),
  E'part|Cámara 29, válvula auto|Marcauno|1\npart|Eje delantero perforado|1\nservice|Mantención de freno|Adelante y atrás|1\nother|Rayos|5.00', 'lo hecho y lo instalado, sin «× 2» en los dos frenos');
select is((select string_agg(l->>'name', ', ' order by l->>'name') from entrega, jsonb_array_elements(p #> '{snapshot,later}') l), 'Cadena 8v, Mantención de motor', 'lo que quedó para más adelante');
select ok((select p::text !~ 'OJO CON|nota interna|recado|otra nota|min\.10pcs|catalog_name' from entrega), 'sin notas ni el texto de la caja');
select is((select concat_ws('|', p #>> '{snapshot,bikes,0,brand}', p #>> '{snapshot,bikes,0,model}') from entrega), 'Rutera', 'la bicicleta, con el nombre de los mensajes');
select ok((select snapshot->>'client_request' = 'OJO CON EL PRECIO' and snapshot::text ~ 'min\.10pcs' from entrega), 'el registro del taller lo conserva todo');

-- Los correos
delete from public.workshop_customer_notices where job_id = pg_temp.id(51);
insert into public.workshop_customer_notices (id, tenant_id, job_id, kind, channel, state, recipient, source_id, source_at, available_at, expires_at)
select pg_temp.id(80 + v.n), pg_temp.a(), pg_temp.id(51), v.kind, 'email', 'skipped', 'dora@example.invalid', pg_temp.id(80 + v.n), now(), now(), now() + interval '1 day'
  from (values (1, 'received'), (2, 'quote_ready'), (3, 'delivered')) v(n, kind);
create temporary table correo on commit drop as
  select n.kind, public.workshop_notice_email_payload_internal(n.id) as p from public.workshop_customer_notices n where n.job_id = pg_temp.id(51) and n.channel = 'email';
select is((select string_agg(kind || ': ' || coalesce(p #>> '{job,work}', '-'), E'\n' order by kind) from correo where kind in ('received', 'quote_ready')),
  E'quote_ready: Mantención de freno · Cámara 29, válvula auto · Rayos · Eje delantero perforado\nreceived: -', 'el correo dice qué se le hace; al recibirla, todavía no');
select is((select p #>> '{delivery,workPerformed}' from correo where kind = 'delivered'), 'Cámara 29, válvula auto · Mantención de freno · Rayos · Eje delantero perforado', 'y al entregarla, lo que dice el comprobante');
select ok((select bool_and(p::text !~ 'OJO CON|nota interna|recado|otra nota') from correo), 'ninguno lleva las notas del taller');

-- «Mi cuenta»
select pg_temp.line(107, 51, 'adhoc', 'RAYOS', null, 1, 500);
select set_config('request.jwt.claims', '{"sub":"7a9e0000-0000-4000-8000-000000000092","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '7a9e0000-0000-4000-8000-000000000092', true);
set local role authenticated;
create temporary table mia on commit drop as select public.list_my_workshop_jobs_v1(pg_temp.a()) as j;
select is((select string_agg(one->>'job_number', ',' order by one->>'job_number') from mia, jsonb_array_elements(j) one), 'PG-PAPEL-51,PG-PAPEL-52', 'cada cliente ve lo suyo');
select ok((select j::text !~ 'OJO CON|nota interna|recado|"notes"|labor_cost' from mia), 'y nada de lo que el taller anotó para sí');
select is((select string_agg(one->>'work', ',') from mia, jsonb_array_elements(j) one),
  '["Mantención de freno", "Cámara 29, válvula auto", "Rayos", "Eje delantero perforado"]', 'qué se le hace, sólo cuando ya se le dijo, y cada cosa una vez');
select is((select string_agg(distinct concat_ws('|', one->>'bike_brand', one->>'bike_model'), ',') from mia, jsonb_array_elements(j) one), 'Rutera', 'con su bicicleta nombrada como en los mensajes');
select is(public.list_my_workshop_jobs_v1('7a9e0000-0000-4000-8000-000000000002'), '[]'::jsonb, 'en otro taller, nada');
create temporary table misbicis on commit drop as select public.list_my_bikes_v1(pg_temp.a()) as j;
select is((select string_agg(one->>'model', ',') from misbicis, jsonb_array_elements(j) one), 'Rutera', 'sus bicicletas, y sólo las suyas');
select ok((select j::text !~ 'pedales flojos|purchase_price|"notes"|99000' from misbicis), 'sin las notas ni lo que costó');
select is(public.list_my_bikes_v1('7a9e0000-0000-4000-8000-000000000002'), '[]'::jsonb, 'ni las de otro taller');
-- 20261217231000: la fila de un trabajo o de una bicicleta es del taller
select is((select count(*)::integer from public.mechanic_jobs) + (select count(*)::integer from public.bikes), 0, 'la fila entera la lee sólo quien trabaja en la tienda');
reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is(public.list_my_workshop_jobs_v1(pg_temp.a()) || public.list_my_bikes_v1(pg_temp.a()), '[]'::jsonb, 'sin sesión, nada');
select ok(not has_function_privilege('anon', 'public.list_my_workshop_jobs_v1(uuid)', 'execute') and not has_function_privilege('anon', 'public.list_my_bikes_v1(uuid)', 'execute') and not has_function_privilege('authenticated', 'public.job_paper_lines_internal(uuid,uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.job_quote_compare_internal(uuid,uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.job_paper_later_internal(uuid,uuid)', 'execute') and not has_function_privilege('authenticated', 'public.job_delivery_lines_internal(uuid,uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.job_line_paper_name_internal(uuid,text,uuid,text,text)', 'execute'), 'las piezas no se llaman desde afuera');

select * from finish();
rollback;
