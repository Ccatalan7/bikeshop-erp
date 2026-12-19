-- «Por cobrar» en Facturas incluye las enviadas con saldo. Todavía no
-- están confirmadas ni asentadas. Se muestran aparte sin alterar la deuda
-- que v3 calcula con pagos, notas de crédito y devoluciones.
--
-- Prueba: supabase/tests/receivables_show_their_scope.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219058000_receivables_show_their_scope.sql

begin;
set local lock_timeout = '5s';

create or replace function public.assistant_analyze_cash_and_receivables_v4(
  p_horizon text, p_limit integer
)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_result jsonb;
  v_summary jsonb;
  v_tenant_id uuid;
  v_sent_count bigint;
  v_sent_balance numeric;
  v_list_count bigint;
  v_list_balance numeric;
begin
  if p_horizon is null or p_limit is null then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;

  -- v3 exige ai.read.accounting, resuelve el taller desde el JWT y valida
  -- el horizonte y el límite. El taller viene sólo de esa misma lectura.
  v_result := public.assistant_analyze_cash_and_receivables_v3(p_horizon, p_limit);
  v_tenant_id := (v_result ->> 'authorityTenantId')::uuid;
  if v_tenant_id is null then
    raise exception 'AI tool is not available' using errcode = '42501';
  end if;
  v_summary := v_result #> '{items,0}';

  -- Puede haber enviadas aunque no haya deuda asentada. Si falló la fuente,
  -- los cuatro valores quedan en null, igual que los importes de v3.
  if v_summary ->> 'receivablesSourceStatus' in ('success', 'verifiedEmpty') then
    -- Invoice.fromJson y la tarjeta de Facturas sin filtros usan el saldo
    -- guardado. Puede diferir del reconstruido por v3. El horizonte clasifica
    -- vencimientos y el límite sólo recorta el detalle de deuda asentada.
    with invoices as (
      select i.status, i.balance,
        public.sales_invoice_is_sale_internal(i.status, i.voided_at) as posted
      from public.sales_invoices i
      where i.tenant_id = v_tenant_id and i.voided_at is null and i.balance > 0
    )
    select count(*) filter (where not posted),
      coalesce(sum(balance) filter (where not posted), 0),
      count(*), coalesce(sum(balance), 0)
    into v_sent_count, v_sent_balance, v_list_count, v_list_balance
    from invoices
    where posted or public.sales_invoice_status_canonical(status) = 'sent';
  end if;

  return jsonb_set(v_result, '{items,0}', v_summary || jsonb_build_object(
    'sentInvoiceCount', v_sent_count, 'sentBalance', v_sent_balance,
    'invoiceListCount', v_list_count, 'invoiceListBalance', v_list_balance
  ), false);
end;
$$;

revoke all on function public.assistant_analyze_cash_and_receivables_v4(text, integer)
  from public, anon, authenticated, service_role;
grant execute on function public.assistant_analyze_cash_and_receivables_v4(text, integer)
  to authenticated;
comment on function public.assistant_analyze_cash_and_receivables_v4(text, integer) is
  'Caja y deuda de ventas asentadas. El resumen distingue el saldo de enviadas sin confirmar y el total de «Por cobrar» de Facturas, que ya las incluye.';

-- Corrige únicamente el texto que puso 20261219056000. Conserva cualquier
-- descripción propia de la instalación.
do $description$
begin
  if obj_description('public.sales_invoices'::regclass, 'pg_class') =
    'Las ventas: del taller, del mesón, de la caja y de la web (source). Cuentan en confirmed, sent o paid; draft no es una venta y cancelled está anulada. Lo que falta cobrar es total - paid_amount.'
  then
    comment on table public.sales_invoices is
      'Facturas del taller, del mesón, de la caja y de la web (source). Cuentan como ventas las confirmadas, vencidas y pagadas (confirmed, overdue y paid) sin anular (voided_at vacío). «Por cobrar» en Facturas suma los saldos positivos (balance) de esas ventas y de las enviadas sin confirmar (sent, aún sin asiento). Quedan fuera draft y cancelled.';
  end if;
end;
$description$;

commit;
