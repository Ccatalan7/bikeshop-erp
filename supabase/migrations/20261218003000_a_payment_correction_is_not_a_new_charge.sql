-- Corregir un pago no es cobrarlo otra vez (2026-12-18).
--
-- Antes de registrar un pago la base revisa que el trabajo esté igual que su
-- venta, para no cobrar algo viejo. La misma revisión corría al corregir un
-- pago ya hecho, y una venta antigua cuyo trabajo cambió después se quedaba
-- para siempre con el medio de pago equivocado.

CREATE OR REPLACE FUNCTION public.guard_workshop_payment_snapshot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET lock_timeout TO '750ms'
AS $function$
begin
  if tg_table_name = 'sales_invoices' then
    if current_setting('app.payment_tax_command', true) = 'true' then
      perform public.assert_workshop_payment_snapshot_current(new.id);
    end if;
    return new;
  end if;

  if tg_op = 'DELETE' then return old; end if;
  -- Corregir un pago que ya está no le cobra nada a nadie: que el trabajo haya
  -- cambiado después no impide decir que fue transferencia y no efectivo. Subir
  -- el monto sí es cobrar, y sigue pidiendo el trabajo al día.
  if tg_op = 'UPDATE'
     and current_setting('app.sales_payment_correction_command', true) = 'true'
     and old.deleted_at is null
     and new.invoice_id is not distinct from old.invoice_id
     and new.amount <= old.amount then
    return new;
  end if;
  if new.deleted_at is null then
    perform public.assert_workshop_payment_snapshot_current(new.invoice_id);
  end if;
  return new;
end;
$function$
;
