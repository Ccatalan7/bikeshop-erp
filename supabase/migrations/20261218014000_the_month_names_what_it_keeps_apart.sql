-- El mes dice qué es lo que pone aparte (2026-12-17).
--
--   1. Un mes decía «Ventas sin registrar» en negativo. Es la diferencia entre el libro
--      y las ventas, y ahí caían juntas dos cosas opuestas: lo que está en el libro y
--      nadie registró (suma), y una venta enviada que nunca se contabilizó (resta).
--      La segunda va aparte, «Sin contabilizar».
--   2. «Ajustes de bodega» era una sola cifra. Ahora dice de qué es: lo que faltó o
--      sobró al contar, lo que pasó a consumible y las correcciones de costo.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Cuerpos de 20261218013000.
create or replace function public.month_details_internal(p_tenant_id uuid, p_month jsonb, p_now timestamptz default now())
returns table (part text, key text, label text, value numeric)
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_starts date := to_date((p_month->>'month') || '-01', 'YYYY-MM-DD');
  v_ends date := (p_month->>'through')::date;
  v_part text;
  v_cut jsonb;
  v_left numeric;
  v_unbooked numeric;
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
begin
  if p_month is null then return; end if;
  -- Lo vendido y lo que costó, por grupo. Lo que está en los libros y no en una
  -- venta va en su propia fila: lo de adentro suma lo de afuera.
  foreach v_part in array array['sales', 'goods'] loop
    v_cut := public.business_cut_internal(p_tenant_id, case v_part when 'sales' then 'net' else 'goods' end, 'group', null,
               v_starts, v_ends, '[]'::jsonb, 'none', 20, p_now);
    return query select v_part, one->>'key', one->>'label', round((one->>'value')::numeric)
      from jsonb_array_elements(v_cut->'rows') one where round((one->>'value')::numeric) <> 0;
    -- Lo que se cobró con tarjeta y va al SII: ya viene restado de lo vendido.
    if v_part = 'sales' and coalesce((p_month->>'cardVat')::numeric, 0) > 0 then
      part := v_part; key := 'card_vat'; label := 'IVA de ventas con tarjeta'; value := -(p_month->>'cardVat')::numeric;
      return next;
    end if;
    v_left := (p_month->>case v_part when 'sales' then 'netSales' else 'goodsCost' end)::numeric
              + case v_part when 'sales' then coalesce((p_month->>'cardVat')::numeric, 0) else 0 end
              - coalesce((select sum(round((one->>'value')::numeric)) from jsonb_array_elements(v_cut->'rows') one), 0);
    -- Una venta que nunca llegó al libro resta aparte: si no, se come a las que
    -- están en el libro y nadie registró.
    if v_part = 'sales' then
      select round(coalesce(sum(coalesce(invoice.net_amount, invoice.total)), 0)) into v_unbooked
        from public.sales_invoices invoice
       where invoice.tenant_id = p_tenant_id and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)
         and invoice.date >= v_starts::timestamp at time zone v_zone and invoice.date < (v_ends + 1)::timestamp at time zone v_zone
         and not exists (select 1 from public.journal_entries entry
                          where entry.tenant_id = p_tenant_id and entry.source_module = 'sales_invoices' and entry.status = 'posted'
                            and entry.source_reference in (invoice.id::text, invoice.invoice_number));
      if v_unbooked >= 100 then
        part := v_part; key := 'unbooked'; label := 'Sin contabilizar'; value := -v_unbooked;
        return next;
        v_left := v_left + v_unbooked;
      end if;
    end if;
    -- Menos de cien pesos es redondeo.
    if abs(v_left) >= 100 then
      part := v_part; key := 'books'; label := case v_part when 'sales' then 'Ventas sin registrar' else 'Consumibles y ajustes de costo' end; value := v_left;
      return next;
    end if;
  end loop;

  if p_month->>'wagesSource' = 'estimated' then
    v_cut := public.business_cut_internal(p_tenant_id, 'wages', 'person', null, v_starts, v_ends, '[]'::jsonb, 'none', 20, p_now);
    return query select 'wages'::text, one->>'key', one->>'label', round((one->>'value')::numeric)
      from jsonb_array_elements(v_cut->'rows') one where round((one->>'value')::numeric) <> 0;
  end if;

  return query
    select one.part, one.id::text, one.name, one.amount
      from (select case when account.code like '6201%' then 'rent'
                        when account.code like '6101%' or account.code like '6102%' or account.code like '6104%' then 'wages'
                        else 'other' end as part, account.id,
                   regexp_replace(btrim(account.name), '^(salario|sueldo)s?\s*[-·:]\s*', '', 'i') as name,
                   round(sum(coalesce(posting.debit_amount, 0) - coalesce(posting.credit_amount, 0))) as amount
              from public.journal_lines posting
              join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
              join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
             where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and account.type in ('income', 'expense')
               and entry.entry_date between v_starts and v_ends
               and coalesce(account.category, '') not in ('operatingIncome', 'costOfGoodsSold') and account.code not in ('4203', '6198')
               and coalesce(entry.source_module, '') not in ('product_conversion', 'inventory_regularization', 'inventory_cost_settlement')
             group by account.id, account.code, account.name) one
     where one.amount <> 0 and not (one.part = 'wages' and p_month->>'wagesSource' = 'estimated')
       -- El arriendo que va corriendo o que nadie anotó lo dice su parte.
       and not (one.part = 'rent' and (p_month->>'rentSource' = 'estimated' or (p_month->>'partial')::boolean));

  -- La bodega, que va aparte: con su signo, lo que le hizo a los libros.
  return query
    select 'warehouse'::text, one.key,
           case one.key when 'short' then 'Faltó al contar' when 'over' then 'Sobró al contar'
                        when 'converted' then 'Pasó a consumible' else 'Correcciones de costo' end, one.amount
      from (select case when entry.source_module = 'product_conversion' then 'converted'
                        when entry.source_module in ('inventory_regularization', 'inventory_cost_settlement') then 'fixed'
                        when account.code = '4203' then 'over' else 'short' end as key,
                   round(sum(coalesce(posting.credit_amount, 0) - coalesce(posting.debit_amount, 0))) as amount
              from public.journal_lines posting
              join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
              join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
             where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and account.type in ('income', 'expense')
               and entry.entry_date between v_starts and v_ends
               and (account.code in ('4203', '6198')
                    or coalesce(entry.source_module, '') in ('product_conversion', 'inventory_regularization', 'inventory_cost_settlement'))
             group by 1) one
     where one.amount <> 0;
end;
$function$;

create or replace function public.month_review_internal(p_tenant_id uuid, p_month date default null, p_now timestamptz default now())
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_result jsonb := public.business_result_internal(p_tenant_id, 13, p_now);
  v_months jsonb;
  v_name text;
  v_month jsonb;
  v_before jsonb;
  v_starts date;
  v_closing public.month_closings%rowtype;
  v_parts jsonb;
  v_warehouse jsonb;
  v_changes jsonb := '[]'::jsonb;
  v_later jsonb := '[]'::jsonb;
begin
  select coalesce(jsonb_agg(one || jsonb_build_object('cardVat', coalesce(v_result->'cardVat'->(one->>'month'), '0'::jsonb)) order by one->>'month'), '[]'::jsonb)
    into v_months
    from jsonb_array_elements(v_result->'months') one
   -- Desde el primer mes con ventas.
   where one->>'month' >= (select min(sold->>'month') from jsonb_array_elements(v_result->'months') sold where (sold->>'netSales')::numeric > 0);
  if jsonb_array_length(v_months) = 0 then
    return jsonb_build_object('today', v_today, 'months', '[]'::jsonb);
  end if;

  -- Sin pedir uno, el último que terminó; en el primer mes de un taller, ése.
  v_name := coalesce(to_char(p_month, 'YYYY-MM'),
    (select max(one->>'month') from jsonb_array_elements(v_months) one where not (one->>'partial')::boolean),
    (select max(one->>'month') from jsonb_array_elements(v_months) one));
  select one into v_month from jsonb_array_elements(v_months) one where one->>'month' = v_name;
  if v_month is null then
    raise exception using errcode = 'P0002', message = 'month_not_found';
  end if;
  v_starts := to_date(v_name || '-01', 'YYYY-MM-DD');
  -- El mes que va corriendo no se compara con uno entero.
  if not (v_month->>'partial')::boolean then
    select one into v_before from jsonb_array_elements(v_months) one where one->>'month' = to_char(v_starts - interval '1 month', 'YYYY-MM');
  end if;

  with facts(n, key, field, source) as (
    values (1, 'sales', 'netSales', null), (2, 'goods', 'goodsCost', null), (3, 'wages', 'wages', 'wagesSource'),
           (4, 'rent', 'rent', 'rentSource'), (5, 'other', 'otherExpenses', null)
  ), inside as (
    select coalesce(here.part, there.part) as part, coalesce(here.key, there.key) as key, coalesce(here.label, there.label) as label,
           coalesce(here.value, 0) as value, there.value as before
      from public.month_details_internal(p_tenant_id, v_month, p_now) here
      full join public.month_details_internal(p_tenant_id, v_before, p_now) there on there.part = here.part and there.key = here.key
  )
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', facts.key, 'value', (v_month->>facts.field)::bigint, 'before', (v_before->>facts.field)::bigint,
           'estimated', case when v_month->>facts.source = 'estimated' then true end,
           'rows', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', inside.key, 'label', inside.label, 'value', inside.value::bigint,
                             'before', case when v_before is not null then coalesce(inside.before, 0)::bigint end))
                             order by inside.value desc, inside.before desc nulls last, inside.label)
                      from inside where inside.part = facts.key))) order by facts.n),
         (select jsonb_agg(jsonb_build_object('key', inside.key, 'label', inside.label, 'value', inside.value::bigint) order by abs(inside.value) desc, inside.label)
            from inside where inside.part = 'warehouse' and inside.value <> 0)
    into v_parts, v_warehouse from facts;

  select closing.* into v_closing from public.month_closings closing where closing.tenant_id = p_tenant_id and closing.month = v_starts;
  if found then
    select coalesce(jsonb_agg(jsonb_build_object('key', was.key, 'was', was.value::bigint, 'now', (public.month_figures_internal(v_month)->>was.key)::bigint)), '[]'::jsonb)
      into v_changes
      from jsonb_each_text(v_closing.figures) was
     where was.key <> 'result' and abs(was.value::numeric - (public.month_figures_internal(v_month)->>was.key)::numeric) >= 100;
    if jsonb_array_length(v_changes) > 0 then
      -- Lo que se anotó en ese mes después de cerrarlo, con su efecto en lo que quedó.
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', late.kind, 'id', late.id, 'title', late.title, 'on', late.on_day,
               'amount', late.effect)) order by abs(late.effect) desc, late.on_day), '[]'::jsonb)
        into v_later
        from (select case when expense.id is null then 'journal_entry' else 'expense' end as kind, coalesce(expense.id, entry.id) as id,
                     public.assistant_truncate_utf8_internal_v1(coalesce(nullif(btrim(expense.supplier_name), ''), nullif(btrim(entry.description), ''), entry.entry_number), 160) as title,
                     entry.entry_date as on_day, round(sum(posting.credit_amount - posting.debit_amount))::bigint as effect
                from public.journal_entries entry
                join public.journal_lines posting on posting.entry_id = entry.id and posting.tenant_id = entry.tenant_id
                join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
                left join public.expenses expense on expense.tenant_id = entry.tenant_id and entry.source_module = 'expenses' and expense.expense_number = entry.source_reference
               where entry.tenant_id = p_tenant_id and entry.status = 'posted' and entry.created_at > v_closing.closed_at
                 and entry.entry_date between v_starts and (v_month->>'through')::date
                 and account.type in ('income', 'expense') and account.code not in ('4203', '6198')
                 and coalesce(entry.source_module, '') not in ('product_conversion', 'inventory_regularization', 'inventory_cost_settlement')
               group by expense.id, expense.supplier_name, entry.id, entry.description, entry.entry_number, entry.entry_date
              having round(sum(posting.credit_amount - posting.debit_amount)) <> 0
               order by abs(sum(posting.credit_amount - posting.debit_amount)) desc limit 12) late;
    end if;
  end if;

  return jsonb_build_object(
    'today', v_today,
    'months', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('month', one->>'month', 'result', (one->>'result')::bigint,
                  'partial', case when (one->>'partial')::boolean then true end,
                  'estimated', case when one->>'rentSource' = 'estimated' or one->>'wagesSource' = 'estimated' then true end)) order by one->>'month')
                 from jsonb_array_elements(v_months) one),
    'month', jsonb_strip_nulls(jsonb_build_object(
      'month', v_name, 'through', v_month->>'through', 'partial', case when (v_month->>'partial')::boolean then true end,
      'result', (v_month->>'result')::bigint, 'before', (v_before->>'result')::bigint, 'previous', v_before->>'month',
      'parts', v_parts, 'warehouse', nullif((v_month->>'stockCorrections')::bigint, 0), 'warehouse_rows', v_warehouse,
      'checks', public.month_checks_internal(p_tenant_id, v_month, p_now),
      'closed_at', v_closing.closed_at, 'changes', v_changes, 'later', v_later)));
end;
$function$;

revoke all on function public.month_details_internal(uuid, jsonb, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.month_review_internal(uuid, date, timestamptz) from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';

commit;
