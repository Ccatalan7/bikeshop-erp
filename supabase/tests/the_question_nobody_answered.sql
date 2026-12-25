begin;
select no_plan();

-- La pregunta que nadie contestó (20261223280000): cuándo le toca a Claude con el taller abierto, qué puede decir de
-- una bici y qué sigue en «Hoy». Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('e5c80000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
-- Una hora de hoy en el taller: 12.75 es las 12:45.
create function pg_temp.a_las(p_hours numeric) returns timestamptz language sql stable as $$
  select ((now() at time zone 'America/Santiago')::date::timestamp + make_interval(secs => p_hours * 3600)) at time zone 'America/Santiago' $$;
create function pg_temp.reloj(p_at timestamptz) returns text language sql stable as $$
  select to_char(p_at at time zone 'America/Santiago', 'HH24:MI') $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Atiende', 'atiende@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-atiende@example.invalid', 'America/Santiago', true);
-- El reloj es el de hoy y hoy puede ser feriado: el 25 de diciembre dejó esta prueba en rojo.
delete from public.workshop_calendar_days where tenant_id in (pg_temp.id(1), pg_temp.id(2));
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-atiende@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d;
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'chat_after_hours_mode', 'on'), (pg_temp.id(1), 'chat_cover_mode', 'on')
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.chat_after_hours_runtime (singleton, enabled, endpoint, quiet_minutes) values (true, true, 'https://example.invalid/after-hours', 2)
on conflict (singleton) do update set enabled = true, endpoint = excluded.endpoint;

insert into public.customers (id, tenant_id, name, phone, is_active) values
  (pg_temp.id(21), pg_temp.id(1), 'Persona Una', '+56 9 0000 0021', true), (pg_temp.id(22), pg_temp.id(1), 'Persona Dos', '+56 9 0000 0022', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values (pg_temp.id(3), pg_temp.id(1), 'atiende-telefono', 'Taller', true);

create function pg_temp.chat(p_n integer, p_channel text, p_customer integer default null) returns void language sql as $$
  insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
  values (pg_temp.id(p_n), pg_temp.id(1), 'support', p_channel, 'Chat ' || p_n, 'active', pg_temp.id(11), 'customer', pg_temp.a_las(12));
  insert into public.whatsapp_conversation_bindings (tenant_id, channel_id, conversation_id, external_wa_id, contact_name, customer_id)
  select pg_temp.id(1), pg_temp.id(3), pg_temp.id(p_n), '5690000' || p_n, 'Chat ' || p_n, pg_temp.id(p_customer) where p_channel = 'whatsapp' and p_customer is not null;
$$;
create function pg_temp.dice(p_n integer, p_chat integer, p_direction text, p_text text, p_hours numeric, p_metadata jsonb default '{}') returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata, message_direction, external_provider, external_message_id, created_at)
  select pg_temp.id(p_n), pg_temp.id(p_chat), case when p_direction = 'outbound' then pg_temp.id(11) end, pg_temp.id(1), p_text, 'text', p_metadata, p_direction,
         c.channel, 'wamid.atiende.' || p_n, pg_temp.a_las(p_hours) from public.conversations c where c.id = pg_temp.id(p_chat);
  update public.conversations set last_message_at = pg_temp.a_las(p_hours) where id = pg_temp.id(p_chat);
$$;
-- Cuándo vence lo de un chat, visto a una hora: «vence · desde · de día o de noche».
create function pg_temp.espera(p_chat integer, p_hours numeric) returns text language sql as $$
  select concat_ws(' ', pg_temp.reloj(due_at), pg_temp.reloj(closed_from), case when while_open then 'abierto' else 'cerrado' end, case when staff_replied then 'ya contestó' end)
    from public.chat_after_hours_pending_internal(pg_temp.a_las(p_hours)) where conversation_id = pg_temp.id(p_chat) $$;
create function pg_temp.modo(p_key text, p_mode text) returns void language sql as $$
  update public.company_settings set value = p_mode where tenant_id = pg_temp.id(1) and key = p_key $$;

-- 1. Con el taller abierto: Instagram a los 15 minutos, WhatsApp a los 45, desde la primera pregunta.
set local session_replication_role = replica;
select pg_temp.chat(31, 'instagram');
select pg_temp.dice(301, 31, 'inbound', '¿Tienen cámara aro 29?', 12);
select is(pg_temp.espera(31, 12.1), '12:15 12:00 abierto', 'por Instagram espera quince minutos');
select pg_temp.chat(32, 'whatsapp', 21);
select pg_temp.dice(302, 32, 'inbound', '¿Cómo va mi bici?', 12);
select is(pg_temp.espera(32, 12.1), '12:45 12:00 abierto', 'por WhatsApp, cuarenta y cinco');
select pg_temp.dice(303, 32, 'inbound', '¿Hola?', 12.5);
select is(pg_temp.espera(32, 12.6), '12:45 12:00 abierto', 'insistir no reinicia la espera');
select pg_temp.dice(304, 32, 'inbound', '¿Están ahí?', 12.75);
select is(pg_temp.espera(32, 12.76), '12:47 12:00 abierto', 'pero se le deja terminar de escribir');
select pg_temp.dice(305, 32, 'outbound', 'Aviso del trabajo', 12.76, '{"client_message_id": "workshop-notice:305"}');
select is(pg_temp.espera(32, 12.8), '12:47 12:00 abierto', 'un aviso automático no es una respuesta');
select pg_temp.dice(306, 32, 'outbound', 'Presupuesto', 12.77, '{"source": "flutter_erp", "invoiceId": "306"}');
select is(pg_temp.espera(32, 12.8), null, 'mandarle el presupuesto desde otra pantalla sí lo es');

select pg_temp.chat(33, 'whatsapp', 21);
select pg_temp.dice(307, 33, 'inbound', 'Muchas gracias', 12);
select is(pg_temp.espera(33, 14), null, 'un gracias no espera nada');
select pg_temp.dice(308, 33, 'inbound', '¿A qué hora cierran?', 13);
select is(pg_temp.espera(33, 13.1), '13:45 13:00 abierto', 'si después pregunta, el tiempo corre desde la pregunta');
select pg_temp.dice(309, 33, 'outbound', 'A las 19:00', 13.2, '{"client_message_id": "temp-wa-309"}');
select is(pg_temp.espera(33, 14), null, 'contestado en el chat, no queda nada');

select pg_temp.chat(34, 'whatsapp', 21);
select pg_temp.modo('chat_after_hours_mode', 'off');
select pg_temp.dice(310, 34, 'inbound', '¿Abren hoy?', 9);
select is(pg_temp.espera(34, 10.6), '11:15 09:00 abierto', 'lo que llegó antes de abrir le da al equipo el mismo tiempo desde que abre');
select is(pg_temp.espera(34, 9.5), null, 'y con lo de noche apagado, cerrado no contesta');
select pg_temp.modo('chat_after_hours_mode', 'on');

-- Lo que Claude ya vio no se repite; lo que escriba después, sí.
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence, to_sequence, state, skip_reason, kind, while_open, owes)
select pg_temp.id(1), pg_temp.id(31), 'instagram', 'on', pg_temp.a_las(12.25), pg_temp.a_las(12), message_sequence - 1, message_sequence, 'skipped', 'para_el_equipo', 'persona', true, true
  from public.messages where id = pg_temp.id(301);
select is(pg_temp.espera(31, 13), null, 'lo que ya vio y dejó al equipo no lo vuelve a leer');
select pg_temp.dice(311, 31, 'inbound', '¿Y hasta qué hora atienden?', 13);
select is(pg_temp.espera(31, 13.1), '13:15 13:00 abierto', 'una pregunta nueva parte de nuevo');
select pg_temp.modo('chat_cover_mode', 'off');
select is(pg_temp.espera(31, 13.1), null, 'apagado, de día no contesta');

-- 2. El cambio de turno: lo de los últimos minutos lo toma la respuesta de noche.
select pg_temp.chat(35, 'whatsapp', 21);
select pg_temp.dice(312, 35, 'inbound', '¿Mañana abren?', 18.75);
select is(pg_temp.espera(35, 19.1), null, 'sin lo de día prendido, lo de antes de cerrar queda como siempre');
select pg_temp.modo('chat_cover_mode', 'shadow');
select is(pg_temp.espera(35, 19.1), null, 'en sombra tampoco cambia lo que sale de noche');
select pg_temp.modo('chat_cover_mode', 'on');
select is(pg_temp.espera(35, 18.9), '19:30 18:45 abierto', 'antes de cerrar todavía le toca al equipo');
select is(pg_temp.espera(35, 19.1), '18:47 19:00 cerrado', 'al cerrar, lo que nadie contestó lo responde la noche');
select is(pg_temp.espera(32, 19.1), null, 'y no vuelve sobre lo que sí se contestó');
set local session_replication_role = origin;

-- 3. En qué va su bici: la frase que autoriza el estado registrado.
set local session_replication_role = replica;
create function pg_temp.trabajo(p_n integer, p_status text, p_customer integer default 22, p_kind text default 'bike', p_ago interval default '1 day', p_quote text default null)
returns void language sql as $$
  insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(p_n + 500), pg_temp.id(1), pg_temp.id(p_customer), 'Trek', 'Marlin ' || p_n);
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind, quotation_status, status, status_id, total_cost, arrival_date, created_at)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-ATI-' || p_n, pg_temp.id(p_customer), pg_temp.id(p_n + 500), 'quotation', 'quotation', p_kind, p_quote, p_status,
    (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = p_status), 0, now() - p_ago, now() - p_ago);
  insert into public.mechanic_job_status_transitions (tenant_id, job_id, occurred_at, from_status, to_status) values (pg_temp.id(1), pg_temp.id(p_n), now() - p_ago, 'PENDIENTE', p_status);
$$;
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select pg_temp.id(1), v.code, v.code, 'in_progress', 20 + v.n, false, true
  from (values ('COMENZAR', 1), ('ESPERANDO_REPUESTOS', 2), ('ESPERANDO_APROBACION', 3), ('RETIRO_SIN_SERVICIO', 4), ('PROBADO', 5), ('EN_PAUSA', 6), ('FINALIZADO', 7), ('ENTREGADO', 8), ('EN_CURSO', 9), ('PENDIENTE', 10), ('DIAGNOSTICO', 11)) v(code, n)
on conflict (tenant_id, code) do nothing;
create function pg_temp.va(p_n integer, p_customer integer default 22) returns text language sql as $$
  select concat_ws(' · ', coalesce(progress, '(una persona)'), case when ready then 'lista' end, case when settled then 'contestada' end)
    from public.job_progress_for_customer_internal(pg_temp.id(1), pg_temp.id(p_customer), now()) where job_id = pg_temp.id(p_n) $$;
select pg_temp.trabajo(401, 'PENDIENTE');
select pg_temp.trabajo(402, 'EN_CURSO');
select pg_temp.trabajo(403, 'FINALIZADO');
select pg_temp.trabajo(404, 'ESPERANDO_REPUESTOS');
select pg_temp.trabajo(405, 'EN_PAUSA');
select pg_temp.trabajo(406, 'EN_CURSO', 22, 'bike', interval '20 days');
select pg_temp.trabajo(407, 'ESPERANDO_APROBACION');
select pg_temp.trabajo(408, 'ENTREGADO');
select pg_temp.trabajo(409, 'PENDIENTE', 22, 'component');
select pg_temp.trabajo(410, 'DIAGNOSTICO', 22, 'bike', interval '1 day', 'approved');
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at, sends, source)
values (pg_temp.id(1), pg_temp.id(407), 1, 10000, '{}', 'x', now() - interval '1 hour', now() - interval '1 hour', 1, 'envio');
select is(pg_temp.va(401), 'está en revisión; el presupuesto se le envía apenas esté listo', 'recién recibida');
select is(pg_temp.va(402), 'está en reparación', 'en curso: falta decir para cuándo');
select is(pg_temp.va(403), 'está lista para retiro · lista · contestada', 'terminada');
select is(pg_temp.va(404), 'está en el taller, a la espera de un repuesto', 'esperando un repuesto');
select is(pg_temp.va(405), '(una persona)', 'en pausa lo cuenta una persona');
select is(pg_temp.va(406), '(una persona)', 'dos semanas quieta, también');
select ok(pg_temp.va(407) ~ '^tiene su presupuesto enviado \(.+\) y falta su respuesta · contestada$', 'presupuesto enviado de verdad y sin respuesta: ' || pg_temp.va(407));
select is(pg_temp.va(410), 'está en turno para reparación', 'aprobado, aunque nadie le haya cambiado el estado');
select is((select count(*) from public.job_progress_for_customer_internal(pg_temp.id(1), pg_temp.id(22), now())), 8::bigint, 'ni la entregada ni una pieza suelta');
select is((select count(*) from public.job_progress_for_customer_internal(pg_temp.id(1), pg_temp.id(21), now())), 0::bigint, 'ni las de otra persona');
select is((select count(*) from public.job_progress_for_customer_internal(pg_temp.id(2), pg_temp.id(22), now())), 0::bigint, 'ni las de otro taller');
select is((select progress from public.job_progress_for_customer_internal(pg_temp.id(1), pg_temp.id(22), now() - interval '10 days') where job_id = pg_temp.id(406)), 'está en reparación',
  'hacia atrás dice lo que se sabía entonces');

-- 4. Lo que Claude recibe y lo que la base deja pasar.
select pg_temp.trabajo(420, 'EN_CURSO', 21);
select pg_temp.chat(36, 'whatsapp', 21);
select pg_temp.dice(320, 36, 'inbound', '¿Cómo va mi bici?', 12);
select pg_temp.dice(321, 36, 'outbound', 'Aviso posterior', 12.2, '{"client_message_id": "workshop-notice:321"}');
create function pg_temp.respuesta(p_n integer, p_chat integer, p_open boolean, p_mode text default 'shadow') returns void language sql as $$
  insert into public.chat_after_hours_replies (id, tenant_id, conversation_id, channel, mode, as_of, closed_from, opens_at, from_sequence, to_sequence, state, while_open)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_chat), c.channel, p_mode, pg_temp.a_las(case when p_open then 12.75 else 19.5 end),
         pg_temp.a_las(case when p_open then 12 else 19 end) + make_interval(secs => p_n), pg_temp.a_las(34.5), 0,
         (select max(message_sequence) from public.messages where conversation_id = pg_temp.id(p_chat) and message_direction = 'inbound'), 'dispatched', p_open
    from public.conversations c where c.id = pg_temp.id(p_chat);
  update public.chat_after_hours_replies r set facts = jsonb_build_object('catalogo', '[]'::jsonb, 'bicicletas', coalesce(public.chat_after_hours_bikes_internal(r), '[]'::jsonb)) where id = pg_temp.id(p_n);
$$;
select pg_temp.respuesta(601, 36, true);
select is((select jsonb_build_object('estado', c#>>'{horario,estado}', 'cierra', right(c#>>'{horario,cierra}', 5), 'abre', c#>>'{horario,abre}', 'espera', c->'minutos_esperando',
                  'bici', c#>>'{bicicletas,0,en_que_va}', 'falta', c#>>'{bicicletas,0,lo_dice_el_equipo}', 'mensajes', jsonb_array_length(c->'mensajes'))
             from public.chat_after_hours_context_internal(pg_temp.id(601)) c),
  '{"estado": "abierto", "cierra": "19:00", "abre": null, "espera": 34, "bici": "está en reparación", "falta": "para cuándo estará lista", "mensajes": 2}'::jsonb,
  'sabe que está abierto, en qué va la bici y lo que el ERP mandó después');
insert into public.payment_methods (id, tenant_id, name, code, is_active, account_id) values (pg_temp.id(801), pg_temp.id(1), 'Tarjeta de crédito', 'ati_card', true, pg_temp.id(900)), (pg_temp.id(802), pg_temp.id(1), 'Cheque', 'ati_check', true, pg_temp.id(900));
insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, amount, created_at) select pg_temp.id(1), pg_temp.id(900 + n), pg_temp.id(case when n <= 5 then 801 else 802 end), 1000, pg_temp.a_las(9) - interval '1 day' from generate_series(1, 7) n;
select is((select c#>'{taller,medios_de_pago}' from public.chat_after_hours_context_internal(pg_temp.id(601)) c), '["tarjeta de crédito"]'::jsonb, 'los medios de pago salen de los que se usan');
create function pg_temp.pasa(p_n integer, p_text text) returns text language sql as $$
  select coalesce(public.chat_after_hours_check_internal(r, p_text), 'pasa') from public.chat_after_hours_replies r where r.id = pg_temp.id(p_n) $$;
select is(pg_temp.pasa(601, 'Su Trek Marlin está en reparación. El equipo le confirma cuándo estará lista. Atendemos hasta las 19:00.'), 'pasa', 'lo registrado se puede decir');
select is(pg_temp.pasa(601, 'Su bicicleta todavía no está lista.'), 'pasa', 'que no está lista, también');
select is(pg_temp.pasa(601, 'Su bicicleta ya está lista para retiro.'), 'estado_no_verificado', 'que está lista, no');
select is(pg_temp.pasa(601, 'Su bicicleta está lista.'), 'estado_no_verificado', 'ni así');
select is(pg_temp.pasa(601, 'Su bicicleta está a la espera de un repuesto.'), 'estado_no_verificado', 'ni otro estado');
select is(pg_temp.pasa(601, 'Escribió a las 12:10.'), 'hora_no_verificada', 'la hora en que escribió no es del horario');

-- 5. En qué queda cada respuesta.
create function pg_temp.termina(p_n integer, p_kind text, p_answer boolean, p_owes boolean, p_text text default 'Hola, buenas tardes. Atendemos hasta las 19:00.', p_hours numeric default 12.76) returns text language plpgsql as $$
declare v jsonb; begin
  v := public.chat_after_hours_finish_internal(pg_temp.id(p_n), jsonb_build_object('tipo', p_kind, 'responder', p_answer, 'respuesta', p_text, 'por_que', 'x', 'queda_para_el_equipo', p_owes), '{}', 'm', 0, null, pg_temp.a_las(p_hours));
  return (select concat_ws(' ', r.state, coalesce(r.skip_reason, r.error_code), case when r.owes then 'queda' end) from public.chat_after_hours_replies r where r.id = pg_temp.id(p_n)); end $$;
select is(pg_temp.termina(601, 'persona', true, true, 'El equipo le responde.'), 'skipped para_el_equipo queda', 'abierto, avisar que alguien responderá no se manda');
select pg_temp.respuesta(602, 36, true);
select is(pg_temp.termina(602, 'producto', true, true), 'drafted queda', 'una parte contestada y otra para el equipo');
select pg_temp.respuesta(603, 36, true);
select is(pg_temp.termina(603, 'no_responder', false, false), 'skipped nada_que_responder', 'nada que contestar');
select pg_temp.respuesta(609, 36, true);
select is(pg_temp.termina(609, 'bicicleta', true, false, 'Su Trek Marlin está en reparación.'), 'drafted queda', 'si falta decir para cuándo, queda para el equipo aunque Claude no lo marque');
select pg_temp.respuesta(604, 36, false);
select is(pg_temp.termina(604, 'persona', true, false, 'El equipo le responde mañana a las 10:30.', 19.6), 'drafted queda', 'de noche sí avisa cuándo, y queda para el equipo');
select pg_temp.respuesta(605, 36, true, 'on');
select is(pg_temp.termina(605, 'horario', true, false, 'Atendemos hasta las 19:00.', 19.01), 'skipped cerro', 'si cerró mientras escribía, no sale');
select pg_temp.respuesta(606, 36, true, 'on');
select pg_temp.dice(322, 36, 'outbound', 'Ya le digo', 12.755, '{"client_message_id": "temp-wa-322"}');
select is(pg_temp.termina(606, 'horario', true, false), 'skipped respondio_una_persona', 'si alguien contestó, tampoco');
delete from public.messages where id = pg_temp.id(322);
select pg_temp.respuesta(607, 36, true, 'on');
update public.mechanic_jobs set status = 'FINALIZADO', status_id = (select id from public.job_statuses where tenant_id = pg_temp.id(1) and code = 'FINALIZADO') where id = pg_temp.id(420);
update public.mechanic_job_status_transitions set to_status = 'FINALIZADO' where job_id = pg_temp.id(420);
select is(pg_temp.termina(607, 'bicicleta', true, true, 'Su Trek Marlin está en reparación.'), 'failed cambio_el_trabajo queda', 'si el trabajo cambió, se escribe de nuevo');
select ok((select retry_after = pg_temp.a_las(12.76) from public.chat_after_hours_replies where id = pg_temp.id(607)), 'al tiro');

-- 6. «Hoy»: lo que quedó para el equipo no se da por contestado.
create function pg_temp.espera_en_hoy(p_owes boolean) returns text language sql as $$
  update public.chat_after_hours_replies set state = 'sent', kind = 'horario', owes = p_owes, skip_reason = null, sent_at = pg_temp.a_las(12.8) where id = pg_temp.id(602);
  delete from public.chat_after_hours_replies where conversation_id = pg_temp.id(36) and id <> pg_temp.id(602);
  select concat_ws(' ', case when c.waiting then 'espera' else 'contestado' end, case when c.promised then 'prometido' end)
    from public.agent_today_chats_internal(pg_temp.id(1), pg_temp.a_las(13)) c(conversation_id, channel, customer_id, contact_name, last_at, last_text, last_from_customer, answered_sequence, asked_at, asked_text, waiting, promised)
   where c.conversation_id = pg_temp.id(36) $$;
select is(pg_temp.espera_en_hoy(true), 'espera prometido', 'contestó el horario y quedó otra cosa: sigue en «Hoy»');
select is(pg_temp.espera_en_hoy(false), 'contestado', 'contestado entero, sale');
set local session_replication_role = origin;

-- 7. El catálogo: los servicios publicados, sólo si la función los pide.
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, show_on_website, is_published, inventory_qty) values
  (pg_temp.id(701), pg_temp.id(1), 'Mantención de suspensión delantera', 'ATI-1', 25000, 0, true, 'service', true, true, true, null),
  (pg_temp.id(702), pg_temp.id(1), 'Mantención interna de suspensión', 'ATI-2', 9000, 0, true, 'service', true, false, false, null),
  (pg_temp.id(703), pg_temp.id(1), 'Grasa para suspensión', 'ATI-3', 4000, 0, false, 'product', true, true, true, 3);
select pg_temp.respuesta(608, 31, true);
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
create function pg_temp.busca(p_args jsonb) returns text language sql as $$
  select string_agg(concat_ws(' ', e->>'nombre', e->>'tipo', e->>'precio'), ', ' order by e->>'nombre') from jsonb_array_elements(public.chat_after_hours_lookup(pg_temp.id(608), 'buscar_catalogo', p_args)->'resultados') e $$;
select is(pg_temp.busca('{"texto": "suspensión"}'), 'Grasa para suspensión 4000', 'la función de antes sigue viendo sólo productos');
select is(pg_temp.busca('{"texto": "suspensión", "servicios": true}'), 'Grasa para suspensión 4000, Mantención de suspensión delantera servicio 25000', 'la nueva, también lo que publica la tienda');

-- 8. Quién lo ve y quién lo prende.
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select is((select count(*) from jsonb_array_elements(public.chat_after_hours_overview_v1(pg_temp.id(1))->'items') i where i->>'while_open' = 'true'), 0::bigint, 'la app publicada no mezcla lo de día');
select ok((select count(*) from jsonb_array_elements(public.chat_after_hours_overview_v2(pg_temp.id(1))->'items') i where i->>'while_open' = 'true') > 0, 'la nueva sí lo muestra');
select ok((select bool_and((i->>'waiting_since')::timestamptz = pg_temp.a_las(12)) from jsonb_array_elements(public.chat_after_hours_overview_v2(pg_temp.id(1))->'items') i
            where i->>'conversation_id' = pg_temp.id(31)::text and i->>'skip_reason' = 'para_el_equipo'), 'y dice desde cuándo esperaba');
select is(public.chat_cover_set_mode_v1(pg_temp.id(1), 'shadow')->>'cover_mode', 'shadow', 'se cambia aparte');
select is(public.chat_after_hours_overview_v2(pg_temp.id(1))->>'mode', 'on', 'sin tocar lo de noche');
select throws_ok($$select public.chat_cover_set_mode_v1(pg_temp.id(1), 'siempre')$$, '22023', null, 'sólo los tres modos');
select throws_ok($$select public.chat_cover_set_mode_v1(pg_temp.id(2), 'on')$$, '42501', null, 'ni desde otro taller');

select * from finish();
rollback;
