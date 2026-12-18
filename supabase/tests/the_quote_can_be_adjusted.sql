begin;
select no_plan();

-- Ajustar un presupuesto cuando el cliente duda (20261217180000): qué muestra la hoja, qué
-- le llega escrito al cliente, y que enviar, aprobar o guardar sea todo o nada. Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado; Meta apagado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
update public.whatsapp_outbox_runtime set enabled = false;

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a18d0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 1. Cómo se le dice la bici, el lado y lo que es de seguridad.
select is((select string_agg(coalesce(public.bike_name_for_customer_internal(v.brand, v.model), '—'), ' / ' order by v.n)
    from (values (1, 'Trek', 'Marlin 5'), (2, 'Generica', 'Rutera'), (3, 'AlpineXtrem', 'Genérico'), (4, '----------', 'xxxxxx'), (5, 'Meteorito', 'METEORITO'),
      (6, 'Paragon', 'Paragon Lila'), (7, null, ' Fixie  negra '), (8, 'Generica', 'Genérica'), (9, 'Lahsen', null), (10, 'Upland', 'X100')) v(n, brand, model)),
  'Trek Marlin 5 / Rutera / AlpineXtrem / — / METEORITO / Paragon Lila / Fixie negra / — / Lahsen / Upland X100',
  'lo que se anotó para llenar el casillero no se le dice al cliente');
select is((select string_agg(coalesce(public.job_side_for_customer_internal(v.name, v.part, v.side), '—'), ' / ' order by v.n)
    from (values (1, 'Mantención de freno', 'brakes', 'both'), (2, 'Mantención de freno', 'brakes', 'rear'), (3, 'Mantención de maza', 'hubs', 'rear'),
      (4, 'Centrado de rueda', 'truing', 'front'), (5, 'Neumático', 'tires', 'front'), (6, 'Piñón', 'sprockets', 'rear'), (7, 'Cambio trasero', 'shifting', 'rear'),
      (8, 'Pedal', null, 'left'), (9, 'Cadena', 'chain', null)) v(n, name, part, side)),
  'adelante y atrás / atrás / rueda trasera / adelante / rueda delantera / — / — / lado izquierdo / —', 'el lado, sólo cuando dice algo');
select is((select string_agg(coalesce(public.job_line_sides_internal(v.service, v.path, v.part, v.whole, v.q, v.side, v.config::jsonb)::text, '—'), ' ' order by v.n)
    from (values (1, true, null, 'brakes', false, 2, 'none', null), (2, true, null, 'brakes', false, 1, 'none', null), (3, true, null, 'cleaning', false, 2, 'none', null),
      (4, true, null, 'brakes', false, 2, 'rear', null), (5, true, null, 'truing', false, 2, 'none', '{"which_wheel": "rear"}'), (6, true, null, 'hubs', false, 2, null, '{"which_wheel": "front"}'),
      (7, false, 'Componentes / Cambios / Shifters', 'shifting', false, 2, 'none', null), (8, true, null, 'brakes', true, 2, 'none', null), (9, false, null, 'tires', null, 2, null, '{}'))
      v(n, service, path, part, whole, q, side, config)),
  '{front,rear} — — — — {front,rear} {left,right} — {front,rear}', 'se puede dejar un lado sólo de lo que viene de a dos');
select is((select string_agg(v.part || ' ' || v.reason, ', ' order by v.n) from (values (1, 'brakes', 'Frena poco'), (2, 'brakes', 'Roza'), (3, 'brakes', 'Gastados'),
      (4, 'tires', 'Gastado'), (5, 'tires', 'Dañado'), (6, 'headset', 'Con juego'), (7, 'hubs', 'Con juego'), (8, 'chain', 'Muy gastada'), (9, 'truing', 'Rayo cortado')) v(n, part, reason)
    where public.job_reason_is_safety_internal(v.part, v.reason)),
  'brakes Frena poco, brakes Gastados, tires Dañado, headset Con juego, truing Rayo cortado', 'de seguridad es lo que puede botar a alguien');
select ok(not public.job_reason_is_safety_internal('brakes', null) and not public.job_reason_is_safety_internal(null, 'Dañado'), 'sin motivo, no');
select ok(public.job_reason_is_safety_internal('brakes', 'Suena adelante · Frena poco atrás')
          and public.job_reason_is_safety_internal('brakes', 'Frena poco adelante · Suena atrás'),
  'un freno que frena poco cuenta como seguridad, sea de adelante o de atrás');
select ok(not public.job_reason_is_safety_internal('brakes', 'Suena adelante · Roza atrás')
          and public.job_reason_is_safety_internal('tires', 'Gastado adelante · Dañado atrás'),
  'dos motivos sin peligro no suman uno; un neumático dañado atrás sí');
select is((select string_agg(o.id::text || coalesce(' ' || o.side, ''), ', ' order by o.id) from public.job_quote_out_internal(jsonb_build_array(
    jsonb_build_object('id', pg_temp.id(1)), jsonb_build_object('id', pg_temp.id(2), 'side', 'front'),
    jsonb_build_object('id', pg_temp.id(3), 'side', 'front'), jsonb_build_object('id', pg_temp.id(3), 'side', 'rear'))) o),
  pg_temp.id(1) || ', ' || pg_temp.id(2) || ' front, ' || pg_temp.id(3), 'apagar los dos lados es sacar la línea');

-- 2. Un taller, su clienta y un presupuesto enviado.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Ajuste', 'ajuste@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-ajuste@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-ajuste@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  (pg_temp.id(21), pg_temp.id(1), 'Camila Torres Soto', '+56 9 0000 0003', true),
  (pg_temp.id(22), pg_temp.id(1), 'Benjamín Orrego', null, true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Trek', 'Marlin 7'), (pg_temp.id(32), pg_temp.id(1), pg_temp.id(22), 'Generica', 'Genérico');
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas'), (pg_temp.id(102), pg_temp.id(1), 'Pastillas', 'Componentes / Frenos / Pastillas'),
  (pg_temp.id(103), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'), (pg_temp.id(104), pg_temp.id(1), 'Limpieza', 'Servicio / Limpieza'),
  (pg_temp.id(105), pg_temp.id(1), 'Piñones', 'Componentes / Transmisión / Piñones');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Transmisión / Cadenas'), (102, 'Componentes / Frenos / Pastillas'), (103, 'Servicio / Frenos'), (104, 'Servicio / Limpieza'),
    (105, 'Componentes / Transmisión / Piñones')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'AJU-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end, true, pg_temp.id(v.cat)
  from (values (201, 'CADENA 1/2 X 3/32 116 E 1PCON WHITE BOX', 16000, false, 101), (202, 'PATIN FRENO M.T.B.', 3000, false, 102), (203, 'Mantención de freno', 9000, true, 103),
    (204, 'Limpieza del sistema de transmisión', 5000, true, 104), (205, 'PIÑON FW-71 14-28T,COLOR:BR', 15000, false, 105)) v(n, name, price, service, cat);

create function pg_temp.job(p_n integer, p_customer integer, p_bike integer, p_sheet jsonb default '{}') returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-AJU-' || p_n, pg_temp.id(p_customer), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
    'ESPERANDO_APROBACION', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'ESPERANDO_APROBACION'), 'NORMAL', 'Revisión', 0, pg_temp.id(11));
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, diagnosis_sheet_data)
  values (pg_temp.id(p_n + 300), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_bike), p_sheet)
  on conflict (job_id, bike_id) do update set diagnosis_sheet_data = excluded.diagnosis_sheet_data;
$$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_q numeric default 1, p_side text default 'none', p_config jsonb default null) returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, item_type, quantity, unit_price, total_price, location_key,
    service_configuration_data, created_at)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), p.id, case when p.is_service then p.id end, p.name, case when p.is_service then 'service' else 'product' end,
    p_q, p.price, p.price * p_q, p_side, p_config, now() - interval '2 days' + p_n * interval '1 second'
    from public.products p where p.id = pg_temp.id(p_product);
$$;
select pg_temp.job(301, 21, 31, '{"front_brake": {"pad_wear_percent": 60}, "rear_brake": {"pad_wear_percent": 60, "symptom_keys": ["low_power"]}, "drivetrain": {"chain_wear_percent": 60}}');
select pg_temp.line(401, 301, 204, 3), pg_temp.line(402, 301, 201), pg_temp.line(403, 301, 203, 2, 'none', '{"which_wheel": "both"}'),
  pg_temp.line(404, 301, 202, 2), pg_temp.line(405, 301, 205, 1, 'rear');
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at) values
  (pg_temp.id(406), pg_temp.id(1), pg_temp.id(301), 'EJE DELANTERO 5/16 FRESADO', 'adhoc', 1, 3000, 3000, 'none', now() - interval '1 day'),
  (pg_temp.id(407), pg_temp.id(1), pg_temp.id(301), 'Ajuste de dirección', 'service', 1, 0, 0, 'none', now() - interval '1 day');

insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status, created_by) values
  (pg_temp.id(501), pg_temp.id(1), 'support', 'whatsapp', 'Camila', 'job', pg_temp.id(301), 'active', pg_temp.id(11)),
  (pg_temp.id(502), pg_temp.id(1), 'support', 'whatsapp', 'Otra persona', null, null, 'active', pg_temp.id(11));
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values (pg_temp.id(511), pg_temp.id(1), 'ajuste-phone', 'Inventado', true);
insert into public.whatsapp_conversation_bindings (id, tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name, last_inbound_at) values
  (pg_temp.id(521), pg_temp.id(1), pg_temp.id(501), pg_temp.id(511), pg_temp.id(21), '56900000003', '56900000003', 'Camila', now() - interval '3 days'),
  (pg_temp.id(522), pg_temp.id(1), pg_temp.id(502), pg_temp.id(511), null, '56900000004', '56900000004', 'Otra persona', now());
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'workshop_quote_review_step', 'on'), (pg_temp.id(1), 'workshop_notice_documents_enabled', 'true'), (pg_temp.id(1), 'job_next_step_mode', 'on');
insert into public.whatsapp_template_reviews (tenant_id, template_name, template_language, status, category, checked_at) values
  (pg_temp.id(1), 'taller_presupuesto_pdf_v2', 'es_CL', 'APPROVED', 'UTILITY', now()), (pg_temp.id(1), 'taller_presupuesto_pdf_v4', 'es_CL', 'APPROVED', 'UTILITY', now());

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['bike_name_for_customer_internal(text,text)', 'job_line_sides_internal(boolean,text,text,boolean,numeric,text,jsonb)',
       'job_line_says_side_internal(uuid,uuid,text,text,text,text,jsonb)', 'job_side_for_customer_internal(text,text,text)', 'job_reason_is_safety_internal(text,text)',
       'job_quote_lines_internal(uuid,uuid)', 'job_quote_state_refusal_internal(mechanic_jobs,timestamptz)', 'job_quote_send_check_internal(mechanic_jobs,uuid,timestamptz)',
       'job_quote_send_internal(uuid,uuid,text,text)', 'job_quote_out_internal(jsonb)', 'job_quote_seen_internal(uuid,uuid)', 'job_quote_text_internal(mechanic_jobs,text,jsonb)',
       'job_quote_adjust_v1(uuid,uuid,jsonb)', 'adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', 'send_job_quote_v1(uuid,uuid)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text): authenticated, job_quote_adjust_v1(uuid,uuid,jsonb): authenticated, send_job_quote_v1(uuid,uuid): authenticated',
  'el equipo lee, ajusta y envía; lo demás es de adentro');

create temp table hoja(que text primary key, r jsonb);
grant all on hoja to authenticated;
create function pg_temp.out(variadic p_lines text[]) returns jsonb language sql as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', pg_temp.id(split_part(one, ' ', 1)::integer), 'side', nullif(split_part(one, ' ', 2), '')))), '[]') from unnest(p_lines) one
$$;
create function pg_temp.adjust(p_job integer, p_out jsonb, p_then text, p_key text, p_channel text default null, p_chat integer default null, p_seen text default null) returns jsonb language sql as $$
  select public.adjust_job_quote_v1(pg_temp.id(p_job), p_out, coalesce(p_seen, public.job_quote_adjust_v1(pg_temp.id(p_job))->>'seen'), p_then, p_channel, pg_temp.id(p_chat), p_key)
$$;
grant execute on function pg_temp.out(text[]), pg_temp.adjust(integer, jsonb, text, text, text, integer, text), pg_temp.id(integer) to authenticated;

-- 3. Sólo el equipo de ese taller.
select throws_ok($$ select public.job_quote_adjust_v1(pg_temp.id(301)) $$, '42501', null, 'sin sesión no se lee');
select throws_ok($$ select public.adjust_job_quote_v1(pg_temp.id(301), '[]', 'x', 'save', null, null, 'k') $$, '42501', null, 'ni se cambia');
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(12))::text, true), set_config('request.jwt.claim.sub', pg_temp.id(12)::text, true);
select is(public.job_quote_adjust_v1(pg_temp.id(301))->>'reason', 'job_not_found', 'otro taller no lo encuentra');
select is(public.adjust_job_quote_v1(pg_temp.id(301), '[]', 'x', 'save', null, null, 'k')->>'reason', 'job_not_found', 'ni lo cambia');
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true), set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);

-- 4. El primer envío, como siempre, y después ella escribe.
select is(public.send_job_quote_v1(pg_temp.id(301))->>'template_name', 'taller_presupuesto_pdf_v4', 'enviar sigue mandando el PDF');
select is(public.send_job_quote_v1(pg_temp.id(301))->>'reason', 'sent_just_now', 'y dos toques seguidos, uno solo');
update public.workshop_customer_notices set sent_at = now() - interval '2 hours' where job_id = pg_temp.id(301);
alter table public.mechanic_job_quote_versions disable trigger user;
update public.mechanic_job_quote_versions set first_sent_at = now() - interval '2 hours', last_sent_at = now() - interval '2 hours' where job_id = pg_temp.id(301);
alter table public.mechanic_job_quote_versions enable trigger user;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, external_provider, external_message_id, message_direction, created_at)
select pg_temp.id(600 + v.n), pg_temp.id(501), null, pg_temp.id(1), v.content, v.type, 'whatsapp', 'wamid.ajuste.' || v.n, 'inbound', now() - v.ago
  from (values (1, 'Hola, está lista?', 'text', interval '1 day'), (2, 'Es muy caro', 'text', interval '50 minutes'), (3, 'Imagen recibida', 'image', interval '45 minutes'),
    (4, 'Audio recibido', 'file', interval '40 minutes'), (5, 'Qué le podríamos bajar?', 'text', interval '30 minutes')) v(n, content, type, ago);
select is(public.job_quote_adjust_v1(pg_temp.id(301))->>'via', 'pdf', 'si no escribe hace tres días, sale el PDF');
update public.whatsapp_conversation_bindings set last_inbound_at = now() - interval '30 minutes' where id = pg_temp.id(521);

insert into hoja select 'llena', public.job_quote_adjust_v1(pg_temp.id(301));
select is((select concat_ws('|', r->>'via', r->>'customer', r->>'item', r->>'version', r->>'sent_total', r->>'total', r->>'lines_left', r->'refusal') from hoja where que = 'llena'),
  'chat|Camila|Trek Marlin 7|1|73000|73000|7|null', 'escribió hace poco: va escrito en el chat');
select is((select string_agg(said->>'text', ' / ') from hoja cross join lateral jsonb_array_elements(r->'said') said where que = 'llena'),
  'Es muy caro / Audio recibido / Qué le podríamos bajar?', 'lo que dijo después del presupuesto, sin las fotos');
select is((select string_agg(concat_ws(' ', line->>'name', line->>'amount', line->>'reason', line->>'sides', line->>'side', case when line->>'safety' = 'true' then 'SEGURIDAD' end), E'\n' order by ord)
    from hoja cross join lateral jsonb_array_elements(r->'lines') with ordinality l(line, ord) where que = 'llena'),
  E'Mantención de freno 18000 Frena poco atrás ["front", "rear"] SEGURIDAD\nPatines de freno 6000 Gastados ["front", "rear"] SEGURIDAD\nCadena 16000 Gastada\n'
  || E'Limpieza del sistema de transmisión 15000\nPiñón 15000\nEje delantero 5/16 fresado 3000\nAjuste de dirección 0',
  'primero lo de seguridad, después lo que tiene motivo, y cada cosa como se dice');
select is((select r->>'text' from hoja where que = 'llena'),
  E'Camila, el presupuesto de la Trek Marlin 7 queda así:\n\n• Mantención de freno, adelante y atrás: $18.000\n• Patines de freno, adelante y atrás: $6.000\n• Cadena: $16.000\n'
  || E'• Limpieza del sistema de transmisión: $15.000\n• Piñón: $15.000\n• Eje delantero 5/16 fresado: $3.000\n• Ajuste de dirección: sin costo\n\nTotal: $73.000\n\n¿Lo dejamos así?',
  'el detalle escrito, sin el nombre de la caja');
select is(public.job_quote_adjust_v1(pg_temp.id(301), null, pg_temp.out('402', '404 front', '405'))->>'text',
  E'Camila, el presupuesto de la Trek Marlin 7 queda así:\n\n• Mantención de freno, adelante y atrás: $18.000\n• Patines de freno, atrás: $3.000\n'
  || E'• Limpieza del sistema de transmisión: $15.000\n• Eje delantero 5/16 fresado: $3.000\n• Ajuste de dirección: sin costo\n\nTotal: $39.000\n\n'
  || E'Para más adelante queda anotado, por $34.000: patines de freno (adelante, gastados), cadena y piñón.\n\n¿Lo dejamos así?',
  'al apagar, el mensaje dice lo que queda y lo que espera, con lo de seguridad dicho');
select is(public.job_quote_adjust_v1(pg_temp.id(301), pg_temp.id(502))#>>'{refusal,reason}', 'conversation_mismatch', 'desde el chat de otra persona no se envía');

-- 5. Lo que no se aplica.
select throws_ok($$ select pg_temp.adjust(301, '[]', 'borrar', 'a-0') $$, '22023', null, 'hay tres cosas que hacer, y ninguna otra');
select throws_ok($$ select pg_temp.adjust(301, '["4"]', 'send', 'a-0') $$, '22023', null, 'lo que no se entiende no pasa por «nada que sacar»');
select throws_ok($$ select pg_temp.adjust(301, null, 'send', 'a-0') $$, '22023', null, 'ni lo que no viene');
select is(pg_temp.adjust(301, pg_temp.out('402'), 'send', 'a-1', null, null, 'otra')->>'reason', 'quote_changed', 'si alguien lo cambió, se vuelve a mirar');
select is(pg_temp.adjust(301, pg_temp.out('999'), 'send', 'a-1')->>'reason', 'quote_changed', 'una línea que ya no está tampoco');
select is(pg_temp.adjust(301, pg_temp.out('402 front'), 'send', 'a-1')->>'reason', 'quote_changed', 'ni un lado que no tiene');
select is(pg_temp.adjust(301, pg_temp.out('401', '402', '403', '404', '405', '406'), 'send', 'a-1')->>'reason', 'nothing_left', 'con $0 no queda presupuesto');
select is(pg_temp.adjust(301, pg_temp.out('402'), 'send', 'a-1', null, 502)->>'reason', 'conversation_mismatch', 'si no se puede enviar');
select is((select count(*)::int || ' ' || sum(total_price)::int from public.mechanic_job_items where job_id = pg_temp.id(301)), '7 73000', 'el presupuesto queda como estaba');
select is((select count(*)::int from public.mechanic_job_declined_items where job_id = pg_temp.id(301)), 0, 'y nada queda para después');

-- 6. Enviar.
insert into hoja select 'enviado', pg_temp.adjust(301, pg_temp.out('402', '404 front', '405'), 'send', 'a-2', null, 501);
select is((select concat_ws('|', r->>'ok', r->>'before', r->>'total', r->>'later_total', r->>'later_count', r->>'resent', r->>'conversation_id') from hoja where que = 'enviado'),
  'true|73000|39000|34000|3|true|' || pg_temp.id(501), 'sale por el chat, con el total nuevo');
select is((select concat_ws('|', o.request->>'type', o.request->>'actionType', o.request->>'amount', o.request#>>'{metadata,card_kind}', o.client_message_id, o.request->>'text' = public.job_quote_text_internal(j, 'Camila', '[]')->>'text', length(o.request->>'text') <= 1024)
    from public.whatsapp_outbox o, public.mechanic_jobs j where j.id = pg_temp.id(301) and o.message_id = (select (r->>'message_id')::uuid from hoja where que = 'enviado')),
  'interactive|confirm_quote|39000|quote_confirmation|quote-adjust:a-2|f|t', 'con los botones para aprobar ese monto');
select ok((select o.request->>'text' like E'%\n\nPara más adelante queda anotado, por $34.000: patines de freno (adelante, gastados), cadena y piñón.\n\n¿Lo dejamos así?'
    from public.whatsapp_outbox o where o.client_message_id = 'quote-adjust:a-2'), 'y dicho lo que queda para después');
select is((select string_agg(concat_ws(' ', product_name, quantity::int, location_key, total_price::int, service_configuration_data->>'which_wheel'), ', ' order by created_at, id) from public.mechanic_job_items where job_id = pg_temp.id(301)),
  'Limpieza del sistema de transmisión 3 none 15000, Mantención de freno 2 none 18000 both, PATIN FRENO M.T.B. 1 rear 3000, EJE DELANTERO 5/16 FRESADO 1 none 3000, Ajuste de dirección 1 none 0',
  'quedan las prendidas, y de los patines los de atrás');
select is((select total_cost::int from public.mechanic_jobs where id = pg_temp.id(301)), 39000, 'el trabajo vale eso');
select is((select string_agg(concat_ws(' ', pending.short_name, pending.detail, pending.quantity::int, pending.total::int, pending.basis), ', ' order by pending.total)
    from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(31)], pg_temp.id(301)) pending),
  'Patines de freno Delantero 1 3000 sent, Piñón Trasero 1 15000 sent, Cadena 1 16000 sent', 'lo apagado queda en la bicicleta, con su lado');
select is((select string_agg(version || ' ' || total::int || ' ' || jsonb_array_length(document->'lines'), ', ' order by version) from public.mechanic_job_quote_versions where job_id = pg_temp.id(301)),
  '1 73000 7, 2 39000 5', 'y el envío es otra versión');
select is((select pending from public.mechanic_job_quote_versions_v1(array[pg_temp.id(301)])), null, 'que es lo que hay hoy');
select is((select description || ' ' || (created_by = pg_temp.id(11)) from public.mechanic_job_timeline where job_id = pg_temp.id(301) and event_type = 'quote_adjusted'),
  'Presupuesto ajustado · $73.000 → $39.000 · para después: Patines de freno adelante, Cadena, Piñón true', 'el historial dice qué se sacó y quién');
select is((select concat_ws('|', state, message_id = (select (r->>'message_id')::uuid from hoja where que = 'enviado'), template_name, requested_by = pg_temp.id(11)) from public.workshop_customer_notices where job_id = pg_temp.id(301) and kind = 'quote_ready'),
  'sent|t|t', 'el aviso apunta al mensaje nuevo');
select is((select concat_ws('|', r->>'ok', r->>'duplicate', r->>'total') from (select pg_temp.adjust(301, pg_temp.out('402', '404 front', '405'), 'send', 'a-2', null, 501, 'la de antes') as r) again), 'true|true|39000', 'la misma orden otra vez ya está hecha');
select is((select count(*)::int from public.whatsapp_outbox where tenant_id = pg_temp.id(1) and request->>'actionType' = 'confirm_quote'), 1, 'y no sale dos veces');

-- 7. «Sí, apruebo» en ese mensaje aprueba ese monto.
-- Lo que deja escrito el envío al salir por Meta.
set local session_replication_role = replica;
update public.messages set external_provider = 'whatsapp', external_message_id = 'wamid.ajuste.card', type = 'action_request', metadata = metadata || jsonb_build_object(
    'action_type', 'confirm_quote', 'action_kind', 'job', 'amount', 39000, 'target_id', pg_temp.id(301), 'jobId', pg_temp.id(301), 'action_revision_ms', 1760000000002,
    'action_token', 'job:' || pg_temp.id(301) || ':approve_quote:1760000000002', 'action_reject_token', 'job:' || pg_temp.id(301) || ':defer_quote:1760000000002',
    'action_allowed_actions', jsonb_build_array('approve_quote', 'defer_quote'), 'status', 'pending')
 where id = (select (r->>'message_id')::uuid from hoja where que = 'enviado');
set local session_replication_role = origin;
insert into public.whatsapp_webhook_events (id, tenant_id, channel_id, event_key, event_type, direction, payload)
values (pg_temp.id(702), pg_temp.id(1), pg_temp.id(511), 'message:wamid.ajuste.si', 'message', 'inbound', jsonb_build_object('message', jsonb_build_object('id', 'wamid.ajuste.si', 'from', '56900000003',
  'context', jsonb_build_object('id', 'wamid.ajuste.card'), 'interactive', jsonb_build_object('type', 'button_reply', 'button_reply', jsonb_build_object('id', 'job:' || pg_temp.id(301) || ':approve_quote:1760000000002', 'title', 'Sí, apruebo')))));
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata, external_provider, external_message_id, message_direction)
select pg_temp.id(703), pg_temp.id(501), null, pg_temp.id(1), 'Sí, apruebo', 'text', jsonb_build_object('raw_payload', payload), 'whatsapp', 'wamid.ajuste.si', 'inbound' from public.whatsapp_webhook_events where id = pg_temp.id(702);
select set_config('request.jwt.claims', '{"role":"service_role"}', true), set_config('request.jwt.claim.sub', '', true);
set local role service_role;
select lives_ok($$ select public.apply_whatsapp_job_action(('a18d0000-0000-4000-8000-000000000301')::uuid, 'approve_quote', 'wamid.ajuste.si', '{}', 'wamid.ajuste.card', 1760000000002) $$, 'el cliente toca «Sí, apruebo»');
reset role;
select is((select concat_ws('|', j.quotation_status, a.channel, a.approved_total::int, v.version) from public.mechanic_jobs j
    join public.mechanic_job_approvals a on a.job_id = j.id join public.mechanic_job_quote_versions v on v.id = a.quote_version_id where j.id = pg_temp.id(301)),
  'approved|whatsapp_button|39000|2', 'y queda aprobada la segunda versión');
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true), set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select is(public.job_quote_adjust_v1(pg_temp.id(301))->>'reason', 'quote_approved', 'uno aprobado ya no se ajusta por aquí');

-- 8. Ya dijo que sí, en persona. Y sin celular también.
select pg_temp.job(302, 22, 32, '{"front_wheel": {"hub_bearing_condition": "play"}}');
select pg_temp.line(411, 302, 203, 2), pg_temp.line(412, 302, 201), pg_temp.line(413, 302, 203, 1, 'rear');
insert into hoja select 'sin celular', public.job_quote_adjust_v1(pg_temp.id(302));
select is((select concat_ws('|', r->>'ok', r->>'via', r#>>'{refusal,reason}', split_part(r->>'text', E'\n', 1)) from hoja where que = 'sin celular'),
  'true|no_mobile|Benjamín, el presupuesto de la bicicleta queda así:', 'la hoja se abre igual y dice por qué no se envía');
select is((select string_agg(line->>'name' || coalesce(' ' || (line->>'side'), ''), ', ' order by ord) from hoja cross join lateral jsonb_array_elements(r->'lines') with ordinality l(line, ord) where que = 'sin celular'),
  'Mantención de freno, Cadena, Mantención de freno atrás', 'un servicio de un lado dice cuál');
select throws_ok($$ select pg_temp.adjust(302, pg_temp.out('412'), 'approve', 'b-1', 'paloma') $$, '22023', null, 'se aprueba por un camino conocido');
select is((select count(*)::int from public.mechanic_job_items where job_id = pg_temp.id(302)), 3, 'y si no, no cambia nada');
insert into hoja select 'aprobado', pg_temp.adjust(302, pg_temp.out('412', '411 rear'), 'approve', 'b-2', 'in_person');
select is((select concat_ws('|', r->>'ok', r->>'total', r#>>'{approval,channel}', (r#>>'{approval,approved_total}')::numeric::int) from hoja where que = 'aprobado'), 'true|18000|in_person|18000', 'se ajusta y se anota el sí, de una');
select is((select concat_ws('|', j.quotation_status, j.total_cost::int, (select string_agg(i.location_key, ',' order by i.id) from public.mechanic_job_items i where i.job_id = j.id)) from public.mechanic_jobs j where j.id = pg_temp.id(302)), 'approved|18000|front,rear', 'con lo que quedó');
select is((select concat_ws('|', r->>'duplicate', r->>'total') from (select pg_temp.adjust(302, '[]', 'approve', 'b-2', 'in_person', null, 'x') as r) again), 'true|18000', 'repetida, ya está');

-- 9. Guardar, y enviar cuando no ha escrito.
select pg_temp.job(303, 21, 31);
select pg_temp.line(421, 303, 203, 2), pg_temp.line(422, 303, 201);
update public.mechanic_jobs set discount_amount = 1000 where id = pg_temp.id(303);
select is((select concat_ws('|', r->>'ok', r->>'then', r->>'before', r->>'total') from (select pg_temp.adjust(303, pg_temp.out('422'), 'save', 'c-1') as r) saved), 'true|save|33000|17000', 'guardar sólo cambia el presupuesto');
select is((select count(*)::int from public.workshop_customer_notices where job_id = pg_temp.id(303)), 0, 'sin avisarle a nadie');
select ok(public.job_quote_adjust_v1(pg_temp.id(303))->>'text' like '%Descuento: -$1.000' || E'\n' || 'Total: $17.000%', 'el descuento se dice');
update public.whatsapp_conversation_bindings set last_inbound_at = now() - interval '2 days' where id = pg_temp.id(521);
select is((select concat_ws('|', r->>'ok', r->>'template_name', r->>'total') from (select pg_temp.adjust(303, pg_temp.out('421 front'), 'send', 'c-2') as r) sent), 'true|taller_presupuesto_pdf_v4|8000', 'fuera de las 24 horas sale el PDF con el total nuevo');
select is((select jsonb_agg(line->>'detail') from jsonb_array_elements(public.job_quote_document_projection_internal(pg_temp.id(303), pg_temp.id(1))->'lines') line), '["Atrás"]', 'y el PDF dice de qué lado es');
delete from public.whatsapp_template_reviews where tenant_id = pg_temp.id(1);
select pg_temp.line(423, 303, 201);
select is((select concat_ws('|', r->>'ok', r->>'reason') from (select pg_temp.adjust(303, pg_temp.out('423'), 'send', 'c-3') as r) waiting), 'false|waiting_template', 'si Meta no lo deja salir');
select is((select count(*)::int || ' ' || (select state from public.workshop_customer_notices where job_id = pg_temp.id(303)) from public.mechanic_job_items where job_id = pg_temp.id(303)), '2 sent', 'nada cambia, ni el aviso anterior');

-- 10. Un presupuesto largo cabe en un mensaje.
select pg_temp.job(304, 21, 31);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at)
select pg_temp.id(430 + n), pg_temp.id(1), pg_temp.id(304), 'Trabajo especial número ' || n || ' hecho a medida', 'adhoc', 1, 1000 * n, 1000 * n, 'none', now() + n * interval '1 second' from generate_series(1, 40) n;
insert into hoja select 'larga', public.job_quote_adjust_v1(pg_temp.id(304), null, (select jsonb_agg(jsonb_build_object('id', pg_temp.id(430 + n))) from generate_series(21, 40) n));
select ok((select length(r->>'text') <= 1024 from hoja where que = 'larga'), 'con cuarenta líneas y la mitad apagada');
select matches((select r->>'text' from hoja where que = 'larga'), '• y \d+ más: \$[\d.]+\n\nTotal: \$210\.000\n\nPara más adelante queda anotado, por \$610\.000: .* y \d+ más\.', 'lo que no cabe va contado');
select is((select concat_ws('|', r->>'total', r->>'later_total', r->>'later_count') from hoja where que = 'larga'), '210000|610000|20', 'y sumado');

select * from finish();
rollback;
