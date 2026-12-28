-- Lo que debe un proveedor dice en palabras si falta su nota de crédito.
--
-- `lacks_document` va sólo cuando falta. A la pregunta «¿falta la nota de crédito?», el
-- asistente leía que no estaba y contestaba que faltaba, también con una factura que ya venía
-- por lo que corresponde (2026-12-28).
set lock_timeout = '5s';

do $patch$
declare
  source text := pg_get_functiondef('public.supplier_dues_rows_internal(uuid,uuid)'::regprocedure);
  was text := '''note'', note.credit_note_number, ''official'', note.supplier_credit_note_number,';
begin
  if source like '%''formal_note''%' then return; end if;
  if cardinality(string_to_array(source, was)) <> 2 then raise exception 'Revisar supplier_dues_rows_internal'; end if;
  execute replace(source, was, was || '
           ''formal_note'', case when d.kind <> ''money'' or d.state <> ''open'' then null
               when note.supplier_credit_note_number is not null then ''Llegó la del proveedor''
               when d.reason = ''overpaid'' and note.id is null then ''No hace falta: se le pagó más que su factura''
               when note.id is null then null
               when exists (select 1 from public.journal_lines l where l.entry_id = note.journal_entry_id and l.account_code = ''2125'' and l.credit_amount > 0)
                 then ''Falta la del proveedor: sólo él la puede emitir''
               else ''No hace falta: su factura ya viene por lo que corresponde'' end,');
end
$patch$;
