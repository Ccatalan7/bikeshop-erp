-- El IVA vence en un día hábil (2026-12-19).
--
-- `vat_months_internal` decía siempre el 20. El de noviembre cae domingo 20 de
-- diciembre y se declara y se paga el lunes 21: un plazo tributario que vence
-- en sábado, domingo o feriado pasa al primer día hábil siguiente (Código
-- Tributario, art. 36). «Disponible», «Hoy» y el F29 leen esta fecha.
--
-- Los feriados salen de `chile_public_holidays`, la misma tabla que usa el
-- pedido de la mañana. Sin los feriados de un año, quedan los fines de semana.
-- Cambia sólo la fecha: los montos, los pagos y a qué mes se asigna cada pago
-- siguen igual. «Disponible» lo descuenta en la semana en que se paga.
--
-- `month_checks_internal` buscaba el IVA del mes hasta el día 20 del siguiente;
-- con la fecha corrida no lo encontraba y el cierre del mes lo callaba. Busca
-- hasta fin del mes siguiente. Los demás pagos ya se acotan al mes mismo.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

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
    paid_on := v_paid[i];
    -- El 20 o, si no es hábil, el primer día hábil que sigue.
    select coalesce(min(turn::date), (v_months[i] + interval '1 month')::date + 19) into due_on
      from generate_series((v_months[i] + interval '1 month')::date + 19, (v_months[i] + interval '1 month')::date + 29, interval '1 day') turn
     where public.chile_business_day_internal(turn::date);
    return next;
  end loop;
end;
$function$;

do $patch$
declare
  v_body text := pg_get_functiondef('public.month_checks_internal(uuid, jsonb, timestamptz)'::regprocedure);
  v_old constant text := 'from public.bills_ahead_internal(p_tenant_id, v_ends + 20, p_now) bill';
  v_count integer := (length(v_body) - length(replace(v_body, v_old, ''))) / length(v_old);
begin
  if v_count <> 1 then
    raise exception 'month_checks_internal no es la que se revisó (% coincidencias)', v_count;
  end if;
  execute replace(v_body, v_old, 'from public.bills_ahead_internal(p_tenant_id, v_ends + 31, p_now) bill');
end
$patch$;

commit;
