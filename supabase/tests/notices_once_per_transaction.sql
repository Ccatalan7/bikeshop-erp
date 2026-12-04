begin;

select no_plan();

-- Un aviso por cambio y por transacción (20261204130000). El 2026-12-04, con
-- el ERP ya escuchando los avisos de la base, un solo guardado de un trabajo
-- del taller (una transacción de 455 ms) mandó diez avisos: seis «cambió este
-- trabajo» y cuatro «cambió esta bici del trabajo», de un trabajo y una bici.
-- Un mensaje de WhatsApp mandó doce, diez de ellos «cambió esta
-- conversación». Cada aviso hace que cada ERP abierto relea la fila con sus
-- proyecciones. Realtime entrega lo de una transacción cuando confirma, todo
-- junto, y quien escucha lee la fila como quedó: el segundo aviso igual no
-- dice nada nuevo.
--
-- La copia de la forma de producción no trae el esquema realtime: ahí
-- realtime.send es un doble que guarda lo enviado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

do $setup$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then
    create schema if not exists realtime;
    create table realtime.notices_once_test_sent (
      n bigint generated always as identity,
      payload jsonb, event text, topic text, private boolean
    );
    create function realtime.send(payload jsonb, event text, topic text, private boolean default true)
    returns void
    language sql
    as $send$
      insert into realtime.notices_once_test_sent (payload, event, topic, private)
      values ($1, $2, $3, $4)
    $send$;
    create temp view sent as
      select s.n, s.payload, s.event, s.topic
        from realtime.notices_once_test_sent s
       where s.topic like '%0ce00000-%';
  else
    begin
      execute format(
        'create table realtime.%I partition of realtime.messages for values from (%L) to (%L)',
        'messages_notices_once_test_' || pg_backend_pid()::text,
        date_trunc('day', current_timestamp),
        date_trunc('day', current_timestamp) + interval '1 day');
    exception
      when duplicate_table or invalid_object_definition then null;
    end;
    create temp view sent as
      select row_number() over (order by m.inserted_at, m.id) as n,
             m.payload, m.event, m.topic
        from realtime.messages m
       where m.topic like '%0ce00000-%';
  end if;
end
$setup$;

-- Cuántos avisos de una tabla (y operación) se han mandado.
create function pg_temp.said(p_table text, p_operation text default null)
returns bigint
language sql
as $$
  select count(*) from sent s
   where s.payload ->> 'table' = p_table
     and (p_operation is null or s.payload ->> 'operation' = p_operation)
$$;

-- Lo que se dijo de una tabla, en orden: «operación:cuántas».
create function pg_temp.story(p_table text)
returns text[]
language sql
as $$
  select coalesce(array_agg(s.payload ->> 'operation' order by s.n), '{}')
    from sent s
   where s.payload ->> 'table' = p_table
$$;

-- ── La memoria ──────────────────────────────────────────────────────────────

select ok(
  (select bool_and(not has_function_privilege(
            r.role, 'public.notice_repeats_in_transaction_internal(text, text)', 'execute'))
     from (values ('anon'), ('authenticated'), ('service_role')) r(role)),
  'nobody calls the memory from outside');

select is(public.notice_repeats_in_transaction_internal('fila uno', 'update'), false,
  'the first notice about a row is not a repeat');
select is(public.notice_repeats_in_transaction_internal('fila uno', 'update'), true,
  'the same notice about the same row is');
select is(public.notice_repeats_in_transaction_internal('fila dos', 'update'), false,
  'another row is not');
select is(public.notice_repeats_in_transaction_internal('fila uno', 'delete'), false,
  'nor another notice about the same row');
select is(public.notice_repeats_in_transaction_internal('fila uno', 'update'), false,
  'what is kept is the last notice, not a set: after a delete, an update is said again');
select is(public.notice_repeats_in_transaction_internal('fila uno', 'update'), true,
  'and repeats from there');
select is(public.notice_repeats_in_transaction_internal('fila dos', 'update'), true,
  'without forgetting the other row');
select is(public.notice_repeats_in_transaction_internal(null, 'update'), false,
  'a notice without a row is never a repeat');
select is(public.notice_repeats_in_transaction_internal('fila uno', null), false,
  'nor one without a signature');
select is(public.notice_repeats_in_transaction_internal('fila uno', 'update'), true,
  'and neither of them touched what was kept');

-- Un savepoint que se deshace se lleva el aviso y su memoria juntos.
savepoint antes_de_hablar;
select is(public.notice_repeats_in_transaction_internal('fila tres', 'update'), false,
  'inside a savepoint a row is said for the first time');
rollback to savepoint antes_de_hablar;
select is(public.notice_repeats_in_transaction_internal('fila tres', 'update'), false,
  'and when the savepoint rolls back, its memory goes with it');
select is(public.notice_repeats_in_transaction_internal('fila uno', 'update'), true,
  'while what was said before the savepoint is still remembered');

-- Con la memoria llena no se anota más, y no se rompe nada.
select set_config('vinabike.notices_sent', repeat('|' || repeat('0', 40), 200), true);
select is(public.notice_repeats_in_transaction_internal('fila cuatro', 'update'), false,
  'with the memory full a new row is not a repeat');
select is(public.notice_repeats_in_transaction_internal('fila cuatro', 'update'), false,
  'and is not kept either: it is announced every time, as before');
select is(length(current_setting('vinabike.notices_sent')), 8200,
  'the memory does not grow past 200 rows');

select set_config('vinabike.notices_sent', '', true);

-- ── Los cambios de tablas ───────────────────────────────────────────────────

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('0ce00000-0000-4000-8000-000000000001', 'Tienda de un aviso', 'un-aviso@example.invalid',
   'America/Santiago', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
  ('0ce00000-0000-4000-8000-0000000000f1', 'authenticated', 'authenticated',
   'un-aviso-uno@example.invalid', '', now(), '{}', '{}', now(), now());

insert into public.conversations (id, tenant_id, type, counterparty_type, channel)
values ('0ce00000-0000-4000-8000-0000000000a1', '0ce00000-0000-4000-8000-000000000001',
        'support', 'customer', 'whatsapp');
insert into public.messages (id, tenant_id, conversation_id, content)
values ('0ce00000-0000-4000-8000-0000000000b1', '0ce00000-0000-4000-8000-000000000001',
        '0ce00000-0000-4000-8000-0000000000a1', 'Texto que no viaja');
insert into public.accounts (id, tenant_id, code, name, type)
values ('0ce00000-0000-4000-8000-0000000000d1', '0ce00000-0000-4000-8000-000000000001',
        '9-9-99', 'Cuenta de un aviso', 'asset');

set local session_replication_role = origin;

-- Sólo los disparadores que avisan: lo demás de cada tabla tiene sus pruebas.
alter table public.customers disable trigger user;
alter table public.customers enable trigger table_changes_broadcast_insert;
alter table public.customers enable trigger table_changes_broadcast_update;
alter table public.customers enable trigger table_changes_broadcast_delete;
alter table public.smart_tasks disable trigger user;
alter table public.smart_tasks enable trigger table_changes_broadcast_insert;
alter table public.smart_tasks enable trigger table_changes_broadcast_update;
alter table public.conversations disable trigger user;
alter table public.conversations enable trigger trg_conversations_broadcast;
alter table public.messages disable trigger user;
alter table public.messages enable trigger trg_messages_broadcast;
alter table public.accounts disable trigger user;
alter table public.accounts enable trigger trg_broadcast_financial_projection_change;

insert into public.customers (id, tenant_id, name)
values
  ('0ce00000-0000-4000-8000-0000000000c1', '0ce00000-0000-4000-8000-000000000001', 'Clienta Uno'),
  ('0ce00000-0000-4000-8000-0000000000c2', '0ce00000-0000-4000-8000-000000000001', 'Cliente Dos');
select is(pg_temp.story('customers'), array['insert'], 'two rows of one statement are one notice');

-- El guardado del taller: la misma fila escrita seis veces.
update public.customers set name = 'Clienta Uno (1)' where id = '0ce00000-0000-4000-8000-0000000000c1';
update public.customers set name = 'Clienta Uno (2)' where id = '0ce00000-0000-4000-8000-0000000000c1';
update public.customers set name = 'Clienta Uno (3)' where id = '0ce00000-0000-4000-8000-0000000000c1';
update public.customers set name = 'Clienta Uno (4)' where id = '0ce00000-0000-4000-8000-0000000000c1';
update public.customers set name = 'Clienta Uno (5)' where id = '0ce00000-0000-4000-8000-0000000000c1';
update public.customers set name = 'Clienta Uno (6)' where id = '0ce00000-0000-4000-8000-0000000000c1';
select is(pg_temp.story('customers'), array['insert', 'update'],
  'a row written six times by one transaction is announced once');
select is(
  (select s.payload -> 'rows' from sent s
    where s.payload ->> 'table' = 'customers' and s.payload ->> 'operation' = 'update'),
  '[{"id": "0ce00000-0000-4000-8000-0000000000c1"}]'::jsonb,
  'with the row it is about');

update public.customers set name = 'Cliente Dos (1)' where id = '0ce00000-0000-4000-8000-0000000000c2';
select is(pg_temp.story('customers'), array['insert', 'update', 'update'],
  'another row is another notice');

update public.customers set name = name || '.'
 where id in ('0ce00000-0000-4000-8000-0000000000c1', '0ce00000-0000-4000-8000-0000000000c2');
update public.customers set name = name || '.'
 where id in ('0ce00000-0000-4000-8000-0000000000c2', '0ce00000-0000-4000-8000-0000000000c1');
select is(pg_temp.story('customers'), array['insert', 'update', 'update', 'update'],
  'a statement over two rows is said once however many times it runs, in whatever order it names them');
select is(
  (select array(select r ->> 'id' from jsonb_array_elements(s.payload -> 'rows') r)
     from sent s where s.payload ->> 'table' = 'customers' order by s.n desc limit 1),
  array['0ce00000-0000-4000-8000-0000000000c1', '0ce00000-0000-4000-8000-0000000000c2'],
  'its rows travel in the order of their ids');

-- Borrar y volver a crear la misma fila: nada se calla.
delete from public.customers where id = '0ce00000-0000-4000-8000-0000000000c1';
insert into public.customers (id, tenant_id, name)
values ('0ce00000-0000-4000-8000-0000000000c1', '0ce00000-0000-4000-8000-000000000001', 'Clienta Uno otra vez');
update public.customers set name = 'Clienta Uno (7)' where id = '0ce00000-0000-4000-8000-0000000000c1';
update public.customers set name = 'Clienta Uno (8)' where id = '0ce00000-0000-4000-8000-0000000000c1';
select is(pg_temp.story('customers'),
  array['insert', 'update', 'update', 'update', 'delete', 'insert', 'update'],
  'a row that is deleted and comes back is said gone, said back and said changed, once each');

-- Un savepoint que se deshace: su aviso no sale, y el siguiente sí.
create temp table before_savepoint as select pg_temp.said('customers') as n;
savepoint antes_del_cambio;
update public.customers set name = 'Cliente Dos (2)' where id = '0ce00000-0000-4000-8000-0000000000c2';
rollback to savepoint antes_del_cambio;
select is(pg_temp.said('customers'), (select n from before_savepoint),
  'a change that rolls back is not announced');
delete from public.customers where id = '0ce00000-0000-4000-8000-0000000000c2';
insert into public.customers (id, tenant_id, name)
values ('0ce00000-0000-4000-8000-0000000000c2', '0ce00000-0000-4000-8000-000000000001', 'Cliente Dos otra vez');
savepoint antes_del_cambio;
update public.customers set name = 'Cliente Dos (3)' where id = '0ce00000-0000-4000-8000-0000000000c2';
rollback to savepoint antes_del_cambio;
update public.customers set name = 'Cliente Dos (4)' where id = '0ce00000-0000-4000-8000-0000000000c2';
select is(
  (select array_agg(s.payload ->> 'operation' order by s.n)
     from sent s
    where s.payload ->> 'table' = 'customers'
      and s.n > (select max(s2.n) from sent s2 where s2.payload ->> 'operation' = 'delete')),
  array['insert', 'update'],
  'and the same change made again after the rollback is: its first notice went with the savepoint');

-- Más de cincuenta filas: el aviso no nombra filas, y tampoco se repite.
insert into public.customers (id, tenant_id, name)
values ('0ce00000-0000-4000-8000-0000000000c5', '0ce00000-0000-4000-8000-000000000001', 'Cliente Cinco');
insert into public.customers (id, tenant_id, name)
select gen_random_uuid(), '0ce00000-0000-4000-8000-000000000001', 'Carga ' || n
  from generate_series(1, 60) as n;
create temp table before_bulk as select pg_temp.said('customers', 'update') as n;
update public.customers set name = name || '.' where tenant_id = '0ce00000-0000-4000-8000-000000000001';
update public.customers set name = name || '.' where tenant_id = '0ce00000-0000-4000-8000-000000000001';
select is(pg_temp.said('customers', 'update'), (select n + 1 from before_bulk),
  'a statement that rewrites the table says «read it all again» once');
update public.customers set name = 'Cliente Cinco (1)' where id = '0ce00000-0000-4000-8000-0000000000c5';
select is(pg_temp.said('customers', 'update'), (select n + 2 from before_bulk),
  'a row is not confused with «all of them»: its own change is still said');
update public.customers set name = 'Clienta Uno (9)' where id = '0ce00000-0000-4000-8000-0000000000c1';
select is(pg_temp.said('customers', 'update'), (select n + 2 from before_bulk),
  'and a row whose last notice was already «it changed» stays said');

-- El tema propio de una persona lleva su propia memoria.
insert into public.smart_tasks (id, tenant_id, title, assigned_to)
values ('0ce00000-0000-4000-8000-0000000000e1', '0ce00000-0000-4000-8000-000000000001',
        'Tarea de alguien', '0ce00000-0000-4000-8000-0000000000f1');
update public.smart_tasks set title = 'Tarea de alguien (1)' where id = '0ce00000-0000-4000-8000-0000000000e1';
update public.smart_tasks set title = 'Tarea de alguien (2)' where id = '0ce00000-0000-4000-8000-0000000000e1';
select results_eq(
  $q$
    select s.topic, s.payload ->> 'operation', count(*)::integer
      from sent s
     where s.payload ->> 'table' = 'smart_tasks'
     group by 1, 2 order by 1, 2
  $q$,
  $q$
    values
      ('my-table-changes:0ce00000-0000-4000-8000-0000000000f1', 'insert', 1),
      ('my-table-changes:0ce00000-0000-4000-8000-0000000000f1', 'update', 1),
      ('table-changes:0ce00000-0000-4000-8000-000000000001', 'insert', 1),
      ('table-changes:0ce00000-0000-4000-8000-000000000001', 'update', 1)
  $q$,
  'a task written twice tells the shop once and its person once');
update public.smart_tasks set assigned_to = null where id = '0ce00000-0000-4000-8000-0000000000e1';
select is(
  (select count(*)::integer from sent s
    where s.topic = 'table-changes:0ce00000-0000-4000-8000-000000000001'
      and s.payload ->> 'table' = 'smart_tasks' and s.payload ->> 'operation' = 'update'),
  2, 'a routing column that changes makes it another notice: the listener filters by it');

-- ── El chat ─────────────────────────────────────────────────────────────────

-- Un mensaje entrante: la conversación se escribe diez veces.
update public.conversations set title = 'Uno' where id = '0ce00000-0000-4000-8000-0000000000a1';
update public.conversations set title = 'Dos' where id = '0ce00000-0000-4000-8000-0000000000a1';
update public.conversations set title = 'Tres' where id = '0ce00000-0000-4000-8000-0000000000a1';
insert into public.messages (id, tenant_id, conversation_id, content)
values ('0ce00000-0000-4000-8000-0000000000b2', '0ce00000-0000-4000-8000-000000000001',
        '0ce00000-0000-4000-8000-0000000000a1', 'Otro texto que no viaja');
update public.conversations set title = 'Cuatro' where id = '0ce00000-0000-4000-8000-0000000000a1';
update public.conversations set title = 'Cinco' where id = '0ce00000-0000-4000-8000-0000000000a1';
select results_eq(
  $q$
    select s.payload ->> 'table', s.payload ->> 'operation', count(*)::integer
      from sent s
     where s.topic = 'messaging:0ce00000-0000-4000-8000-000000000001'
     group by 1, 2 order by 1, 2
  $q$,
  $q$ values ('conversations', 'update', 1), ('messages', 'insert', 1) $q$,
  'a conversation written five times around a new message is said once, and so is the message');
select ok(
  (select bool_and(s.payload ? 'event_id' and s.payload ->> 'conversation_id' = '0ce00000-0000-4000-8000-0000000000a1')
     from sent s where s.topic = 'messaging:0ce00000-0000-4000-8000-000000000001'),
  'each still carries its event id and its conversation');

-- Los vistos: cada estado nuevo es otro aviso.
update public.messages set external_status = 'sent' where id = '0ce00000-0000-4000-8000-0000000000b2';
update public.messages set external_status = 'sent' where id = '0ce00000-0000-4000-8000-0000000000b2';
update public.messages set external_status = 'delivered' where id = '0ce00000-0000-4000-8000-0000000000b2';
update public.messages set external_status = 'read' where id = '0ce00000-0000-4000-8000-0000000000b2';
update public.messages set external_status = 'read' where id = '0ce00000-0000-4000-8000-0000000000b1';
select is(
  (select array_agg((s.payload ->> 'message_id') || ' ' || (s.payload ->> 'external_status') order by s.n)
     from sent s
    where s.topic = 'messaging:0ce00000-0000-4000-8000-000000000001'
      and s.payload ->> 'table' = 'messages' and s.payload ->> 'operation' = 'update'),
  array['0ce00000-0000-4000-8000-0000000000b2 sent',
        '0ce00000-0000-4000-8000-0000000000b2 delivered',
        '0ce00000-0000-4000-8000-0000000000b2 read',
        '0ce00000-0000-4000-8000-0000000000b1 read'],
  'a delivery status that changes is another notice; the same status again is not');

-- ── Las proyecciones financieras ────────────────────────────────────────────

update public.accounts set name = 'Cuenta (1)' where id = '0ce00000-0000-4000-8000-0000000000d1';
update public.accounts set name = 'Cuenta (2)' where id = '0ce00000-0000-4000-8000-0000000000d1';
update public.accounts set name = 'Cuenta (3)' where id = '0ce00000-0000-4000-8000-0000000000d1';
select results_eq(
  $q$
    select s.payload ->> 'kind', s.payload ->> 'entity_id', s.payload ->> 'operation', count(*)::integer
      from sent s
     where s.topic = 'financial-projections:0ce00000-0000-4000-8000-000000000001'
     group by 1, 2, 3
  $q$,
  $q$ values ('account', '0ce00000-0000-4000-8000-0000000000d1', 'update', 1) $q$,
  'an account written three times by one transaction invalidates the projections once');

-- ── Otra transacción empieza sin memoria ────────────────────────────────────
-- La memoria es un ajuste local: aquí se vacía a mano lo que el fin de la
-- transacción vacía solo.
select set_config('vinabike.notices_sent', '', true);
create temp table before_next as select pg_temp.said('customers', 'update') as n;
update public.customers set name = 'Clienta Uno (10)' where id = '0ce00000-0000-4000-8000-0000000000c1';
select is(pg_temp.said('customers', 'update'), (select n + 1 from before_next),
  'the next transaction says its own change');

select * from finish();

rollback;
