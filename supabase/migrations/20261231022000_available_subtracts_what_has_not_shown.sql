-- «Disponible» resta lo que la cartola todavía no puede traer, y un sueldo sin pagar no desaparece por viejo.
--
-- El saldo del banco es el de la última cartola. Un pago que venció después y que nadie anotó no está ahí: o ya salió y el saldo no lo
-- sabe, o todavía se debe. Hasta hoy se mostraba aparte, como pregunta, y el total quedaba alto con esa plata. Y una semana de sueldos
-- guardada y sin pagar se borraba sola al lunes siguiente.
--
-- Ahora un pago vencido hace más de tres días, con los mismos plazos de «Hoy» (20261231020000):
--
--   · si la cartola todavía no puede traerlo, se resta: va en `waiting`, con cuánto es y qué es, y `available` es lo que queda;
--   · si alguien contestó que salió del banco también, hasta que la cartola llegue a ese día: contestar no devuelve la plata;
--   · si la cartola ya lo cubre y no lo trae, se debe: va en lo que viene, con hasta qué día se miró.
--
-- `total` sigue siendo la suma de la caja, el banco y las tarjetas. En `bills` una versión instalada encuentra lo mismo que antes: lo que
-- espera lleva `waits`. El presupuesto de compras no mira nada de esto.
--
-- El asistente contesta «¿cuánta plata tengo?» con la misma cifra (`assistant_available_funds_v3`). La v2 queda, con las mismas claves,
-- hasta que la puerta de Claude use la nueva.
--
-- Interruptor: el de la regla, `company_settings.agent_today_statement_mode` = `on`. Los sueldos que se deben se ven siempre.
--
-- Contrato: docs/architecture/cash-ahead-contract.md. Prueba: supabase/tests/available_subtracts_what_has_not_shown.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231022000_available_subtracts_what_has_not_shown.sql, y va antes que la de
-- 20261231020000.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- 1. Cuándo una cartola ya contesta --------------------------------------------------------------------------------------------------

-- Los plazos en un solo lugar: los usan «Hoy», para preguntar, y «Disponible», para saber si se debe o si falta que aparezca.
create function public.bill_statement_covers_internal(p_due_on date, p_late_by_habit boolean, p_through date)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select p_through >= p_due_on + case when p_late_by_habit then 12 else 5 end
$$;
revoke all on function public.bill_statement_covers_internal(date, boolean, date) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.bill_statement_says_internal(date, date, boolean, date, date)', jsonb_build_array(
  jsonb_build_array($a$p_through >= p_due_on + case when p_late_by_habit then 12 else 5 end$a$,
$b$public.bill_statement_covers_internal(p_due_on, p_late_by_habit, p_through)$b$)));

-- 2. Lo que viene, también con lo que ya se contestó ------------------------------------------------------------------------------------

do $$
begin
  if md5((select p.prosrc from pg_proc p where p.oid = 'public.bills_ahead_internal(uuid, date, timestamptz)'::regprocedure)) <> 'c4eb809f773d82ced256e6434714a68e' then
    raise exception 'bills_ahead_internal cambió desde que se escribió esta migración: pasa ese cambio a bills_ahead_all_internal';
  end if;
end;
$$;

-- La cuenta de siempre, sin sacar lo contestado: de dónde se dijo que salió, qué día, cuánto y cuándo lo contestaron.
create function public.bills_ahead_all_internal(p_tenant_id uuid, p_until date, p_now timestamptz default now())
returns table(bill_key text, kind text, label text, month date, amount numeric, due_on date, estimated boolean, unclear boolean, ref_id uuid, account_id uuid,
              settled_from text, settled_on date, settled_amount numeric, settled_at timestamptz)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with place as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today,
           date_trunc('month', p_now at time zone zone.name)::date as this_month
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), bills as (
    -- El IVA de los meses ya cerrados. Se miran seis para que un pago viejo
    -- encuentre su mes, y se preguntan los cuatro últimos.
    select 'vat:' || to_char(vat.month, 'YYYY-MM') as bill_key, 'vat' as kind, null::text as label, vat.month, vat.due as amount,
           vat.due_on, true as estimated, null::uuid as ref_id, null::uuid as account_id
      from place
      cross join lateral public.vat_months_internal(p_tenant_id, (place.this_month - interval '6 months')::date,
                                                    (place.this_month - interval '1 month')::date, p_now) vat
     where vat.paid_on is null and vat.due > 0 and vat.month >= place.this_month - interval '4 months'
    union all
    -- El de fin de mes que espera la cartola no se pierde porque empezó otro.
    select 'monthly:' || md5(learned.payee) || ':' || to_char(turn.month, 'YYYY-MM'), 'monthly', learned.label, turn.month::date, learned.amount,
           least(turn.month::date + learned.due_day - 1, (turn.month + interval '1 month')::date - 1), true, null, learned.account_id
      from place
      cross join public.learned_monthly_bills_internal(p_tenant_id, p_now) learned
      cross join lateral generate_series(
        place.this_month::timestamp - make_interval(months => case when public.agent_today_statement_mode_internal(p_tenant_id) then 1 else 0 end),
        date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
     where date_trunc('month', learned.last_on::timestamp) < turn.month
    union all
    select 'planned:' || bill.id || ':' || turn.due_on, 'planned', bill.label, date_trunc('month', turn.due_on::timestamp)::date, bill.amount,
           turn.due_on, false, bill.id, bill.account_id
      from place
      join public.planned_bills bill on bill.tenant_id = p_tenant_id and bill.is_active
      cross join lateral (
        select (bill.first_on + make_interval(months => n * coalesce(bill.every_months, 0)))::date as due_on
          from generate_series(0, case when bill.every_months is null then 0 else 600 / bill.every_months end) n
      ) turn
     where turn.due_on <= p_until and turn.due_on > place.today - 75
       -- Su gasto ya está en el libro.
       and not exists (
         select 1 from public.expense_lines line
           join public.expenses expense on expense.id = line.expense_id and expense.tenant_id = p_tenant_id
          where line.account_id = bill.account_id and expense.posting_status = 'posted' and expense.total_amount >= bill.amount * 0.6
            and (expense.issue_date at time zone place.zone)::date between turn.due_on - 20 and turn.due_on + 20)
    union all
    -- Compras recibidas que se deben, y pedidos que el proveedor espera que se
    -- transfieran.
    select 'purchase:' || invoice.id, 'purchase', invoice.supplier_name, null, invoice.balance,
           coalesce(invoice.due_date, invoice.date)::date, false, invoice.id, null
      from public.purchase_invoices invoice
     where invoice.tenant_id = p_tenant_id and invoice.balance > 0
       and public.purchase_invoice_is_posted_internal(invoice.status)
    union all
    select 'order:' || (pending.data#>>'{order,id}'), 'order', pending.data#>>'{order,supplier}', null,
           (pending.data#>>'{order,total}')::numeric, place.today, false, (pending.data#>>'{order,id}')::uuid, null
      from place cross join lateral public.agent_today_orders_internal(p_tenant_id, null, p_now) pending
     where pending.kind = 'order_pay'
  )
  select bills.bill_key, bills.kind, bills.label, bills.month, round(bills.amount), bills.due_on, bills.estimated,
         -- Venció y no aparece pagado.
         bills.kind in ('vat', 'monthly', 'planned') and bills.due_on < place.today - 3,
         bills.ref_id, bills.account_id, settled.source, settled.paid_on, settled.amount, settled.settled_at
    from bills cross join place
    left join public.bill_settlements settled
      on settled.tenant_id = p_tenant_id and settled.bill_key = bills.bill_key
         -- Si su asiento se revirtió o su gasto se borró, vuelve a deberse.
     and (settled.source in ('bank', 'none')
          or exists (select 1 from public.journal_entries entry
                      where entry.id = settled.journal_entry_id and entry.status = 'posted'
                        and not exists (select 1 from public.journal_entries undone
                                         where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id and undone.status = 'posted'))
          or exists (select 1 from public.expenses expense
                      where expense.id = settled.expense_id and expense.posting_status <> 'void'))
   where bills.due_on <= p_until and bills.amount >= 1
$$;
revoke all on function public.bills_ahead_all_internal(uuid, date, timestamptz) from public, anon, authenticated, service_role;

create or replace function public.bills_ahead_internal(p_tenant_id uuid, p_until date, p_now timestamptz default now())
returns table(bill_key text, kind text, label text, month date, amount numeric, due_on date, estimated boolean, unclear boolean, ref_id uuid, account_id uuid)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select bill.bill_key, bill.kind, bill.label, bill.month, bill.amount, bill.due_on, bill.estimated, bill.unclear, bill.ref_id, bill.account_id
    from public.bills_ahead_all_internal(p_tenant_id, p_until, p_now) bill
   where bill.settled_from is null
$$;

-- 3. Los sueldos que se deben ----------------------------------------------------------------------------------------------------------

-- Una semana que nadie guardó no deja de deberse porque pasó otro lunes: se miran ocho.
select pg_temp.patch_function('public.wages_owed_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$    -- La semana que terminó y nadie guardó: las horas marcadas por el valor de cada persona.
    select place.monday - 7, place.monday - 1, null::uuid, person.id, '', sum(shift.worked_hours * coalesce(person.hourly_rate, 0))
      from place cross join public.attendances shift
      join public.employees person on person.id = shift.employee_id and person.tenant_id = p_tenant_id
     where shift.tenant_id = p_tenant_id and shift.worked_hours > 0
       and shift.check_in >= (place.monday - 7)::timestamp at time zone place.zone
       and shift.check_in < place.monday::timestamp at time zone place.zone
       and not exists (select 1 from latest where latest.period_start = place.monday - 7)
     group by place.monday, person.id
$a$,
$b$    -- Una semana que terminó y nadie guardó: las horas marcadas por el valor de cada persona. Hasta ocho semanas atrás.
    select turn.monday, turn.monday + 6, null::uuid, person.id, '', sum(shift.worked_hours * coalesce(person.hourly_rate, 0))
      from place
      cross join lateral (select place.monday - 7 * back as monday from generate_series(1, 8) back) turn
      join public.attendances shift on shift.tenant_id = p_tenant_id and shift.worked_hours > 0
       and shift.check_in >= turn.monday::timestamp at time zone place.zone
       and shift.check_in < (turn.monday + 7)::timestamp at time zone place.zone
      join public.employees person on person.id = shift.employee_id and person.tenant_id = p_tenant_id
     where not exists (select 1 from latest where latest.period_start = turn.monday)
     group by turn.monday, person.id
$b$)));
comment on function public.wages_owed_internal(uuid, timestamptz) is
  'Los sueldos que se deben, por semana: lo que falta pagar de la nómina guardada (cero si ya se pagó) o, en una semana que terminó sin guardarse (hasta ocho atrás), las horas marcadas por su valor. Descuenta los anticipos vigentes, como «A pagar» en Nóminas.';

-- 4. «Disponible» ----------------------------------------------------------------------------------------------------------------------

select pg_temp.patch_function('public.cash_ahead_internal(uuid, integer, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$  v_plan jsonb := public.purchase_month_internal(p_tenant_id, p_now);
begin
$a$,
$b$  v_plan jsonb := public.purchase_month_internal(p_tenant_id, p_now);
  v_through date;
  v_read_on date;
  v_waits jsonb;
  v_waiting numeric;
begin
$b$),
  jsonb_build_array($a$  with bills as (
    select bill.bill_key, bill.kind, bill.label, bill.month, bill.amount, bill.due_on, bill.estimated, bill.unclear, bill.ref_id
      from public.bills_ahead_internal(p_tenant_id, v_until, p_now) bill
    union all
$a$,
$b$  -- Hasta qué día sabe el banco, y desde cuándo. Lo que venció después no está en ese saldo, se haya pagado o no (20261231022000).
  select max(seen.through), max(seen.read_on) into v_through, v_read_on from public.bank_statement_through_internal(p_tenant_id, p_now) seen
   where public.agent_today_statement_mode_internal(p_tenant_id);

  with owed as materialized (
    select wages.week, wages.due_on, wages.amount, wages.voucher_id, wages.estimated from public.wages_owed_internal(p_tenant_id, p_now) wages
  ), bills as (
    -- Lo que alguien contestó que salió del banco sigue faltando hasta que la cartola llegue a ese día. El día del vencimiento es el que
    -- viene puesto al contestar: si la cartola llega hasta ahí y no lo traía, salió después.
    select bill.bill_key, bill.kind, bill.label, bill.month, coalesce(bill.settled_amount, bill.amount) as amount, bill.due_on, bill.estimated, bill.unclear, bill.ref_id,
           bill.settled_on as paid_on
      from public.bills_ahead_all_internal(p_tenant_id, v_until, p_now) bill
     where bill.settled_from is null
        or (bill.settled_from = 'bank'
            and (bill.settled_on > v_through
                 or (bill.settled_on = bill.due_on and bill.settled_at >= v_read_on::timestamp at time zone v_zone
                     and not public.bill_statement_covers_internal(bill.due_on, bill.kind in ('vat', 'planned'), v_through))))
    union all
$b$),
  jsonb_build_array($a$           vat.due_on, true, false, null
      from public.vat_months_internal(p_tenant_id, v_month, v_month, p_now) vat
$a$,
$b$           vat.due_on, true, false, null, null
      from public.vat_months_internal(p_tenant_id, v_month, v_month, p_now) vat
$b$),
  jsonb_build_array($a$           coalesce(owed.estimated, true), false, owed.voucher_id
      from generate_series((v_monday - 7)::timestamp, (v_until - 7)::timestamp, interval '7 days') turn(monday)
      left join public.wages_owed_internal(p_tenant_id, p_now) owed on owed.week = turn.monday::date
     where coalesce(owed.amount, v_wages) > 0
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'key', bills.bill_key, 'kind', bills.kind, 'title', public.bill_title_internal(bills.kind, bills.label, bills.month),
           'month', bills.month, 'amount', round(bills.amount)::bigint, 'on', bills.due_on,
           'estimated', case when bills.estimated then true end, 'unclear', case when bills.unclear then true end,
           'ref', bills.ref_id)) order by bills.due_on, bills.kind, bills.bill_key), '[]'::jsonb)
    into v_bills from bills where round(bills.amount) > 0;
$a$,
$b$           coalesce(owed.estimated, true), false, owed.voucher_id, null
      from generate_series((v_monday - 7)::timestamp, (v_until - 7)::timestamp, interval '7 days') turn(monday)
      left join owed on owed.week = turn.monday::date
     where coalesce(owed.amount, v_wages) > 0
    union all
    -- Una semana de antes que sigue sin pagarse.
    select 'wages:' || owed.week, 'wages', null, owed.week, owed.amount, owed.due_on, owed.estimated, false, owed.voucher_id, null
      from owed where owed.week < v_monday - 7 and owed.amount > 0
  ), judged as (
    -- Vencido hace más de tres días: o la cartola lo cubre y no lo trae, y entonces se debe; o todavía no puede traerlo, y entonces ese
    -- saldo no lo tiene descontado. Una semana de sueldos sin guardar no tiene con qué calzar: se debe.
    select bills.*, bills.paid_on is null and late.is_late and late.is_covered as missing, bills.paid_on is not null or (late.is_late and not late.is_covered) as waits
      from bills
      cross join lateral (
        select v_through is not null and v_today > bills.due_on + 3
                 and (bills.kind in ('vat', 'monthly', 'planned') or (bills.kind = 'wages' and bills.ref_id is not null)) as is_late,
               coalesce(public.bill_statement_covers_internal(bills.due_on, bills.kind in ('vat', 'planned'), v_through), false) as is_covered) late
  ), told as (
    select judged.*, jsonb_strip_nulls(jsonb_build_object(
             'key', judged.bill_key, 'kind', judged.kind, 'title', public.bill_title_internal(judged.kind, judged.label, judged.month),
             'month', judged.month, 'amount', round(judged.amount)::bigint, 'on', judged.due_on,
             'estimated', case when judged.estimated and judged.paid_on is null then true end, 'ref', judged.ref_id)) as item
      from judged where round(judged.amount) > 0
  )
  select coalesce(jsonb_agg(told.item || jsonb_strip_nulls(jsonb_build_object('unclear', case when told.unclear and not told.missing then true end,
                                                             'waits', case when told.waits then true end, 'missing', case when told.missing then v_through end))
                            order by told.due_on, told.kind, told.bill_key)
           -- Una versión instalada muestra una sola semana de sueldos, la primera: la que espera desde antes no tapa la de ahora.
           filter (where told.paid_on is null and not (told.waits and told.kind = 'wages' and told.month < v_monday - 7)), '[]'::jsonb),
         jsonb_agg(told.item || jsonb_strip_nulls(jsonb_build_object('paid', told.paid_on)) order by told.due_on, told.kind, told.bill_key) filter (where told.waits),
         coalesce(sum(round(told.amount)) filter (where told.waits), 0)
    into v_bills, v_waits, v_waiting from told;
$b$),
  jsonb_build_array($a$              where bill->'unclear' is null and greatest((bill->>'on')::date, v_today) between weeks.first and weeks.last), 0) as bills
$a$,
$b$              where bill->'unclear' is null and bill->'waits' is null
                and greatest((bill->>'on')::date, v_today) between weeks.first and weeks.last), 0) as bills
$b$),
  jsonb_build_array($a$    select flows.*, v_total + sum(flows.income - flows.others - flows.bills) over (order by flows.n) as balance from flows
$a$,
$b$    select flows.*, v_total - v_waiting + sum(flows.income - flows.others - flows.bills) over (order by flows.n) as balance from flows
$b$),
  jsonb_build_array($a$    'today', v_today, 'funds', v_funds, 'total', round(v_total)::bigint,
$a$,
$b$    'today', v_today, 'funds', v_funds, 'total', round(v_total)::bigint,
    -- Lo que falta que aparezca en el banco, y lo que queda de verdad.
    'waiting', case when v_waits is not null then jsonb_build_object('total', v_waiting::bigint, 'through', v_through, 'items', v_waits) end,
    'available', round(v_total - v_waiting)::bigint,
$b$)));

comment on function public.cash_ahead_v1(integer) is
  'Cuánto hay, qué falta que aparezca en el banco, qué pagos vienen y cuánto se puede comprar este mes. Sólo para quien lleva la contabilidad.';

-- 5. El asistente dice la misma cifra ---------------------------------------------------------------------------------------------------

create function public.assistant_available_funds_v3(p_spend numeric default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $$
declare
  v_tenant uuid;
  v_ahead jsonb;
  v_month jsonb;
  v_left bigint;
  v_coming jsonb;
  v_unseen jsonb;
  v_waits jsonb;
  v_season jsonb;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.accounting') authority;
  if p_spend is not null and (p_spend <> trunc(p_spend) or p_spend not between 1 and 99999999) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_ahead := public.cash_ahead_internal(v_tenant, 6, statement_timestamp());
  -- Sin compras en tres meses no hay presupuesto, y lo que entró se dice igual.
  v_month := coalesce(v_ahead->'month', public.purchase_month_internal(v_tenant, statement_timestamp()));
  v_left := (v_month->>'left')::bigint;

  -- Cada semana de sueldos que se debe se dice aparte; las que vienen con el promedio, una vez.
  with bills as (
    select bill.value as bill, bill.n, bill.value->>'kind' = 'wages' as wages, coalesce((bill.value->>'unclear')::boolean, false) as unseen,
           bill.value->>'kind' = 'wages' and bill.value ? 'estimated' and (bill.value->>'on')::date > (v_ahead->>'today')::date as usual
      from jsonb_array_elements(v_ahead->'bills') with ordinality bill(value, n)
     where not bill.value ? 'waits'
  ), lines as (
    select bills.n, bills.unseen, bills.usual, row_number() over (partition by bills.usual order by bills.n) as turn,
           concat_ws('|', bills.bill->>'on',
             case when bills.usual then 'Sueldos, cada lunes' when bills.wages then 'Sueldos de la semana' else replace(bills.bill->>'title', '|', ' ') end,
             bills.bill->>'amount', case when (bills.bill->>'estimated')::boolean then 'estimado' end,
             'no está en la cartola al ' || (bills.bill->>'missing')) as line
      from bills
  )
  select coalesce(jsonb_agg(lines.line order by lines.n) filter (where not lines.unseen and lines.n <= 40), '[]'::jsonb),
         coalesce(jsonb_agg(lines.line order by lines.n) filter (where lines.unseen and lines.n <= 40), '[]'::jsonb)
    into v_coming, v_unseen from lines where not lines.usual or lines.turn = 1;

  -- Lo que falta que aparezca en el banco. `pagado`: alguien ya dijo que salió de ahí.
  select coalesce(jsonb_agg(concat_ws('|', wait.item->>'on', case when wait.item->>'kind' = 'wages' then 'Sueldos de la semana' else replace(wait.item->>'title', '|', ' ') end,
           wait.item->>'amount', case when wait.item ? 'estimated' then 'estimado' end, case when wait.item ? 'paid' then 'pagado' end) order by wait.n), '[]'::jsonb)
    into v_waits from jsonb_array_elements(v_ahead#>'{waiting,items}') with ordinality wait(item, n) where wait.n <= 40;

  -- Qué meses venden distinto, en porcentaje contra las últimas ocho semanas.
  select coalesce(jsonb_agg(turn.month || '|' || turn.season order by turn.month), '[]'::jsonb) into v_season
    from (-- Una semana es del mes de su jueves, igual que en la cuenta.
          select distinct on (to_char((week->>'to')::date - 3, 'YYYY-MM')) to_char((week->>'to')::date - 3, 'YYYY-MM') as month,
                 (week->>'season')::integer as season
            from jsonb_array_elements(v_ahead->'weeks') week
           where abs((week->>'season')::integer) >= 5 order by 1, (week->>'to')::date) turn;

  return public.assistant_tool_envelope_internal_v1(v_tenant, jsonb_build_array(jsonb_build_object(
    'total', (v_ahead->>'total')::bigint,
    'cash', (v_ahead#>>'{funds,cash}')::bigint,
    'cashCountedOn', ((v_ahead#>>'{funds,cash_at}')::timestamptz at time zone public.workshop_time_zone_internal(v_tenant))::date,
    'bank', (v_ahead#>>'{funds,bank}')::bigint,
    'bankStatementThrough', v_ahead#>>'{funds,bank_at}',
    'cardsToArrive', coalesce((v_ahead#>>'{funds,cards}')::bigint, 0),
    'takenToBankNotArrived', coalesce((v_ahead#>>'{funds,outside}')::bigint, 0),
    'notOnStatementTotal', coalesce((v_ahead#>>'{waiting,total}')::bigint, 0),
    'available', (v_ahead->>'available')::bigint,
    'weeklyWages', (v_ahead->>'cushion')::bigint,
    'month', left(v_month->>'month', 7),
    'monthIncome', (v_month->>'income')::bigint,
    'monthIncomeExpected', (v_month->>'expected')::bigint,
    'monthBought', (v_month->>'bought')::bigint,
    'monthOrdered', (v_month->>'ordered')::bigint,
    'purchaseShare', (v_month->>'share')::numeric,
    'monthBudget', (v_month->>'budget')::bigint,
    'monthLeft', v_left,
    'nextMonthBudget', (v_month#>>'{next,budget}')::bigint,
    -- Mes, lo que entró, lo que se compró y qué parte es. El que corre va a medias.
    'purchasesByMonth', coalesce((
      select jsonb_agg(concat_ws('|', left(turn.item->>'month', 7), turn.item->>'income', turn.item->>'bought',
                                 round(100 * (turn.item->>'bought')::numeric / nullif((turn.item->>'income')::numeric, 0))) order by turn.item->>'month')
        from jsonb_array_elements(v_month->'history') turn(item)), '[]'::jsonb),
    'season', v_season,
    'coming', v_coming,
    'notOnStatement', v_waits,
    'notSeenPaid', v_unseen,
    'spend', p_spend::bigint,
    'spendState', case when p_spend is not null and v_left is not null then case when p_spend <= v_left then 'fits' else 'over' end end,
    'spendLeaves', case when p_spend is not null then v_left - p_spend::bigint end)), false);
end;
$$;
revoke all on function public.assistant_available_funds_v3(numeric) from public, anon, authenticated, service_role;
grant execute on function public.assistant_available_funds_v3(numeric) to authenticated;

-- La puerta de Claude que está puesta exige las claves de la v2: lo que espera va, como hasta hoy, con lo que no aparece pagado.
create or replace function public.assistant_available_funds_v2(p_spend numeric default null)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $$
  select jsonb_set(said.answer, '{items,0}', (said.answer#>'{items,0}') - 'available' - 'notOnStatementTotal' - 'notOnStatement'
           || jsonb_build_object('notSeenPaid', coalesce((
                select jsonb_agg(line.value order by line.n) from jsonb_array_elements((said.answer#>'{items,0,notOnStatement}') || (said.answer#>'{items,0,notSeenPaid}'))
                         with ordinality line(value, n)
                 where line.value#>>'{}' not like '%|pagado' and line.n <= 40), '[]'::jsonb)))
    from (select public.assistant_available_funds_v3(p_spend) as answer) said
$$;

commit;
