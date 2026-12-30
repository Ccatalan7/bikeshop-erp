-- «Desde las 14:10» (dueño, 2026-12-29): arriba de «Hoy», lo que pasó desde la última vez que esa persona la miró. Lo que
-- entró, lo que se terminó, la caja que llegó, lo que contestó Claude y lo que quedó sin hacer.
--
-- 1. `today_looks`: hasta cuándo miró cada uno. La pantalla lo dice mientras alguien la usa; quince minutos sin decirlo es
--    haber dejado de mirar, y lo que sigue es otra mirada.
-- 2. `today_since_internal`: qué pasó entre dos horas. La plata, sólo a quien lleva la contabilidad. Una bici terminada dice
--    quién fue sólo si se sabe: el computador es de todos y su cuenta, de uno.
-- 3. `today_since_v1`: anota que mira y contesta lo que pasó mientras no. A los 45 minutos de haber vuelto ya no se repite.
--
-- Con `company_settings.team_chat_mode` (apagado). La app de prueba lo ve (20261231214000).
--
-- Prueba: supabase/tests/what_happened_since_you_looked.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231216000_what_happened_since_you_looked.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.today_looks (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  -- Desde cuándo no miraba (nulo: es la primera vez), cuándo volvió y la última vez que la pantalla lo dijo.
  from_at timestamptz,
  look_at timestamptz not null,
  seen_at timestamptz not null,
  primary key (tenant_id, user_id)
);
comment on table public.today_looks is 'Hasta cuándo miró «Hoy» cada persona (20261231216000).';
alter table public.today_looks enable row level security;
revoke all on public.today_looks from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'array[''staff_browser_notices'']';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, 'array[''staff_browser_notices'', ''today_looks'']');
end
$policy$;

create function public.today_since_internal(p_tenant_id uuid, p_me uuid, p_from timestamptz, p_to timestamptz)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with money as (
    select sum(payment.amount) as amount, count(distinct payment.invoice_id) as sales
      from public.sales_payments payment
     where payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.created_at > p_from and payment.created_at <= p_to
       -- Anotar hoy un pago de otro día no es plata que entró.
       and payment.date > p_from - interval '1 day'
       and coalesce((select public.can_manage_tenant_accounting(p_tenant_id)), false)
  ), moved as (
    select distinct on (step.job_id) step.job_id, step.created_at, step.change_actor, step.created_by
      from public.mechanic_job_timeline step
      join public.job_statuses into_status on into_status.tenant_id = step.tenant_id and into_status.code = step.new_value
      left join public.job_statuses from_status on from_status.tenant_id = step.tenant_id and from_status.code = step.old_value
     where step.tenant_id = p_tenant_id and step.event_type = 'status_changed' and step.created_at > p_from and step.created_at <= p_to
       and step.new_value in ('FINALIZADO', 'ENTREGADO') and coalesce(from_status.stage, '') not in ('para_retirar', 'cerrado')
     order by step.job_id, step.created_at desc
  ), finished as (
    select job.id, moved.created_at,
           concat_ws(' · ', nullif(split_part(btrim(customer.name), ' ', 1), ''),
             coalesce(nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''), job.job_number)) as title,
           coalesce(held.name, case when actor.said ->> 'kind' = 'person' then
             case when jsonb_array_length(coalesce(actor.said -> 'there', '[]')) = 1 then actor.said #>> '{there,0}'
                  when not actor.said ?| array['there', 'also'] then split_part(actor.said ->> 'name', ' ', 1) end end) as who
      from moved
      join public.mechanic_jobs job on job.id = moved.job_id and job.tenant_id = p_tenant_id and job.deleted_at is null
      -- La que volvió atrás no está terminada.
      join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id and status.code in ('FINALIZADO', 'ENTREGADO')
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
      left join lateral (
        select split_part(btrim(concat_ws(' ', employee.first_name)), ' ', 1) as name
          from public.agent_today_assignments given
          join public.employees employee on employee.id = given.employee_id and employee.tenant_id = given.tenant_id
         where given.tenant_id = p_tenant_id and given.subject = 'job:' || job.id and given.created_at <= moved.created_at
           and coalesce(given.outcome, 'advanced') in ('advanced', 'cleared') and coalesce(given.ended_at, moved.created_at) >= moved.created_at - interval '1 minute'
         order by given.created_at desc limit 1) held on true
      left join lateral (
        select public.change_actor_read_internal(p_tenant_id, moved.change_actor, moved.created_by, moved.created_at, false) as said) actor on true
  ), people as (
    select who, count(*) as bikes, max(created_at) as at,
           (jsonb_agg(jsonb_build_object('id', id, 'title', title) order by created_at desc) filter (where title is not null)) as jobs
      from finished group by who
  ), box as (
    select receipt.id, receipt.purchase_invoice_id, receipt.created_at,
           coalesce(nullif(btrim(supplier.name), ''), nullif(btrim(purchase.supplier_name), '')) as supplier,
           (select coalesce(sum(line.shortage_quantity), 0) from public.purchase_receipt_lines line
             where line.tenant_id = p_tenant_id and line.receipt_id = receipt.id) as missing
      from public.purchase_receipts receipt
      join public.purchase_invoices purchase on purchase.id = receipt.purchase_invoice_id and purchase.tenant_id = receipt.tenant_id
      left join public.suppliers supplier on supplier.id = purchase.supplier_id and supplier.tenant_id = purchase.tenant_id
     where receipt.tenant_id = p_tenant_id and receipt.status = 'posted' and receipt.created_at > p_from and receipt.created_at <= p_to
  ), said as (
    select count(distinct reply.conversation_id) as chats
      from public.chat_after_hours_replies reply
     where reply.tenant_id = p_tenant_id and reply.state = 'sent' and not reply.replay and reply.sent_at > p_from and reply.sent_at <= p_to
  ), undone as (
    select distinct on (given.subject) given.title, given.created_at
      from public.agent_today_assignments given
      left join lateral (select item.audience from public.agent_today_items item
                          where item.tenant_id = p_tenant_id and item.item_key = given.item_key order by item.day desc limit 1) row_seen on true
     where given.tenant_id = p_tenant_id and coalesce(given.outcome, 'unfinished') = 'unfinished'
       and given.for_day >= public.tenant_business_date(p_tenant_id, p_from) and given.for_day < public.tenant_business_date(p_tenant_id, p_to)
       and public.agent_today_kind_reaches_me_internal(p_tenant_id, given.kind)
       and (coalesce(row_seen.audience, 'shop') = 'shop' or public.agent_today_owner_internal(p_tenant_id) = p_me)
     order by given.subject, given.created_at desc
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'money', (select jsonb_build_object('amount', money.amount, 'sales', money.sales) from money where money.amount > 0),
    'finished', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('by', people.who, 'bikes', people.bikes, 'jobs', people.jobs)) order by people.bikes desc, people.at desc) from people),
    'boxes', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', box.purchase_invoice_id, 'supplier', box.supplier,
                'missing', nullif(trim_scale(box.missing), 0))) order by box.created_at desc) from box),
    'chats', (select nullif(said.chats, 0) from said),
    'undone', (select jsonb_agg(undone.title order by undone.created_at) from undone)))
$$;

create function public.today_since_v1(p_have timestamptz default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
  v_now timestamptz := clock_timestamp();
  v_look public.today_looks%rowtype;
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  insert into public.today_looks as look (tenant_id, user_id, look_at, seen_at) values (shop, me, v_now, v_now)
  on conflict (tenant_id, user_id) do update
    set from_at = case when look.seen_at < v_now - interval '15 minutes' then look.seen_at else look.from_at end,
        look_at = case when look.seen_at < v_now - interval '15 minutes' then v_now else look.look_at end,
        seen_at = greatest(look.seen_at, v_now)
  returning * into v_look;
  if v_look.from_at is null or v_now > v_look.look_at + interval '45 minutes' then
    return jsonb_build_object('mode', 'on');
  end if;
  -- La pantalla ya lo tiene: sólo avisa que sigue ahí.
  if p_have = v_look.look_at then
    return jsonb_build_object('mode', 'on', 'from', v_look.from_at, 'to', v_look.look_at, 'same', true);
  end if;
  return jsonb_build_object('mode', 'on', 'from', v_look.from_at, 'to', v_look.look_at)
    || public.today_since_internal(shop, me, greatest(v_look.from_at, v_look.look_at - interval '7 days'), v_look.look_at);
end
$$;

revoke all on function public.today_since_internal(uuid, uuid, timestamptz, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.today_since_v1(timestamptz) from public, anon, service_role;
grant execute on function public.today_since_v1(timestamptz) to authenticated;
commit;
