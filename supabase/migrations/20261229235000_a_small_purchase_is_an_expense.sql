-- Dónde queda lo que se compra (R-238).
--
-- El asistente lee estas descripciones antes de consultar. Decían que los gastos son arriendo,
-- cuentas y fletes, así que al buscar «el pago de una cadena» miró sólo las compras a proveedores y
-- dijo que no había ninguno: estaba anotado como gasto, igual que casi todo lo que se compra en un
-- taller o una ferretería del barrio.

comment on table public.expenses is
  'Los gastos: arriendo, cuentas, sueldos, fletes y también las compras chicas de repuestos e insumos en talleres y ferreterías del barrio, que no llevan factura de compra ni entran al stock. Lo comprado está en notes («x1 cadena 10v») y el número de la boleta o factura en document_number. Quien pregunta por una compra o por el pago de una factura puede hablar de éstos o de purchase_invoices: se miran los dos. Cuentan con posting_status posted; total_amount lleva el impuesto.';
comment on table public.expense_payments is
  'Lo pagado de cada gasto. Una fila con reversal_of_id deshace otra. Al buscar un pago por su monto se miran éstos y los de purchase_payments.';
comment on table public.purchase_payments is
  'Lo pagado por compras a proveedores (purchase_invoices). Valen las filas con deleted_at vacío. El pago de una compra chica está en expense_payments: al buscar uno por su monto se miran los dos.';
comment on table public.purchase_invoices is
  'Las compras a proveedores que entran al stock. Son compras hechas las que están en received, paid o confirmed; draft es un pedido en preparación y cancelled no cuenta. date es la fecha del documento, subtotal es neto y total lleva IVA. Una compra chica de repuestos puede estar en expenses.';
