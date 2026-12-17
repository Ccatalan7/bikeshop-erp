-- Cuánto hay, qué pagos vienen y cuánto queda para comprar (2026-12-17).
--
-- El taller compraba mirando el saldo del banco de ese día. El IVA que vence el
-- 20, el arriendo de mitad de mes y los sueldos del lunes no estaban a la vista
-- en ninguna parte, y un IVA sin pagar sólo se notaba al faltar.
--
-- Qué hace:
--   1. `funds_now_internal`: la caja, el banco según la última cartola más lo
--      que el libro movió después, y las tarjetas que el banco todavía no abona.
--   2. `vat_months_internal`: el IVA de cada mes y si ya se pagó.
--   3. `learned_monthly_bills_internal`: lo que se le paga al mismo una vez al
--      mes y casi por lo mismo se aprende solo. Lo demás se agrega a mano en
--      `planned_bills`, una vez o cada ciertos meses.
--   4. `cash_ahead_internal`: lo que queda al final de cada semana, con lo que
--      entra de verdad por hora abierta y la temporada del año pasado, y cuánto
--      se puede comprar por semana sin quedar bajo una semana de sueldos.
--   5. «Ya se pagó» (`settle_bill_v1`) deja el registro contable y no sólo una
--      marca: un pago que hizo otra persona es un aporte, y uno de la caja sale
--      de la caja. El del banco lo trae la cartola.
--   6. La página del F29 usa esa misma cuenta del IVA.
--   7. En «Hoy», a quien manda: lo que vence en los próximos cinco días y lo que
--      venció sin que aparezca pagado.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- 1. Lo que se agrega a mano y lo que ya se pagó
-- ---------------------------------------------------------------------------

create table if not exists public.planned_bills (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  label text not null,
  amount numeric(14, 0) not null,
  -- La primera vez, y cada cuántos meses se repite. Sin repetición es una sola.
  first_on date not null,
  every_months smallint,
  -- Con qué cuenta se anota. Sin ella va a los gastos varios.
  account_id uuid references public.accounts (id) on delete set null,
  is_active boolean not null default true,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint planned_bills_label check (length(btrim(label)) between 2 and 80),
  constraint planned_bills_amount check (amount between 1 and 99999999),
  constraint planned_bills_every check (every_months in (1, 2, 3, 6, 12))
);
create index if not exists planned_bills_active_idx on public.planned_bills (tenant_id) where is_active;

create table if not exists public.bill_settlements (
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  -- `vat:2026-10`, `monthly:…:2026-12`, `planned:…:2027-01-31`.
  bill_key text not null,
  amount numeric(14, 0) not null,
  paid_on date not null,
  -- De dónde salió: del banco (lo trae la cartola), de la caja, del efectivo
  -- que esperaba ir al banco, o lo puso otra persona. `none`: no se debía.
  source text not null,
  journal_entry_id uuid references public.journal_entries (id) on delete set null,
  expense_id uuid references public.expenses (id) on delete set null,
  settled_by uuid,
  settled_at timestamptz not null default now(),
  primary key (tenant_id, bill_key),
  constraint bill_settlements_key check (length(bill_key) between 5 and 120),
  constraint bill_settlements_amount check (amount between 1 and 99999999),
  constraint bill_settlements_source check (source in ('bank', 'cash', 'handed', 'owner', 'none'))
);
create index if not exists bill_settlements_entry_idx on public.bill_settlements (journal_entry_id) where journal_entry_id is not null;
create index if not exists bill_settlements_expense_idx on public.bill_settlements (expense_id) where expense_id is not null;

do $$
declare v_table text;
begin
  foreach v_table in array array['planned_bills', 'bill_settlements'] loop
    execute format('alter table public.%I enable row level security', v_table);
    execute format('drop policy if exists %I on public.%I', v_table || '_read', v_table);
    execute format('create policy %I on public.%I for select to authenticated
                      using (tenant_id = (select public.user_tenant_id())
                             and (select public.can_manage_tenant_accounting(%I.tenant_id)))',
                   v_table || '_read', v_table, v_table);
    execute format('revoke all on public.%I from anon, authenticated', v_table);
    execute format('grant select on public.%I to authenticated', v_table);
    execute format('grant all on public.%I to service_role', v_table);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- 2. El IVA de cada mes, y si ya se pagó
-- ---------------------------------------------------------------------------

create or replace function public.vat_months_internal(p_tenant_id uuid, p_from date, p_to date, p_now timestamptz default now())
returns table (month date, debit numeric, credit numeric, carried numeric, due numeric, due_on date, paid_on date)
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_sales constant text[] := array['sales_invoices', 'sales_credit_notes', 'sales_payments'];
  v_months date[] := '{}';
  v_debits numeric[] := '{}';
  v_credits numeric[] := '{}';
  v_dues numeric[] := '{}';
  v_carried numeric[] := '{}';
  v_paid date[] := '{}';
  v_carry numeric := 0;
  v_net numeric;
  v_row record;
  v_owed numeric;
  v_open integer[];
  v_pick integer;
  i integer;
begin
  for v_row in
    with months as (
      select turn::date as m
        from generate_series(date_trunc('month', p_from::timestamp), date_trunc('month', p_to::timestamp), interval '1 month') turn
    ), ledger as (
      select date_trunc('month', entry.entry_date::timestamp)::date as m,
             sum(line.credit_amount - line.debit_amount) filter (
               where account.code = '2150' and entry.source_module = any (v_sales)) as sold,
             sum(line.debit_amount - line.credit_amount) filter (where account.code = '2120') as bought
        from public.accounts account
        join public.journal_lines line on line.account_id = account.id and line.tenant_id = account.tenant_id
        join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
       where account.tenant_id = p_tenant_id and account.code in ('2120', '2150') and entry.status = 'posted'
         and entry.entry_date >= date_trunc('month', p_from::timestamp) and entry.entry_date <= v_today
         and entry.entry_date < date_trunc('month', p_to::timestamp) + interval '1 month'
       group by 1
    ), cards as (
      -- Lo cobrado con tarjeta lo informa el banco al SII: eso es lo mínimo que
      -- se declara, aunque la venta no tenga su factura en el libro.
      select date_trunc('month', payment.date at time zone v_zone)::date as m, sum(payment.amount) * 19 / 119 as vat
        from public.sales_payments payment
        join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = p_tenant_id
       where payment.tenant_id = p_tenant_id and payment.deleted_at is null and method.code like 'card%'
         and payment.date >= date_trunc('month', p_from::timestamp) at time zone v_zone and payment.date < p_now
       group by 1
    )
    select months.m, greatest(coalesce(ledger.sold, 0), coalesce(cards.vat, 0)) as sold, coalesce(ledger.bought, 0) as bought
      from months left join ledger on ledger.m = months.m left join cards on cards.m = months.m
     order by months.m
  loop
    -- Lo que sobra de crédito un mes se descuenta del siguiente.
    v_carried := v_carried || round(v_carry);
    v_net := v_row.sold - v_row.bought - v_carry;
    v_carry := greatest(-v_net, 0);
    v_months := v_months || v_row.m;
    v_debits := v_debits || round(v_row.sold);
    v_credits := v_credits || round(v_row.bought);
    v_dues := v_dues || round(greatest(v_net, 0));
    v_paid := v_paid || null::date;
  end loop;

  -- Un pago dice cuánto y cuándo, no de qué mes. Es del mes que vencía esos días
  -- o, si no, del que más se parece; y de todos los que se debían cuando el monto
  -- se parece más al total.
  for v_row in
    select entry.entry_date as day, sum(line.debit_amount) as amount
      from public.accounts account
      join public.journal_lines line on line.account_id = account.id and line.tenant_id = account.tenant_id
      join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
     where account.tenant_id = p_tenant_id and account.code = '2150' and line.debit_amount > 0
       and entry.status = 'posted' and not (entry.source_module = any (v_sales)) and entry.reversal_of_id is null
       and not exists (select 1 from public.journal_entries undone
                        where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id and undone.status = 'posted')
       and entry.entry_date >= date_trunc('month', p_from::timestamp) + interval '1 month' and entry.entry_date <= v_today
     group by entry.entry_date order by entry.entry_date
  loop
    select sum(v_dues[n]), array_agg(n),
           coalesce((array_agg(n order by n desc) filter (
                       where v_row.day between (v_months[n] + interval '1 month')::date + 13 and (v_months[n] + interval '1 month')::date + 27
                         and v_row.amount between v_dues[n] * 0.5 and v_dues[n] * 1.6))[1],
                    (array_agg(n order by abs(v_dues[n] - v_row.amount), n) filter (where v_row.amount >= v_dues[n] * 0.5))[1])
      into v_owed, v_open, v_pick
      from generate_subscripts(v_months, 1) n
     where v_paid[n] is null and v_dues[n] > 0 and (v_months[n] + interval '1 month')::date <= v_row.day;
    if v_open is null then continue; end if;
    if v_row.amount >= v_owed * 0.8
       and abs(v_row.amount - v_owed) <= abs(v_row.amount - coalesce(v_dues[v_pick], v_owed)) then
      foreach i in array v_open loop v_paid[i] := v_row.day; end loop;
    elsif v_pick is not null then
      v_paid[v_pick] := v_row.day;
    end if;
  end loop;

  for i in 1 .. coalesce(array_length(v_months, 1), 0) loop
    month := v_months[i]; debit := v_debits[i]; credit := v_credits[i]; carried := v_carried[i]; due := v_dues[i];
    due_on := (v_months[i] + interval '1 month')::date + 19; paid_on := v_paid[i];
    return next;
  end loop;
end;
$function$;

-- La página del F29 sale de la misma cuenta. Restaba de las ventas del mes lo que
-- se le había pagado a Tesorería, no arrastraba el crédito que sobraba y decía
-- que vencía el 12: por internet es el 20.
create or replace function public.generate_f29_from_accounting_internal(p_tenant_id uuid, p_year integer, p_month integer)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_month date := make_date(p_year, p_month, 1);
  v_vat record;
  v_sales numeric;
  v_ppm numeric;
  v_left numeric;
  v_total numeric;
  v_id uuid;
begin
  select * into v_vat from public.vat_months_internal(p_tenant_id, (v_month - interval '6 months')::date, v_month) vat where vat.month = v_month;
  select coalesce(sum(line.credit_amount - line.debit_amount), 0) into v_sales
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
    join public.accounts account on account.id = line.account_id and account.tenant_id = line.tenant_id
   where line.tenant_id = p_tenant_id and account.code = '4100' and entry.status = 'posted'
     and entry.entry_date >= v_month and entry.entry_date < v_month + interval '1 month';
  -- La tasa del PPM es la de siempre: cada empresa tiene la suya y el ERP no la
  -- pregunta todavía.
  v_ppm := round(v_sales * 0.01);
  v_left := greatest(v_vat.credit + v_vat.carried - v_vat.debit, 0);
  v_total := v_vat.due + v_ppm;

  insert into public.f29_declarations as f (
    tenant_id, period_month, period_year, status, iva_debito_ventas, iva_debito_total, iva_credito_compras, iva_credito_total,
    iva_remanente_mes_anterior, iva_remanente_mes_siguiente, iva_neto, ppm_ventas_netas, ppm_monto, retencion_honorarios,
    retencion_segunda_categoria, total_a_pagar, total_a_favor, due_date, updated_at
  ) values (
    p_tenant_id, p_month, p_year, 'draft', v_vat.debit, v_vat.debit, v_vat.credit, v_vat.credit,
    v_vat.carried, v_left, v_vat.debit - v_vat.credit - v_vat.carried, v_sales, v_ppm, 0,
    0, v_total, v_left, v_vat.due_on, now()
  )
  on conflict (tenant_id, period_year, period_month) do update
     set iva_debito_ventas = excluded.iva_debito_ventas, iva_debito_total = excluded.iva_debito_total,
         iva_credito_compras = excluded.iva_credito_compras, iva_credito_total = excluded.iva_credito_total,
         iva_remanente_mes_anterior = excluded.iva_remanente_mes_anterior, iva_remanente_mes_siguiente = excluded.iva_remanente_mes_siguiente,
         iva_neto = excluded.iva_neto, ppm_ventas_netas = excluded.ppm_ventas_netas, ppm_monto = excluded.ppm_monto,
         total_a_pagar = excluded.total_a_pagar, total_a_favor = excluded.total_a_favor, due_date = excluded.due_date, updated_at = now()
  returning f.id into v_id;

  return jsonb_build_object('success', true, 'f29_id', v_id, 'period', format('%s/%s', p_month, p_year),
    'iva_debito', v_vat.debit, 'iva_credito', v_vat.credit, 'iva_neto', v_vat.debit - v_vat.credit - v_vat.carried,
    'ventas_netas', v_sales, 'ppm_monto', v_ppm, 'total_a_pagar', v_total);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Lo que hay hoy
-- ---------------------------------------------------------------------------

create or replace function public.funds_now_internal(p_tenant_id uuid, p_now timestamptz default now())
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_cash_account uuid := public.tenant_cash_account_internal(p_tenant_id);
  v_bank_account uuid;
  v_cash numeric;
  v_cash_at timestamptz;
  v_bank_at date;
  v_balance numeric;
  v_moved numeric;
  v_cards numeric;
  v_cards_from date;
  v_cards_to date;
  v_outside numeric;
begin
  select coalesce(sum(line.debit_amount - line.credit_amount), 0) into v_cash
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
   where line.tenant_id = p_tenant_id and line.account_id = v_cash_account
     and entry.status = 'posted' and entry.entry_date <= v_today;
  select counts.counted_at into v_cash_at from public.cash_counts counts
   where counts.tenant_id = p_tenant_id and counts.replaced_by is null and counts.counted_at <= p_now
   order by counts.counted_at desc limit 1;

  -- El banco es la cuenta de las transferencias. Manda el saldo de la última
  -- cartola, más lo que el libro movió después: una compra pagada que todavía
  -- no tiene su factura ya salió del banco aunque el libro no lo sepa.
  select method.account_id into v_bank_account from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.code = 'transfer' and method.account_id is not null
   order by method.is_active desc, method.sort_order limit 1;
  select statement.booking_date, statement.balance into v_bank_at, v_balance
    from public.bank_statement_rows statement
    join public.bank_statement_imports source on source.id = statement.import_id and source.erp_account_id = v_bank_account
   where statement.tenant_id = p_tenant_id and statement.balance is not null and statement.booking_date <= v_today
   order by statement.booking_date desc, source.created_at desc, statement.ordinal desc limit 1;
  select coalesce(sum(line.debit_amount - line.credit_amount), 0) into v_moved
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
   where line.tenant_id = p_tenant_id and line.account_id = v_bank_account and entry.status = 'posted'
     and (v_bank_at is null or entry.entry_date > v_bank_at) and entry.entry_date <= v_today;

  -- Lo cobrado con tarjeta que el banco todavía no abona: lo vendido menos lo
  -- abonado, desde el punto más bajo de los últimos ocho días. Un abono demora de
  -- uno a cuatro días; una venta más vieja que no llegó no va a llegar.
  with terminal as (
    select profile.clearing_account_id, profile.descriptor_patterns
      from public.payment_terminal_profiles profile
     where profile.tenant_id = p_tenant_id and profile.is_active and profile.clearing_account_id is not null
  ), span as (
    select coalesce(v_bank_at, v_today) - 8 as first
  ), moves as (
    select (payment.date at time zone v_zone)::date as day, sum(payment.amount) * 0.98 as sold, 0::numeric as arrived
      from public.sales_payments payment
      join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = p_tenant_id
      cross join span
     where payment.tenant_id = p_tenant_id and payment.deleted_at is null
       and method.account_id in (select terminal.clearing_account_id from terminal)
       and payment.date >= span.first::timestamp at time zone v_zone and payment.date < p_now
     group by 1
    union all
    select bank.day, 0, sum(bank.amount) from (
      -- Dos cartolas que repiten días traen la misma fila con el mismo saldo.
      select distinct statement.booking_date as day, statement.amount, statement.balance
        from public.bank_statement_rows statement
        join public.bank_statement_imports source on source.id = statement.import_id and source.erp_account_id = v_bank_account
        cross join span
       where statement.tenant_id = p_tenant_id and statement.direction = 'credit'
         and statement.booking_date between span.first and v_today
         and exists (select 1 from terminal, unnest(terminal.descriptor_patterns) pattern
                      where statement.normalized_description ilike '%' || pattern || '%')) bank
     group by bank.day
  ), days as (
    select moves.day, sum(moves.sold) as sold, sum(sum(moves.sold - moves.arrived)) over (order by moves.day) as owed,
           sum(sum(moves.sold)) over (order by moves.day desc) as since
      from moves group by moves.day
  ), pending as (
    select greatest((select days.owed from days order by days.day desc limit 1) - least((select min(days.owed) from days), 0), 0) as amount
  )
  -- El banco abona primero lo más viejo: lo que falta es de los últimos días.
  select pending.amount, (select max(days.day) from days where days.sold > 0 and days.since >= pending.amount - 1),
         (select max(days.day) from days where days.sold > 0)
    into v_cards, v_cards_from, v_cards_to from pending;

  select coalesce(sum(line.debit_amount - line.credit_amount), 0) into v_outside
    from public.accounts account
    join public.journal_lines line on line.account_id = account.id and line.tenant_id = account.tenant_id
    join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
   where account.tenant_id = p_tenant_id and account.type = 'asset' and account.code in ('1102', '1102-CAJA')
     and account.name = 'Efectivo entregado por depositar'
     and entry.status = 'posted' and entry.entry_date <= v_today;

  return jsonb_strip_nulls(jsonb_build_object(
    'cash', round(v_cash)::bigint, 'cash_at', v_cash_at,
    'bank', round(coalesce(v_balance, 0) + v_moved)::bigint, 'bank_at', v_bank_at,
    'cards', nullif(round(coalesce(v_cards, 0))::bigint, 0),
    'cards_from', case when v_cards > 0 then v_cards_from end, 'cards_to', case when v_cards > 0 then v_cards_to end,
    -- Salió de la caja para el banco y la cartola no lo muestra: se ve, no se suma.
    'outside', nullif(round(v_outside)::bigint, 0)));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Lo que viene por pagar
-- ---------------------------------------------------------------------------

create or replace function public.bill_title_internal(p_kind text, p_label text, p_month date)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select case when p_kind = 'vat' then 'IVA de ' || (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
                'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from p_month)::integer]
              when p_kind = 'wages' then 'Sueldos'
              when p_kind = 'order' then 'Pedido a ' || p_label
              else p_label end
$function$;

-- Lo que se le paga al mismo, una vez al mes y casi por lo mismo: el arriendo, un
-- plan. Se aprende de los gastos y deja de estar cuando se deja de pagar.
create or replace function public.learned_monthly_bills_internal(p_tenant_id uuid, p_now timestamptz default now())
returns table (payee text, label text, amount numeric, due_day integer, last_on date, account_id uuid)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with place as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), paid as (
    select lower(btrim(expense.supplier_name)) as payee, expense.total_amount as amount,
           coalesce(settled.day, (expense.issue_date at time zone place.zone)::date) as day, main.account_id, main.name
      from place
      join public.expenses expense on expense.tenant_id = p_tenant_id
      left join lateral (select min(payment.payment_date)::date as day from public.expense_payments payment
                          where payment.expense_id = expense.id and payment.reversal_of_id is null) settled on true
      left join lateral (select line.account_id, account.name from public.expense_lines line
                           join public.accounts account on account.id = line.account_id
                          where line.expense_id = expense.id order by line.total desc limit 1) main on true
     where expense.posting_status <> 'void' and nullif(btrim(expense.supplier_name), '') is not null
       and expense.total_amount > 0 and expense.issue_date <= p_now
       and expense.issue_date > (place.today - 215)::timestamp at time zone place.zone
       and not exists (select 1 from public.payroll_voucher_lines line where line.expense_id = expense.id)
  ), months as (
    select paid.payee, date_trunc('month', paid.day::timestamp)::date as month, count(*) as times,
           sum(paid.amount) as amount, min(paid.day) as day
      from paid group by 1, 2
  ), steady as (
    select months.payee, (array_agg(months.amount order by months.month desc))[1] as amount,
           percentile_cont(0.5) within group (order by extract(day from months.day)) as due_day, max(months.day) as last_on
      from months cross join place
     group by months.payee, place.today
    having count(*) filter (where months.month >= date_trunc('month', place.today::timestamp) - interval '5 months') >= 4
       and max(months.times) = 1 and max(months.amount) <= min(months.amount) * 1.15
       and max(months.day) > place.today - 62
       -- Lo chico va con los demás gastos de la semana.
       and (array_agg(months.amount order by months.month desc))[1] >= 20000
  )
  select steady.payee, coalesce(last.name, initcap(steady.payee)), steady.amount, round(steady.due_day)::integer, steady.last_on, last.account_id
    from steady
    join lateral (select paid.name, paid.account_id from paid where paid.payee = steady.payee order by paid.day desc limit 1) last on true
$function$;

create or replace function public.bills_ahead_internal(p_tenant_id uuid, p_until date, p_now timestamptz default now())
returns table (bill_key text, kind text, label text, month date, amount numeric, due_on date,
  estimated boolean, unclear boolean, ref_id uuid, account_id uuid)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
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
    select 'monthly:' || md5(learned.payee) || ':' || to_char(turn.month, 'YYYY-MM'), 'monthly', learned.label, turn.month::date, learned.amount,
           least(turn.month::date + learned.due_day - 1, (turn.month + interval '1 month')::date - 1), true, null, learned.account_id
      from place
      cross join public.learned_monthly_bills_internal(p_tenant_id, p_now) learned
      cross join lateral generate_series(place.this_month::timestamp, date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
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
     where invoice.tenant_id = p_tenant_id and invoice.balance > 0 and invoice.status not in ('draft', 'cancelled', 'paid')
    union all
    select 'order:' || (pending.data#>>'{order,id}'), 'order', pending.data#>>'{order,supplier}', null,
           (pending.data#>>'{order,total}')::numeric, place.today, false, (pending.data#>>'{order,id}')::uuid, null
      from place cross join lateral public.agent_today_orders_internal(p_tenant_id, null, p_now) pending
     where pending.kind = 'order_pay'
  )
  select bills.bill_key, bills.kind, bills.label, bills.month, round(bills.amount), bills.due_on, bills.estimated,
         -- Venció y no aparece pagado: se pregunta, no se descuenta.
         bills.kind in ('vat', 'monthly', 'planned') and bills.due_on < place.today - 3,
         bills.ref_id, bills.account_id
    from bills cross join place
   where bills.due_on <= p_until and bills.amount >= 1
     and not exists (
       select 1 from public.bill_settlements settled
        where settled.tenant_id = p_tenant_id and settled.bill_key = bills.bill_key
          -- Si su asiento se revirtió o su gasto se borró, vuelve a deberse.
          and (settled.source in ('bank', 'none')
               or exists (select 1 from public.journal_entries entry
                           where entry.id = settled.journal_entry_id and entry.status = 'posted'
                             and not exists (select 1 from public.journal_entries undone
                                              where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id and undone.status = 'posted'))
               or exists (select 1 from public.expenses expense
                           where expense.id = settled.expense_id and expense.posting_status <> 'void')))
$function$;

-- ---------------------------------------------------------------------------
-- 5. Las semanas que vienen
-- ---------------------------------------------------------------------------

-- Lo que entra por hora abierta en cada mes completo del último año: de ahí sale
-- la temporada. Un mes a medio registrar, con ventas en pocos días, no sirve para
-- comparar.
create or replace function public.takings_by_month_internal(p_tenant_id uuid, p_now timestamptz default now())
returns table (month date, rate numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with place as (
    select zone.name as zone, date_trunc('month', p_now at time zone zone.name) as this_month
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), paid as (
    select date_trunc('month', payment.date at time zone place.zone) as month, sum(payment.amount) as amount,
           count(distinct (payment.date at time zone place.zone)::date) as days
      from place join public.sales_payments payment on payment.tenant_id = p_tenant_id and payment.deleted_at is null
     where payment.date >= (place.this_month - interval '13 months') at time zone place.zone
       and payment.date < place.this_month at time zone place.zone
     group by 1
  ), months as (
    select paid.month, paid.amount, paid.days,
           (select count(distinct (period.opens_at at time zone place.zone)::date)
              from public.workshop_open_periods_internal(p_tenant_id, paid.month::date, (paid.month + interval '1 month')::date - 1) period) as open_days,
           public.workshop_open_hours_internal(p_tenant_id, paid.month at time zone place.zone, (paid.month + interval '1 month') at time zone place.zone) as hours
      from paid cross join place
  )
  select months.month::date, months.amount / months.hours
    from months
   where months.hours > 0 and months.amount > 0 and months.days >= months.open_days * 0.7
$function$;

create or replace function public.cash_ahead_internal(p_tenant_id uuid, p_weeks integer default 6, p_now timestamptz default now())
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_monday date := date_trunc('week', (p_now at time zone v_zone))::date;
  v_month date := date_trunc('month', (p_now at time zone v_zone))::date;
  v_weeks integer := least(greatest(coalesce(p_weeks, 6), 2), 10);
  v_until date := v_monday + 7 * v_weeks - 1;
  v_funds jsonb := public.funds_now_internal(p_tenant_id, p_now);
  v_total numeric;
  v_rate numeric;
  v_hours numeric;
  v_season jsonb;
  v_base numeric;
  v_wages numeric;
  v_others numeric;
  v_buys numeric;
  v_vat_share numeric;
  v_credit numeric;
  v_bills jsonb;
  v_lines jsonb;
  v_budget numeric;
  v_spare numeric;
  v_tight date;
begin
  v_total := coalesce((v_funds->>'cash')::numeric, 0) + coalesce((v_funds->>'bank')::numeric, 0) + coalesce((v_funds->>'cards')::numeric, 0);

  -- Lo normal de ocho semanas completas, por hora abierta: una semana con
  -- feriado no baja la cifra. El promedio y no la semana del medio, porque aquí
  -- se suman varias. De la tarjeta llega lo vendido menos su comisión.
  with past as (
    select week::date as monday from generate_series((v_monday - 56)::timestamp, (v_monday - 7)::timestamp, interval '7 days') week
  ), takings as (
    select (select coalesce(sum(payment.amount * case when method.code like 'card%' then 0.98 else 1 end), 0)
              from public.sales_payments payment
              left join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = p_tenant_id
             where payment.tenant_id = p_tenant_id and payment.deleted_at is null
               and payment.date >= past.monday::timestamp at time zone v_zone
               and payment.date < (past.monday + 7)::timestamp at time zone v_zone) as amount,
           public.workshop_open_hours_internal(p_tenant_id, past.monday::timestamp at time zone v_zone,
             (past.monday + 7)::timestamp at time zone v_zone) as hours
      from past
  )
  select sum(takings.amount) / sum(takings.hours), percentile_cont(0.5) within group (order by takings.hours)
    into v_rate, v_hours from takings where takings.hours > 0 and takings.amount > 0;
  v_rate := coalesce(v_rate, 0);
  v_hours := coalesce(v_hours, 1);

  -- La temporada: cuánto vendió el año pasado cada mes que viene, comparado con
  -- los meses de estas ocho semanas. Sin un año de datos, todos valen lo mismo.
  select jsonb_object_agg(rates.month, rates.rate) into v_season from public.takings_by_month_internal(p_tenant_id, p_now) rates;
  select avg((v_season->>to_char(date_trunc('month', (week + interval '3 days')) - interval '1 year', 'YYYY-MM-DD'))::numeric) into v_base
    from generate_series((v_monday - 56)::timestamp, (v_monday - 7)::timestamp, interval '7 days') week;

  select coalesce(avg(recent.total_amount), 0) into v_wages from (
    select voucher.total_amount from public.payroll_vouchers voucher
     where voucher.tenant_id = p_tenant_id and voucher.total_amount > 0 and voucher.period_end < v_today
     order by voucher.period_end desc limit 6) recent;

  -- Los demás gastos: ni sueldos ni lo que ya está en lo que viene.
  select coalesce(sum(expense.total_amount), 0) / 13 into v_others
    from public.expenses expense
   where expense.tenant_id = p_tenant_id and expense.total_amount > 0 and expense.posting_status <> 'void'
     and expense.issue_date >= (v_monday - 91)::timestamp at time zone v_zone and expense.issue_date < v_monday::timestamp at time zone v_zone
     and not exists (select 1 from public.payroll_voucher_lines line where line.expense_id = expense.id)
     and not exists (select 1 from public.learned_monthly_bills_internal(p_tenant_id, p_now) learned
                      where learned.payee = lower(btrim(expense.supplier_name)))
     and not exists (select 1 from public.expense_lines line
                       join public.planned_bills bill on bill.tenant_id = p_tenant_id and bill.is_active and bill.account_id = line.account_id
                      where line.expense_id = expense.id);
  select coalesce(sum(payment.amount), 0) / 13 into v_buys
    from public.purchase_payments payment
   where payment.tenant_id = p_tenant_id and payment.deleted_at is null
     and payment.date >= (v_monday - 91)::timestamp at time zone v_zone and payment.date < v_monday::timestamp at time zone v_zone;

  -- Cuánto IVA trae lo que entra y cuánto se recupera comprando, de los tres
  -- meses ya cerrados.
  select sum(vat.debit) / nullif((select sum(payment.amount) from public.sales_payments payment
            where payment.tenant_id = p_tenant_id and payment.deleted_at is null
              and payment.date >= (v_month - interval '3 months') at time zone v_zone and payment.date < v_month::timestamp at time zone v_zone), 0),
         avg(vat.credit)
    into v_vat_share, v_credit
    from public.vat_months_internal(p_tenant_id, (v_month - interval '3 months')::date, (v_month - interval '1 month')::date, p_now) vat;

  with bills as (
    select bill.bill_key, bill.kind, bill.label, bill.month, bill.amount, bill.due_on, bill.estimated, bill.unclear, bill.ref_id
      from public.bills_ahead_internal(p_tenant_id, v_until, p_now) bill
    union all
    -- El IVA del mes que corre: lo que va más lo que falta por vender.
    select 'vat:' || to_char(vat.month, 'YYYY-MM'), 'vat', null, vat.month,
           greatest(vat.debit + coalesce(v_vat_share, 0) * v_rate
                      * public.workshop_open_hours_internal(p_tenant_id, p_now, (v_month + interval '1 month') at time zone v_zone)
                    - greatest(vat.credit, coalesce(v_credit, 0)), 0),
           vat.due_on, true, false, null
      from public.vat_months_internal(p_tenant_id, v_month, v_month, p_now) vat
     where vat.due_on <= v_until
    union all
    -- La semana se paga el lunes que sigue.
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
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'key', bills.bill_key, 'kind', bills.kind, 'title', public.bill_title_internal(bills.kind, bills.label, bills.month),
           'month', bills.month, 'amount', round(bills.amount)::bigint, 'on', bills.due_on,
           'estimated', case when bills.estimated then true end, 'unclear', case when bills.unclear then true end,
           'ref', bills.ref_id)) order by bills.due_on, bills.kind, bills.bill_key), '[]'::jsonb)
    into v_bills from bills where round(bills.amount) > 0;

  with spans as (
    select n, greatest(v_monday + 7 * (n - 1), v_today) as first, v_monday + 7 * n - 1 as last,
           public.workshop_open_hours_internal(p_tenant_id, greatest((v_monday + 7 * (n - 1))::timestamp at time zone v_zone, p_now),
             (v_monday + 7 * n)::timestamp at time zone v_zone) as hours,
           (v_season->>to_char(date_trunc('month', (v_monday + 7 * (n - 1) + 3)::timestamp) - interval '1 year', 'YYYY-MM-DD'))::numeric
             / nullif(v_base, 0) as against
      from generate_series(1, v_weeks) n
  ), weeks as (
    -- Un solo año de datos no da para creerle un cambio enorme.
    select spans.*, case when spans.against is null then 1 else least(greatest(spans.against, 0.6), 1.15) end as season from spans
  ), flows as (
    select weeks.*, weeks.hours * v_rate * weeks.season as income, weeks.hours / v_hours * v_others as others,
           coalesce((select sum((bill->>'amount')::numeric) from jsonb_array_elements(v_bills) bill
              where bill->'unclear' is null and greatest((bill->>'on')::date, v_today) between weeks.first and weeks.last), 0) as bills
      from weeks
  ), running as (
    select flows.*, v_total + sum(flows.income - flows.others - flows.bills) over (order by flows.n) as balance from flows
  )
  select jsonb_agg(jsonb_build_object('from', running.first, 'to', running.last, 'income', round(running.income)::bigint,
           'others', round(running.others)::bigint, 'bills', round(running.bills)::bigint, 'balance', round(running.balance)::bigint,
           'season', round((running.season - 1) * 100)::integer) order by running.n),
         min((running.balance - v_wages) * 7 / (running.last - v_today + 1)),
         min(running.balance - v_wages),
         (array_agg(running.first order by (running.balance - v_wages) / (running.last - v_today + 1)))[1]
    into v_lines, v_budget, v_spare, v_tight from running;

  return jsonb_strip_nulls(jsonb_build_object(
    'today', v_today, 'funds', v_funds, 'total', round(v_total)::bigint,
    'normal', jsonb_build_object('income', round(v_rate * v_hours)::bigint, 'wages', round(v_wages)::bigint,
      'others', round(v_others)::bigint, 'purchases', round(v_buys)::bigint),
    'cushion', round(v_wages)::bigint, 'bills', v_bills, 'weeks', v_lines,
    'budget', greatest(floor(v_budget / 1000) * 1000, 0)::bigint,
    -- Sin comprar nada, cuánto falta para llegar a la semana más justa.
    'short', case when v_spare < 0 then round(-v_spare)::bigint end,
    'tight', v_tight));
end;
$function$;

create or replace function public.cash_ahead_v1(p_weeks integer default 6)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_ahead_forbidden';
  end if;
  return public.cash_ahead_internal(v_tenant, p_weeks, clock_timestamp()) || jsonb_build_object(
    'planned', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', bill.id, 'label', bill.label, 'amount', bill.amount::bigint,
               'first_on', bill.first_on, 'every', bill.every_months)) order by bill.label)
        from public.planned_bills bill where bill.tenant_id = v_tenant and bill.is_active), '[]'::jsonb));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. Agregar un pago, y decir que uno ya se hizo
-- ---------------------------------------------------------------------------

-- El identificador lo pone la app: un envío repetido no lo agrega dos veces.
create or replace function public.save_planned_bill_v1(
  p_bill_id uuid, p_label text, p_amount numeric, p_first_on date, p_every_months integer default null, p_active boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_label text := nullif(btrim(regexp_replace(coalesce(p_label, ''), '\s+', ' ', 'g')), '');
  v_bill public.planned_bills%rowtype;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_ahead_forbidden';
  end if;
  if p_bill_id is null or v_label is null or length(v_label) not between 2 and 80
     or p_amount is null or p_amount <> trunc(p_amount) or p_amount not between 1 and 99999999
     or p_first_on is null or p_first_on not between current_date - 400 and current_date + 800
     or (p_every_months is not null and p_every_months not in (1, 2, 3, 6, 12)) then
    raise exception using errcode = '22023', message = 'planned_bill_invalid';
  end if;
  insert into public.planned_bills as bill (id, tenant_id, label, amount, first_on, every_months, is_active, created_by)
  values (p_bill_id, v_tenant, v_label, p_amount, p_first_on, p_every_months, coalesce(p_active, true), v_actor)
  on conflict (id) do update
     set label = excluded.label, amount = excluded.amount, first_on = excluded.first_on,
         every_months = excluded.every_months, is_active = excluded.is_active, updated_at = now()
   where bill.tenant_id = v_tenant
  returning * into v_bill;
  if v_bill.id is null then
    raise exception using errcode = 'P0002', message = 'planned_bill_not_found';
  end if;
  return jsonb_strip_nulls(jsonb_build_object('id', v_bill.id, 'label', v_bill.label, 'amount', v_bill.amount::bigint,
    'first_on', v_bill.first_on, 'every', v_bill.every_months, 'active', v_bill.is_active));
end;
$function$;

-- Los aportes de quien pone plata de su bolsillo.
create or replace function public.contribution_account_internal(p_tenant_id uuid)
returns public.accounts
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_account public.accounts%rowtype;
begin
  select account.* into v_account from public.accounts account
   where account.tenant_id = p_tenant_id and account.type = 'equity' and account.is_active
     and (account.name ilike 'aportes%' or account.code = '3102')
   order by account.name ilike 'aportes%' desc, account.code limit 1;
  if found then return v_account; end if;
  insert into public.accounts (tenant_id, code, name, type, category, description, is_active)
  values (p_tenant_id,
    case when exists (select 1 from public.accounts taken where taken.tenant_id = p_tenant_id and taken.code = '3102')
         then '3102-APORTES' else '3102' end,
    'Aportes de socios', 'equity', 'capital', 'Lo que los dueños pagan o ponen de su bolsillo.', true)
  returning * into v_account;
  return v_account;
end;
$function$;

create or replace function public.settle_bill_v1(p_key text, p_amount numeric, p_paid_on date, p_source text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_zone text;
  v_today date;
  v_at timestamptz;
  v_key text := nullif(btrim(p_key), '');
  v_bill record;
  v_title text;
  v_account public.accounts%rowtype;
  v_side public.accounts%rowtype;
  v_expense public.expenses%rowtype;
  v_entry jsonb;
  v_old public.bill_settlements%rowtype;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_ahead_forbidden';
  end if;
  v_zone := public.workshop_time_zone_internal(v_tenant);
  v_today := (now() at time zone v_zone)::date;
  if v_key is null or length(v_key) > 120
     or p_amount is null or p_amount <> trunc(p_amount) or p_amount not between 1 and 99999999
     or p_paid_on is null or p_paid_on not between v_today - 200 and v_today
     or p_source is null or p_source not in ('bank', 'cash', 'handed', 'owner', 'none') then
    raise exception using errcode = '22023', message = 'bill_settlement_invalid';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':bill:' || v_key, 0));

  -- El del IVA que corre no está aquí: todavía no se puede pagar.
  select bill.* into v_bill from public.bills_ahead_internal(v_tenant, v_today + 70, now()) bill
   where bill.bill_key = v_key and bill.kind in ('vat', 'monthly', 'planned');
  if not found then
    -- Otro lo anotó, o la respuesta de este mismo toque se perdió.
    select settled.* into v_old from public.bill_settlements settled where settled.tenant_id = v_tenant and settled.bill_key = v_key;
    if not found then raise exception using errcode = 'P0002', message = 'bill_not_found'; end if;
    return jsonb_strip_nulls(jsonb_build_object('key', v_old.bill_key, 'amount', v_old.amount::bigint, 'source', v_old.source,
      'expense_id', v_old.expense_id, 'entry_id', v_old.journal_entry_id, 'replayed', true));
  end if;
  v_title := public.bill_title_internal(v_bill.kind, v_bill.label, v_bill.month);

  if p_source not in ('bank', 'none') then
    if v_bill.kind = 'vat' then
      select account.* into v_account from public.accounts account where account.tenant_id = v_tenant and account.code = '2150' and account.is_active;
    else
      select account.* into v_account from public.accounts account
       where account.id = v_bill.account_id and account.tenant_id = v_tenant and account.type = 'expense' and account.is_active;
      if not found then v_account := public.cash_purchase_account_internal(v_tenant, 'other'); end if;
    end if;
    if v_account.id is null then raise exception using errcode = '23514', message = 'bill_account_missing'; end if;
    -- A mediodía, para que caiga en ese día en cualquier parte.
    v_at := least((p_paid_on::timestamp + interval '12 hours') at time zone v_zone, now());

    if p_source = 'cash' and v_bill.kind <> 'vat' then
      v_expense := public.post_cash_expense_internal(
        v_tenant, v_actor, v_account,
        (select category.id from public.expense_categories category
          where category.tenant_id = v_tenant and category.default_account_id = v_account.id order by category.name limit 1),
        null, null, null, 'other', null, null, v_at, p_amount, 0, v_title);
    else
      case p_source
        when 'cash' then select account.* into v_side from public.accounts account where account.id = public.tenant_cash_account_internal(v_tenant);
        when 'handed' then v_side := public.cash_side_account_internal(v_tenant, 'handed');
        else v_side := public.contribution_account_internal(v_tenant);
      end case;
      if v_side.id is null then raise exception using errcode = '23514', message = 'bill_account_missing'; end if;
      v_entry := public.post_manual_journal_v1(
        'bill:' || v_key || ':' || left(gen_random_uuid()::text, 8), p_paid_on, 'adjustment',
        v_title || case p_source when 'owner' then ' · lo pagó otra persona' when 'handed' then ' · con el efectivo por depositar' else ' · con efectivo' end,
        'Anotado en «Disponible» como ya pagado',
        jsonb_build_array(jsonb_build_object('account_id', v_account.id, 'debit', p_amount, 'description', v_title),
                          jsonb_build_object('account_id', v_side.id, 'credit', p_amount, 'description', v_title)));
    end if;
    -- Salió de la caja antes del último conteo: ese faltante queda explicado.
    if p_source = 'cash' then
      perform public.explain_cash_count_internal(v_tenant, v_actor, v_at, jsonb_strip_nulls(jsonb_build_object(
        'kind', 'bill', 'title', v_title, 'amount', -p_amount::bigint, 'expense_id', v_expense.id, 'number', v_expense.expense_number, 'ok', true)));
    end if;
  end if;

  insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, journal_entry_id, expense_id, settled_by)
  values (v_tenant, v_key, p_amount, p_paid_on, p_source, (v_entry->>'entry_id')::uuid, v_expense.id, v_actor)
  on conflict (tenant_id, bill_key) do update
     set amount = excluded.amount, paid_on = excluded.paid_on, source = excluded.source, journal_entry_id = excluded.journal_entry_id,
         expense_id = excluded.expense_id, settled_by = excluded.settled_by, settled_at = now();
  return jsonb_strip_nulls(jsonb_build_object('key', v_key, 'amount', p_amount::bigint, 'source', p_source, 'title', v_title,
    'expense_id', v_expense.id, 'entry_id', v_entry->>'entry_id', 'replayed', false));
end;
$function$;

-- «Deshacer». Un gasto de la caja lo borra antes la app por su camino de siempre,
-- que también corrige el conteo.
create or replace function public.undo_bill_settlement_v1(p_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_old public.bill_settlements%rowtype;
  v_entry public.journal_entries%rowtype;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_ahead_forbidden';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':bill:' || btrim(p_key), 0));
  select settled.* into v_old from public.bill_settlements settled
   where settled.tenant_id = v_tenant and settled.bill_key = btrim(p_key) for update;
  if not found then return jsonb_build_object('undone', false); end if;
  if exists (select 1 from public.expenses expense where expense.id = v_old.expense_id and expense.posting_status <> 'void') then
    raise exception using errcode = '55000', message = 'bill_expense_still_posted';
  end if;
  select entry.* into v_entry from public.journal_entries entry
   where entry.id = v_old.journal_entry_id and entry.tenant_id = v_tenant and entry.status = 'posted'
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = v_tenant and undone.reversal_of_id = entry.id and undone.status = 'posted');
  if found then
    perform public.reverse_manual_journal_v1('undo:' || v_entry.id, v_entry.id, 'Se deshizo en «Disponible»');
    if v_old.source = 'cash' then
      perform public.explain_cash_count_internal(v_tenant, v_actor,
        (v_old.paid_on::timestamp + interval '12 hours') at time zone public.workshop_time_zone_internal(v_tenant),
        jsonb_build_object('kind', 'bill', 'title', v_entry.description || ' · deshecho', 'amount', v_old.amount::bigint, 'ok', true));
    end if;
  end if;
  delete from public.bill_settlements settled where settled.tenant_id = v_tenant and settled.bill_key = v_old.bill_key;
  return jsonb_build_object('undone', true);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 7. En «Hoy», a quien manda
-- ---------------------------------------------------------------------------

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

CREATE OR REPLACE FUNCTION public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices', 'week', 'apps', 'cash', 'bills'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;

  with rows as (
    select r.item, r.n, r.item#>>'{data,job,id}' as job_id, (r.item->>'rank')::numeric as rank,
           (r.item->>'sort_at')::timestamptz as sort_at,
           array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], r.item->>'grp') as part
      from jsonb_array_elements(v_all) with ordinality r(item, n)
  ), active as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select distinct on (rows.job_id) rows.*
      from rows where rows.job_id is not null and rows.item#>'{data,job}' ? 'stage' order by rows.job_id, rows.n
  ), jobs as (
    -- En su grupo, el trabajo va a la altura de lo que más apura de él.
    select active.n, active.item, active.job_id, active.part,
           coalesce(first.rank, active.rank) as rank, case when first.rank is null then active.sort_at else first.sort_at end as sort_at,
           first.rank is not null as raised
      from active
      left join lateral (
        select task.rank, task.sort_at
          from rows task
         where task.job_id = active.job_id and task.item->>'kind' = 'task' and task.part = active.part and task.rank < active.rank
         order by task.rank, task.sort_at
         limit 1
      ) first on true
  ), steps as (
    select task.n, jobs.n as job_n, task.item,
           jsonb_build_object('grp', jobs.item->'grp', 'rank', case when jobs.sort_at is null then jobs.rank - 0.001 else jobs.rank end,
             'sort_at', jobs.sort_at - interval '1 millisecond') as place
      from rows task
      join jobs on jobs.job_id = task.job_id
     where task.item->>'kind' = 'task' and (jobs.part, jobs.rank) <= (task.part, task.rank)
  ), asks as (
    select ask.n, jobs.n as job_n, ask.item
      from rows ask
      join jobs on jobs.job_id = ask.job_id and jobs.n <> ask.n
     where ask.item->>'kind' = 'ask' and jobs.part <= ask.part
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when up.raised then jsonb_build_object('rank', up.rank, 'sort_at', up.sort_at) else '{}'::jsonb end
           || case when mine.tasks is null and more.asks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data'
                     || jsonb_strip_nulls(jsonb_build_object('tasks', mine.tasks, 'asks', more.asks))) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join jobs up on up.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true
    left join lateral (
      select jsonb_agg(jsonb_build_object('key', a.item->'item_key', 'title', a.item#>'{data,ask,title}') order by a.n) as asks
        from asks a where a.job_n = rows.n) more on true;
  return v_all;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_title_internal(p_kind text, p_data jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}',
    'Flete de ' || (p_data#>>'{freight,supplier}'), p_data#>>'{bill,title}', p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'price_review' then 'Precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'Programa atrasado'
      when 'cash_count' then 'Contar la caja'
      when 'freight_pay' then 'Flete por anotar'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_kind = 'job_reply' and p_data#>>'{said,step}' = 'adjust_quote' then 'Ajustar el presupuesto de ' || coalesce(who, number)
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{missing,sent}' is not null then 'Completar el presupuesto de '
                                 when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'cash_count' then 'Contar la caja'
      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
      when 'bill_due' then 'Pagar ' || (p_data#>>'{bill,title}')
      when 'bill_unclear' then (p_data#>>'{bill,title}') || ' no aparece pagado'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total)
           || coalesce(', quedaría en ' || public.agent_money_internal(case when p_data#>>'{said,step}' = 'adjust_quote' then (p_data#>>'{ask,total_after}')::numeric end)
                       || ' sin ' || (select string_agg(lower(gone->>'name'), ', ') from jsonb_array_elements(p_data#>'{ask,leaves}') gone), '') end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'cash_count' then 'la última ' || public.agent_today_ago_internal((p_data#>>'{cash,last_at}')::timestamptz, p_now, p_zone)
           || ', ' || public.agent_money_internal((p_data#>>'{cash,last}')::numeric) end,
    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
           || ' en efectivo a ' || (p_data#>>'{freight,carrier}') end,
    case when p_kind in ('bill_due', 'bill_unclear') then public.agent_money_internal((p_data#>>'{bill,amount}')::numeric)
           || case when (p_data#>>'{bill,estimated}')::boolean then ' estimado' else '' end
           || case when p_kind = 'bill_due' then ', vence el ' else ', venció el ' end
           || to_char((p_data#>>'{bill,on}')::date, 'DD-MM') end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

-- ---------------------------------------------------------------------------
-- 8. Permisos
-- ---------------------------------------------------------------------------

revoke all on function public.vat_months_internal(uuid, date, date, timestamptz) from public, anon, authenticated;
revoke all on function public.funds_now_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.bill_title_internal(text, text, date) from public, anon, authenticated;
revoke all on function public.learned_monthly_bills_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.bills_ahead_internal(uuid, date, timestamptz) from public, anon, authenticated;
revoke all on function public.takings_by_month_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.cash_ahead_internal(uuid, integer, timestamptz) from public, anon, authenticated;
revoke all on function public.contribution_account_internal(uuid) from public, anon, authenticated;
revoke all on function public.agent_today_bills_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.cash_ahead_v1(integer) from public, anon;
revoke all on function public.save_planned_bill_v1(uuid, text, numeric, date, integer, boolean) from public, anon;
revoke all on function public.settle_bill_v1(text, numeric, date, text) from public, anon;
revoke all on function public.undo_bill_settlement_v1(text) from public, anon;
grant execute on function public.cash_ahead_v1(integer) to authenticated, service_role;
grant execute on function public.save_planned_bill_v1(uuid, text, numeric, date, integer, boolean) to authenticated, service_role;
grant execute on function public.settle_bill_v1(text, numeric, date, text) to authenticated, service_role;
grant execute on function public.undo_bill_settlement_v1(text) to authenticated, service_role;

comment on table public.planned_bills is 'Los pagos que alguien agregó a mano a lo que viene, una vez o cada ciertos meses (2026-12-17).';
comment on table public.bill_settlements is 'Qué pagos de los que vienen ya se hicieron, de dónde salió la plata y con qué asiento o gasto quedaron (2026-12-17).';
comment on function public.cash_ahead_v1(integer) is
  'Cuánto hay, qué pagos vienen y cuánto se puede comprar por semana sin quedar bajo una semana de sueldos. Sólo para quien lleva la contabilidad.';

notify pgrst, 'reload schema';

commit;
