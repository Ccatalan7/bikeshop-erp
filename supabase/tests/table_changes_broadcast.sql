begin;

select no_plan();

-- Los avisos de cambios por Broadcast (20261204090000). El 2026-12-04
-- realtime.list_changes era el 35,5 % del tiempo de la base: mientras exista
-- una suscripción a postgres_changes, Realtime pregunta 96 veces por minuto
-- qué cambió, con el taller cerrado y sin una fila escrita. Cada tabla que la
-- app muestra en vivo avisa ahora ella misma «cambió esta fila» por un tema
-- privado de la tienda; lo que viaja es el id, nunca el contenido.
--
-- La copia de la forma de producción no trae el esquema realtime: ahí
-- realtime.send es un doble que guarda lo enviado. Donde existe el de verdad
-- se lee realtime.messages (y lleva un `id` de más, por eso se comparan
-- claves y no el mensaje entero).

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

do $setup$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then
    create schema if not exists realtime;
    create table realtime.table_changes_test_sent (
      n bigint generated always as identity,
      payload jsonb, event text, topic text, private boolean
    );
    create function realtime.send(payload jsonb, event text, topic text, private boolean default true)
    returns void
    language sql
    as $send$
      insert into realtime.table_changes_test_sent (payload, event, topic, private)
      values ($1, $2, $3, $4)
    $send$;
    create temp view sent as
      select s.n, s.payload, s.event, s.topic, s.private
        from realtime.table_changes_test_sent s
       where s.topic like '%table-changes:7ab1e000-%';
  else
    begin
      execute format(
        'create table realtime.%I partition of realtime.messages for values from (%L) to (%L)',
        'messages_table_changes_test_' || pg_backend_pid()::text,
        date_trunc('day', current_timestamp),
        date_trunc('day', current_timestamp) + interval '1 day');
    exception
      when duplicate_table or invalid_object_definition then null;
    end;
    create temp view sent as
      select row_number() over (order by m.inserted_at, m.id) as n,
             m.payload, m.event, m.topic, m.private
        from realtime.messages m
       where m.topic like '%table-changes:7ab1e000-%';
  end if;
end
$setup$;

create function pg_temp.last_sent()
returns table (topic text, event text, private boolean, tbl text, operation text, n bigint, changed jsonb)
language sql
as $$
  select s.topic, s.event, s.private, s.payload ->> 'table', s.payload ->> 'operation',
         (s.payload ->> 'count')::bigint, s.payload -> 'rows'
    from sent s
   order by s.n desc
   limit 1
$$;

create function pg_temp.sent_count()
returns bigint
language sql
as $$ select count(*) from sent $$;

-- ── Cada tabla que la app escucha avisa por los tres caminos ────────────────

create temp table expected (table_name text primary key, routing text[]);
insert into expected values
  ('mechanic_jobs', '{}'), ('mechanic_job_bikes', '{job_id}'), ('mechanic_job_tasks', '{job_id}'),
  ('job_statuses', '{}'), ('sales_invoices', '{}'), ('sales_payments', '{invoice_id}'),
  ('customers', '{}'), ('stock_movements', '{product_id}'), ('stock_adjustments', '{product_id}'),
  ('email_push_subscriptions', '{user:user_id}'), ('purchase_invoices', '{}'),
  ('purchase_payments', '{invoice_id}'), ('purchase_receipts', '{}'),
  ('purchase_receipt_resolution_allocations', '{}'), ('purchase_credit_notes', '{}'),
  ('products', '{parent_set_id}'), ('smart_purchase_list', '{product_id}'),
  ('smart_tasks', '{user:assigned_to}'), ('online_orders', '{}'),
  ('message_reactions', '{conversation_id,message_id}');

select is(
  (select count(*)::integer
     from expected e
    cross join (values ('insert', 4), ('update', 16), ('delete', 8)) ev(name, bit)
     join pg_trigger t
       on t.tgrelid = to_regclass('public.' || quote_ident(e.table_name))
      and t.tgname = 'table_changes_broadcast_' || ev.name
    where not t.tgisinternal
      and t.tgenabled = 'O'
      and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure
      and t.tgtype & 1 = 0                      -- por sentencia
      and t.tgtype & 2 = 0                      -- después
      and t.tgtype & ev.bit = ev.bit
      and t.tgtype & (4 + 8 + 16) = ev.bit      -- un solo evento
      and coalesce(t.tgnewtable, t.tgoldtable) = 'changed_rows'
      and t.tgnargs = cardinality(e.routing)),
  60, 'the 20 tables the app listens to say their changes on insert, update and delete');

select is(
  (select coalesce(array_agg(e.table_name order by e.table_name), '{}')
     from expected e
     join pg_trigger t
       on t.tgrelid = to_regclass('public.' || quote_ident(e.table_name))
      and t.tgname = 'table_changes_broadcast_insert'
    where array(select part
                  from unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) part
                 where part <> '') is distinct from e.routing),
  '{}'::text[], 'each with the routing columns its listeners filter by');

select ok(
  (select bool_and(not has_function_privilege(r.role, 'public.broadcast_table_changes()', 'execute'))
     from (values ('anon'), ('authenticated'), ('service_role')) r(role)),
  'nobody calls the function from outside');

-- ── Qué se avisa ────────────────────────────────────────────────────────────

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('7ab1e000-0000-4000-8000-000000000001', 'Tienda de los avisos', 'avisos@example.invalid',
   'America/Santiago', true),
  ('7ab1e000-0000-4000-8000-000000000002', 'Otra tienda', 'otra@example.invalid',
   'America/Santiago', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
  ('7ab1e000-0000-4000-8000-0000000000f1', 'authenticated', 'authenticated',
   'avisos-uno@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('7ab1e000-0000-4000-8000-0000000000f2', 'authenticated', 'authenticated',
   'avisos-dos@example.invalid', '', now(), '{}', '{}', now(), now());

insert into public.conversations (id, tenant_id, type, counterparty_type, channel)
values ('7ab1e000-0000-4000-8000-0000000000a1', '7ab1e000-0000-4000-8000-000000000001',
        'support', 'customer', 'whatsapp');
insert into public.messages (id, tenant_id, conversation_id, content)
values ('7ab1e000-0000-4000-8000-0000000000b1', '7ab1e000-0000-4000-8000-000000000001',
        '7ab1e000-0000-4000-8000-0000000000a1', 'Texto que no debe viajar');

set local session_replication_role = origin;

-- The broadcast triggers alone: what the other triggers of each table do is
-- theirs and has its own tests.
alter table public.customers disable trigger user;
alter table public.customers enable trigger table_changes_broadcast_insert;
alter table public.customers enable trigger table_changes_broadcast_update;
alter table public.customers enable trigger table_changes_broadcast_delete;
alter table public.message_reactions disable trigger user;
alter table public.message_reactions enable trigger table_changes_broadcast_insert;
alter table public.message_reactions enable trigger table_changes_broadcast_delete;
alter table public.smart_tasks disable trigger user;
alter table public.smart_tasks enable trigger table_changes_broadcast_insert;
alter table public.smart_tasks enable trigger table_changes_broadcast_update;

insert into public.customers (id, tenant_id, name)
values
  ('7ab1e000-0000-4000-8000-0000000000c1', '7ab1e000-0000-4000-8000-000000000001', 'Clienta Secreta Uno'),
  ('7ab1e000-0000-4000-8000-0000000000c2', '7ab1e000-0000-4000-8000-000000000001', 'Cliente Secreto Dos'),
  ('7ab1e000-0000-4000-8000-0000000000c3', '7ab1e000-0000-4000-8000-000000000002', 'Cliente De La Otra');

select is(pg_temp.sent_count(), 2::bigint, 'one statement over two shops is one message per shop');
select results_eq(
  $q$
    select s.topic, s.event, s.private, s.payload ->> 'table', s.payload ->> 'operation',
           (s.payload ->> 'count')::integer,
           array(select r ->> 'id' from jsonb_array_elements(s.payload -> 'rows') r order by 1)
      from sent s order by s.topic
  $q$,
  $q$
    values
      ('table-changes:7ab1e000-0000-4000-8000-000000000001', 'changed', true, 'customers', 'insert', 2,
       array['7ab1e000-0000-4000-8000-0000000000c1', '7ab1e000-0000-4000-8000-0000000000c2']),
      ('table-changes:7ab1e000-0000-4000-8000-000000000002', 'changed', true, 'customers', 'insert', 1,
       array['7ab1e000-0000-4000-8000-0000000000c3'])
  $q$,
  'each to its own private topic, with the table, the operation and the ids');

select is(
  (select array_agg(distinct k order by k)
     from sent s, jsonb_array_elements(s.payload -> 'rows') r, jsonb_object_keys(r) k),
  array['id'], 'a row travels as its id and nothing else');
select ok(
  not exists (select 1 from sent s where s.payload::text ilike '%secret%' or s.payload::text ilike '%otra%'),
  'no content travels: the listener reads the row again under its own RLS');

update public.customers set name = 'Clienta Secreta Uno (editada)'
 where id = '7ab1e000-0000-4000-8000-0000000000c1';
select results_eq(
  $q$ select topic, tbl, operation, n, changed from pg_temp.last_sent() $q$,
  $q$ values ('table-changes:7ab1e000-0000-4000-8000-000000000001', 'customers', 'update', 1::bigint,
              '[{"id": "7ab1e000-0000-4000-8000-0000000000c1"}]'::jsonb) $q$,
  'an update says which row');

create temp table before_nothing as select pg_temp.sent_count() as n;
update public.customers set name = name where id = '7ab1e000-0000-4000-8000-0000000000ff';
select is(pg_temp.sent_count(), (select n from before_nothing),
  'a statement that changes no row says nothing');

delete from public.customers where id = '7ab1e000-0000-4000-8000-0000000000c3';
select results_eq(
  $q$ select topic, tbl, operation, n, changed from pg_temp.last_sent() $q$,
  $q$ values ('table-changes:7ab1e000-0000-4000-8000-000000000002', 'customers', 'delete', 1::bigint,
              '[{"id": "7ab1e000-0000-4000-8000-0000000000c3"}]'::jsonb) $q$,
  'a delete says which row is gone');

-- ── Columnas de ruta ────────────────────────────────────────────────────────

insert into public.message_reactions (id, tenant_id, message_id, conversation_id, emoji, reactor_wa_id)
values ('7ab1e000-0000-4000-8000-0000000000d1', '7ab1e000-0000-4000-8000-000000000001',
        '7ab1e000-0000-4000-8000-0000000000b1', '7ab1e000-0000-4000-8000-0000000000a1',
        '👍', '56900000000');
select results_eq(
  $q$ select tbl, operation, changed from pg_temp.last_sent() $q$,
  $q$ values ('message_reactions', 'insert',
              '[{"id": "7ab1e000-0000-4000-8000-0000000000d1",
                 "message_id": "7ab1e000-0000-4000-8000-0000000000b1",
                 "conversation_id": "7ab1e000-0000-4000-8000-0000000000a1"}]'::jsonb) $q$,
  'a reaction says its conversation and its message, so only that chat reads it again');
select ok(
  not exists (select 1 from sent s where s.payload::text like '%👍%' or s.payload::text like '%56900000000%'),
  'and not the emoji nor who reacted');

delete from public.message_reactions where id = '7ab1e000-0000-4000-8000-0000000000d1';
select is(
  (select changed -> 0 ->> 'conversation_id' from pg_temp.last_sent()),
  '7ab1e000-0000-4000-8000-0000000000a1',
  'a deleted row still says where it was');

-- ── El tema propio de una persona ───────────────────────────────────────────
-- El portal del trabajador entra sin perfil de tienda: no puede unirse al tema
-- de la tienda, así que lo suyo le llega además a su propio tema.

insert into public.smart_tasks (id, tenant_id, title, assigned_to)
values
  ('7ab1e000-0000-4000-8000-0000000000e1', '7ab1e000-0000-4000-8000-000000000001',
   'Tarea con nombre que no viaja', '7ab1e000-0000-4000-8000-0000000000f1'),
  ('7ab1e000-0000-4000-8000-0000000000e2', '7ab1e000-0000-4000-8000-000000000001',
   'Tarea de nadie', null);
select results_eq(
  $q$
    select s.topic, (s.payload ->> 'count')::integer, s.payload -> 'rows'
      from sent s
     where s.payload ->> 'table' = 'smart_tasks' and s.payload ->> 'operation' = 'insert'
     order by s.topic
  $q$,
  $q$
    values
      ('my-table-changes:7ab1e000-0000-4000-8000-0000000000f1', 1,
       '[{"id": "7ab1e000-0000-4000-8000-0000000000e1",
          "assigned_to": "7ab1e000-0000-4000-8000-0000000000f1"}]'::jsonb),
      ('table-changes:7ab1e000-0000-4000-8000-000000000001', 2,
       '[{"id": "7ab1e000-0000-4000-8000-0000000000e1",
          "assigned_to": "7ab1e000-0000-4000-8000-0000000000f1"},
         {"id": "7ab1e000-0000-4000-8000-0000000000e2", "assigned_to": null}]'::jsonb)
  $q$,
  'a task goes to the shop''s topic and, when it is someone''s, to that person''s own topic');

update public.smart_tasks set assigned_to = '7ab1e000-0000-4000-8000-0000000000f2'
 where id = '7ab1e000-0000-4000-8000-0000000000e2';
select is(
  (select array_agg(s.topic order by s.topic)
     from sent s
    where s.payload ->> 'table' = 'smart_tasks' and s.payload ->> 'operation' = 'update'),
  array['my-table-changes:7ab1e000-0000-4000-8000-0000000000f2',
        'table-changes:7ab1e000-0000-4000-8000-000000000001'],
  'a task handed to someone tells that person');
select ok(
  not exists (select 1 from sent s where s.payload::text ilike '%nombre que no viaja%'),
  'still without its content');

-- A routing column that no longer exists must not break the write.
create trigger table_changes_test_missing_column
  after insert on public.customers
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes('no_such_column');
alter table public.customers disable trigger table_changes_broadcast_insert;
select lives_ok(
  $q$ insert into public.customers (id, tenant_id, name)
      values ('7ab1e000-0000-4000-8000-0000000000c4', '7ab1e000-0000-4000-8000-000000000001', 'Otro') $q$,
  'a routing column that does not exist does not break the write');
select is(
  (select changed from pg_temp.last_sent()),
  '[{"id": "7ab1e000-0000-4000-8000-0000000000c4", "no_such_column": null}]'::jsonb,
  'it reads as null');
drop trigger table_changes_test_missing_column on public.customers;
alter table public.customers enable trigger table_changes_broadcast_insert;

-- ── Muchas filas de una vez ─────────────────────────────────────────────────

insert into public.customers (id, tenant_id, name)
select gen_random_uuid(), '7ab1e000-0000-4000-8000-000000000001', 'Carga ' || n
  from generate_series(1, 50) as n;
select is(
  (select array[n, jsonb_array_length(changed)] from pg_temp.last_sent()),
  array[50, 50]::bigint[], 'fifty rows travel as fifty ids');

create temp table before_bulk as select pg_temp.sent_count() as n;
insert into public.customers (id, tenant_id, name)
select gen_random_uuid(), '7ab1e000-0000-4000-8000-000000000001', 'Carga grande ' || n
  from generate_series(1, 51) as n;
select is(pg_temp.sent_count(), (select n + 1 from before_bulk), 'more than fifty is still one message');
select results_eq(
  $q$ select tbl, operation, n, jsonb_typeof(changed) from pg_temp.last_sent() $q$,
  $q$ values ('customers', 'insert', 51::bigint, 'null') $q$,
  'that says only how many: the listener reloads what it shows');

update public.customers set name = name || '.'
 where tenant_id = '7ab1e000-0000-4000-8000-000000000001';
select results_eq(
  $q$ select tbl, operation, n > 100, jsonb_typeof(changed) from pg_temp.last_sent() $q$,
  $q$ values ('customers', 'update', true, 'null') $q$,
  'and so does a statement that rewrites the whole table');

select * from finish();

rollback;
