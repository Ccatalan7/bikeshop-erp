begin;
select no_plan();

-- One pass a minute reads one list (20261204100000).
--
-- Everything is synthetic and is undone at the end. The rows are sown with
-- the triggers of the tables asleep (`replica`), so nothing here depends on
-- the commands that write them; the signals under test are woken on purpose
-- (`enable always`), which changes when they fire and nothing of what they
-- say.

-- The copy of the production shape has no pg_net answers, and one of the
-- workers (problem_reports_cloud) reads them.
do $$
begin
  if to_regclass('net._http_response') is null then
    create table net._http_response (
      id bigint, status_code integer, content_type text, headers jsonb, content text,
      timed_out boolean, error_msg text, created timestamptz default now());
  end if;
end;
$$;

create function pg_temp.arm(p_table regclass)
returns integer
language plpgsql
as $$
declare
  v_trigger record;
  v_count integer := 0;
begin
  for v_trigger in
    select t.tgname
      from pg_trigger t
     where t.tgrelid = p_table
       and not t.tgisinternal
       and t.tgname like 'work\_wake%'
  loop
    execute format('alter table %s enable always trigger %I', p_table, v_trigger.tgname);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- Who was woken since the last call, and the list is left empty.
create function pg_temp.woken()
returns text
language plpgsql
as $$
declare
  v_workers text;
begin
  select coalesce(string_agg(distinct w.worker, ',' order by w.worker), '')
    into v_workers
    from public.work_wakeups w;
  delete from public.work_wakeups;
  return v_workers;
end;
$$;

-- How many times the queues were read, by scan, in this transaction.
create function pg_temp.queue_reads()
returns bigint
language sql
as $$
  select coalesce(sum(coalesce(s.seq_scan, 0) + coalesce(s.idx_scan, 0)), 0)::bigint
    from pg_stat_xact_user_tables s
   where s.schemaname = 'public'
     and s.relname in (
       'catalog_search_documents_pending', 'whatsapp_outbox', 'workshop_customer_notices',
       'transactional_email_outbox', 'customer_quote_messages', 'online_order_payment_preferences',
       'online_orders', 'purchase_invoices', 'supplier_order_dispatches', 'mechanic_job_creations',
       'mechanic_job_status_transitions', 'mechanic_job_delivery_events', 'tenants',
       'storefront_publication_targets', 'whatsapp_outbox_runtime',
       'transactional_email_worker_runtime', 'mercadopago_preference_worker_runtime');
$$;

-- ---------------------------------------------------------------------------
-- What the migration leaves.
-- ---------------------------------------------------------------------------
-- The signals of 20261204100000, plus the ones each new worker brought.
select cmp_ok(
  (select count(*)::integer from pg_trigger t
    where not t.tgisinternal and t.tgname like 'work\_wake%'
      and t.tgfoid in ('public.work_wake_from_row()'::regprocedure,
                       'public.work_wake_supplier_settle()'::regprocedure)),
  '>=', 44, 'the forty-four signals of the first list are there');
select is(
  (select count(*)::integer from pg_trigger t
    where not t.tgisinternal and t.tgname like 'work\_wake%'
      and not (t.tgtype & 1 = 1 and t.tgtype & 2 = 0)),
  0, 'and every signal goes after the row and by row');

select is(
  (select count(*)::integer
     from pg_trigger t
    cross join lateral unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) as arg(worker)
    where not t.tgisinternal
      and t.tgfoid = 'public.work_wake_from_row()'::regprocedure
      and arg.worker <> ''
      and arg.worker <> all (public.work_workers_internal())),
  0, 'no signal names a worker that does not exist');

select is(
  (select count(*)::integer
     from pg_trigger t
    where not t.tgisinternal
      and t.tgname like 'work\_wake%'
      and pg_get_triggerdef(t.oid) ~* 'when \(.*\m(public|auth|extensions)\.'),
  0, 'no condition calls a function: it is the writer who evaluates it');

select is(
  (select count(*)::integer
     from (values ('work_wakeups'), ('work_runs')) as list(name)
     join pg_class c on c.oid = to_regclass('public.' || list.name)
    where c.relrowsecurity
      and not has_table_privilege('anon', c.oid, 'select, insert, update, delete')
      and not has_table_privilege('authenticated', c.oid, 'select, insert, update, delete')
      and not has_table_privilege('service_role', c.oid, 'select, insert, update, delete')),
  2, 'the list and the record of runs are nobody''s to read or write');

select is(
  (select count(*)::integer
     from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    cross join (values ('anon'), ('authenticated'), ('service_role')) as role(name)
    where n.nspname = 'public'
      and (p.proname like 'work\_%' or p.proname like '%\_next\_due\_internal'
           or p.proname in ('run_due_work_v1', 'workshop_notice_hours_at_internal'))
      and has_function_privilege(role.name, p.oid, 'execute')),
  0, 'none of its functions can be called by the app or by the service role');

-- ---------------------------------------------------------------------------
-- The fixtures.
-- ---------------------------------------------------------------------------
set local session_replication_role = replica;
delete from public.work_wakeups;
delete from public.work_runs;

select ok(pg_temp.arm('public.catalog_search_documents_pending') = 1
  and pg_temp.arm('public.whatsapp_outbox') = 3
  and pg_temp.arm('public.whatsapp_outbox_runtime') = 1
  and pg_temp.arm('public.messages') >= 1
  and pg_temp.arm('public.mechanic_job_creations') = 2
  and pg_temp.arm('public.mechanic_job_status_transitions') = 2
  and pg_temp.arm('public.mechanic_job_delivery_events') = 1
  and pg_temp.arm('public.mechanic_jobs') = 2
  and pg_temp.arm('public.workshop_customer_notices') = 4
  and pg_temp.arm('public.company_settings') >= 3
  and pg_temp.arm('public.transactional_email_settings') = 1
  and pg_temp.arm('public.whatsapp_channels') = 2
  and pg_temp.arm('public.customer_quote_purchase_orders') = 1
  and pg_temp.arm('public.purchase_invoices') = 1
  and pg_temp.arm('public.suppliers') = 1
  and pg_temp.arm('public.online_orders') = 3
  and pg_temp.arm('public.chile_public_holidays') = 2
  and pg_temp.arm('public.transactional_email_outbox') = 2
  and pg_temp.arm('public.customer_quote_messages') = 2
  and pg_temp.arm('public.transactional_email_worker_runtime') = 2
  and pg_temp.arm('public.online_order_payment_preferences') = 2
  and pg_temp.arm('public.online_order_payment_settlements') = 2
  and pg_temp.arm('public.online_order_inventory_reservations') = 1
  and pg_temp.arm('public.mercadopago_preference_worker_runtime') = 2
  and pg_temp.arm('public.storefront_publication_targets') = 2,
  'each table carries the signals the migration lists for it');

insert into public.tenants (id, shop_name) values
  ('b0d70000-0000-4000-8000-000000000001', 'Pasada única');

-- ---------------------------------------------------------------------------
-- A minute with nothing due reads the list and nothing else.
-- ---------------------------------------------------------------------------
create temp table reads_before on commit drop as select pg_temp.queue_reads() as n;
select is(public.run_due_work_v1(), 0, 'with nothing due no worker is called');
select is(pg_temp.queue_reads(), (select n from reads_before),
  'and no queue is read: the minute costs the look at the list');

insert into public.work_wakeups (worker, due_at)
values ('whatsapp_outbox', clock_timestamp() + interval '1 hour');
select is(public.run_due_work_v1(), 0, 'what is due in an hour is not due now');
select is(pg_temp.queue_reads(), (select n from reads_before),
  'and waiting for it reads no queue either');
select is(pg_temp.woken(), 'whatsapp_outbox', 'it stays in the list for its time');

-- ---------------------------------------------------------------------------
-- A write wakes its worker, and only that one runs.
-- ---------------------------------------------------------------------------
insert into public.catalog_search_documents_pending (tenant_id, product_id) values
  ('b0d70000-0000-4000-8000-000000000001', 'b0d70000-0000-4000-8000-0000000000a1');
select is((select count(*)::integer from public.work_wakeups
            where worker = 'catalog_search' and source = 'write' and due_at <= clock_timestamp()),
  1, 'a product noted for the search leaves one wakeup, due now');
select is(public.run_due_work_v1(), 1, 'the pass calls the one worker that was woken');
select is((select string_agg(worker || ':' || array_to_string(sources, '+'), ',' order by id) from public.work_runs),
  'catalog_search:write', 'and the run is kept with who asked for it');
select is((select count(*)::integer from public.catalog_search_documents_pending), 0,
  'the worker did its pass: the note is taken');
select is((select count(*)::integer from public.work_wakeups), 0,
  'with nothing of its own unfinished, nobody is asked again');

-- ---------------------------------------------------------------------------
-- A clock: the lease of a message that left.
-- ---------------------------------------------------------------------------
insert into public.whatsapp_outbox_runtime (endpoint, enabled)
values ('https://example.invalid/functions/v1/whatsapp-deliver', false);
select is(pg_temp.woken(), 'whatsapp_outbox', 'the switch of the outbox wakes it');

insert into public.messages (id, conversation_id, tenant_id) values
  ('b0d70000-0000-4000-8000-0000000000b1', 'b0d70000-0000-4000-8000-0000000000c1', 'b0d70000-0000-4000-8000-000000000001'),
  ('b0d70000-0000-4000-8000-0000000000b2', 'b0d70000-0000-4000-8000-0000000000c1', 'b0d70000-0000-4000-8000-000000000001'),
  ('b0d70000-0000-4000-8000-0000000000b3', 'b0d70000-0000-4000-8000-0000000000c1', 'b0d70000-0000-4000-8000-000000000001');

insert into public.whatsapp_outbox (message_id, tenant_id, actor_id, client_message_id, request, request_hash,
  state, attempts, available_at, lease_until) values
  ('b0d70000-0000-4000-8000-0000000000b1', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-0000000000d1', 'pasada-1', '{}', 'h1',
   'dispatched', 3, clock_timestamp() - interval '5 minutes', clock_timestamp() + interval '2 minutes');
select is(pg_temp.woken(), 'whatsapp_outbox', 'a message entering the outbox wakes it');

select is(public.whatsapp_outbox_next_due_internal(clock_timestamp()),
  (select lease_until from public.whatsapp_outbox where client_message_id = 'pasada-1'),
  'a message that left is looked at again when its lease runs out');

insert into public.work_wakeups (worker) values ('whatsapp_outbox');
select is(public.run_due_work_v1(), 1, 'woken by a write, the outbox runs');
select is(
  (select string_agg(source || '@' || (due_at = (select lease_until from public.whatsapp_outbox
                                                  where client_message_id = 'pasada-1'))::text, ',')
     from public.work_wakeups where worker = 'whatsapp_outbox'),
  'rearm@true', 'and leaves its clock set at the end of the lease');
select is((select state from public.whatsapp_outbox where client_message_id = 'pasada-1'),
  'dispatched', 'the lease is alive: the message is left alone');

-- The lease is reached with the message already accepted: nothing to do.
update public.whatsapp_outbox set state = 'accepted' where client_message_id = 'pasada-1';
select is(pg_temp.woken(), 'whatsapp_outbox', '(the clock left before is taken out by hand)');
insert into public.work_wakeups (worker, source) values ('whatsapp_outbox', 'rearm');
create temp table runs_before on commit drop as select count(*)::integer as n from public.work_runs;
select is(public.run_due_work_v1(), 0,
  'woken only by its own clock, with what it waited for finished, the worker is not called');
select is((select count(*)::integer from public.work_runs), (select n from runs_before),
  'and nothing is recorded');
select is((select count(*)::integer from public.work_wakeups), 0, 'nor is it asked again');

-- The lease is reached with the message still out: recovery does its work.
update public.whatsapp_outbox
   set state = 'dispatched', lease_until = clock_timestamp() - interval '1 second'
 where client_message_id = 'pasada-1';
select is(pg_temp.woken(), 'whatsapp_outbox', 'a message back in flight wakes the outbox');
insert into public.work_wakeups (worker, source) values ('whatsapp_outbox', 'rearm');
select is(public.run_due_work_v1(), 1, 'with the lease run out, its own clock is enough to call it');
select is((select state from public.whatsapp_outbox where client_message_id = 'pasada-1'),
  'failed', 'three attempts and a dead lease: recovery marks it failed');
select is(pg_temp.woken(), '', 'a message that ended wakes nobody');

-- ---------------------------------------------------------------------------
-- The defense: every worker is called, and work nobody announced is said.
-- ---------------------------------------------------------------------------
delete from public.work_runs;
select is(public.work_heartbeat_v1(), cardinality(public.work_workers_internal()),
  'the defense wakes every worker');
select is(public.run_due_work_v1(), cardinality(public.work_workers_internal()),
  'and the pass calls them all');
select is((select count(*)::integer from public.work_runs), 0,
  'a defense that finds nothing leaves nothing written');
-- The state of the mail checks everything once a day, at 05:00 of Chile
-- (20261209234100): its own clock, read by this pass, is the only call left.
select is((select count(*)::integer from public.work_wakeups where worker <> 'mail_states'), 0,
  'nor anybody to call');
select is(
  (select string_agg(source || '@' || (due_at = public.mail_states_verify_due_internal(clock_timestamp()))::text, ',')
     from public.work_wakeups where worker = 'mail_states'),
  'rearm@true', 'but the daily check of the mail state, at its hour');
delete from public.work_wakeups;

-- A note for the search written with its signal asleep.
alter table public.catalog_search_documents_pending disable trigger work_wake_insert;
insert into public.catalog_search_documents_pending (tenant_id, product_id) values
  ('b0d70000-0000-4000-8000-000000000001', 'b0d70000-0000-4000-8000-0000000000a2');
alter table public.catalog_search_documents_pending enable always trigger work_wake_insert;
select is(public.run_due_work_v1(), 0, 'without its signal, the minute does not see the note');
select is(public.work_heartbeat_v1(), cardinality(public.work_workers_internal()),
  '(five minutes later)');
select is(public.run_due_work_v1(), cardinality(public.work_workers_internal()),
  'the defense calls everyone');
select is(
  (select string_agg(worker || ':' || unannounced::text, ',' order by worker) from public.work_runs),
  'catalog_search:true', 'and says which worker had work nobody announced');
select is((select count(*)::integer from public.catalog_search_documents_pending), 0,
  'the work is done all the same');

-- ---------------------------------------------------------------------------
-- The defense does not stand in for the clock (20261204120000).
--
-- On 2026-12-04 at 11:03 the defense wrote its wakeups while the pass of that
-- minute was running the workshop notices. The pass saw one of them, did not
-- set the clock of the worker, and the call of 11:04 was recorded as work
-- nobody had announced.
-- ---------------------------------------------------------------------------
delete from public.work_runs;
delete from public.work_wakeups;

insert into public.messages (id, conversation_id, tenant_id) values
  ('b0d70000-0000-4000-8000-0000000000b4', 'b0d70000-0000-4000-8000-0000000000c1', 'b0d70000-0000-4000-8000-000000000001');
-- A message in flight whose lease runs out in two minutes.
insert into public.whatsapp_outbox (message_id, tenant_id, actor_id, client_message_id, request, request_hash,
  state, attempts, available_at, lease_until) values
  ('b0d70000-0000-4000-8000-0000000000b4', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-0000000000d1', 'pasada-defensa', '{}', 'h4',
   'dispatched', 3, clock_timestamp() - interval '5 minutes', clock_timestamp() + interval '2 minutes');
-- The wakeup of the defense, written too late for this pass to take it and
-- in time to be there when the pass sets the clock.
insert into public.work_wakeups (worker, due_at, source)
values ('whatsapp_outbox', clock_timestamp() + interval '30 seconds', 'heartbeat');

select is(public.run_due_work_v1(), 1, 'the message that entered calls the outbox');
select is(
  (select string_agg(source || '@' || (due_at = (select lease_until from public.whatsapp_outbox
                                                  where client_message_id = 'pasada-defensa'))::text,
                     ',' order by source)
     from public.work_wakeups where worker = 'whatsapp_outbox'),
  'heartbeat@false,rearm@true',
  'the clock is set at the end of the lease although a wakeup of the defense is waiting');

-- Two minutes later: the lease ran out and both wakeups are due.
alter table public.whatsapp_outbox disable trigger work_wake_update;
update public.whatsapp_outbox set lease_until = clock_timestamp() - interval '1 second'
 where client_message_id = 'pasada-defensa';
alter table public.whatsapp_outbox enable always trigger work_wake_update;
update public.work_wakeups set due_at = clock_timestamp() - interval '1 second'
 where worker = 'whatsapp_outbox';

select is(public.run_due_work_v1(), 1, 'the outbox is called once for the two');
select is((select state from public.whatsapp_outbox where client_message_id = 'pasada-defensa'),
  'failed', 'and does the work the clock was set for');
select is(
  (select string_agg(array_to_string(sources, '+') || ':' || unannounced::text, ',' order by id)
     from public.work_runs where worker = 'whatsapp_outbox'),
  'write:false,heartbeat+rearm:false',
  'the call carries the clock and the defense, and is not recorded as work nobody announced');

delete from public.whatsapp_outbox where client_message_id = 'pasada-defensa';
delete from public.messages where id = 'b0d70000-0000-4000-8000-0000000000b4';
delete from public.work_wakeups;

-- ---------------------------------------------------------------------------
-- A worker that fails does not hold the others.
-- ---------------------------------------------------------------------------
delete from public.work_runs;
create temp table real_refresh on commit drop as
  select pg_get_functiondef('public.catalog_search_documents_refresh_v1(integer)'::regprocedure) as def;
create or replace function public.catalog_search_documents_refresh_v1(p_limit integer default 2000)
returns integer
language plpgsql
as $$
begin
  raise exception 'no puedo';
end;
$$;
insert into public.work_wakeups (worker) values ('catalog_search'), ('whatsapp_outbox');
select is(public.run_due_work_v1(), 1, 'one worker fails; the other still runs');
select is(
  (select string_agg(worker || ':' || coalesce(error, 'bien'), ',' order by worker) from public.work_runs),
  'catalog_search:run: no puedo,whatsapp_outbox:bien', 'the error is kept beside the worker that had it');
select is(
  (select string_agg(worker || ':' || source || ':' || (due_at <= clock_timestamp())::text, ',' order by worker)
     from public.work_wakeups),
  'catalog_search:rearm:true', 'and the one that failed is called again next minute');
do $$
begin
  execute (select def from real_refresh);
end;
$$;
select is(pg_temp.woken(), 'catalog_search', '(the list is left empty)');

-- ---------------------------------------------------------------------------
-- The signals of the workshop notices.
-- ---------------------------------------------------------------------------
insert into public.mechanic_jobs (id, tenant_id, customer_id, intake_kind, workflow_kind) values
  ('b0d70000-0000-4000-8000-0000000000e1', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-0000000000f1', 'unspecified', 'quotation');
select is(pg_temp.woken(), '', 'a new job says nothing by itself');

insert into public.mechanic_job_creations (id, tenant_id, operation_key, payload_hash, result_snapshot) values
  ('b0d70000-0000-4000-8000-000000000101', 'b0d70000-0000-4000-8000-000000000001', 'op-1', 'h', '{}');
select is(pg_temp.woken(), '', 'a creation that made no job wakes nobody');
update public.mechanic_job_creations
   set job_id = 'b0d70000-0000-4000-8000-0000000000e1'
 where id = 'b0d70000-0000-4000-8000-000000000101';
select is(pg_temp.woken(), 'workshop_notices', 'a creation that gets its job wakes the notices');
update public.mechanic_job_creations
   set created_by = 'b0d70000-0000-4000-8000-0000000000d1'
 where id = 'b0d70000-0000-4000-8000-000000000101';
select is(pg_temp.woken(), '', 'the same creation edited in anything else does not');
insert into public.mechanic_job_creations (tenant_id, operation_key, payload_hash, result_snapshot, job_id) values
  ('b0d70000-0000-4000-8000-000000000001', 'op-2', 'h', '{}', 'b0d70000-0000-4000-8000-0000000000e2');
select is(pg_temp.woken(), 'workshop_notices', 'and so does one written with its job');

insert into public.mechanic_job_status_transitions (tenant_id, job_id, to_status) values
  ('b0d70000-0000-4000-8000-000000000001', 'b0d70000-0000-4000-8000-0000000000e1', 'FINALIZADO');
select is(pg_temp.woken(), 'workshop_notices', 'a change of status wakes the notices');

insert into public.mechanic_job_delivery_events (tenant_id, job_id, event_kind, source, operation_key, starts_warranty_window) values
  ('b0d70000-0000-4000-8000-000000000001', 'b0d70000-0000-4000-8000-0000000000e1', 'warranty_extended', 'manual_extension', 'op-3', false);
select is(pg_temp.woken(), '', 'a warranty extended is not a delivery');
insert into public.mechanic_job_delivery_events (tenant_id, job_id, event_kind, source, operation_key, starts_warranty_window) values
  ('b0d70000-0000-4000-8000-000000000001', 'b0d70000-0000-4000-8000-0000000000e1', 'delivered', 'status_transition', 'op-4', false);
select is(pg_temp.woken(), 'workshop_notices', 'a delivery wakes the notices');

update public.mechanic_jobs set client_request = 'Ruido' where id = 'b0d70000-0000-4000-8000-0000000000e1';
select is(pg_temp.woken(), '', 'a job edited in anything else wakes nobody');
update public.mechanic_jobs set intake_kind = 'bike' where id = 'b0d70000-0000-4000-8000-0000000000e1';
select is(pg_temp.woken(), 'workshop_notices',
  'a job that becomes a bike in the workshop wakes the notices: its reception can be written now');

insert into public.workshop_customer_notices (id, tenant_id, job_id, kind, channel, source_id, source_at,
  state, reason, available_at, expires_at) values
  ('b0d70000-0000-4000-8000-000000000201', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-0000000000e1', 'received', 'whatsapp', 'b0d70000-0000-4000-8000-000000000101',
   '2026-11-05 22:00:00-03', 'pending', null, '2026-11-05 22:00:00-03', '2026-11-06 22:00:00-03');
select is(pg_temp.woken(), 'workshop_notices', 'a notice by WhatsApp waiting to leave wakes the notices');
insert into public.workshop_customer_notices (id, tenant_id, job_id, kind, channel, source_id, source_at,
  state, reason, available_at, expires_at) values
  ('b0d70000-0000-4000-8000-000000000202', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-0000000000e1', 'received', 'email', 'b0d70000-0000-4000-8000-000000000101',
   '2026-11-05 22:00:00-03', 'pending', null, '2026-11-05 22:05:00-03', '2026-11-06 22:00:00-03');
select is(pg_temp.woken(), 'transactional_email', 'one by email wakes the email worker');
insert into public.workshop_customer_notices (id, tenant_id, job_id, kind, channel, source_id, source_at,
  state, reason, available_at, expires_at) values
  ('b0d70000-0000-4000-8000-000000000203', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-0000000000e1', 'ready', 'whatsapp', 'b0d70000-0000-4000-8000-000000000101',
   '2026-11-05 22:00:00-03', 'skipped', 'no_mobile', '2026-11-05 22:00:00-03', '2026-11-06 22:00:00-03');
select is(pg_temp.woken(), '', 'a notice that will not leave wakes nobody');
update public.workshop_customer_notices
   set state = 'pending', reason = null, requested_at = '2026-11-05 23:00:00-03'
 where id = 'b0d70000-0000-4000-8000-000000000203';
select is(pg_temp.woken(), 'workshop_notices', 'a notice a person asks to send again wakes the notices');
update public.workshop_customer_notices
   set state = 'sent', sent_at = clock_timestamp()
 where id = 'b0d70000-0000-4000-8000-000000000203';
select is(pg_temp.woken(), '', 'a notice that left wakes nobody: the pass does not call itself');

-- Its clock.
select is(public.workshop_notice_hours_at_internal('2026-11-05 10:15:00-03'),
  '2026-11-05 10:15:00-03'::timestamptz, 'inside the hours, now');
select is(public.workshop_notice_hours_at_internal('2026-11-05 03:00:00-03'),
  '2026-11-05 09:00:00-03'::timestamptz, 'before nine, at nine');
select is(public.workshop_notice_hours_at_internal('2026-11-05 21:00:00-03'),
  '2026-11-06 09:00:00-03'::timestamptz, 'from nine at night, at nine of the next day');
select is(public.workshop_notices_next_due_internal('2026-11-05 22:30:00-03'),
  '2026-11-06 09:00:00-03'::timestamptz,
  'a notice ready at night is looked at when the hours open, not every minute until then');
select is(public.workshop_notices_next_due_internal('2026-11-06 10:00:00-03'),
  '2026-11-06 10:00:00-03'::timestamptz, 'inside the hours and still waiting: now');
update public.workshop_customer_notices
   set requested_at = '2026-11-05 22:10:00-03'
 where id = 'b0d70000-0000-4000-8000-000000000201';
select is(pg_temp.woken(), 'workshop_notices', '(a person asks for it)');
select is(public.workshop_notices_next_due_internal('2026-11-05 22:30:00-03'),
  '2026-11-05 22:30:00-03'::timestamptz, 'what a person asked for leaves at the hour it is asked');
update public.workshop_customer_notices
   set requested_at = null, expires_at = '2026-11-06 02:00:00-03'
 where id = 'b0d70000-0000-4000-8000-000000000201';
select is(pg_temp.woken(), 'workshop_notices', '(and it is left to lapse before the hours open)');
select is(public.workshop_notices_next_due_internal('2026-11-05 22:30:00-03'),
  '2026-11-06 02:00:00-03'::timestamptz, 'a notice whose life ends first is looked at when it ends');

-- The switches of each channel.
insert into public.company_settings (tenant_id, key, value) values
  ('b0d70000-0000-4000-8000-000000000001', 'default_start_page', 'inicio');
select is(pg_temp.woken(), '', 'a setting of something else wakes nobody');
insert into public.company_settings (tenant_id, key, value) values
  ('b0d70000-0000-4000-8000-000000000001', 'workshop_notices_started_at', '2026-11-05T09:00:00Z');
select is(pg_temp.woken(), 'supplier_orders,transactional_email,workshop_notices',
  'switching the notices on wakes whoever reads that setting');
update public.company_settings set updated_at = clock_timestamp()
 where tenant_id = 'b0d70000-0000-4000-8000-000000000001' and key = 'workshop_notices_started_at';
select is(pg_temp.woken(), '', 'saving it again with the same value wakes nobody');
update public.company_settings set value = '2026-11-06T09:00:00Z'
 where tenant_id = 'b0d70000-0000-4000-8000-000000000001' and key = 'workshop_notices_started_at';
select is(pg_temp.woken(), 'supplier_orders,transactional_email,workshop_notices', 'changing it does');
delete from public.company_settings
 where tenant_id = 'b0d70000-0000-4000-8000-000000000001' and key = 'workshop_notices_started_at';
select is(pg_temp.woken(), 'supplier_orders,transactional_email,workshop_notices', 'and so does removing it');

insert into public.transactional_email_settings (tenant_id) values ('b0d70000-0000-4000-8000-000000000001');
select is(pg_temp.woken(), 'transactional_email,workshop_notices', 'the email of the shop wakes both who send by it');

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, is_active) values
  ('b0d70000-0000-4000-8000-000000000301', 'b0d70000-0000-4000-8000-000000000001', 'pasada-canal', true);
select is(pg_temp.woken(), 'workshop_notices', 'a WhatsApp number wakes the notices');
update public.whatsapp_channels set display_name = 'Taller' where id = 'b0d70000-0000-4000-8000-000000000301';
select is(pg_temp.woken(), '', 'its name does not');
update public.whatsapp_channels set is_active = false where id = 'b0d70000-0000-4000-8000-000000000301';
select is(pg_temp.woken(), 'workshop_notices', 'switching it off does');

-- ---------------------------------------------------------------------------
-- The supplier orders.
-- ---------------------------------------------------------------------------
insert into public.suppliers (id, tenant_id, name, order_send_time) values
  ('b0d70000-0000-4000-8000-000000000401', 'b0d70000-0000-4000-8000-000000000001', 'Proveedor', null);
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, status, created_at) values
  ('b0d70000-0000-4000-8000-000000000411', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-000000000401', 'PED-PASADA-1', 'draft', '2026-11-05 10:00:00-03');
insert into public.online_orders (id, tenant_id, order_number, customer_email, customer_name, status, payment_method, payment_status) values
  ('b0d70000-0000-4000-8000-000000000421', 'b0d70000-0000-4000-8000-000000000001',
   'WEB-PASADA-1', 'cliente@example.invalid', 'Cliente', 'confirmed', 'transfer', 'paid');
select is(pg_temp.woken(), '', 'an order, a supplier and a sale by transfer wake nobody by themselves');

insert into public.customer_quote_purchase_orders (tenant_id, online_order_id, supplier_id, purchase_invoice_id) values
  ('b0d70000-0000-4000-8000-000000000001', 'b0d70000-0000-4000-8000-000000000421',
   'b0d70000-0000-4000-8000-000000000401', 'b0d70000-0000-4000-8000-000000000411');
select is(pg_temp.woken(), 'supplier_orders', 'an order tied to a sale wakes the supplier orders');

select is(public.supplier_orders_next_due_internal('2026-11-05 12:00:00-03'), null,
  'a supplier without an hour and a shop that has not switched the sending on: nothing to wait for');
update public.suppliers set order_send_time = '09:30' where id = 'b0d70000-0000-4000-8000-000000000401';
select is(pg_temp.woken(), 'supplier_orders', 'the hour of the supplier wakes them');
insert into public.company_settings (tenant_id, key, value) values
  ('b0d70000-0000-4000-8000-000000000001', 'supplier_order_auto_send_enabled', 'true');
select is(pg_temp.woken(), 'supplier_orders,transactional_email,workshop_notices', 'and so does switching the sending on');

-- Thursday 5 November 2026, order written at 10:00: it leaves on Friday at 09:30.
select is(public.supplier_orders_next_due_internal('2026-11-05 12:00:00-03'),
  '2026-11-06 09:30:00-03'::timestamptz, 'the order is looked at on the next working day, at the hour of its supplier');
select is(public.supplier_orders_next_due_internal('2026-11-06 09:45:00-03'),
  '2026-11-06 09:45:00-03'::timestamptz, 'past that hour on a working day and still open: now');
select is(public.supplier_orders_next_due_internal('2026-11-06 20:30:00-03'),
  '2026-11-09 09:30:00-03'::timestamptz, 'after eight at night it waits for Monday, as the pass does');
select is(public.supplier_orders_next_due_internal('2026-11-07 11:00:00-03'),
  '2026-11-09 09:30:00-03'::timestamptz, 'and on a Saturday too');

insert into public.chile_public_holidays (holiday_date, name, source) values ('2026-11-09', 'Feriado de prueba', 'test');
select is(pg_temp.woken(), 'supplier_orders', 'a holiday wakes the supplier orders');
select is(public.supplier_orders_next_due_internal('2026-11-07 11:00:00-03'),
  '2026-11-10 09:30:00-03'::timestamptz, 'and moves the order to the day after');

update public.purchase_invoices set notes = 'x' where id = 'b0d70000-0000-4000-8000-000000000411';
select is(pg_temp.woken(), '', 'an order edited wakes nobody');
update public.purchase_invoices set status = 'sent' where id = 'b0d70000-0000-4000-8000-000000000411';
select is(pg_temp.woken(), 'supplier_orders', 'an order that stops being open wakes them');
select is(public.supplier_orders_next_due_internal('2026-11-05 12:00:00-03'), null, 'and has nothing left to wait for');
update public.purchase_invoices set status = 'draft' where id = 'b0d70000-0000-4000-8000-000000000411';
select is(pg_temp.woken(), 'supplier_orders', 'an order that opens again wakes them');
update public.online_orders set status = 'cancelled' where id = 'b0d70000-0000-4000-8000-000000000421';
select is(pg_temp.woken(), 'supplier_orders', 'a sale cancelled wakes them');
select is(public.supplier_orders_next_due_internal('2026-11-05 12:00:00-03'), null, 'its order is not sent');

-- What WhatsApp answers about an order already sent.
insert into public.supplier_order_dispatches (tenant_id, supplier_id, purchase_invoice_id, due_at, state, message_id) values
  ('b0d70000-0000-4000-8000-000000000001', 'b0d70000-0000-4000-8000-000000000401',
   'b0d70000-0000-4000-8000-000000000411', '2026-11-06 09:30:00-03', 'queued',
   'b0d70000-0000-4000-8000-0000000000b2');
update public.messages set external_status = 'delivered' where id = 'b0d70000-0000-4000-8000-0000000000b3';
select is(pg_temp.woken(), '', 'the receipt of any other message wakes nobody');
update public.messages set external_status = 'delivered' where id = 'b0d70000-0000-4000-8000-0000000000b2';
select is(pg_temp.woken(), 'supplier_orders', 'the receipt of the message of an open order wakes the supplier orders');
update public.messages set content = 'x' where id = 'b0d70000-0000-4000-8000-0000000000b2';
select is(pg_temp.woken(), '', 'the same message edited in anything else does not');
insert into public.whatsapp_outbox (message_id, tenant_id, actor_id, client_message_id, request, request_hash,
  state, attempts, available_at, lease_until) values
  ('b0d70000-0000-4000-8000-0000000000b2', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-0000000000d1', 'pasada-2', '{}', 'h2', 'sending', 1,
   clock_timestamp(), clock_timestamp() + interval '2 minutes');
select is(pg_temp.woken(), 'whatsapp_outbox', '(its message in the outbox)');
update public.whatsapp_outbox set state = 'failed' where client_message_id = 'pasada-2';
select is(pg_temp.woken(), 'supplier_orders', 'the outbox saying the message failed wakes the supplier orders, not the outbox');
update public.supplier_order_dispatches set state = 'failed' where message_id = 'b0d70000-0000-4000-8000-0000000000b2';
update public.messages set external_status = 'read' where id = 'b0d70000-0000-4000-8000-0000000000b2';
select is(pg_temp.woken(), '', 'once the order is settled, its message wakes nobody');

-- ---------------------------------------------------------------------------
-- The email worker.
-- ---------------------------------------------------------------------------
select is(public.transactional_email_next_due_internal(clock_timestamp()), null,
  'with the worker switched off nothing is waited for');
insert into public.transactional_email_worker_runtime (tenant_id, enabled, delivery_mode)
values ('b0d70000-0000-4000-8000-000000000001', true, 'send');
select is(pg_temp.woken(), 'transactional_email', 'the switch of the email worker wakes it');
update public.transactional_email_worker_runtime
   set last_request_id = 7, last_requested_at = clock_timestamp();
select is(pg_temp.woken(), '', 'what the caller writes on every call does not wake it again');

-- The two notices by email of before are in the past: taken out to read each clock alone.
update public.workshop_customer_notices set state = 'skipped', reason = 'channel_off' where channel = 'email';
select is(pg_temp.woken(), '', '(the notices by email are put aside)');
select is(public.transactional_email_next_due_internal('2026-11-05 12:00:00-03'),
  '2026-11-05 12:00:00-03'::timestamptz,
  'Meta has never been asked about the templates: now');
insert into public.whatsapp_template_reviews (tenant_id, template_name, template_language, status, checked_at) values
  ('b0d70000-0000-4000-8000-000000000001', 'taller_recibida_v3', 'es_CL', 'APPROVED', '2026-11-05 11:50:00-03');
select is(public.transactional_email_next_due_internal('2026-11-05 12:00:00-03'),
  '2026-11-05 12:20:00-03'::timestamptz, 'asked ten minutes ago: again in twenty');

insert into public.transactional_email_outbox (id, tenant_id, order_id, source_event_key, message_kind, template_key,
  recipient_email, subject, render_payload, idempotency_key, delivery_mode, sender_name, sender_email,
  state, available_at) values
  ('b0d70000-0000-4000-8000-000000000501', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-000000000421', 'evento-1', 'order_received', 'order_received',
   'cliente@example.invalid', 'Pedido', '{}', 'idem-1', 'send', 'Tienda', 'tienda@example.invalid',
   'pending', '2026-11-05 12:05:00-03');
select is(pg_temp.woken(), 'transactional_email', 'an email to send wakes the email worker');
select is(public.transactional_email_next_due_internal('2026-11-05 12:00:00-03'),
  '2026-11-05 12:05:00-03'::timestamptz, 'it is looked at when the email can be taken');
update public.transactional_email_outbox
   set state = 'leased', lease_owner = 'w', lease_token = 'b0d70000-0000-4000-8000-000000000511',
       lease_expires_at = '2026-11-05 12:08:00-03', attempt_count = 1
 where id = 'b0d70000-0000-4000-8000-000000000501';
select is(pg_temp.woken(), '', 'the worker taking it does not wake itself');
select is(public.transactional_email_next_due_internal('2026-11-05 12:06:00-03'),
  '2026-11-05 12:08:00-03'::timestamptz, 'taken: it is looked at again if its lease runs out');
update public.transactional_email_outbox
   set state = 'pending', lease_owner = null, lease_token = null, lease_expires_at = null,
       available_at = '2026-11-05 12:15:00-03'
 where id = 'b0d70000-0000-4000-8000-000000000501';
select is(pg_temp.woken(), 'transactional_email', 'a send that failed and waits to be tried again wakes it');
select is(public.transactional_email_next_due_internal('2026-11-05 12:06:00-03'),
  '2026-11-05 12:15:00-03'::timestamptz, 'at the time of the next try');
update public.transactional_email_outbox set state = 'delivered', delivered_at = clock_timestamp()
 where id = 'b0d70000-0000-4000-8000-000000000501';
select is(pg_temp.woken(), '', 'an email delivered wakes nobody');

insert into public.customer_quote_messages (id, tenant_id, quote_id, kind, channel, recipient, state, available_at) values
  ('b0d70000-0000-4000-8000-000000000521', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-000000000531', 'offer', 'whatsapp', '56911112222', 'pending', '2026-11-05 12:01:00-03');
select is(pg_temp.woken(), '', 'a quote message by WhatsApp is not the email worker''s');
insert into public.customer_quote_messages (id, tenant_id, quote_id, kind, channel, recipient, state, available_at) values
  ('b0d70000-0000-4000-8000-000000000522', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-000000000531', 'offer', 'email', 'cliente@example.invalid', 'pending', '2026-11-05 12:02:00-03');
select is(pg_temp.woken(), 'transactional_email', 'one by email wakes it');
select is(public.transactional_email_next_due_internal('2026-11-05 12:00:00-03'),
  '2026-11-05 12:02:00-03'::timestamptz, 'and is looked at when it can be taken');
update public.customer_quote_messages
   set state = 'sending', lease_owner = 'w', lease_until = '2026-11-05 12:04:00-03', attempt_count = 1
 where id = 'b0d70000-0000-4000-8000-000000000522';
select is(pg_temp.woken(), '', 'taking it wakes nobody');
select is(public.transactional_email_next_due_internal('2026-11-05 12:03:00-03'),
  '2026-11-05 12:04:00-03'::timestamptz, 'its lease is the clock');
update public.customer_quote_messages
   set state = 'sent', lease_owner = null, lease_until = null, sent_at = clock_timestamp()
 where id = 'b0d70000-0000-4000-8000-000000000522';

update public.workshop_customer_notices
   set state = 'pending', reason = null, available_at = '2026-11-05 12:10:00-03'
 where id = 'b0d70000-0000-4000-8000-000000000202';
select is(pg_temp.woken(), 'transactional_email', 'a notice by email back in the queue wakes the email worker');
select is(public.transactional_email_next_due_internal('2026-11-05 12:03:00-03'),
  '2026-11-05 12:10:00-03'::timestamptz, 'and is looked at when it can be taken');
update public.workshop_customer_notices set state = 'skipped', reason = 'channel_off'
 where id = 'b0d70000-0000-4000-8000-000000000202';

update public.transactional_email_worker_runtime set enabled = false;
select is(pg_temp.woken(), 'transactional_email', 'switching the worker off wakes it once');
select is(public.transactional_email_next_due_internal('2026-11-05 12:03:00-03'), null,
  'and then nothing is waited for');

-- ---------------------------------------------------------------------------
-- The Mercado Pago worker.
-- ---------------------------------------------------------------------------
insert into public.online_orders (id, tenant_id, order_number, customer_email, customer_name, status,
  payment_method, payment_status, created_at) values
  ('b0d70000-0000-4000-8000-000000000601', 'b0d70000-0000-4000-8000-000000000001',
   'WEB-PASADA-2', 'cliente@example.invalid', 'Cliente', 'pending', 'mercadopago', 'pending',
   '2026-11-05 12:00:00-03');
select is(pg_temp.woken(), 'mercadopago', 'an order to be paid by Mercado Pago wakes its worker');
select is(public.mercadopago_next_due_internal('2026-11-05 12:01:00-03'), null,
  'with the worker switched off nothing is waited for');
insert into public.mercadopago_preference_worker_runtime (enabled) values (true);
select is(pg_temp.woken(), 'mercadopago', 'its switch wakes it');
update public.mercadopago_preference_worker_runtime set last_request_id = 9, last_requested_at = clock_timestamp();
select is(pg_temp.woken(), '', 'what the caller writes on every call does not');
select is(public.mercadopago_next_due_internal('2026-11-05 12:01:00-03'),
  '2026-11-05 12:40:00-03'::timestamptz, 'an unpaid order without a link is settled forty minutes after it was made');

insert into public.online_order_payment_preferences (id, tenant_id, order_id, generation, external_reference,
  request_fingerprint, amount, state, effective_from, expires_at) values
  ('b0d70000-0000-4000-8000-000000000611', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-000000000601', 1, 'ref-1', repeat('a', 64), 10000, 'creating',
   '2026-11-05 12:00:00-03', '2026-11-05 12:45:00-03');
select is(pg_temp.woken(), 'mercadopago', 'a payment link wakes the worker');
select is(public.mercadopago_next_due_internal('2026-11-05 12:01:00-03'), null,
  'while the link is being made the order is left alone');
update public.online_order_payment_preferences
   set state = 'active', provider_preference_id = 'pref-1', init_point = 'https://example.invalid/pago'
 where id = 'b0d70000-0000-4000-8000-000000000611';
select is(pg_temp.woken(), 'mercadopago', 'the link coming alive wakes it');
select is(public.mercadopago_next_due_internal('2026-11-05 12:01:00-03'),
  '2026-11-05 12:45:00-03'::timestamptz, 'a live link is looked at when it runs out');
update public.online_order_payment_preferences
   set state = 'expired', expired_at = '2026-11-05 12:45:30-03'
 where id = 'b0d70000-0000-4000-8000-000000000611';
select is(pg_temp.woken(), 'mercadopago', '(the link runs out)');
select is(public.mercadopago_next_due_internal('2026-11-05 12:46:00-03'),
  '2026-11-05 12:55:00-03'::timestamptz, 'the order is settled ten minutes after its last link ran out');

insert into public.online_order_inventory_reservations (id, tenant_id, order_id, order_item_id, product_id,
  quantity, state, reserved_at, expires_at) values
  ('b0d70000-0000-4000-8000-000000000621', 'b0d70000-0000-4000-8000-000000000001',
   'b0d70000-0000-4000-8000-000000000601', 'b0d70000-0000-4000-8000-000000000631',
   'b0d70000-0000-4000-8000-0000000000a1', 1, 'active', '2026-11-05 12:00:00-03', '2026-11-05 13:00:00-03');
select is(public.mercadopago_next_due_internal('2026-11-05 12:46:00-03'), null,
  'while its stock is held the order is left alone');
update public.online_order_inventory_reservations set state = 'expired', expired_at = '2026-11-05 13:00:00-03'
 where id = 'b0d70000-0000-4000-8000-000000000621';
select is(pg_temp.woken(), 'mercadopago', 'the stock let go wakes the worker');

insert into public.online_order_payment_settlements (order_id, tenant_id, state, next_attempt_at) values
  ('b0d70000-0000-4000-8000-000000000601', 'b0d70000-0000-4000-8000-000000000001', 'retry', '2026-11-05 13:30:00-03');
select is(pg_temp.woken(), 'mercadopago', 'a settlement to try again wakes it');
select is(public.mercadopago_next_due_internal('2026-11-05 13:01:00-03'),
  '2026-11-05 13:30:00-03'::timestamptz, 'at the time of the next try');
update public.online_order_payment_settlements set state = 'in_review', next_attempt_at = '2026-11-05 19:00:00-03'
 where order_id = 'b0d70000-0000-4000-8000-000000000601';
select is(pg_temp.woken(), 'mercadopago', '(left in review until the evening)');
select is(public.mercadopago_next_due_internal('2026-11-05 13:01:00-03'),
  '2026-11-05 19:00:00-03'::timestamptz,
  'an order in review is looked at on its date, not asked about every minute');
update public.online_order_payment_settlements set updated_at = clock_timestamp()
 where order_id = 'b0d70000-0000-4000-8000-000000000601';
select is(pg_temp.woken(), '', 'a settlement touched without changing its state or its date wakes nobody');
update public.online_orders set payment_status = 'paid', paid_at = clock_timestamp()
 where id = 'b0d70000-0000-4000-8000-000000000601';
select is(pg_temp.woken(), 'mercadopago', 'an order paid wakes the worker');
update public.online_orders set customer_name = 'Otro' where id = 'b0d70000-0000-4000-8000-000000000601';
select is(pg_temp.woken(), '', 'an order edited in anything else does not');
update public.online_orders set customer_name = 'Otro más' where id = 'b0d70000-0000-4000-8000-000000000421';
select is(pg_temp.woken(), '', 'nor one paid by transfer');

-- ---------------------------------------------------------------------------
-- The store publication.
-- ---------------------------------------------------------------------------
select is(public.storefront_publication_next_due_internal(clock_timestamp()), null,
  'with no target switched on nobody asks');
insert into public.storefront_publication_targets (id, tenant_id, target_key, expected_store_origin,
  expected_firebase_origin, dispatch_enabled) values
  ('b0d70000-0000-4000-8000-000000000701', '5443b130-cc28-45af-a420-cd500b288890', 'vinabike-store',
   'https://vinabike.cl', 'https://vinabike-store.web.app', false);
select is(pg_temp.woken(), '', 'a target switched off wakes nobody');
update public.storefront_publication_targets set dispatch_enabled = true
 where id = 'b0d70000-0000-4000-8000-000000000701';
select is(pg_temp.woken(), 'storefront_publication', 'switching it on wakes the publication');
select is(public.storefront_publication_next_due_internal('2026-11-05 12:00:00-03'),
  '2026-11-05 12:00:00-03'::timestamptz, 'and while it is on it ticks every minute, as it always did');
update public.storefront_publication_targets set last_dispatch_tick_at = clock_timestamp()
 where id = 'b0d70000-0000-4000-8000-000000000701';
select is(pg_temp.woken(), '', 'the tick itself does not wake it again');

-- ---------------------------------------------------------------------------
-- The alarm of a slow database still rings with fewer jobs to judge by.
-- ---------------------------------------------------------------------------
select ok(public.database_strain_verdict_internal(15, 5, 7, 2),
  'fifteen starts in ten minutes are enough to judge');
select ok(not public.database_strain_verdict_internal(14, 14, 7, 7),
  'fourteen are not, however late');
select ok(not public.database_strain_verdict_internal(27, 8, 13, 3),
  'under three in ten late it stays quiet');

select * from finish();
rollback;
