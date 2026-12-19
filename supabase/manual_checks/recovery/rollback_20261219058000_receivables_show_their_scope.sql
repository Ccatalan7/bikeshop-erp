-- Vuelta atrás de 20261219058000_receivables_show_their_scope.sql.
-- Antes, volver a la versión del gateway que llama a v3.
begin;
set local lock_timeout = '5s';

drop function if exists public.assistant_analyze_cash_and_receivables_v4(text, integer);

do $description$
begin
  if obj_description('public.sales_invoices'::regclass, 'pg_class') =
    'Facturas del taller, del mesón, de la caja y de la web (source). Cuentan como ventas las confirmadas, vencidas y pagadas (confirmed, overdue y paid) sin anular (voided_at vacío). «Por cobrar» en Facturas suma los saldos positivos (balance) de esas ventas y de las enviadas sin confirmar (sent, aún sin asiento). Quedan fuera draft y cancelled.'
  then
    comment on table public.sales_invoices is
      'Las ventas: del taller, del mesón, de la caja y de la web (source). Cuentan en confirmed, sent o paid; draft no es una venta y cancelled está anulada. Lo que falta cobrar es total - paid_amount.';
  end if;
end;
$description$;

commit;
