begin;

select plan(30);

-- El correo mira sólo lo que puede pedir algo (20261204040000).
--
-- La prueba fuerte es el «camino largo»: el estado calculado para todos los
-- correos y la regla de las listas tal como estaba escrita antes, contra lo
-- que responden hoy el contador y las listas. Tienen que dar lo mismo.
-- Nombres, direcciones, folios y montos son inventados.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5f750000-0000-4000-8000-000000000001', 'Taller Correo Liviano', 'liviano@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5f750000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'caja-liviano@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5f750000-0000-4000-8000-000000000091', '5f750000-0000-4000-8000-000000000001', 'admin', '{}', true);

-- En modo réplica no corren llaves foráneas ni disparadores: los registros
-- llevan sólo lo que la regla del correo mira.
set local session_replication_role = replica;

insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('5f750000-0000-4000-8000-000000000011', '5f750000-0000-4000-8000-000000000001', 'Camila Prueba', '+56 9 0000 0011', true);
insert into public.suppliers (id, tenant_id, name, email, is_active) values
  ('5f750000-0000-4000-8000-000000000021', '5f750000-0000-4000-8000-000000000001',
   'Repuestos Livianos', 'ventas@repuestos-livianos.example', true);
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, created_at) values
  ('5f750000-0000-4000-8000-000000000041', '5f750000-0000-4000-8000-000000000001',
   '5f750000-0000-4000-8000-000000000021', '52947', 204811, 'paid', now() - interval '12 hours');
insert into public.payment_methods (id, tenant_id, code, name, is_active, account_id) values
  ('5f750000-0000-4000-8000-000000000061', '5f750000-0000-4000-8000-000000000001', 'transfer-liviano', 'Transferencia', true,
   '5f750000-0000-4000-8000-000000000069');
insert into public.sales_invoices (id, tenant_id, invoice_number, total, balance, customer_id) values
  ('5f750000-0000-4000-8000-000000000071', '5f750000-0000-4000-8000-000000000001', 'V-L1', 45990, 0,
   '5f750000-0000-4000-8000-000000000011');
insert into public.sales_payments (id, tenant_id, invoice_id, amount, date, payment_method_id) values
  ('5f750000-0000-4000-8000-000000000081', '5f750000-0000-4000-8000-000000000001',
   '5f750000-0000-4000-8000-000000000071', 45990, now() - interval '20 hours', '5f750000-0000-4000-8000-000000000061');

insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('5f750000-0000-4000-8000-0000000000a1', '5f750000-0000-4000-8000-000000000001', 'gmail', 'taller@liviano.example', true),
  ('5f750000-0000-4000-8000-0000000000a2', '5f750000-0000-4000-8000-000000000001', 'gmail', 'apagada@liviano.example', false);

-- Todos los tipos de correo, en los dos sentidos, a tres edades (ayer, hace
-- 50 días, hace 130) y archivados o no: 228 correos. Cada uno en su hilo.
insert into public.mail_messages (
  tenant_id, mailbox_id, provider_message_id, provider_thread_id, direction, kind,
  from_address, subject, body_text, facts, received_at, archived_at, provider_read)
select '5f750000-0000-4000-8000-000000000001', '5f750000-0000-4000-8000-0000000000a1',
       k || '-' || d || '-' || age || '-' || arch, 'th-' || k || '-' || d || '-' || age || '-' || arch,
       d, k, 'alguien@inventado.example',
       -- Sólo el aviso de una reseña con su autor pide respuesta (20261231780000).
       case when k = 'review' then 'Alguien left a review for Taller Liviano' else 'Correo ' || k end,
       case when d = 'out' then 'Hola, ¿te acomoda retirarla el martes?'
            when k = 'claim' and age = 50 then 'Estamos revisando su caso.'
            else 'Le respondemos por su consulta.' end,
       case when d = 'out' then '{"to_party": {"type": "customer", "address": "cliente@inventado.example"}}'::jsonb
            when k = 'transfer' and age = 1 then '{"amount": "45990", "payer": "Camila Prueba"}'::jsonb
            when k = 'transfer' then '{"amount": "77777", "payer": "Nadie Inventado"}'::jsonb
            when k = 'supplier_invoice' and age = 1 then '{"folio": "52947"}'::jsonb
            when k in ('supplier_invoice', 'freight_invoice', 'service_invoice') then '{"folio": "99001"}'::jsonb
            else '{}'::jsonb end,
       now() - make_interval(days => age),
       case when arch = 'si' then now() - interval '1 hour' end,
       -- De los de hace 50 días, la mitad ya se leyó.
       (age = 50 and k < 'p')
  from unnest(array['customer', 'web_order', 'supplier_order', 'claim', 'supplier_invoice', 'freight_invoice',
                    'service_invoice', 'transfer', 'statement', 'bank', 'shipment', 'review', 'site', 'platform',
                    'security', 'promo', 'noise', 'own', 'other']) k,
       unnest(array['in', 'out']) d,
       unnest(array[1, 50, 130]) age,
       unnest(array['no', 'si']) arch;

-- Uno que una persona marcó como hecho, y la casilla apagada con un cliente
-- que no debe contarse.
update public.mail_messages set done_at = now(), done_by = '5f750000-0000-4000-8000-000000000091'
 where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'review-in-1-no';
insert into public.mail_messages (tenant_id, mailbox_id, provider_message_id, direction, kind, from_address, subject, received_at)
values ('5f750000-0000-4000-8000-000000000001', '5f750000-0000-4000-8000-0000000000a2',
        'apagada-cliente', 'in', 'customer', 'otro@inventado.example', 'En casilla apagada', now() - interval '2 hours');
insert into public.mail_message_links (tenant_id, message_id, record_type, record_id, is_primary, source, confidence)
select '5f750000-0000-4000-8000-000000000001', id, 'customer', '5f750000-0000-4000-8000-000000000011', true, 'person', 1
  from public.mail_messages
 where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'customer-in-1-no';

set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- 1. Qué correo puede pedir algo
-- ---------------------------------------------------------------------------
select is(
  (select count(*) from public.mail_messages m
    where m.tenant_id = '5f750000-0000-4000-8000-000000000001'
      and not public.mail_can_ask_internal(m.kind, m.direction)
      and coalesce((public.mail_message_state_internal(m.id)->>'actionable')::boolean, false)),
  0::bigint, 'a mail of a kind that cannot ask is never actionable');
select is(
  (select array_agg(distinct m.kind order by m.kind) from public.mail_messages m
    where m.tenant_id = '5f750000-0000-4000-8000-000000000001' and m.direction = 'in'
      and coalesce((public.mail_message_state_internal(m.id)->>'actionable')::boolean, false)),
  array['claim', 'customer', 'freight_invoice', 'review', 'security', 'service_invoice',
        'statement', 'supplier_invoice', 'transfer'],
  'and every kind that can ask does ask in this mail: the question is not wider than the rule');
select ok(
  (select count(*) from public.mail_messages m
    where m.tenant_id = '5f750000-0000-4000-8000-000000000001' and m.direction = 'out'
      and public.mail_message_state_internal(m.id)->>'action' = 'remind') > 0,
  'what we sent with a question waits for its answer');
select is(
  (select public.mail_message_state_internal(id)->>'done_text' from public.mail_messages
    where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'supplier_invoice-in-1-no'),
  'Ya registrada en Compras', 'an invoice already in Compras still reads as done');
select is(
  (select public.mail_message_state_internal(id)->>'done_text' from public.mail_messages
    where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'transfer-in-1-no'),
  'Ya registrado: pago de Camila Prueba', 'a transfer finds its payment by amount and name');
select is(
  (select public.mail_message_state_internal(id)->>'done' from public.mail_messages
    where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'transfer-in-50-no'),
  'false', 'and one without a payment stays pending');
select is(
  (select public.mail_message_state_internal(id) from public.mail_messages
    where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'promo-in-1-no'),
  '{"done": false, "actionable": false}'::jsonb, 'a promotion asks for nothing');
select is(
  (select public.mail_message_state_internal(id)->>'done_text' from public.mail_messages
    where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'review-in-1-no'),
  'Marcado como hecho', 'what a person marked as done says so');

-- ---------------------------------------------------------------------------
-- 2. El camino largo: el estado de todos y la regla como estaba escrita
-- ---------------------------------------------------------------------------
create temporary table long_way on commit drop as
select m.id, m.mailbox_id, m.received_at, s.st,
       (m.archived_at is null
        and m.received_at > now() - interval '45 days'
        and coalesce((s.st->>'actionable')::boolean, false)
        and not coalesce((s.st->>'done')::boolean, false)
        and case when s.st->>'action' = 'remind'
              then coalesce((s.st->>'overdue')::boolean, false)
                   or (m.direction = 'in' and m.read_at is null and not m.provider_read)
              else m.direction = 'in' end) as today,
       coalesce(m.archived_at is null
        and m.received_at > now() - interval '120 days'
        and s.st->>'action' = 'remind'
        and coalesce((s.st->>'actionable')::boolean, false)
        and not coalesce((s.st->>'done')::boolean, false), false) as waiting,
       (m.archived_at is not null or (m.kind = 'promo' and m.received_at < now() - interval '7 days')) as archived,
       (m.read_at is null and not m.provider_read and m.archived_at is null
        and m.direction = 'in' and m.kind not in ('promo', 'noise')) as unread,
       public.mail_state_matters_internal(m.kind, m.direction, m.received_at, m.archived_at) as matters
  from public.mail_messages m
  join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
 cross join lateral (select public.mail_message_state_internal(m.id) as st offset 0) s
 where m.tenant_id = '5f750000-0000-4000-8000-000000000001';
grant select on long_way to authenticated;

select ok((select count(*) filter (where today) > 5 and count(*) filter (where waiting) > 5
                  and count(*) filter (where archived) > 5 and count(*) filter (where unread) > 5
             from long_way),
  'the mail of this test has something in every list');
select is((select count(*) from long_way where (today or waiting) and not matters), 0::bigint,
  'a mail in Para hoy or Esperando is always one whose state gets computed');
select ok((select count(*) from long_way where not matters) > 150,
  'and most mail needs no state at all');

-- ---------------------------------------------------------------------------
-- 3. El contador y las listas dan lo mismo que el camino largo
-- ---------------------------------------------------------------------------
-- Cuántas veces se va a buscar un correo por su id lo cuenta Postgres mismo
-- (las lecturas por la llave en esta transacción). El cálculo del estado lee
-- su correo una vez, y otra más cuando la regla necesita el texto.
create temporary table state_calls on commit drop as
select pg_stat_get_xact_numscans('public.mail_messages_pkey'::regclass) as before,
       null::bigint as after, null::jsonb as counts;
grant select, update on state_calls to authenticated;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"5f750000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5f750000-0000-4000-8000-000000000091', true);

update state_calls set counts = public.mail_counts_v2();
update state_calls set after = pg_stat_get_xact_numscans('public.mail_messages_pkey'::regclass);

select is((select (counts->>'today')::bigint from state_calls),
  (select count(*) from long_way where today and received_at > now() - interval '120 days'),
  'Para hoy counts what the long way counts');
select is((select (counts->>'waiting')::bigint from state_calls),
  (select count(*) from long_way where waiting), 'Esperando too');
select is((select (counts->>'unread')::bigint from state_calls),
  (select count(*) from long_way where unread and received_at > now() - interval '120 days'), 'the unread too');
select is((select (counts->>'archived')::bigint from state_calls),
  (select count(*) from long_way where archived and received_at > now() - interval '120 days'), 'and the archived');
select ok(
  (select c.after - c.before between x.n and 2 * x.n and x.n > 20
     from state_calls c,
          (select count(*) as n from long_way where matters and received_at > now() - interval '120 days') x),
  'one count reads each mail that can ask once or twice, and no other mail (it read every mail three times)');

select is(
  (select array_agg((e->>'id')::uuid order by (e->>'id')::uuid)
     from jsonb_array_elements(public.mail_inbox_v2('today', null, null, 300)) e),
  (select array_agg(id order by id) from long_way where today),
  'the Para hoy list is the mail the long way finds');
select is(
  (select array_agg((e->>'id')::uuid order by (e->>'id')::uuid)
     from jsonb_array_elements(public.mail_inbox_v2('waiting', null, null, 300)) e),
  (select array_agg(id order by id) from long_way where waiting),
  'the Esperando list too');
select is(
  (select array_agg((e->>'id')::uuid order by (e->>'id')::uuid)
     from jsonb_array_elements(public.mail_inbox_v2('archived', null, null, 300)) e),
  (select array_agg(id order by id) from long_way where archived),
  'and the archived one');
select is(
  (select array_agg((e->>'id')::uuid order by (e->>'id')::uuid)
     from jsonb_array_elements(public.mail_inbox_v2('all', null, null, 300)) e),
  (select array_agg(id order by id) from long_way where not archived),
  'the inbox is everything that is not archived');
select ok(
  (select bool_and(not (e ? 'body_text')) and bool_and(e ? 'state') and bool_and(e ? 'subject')
     from jsonb_array_elements(public.mail_inbox_v2('today', null, null, 300)) e),
  'a list row carries its state and no body');
select ok(
  (select array_agg(e->>'received_at' order by ord) = array_agg(e->>'received_at' order by (e->>'received_at')::timestamptz desc, ord)
     from jsonb_array_elements(public.mail_inbox_v2('today', null, null, 300)) with ordinality as t(e, ord)),
  'newest first');
select is(
  (select public.mail_message_v1(id)->>'body_text' from long_way
    where id = (select id from public.mail_messages
                 where tenant_id = '5f750000-0000-4000-8000-000000000001' and provider_message_id = 'customer-in-1-no')),
  'Le respondemos por su consulta.', 'the detail does carry the body');
select is(
  (select jsonb_array_length(public.mail_record_messages_v1('customer', '5f750000-0000-4000-8000-000000000011'))),
  1, 'a record still lists its mail');
select is((public.mail_morning_summary_v1()->>'today')::bigint,
  (select count(*) from long_way where today),
  'the morning summary counts the same Para hoy');

reset role;

-- ---------------------------------------------------------------------------
-- 4. «Para hoy» no depende de cuánto correo llegó después
-- ---------------------------------------------------------------------------
-- La lista miraba «los últimos 400 correos»: con 450 promociones más nuevas
-- habría quedado vacía mientras su número seguía contando.
set local session_replication_role = replica;
insert into public.mail_messages (tenant_id, mailbox_id, provider_message_id, direction, kind, from_address, subject, received_at)
select '5f750000-0000-4000-8000-000000000001', '5f750000-0000-4000-8000-0000000000a1',
       'promo-nueva-' || n, 'in', 'promo', 'ofertas@inventado.example', 'Oferta ' || n, now() - make_interval(mins => n)
  from generate_series(1, 450) n;
set local session_replication_role = origin;

set local role authenticated;
select is(
  (select jsonb_array_length(public.mail_inbox_v2('today', null, null, 300))::bigint),
  (select count(*) from long_way where today),
  'with 450 newer promotions the Para hoy list still shows all of it');
select is((public.mail_counts_v2()->>'today')::bigint, (select count(*) from long_way where today),
  'and its number is still the list');
reset role;

-- ---------------------------------------------------------------------------
-- 5. La forma: una sola firma de cada regla, y nadie de afuera las corre
-- ---------------------------------------------------------------------------
select ok(to_regprocedure('public.mail_in_view_internal(text, public.mail_messages, jsonb)') is null
      and to_regprocedure('public.mail_message_json_internal(public.mail_messages, boolean)') is null,
  'the signatures that took the whole mail are gone');
select is(
  (select count(*) from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('mail_can_ask_internal', 'mail_state_matters_internal', 'mail_in_view_internal')
      and p.prolang = (select oid from pg_language where lanname = 'sql')
      and p.proconfig is null and not p.prosecdef),
  3::bigint,
  'the three rule functions can be inlined into the query that calls them (plain SQL, no SET, no definer)');
select ok(
  not has_function_privilege('authenticated', 'public.mail_can_ask_internal(text, text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_state_matters_internal(text, text, timestamptz, timestamptz)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_in_view_internal(text, text, text, timestamptz, timestamptz, boolean, jsonb)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_message_json_internal(uuid, boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_message_state_internal(uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mail_counts_v2(text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_counts_v2(text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_inbox_v2(text, text, text, integer, timestamptz, text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_message_v1(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_record_messages_v1(text, uuid)', 'EXECUTE'),
  'the rules stay internal and the four reads stay the staff''s');

select * from finish();
rollback;
