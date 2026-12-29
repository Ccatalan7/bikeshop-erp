-- El presupuesto de compra sale de lo que el taller ha comprado, no del saldo.
--
-- «Para comprar a la semana» era lo más que se podía gastar sin quedar bajo una semana de sueldos, con lo que
-- decían banco y caja. Eso contesta otra pregunta: cuánta plata hay, no cuánto conviene comprar. Y daba más
-- del doble de lo que el taller compra.
--
-- El dueño (2026-12-29): «para hacer los presupuestos tienes que basarte en… el registro histórico de compras
-- y qué porcentaje representan estas del ingreso total mes a mes… Hay que ir viendo mes a mes con el
-- movimiento de ese mismo mes y ver cuánto se compró».
--
-- La cuenta (`purchase_month_internal`):
--   - la parte que se compra: compras entre cobros, de los últimos doce meses cerrados y bien registrados;
--   - el presupuesto del mes: esa parte de lo que entra ese mes, lo que va más lo que falta por vender;
--   - lo que queda: el presupuesto menos lo comprado y menos lo pedido que todavía no tiene su factura.
-- Sin arrastre de un mes al otro: lo que se propone pedir ya descuenta el stock que hay.
--
-- `company_settings.purchase_share` fija la parte a mano, en porcentaje (20 = un quinto de lo que entra).
--
-- Contrato: docs/architecture/cash-ahead-contract.md «Cuánto queda para comprar».
-- Prueba: supabase/tests/the_budget_comes_from_the_record.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261230160000_the_budget_comes_from_the_record.sql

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

-- 1. Lo que se pidió y todavía no tiene factura.
create function public.purchases_on_order_internal(p_tenant_id uuid)
returns numeric
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with orders as materialized (
    -- Un pedido cuenta hasta que se ingresa su factura o alguien lo cierra. Un mes sin ninguna señal
    -- (`stale`) es que no se compró.
    select (o.value->>'supplier_id')::uuid as supplier_id, (o.value->>'ordered_at')::timestamptz as ordered_at,
           coalesce((o.value->>'total')::numeric, (o.value#>>'{purchases,0,total}')::numeric, 0) as total
      from jsonb_array_elements(public.supplier_orders_in_transit_internal(p_tenant_id)->'orders') o
     where coalesce(o.value->>'stale', 'false') <> 'true'
       and not exists (select 1 from jsonb_array_elements(coalesce(o.value->'purchases', '[]'::jsonb)) bought
                        where public.purchase_invoice_is_posted_internal(bought.value->>'status'))
  ), quotes as materialized (
    -- Lo que contestó por su chat a lo que se le pidió, mientras no aparezca como pedido o factura.
    select distinct on (q.supplier_id) q.supplier_id, q.said_at, q.total_amount as total
      from public.supplier_quotes q
     where q.tenant_id = p_tenant_id and q.dropped_at is null and q.total_amount > 0
       and q.said_at > clock_timestamp() - interval '15 days'
     order by q.supplier_id, q.said_at desc, q.created_at desc
  ), quoted as materialized (
    select quotes.* from quotes
     where exists (select 1 from public.supplier_asked_internal(p_tenant_id, quotes.supplier_id, quotes.said_at))
       and not exists (select 1 from orders where orders.supplier_id = quotes.supplier_id and orders.ordered_at > quotes.said_at - interval '15 days')
       and not exists (select 1 from public.purchase_invoices invoice
                        where invoice.tenant_id = p_tenant_id and invoice.supplier_id = quotes.supplier_id and invoice.created_at > quotes.said_at
                          and public.purchase_invoice_is_posted_internal(invoice.status))
  ), asked as (
    -- Lo pedido sin respuesta todavía, a lo que costó la última vez.
    select ask.quantity * coalesce(member.bought_cost, product.cost, 0)
             * case when public.supplier_no_tax_internal(p_tenant_id, ask.supplier_id) then 1 else 1.19 end as total
      from public.stock_need_asks_open_internal(p_tenant_id) ask
      left join public.products product on product.id = ask.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = ask.product_id
     where not exists (select 1 from quoted where quoted.supplier_id = ask.supplier_id)
       -- Ya facturó: lo que no vino ahí no se da por gastado.
       and not exists (select 1 from public.purchase_invoices invoice
                        where invoice.tenant_id = p_tenant_id and invoice.supplier_id = ask.supplier_id and invoice.created_at > ask.asked_at
                          and public.purchase_invoice_is_posted_internal(invoice.status))
  )
  select round(coalesce((select sum(orders.total) from orders), 0) + coalesce((select sum(quoted.total) from quoted), 0)
               + coalesce((select sum(asked.total) from asked), 0))
$$;

-- 2. El mes: cuánto entra, qué parte se compra, cuánto se compró y cuánto queda.
create function public.purchase_month_internal(p_tenant_id uuid, p_now timestamptz default now())
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_month date := date_trunc('month', p_now at time zone v_zone)::date;
  v_next date := (date_trunc('month', p_now at time zone v_zone) + interval '1 month')::date;
  v_monday date := date_trunc('week', p_now at time zone v_zone)::date;
  v_history jsonb;
  v_share numeric;
  v_months integer;
  v_with integer;
  v_set numeric;
  v_income numeric;
  v_bought numeric;
  v_ordered numeric;
  v_rate numeric;
  v_season jsonb;
  v_base numeric;
  v_expected numeric;
  v_after numeric;
  v_budget numeric;
begin
  with months as (
    select turn::date as month from generate_series(v_month - interval '12 months', v_month::timestamp, interval '1 month') turn
  ), takings as (
    select date_trunc('month', payment.date at time zone v_zone)::date as month, sum(payment.amount) as amount
      from public.sales_payments payment
     where payment.tenant_id = p_tenant_id and payment.deleted_at is null
       and payment.date >= (v_month - interval '12 months') at time zone v_zone and payment.date <= p_now
     group by 1
  ), purchases as (
    select entry.month, sum(entry.amount) as amount
      from (select date_trunc('month', invoice.date at time zone v_zone)::date as month, invoice.total as amount
              from public.purchase_invoices invoice
             where invoice.tenant_id = p_tenant_id and public.purchase_invoice_is_posted_internal(invoice.status)
               and invoice.date >= (v_month - interval '12 months') at time zone v_zone and invoice.date < v_next::timestamp at time zone v_zone
            union all
            select date_trunc('month', note.issue_date at time zone v_zone)::date, -note.total_amount
              from public.purchase_credit_notes note
             where note.tenant_id = p_tenant_id and note.status = 'posted'
               and note.issue_date >= (v_month - interval '12 months') at time zone v_zone and note.issue_date < v_next::timestamp at time zone v_zone) entry
     group by entry.month
  ), complete as (
    -- Un mes con ventas en menos del 70 % de sus días abiertos está a medio registrar.
    select turn.month from public.takings_by_month_internal(p_tenant_id, p_now) turn
  ), told as (
    select months.month, coalesce(takings.amount, 0) as income, coalesce(purchases.amount, 0) as bought,
           months.month < v_month and complete.month is not null as counts
      from months
      left join takings using (month)
      left join purchases using (month)
      left join complete using (month)
  )
  select sum(told.bought) filter (where told.counts) / nullif(sum(told.income) filter (where told.counts), 0),
         count(*) filter (where told.counts), count(*) filter (where told.counts and told.bought > 0),
         coalesce(sum(told.income) filter (where told.month = v_month), 0),
         coalesce(sum(told.bought) filter (where told.month = v_month), 0),
         coalesce(jsonb_agg(jsonb_build_object('month', told.month, 'income', round(told.income)::bigint, 'bought', round(told.bought)::bigint)
                            order by told.month) filter (where told.counts or told.month = v_month), '[]'::jsonb)
    into v_share, v_months, v_with, v_income, v_bought, v_history from told;

  select case when setting.value ~ '^\d{1,2}([.,]\d{1,2})?$' then replace(setting.value, ',', '.')::numeric end into v_set
    from public.company_settings setting where setting.tenant_id = p_tenant_id and setting.key = 'purchase_share';
  if v_set > 0 then
    v_share := v_set / 100;
  elsif v_with < 3 then
    -- Con compras en menos de tres meses no hay costumbre que seguir.
    v_share := null;
  end if;

  v_ordered := public.purchases_on_order_internal(p_tenant_id);

  -- Lo que falta por entrar este mes: el ritmo de ocho semanas por hora abierta y la temporada del año
  -- pasado, como en `cash_ahead_internal`. Aquí va el cobro entero, sin la comisión de la tarjeta.
  with past as (
    select week::date as monday from generate_series((v_monday - 56)::timestamp, (v_monday - 7)::timestamp, interval '7 days') week
  ), weeks as (
    select (select coalesce(sum(payment.amount), 0) from public.sales_payments payment
             where payment.tenant_id = p_tenant_id and payment.deleted_at is null
               and payment.date >= past.monday::timestamp at time zone v_zone
               and payment.date < (past.monday + 7)::timestamp at time zone v_zone) as amount,
           public.workshop_open_hours_internal(p_tenant_id, past.monday::timestamp at time zone v_zone,
             (past.monday + 7)::timestamp at time zone v_zone) as hours
      from past
  )
  select sum(weeks.amount) / sum(weeks.hours) into v_rate from weeks where weeks.hours > 0 and weeks.amount > 0;
  select jsonb_object_agg(rates.month, rates.rate) into v_season from public.takings_by_month_internal(p_tenant_id, p_now) rates;
  select avg((v_season->>to_char(date_trunc('month', week + interval '3 days') - interval '1 year', 'YYYY-MM-DD'))::numeric) into v_base
    from generate_series((v_monday - 56)::timestamp, (v_monday - 7)::timestamp, interval '7 days') week;
  select round(v_income + coalesce(sum(part.amount) filter (where part.month = v_month), 0), -3),
         round(sum(part.amount) filter (where part.month = v_next), -3)
    into v_expected, v_after
    from (select span.month,
                 coalesce(v_rate, 0) * public.workshop_open_hours_internal(p_tenant_id, span.starts_at, span.ends_at)
                   * coalesce(least(greatest((v_season->>to_char(span.month - interval '1 year', 'YYYY-MM-DD'))::numeric / nullif(v_base, 0), 0.6), 1.15), 1) as amount
            from (values (v_month, p_now, v_next::timestamp at time zone v_zone),
                         (v_next, v_next::timestamp at time zone v_zone, (v_next + interval '1 month') at time zone v_zone)) span(month, starts_at, ends_at)) part;

  v_budget := floor(v_share * v_expected / 1000) * 1000;
  return jsonb_strip_nulls(jsonb_build_object(
    'month', v_month,
    'share', round(v_share * 100, 1), 'share_months', case when v_set > 0 then null else v_months end,
    'income', round(v_income)::bigint, 'expected', v_expected::bigint,
    'budget', v_budget::bigint, 'bought', round(v_bought)::bigint, 'ordered', v_ordered::bigint,
    -- Bajo cero, lo que ya se pasó.
    'left', (v_budget - round(v_bought) - v_ordered)::bigint,
    'week', (floor(v_budget * 7 / (v_next - v_month) / 1000) * 1000)::bigint,
    'next', case when v_share is not null then jsonb_build_object('month', v_next, 'budget', (floor(v_share * v_after / 1000) * 1000)::bigint) end,
    'history', v_history));
end;
$$;

revoke all on function public.purchases_on_order_internal(uuid) from public, anon, authenticated;
revoke all on function public.purchase_month_internal(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.purchases_on_order_internal(uuid) to service_role;
grant execute on function public.purchase_month_internal(uuid, timestamptz) to service_role;

-- 3. «Disponible» compra al ritmo del registro. Sin historia, lo de antes: lo que aguanta la semana más justa.
select pg_temp.patch_function('public.cash_ahead_internal(uuid, integer, timestamp with time zone)', jsonb_build_array(
  jsonb_build_array($a$  v_tight date;
begin$a$, $b$  v_tight date;
  v_plan jsonb := public.purchase_month_internal(p_tenant_id, p_now);
begin$b$),
  jsonb_build_array($a$    'budget', greatest(floor(v_budget / 1000) * 1000, 0)::bigint,$a$,
    $b$    'budget', coalesce((v_plan->>'week')::bigint, greatest(floor(v_budget / 1000) * 1000, 0)::bigint),
    -- El presupuesto del mes, según el registro de compras (20261230160000).
    'month', case when v_plan ? 'budget' then v_plan end,$b$)));

-- 4. Lo que se puede comprar, a quien compra. Las apps de antes leen `budget` y `weeks`; las de ahora, `month`.
create or replace function public.purchase_budget_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_today date;
  v_month jsonb;
begin
  if v_tenant is null or auth.uid() is null or not (v_tenant = any (public.rls_purchase_tenant_ids())) then
    raise exception using errcode = '42501', message = 'purchase_budget_forbidden';
  end if;
  v_today := (clock_timestamp() at time zone public.workshop_time_zone_internal(v_tenant))::date;
  v_month := public.purchase_month_internal(v_tenant, clock_timestamp());
  if not v_month ? 'budget' then
    return jsonb_build_object('only_budget', true, 'today', v_today, 'budget', 0, 'weeks', '[]'::jsonb);
  end if;
  if not public.can_manage_tenant_accounting(v_tenant) then
    -- Con la parte y el presupuesto se saca cuánto entra: a quien no lleva la contabilidad va sólo lo que
    -- queda y lo que se compró.
    v_month := v_month - array['share', 'share_months', 'income', 'expected', 'budget', 'week', 'next', 'history'];
  end if;
  return jsonb_build_object(
    'only_budget', true,
    'today', v_today,
    'month', v_month,
    'budget', coalesce((v_month->>'week')::bigint, greatest((v_month->>'left')::bigint, 0)),
    'weeks', jsonb_build_array(jsonb_build_object(
      'from', v_today, 'to', v_today + 6, 'balance', greatest((v_month->>'left')::bigint, 0))));
end;
$$;

commit;
