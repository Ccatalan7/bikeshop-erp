-- Cuadres de la plata: cada fila es un descuadre entre el libro y los
-- documentos. Cero filas = libro sano. Sólo lee.
--
-- Nació de la revisión a mano del 2026-12-06, que encontró dos asientos de
-- facturas de prueba borradas y tres pagos a proveedor mal anotados
-- (20261206150000, 20261206153000). Regla del dueño: una revisión manual se
-- vuelve chequeo. Lo corre la revisión periódica
-- (docs/development/AGENT_ROOT_FIX_PLAN.md §5) con `just db-accounting`.
--
-- Cada join exige el mismo tenant_id en las dos tablas; la salida muestra
-- sólo el comienzo del id del taller y números de documento.
with
sale_posted as (
  select si.* from public.sales_invoices si
  where lower(si.status) in ('confirmed','confirmado','confirmada','paid',
    'pagado','pagada','overdue','vencido','vencida')
),
sale_je as (
  select e.tenant_id, e.source_document_id as invoice_id,
         sum(l.debit_amount - l.credit_amount)
           filter (where l.account_code = '1130') as ar
  from public.journal_entries e
  join public.journal_lines l on l.entry_id = e.id and l.tenant_id = e.tenant_id
  where e.source_document_type = 'sales_invoice' and lower(e.status) = 'posted'
  group by 1, 2
),
sale_pay as (
  select p.tenant_id, p.invoice_id, sum(p.amount) as paid, count(*) as n
  from public.sales_payments p where p.deleted_at is null group by 1, 2
),
-- Lo abonado por un trabajo sin terminar (20261215230000): el dinero está en
-- «Anticipos de Clientes» (2140) mientras su factura siga sin confirmar, y sale
-- de ahí al confirmarla.
deposit_owed as (
  select p.tenant_id, sum(p.amount) as amount
  from public.sales_payments p
  join public.sales_invoices si on si.tenant_id = p.tenant_id and si.id = p.invoice_id
  where p.deleted_at is null
    and not exists (select 1 from sale_posted posted
      where posted.tenant_id = si.tenant_id and posted.id = si.id)
  group by 1
),
deposit_booked as (
  select l.tenant_id, sum(l.credit_amount - l.debit_amount) as amount
  from public.journal_lines l
  join public.journal_entries e on e.id = l.entry_id and e.tenant_id = l.tenant_id
  where l.account_code = '2140' and lower(e.status) = 'posted'
  group by 1
),
reversed as (
  select r.tenant_id, r.reversal_of_id as id
  from public.journal_entries r where r.reversal_of_id is not null
),
purchase_pay_je as (
  select pi.tenant_id, pi.id as invoice_id,
         sum(l.debit_amount - l.credit_amount) as ap_paid
  from public.purchase_invoices pi
  join public.journal_entries e
    on e.tenant_id = pi.tenant_id
   and e.source_module = 'purchase_payments'
   and lower(e.status) = 'posted'
   and (
     e.source_reference in (pi.invoice_number, pi.supplier_invoice_number, pi.id::text)
     or e.source_document_id in (select p.id from public.purchase_payments p
       where p.tenant_id = pi.tenant_id and p.invoice_id = pi.id)
     or e.source_reference in (select p.id::text from public.purchase_payments p
       where p.tenant_id = pi.tenant_id and p.invoice_id = pi.id)
     or e.reversal_of_id in (select o.id from public.journal_entries o
       where o.tenant_id = pi.tenant_id and o.source_module = 'purchase_payments'
         and o.source_reference in (pi.invoice_number, pi.supplier_invoice_number))
   )
  join public.journal_lines l
    on l.entry_id = e.id and l.tenant_id = e.tenant_id and l.account_code = '2101'
  group by 1, 2
),
-- La bodega (tarjeta de costo promedio) contra la cuenta 1105, documento por
-- documento (20261214130000). Lo que es sólo costo lo lleva solo el cierre de
-- la madrugada; aquí queda lo que no pudo explicar, si de verdad las separa.
inventory_gap as (
  select tenant.tenant_id, gaps.document_type, gaps.document_id, gaps.gap,
         sum(gaps.gap) over (partition by tenant.tenant_id) as apart
  from (select distinct tenant_id from public.inventory_cost_settlements) tenant
  cross join lateral private.inventory_account_gaps_v1(tenant.tenant_id) gaps
  where not gaps.settles_alone
),
finding(check_name, tenant_id, document) as (
  select 'asiento descuadrado', e.tenant_id, e.entry_number
  from public.journal_entries e
  join public.journal_lines l on l.entry_id = e.id and l.tenant_id = e.tenant_id
  group by e.tenant_id, e.id, e.entry_number, e.total_debit
  having abs(sum(l.debit_amount) - sum(l.credit_amount)) > 0.5
      or abs(sum(l.debit_amount) - e.total_debit) > 0.5
  union all
  select 'venta contabilizada sin asiento', si.tenant_id, si.invoice_number
  from sale_posted si
  left join sale_je j on j.tenant_id = si.tenant_id and j.invoice_id = si.id
  where j.invoice_id is null and si.total > 0.5
  union all
  select 'cuentas por cobrar del asiento distinta del total', si.tenant_id, si.invoice_number
  from sale_posted si
  join sale_je j on j.tenant_id = si.tenant_id and j.invoice_id = si.id
  where abs(coalesce(j.ar, 0) - si.total) > 0.5
  union all
  select 'asiento de documento sin documento', e.tenant_id, e.entry_number
  from public.journal_entries e
  where lower(e.status) = 'posted'
    and e.source_document_id is null
    and e.reversal_of_id is null
    and e.source_module in ('sales_invoices', 'purchase_invoices', 'expenses')
    and not exists (select 1 from reversed r where r.tenant_id = e.tenant_id and r.id = e.id)
    and not exists (select 1 from public.sales_invoices d where d.tenant_id = e.tenant_id
      and e.source_module = 'sales_invoices'
      and regexp_replace(d.invoice_number, '^FV-0*', '') = regexp_replace(e.source_reference, '^FV-0*', ''))
    and not exists (select 1 from public.purchase_invoices d where d.tenant_id = e.tenant_id
      and e.source_module = 'purchase_invoices'
      and e.source_reference in (d.invoice_number, d.supplier_invoice_number, d.id::text))
    and not exists (select 1 from public.expenses d where d.tenant_id = e.tenant_id
      and e.source_module = 'expenses'
      and e.source_reference in (d.expense_number, d.id::text))
  union all
  select 'venta: pagado distinto de sus pagos', si.tenant_id, si.invoice_number
  from public.sales_invoices si
  left join sale_pay p on p.tenant_id = si.tenant_id and p.invoice_id = si.id
  where abs(coalesce(si.paid_amount, 0) - coalesce(p.paid, 0)) > 0.5
  union all
  select 'anticipos de clientes (2140) distintos de lo abonado sin terminar',
         coalesce(booked.tenant_id, owed.tenant_id),
         'libro ' || coalesce(booked.amount, 0)::bigint || ', abonos ' || coalesce(owed.amount, 0)::bigint
  from deposit_booked booked
  full join deposit_owed owed on owed.tenant_id = booked.tenant_id
  where abs(coalesce(booked.amount, 0) - coalesce(owed.amount, 0)) > 0.5
  union all
  select 'venta cobrada de más', si.tenant_id, si.invoice_number
  from public.sales_invoices si
  where si.paid_amount - si.total - coalesce(si.refunded_amount, 0) > 0.5
    and coalesce(si.credited_amount, 0) < 0.5
  union all
  select 'venta «pagada» sin pagos', si.tenant_id, si.invoice_number
  from public.sales_invoices si
  where lower(si.status) in ('paid', 'pagado', 'pagada') and si.total > 0.5
    and not exists (select 1 from sale_pay p where p.tenant_id = si.tenant_id and p.invoice_id = si.id)
  union all
  select 'pago de venta sin asiento', p.tenant_id, p.id::text
  from public.sales_payments p
  where p.deleted_at is null
    and not exists (select 1 from public.journal_entries e where e.tenant_id = p.tenant_id
      and e.source_document_type = 'sales_payment' and e.source_document_id = p.id)
  union all
  select 'compra contabilizada sin asiento', pi.tenant_id, pi.invoice_number
  from public.purchase_invoices pi
  where lower(pi.status) in ('received', 'recibido', 'recibida', 'paid', 'pagado',
    'pagada', 'confirmed', 'confirmado', 'confirmada')
    and pi.total > 0.5
    and not exists (select 1 from public.journal_entries e where e.tenant_id = pi.tenant_id
      and e.source_document_type = 'purchase_invoice' and e.source_document_id = pi.id)
  union all
  select 'compra: asientos de pago distintos de lo pagado', pi.tenant_id, pi.invoice_number
  from public.purchase_invoices pi
  left join purchase_pay_je j on j.tenant_id = pi.tenant_id and j.invoice_id = pi.id
  where abs(coalesce(j.ap_paid, 0) - pi.paid_amount) > 0.5
  union all
  select 'gasto contabilizado sin asiento', x.tenant_id, x.expense_number
  from public.expenses x
  where x.posting_status = 'posted' and x.total_amount > 0.5
    and not exists (select 1 from public.journal_entries e where e.tenant_id = x.tenant_id
      and e.source_module = 'expenses'
      and (e.source_document_id = x.id or e.source_reference in (x.id::text, x.expense_number)))
  union all
  -- Un gasto que se dejó en otro monto después de contabilizado, con el
  -- asiento de antes todavía en el libro (GTO-00063, 2026-12-17).
  select 'asiento del gasto distinto de su total', x.tenant_id, x.expense_number
  from public.expenses x
  join (
    select e.tenant_id, e.source_document_id as expense_id, sum(l.debit_amount) as booked
    from public.journal_entries e
    join public.journal_lines l on l.entry_id = e.id and l.tenant_id = e.tenant_id
    where e.source_module = 'expenses' and lower(e.status) = 'posted'
      and e.reversal_of_id is null
      and not exists (select 1 from reversed r where r.tenant_id = e.tenant_id and r.id = e.id)
    group by 1, 2
  ) accrual on accrual.tenant_id = x.tenant_id and accrual.expense_id = x.id
  where abs(accrual.booked - x.total_amount) > 0.5
  union all
  -- El pago tiene su propio asiento; si el del gasto también sale de una
  -- cuenta de dinero, salió dos veces (20261218001000).
  select 'gasto descontado dos veces de la cuenta', x.tenant_id, x.expense_number
  from public.expenses x
  where exists (select 1 from public.expense_payments p
      where p.tenant_id = x.tenant_id and p.expense_id = x.id)
    and exists (select 1 from public.journal_entries e
      join public.journal_lines l on l.entry_id = e.id and l.tenant_id = e.tenant_id and l.credit_amount > 0
      join public.accounts a on a.id = l.account_id and a.tenant_id = l.tenant_id and a.type = 'asset'
      where e.tenant_id = x.tenant_id and e.source_module = 'expenses'
        and lower(e.status) = 'posted' and e.source_reference = x.expense_number)
  union all
  select 'Inventarios (1105) separada de la bodega', gap.tenant_id,
         coalesce(sale.invoice_number, purchase.invoice_number, adjustment.reference,
                  gap.document_type || ' ' || left(gap.document_id::text, 8))
           || ' ' || replace(to_char(gap.gap, 'FMSG999,999,990'), ',', '.')
  from inventory_gap gap
  left join public.sales_invoices sale on gap.document_type = 'sales_invoice'
    and sale.tenant_id = gap.tenant_id and sale.id = gap.document_id
  left join public.purchase_invoices purchase on gap.document_type = 'purchase_invoice'
    and purchase.tenant_id = gap.tenant_id and purchase.id = gap.document_id
  left join public.stock_adjustments adjustment on gap.document_type = 'stock_adjustment'
    and adjustment.tenant_id = gap.tenant_id and adjustment.id = gap.document_id
  where abs(gap.apart) >= 5 and abs(gap.gap) >= 5
)
select check_name as descuadre, left(tenant_id::text, 8) as taller, count(*) as casos,
       string_agg(document, ', ' order by document) filter (where document is not null) as documentos
from finding
group by check_name, tenant_id
order by casos desc, descuadre;
