-- La lista de gastos lee una página con sus cifras (R-267).
--
-- La pantalla bajaba todos los gastos y después sus líneas, sus pagos y sus compras de a cien, un viaje tras
-- otro: 6,8 s con 349 gastos, y crecía con cada uno. Ahora la base contesta una vez con lo que se ve.
--
-- - Lee con los permisos de quien pregunta: con contabilidad, todos; quien compra, los que anotó y el flete
--   de una compra. A esa persona no se le da el total del mes, porque sería el de sus gastos y no el del taller.
-- - Los sueldos de un mismo día son una sola línea, con cada uno adentro. Son la mitad de los gastos.
-- - El día es el que se escribió: un gasto que sólo guarda el día queda a medianoche UTC, y en Chile ésa es
--   la noche anterior. Es la regla de `accounting_day_internal`, que una sesión no puede llamar; la prueba
--   compara las dos.
-- - «A esta altura»: lo que se llevaba del mes anterior el mismo día. Un mes entero contra uno a medias engaña.
--
-- No cambia ningún documento. Pruebas: a_page_of_expenses.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231084000_a_page_of_expenses.sql

begin;

set local lock_timeout = '3s';

create function public.expenses_page_v1(p_query jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security invoker
set search_path = pg_catalog, public
as $expenses$
declare
  v_shop uuid := public.user_tenant_id();
  v_books boolean;
  v_zone text;
  v_today date;
  v_month date;
  v_patterns text[];
  v_page integer := greatest(1, coalesce((p_query->>'page')::integer, 1));
  v_size integer := greatest(1, least(100, coalesce((p_query->>'page_size')::integer, 60)));
  v_from date := (p_query->>'from')::date;
  v_to date := (p_query->>'to')::date;
  -- El id de una categoría, o «none»: los que no tienen.
  v_category text := p_query->>'category';
  v_owed boolean := coalesce((p_query->>'owed')::boolean, false);
  v_answer jsonb;
begin
  if v_shop is null or auth.uid() is null then
    raise insufficient_privilege using message = 'Se requiere un taller activo';
  end if;
  v_books := v_shop = any (public.rls_accounting_tenant_ids());
  v_zone := coalesce((select nullif(btrim(tenant.timezone), '') from public.tenants tenant where tenant.id = v_shop), 'America/Santiago');
  v_today := (coalesce((p_query->>'now')::timestamptz, statement_timestamp()) at time zone v_zone)::date;
  v_month := date_trunc('month', v_today)::date;
  v_patterns := array(select jsonb_array_elements_text(p_query->'patterns'));

  with said as materialized (
    select expense.id, expense.expense_number, expense.notes, expense.reference, expense.document_type, expense.document_number,
           expense.supplier_name, expense.supplier_rut, expense.category_id, expense.posting_status, expense.payment_status,
           expense.payment_terms, expense.tags, expense.total_amount, expense.created_at,
           case when expense.posting_status = 'posted' and expense.payment_status not in ('paid', 'void')
                then greatest(expense.balance, 0) else 0 end as owes,
           case when (expense.issue_date at time zone 'UTC')::time = time '00:00' then (expense.issue_date at time zone 'UTC')::date
                else (expense.issue_date at time zone v_zone)::date end as day,
           category.name as category,
           line.account_code, line.account_name, line.detail, line.texts as line_texts,
           link.number as purchase_number, link.supplier as purchase_supplier, link.kind as purchase_kind, link.texts as link_texts,
           coalesce(link.n, 0) as purchases,
           -- El de su encabezado; si no lo dice, el de sus pagos.
           case when expense.payment_method_id is not null then
                  (select method.name from public.payment_methods method
                    where method.id = expense.payment_method_id and method.tenant_id = v_shop)
                else
                  (select case count(distinct payment.payment_method_id) when 0 then null when 1 then min(method.name) else 'Pago mixto' end
                     from public.expense_payments payment
                     left join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = v_shop
                    where payment.expense_id = expense.id and payment.tenant_id = v_shop and payment.amount > 0) end as method
      from public.expenses expense
      left join public.expense_categories category on category.id = expense.category_id and category.tenant_id = v_shop
      left join lateral (
        select (array_agg(item.account_code order by item.line_index, item.id))[1] as account_code,
               (array_agg(item.account_name order by item.line_index, item.id))[1] as account_name,
               (array_agg(item.description order by item.line_index, item.id))[1] as detail,
               string_agg(concat_ws(E'\n', item.account_code, item.account_name, item.description, item.cost_center), E'\n') as texts
          from public.expense_lines item
         where item.expense_id = expense.id and item.tenant_id = v_shop) line on true
      left join lateral (
        select (array_agg(purchase.invoice_number order by item.created_at, item.id))[1] as number,
               (array_agg(purchase.supplier_name order by item.created_at, item.id))[1] as supplier,
               (array_agg(item.link_kind order by item.created_at, item.id))[1] as kind,
               string_agg(concat_ws(E'\n', purchase.invoice_number, purchase.supplier_name, item.notes), E'\n') as texts,
               count(*) as n
          from public.expense_links item
          left join public.purchase_invoices purchase on purchase.id = item.purchase_invoice_id and purchase.tenant_id = v_shop
         where item.expense_id = expense.id and item.tenant_id = v_shop) link on true
     where expense.tenant_id = v_shop
  ), matched as materialized (
    select said.*
      from said
     where (v_from is null or said.day >= v_from)
       and (v_to is null or said.day <= v_to)
       and (not v_owed or said.owes > 0)
       and (cardinality(v_patterns) = 0 or public.search_text_fold(concat_ws(E'\n',
              said.expense_number, said.notes, said.reference, said.supplier_name, said.supplier_rut, said.category, said.method,
              case said.document_type when 'invoice' then 'Factura' when 'receipt' then 'Boleta' when 'ticket' then 'Ticket'
                when 'reimbursement' then 'Reembolso' end,
              said.document_number, said.payment_terms, array_to_string(said.tags, E'\n'), said.line_texts, said.link_texts,
              to_char(said.day, 'DD/MM/YYYY'),
              translate(to_char(said.total_amount, 'FM999,999,999,999'), ',', '.'))) ~ all (v_patterns))
  ), filtered as materialized (
    select matched.*, matched.posting_status = 'void' as is_void, date_trunc('month', matched.day)::date as month,
           -- Los sueldos de un mismo día van juntos. Uno solo es una fila como cualquiera.
           case when matched.account_code like '6101%'
                 and count(*) filter (where matched.account_code like '6101%') over (partition by matched.day) > 1
                then 'sueldos-' || matched.day else matched.id::text end as line
      from matched
     where v_category is null or matched.category_id::text = v_category or (v_category = 'none' and matched.category_id is null)
  ), lines as (
    select filtered.line, filtered.day, filtered.month, max(filtered.created_at) as at,
           coalesce(sum(filtered.total_amount) filter (where not filtered.is_void), 0) as total,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', filtered.id, 'number', filtered.expense_number,
             'notes', nullif(btrim(filtered.notes), ''), 'reference', nullif(btrim(filtered.reference), ''),
             'detail', nullif(btrim(filtered.detail), ''), 'document', nullif(btrim(filtered.document_number), ''),
             'supplier', nullif(btrim(filtered.supplier_name), ''), 'category', filtered.category, 'account', filtered.account_name,
             'method', filtered.method, 'total', filtered.total_amount, 'owes', nullif(filtered.owes, 0),
             -- Lo normal no se dice: está contabilizado y pagado.
             'state', case when filtered.is_void then 'void' when filtered.posting_status = 'draft' then 'draft' end,
             'purchase', case when filtered.purchases > 0 then jsonb_strip_nulls(jsonb_build_object(
               'number', nullif(btrim(filtered.purchase_number), ''), 'supplier', nullif(btrim(filtered.purchase_supplier), ''),
               'kind', filtered.purchase_kind, 'more', nullif(filtered.purchases - 1, 0))) end
           )) order by filtered.created_at desc, filtered.id) as items
      from filtered
     group by filtered.line, filtered.day, filtered.month
  ), ranked as (
    select lines.*,
           row_number() over (order by lines.day desc, lines.at desc, lines.line) as position,
           lines.month is distinct from lag(lines.month) over (order by lines.day desc, lines.at desc, lines.line) as opens,
           lines.month is distinct from lead(lines.month) over (order by lines.day desc, lines.at desc, lines.line) as closes
      from lines
  ), size as (
    select count(*) as n, least(v_page, greatest(1, (count(*) + v_size - 1) / v_size)) as page from lines
  ), figures as (
    select filtered.month, count(*) as n, coalesce(sum(filtered.total_amount) filter (where not filtered.is_void), 0) as total,
           coalesce(sum(filtered.total_amount) filter (where not filtered.is_void
             and filtered.day <= filtered.month + (v_today - v_month)), 0) as by_now
      from filtered
     group by filtered.month
  )
  select jsonb_build_object(
      'tenant_id', v_shop, 'page', size.page, 'total', size.n, 'books', v_books, 'today', v_today,
      'all', (select count(*) from said),
      'count', (select count(*) from filtered),
      'sum', case when v_books then (select coalesce(sum(figures.total), 0) from figures) end,
      'owed', (select jsonb_build_object('count', count(*), 'total', coalesce(sum(said.owes), 0)) from said where said.owes > 0),
      'months', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('month', figures.month, 'count', figures.n,
          'total', case when v_books then figures.total end,
          'by_now', case when v_books and figures.month = (v_month - interval '1 month')::date then figures.by_now end))
          order by figures.month desc) from figures), '[]'::jsonb),
      'categories', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', coalesce(kind.category_id::text, 'none'),
          'name', kind.category, 'count', kind.n, 'total', case when v_books then kind.total end)) order by kind.total desc, kind.category)
          from (select matched.category_id, matched.category, count(*) as n,
                       coalesce(sum(matched.total_amount) filter (where matched.posting_status <> 'void'), 0) as total
                  from matched group by matched.category_id, matched.category) kind), '[]'::jsonb),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('tenant_id', v_shop, 'key', ranked.line, 'day', ranked.day,
          'opens', ranked.opens, 'closes', ranked.closes, 'total', ranked.total, 'items', ranked.items) order by ranked.position)
          from ranked where ranked.position > (size.page - 1) * v_size and ranked.position <= size.page * v_size), '[]'::jsonb))
    into v_answer
    from size;
  return v_answer;
end;
$expenses$;

revoke all on function public.expenses_page_v1(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.expenses_page_v1(jsonb) to authenticated;
comment on function public.expenses_page_v1(jsonb) is
  'Una página de la lista de gastos, con los permisos de quien pregunta. p_query: page, page_size, patterns (RowSearch), category (id o none), from, to, owed. Cada fila es un gasto, o los sueldos de un día con cada uno adentro; months trae el total de cada mes y, en el anterior, cuánto iba a esta altura. Los totales, sólo para quien lleva la contabilidad.';

commit;
