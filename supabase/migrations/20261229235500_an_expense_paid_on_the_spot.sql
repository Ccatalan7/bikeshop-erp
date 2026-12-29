-- El pago de un gasto puede estar en el gasto mismo (R-238).
--
-- Uno de cada tres se anota ya pagado, y entonces no tiene fila en expense_payments. La descripción
-- decía que ahí está «lo pagado de cada gasto», así que quien buscaba un pago por su monto no veía
-- casi ninguna compra chica.

comment on table public.expenses is
  'Los gastos: arriendo, cuentas, sueldos, fletes y también las compras chicas de repuestos e insumos en talleres y ferreterías del barrio, que no llevan factura de compra ni entran al stock. Lo comprado está en notes («x1 cadena 10v») y el número de la boleta o factura en document_number. Quien pregunta por una compra puede hablar de éstos o de purchase_invoices: se miran los dos. El que se anotó ya pagado lleva su pago aquí (payment_status paid, amount_paid, paid_at) y no tiene fila en expense_payments. Cuentan con posting_status posted; total_amount lleva el impuesto.';
comment on table public.expense_payments is
  'Los pagos de los sueldos y de los gastos que se anotaron por pagar. No están todos: el gasto que se anotó ya pagado no tiene fila aquí, su pago está en expenses (amount_paid, paid_at). Una fila con reversal_of_id deshace otra.';
comment on table public.purchase_payments is
  'Lo pagado por compras a proveedores (purchase_invoices). Valen las filas con deleted_at vacío. Para saber si algo se pagó, por su monto o por lo que era, se mira también expenses: una compra chica se anota ahí, ya pagada.';
