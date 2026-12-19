-- Vuelta atrás de 20261219100000: «Disponible» vuelve a restar el promedio de los sueldos, y «Hoy»
-- deja de nombrarlos. No cambia ninguna nómina ni ningún pago.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  v_body text := pg_get_functiondef('public.cash_ahead_internal(uuid, integer, timestamptz)'::regprocedure);
  v_now constant text := $now$    -- La semana se paga el lunes que sigue, y la que terminó, mientras no esté pagada. Si su
    -- nómina está guardada, lo que falta pagar de ella; si no, el promedio.
    select 'wages:' || turn.monday::date, 'wages', null, turn.monday::date, coalesce(owed.amount, v_wages), turn.monday::date + 7,
           coalesce(owed.estimated, true), false, owed.voucher_id
      from generate_series((v_monday - 7)::timestamp, (v_until - 7)::timestamp, interval '7 days') turn(monday)
      left join public.wages_owed_internal(p_tenant_id, p_now) owed on owed.week = turn.monday::date
     where coalesce(owed.amount, v_wages) > 0
$now$;
  v_before constant text := $before$    -- La semana se paga el lunes que sigue.
    select 'wages:' || week::date, 'wages', null, week::date, v_wages, week::date + 7, true, false, null
      from generate_series(v_monday::timestamp, (v_until - 7)::timestamp, interval '7 days') week where v_wages > 0
    union all
    -- Y la que terminó, mientras no esté pagada.
    select 'wages:' || (v_monday - 7), 'wages', null, v_monday - 7, coalesce(ended.total_amount, v_wages), v_monday, ended.total_amount is null, false, null
      from (select 1) one
      left join lateral (
        select voucher.total_amount, voucher.status, voucher.paid_at
          from public.payroll_vouchers voucher
         where voucher.tenant_id = p_tenant_id and voucher.period_start = v_monday - 7 and voucher.total_amount > 0
         order by voucher.created_at desc limit 1) ended on true
     where v_wages > 0 and not coalesce(ended.status = 'paid' and ended.paid_at::date <= v_today, false)
$before$;
begin
  if (length(v_body) - length(replace(v_body, v_now, ''))) / length(v_now) <> 1 then
    raise exception 'cash_ahead_internal ya no es la de 20261219100000';
  end if;
  execute replace(v_body, v_now, v_before);
end
$patch$;

create or replace function public.agent_today_bills_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with place as (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  )
  select 'bill:' || bill.bill_key, case when bill.unclear then 'bill_unclear' else 'bill_due' end,
         case when not bill.unclear and bill.due_on <= place.today + 1 then 'first' else 'calm' end, 'owner',
         case when bill.unclear then 5 else 3 end::numeric, bill.due_on::timestamp at time zone 'UTC', null::timestamptz,
         jsonb_build_object('bill', jsonb_strip_nulls(jsonb_build_object(
           'key', bill.bill_key, 'kind', bill.kind, 'title', public.bill_title_internal(bill.kind, bill.label, bill.month),
           'amount', bill.amount::bigint, 'on', bill.due_on, 'estimated', case when bill.estimated then true end)))
    from place cross join lateral public.bills_ahead_internal(p_tenant_id, place.today + 5, p_now) bill
   where bill.kind in ('vat', 'monthly', 'planned')
$function$;

do $patch$
declare
  v_body text := pg_get_functiondef((select p.oid from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname = 'assistant_available_funds_v1'));
begin
  v_body := replace(v_body, $t$partition by bill.value->>'kind' = 'wages', bill.value ? 'estimated' order by$t$, $t$partition by bill.value->>'kind' = 'wages' order by$t$);
  v_body := replace(v_body, $t$case when bills.wages and bills.bill ? 'estimated' then 'Sueldos, cada lunes' when bills.wages then 'Sueldos de la semana' else$t$, $t$case when bills.wages then 'Sueldos, cada lunes' else$t$);
  execute v_body;
end
$patch$;

drop function public.wages_owed_internal(uuid, timestamptz);
commit;
