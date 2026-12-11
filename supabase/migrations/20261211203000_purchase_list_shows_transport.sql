-- Facturas de compra dice qué transporte tiene asignado cada factura
-- (2026-12-11).
--
-- El dueño: «crea una nueva columna que sea de transporte al lado derecho de
-- proveedor y que va a decir el transporte que le fue asignado… hay otras
-- muchas que también no lo tienen. Por eso quiero implementar esto para saber
-- por qué o cuántas están sin transporte asignado, porque eso está siendo un
-- problema ahora».
--
-- El transporte de una compra es el gasto de flete enlazado a su factura
-- (`expense_links` con `link_kind` delivery o freight: Starken, Blue Express,
-- Correos de Chile, Pullman Cargo…), el mismo que ya lee el costo puesto en
-- bodega (`purchase_invoice_freight_components_v1`). Un gasto anulado o
-- rechazado no cuenta. Si el flete viene cobrado dentro de la misma factura
-- (una línea `freight`), lo dice `freight_in_invoice`. El 2026-12-11 tenían
-- transporte 11 de 94 facturas no borrador.
--
-- La lista se lee de `purchase_invoice_list_read_model_v2`: se le agregan las
-- dos columnas al final, sin cambiar las demás. Y enlazar o soltar un gasto
-- avisa por el tema de la tienda (`broadcast_table_changes`), como las
-- recepciones, para que la lista se relea sola.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

create or replace view public.purchase_invoice_list_read_model_v2
with (security_invoker = true) as
select legacy.id,
       legacy.tenant_id,
       legacy.invoice_number,
       legacy.supplier_id,
       legacy.supplier_name,
       legacy.supplier_rut,
       legacy.date,
       legacy.due_date,
       legacy.status,
       legacy.subtotal,
       legacy.tax,
       legacy.total,
       legacy.net_amount,
       legacy.paid_amount,
       legacy.balance,
       legacy.supplier_refunded_amount,
       legacy.credited_amount,
       legacy.supplier_credit_balance,
       legacy.prepayment_model,
       legacy.sent_date,
       legacy.confirmed_date,
       legacy.received_date,
       legacy.paid_date,
       legacy.items,
       legacy.created_at,
       legacy.updated_at,
       legacy.receipt_state,
       legacy.receipt_expected_quantity,
       legacy.receipt_accepted_quantity,
       legacy.receipt_reported_difference_quantity,
       legacy.receipt_resolved_difference_quantity,
       legacy.receipt_nonphysical_resolution_quantity,
       legacy.receipt_unresolved_difference_quantity,
       legacy.receipt_physical_remaining_quantity,
       legacy.receipt_remaining_quantity,
       legacy.receipt_count,
       legacy.receipt_latest_received_at,
       legacy.receipt_legacy_received,
       invoice.source_document_kind,
       kind.display_name as source_document_kind_label,
       kind.workflow_kind as source_document_workflow_kind,
       -- Quién lleva la compra: el proveedor de cada gasto de flete enlazado.
       coalesce((
         select array_agg(distinct carrier.name order by carrier.name)
           from (
             select coalesce(nullif(btrim(expense.supplier_name), ''), 'Transporte') as name
               from public.expense_links link
               join public.expenses expense
                 on expense.tenant_id = link.tenant_id
                and expense.id = link.expense_id
              where link.tenant_id = invoice.tenant_id
                and link.purchase_invoice_id = invoice.id
                and lower(btrim(link.link_kind)) in ('delivery', 'freight')
                and coalesce(expense.posting_status, 'draft') <> 'void'
                and coalesce(expense.approval_status, 'pending') <> 'rejected'
           ) carrier
       ), '{}'::text[]) as transport_carriers,
       -- El flete cobrado dentro de la misma factura.
       exists (
         select 1
           from public.purchase_invoice_lines line
          where line.tenant_id = invoice.tenant_id
            and line.purchase_invoice_id = invoice.id
            and line.line_nature = 'freight'
       ) as freight_in_invoice
  from public.purchase_invoice_list_read_model legacy
  join public.purchase_invoices invoice
    on invoice.tenant_id = legacy.tenant_id
   and invoice.id = legacy.id
  join public.purchase_source_document_kinds kind
    on kind.code = invoice.source_document_kind;

revoke all on public.purchase_invoice_list_read_model_v2
  from public, anon, authenticated, service_role;
grant select on public.purchase_invoice_list_read_model_v2
  to authenticated, service_role;

comment on column public.purchase_invoice_list_read_model_v2.transport_carriers is
  'Los transportes asignados a la factura: el proveedor de cada gasto de flete enlazado (expense_links delivery/freight, sin anulados ni rechazados). Vacío = sin transporte asignado (20261211203000).';
comment on column public.purchase_invoice_list_read_model_v2.freight_in_invoice is
  'La factura trae su flete cobrado en una línea freight (20261211203000).';

-- Enlazar o soltar un gasto de transporte avisa, para que la lista se relea.
drop trigger if exists table_changes_broadcast_insert on public.expense_links;
create trigger table_changes_broadcast_insert after insert on public.expense_links
  referencing new table as changed_rows for each statement
  execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.expense_links;
create trigger table_changes_broadcast_update after update on public.expense_links
  referencing new table as changed_rows for each statement
  execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_delete on public.expense_links;
create trigger table_changes_broadcast_delete after delete on public.expense_links
  referencing old table as changed_rows for each statement
  execute function public.broadcast_table_changes();

commit;
