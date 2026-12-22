-- 20261223040000: «gastos recientes» del asistente decía el día anterior.
--
-- Un gasto que sólo guarda el día queda a medianoche UTC. La herramienta lo pasaba
-- a la hora de Chile, y ahí todavía es el día de antes: 174 de 347 gastos, 7 de los
-- 26 de diciembre de 2026. Preguntar por los gastos de hoy tampoco traía los que
-- alguien fechó hoy.
--
-- Usa `accounting_day_internal`, la misma regla de los asientos (R-143) y de los
-- registros citados (20261223030000). El resto es el texto de producción del
-- 2026-12-22, sin otro cambio. Recuperación: volver esas tres llamadas a
-- `tenant_business_date`.

begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.assistant_list_recent_expenses_v1(p_query text, p_days integer, p_posting_status text, p_payment_status text, p_approval_status text, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record;
  v_query text;
  v_business_date date;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.accounting'
  ) authority;
  if octet_length(coalesce(p_query, '')) > 240
     or p_days is null or p_days not between 1 and 365
     or p_posting_status is null
     or p_posting_status not in ('any', 'draft', 'posted', 'void')
     or p_payment_status is null
     or p_payment_status not in (
       'any', 'pending', 'scheduled', 'partial', 'paid', 'void'
     )
     or p_approval_status is null
     or p_approval_status not in ('any', 'pending', 'approved', 'rejected')
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := nullif(public.assistant_normalize_query_internal_v1(p_query), '');
  v_business_date := public.tenant_business_date(v_authority.tenant_id);

  with matched as materialized (
    select expense.id entity_id, expense.expense_number,
      category.name category, expense.issue_date, expense.due_date,
      expense.posting_status, expense.payment_status,
      expense.approval_status, expense.currency, expense.total_amount,
      expense.amount_paid, expense.balance, expense.updated_at
    from public.expenses expense
    left join public.expense_categories category
      on category.id = expense.category_id
     and category.tenant_id = expense.tenant_id
    where expense.tenant_id = v_authority.tenant_id
      and public.accounting_day_internal(
        v_authority.tenant_id, expense.issue_date
      ) between v_business_date - (p_days - 1) and v_business_date
      and (p_posting_status = 'any'
        or lower(expense.posting_status) = p_posting_status)
      and (p_payment_status = 'any'
        or lower(expense.payment_status) = p_payment_status)
      and (p_approval_status = 'any'
        or lower(expense.approval_status) = p_approval_status)
      and (v_query is null or not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          concat_ws(' ', expense.expense_number, expense.document_type,
            expense.document_number, category.name, expense.supplier_name)
        )) = 0
      ))
    order by expense.issue_date desc, expense.updated_at desc,
      expense.expense_number, expense.id
    limit p_limit + 1
  ), numbered as (
    select matched.entity_id, matched.expense_number, matched.category,
      matched.issue_date, matched.due_date, matched.posting_status,
      matched.payment_status, matched.approval_status, matched.currency,
      matched.total_amount, matched.amount_paid, matched.balance,
      matched.updated_at,
      row_number() over (order by issue_date desc, updated_at desc,
        expense_number, entity_id) ordinal
    from matched
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'entityId', entity_id,
      'expenseNumber', public.assistant_truncate_utf8_internal_v1(
        expense_number, 100),
      'category', nullif(public.assistant_truncate_utf8_internal_v1(
        coalesce(category, ''), 160), ''),
      'issueDate', public.accounting_day_internal(
        v_authority.tenant_id, issue_date),
      'dueDate', case when due_date is null then null else
        public.accounting_day_internal(v_authority.tenant_id, due_date) end,
      'postingStatus', posting_status,
      'paymentStatus', payment_status,
      'approvalStatus', approval_status,
      'currency', public.assistant_truncate_utf8_internal_v1(currency, 12),
      'totalAmount', total_amount,
      'amountPaid', amount_paid,
      'balance', balance
    ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb),
    count(*)
  into v_items, v_total
  from numbered;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > p_limit
  );
end;
$function$;

commit;
