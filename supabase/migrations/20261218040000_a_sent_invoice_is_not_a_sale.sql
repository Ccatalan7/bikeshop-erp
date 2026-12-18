-- Una factura «enviada» no es una venta: no tiene asiento ni movió stock.
--
-- Inspección nocturna del 2026-12-18, área «Ventas y facturas». La regla única
-- de venta (20261217220000) daba por venta todo lo que no fuera borrador ni
-- anulada, y así contaba la factura «enviada» (`sent`, `issued` y sus nombres
-- en castellano). `handle_sales_invoice_change` dice otra cosa desde siempre:
-- esos estados están en su lista `v_non_posted`, junto al borrador. Una factura
-- enviada es un documento que se le mostró al cliente antes de confirmarlo: no
-- se asienta, no descuenta stock y no entra en la cuenta 1130.
--
-- En producción había cinco, tres con monto (febrero, abril y junio de 2026).
-- Las lecturas que usan la regla (el asistente, el resultado del mes, la
-- demanda de productos, lo por cobrar) las sumaban como venta y como deuda; el
-- libro no. Con este cambio la regla lee lo mismo que el disparador.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.sales_invoice_state_internal(
  p_status text, p_voided_at timestamptz)
returns text
language sql
immutable
parallel safe
as $$
  -- Va sin `set` para incrustarse en la consulta que la llama. Los nombres son
  -- los de sales_invoices_status_check, en los dos idiomas. «draft» es todo lo
  -- que no está asentado: la misma lista `v_non_posted` de
  -- handle_sales_invoice_change, sin las anuladas.
  select case
    when p_voided_at is not null then 'cancelled'
    when lower(btrim(coalesce(p_status, ''))) in ('cancelled', 'canceled',
      'cancelado', 'cancelada', 'anulado', 'anulada', 'void', 'voided') then 'cancelled'
    when lower(btrim(coalesce(p_status, ''))) in ('', 'draft', 'borrador',
      'sent', 'enviado', 'enviada', 'issued', 'emitido', 'emitida') then 'draft'
    when lower(btrim(coalesce(p_status, ''))) in ('paid', 'pagado', 'pagada') then 'paid'
    else 'open'
  end
$$;
revoke all on function public.sales_invoice_state_internal(text, timestamptz)
  from public, anon, authenticated, service_role;
comment on function public.sales_invoice_state_internal(text, timestamptz) is
  'Única lectura del estado de una factura de venta: draft (sin asentar: borrador o enviada), open, paid o cancelled. Nadie más compara nombres de estado para contar ventas.';
comment on function public.sales_invoice_is_sale_internal(text, timestamptz) is
  'Si una factura cuenta como venta: está asentada (confirmada, vencida o pagada) y no anulada. Un borrador o una enviada no.';

commit;
