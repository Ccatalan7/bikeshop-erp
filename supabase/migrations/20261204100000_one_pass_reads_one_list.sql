-- One pass a minute reads one list (2026-12-04).
--
-- Seven jobs ran every minute, each on a connection of its own, each asking
-- its tables whether there was work: the search documents, the workshop
-- notices, the supplier orders, the WhatsApp outbox and the callers of the
-- email, Mercado Pago and store-publication workers. A new connection loads
-- from the catalog every table a statement names before it reads a row, so
-- with every queue empty that was 190 ms and 7.400 blocks a minute, and seven
-- connections starting on the same second of a machine short of memory.
--
-- Who knows there is work is the write that creates it, or a clock an earlier
-- pass already read: a lease, a retry, opening hours, a send time. So they
-- say it. `work_wakeups` gets a row «this worker has something to look at, at
-- this time»; one job a minute reads that list, and on a minute with nothing
-- due it reads nothing else. After a worker runs it is asked when it next
-- needs to look, and that goes into the list too.
--
-- The passes themselves do not change. What changes is when they run: while
-- anything of a worker is unfinished it is called every minute, as before;
-- when nothing is, nobody asks.
--
-- The defense, named as such: every five minutes each worker is woken
-- whatever the list says (`work_heartbeat_v1`). If that call finds work that
-- was due and nobody had announced, the run is recorded as `unannounced`:
-- that is a signal missing here, to be fixed, not the mechanism working.
--
-- To go back: unschedule `vinabike_due_work` and
-- `vinabike_due_work_heartbeat` and schedule again, every minute, the seven
-- calls this replaces (they are the `when` branches of `work_run_internal`).

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- The list. Append-only for whoever writes, and without a unique key: with
-- one, a write would wait for the pass that is taking that same row.
-- ---------------------------------------------------------------------------
create table if not exists public.work_wakeups (
  id bigint generated always as identity primary key,
  worker text not null,
  due_at timestamptz not null default clock_timestamp(),
  -- write: a row changed. rearm: the worker said when to look again.
  -- heartbeat: the defense. install: this migration.
  source text not null default 'write',
  noted_at timestamptz not null default clock_timestamp()
);

create index if not exists work_wakeups_due on public.work_wakeups (due_at);

alter table public.work_wakeups enable row level security;
revoke all on table public.work_wakeups from public, anon, authenticated, service_role;

comment on table public.work_wakeups is
  'Who has work to look at and when. Written by the triggers of the queues '
  'and by run_due_work_v1 itself; read once a minute.';

-- What each call did, when it did something: a run asked by a write or a
-- clock, an error, or work the defense found that nobody had announced.
create table if not exists public.work_runs (
  id bigint generated always as identity primary key,
  worker text not null,
  ran_at timestamptz not null default clock_timestamp(),
  sources text[] not null,
  outcome jsonb,
  error text,
  next_due_at timestamptz,
  unannounced boolean not null default false
);

create index if not exists work_runs_ran_at on public.work_runs (ran_at);

alter table public.work_runs enable row level security;
revoke all on table public.work_runs from public, anon, authenticated, service_role;

comment on column public.work_runs.unannounced is
  'The five-minute defense found work that was due and no write or clock had '
  'announced: a signal is missing in the migration of the wakeups.';

-- ---------------------------------------------------------------------------
-- The signal. Row-level on purpose: a statement that changes no row says
-- nothing, so a pass that finds nothing to update does not wake itself.
-- Nothing here can refuse the write that fired it: one insert into a list
-- without keys or references.
-- ---------------------------------------------------------------------------
create or replace function public.work_wake_from_row()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  -- The arguments are the workers this row concerns.
  for i in 0 .. tg_nargs - 1 loop
    insert into public.work_wakeups (worker) values (tg_argv[i]);
  end loop;
  return null;
end;
$$;

revoke all on function public.work_wake_from_row() from public, anon, authenticated, service_role;

-- A supplier order waits for what WhatsApp says of its message. Only the
-- messages of an order still open wake the pass: the outbox and the receipts
-- of every other message move all day.
create or replace function public.work_wake_supplier_settle()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_message uuid;
begin
  if tg_table_name = 'messages' then
    v_message := new.id;
  else
    v_message := new.message_id;
  end if;
  if exists (
    select 1
      from public.supplier_order_dispatches dispatch
     where dispatch.message_id = v_message
       and dispatch.state in ('queued', 'sent')
  ) then
    insert into public.work_wakeups (worker) values ('supplier_orders');
  end if;
  return null;
end;
$$;

revoke all on function public.work_wake_supplier_settle() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- When each worker next needs to look, read from its own rows. Null: nothing
-- of its own is unfinished. A time not after `p_now`: there is work now.
-- Each mirrors the conditions of the pass or the claim it serves; when one
-- of those changes, this changes with it.
-- ---------------------------------------------------------------------------

-- The search documents: products noted and not rebuilt yet.
create or replace function public.catalog_search_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select case
    when exists (select 1 from public.catalog_search_documents_pending) then p_now
  end;
$$;

-- The WhatsApp outbox: a message waiting to leave, at its time; one that
-- left, when its lease runs out (recover_whatsapp_outbox_v1).
create or replace function public.whatsapp_outbox_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select min(case when outbox.state = 'queued' then outbox.available_at else outbox.lease_until end)
    from public.whatsapp_outbox outbox
   where outbox.state in ('queued', 'dispatched', 'processing', 'sending');
$$;

-- The first moment at or after `p_at` inside the hours in which the workshop
-- writes to its customers: 09:00 to 21:00 of Chile, the hours
-- process_workshop_customer_notices_v1 reads.
create or replace function public.workshop_notice_hours_at_internal(p_at timestamptz)
returns timestamptz
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  select case
           when extract(hour from local.at) >= 9 and extract(hour from local.at) < 21 then p_at
           when extract(hour from local.at) < 9
             then (date_trunc('day', local.at) + interval '9 hours') at time zone 'America/Santiago'
           else (date_trunc('day', local.at) + interval '1 day 9 hours') at time zone 'America/Santiago'
         end
    from (select p_at at time zone 'America/Santiago' as at) local;
$$;

-- The workshop notices by WhatsApp: what a person asked for leaves at its
-- time; the rest inside the hours, or lapses when its life ends. What the
-- pass reads from the events of the last twelve hours has no clock: the
-- writes of those events wake it.
create or replace function public.workshop_notices_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select min(case
               when notice.requested_at is not null then greatest(notice.available_at, p_now)
               else least(
                 public.workshop_notice_hours_at_internal(greatest(notice.available_at, p_now)),
                 greatest(notice.expires_at, p_now))
             end)
    from public.workshop_customer_notices notice
   where notice.channel = 'whatsapp'
     and notice.state = 'pending';
$$;

-- The supplier orders: the next send time of each open order, as
-- process_supplier_order_dispatches_v1 reads it (a working day, from the
-- supplier's hour and before 20:00). Its other half, what WhatsApp answered
-- about an order already sent, has no clock: work_wake_supplier_settle.
create or replace function public.supplier_orders_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select min(case
               when candidate.due_at > p_now then candidate.due_at
               when public.chile_business_day_internal(candidate.local_now::date)
                    and candidate.local_now::time >= candidate.order_send_time
                    and candidate.local_now::time < time '20:00' then p_now
               else public.supplier_order_next_send_at_internal(p_now, candidate.order_send_time)
             end)
    from (
      select supplier.order_send_time,
             p_now at time zone 'America/Santiago' as local_now,
             public.supplier_order_next_send_at_internal(
               greatest(invoice.created_at, coalesce(last_try.due_at, invoice.created_at)),
               supplier.order_send_time) as due_at
        from public.purchase_invoices invoice
        join public.suppliers supplier
          on supplier.id = invoice.supplier_id
         and supplier.tenant_id = invoice.tenant_id
        left join lateral (
          select max(dispatch.due_at) as due_at
            from public.supplier_order_dispatches dispatch
           where dispatch.purchase_invoice_id = invoice.id
             and dispatch.tenant_id = invoice.tenant_id
        ) last_try on true
       where invoice.id in (
               select po.purchase_invoice_id
                 from public.customer_quote_purchase_orders po
                 join public.online_orders o
                   on o.id = po.online_order_id
                  and o.tenant_id = po.tenant_id
                where o.status <> 'cancelled'
             )
         and invoice.status = 'draft'
         and supplier.order_send_time is not null
         and public.supplier_order_auto_send_enabled_internal(invoice.tenant_id)
    ) candidate
   where candidate.due_at is not null;
$$;

-- The email worker: what its three claims would take, and Meta's verdict on
-- the templates, which it asks for every half hour
-- (supabase/functions/_shared/whatsapp_template_reviews.ts).
create or replace function public.transactional_email_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with runtime as (
    select worker.tenant_id, worker.delivery_mode
      from public.transactional_email_worker_runtime worker
     where worker.singleton
       and worker.enabled
       and worker.tenant_id is not null
  )
  select min(due.at)
    from (
      -- claim_transactional_email_outbox_for_tenant
      select case
               when outbox.state = 'leased' then outbox.lease_expires_at
               when outbox.attempt_count >= outbox.max_attempts then p_now
               else outbox.available_at
             end as at
        from public.transactional_email_outbox outbox
        join runtime
          on runtime.tenant_id = outbox.tenant_id
         and runtime.delivery_mode = outbox.delivery_mode
       where outbox.state in ('pending', 'leased')
      union all
      -- claim_customer_quote_messages_v1
      select case
               when message.state = 'sending' then greatest(message.lease_until, message.available_at)
               else message.available_at
             end
        from public.customer_quote_messages message
        join runtime
          on runtime.tenant_id = message.tenant_id
         and runtime.delivery_mode = 'send'
       where message.channel = 'email'
         and message.state in ('pending', 'sending')
         and message.attempt_count < message.max_attempts
      union all
      -- claim_workshop_customer_notices_v1
      select case
               when notice.state = 'sending' then greatest(notice.lease_until, notice.available_at)
               else notice.available_at
             end
        from public.workshop_customer_notices notice
        join runtime
          on runtime.tenant_id = notice.tenant_id
         and runtime.delivery_mode = 'send'
       where notice.channel = 'email'
         and notice.state in ('pending', 'sending')
         and notice.attempt_count < notice.max_attempts
      union all
      select coalesce(
               (select max(review.checked_at)
                  from public.whatsapp_template_reviews review
                 where review.tenant_id = runtime.tenant_id) + interval '30 minutes',
               p_now)
        from runtime
       where runtime.delivery_mode = 'send'
    ) due;
$$;

-- The Mercado Pago worker: a link that runs out, one that someone asked to
-- close before its time, and an unpaid order whose link is over
-- (claim_mercadopago_preference_expirations,
-- claim_mercadopago_order_settlements_v1).
create or replace function public.mercadopago_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select min(due.at)
    from (
      select preference.expires_at as at
        from public.online_order_payment_preferences preference
       where preference.state in ('active', 'expiration_requested', 'expiration_failed', 'expiring')
      union all
      select case
               when preference.state = 'expiring'
                 then greatest(preference.lease_expires_at, preference.next_attempt_at)
               else preference.next_attempt_at
             end
        from public.online_order_payment_preferences preference
       where preference.state in ('expiration_requested', 'expiration_failed', 'expiring')
         and preference.next_attempt_at is not null
      union all
      select greatest(
               o.created_at + interval '40 minutes',
               case
                 when settlement.state in ('retry', 'in_review') then settlement.next_attempt_at
                 when settlement.state = 'checking' then settlement.lease_expires_at
               end,
               (select max(preference.expires_at) + interval '10 minutes'
                  from public.online_order_payment_preferences preference
                 where preference.order_id = o.id
                   and preference.tenant_id = o.tenant_id))
        from public.online_orders o
        left join public.online_order_payment_settlements settlement
          on settlement.order_id = o.id
       where o.payment_method = 'mercadopago'
         and o.status = 'pending'
         and o.payment_status in ('pending', 'failed')
         and o.paid_at is null
         and o.sales_invoice_id is null
         and (
           settlement.order_id is null
           or (settlement.state in ('retry', 'in_review') and settlement.next_attempt_at is not null)
           or settlement.state = 'checking'
         )
         and not exists (
           select 1
             from public.customer_quotes quote
            where quote.online_order_id = o.id
              and quote.tenant_id = o.tenant_id
         )
         and not exists (
           select 1
             from public.online_order_payment_preferences preference
            where preference.order_id = o.id
              and preference.tenant_id = o.tenant_id
              and preference.state = 'creating'
         )
         and not exists (
           select 1
             from public.online_order_inventory_reservations reservation
            where reservation.order_id = o.id
              and reservation.tenant_id = o.tenant_id
              and reservation.state in ('active', 'consuming')
         )
    ) due
   where exists (
     select 1
       from public.mercadopago_preference_worker_runtime worker
      where worker.singleton
        and worker.enabled
   );
$$;

-- The store publication: while a target is switched on it ticks every
-- minute, as it always did; switched off, nobody asks.
create or replace function public.storefront_publication_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select case
    when exists (
      select 1
        from public.storefront_publication_targets target
       where target.dispatch_enabled is true
    ) then p_now
  end;
$$;

-- ---------------------------------------------------------------------------
-- The workers: one name, one pass, one clock.
-- ---------------------------------------------------------------------------
create or replace function public.work_workers_internal()
returns text[]
language sql
immutable
set search_path = pg_catalog
as $$
  select array[
    'catalog_search',
    'mercadopago',
    'storefront_publication',
    'supplier_orders',
    'transactional_email',
    'whatsapp_outbox',
    'workshop_notices'
  ];
$$;

create or replace function public.work_run_internal(p_worker text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return jsonb_build_object('rebuilt', public.catalog_search_documents_refresh_v1());
    when 'mercadopago' then
      return jsonb_build_object('request_id', public.invoke_mercadopago_preference_worker());
    when 'storefront_publication' then
      return jsonb_build_object('request_id', private.invoke_storefront_publication_dispatcher());
    when 'supplier_orders' then
      return public.process_supplier_order_dispatches_v1();
    when 'transactional_email' then
      return jsonb_build_object('request_id', public.invoke_transactional_email_worker());
    when 'whatsapp_outbox' then
      -- Recovery first, as in the job this replaces: what it puts back in
      -- the queue leaves in the same call.
      perform public.recover_whatsapp_outbox_v1();
      return jsonb_build_object('dispatched', public.dispatch_whatsapp_outbox_v1());
    when 'workshop_notices' then
      return public.process_workshop_customer_notices_v1();
    else
      return jsonb_build_object('unknown_worker', p_worker);
  end case;
end;
$$;

create or replace function public.work_next_due_internal(p_worker text, p_now timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return public.catalog_search_next_due_internal(p_now);
    when 'mercadopago' then
      return public.mercadopago_next_due_internal(p_now);
    when 'storefront_publication' then
      return public.storefront_publication_next_due_internal(p_now);
    when 'supplier_orders' then
      return public.supplier_orders_next_due_internal(p_now);
    when 'transactional_email' then
      return public.transactional_email_next_due_internal(p_now);
    when 'whatsapp_outbox' then
      return public.whatsapp_outbox_next_due_internal(p_now);
    when 'workshop_notices' then
      return public.workshop_notices_next_due_internal(p_now);
    else
      return null;
  end case;
end;
$$;

-- ---------------------------------------------------------------------------
-- The pass of every minute.
-- ---------------------------------------------------------------------------
create or replace function public.run_due_work_v1()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_due record;
  v_now timestamptz;
  v_before timestamptz;
  v_after timestamptz;
  v_known boolean;
  v_ran boolean;
  v_outcome jsonb;
  v_error text;
  v_unannounced boolean;
  v_count integer := 0;
begin
  -- The only statement of a minute with nothing due. plpgsql plans a
  -- statement the first time it runs, so the rest costs nothing then.
  if not exists (
    select 1 from public.work_wakeups wakeup where wakeup.due_at <= clock_timestamp()
  ) then
    return 0;
  end if;

  for v_due in
    with taken as (
      delete from public.work_wakeups wakeup
       where wakeup.due_at <= clock_timestamp()
      returning wakeup.worker, wakeup.source
    )
    select taken.worker,
           array_agg(distinct taken.source order by taken.source) as sources
      from taken
     group by taken.worker
     -- The two that act as a person set the claims of the session: last, so
     -- no other worker runs with what they leave.
     order by (taken.worker in ('supplier_orders', 'workshop_notices')), taken.worker
  loop
    v_now := clock_timestamp();
    v_before := null;
    v_after := null;
    v_known := true;
    v_ran := false;
    v_outcome := null;
    v_error := null;

    begin
      v_before := public.work_next_due_internal(v_due.worker, v_now);
    exception when others then
      v_known := false;
      v_error := 'next_due: ' || sqlerrm;
    end;

    if v_known and v_due.sources = array['rearm'] and (v_before is null or v_before > v_now) then
      -- Only its own clock asked for this call, and what it was waiting for
      -- finished meanwhile.
      null;
    else
      -- A worker that fails does not hold the others: its work is undone,
      -- the error is kept and it is called again next minute.
      begin
        v_outcome := public.work_run_internal(v_due.worker);
        v_ran := true;
        v_count := v_count + 1;
      exception when others then
        v_error := concat_ws(' | ', v_error, 'run: ' || sqlerrm);
      end;
    end if;

    begin
      v_after := public.work_next_due_internal(v_due.worker, clock_timestamp());
    exception when others then
      v_error := concat_ws(' | ', v_error, 'next_due: ' || sqlerrm);
    end;
    if v_error is not null then
      -- It cannot be told when: every minute, as before this migration.
      v_after := clock_timestamp();
    end if;

    if v_after is not null then
      insert into public.work_wakeups (worker, due_at, source)
      select v_due.worker, greatest(v_after, clock_timestamp()), 'rearm'
       where not exists (
         select 1
           from public.work_wakeups wakeup
          where wakeup.worker = v_due.worker
            and wakeup.due_at <= greatest(v_after, clock_timestamp())
       );
    end if;

    -- What is kept of the call. Keeping it never stops the pass.
    begin
      -- The defense found something: by the clock of the worker, or because
      -- the pass says it did work.
      v_unannounced := v_due.sources = array['heartbeat']
        and (
          (v_known and v_before is not null and v_before <= v_now)
          or exists (
            select 1
              from jsonb_each(coalesce(v_outcome, '{}'::jsonb)) as part(key, value)
             where part.key not in ('request_id', 'waiting')
               and case
                     when jsonb_typeof(part.value) = 'number' then (part.value #>> '{}')::numeric > 0
                     else false
                   end
          )
        );

      if v_error is not null or v_unannounced or (v_ran and v_due.sources <> array['heartbeat']) then
        insert into public.work_runs (worker, sources, outcome, error, next_due_at, unannounced)
        values (v_due.worker, v_due.sources, v_outcome, left(v_error, 2000), v_after, v_unannounced);
      end if;
    exception when others then
      null;
    end;
  end loop;

  return v_count;
end;
$$;

-- The defense.
create or replace function public.work_heartbeat_v1()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_count integer;
begin
  insert into public.work_wakeups (worker, source)
  select worker, 'heartbeat'
    from unnest(public.work_workers_internal()) as worker;
  get diagnostics v_count = row_count;
  delete from public.work_runs where ran_at < clock_timestamp() - interval '14 days';
  return v_count;
end;
$$;

do $$
declare
  v_function text;
begin
  foreach v_function in array array[
    'public.catalog_search_next_due_internal(timestamptz)',
    'public.whatsapp_outbox_next_due_internal(timestamptz)',
    'public.workshop_notice_hours_at_internal(timestamptz)',
    'public.workshop_notices_next_due_internal(timestamptz)',
    'public.supplier_orders_next_due_internal(timestamptz)',
    'public.transactional_email_next_due_internal(timestamptz)',
    'public.mercadopago_next_due_internal(timestamptz)',
    'public.storefront_publication_next_due_internal(timestamptz)',
    'public.work_workers_internal()',
    'public.work_run_internal(text)',
    'public.work_next_due_internal(text, timestamptz)',
    'public.run_due_work_v1()',
    'public.work_heartbeat_v1()'
  ]
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', v_function);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Who says there is work. One row per trigger: the table, a name, the event,
-- the condition on the row (empty: any row) and the workers it concerns.
-- A condition names only columns of the row, never a function: it is the
-- writer who evaluates it.
-- ---------------------------------------------------------------------------
do $$
declare
  v_signal record;
begin
  for v_signal in
    select *
      from (values
        -- The search documents: a product was noted.
        ('catalog_search_documents_pending', 'work_wake_insert', 'insert', '',
         array['catalog_search']),

        -- The WhatsApp outbox: a message entered the queue, or left with a
        -- lease that can run out.
        ('whatsapp_outbox', 'work_wake_insert', 'insert', '',
         array['whatsapp_outbox']),
        ('whatsapp_outbox', 'work_wake_update', 'update',
         $w$new.state in ('queued', 'dispatched', 'processing', 'sending')
            and (old.state, old.available_at, old.lease_until)
                is distinct from (new.state, new.available_at, new.lease_until)$w$,
         array['whatsapp_outbox']),
        ('whatsapp_outbox_runtime', 'work_wake_change', 'insert or update', '',
         array['whatsapp_outbox']),

        -- The workshop notices: the three events they are written from, a
        -- job that became one the workshop writes about, a notice waiting to
        -- leave, and the switches of each channel.
        ('mechanic_job_creations', 'work_wake_insert', 'insert',
         $w$new.job_id is not null$w$,
         array['workshop_notices']),
        ('mechanic_job_creations', 'work_wake_update', 'update',
         $w$new.job_id is not null
            and (old.completed_at, old.job_id) is distinct from (new.completed_at, new.job_id)$w$,
         array['workshop_notices']),
        ('mechanic_job_status_transitions', 'work_wake_insert', 'insert', '',
         array['workshop_notices']),
        ('mechanic_job_delivery_events', 'work_wake_insert', 'insert',
         $w$new.event_kind = 'delivered'$w$,
         array['workshop_notices']),
        ('mechanic_jobs', 'work_wake_update', 'update',
         $w$(old.intake_kind, old.workflow_kind) is distinct from (new.intake_kind, new.workflow_kind)$w$,
         array['workshop_notices']),
        ('workshop_customer_notices', 'work_wake_insert_whatsapp', 'insert',
         $w$new.channel = 'whatsapp' and new.state = 'pending'$w$,
         array['workshop_notices']),
        ('workshop_customer_notices', 'work_wake_update_whatsapp', 'update',
         $w$new.channel = 'whatsapp' and new.state = 'pending'
            and (old.state, old.available_at, old.expires_at, old.requested_at)
                is distinct from (new.state, new.available_at, new.expires_at, new.requested_at)$w$,
         array['workshop_notices']),
        ('workshop_customer_notices', 'work_wake_insert_email', 'insert',
         $w$new.channel = 'email' and new.state = 'pending'$w$,
         array['transactional_email']),
        ('workshop_customer_notices', 'work_wake_update_email', 'update',
         $w$new.channel = 'email' and new.state = 'pending'
            and (old.state, old.available_at, old.attempt_count)
                is distinct from (new.state, new.available_at, new.attempt_count)$w$,
         array['transactional_email']),
        ('company_settings', 'work_wake_insert', 'insert',
         $w$new.key like 'workshop_notices_%' or new.key = 'supplier_order_auto_send_enabled'$w$,
         array['workshop_notices', 'transactional_email', 'supplier_orders']),
        ('company_settings', 'work_wake_update', 'update',
         $w$(old.key, old.value) is distinct from (new.key, new.value)
            and (new.key like 'workshop_notices_%' or new.key = 'supplier_order_auto_send_enabled'
                 or old.key like 'workshop_notices_%' or old.key = 'supplier_order_auto_send_enabled')$w$,
         array['workshop_notices', 'transactional_email', 'supplier_orders']),
        ('company_settings', 'work_wake_delete', 'delete',
         $w$old.key like 'workshop_notices_%' or old.key = 'supplier_order_auto_send_enabled'$w$,
         array['workshop_notices', 'transactional_email', 'supplier_orders']),
        ('transactional_email_settings', 'work_wake_change', 'insert or update or delete', '',
         array['workshop_notices', 'transactional_email']),
        ('whatsapp_channels', 'work_wake_change', 'insert or delete', '',
         array['workshop_notices']),
        ('whatsapp_channels', 'work_wake_update', 'update',
         $w$old.is_active is distinct from new.is_active$w$,
         array['workshop_notices']),

        -- The supplier orders: an order tied to a sale, one that opens or
        -- closes, the supplier's hour, a sale cancelled or restored, and the
        -- holidays.
        ('customer_quote_purchase_orders', 'work_wake_change', 'insert or update or delete', '',
         array['supplier_orders']),
        ('purchase_invoices', 'work_wake_update', 'update',
         $w$old.status is distinct from new.status and (old.status = 'draft' or new.status = 'draft')$w$,
         array['supplier_orders']),
        ('suppliers', 'work_wake_update', 'update',
         $w$old.order_send_time is distinct from new.order_send_time$w$,
         array['supplier_orders']),
        ('online_orders', 'work_wake_update_cancelled', 'update',
         $w$old.status is distinct from new.status and (old.status = 'cancelled' or new.status = 'cancelled')$w$,
         array['supplier_orders']),
        ('chile_public_holidays', 'work_wake_change', 'insert or delete', '',
         array['supplier_orders']),
        ('chile_public_holidays', 'work_wake_update', 'update',
         $w$old.holiday_date is distinct from new.holiday_date$w$,
         array['supplier_orders']),

        -- The email worker: a message that can be claimed, in its three
        -- queues (the notices are above), and its switch.
        ('transactional_email_outbox', 'work_wake_insert', 'insert',
         $w$new.state = 'pending'$w$,
         array['transactional_email']),
        ('transactional_email_outbox', 'work_wake_update', 'update',
         $w$new.state = 'pending'
            and (old.state, old.available_at, old.attempt_count)
                is distinct from (new.state, new.available_at, new.attempt_count)$w$,
         array['transactional_email']),
        ('customer_quote_messages', 'work_wake_insert', 'insert',
         $w$new.channel = 'email' and new.state = 'pending'$w$,
         array['transactional_email']),
        ('customer_quote_messages', 'work_wake_update', 'update',
         $w$new.channel = 'email' and new.state = 'pending'
            and (old.state, old.available_at, old.attempt_count)
                is distinct from (new.state, new.available_at, new.attempt_count)$w$,
         array['transactional_email']),
        ('transactional_email_worker_runtime', 'work_wake_insert', 'insert', '',
         array['transactional_email']),
        -- Not the columns the caller itself writes on every call.
        ('transactional_email_worker_runtime', 'work_wake_update', 'update',
         $w$(old.enabled, old.tenant_id, old.delivery_mode)
            is distinct from (new.enabled, new.tenant_id, new.delivery_mode)$w$,
         array['transactional_email']),

        -- The Mercado Pago worker: a payment link, the settlement of an
        -- order, the order itself, a reservation that lets it go, and its
        -- switch.
        ('online_order_payment_preferences', 'work_wake_insert', 'insert', '',
         array['mercadopago']),
        ('online_order_payment_preferences', 'work_wake_update', 'update',
         $w$(old.state, old.expires_at, old.next_attempt_at)
            is distinct from (new.state, new.expires_at, new.next_attempt_at)$w$,
         array['mercadopago']),
        ('online_order_payment_settlements', 'work_wake_insert', 'insert', '',
         array['mercadopago']),
        ('online_order_payment_settlements', 'work_wake_update', 'update',
         $w$(old.state, old.next_attempt_at) is distinct from (new.state, new.next_attempt_at)$w$,
         array['mercadopago']),
        ('online_orders', 'work_wake_insert_mercadopago', 'insert',
         $w$new.payment_method = 'mercadopago'$w$,
         array['mercadopago']),
        ('online_orders', 'work_wake_update_mercadopago', 'update',
         $w$(old.payment_method = 'mercadopago' or new.payment_method = 'mercadopago')
            and (old.payment_method, old.status, old.payment_status, old.paid_at, old.sales_invoice_id)
                is distinct from
                (new.payment_method, new.status, new.payment_status, new.paid_at, new.sales_invoice_id)$w$,
         array['mercadopago']),
        ('online_order_inventory_reservations', 'work_wake_update', 'update',
         $w$old.state is distinct from new.state$w$,
         array['mercadopago']),
        ('mercadopago_preference_worker_runtime', 'work_wake_insert', 'insert', '',
         array['mercadopago']),
        ('mercadopago_preference_worker_runtime', 'work_wake_update', 'update',
         $w$old.enabled is distinct from new.enabled$w$,
         array['mercadopago']),

        -- The store publication: its switch.
        ('storefront_publication_targets', 'work_wake_insert', 'insert',
         $w$new.dispatch_enabled is true$w$,
         array['storefront_publication']),
        ('storefront_publication_targets', 'work_wake_update', 'update',
         $w$old.dispatch_enabled is distinct from new.dispatch_enabled$w$,
         array['storefront_publication'])
      ) as signal(table_name, trigger_name, events, condition, workers)
  loop
    if to_regclass('public.' || quote_ident(v_signal.table_name)) is null then
      raise exception 'work wakeups: the table % does not exist', v_signal.table_name;
    end if;
    if not v_signal.workers <@ public.work_workers_internal() then
      raise exception 'work wakeups: % names a worker that does not exist', v_signal.trigger_name;
    end if;
    execute format('drop trigger if exists %I on public.%I', v_signal.trigger_name, v_signal.table_name);
    execute format(
      'create trigger %I after %s on public.%I for each row %s execute function public.work_wake_from_row(%s)',
      v_signal.trigger_name,
      v_signal.events,
      v_signal.table_name,
      case when v_signal.condition = '' then '' else 'when (' || v_signal.condition || ')' end,
      (select string_agg(quote_literal(worker), ', ') from unnest(v_signal.workers) as worker));
  end loop;
end;
$$;

-- What WhatsApp answers about the message of a supplier order.
drop trigger if exists work_wake_supplier_settle on public.messages;
create trigger work_wake_supplier_settle
  after update on public.messages
  for each row
  when (old.external_status is distinct from new.external_status)
  execute function public.work_wake_supplier_settle();

drop trigger if exists work_wake_supplier_settle on public.whatsapp_outbox;
create trigger work_wake_supplier_settle
  after update on public.whatsapp_outbox
  for each row
  when (old.state is distinct from new.state)
  execute function public.work_wake_supplier_settle();

-- ---------------------------------------------------------------------------
-- The alarm of a slow database judges the starts of the scheduled jobs of
-- the last ten minutes, and asked for twenty of them before saying anything:
-- with seven jobs a minute there were eighty. Now there are some twenty-four,
-- and a window with a few fewer would never ring: counting only the jobs
-- that stay, the week of history kept on 2026-12-04 has windows of
-- seventeen. Fifteen is still enough not to judge by two or three late
-- starts, and over those 2.114 windows it rings in the same nineteen as
-- before, no more and no fewer.
-- ---------------------------------------------------------------------------
create or replace function public.database_strain_verdict_internal(
  p_runs integer,
  p_bad integer,
  p_recent_runs integer,
  p_recent_bad integer
)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  select coalesce(p_runs, 0) >= 15
     and coalesce(p_bad, 0) * 100 >= 30 * coalesce(p_runs, 0)
     and coalesce(p_recent_runs, 0) > 0
     and coalesce(p_recent_bad, 0) * 100 >= 25 * coalesce(p_recent_runs, 0)
$$;

-- ---------------------------------------------------------------------------
-- Everything is looked at once now: whatever was pending when the seven jobs
-- stop is taken by the first pass, and each worker leaves its clock set.
-- ---------------------------------------------------------------------------
insert into public.work_wakeups (worker, source)
select worker, 'install'
  from unnest(public.work_workers_internal()) as worker;

do $$
declare
  v_job record;
begin
  -- The copy of the production shape and a bare local database have no
  -- pg_cron.
  if to_regclass('cron.job') is null then
    return;
  end if;
  for v_job in
    select job.jobid
      from cron.job job
     where job.jobname in (
       'catalog_search_documents_refresh',
       'vinabike_mercadopago_preference_worker',
       'vinabike_storefront_publication_dispatcher',
       'vinabike_supplier_order_dispatch',
       'vinabike_transactional_email_worker',
       'vinabike_whatsapp_outbox',
       'vinabike_workshop_customer_notices',
       'vinabike_due_work',
       'vinabike_due_work_heartbeat'
     )
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;
  perform cron.schedule('vinabike_due_work', '* * * * *', 'select public.run_due_work_v1();');
  perform cron.schedule('vinabike_due_work_heartbeat', '3-59/5 * * * *', 'select public.work_heartbeat_v1();');
end;
$$;

commit;
