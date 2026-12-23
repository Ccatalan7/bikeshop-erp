-- El cliente recibe la cuenta y tiene un día; si se le pasa, nadie le dice
-- nada y la venta se pierde callada (R-186). Unas cuatro horas antes de que
-- venza lo apartado sale un recordatorio con la misma cuenta y hasta cuándo se
-- lo guardan. El texto es del editor: vacío, no sale nada.
begin;
set local lock_timeout = '5s';

alter table public.online_transfer_stock
  -- Cuándo toca recordarle. Se vacía al enviarlo, al pagarse o al dejar de estar confirmado.
  add column remind_at timestamptz,
  add column reminded_at timestamptz;
create index online_transfer_remind on public.online_transfer_stock(remind_at) where remind_at is not null;

alter table public.online_order_events
  drop constraint online_order_events_check,
  drop constraint online_order_events_event_type_check,
  add constraint online_order_events_event_type_check check (event_type in ('order_created', 'status_transition',
    'payment_transition', 'internal_note_updated', 'test_flag_changed', 'transfer_stock_confirmed',
    'transfer_stock_missing', 'transfer_reminder')),
  add constraint online_order_events_check check (
    (event_type = 'status_transition' and to_status is not null)
    or (event_type = 'payment_transition' and to_payment_status is not null)
    or event_type not in ('status_transition', 'payment_transition'));
alter table public.transactional_email_outbox
  drop constraint transactional_email_outbox_message_kind_check,
  add constraint transactional_email_outbox_message_kind_check check (message_kind in ('order_received',
    'payment_confirmed', 'processing', 'ready_for_pickup', 'shipped', 'delivered', 'cancelled', 'refund_completed',
    'mercadopago_payment_voucher_available', 'payment_voucher_available', 'tax_document_issued',
    'transfer_stock_confirmed', 'transfer_stock_missing', 'transfer_reminder'));

-- Hasta cuándo se le guarda. Lo que no lleva stock no se aparta ni vence.
create function public.online_transfer_until_internal(p_tenant_id uuid, p_order_id uuid) returns timestamptz
language sql stable security definer set search_path = pg_catalog, public as $$
  select min(r.expires_at) from public.online_order_inventory_reservations r
   where r.tenant_id = p_tenant_id and r.order_id = p_order_id
     and r.state = 'active' and r.expires_at > clock_timestamp()
$$;

-- Cuatro horas antes; si eso es de madrugada, a las nueve, y si ya no
-- alcanza, la tarde anterior. Con un plazo tan corto que llegaría pegado al
-- correo de la cuenta, no hay recordatorio.
create function public.online_transfer_remind_at_internal(p_tenant_id uuid, p_from timestamptz, p_until timestamptz) returns timestamptz
language sql stable security definer set search_path = pg_catalog, public as $$
  select case when at_time >= p_from + interval '3 hours' then at_time end
    from (select case when p_until - interval '4 hours' >= morning then p_until - interval '4 hours'
                      when morning <= p_until - interval '1 hour' then morning
                      else morning - interval '13 hours' end as at_time
            from (select (date_trunc('day', p_until at time zone zone.name) + interval '9 hours') at time zone zone.name as morning
                    from (select coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago') as name
                            from public.tenants t where t.id = p_tenant_id) zone) day) best
$$;

-- Le toca a quien ya tiene la cuenta, no ha pagado ni mandado nada por revisar.
create function public.online_transfer_remind_internal(p_tenant_id uuid, p_order_id uuid) returns boolean
language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  o public.online_orders;
  s public.online_transfer_stock;
  copy jsonb;
  ev uuid;
begin
  select * into strict o from public.online_orders where tenant_id = p_tenant_id and id = p_order_id for update;
  update public.online_transfer_stock set remind_at = null
   where tenant_id = p_tenant_id and order_id = p_order_id returning * into s;
  copy := public.online_transfer_copy_internal(p_tenant_id, 'transfer_reminder');
  if s.confirmed_at is null or s.reminded_at is not null or o.payment_status <> 'pending'
     or public.online_transfer_mode_internal(p_tenant_id) <> 'live' or not public.online_transfer_applies_internal(o)
     or public.online_transfer_until_internal(p_tenant_id, p_order_id) is null
     or nullif(copy->>'subject', '') is null or nullif(copy#>>'{transfer,body}', '') is null
     or exists (select from public.online_transfer_receipts r
                 where r.tenant_id = p_tenant_id and r.order_id = p_order_id and r.state in ('queued', 'review')) then
    return false;
  end if;
  insert into public.online_order_events(tenant_id, order_id, event_type, changed, result_version, operation_key,
      request_snapshot, response_snapshot, occurred_at)
    values (p_tenant_id, o.id, 'transfer_reminder', true, o.version,
      'transfer_reminder:' || o.id || ':' || extract(epoch from s.confirmed_at)::bigint,
      '{"source":"clock"}', '{}', clock_timestamp()) returning id into ev;
  update public.online_transfer_stock set reminded_at = clock_timestamp()
   where tenant_id = p_tenant_id and order_id = p_order_id;
  return exists (select from public.transactional_email_outbox b where b.tenant_id = p_tenant_id and b.order_event_id = ev);
end
$$;
revoke all on function public.online_transfer_until_internal(uuid, uuid), public.online_transfer_remind_at_internal(uuid, timestamptz, timestamptz),
  public.online_transfer_remind_internal(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function public.online_transfers_next_due_internal(p_now timestamptz) returns timestamptz
language sql stable security definer set search_path = pg_catalog, public as $$
  select least((select min(s.clock_at) from public.online_transfer_stock s where s.clock_at is not null),
               (select min(s.remind_at) from public.online_transfer_stock s where s.remind_at is not null))
$$;

create or replace function public.online_transfer_unconfirm_internal(p_tenant_id uuid, p_order_id uuid) returns void
language sql security definer set search_path = pg_catalog, public as $$
  update public.online_transfer_stock s
     set confirmed_at = null, notified_at = null, confirmed_by_clock = false, remind_at = null, reminded_at = null
    from public.online_orders o
   where s.tenant_id = p_tenant_id and s.order_id = p_order_id and s.confirmed_at is not null
     and o.tenant_id = s.tenant_id and o.id = s.order_id and o.payment_status = 'pending'
$$;

do $patch$
declare
  src text;
  spec record;
  fn text;
begin
  foreach fn in array array[
    'public.online_transfer_copy_internal(uuid,text)',
    'public.online_transfer_state_internal(public.online_orders)',
    'public.enqueue_transactional_email_from_order_event_id(uuid)',
    'public.online_transfer_confirm_internal(uuid,uuid,boolean,uuid)',
    'public.online_transfers_run_internal(timestamptz)',
    'public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)']
  loop
    src := pg_get_functiondef(fn::regprocedure);
    for spec in select * from (values
      ('public.online_transfer_copy_internal(uuid,text)',
       $a$when 'transfer_stock_missing' then 'missing'$a$,
       $n$when 'transfer_stock_missing' then 'missing'
    when 'transfer_reminder' then 'reminder'$n$),
      ('public.online_transfer_copy_internal(uuid,text)', $a$if k='confirmed' then$a$, $n$if k in ('confirmed','reminder') then$n$),

      -- La ficha dice hasta cuándo está apartado y si ya se le recordó.
      ('public.online_transfer_state_internal(public.online_orders)',
       $a$'notified_at', s.notified_at,$a$,
       $n$'notified_at', s.notified_at, 'reminded_at', s.reminded_at,
    'reserved_until', case when s.confirmed_at is not null then public.online_transfer_until_internal(o.tenant_id, o.id) end,$n$),

      ('public.enqueue_transactional_email_from_order_event_id(uuid)',
       $a$when v_event.event_type in ('transfer_stock_confirmed','transfer_stock_missing')$a$,
       $n$when v_event.event_type in ('transfer_stock_confirmed','transfer_stock_missing','transfer_reminder')$n$),
      ('public.enqueue_transactional_email_from_order_event_id(uuid)',
       $a$if v_message_kind in ('order_received','transfer_stock_confirmed','transfer_stock_missing',$a$,
       $n$if v_message_kind in ('order_received','transfer_stock_confirmed','transfer_stock_missing','transfer_reminder',$n$),
      ('public.enqueue_transactional_email_from_order_event_id(uuid)',
       $a$(v_transfer->'transfer') || jsonb_build_object('subject',v_transfer->>'subject'));$a$,
       $n$(v_transfer->'transfer') || jsonb_strip_nulls(jsonb_build_object('subject',v_transfer->>'subject',
        'reservedUntil',case when v_message_kind in ('transfer_stock_confirmed','transfer_reminder')
          then public.online_transfer_until_internal(v_order.tenant_id,v_order.id) end)));$n$),
      ('public.enqueue_transactional_email_from_order_event_id(uuid)',
       $a$if (v_message_kind in ('transfer_stock_confirmed','transfer_stock_missing') and v_transfer is null)$a$,
       $n$if (v_message_kind in ('transfer_stock_confirmed','transfer_stock_missing','transfer_reminder') and v_transfer is null)$n$),

      ('public.online_transfer_confirm_internal(uuid,uuid,boolean,uuid)',
       $a$    insert into public.online_transfer_stock as s (tenant_id, order_id, confirmed_at, notified_at, confirmed_by_clock)
    values (t, o.id, case when not notify then at_time end, case when notify then at_time end, clock)$a$,
       $n$    insert into public.online_transfer_stock as s (tenant_id, order_id, confirmed_at, notified_at, confirmed_by_clock, remind_at)
    values (t, o.id, case when not notify then at_time end, case when notify then at_time end, clock,
      case when not notify then public.online_transfer_remind_at_internal(t, at_time, public.online_transfer_until_internal(t, o.id)) end)$n$),
      ('public.online_transfer_confirm_internal(uuid,uuid,boolean,uuid)',
       $a$confirmed_by_clock = excluded.confirmed_by_clock, clock_at = null;$a$,
       $n$confirmed_by_clock = excluded.confirmed_by_clock, clock_at = null,
          remind_at = excluded.remind_at, reminded_at = null;$n$),

      ('public.online_transfers_run_internal(timestamptz)',
       $a$  held integer := 0;$a$,
       $n$  held integer := 0;
  reminded integer := 0;$n$),
      ('public.online_transfers_run_internal(timestamptz)',
       $a$  return jsonb_build_object('confirmed', done, 'held', held);$a$,
       $n$  for due in select s.tenant_id, s.order_id from public.online_transfer_stock s
               where s.remind_at <= p_now order by s.remind_at, s.order_id limit 20
  loop
    begin
      if public.online_transfer_remind_internal(due.tenant_id, due.order_id) then reminded := reminded + 1; end if;
    exception when others then
      raise warning 'online_transfers_remind: %', sqlstate;
      update public.online_transfer_stock s set remind_at = null
       where s.tenant_id = due.tenant_id and s.order_id = due.order_id;
    end;
  end loop;
  return jsonb_strip_nulls(jsonb_build_object('confirmed', done, 'held', held, 'reminded', nullif(reminded, 0)));$n$),

      ('public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)',
       $a$and b.message_kind in ('order_received','transfer_stock_missing','transfer_stock_confirmed')$a$,
       $n$and b.message_kind in ('order_received','transfer_stock_missing','transfer_stock_confirmed','transfer_reminder')$n$),
      ('public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)',
       $a$or (b.message_kind='transfer_stock_confirmed' and exists ($a$,
       $n$or (b.message_kind in ('transfer_stock_confirmed','transfer_reminder') and exists ($n$),
      ('public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)',
       $a$or (b.message_kind<>'transfer_stock_confirmed' and exists ($a$,
       $n$or (b.message_kind not in ('transfer_stock_confirmed','transfer_reminder') and exists ($n$)
    ) as x(target, anchor, replacement) where target = fn
    loop
      if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
        raise exception 'Revisar % · %', fn, left(spec.anchor, 60);
      end if;
      src := replace(src, spec.anchor, spec.replacement);
    end loop;
    execute src;
  end loop;
end
$patch$;

commit;
