-- Citar registros en el asistente (20261223010000).
begin;

select no_plan();

select ok(not exists (
  select 1 from unnest(array[
    'public.assistant_reference_rows_internal_v1(uuid,jsonb,jsonb)',
    'public.assistant_references_numbered_internal_v1(uuid,jsonb,text,text)',
    'public.assistant_reference_facts_internal_v1(uuid,jsonb,text,uuid)']) fn
  cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
  where has_function_privilege(role_name, fn, 'EXECUTE')),
  'nobody reaches the pieces that take a shop as an argument');
select ok(has_function_privilege('authenticated',
    'public.assistant_reference_search_v1(text,jsonb,integer,text)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.assistant_turn_references_v1(uuid,jsonb)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_reference_search_v1(text,jsonb,integer,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_turn_references_v1(uuid,jsonb)', 'EXECUTE'),
  'only who is signed in searches and cites');

select is(public.assistant_document_key_internal_v1(written), 'PG-764', written || ' is PG-764')
  from unnest(array['PG-00764', 'pg 764', 'PG764', 'pg-764']) written;
select is(public.assistant_document_key_internal_v1('COT-26-00001'), 'COT-26-1', 'a dated number keeps its year');

insert into public.tenants(id, shop_name, owner_email) values
('c1700000-0000-4000-8000-000000000001', 'Citas A', 'cites-a@example.invalid'),
('c1700000-0000-4000-8000-000000000002', 'Citas B', 'cites-b@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
('c1700000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
 'cites-admin@example.invalid', '', now(), '{}', '{}', now(), now()),
('c1700000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
 'cites-mechanic@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions) values
('c1700000-0000-4000-8000-000000000011', 'c1700000-0000-4000-8000-000000000001', 'admin', '{}'),
('c1700000-0000-4000-8000-000000000012', 'c1700000-0000-4000-8000-000000000001', 'mechanic', '{}');

insert into public.customers(id, tenant_id, name) values
('c1700000-0000-4000-8000-000000000021', 'c1700000-0000-4000-8000-000000000001', 'Rosalía Inventada'),
('c1700000-0000-4000-8000-000000000022', 'c1700000-0000-4000-8000-000000000002', 'Rosalía Ajena');
insert into public.mechanic_jobs(id, tenant_id, customer_id, job_number, client_request) values
('c1700000-0000-4000-8000-000000000031', 'c1700000-0000-4000-8000-000000000001',
 'c1700000-0000-4000-8000-000000000021', 'PG-0987654', 'Suena la caja'),
('c1700000-0000-4000-8000-000000000032', 'c1700000-0000-4000-8000-000000000002',
 'c1700000-0000-4000-8000-000000000022', 'PG-0987655', 'De otro taller');
insert into public.sales_invoices(id, tenant_id, customer_id, customer_name, invoice_number,
  status, date, subtotal, iva_amount, total, items) values
('c1700000-0000-4000-8000-000000000041', 'c1700000-0000-4000-8000-000000000001',
 'c1700000-0000-4000-8000-000000000021', 'Rosalía Inventada', 'FV-0987601',
 'draft', now(), 1000, 190, 1190, '[]');
insert into public.customer_quotes(id, tenant_id, quote_number, customer_name, status,
  source, request_idempotency_key, customer_email, notify_email, notify_whatsapp) values
('c1700000-0000-4000-8000-000000000051', 'c1700000-0000-4000-8000-000000000001',
 'COT-26-98765', 'Rosalía Inventada', 'confirming', 'staff', 'cites-quote-1',
 'rosalia@example.invalid', true, false);

insert into public.purchase_invoices(id, tenant_id, invoice_number, supplier_name, status, date,
  subtotal, iva_amount, total, items) values
('c1700000-0000-4000-8000-000000000061', 'c1700000-0000-4000-8000-000000000001', '987601',
 'Proveedor Inventado', 'draft', now(), 1000, 190, 1190, '[]');
insert into public.customers(id, tenant_id, name, phone) values
('c1700000-0000-4000-8000-000000000023', 'c1700000-0000-4000-8000-000000000001',
 'Teléfono Parecido', '+56998760155');

insert into public.expenses(id, tenant_id, expense_number, supplier_name, issue_date,
  subtotal, tax_amount, total_amount) values
('c1700000-0000-4000-8000-000000000071', 'c1700000-0000-4000-8000-000000000001',
 'GTO-0987602', 'Arriendo Inventado',
 -- Hoy, como lo guarda un formulario: sólo el día, a medianoche UTC.
 (now() at time zone 'America/Santiago')::date::timestamp at time zone 'UTC', 1000, 0, 1000);
-- Sin sus líneas un pedido web no se factura; aquí sólo importa su número.
set local session_replication_role = replica;
insert into public.online_orders(id, tenant_id, order_number, customer_name, customer_email,
  subtotal, tax_amount, total, is_test) values
('c1700000-0000-4000-8000-000000000081', 'c1700000-0000-4000-8000-000000000001',
 'WEB-26-987603', 'Pedido Inventado', 'pedido@example.invalid', 1000, 190, 1190, true);
set local session_replication_role = origin;
create function pg_temp.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user::text, true);
end $$;
create function pg_temp.kinds(p_answer jsonb) returns text language sql as $$
  select string_agg(item ->> 'label', ' | ' order by ordinality)
    from jsonb_array_elements(p_answer -> 'items') with ordinality t(item, ordinality) $$;

select pg_temp.act_as('c1700000-0000-4000-8000-000000000011');
set local role authenticated;

select is(public.assistant_reference_search_v1('987654') #>> '{items,0,label}',
  'Trabajo PG-0987654', 'the bare number finds the job');
select is(pg_temp.kinds(public.assistant_reference_search_v1('987601')),
  'Factura FV-0987601 | Compra 987601 | Cliente Teléfono Parecido',
  'the exact number goes first in every kind, before a phone that contains it');
select is(public.assistant_reference_search_v1('#pg-987654') #>> '{items,0,id}',
  'c1700000-0000-4000-8000-000000000031', 'the code without its zeros finds the job');
select is(jsonb_array_length(public.assistant_reference_search_v1('987655') -> 'items'), 0,
  'the number of another shop finds nothing');
select matches(pg_temp.kinds(public.assistant_reference_search_v1('rosalia')),
  'Trabajo PG-0987654.*Cliente Rosalía Inventada.*Factura FV-0987601.*Cotización COT-26-98765',
  'a name without its accent brings what belongs to that person');
select matches(pg_temp.kinds(public.assistant_reference_search_v1('rosalai')),
  'Cliente Rosalía Inventada', 'two letters swapped still find it');
select is(public.assistant_reference_search_v1('',
  '[{"kind":"salesInvoice","id":"c1700000-0000-4000-8000-000000000041"}]') #>> '{items,0,group}',
  'open', 'what is open goes first');
select is((select count(*) from jsonb_array_elements(public.assistant_reference_search_v1('',
  '[{"kind":"salesInvoice","id":"c1700000-0000-4000-8000-000000000041"}]') -> 'items') item
  where item ->> 'id' = 'c1700000-0000-4000-8000-000000000041'), 1::bigint,
  'and it is not repeated among the recent ones');
select is((select count(*) from jsonb_array_elements(public.assistant_reference_search_v1('',
  '[{"kind":"workshopJob","id":"c1700000-0000-4000-8000-000000000032"}]') -> 'items') item
  where item ->> 'group' = 'open'), 0::bigint, 'a job of another shop is not offered as open');
-- La palabra de antes del «#» decide qué va primero, igual que en el mensaje.
select is(pg_temp.kinds(public.assistant_reference_search_v1('987601', '[]', 6, 'mira la compra ')),
  'Compra 987601 | Factura FV-0987601 | Cliente Teléfono Parecido',
  'after «compra #» the purchase goes first, and the rest is still there');
select is(public.assistant_reference_search_v1('987601', '[]', 6, 'la Factura n° ') #>> '{items,0,label}',
  'Factura FV-0987601', 'the word counts with «n°» in between');
select is(public.assistant_reference_search_v1('cliente rosalia') #>> '{items,0,label}',
  'Cliente Rosalía Inventada', 'and also when it is written after the «#»');
select is((select string_agg(distinct (item ->> 'kind' = 'customer')::text || ' ' || (item ->> 'group'), ' | ')
    from jsonb_array_elements(public.assistant_reference_search_v1('',
      '[{"kind":"salesInvoice","id":"c1700000-0000-4000-8000-000000000041"}]', 6, 'el cliente ') -> 'items') item),
  'false other | true recent', 'after «cliente #» come the recent customers and the rest goes apart');
select is(public.assistant_reference_search_v1('', '[{"kind":"workshopJob","id":"c1700000-0000-4000-8000-000000000031"}]',
    6, 'la factura ') #>> '{items,0,kind}', 'salesInvoice',
  'Enter after «factura #» never takes the open job');
select throws_ok($$select public.assistant_reference_search_v1('', '[{"kind":"payroll","id":"c1700000-0000-4000-8000-000000000041"}]')$$,
  '22023', null, 'an unknown kind is refused');

create temp table first_run as select public.assistant_begin_run_v1(
  'c1700000-0000-4000-8000-000000000101', repeat('a', 64),
  'mira la Factura FV-0987601 y el #987654', 'fast', null, 5, 8, 2048,
  'ai-agent-gateway-v1', 110) payload;
create temp table first_turn as select public.assistant_turn_references_v1(
  (select (payload ->> 'runId')::uuid from first_run),
  '[{"kind":"salesInvoice","id":"c1700000-0000-4000-8000-000000000041"}]') payload;
select is((select string_agg((item ->> 'source') || ' ' || (item ->> 'label'), ' | ' order by n)
    from first_turn, jsonb_array_elements(payload -> 'items') with ordinality t(item, n)),
  'cited Factura FV-0987601 | named Trabajo PG-0987654',
  'the chosen record goes first and the written number is found, each once');
select is((select (payload #>> '{items,0,facts,total}')::numeric from first_turn), 1190::numeric,
  'the cited record brings what it says today');
select ok((select payload::text !~ 'phone|email' from first_turn), 'without contact data');
select lives_ok(format($$select public.assistant_turn_references_v1(%L,
  '[{"kind":"salesInvoice","id":"c1700000-0000-4000-8000-000000000041"}]')$$,
  (select payload ->> 'runId' from first_run)), 'repeating the same turn changes nothing');
select throws_ok(format($$select public.assistant_turn_references_v1(%L,
  '[{"kind":"customer","id":"c1700000-0000-4000-8000-000000000021"}]')$$,
  (select payload ->> 'runId' from first_run)), '22023', null,
  'other references cannot replace the ones of the message');
select throws_ok(format($$select public.assistant_turn_references_v1(%L, (
  select jsonb_agg(jsonb_build_object('kind', 'customer', 'id', gen_random_uuid()))
    from generate_series(1, 9)))$$, (select payload ->> 'runId' from first_run)),
  '22023', null, 'nine references in one message are refused');

-- «compra #987601» es la compra aunque haya una factura con ese número, y lo que
-- sigue con «y» es de la misma clase.
reset role;
create temp table first_message as
  select message.id, message.content, message.record_refs from public.assistant_messages message
   where message.id = (select request_message_id from public.assistant_runs
     where id = (select (payload ->> 'runId')::uuid from first_run));
update public.assistant_messages set record_refs = '[]',
  content = 'llegaron las compras n° #987601 y #987602, y la factura #987601?'
 where id = (select id from first_message);
set local role authenticated;
select is((select string_agg((item ->> 'source') || ' ' || (item ->> 'label'), ' | ' order by n)
    from jsonb_array_elements(public.assistant_turn_references_v1(
      (select (payload ->> 'runId')::uuid from first_run)) -> 'items') with ordinality t(item, n)),
  'named Compra 987601 | named Factura FV-0987601',
  'the word before each number says which record it is');
reset role;
update public.assistant_messages message
   set content = first_message.content, record_refs = first_message.record_refs
  from first_message where message.id = first_message.id;
set local role authenticated;

-- Preguntar por los gastos dice el mismo día que citar uno.
select is(public.assistant_list_recent_expenses_v1('GTO-0987602', 1, 'any', 'any', 'any', 5)
    #>> '{items,0,issueDate}', (now() at time zone 'America/Santiago')::date::text,
  'an expense dated today is one of the expenses of today');

-- Un pedido web de prueba no aparece por su puro número, sí por su código.
select is(jsonb_array_length(public.assistant_reference_search_v1('987603') -> 'items'), 0,
  'the bare number does not bring a test order');
select is(public.assistant_reference_search_v1('web-26-987603') #>> '{items,0,id}',
  'c1700000-0000-4000-8000-000000000081', 'its whole code does');

-- Los números que nombra una respuesta: sólo se tocan los que son de verdad un
-- documento de este taller (20261229235700).
reset role;
update public.expenses set document_number = '583'
 where id = 'c1700000-0000-4000-8000-000000000071';
set local role authenticated;
create function pg_temp.named(p_names text[]) returns text language sql as $$
  select string_agg((item ->> 'name') || ' = ' || (item ->> 'kind') || ' ' || right(item ->> 'id', 2), ' | '
                    order by item ->> 'name' collate "C")
    from jsonb_array_elements(public.assistant_named_documents_v1(p_names) -> 'items') item $$;
select is(pg_temp.named(array['GTO-0987602', 'compra 987601', 'factura 583', 'PG-0987654',
    'FV-0987601', 'factura 999', 'PG-0987655', 'GTO-0987602']),
  'FV-0987601 = salesInvoice 41 | GTO-0987602 = expense 71 | PG-0987654 = workshopJob 31'
  || ' | compra 987601 = purchaseInvoice 61 | factura 583 = expense 71',
  'each number opens its own record, and one of another shop or that does not exist opens nothing');
reset role;
insert into public.expenses(id, tenant_id, expense_number, supplier_name, issue_date,
  subtotal, tax_amount, total_amount, document_number) values
('c1700000-0000-4000-8000-000000000072', 'c1700000-0000-4000-8000-000000000001',
 'GTO-0987603', 'Otro Inventado', now(), 1000, 0, 1000, '583');
set local role authenticated;
select is(pg_temp.named(array['factura 583']), null, 'with two possible ones none is opened');
select throws_ok($$select public.assistant_named_documents_v1(
  (select array_agg('GTO-' || lpad(n::text, 5, '0')) from generate_series(1, 61) n))$$,
  '22023', null, 'sixty-one names at once are refused');

-- El turno siguiente recuerda lo citado, y una cita ajena vuelve sin datos.
reset role;
update public.assistant_runs set status = 'succeeded', completed_at = now()
 where id = (select (payload ->> 'runId')::uuid from first_run);
delete from public.assistant_run_leases
 where run_id = (select (payload ->> 'runId')::uuid from first_run);
set local role authenticated;
create temp table second_run as select public.assistant_begin_run_v1(
  'c1700000-0000-4000-8000-000000000102', repeat('b', 64), 'y esa factura?', 'fast',
  (select (payload ->> 'threadId')::uuid from first_run), 5, 8, 2048,
  'ai-agent-gateway-v1', 110) payload;
create temp table second_turn as select public.assistant_turn_references_v1(
  (select (payload ->> 'runId')::uuid from second_run),
  '[{"kind":"workshopJob","id":"c1700000-0000-4000-8000-000000000032"}]') payload;
select is((select string_agg((item ->> 'source') || ' ' || coalesce(item ->> 'label', '-'), ' | ' order by n)
    from second_turn, jsonb_array_elements(payload -> 'items') with ordinality t(item, n)),
  'cited - | earlier Factura FV-0987601 | earlier Trabajo PG-0987654',
  'the next turn still knows what was cited');
select is((select payload #> '{items,0,facts}' from second_turn), 'null'::jsonb,
  'a record of another shop says nothing');

-- Quien trabaja en el taller no ve ventas en el asistente: tampoco las cita.
reset role;
select pg_temp.act_as('c1700000-0000-4000-8000-000000000012');
set local role authenticated;
select is(public.assistant_reference_search_v1('987654') #>> '{items,0,label}',
  'Trabajo PG-0987654', 'a mechanic finds the job');
select ok(coalesce(pg_temp.kinds(public.assistant_reference_search_v1('rosalia')), '')
  !~ 'Factura|Cotización', 'but neither its invoice nor its quote');
select throws_ok(format($$select public.assistant_turn_references_v1(%L)$$,
  (select payload ->> 'runId' from second_run)), '42501', null,
  'the run of another person is out of reach');
reset role;

-- Las fechas llegan como las diría el taller, nunca en UTC.
select is(public.assistant_reference_facts_internal_v1('c1700000-0000-4000-8000-000000000001',
    '["ai.read.accounting"]', 'expense', 'c1700000-0000-4000-8000-000000000071') ->> 'date',
  (now() at time zone 'America/Santiago')::date::text,
  'a document that only keeps the day tells that day, not the day before');
select is(public.assistant_moment_internal_v1('c1700000-0000-4000-8000-000000000001', moment),
    told, moment || ' is ' || coalesce(told, 'nothing'))
  from (values ('2026-12-22 17:40:23+00'::timestamptz, '2026-12-22 14:40'),
               ('2026-12-23 02:30+00'::timestamptz, '2026-12-22 23:30'),
               ('2026-12-05 03:00+00'::timestamptz, '2026-12-05'),
               ('2026-07-05 04:00+00'::timestamptz, '2026-07-05'),
               (null::timestamptz, null)) t(moment, told);
select ok(not exists (
  select 1 from unnest(array[
    'public.assistant_moment_internal_v1(uuid,timestamptz)',
    'public.assistant_documents_numbered_internal_v1(uuid,jsonb,text,text)']) fn
  cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
  where has_function_privilege(role_name, fn, 'EXECUTE')),
  'nobody reaches the two new pieces');

select * from finish();
rollback;
