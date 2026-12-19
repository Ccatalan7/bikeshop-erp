-- Los sueldos por pagar son los de la nómina guardada (2026-12-19).
--
-- «Disponible» restaba el promedio de las últimas seis planillas aunque la semana ya estuviera
-- guardada con su monto, y seguía restando el total cuando el sábado se pagaba a una parte en
-- efectivo: esa plata ya había salido de la caja y se contaba dos veces. «Hoy» no nombraba los
-- sueldos: mostraba lo del contador y no la semana que se paga el lunes.
--
-- Una sola regla, `wages_owed_internal`, para «Disponible», «Hoy» y el asistente, que lee
-- «Disponible». Nada de esto paga ni cambia una nómina.
--
-- Prueba: supabase/tests/what_is_left_to_buy.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219100000_wages_owed_are_the_saved_payroll.sql

begin;
set local lock_timeout = '5s';

-- 1. Qué sueldos se deben -------------------------------------------------------------------

create or replace function public.wages_owed_internal(p_tenant_id uuid, p_now timestamptz default now())
returns table (week date, due_on date, amount numeric, voucher_id uuid, estimated boolean)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with place as (
    select zones.zone, (p_now at time zone zones.zone)::date as today,
           date_trunc('week', p_now at time zone zones.zone)::date as monday
      from (select public.workshop_time_zone_internal(p_tenant_id) as zone) zones
  ), saved as (
    select distinct on (voucher.period_start) voucher.id, voucher.period_start, voucher.period_end,
           voucher.status, voucher.paid_at, voucher.total_amount
      from public.payroll_vouchers voucher
     where voucher.tenant_id = p_tenant_id and voucher.status <> 'voided' and voucher.total_amount > 0
     order by voucher.period_start, voucher.created_at desc
  )
  -- Una pagada vuelve en cero: se sabe que no se debe, y no cae en el promedio. Lo que falta de
  -- cada persona se cuenta igual que en Nóminas (`get_payroll_voucher_line_settlements_internal`),
  -- con los pagos hechos hasta ese día.
  select saved.period_start, date_trunc('week', saved.period_end::timestamp)::date + 7,
         case when saved.status = 'paid' and coalesce((saved.paid_at at time zone place.zone)::date <= place.today, true) then 0
              else coalesce((
                select sum(greatest(line.total_amount
                         - coalesce((select sum(payment.amount) from public.expense_payments payment
                                      where payment.tenant_id = p_tenant_id and payment.expense_id = line.expense_id
                                        and (payment.payment_date at time zone place.zone)::date <= place.today), 0)
                         - coalesce((select sum(allocation.amount) from public.employee_advance_allocations allocation
                                      where allocation.tenant_id = p_tenant_id and allocation.voucher_line_id = line.id), 0)
                         - coalesce((select sum(concept.amount) from public.payroll_payment_workspace_concept_dispositions concept
                                      where concept.tenant_id = p_tenant_id and concept.voucher_line_id = line.id
                                        and concept.disposition = 'included_in_payroll_total'), 0), 0))
                  from public.payroll_voucher_lines line
                 where line.tenant_id = p_tenant_id and line.voucher_id = saved.id and line.is_included), saved.total_amount) end,
         saved.id, false
    from place cross join saved
   where saved.period_start >= place.monday - 7 or saved.status <> 'paid'
  union all
  -- La semana que terminó y nadie guardó: las horas marcadas por el valor de cada persona.
  select place.monday - 7, place.monday, worked.amount, null::uuid, true
    from place cross join lateral (
      select round(sum(shift.worked_hours * coalesce(person.hourly_rate, 0))) as amount
        from public.attendances shift
        join public.employees person on person.id = shift.employee_id and person.tenant_id = p_tenant_id
       where shift.tenant_id = p_tenant_id and shift.worked_hours > 0
         and shift.check_in >= (place.monday - 7)::timestamp at time zone place.zone
         and shift.check_in < place.monday::timestamp at time zone place.zone) worked
   where worked.amount > 0 and not exists (select 1 from saved where saved.period_start = place.monday - 7)
$function$;

revoke all on function public.wages_owed_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
comment on function public.wages_owed_internal(uuid, timestamptz) is
  'Los sueldos que se deben, por semana: lo que falta pagar de la nómina guardada (cero si ya se pagó) o, en la semana que terminó sin guardarse, las horas marcadas por su valor.';

-- 2. «Disponible» ---------------------------------------------------------------------------

do $patch$
declare
  v_body text := pg_get_functiondef('public.cash_ahead_internal(uuid, integer, timestamptz)'::regprocedure);
  v_old constant text := $old$    -- La semana se paga el lunes que sigue.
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
$old$;
  v_new constant text := $new$    -- La semana se paga el lunes que sigue, y la que terminó, mientras no esté pagada. Si su
    -- nómina está guardada, lo que falta pagar de ella; si no, el promedio.
    select 'wages:' || turn.monday::date, 'wages', null, turn.monday::date, coalesce(owed.amount, v_wages), turn.monday::date + 7,
           coalesce(owed.estimated, true), false, owed.voucher_id
      from generate_series((v_monday - 7)::timestamp, (v_until - 7)::timestamp, interval '7 days') turn(monday)
      left join public.wages_owed_internal(p_tenant_id, p_now) owed on owed.week = turn.monday::date
     where coalesce(owed.amount, v_wages) > 0
$new$;
  v_count integer := (length(v_body) - length(replace(v_body, v_old, ''))) / length(v_old);
begin
  if v_count <> 1 then
    raise exception 'cash_ahead_internal no es la que se revisó (% coincidencias)', v_count;
  end if;
  execute replace(v_body, v_old, v_new);
end
$patch$;

-- 3. El asistente: la semana guardada con su monto, y las que vienen una sola vez --------------

do $patch$
declare
  v_body text := pg_get_functiondef((select p.oid from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname = 'assistant_available_funds_v1'));
  v_old constant text[] := array[
    $t$row_number() over (partition by bill.value->>'kind' = 'wages' order by bill.n) as turn$t$,
    $t$case when bills.wages then 'Sueldos, cada lunes' else$t$];
  v_new constant text[] := array[
    $t$row_number() over (partition by bill.value->>'kind' = 'wages', bill.value ? 'estimated' order by bill.n) as turn$t$,
    $t$case when bills.wages and bills.bill ? 'estimated' then 'Sueldos, cada lunes' when bills.wages then 'Sueldos de la semana' else$t$];
begin
  for i in 1 .. 2 loop
    if (length(v_body) - length(replace(v_body, v_old[i], ''))) / length(v_old[i]) <> 1 then
      raise exception 'assistant_available_funds_v1 no es la que se revisó (parte %)', i;
    end if;
    v_body := replace(v_body, v_old[i], v_new[i]);
  end loop;
  execute v_body;
end
$patch$;

-- 4. «Hoy», a quien manda ---------------------------------------------------------------------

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
  union all
  -- Los sueldos, desde que la semana está guardada o, si nadie la guardó, desde el lunes.
  select 'bill:wages:' || owed.week, 'bill_due',
         case when owed.due_on <= place.today + 1 then 'first' else 'calm' end, 'owner',
         3::numeric, owed.due_on::timestamp at time zone 'UTC', null::timestamptz,
         jsonb_build_object('bill', jsonb_strip_nulls(jsonb_build_object(
           'key', 'wages:' || owed.week, 'kind', 'wages', 'title', 'Sueldos de la semana',
           'amount', round(owed.amount)::bigint, 'on', owed.due_on, 'estimated', case when owed.estimated then true end,
           'ref', owed.voucher_id)))
    from place cross join lateral public.wages_owed_internal(p_tenant_id, p_now) owed
   where round(owed.amount) > 0 and owed.due_on <= place.today + 5
$function$;

-- 5. Qué son estas tablas, para quien pregunte por la nómina ------------------------------------

comment on table public.payroll_vouchers is
  'Las nóminas, una por semana (period_start es el lunes). draft: guardada y sin pagar; confirmed: con sus gastos hechos; partial: pagada a una parte; paid: pagada; voided: anulada. total_amount es el total de la semana, no lo que falta. Se paga el lunes que sigue.';
comment on table public.payroll_voucher_lines is
  'Una línea por persona en cada nómina: worked_hours y hourly_rate dan total_amount. Cuentan las de is_included; las demás no trabajaron esa semana. Lo pagado son los expense_payments de su expense_id más los anticipos aplicados. Las horas marcadas están en attendances y pueden diferir de las de la nómina si alguien las corrigió.';

commit;
