-- Los avisos escriben «$44.000», no «$44,000» (R-110).
--
-- `to_char(…, 'G')` pone el separador del idioma de la base, que es inglés de Estados Unidos: todos los avisos de un pago, un gasto
-- o un pedido web llegaban al teléfono con coma. Quedan con el punto puesto a mano, sin depender del idioma. También las unidades
-- que muestra una mención con «#».
--
-- No toca ningún monto guardado ni los avisos que ya salieron.
--
-- Prueba: supabase/tests/{expense_notifications,online_order_paid_alert,sales_payment_voided_notifications}.sql.
-- Vuelta atrás: la misma edición al revés, con 'FM999G999G999G990' y sin el replace.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.create_expense_erp_notification()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$trim(to_char(NEW.total_amount, 'FM999G999G999G990'))$old$,
    $new$replace(to_char(round(NEW.total_amount), 'FM999,999,999,990'), ',', '.')$new$)));

select pg_temp.patch_function('public.create_online_order_erp_notification()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$trim(to_char(NEW.total, 'FM999G999G999G990'))$old$,
    $new$replace(to_char(round(NEW.total), 'FM999,999,999,990'), ',', '.')$new$)));

select pg_temp.patch_function('public.create_online_order_paid_erp_notification()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$trim(to_char(new.total, 'FM999G999G999G990'))$old$,
    $new$replace(to_char(round(new.total), 'FM999,999,999,990'), ',', '.')$new$)));

select pg_temp.patch_function('public.create_sales_payment_erp_notification()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$trim(to_char(v_payment.amount, 'FM999G999G999G990'))$old$,
    $new$replace(to_char(round(v_payment.amount), 'FM999,999,999,990'), ',', '.')$new$),
  jsonb_build_array(
    $old$trim(to_char(NEW.amount, 'FM999G999G999G990'))$old$,
    $new$replace(to_char(round(NEW.amount), 'FM999,999,999,990'), ',', '.')$new$)));

select pg_temp.patch_function('public.assistant_reference_rows_internal_v1(uuid,jsonb,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$trim(to_char(product.stock_quantity, 'FM999G999'))$old$,
    $new$replace(to_char(product.stock_quantity, 'FM999,999'), ',', '.')$new$)));

commit;
