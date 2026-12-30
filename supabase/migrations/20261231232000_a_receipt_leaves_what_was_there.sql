-- El comprobante no se queda con lo que otra persona ya había anotado.
--
-- Una transferencia que alguien anotó por el chat del proveedor recibe después su comprobante: queda como `linked`, y deshacerlo sólo lo suelta
-- (20261231026000). Contra una compra ya ingresada, además se usaba en ella, y en ese paso se perdía que ya estaba: quedaba como anotada por el
-- comprobante y su «Deshacer» anulaba la transferencia de la otra persona. Ahora ese paso lo recuerda, y deshacer devuelve sólo lo que hizo el
-- comprobante: la compra vuelve a deberse y la transferencia sigue anotada.
--
-- Prueba: supabase/tests/a_receipt_notes_the_payment.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231232000_a_receipt_leaves_what_was_there.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
begin
  if (length(v_source) - length(replace(v_source, p_old, ''))) / length(p_old) <> 1 then
    raise exception '% cambió desde que se escribió esta migración', p_function;
  end if;
  execute replace(v_source, p_old, p_new);
end;
$$;

select pg_temp.patch_function('public.transfer_receipt_note_v1(text, jsonb, jsonb)', $a$      v_said := public.supplier_transfer_use_v1(v_source, (v_detail->>'purchase')::uuid);
$a$, $b$      -- La que ya estaba sigue siendo de quien la anotó; este comprobante sólo la usa en la compra (20261231232000).
      if v_said ? 'already' then v_detail := v_detail || '{"used": true}'::jsonb; end if;
      v_said := public.supplier_transfer_use_v1(v_source, (v_detail->>'purchase')::uuid)
        || case when v_said ? 'already' then '{"already": true}'::jsonb else '{}'::jsonb end;
$b$);

select pg_temp.patch_function('public.transfer_receipt_undo_v1(uuid)', $a$  update public.transfer_receipts receipt set undone_at = clock_timestamp(), undone_by = v_actor
$a$, $b$  -- La transferencia es de otra persona y se queda; lo que hizo éste fue usarla en esa compra (20261231232000).
  if v_receipt.kind = 'linked' and v_receipt.detail ? 'used' and public.transfer_receipt_lives_internal(v_receipt)
     and exists (select 1 from public.supplier_advances advance
                   join public.purchase_payments payment on payment.id = public.supplier_advance_payment_internal(advance) and payment.tenant_id = v_tenant
                  where advance.id = v_receipt.source_id and advance.tenant_id = v_tenant and payment.invoice_id = (v_receipt.detail->>'purchase')::uuid) then
    perform public.supplier_transfer_use_v1(v_receipt.source_id, null);
  end if;
  update public.transfer_receipts receipt set undone_at = clock_timestamp(), undone_by = v_actor
$b$);

commit;
