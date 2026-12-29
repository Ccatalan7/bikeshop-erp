-- El pago de una venta rápida dice si lleva IVA (R-289, 2026-12-29).
-- `create_atomic_sales_checkout` guardaba cada pago con «sin IVA» escrito a mano,
-- aunque la venta sí lo llevara: 77 de 80 cobros con tarjeta en tres meses. El libro
-- está bien, porque el IVA lo anota la factura; lo que quedaba mal era la ficha del
-- pago, y con ella cualquier corrección que partiera de ahí.
--
-- Lo ya guardado no se toca: cambiarlo volvería a anotar asientos que están bien.
begin;

do $patch$
declare
  v_function constant regprocedure := 'public.create_atomic_sales_checkout(text, text, uuid, text, text, text, text, jsonb, jsonb, timestamp with time zone)'::regprocedure;
  v_old text := pg_get_functiondef(v_function);
  v_anchor constant text := 'v_payment.reference,''no_tax'',v_payment.amount,0)';
begin
  if v_old like '%v_payment.reference,p_tax_treatment,v_payment.amount,0)%' then return; end if;
  if cardinality(string_to_array(v_old, v_anchor)) <> 2 then
    raise exception 'Revisar create_atomic_sales_checkout: el pago no se guarda como se esperaba';
  end if;
  -- El neto y el IVA los calcula `validate_sales_payment_integrity`, como en
  -- cualquier otro pago.
  execute replace(v_old, v_anchor, 'v_payment.reference,p_tax_treatment,v_payment.amount,0)');
end
$patch$;

commit;
