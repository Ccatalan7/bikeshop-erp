-- Falta la nota de crédito del proveedor (dueño, 2026-12-28: «hay una vía formal igual para
-- notas de crédito, como el documento formal»).
--
-- La del SII la emite sólo el proveedor. Mientras no llega, la nota del ERP es interna y su
-- IVA espera en la cuenta 2125: con eso se sabe a quién hay que pedírsela. No se le pide a
-- quien ya facturó de menos, porque ahí lo que hay a favor es plata que se pagó de más.

set lock_timeout = '5s';

do $patch$
declare
  source text := pg_get_functiondef('public.supplier_dues_rows_internal(uuid,uuid)'::regprocedure);
  was text := '''note'', note.credit_note_number, ''official'', note.supplier_credit_note_number,';
begin
  if source like '%lacks_document%' then return; end if;
  if cardinality(string_to_array(source, was)) <> 2 then raise exception 'Revisar supplier_dues_rows_internal'; end if;
  execute replace(source, was, was || '
           ''lacks_document'', case when note.supplier_credit_note_number is null and exists (
               select 1 from public.journal_lines l where l.entry_id = note.journal_entry_id and l.account_code = ''2125'' and l.credit_amount > 0) then true end,');
end
$patch$;
