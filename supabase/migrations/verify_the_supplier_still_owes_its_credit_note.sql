-- Lectura después de aplicar 20261229050000_the_supplier_still_owes_its_credit_note.sql.
select 1/(case when pg_get_functiondef('public.supplier_dues_rows_internal(uuid,uuid)'::regprocedure) like '%lacks_document%'
  and not has_function_privilege('authenticated', 'public.supplier_dues_rows_internal(uuid,uuid)', 'execute') then 1 else 0 end) as dice_si_falta;
-- Sólo se pide la que de verdad falta: la que tiene su IVA esperando en la 2125.
select 1/(case when not exists (
    select 1 from jsonb_array_elements(public.supplier_dues_rows_internal('5443b130-cc28-45af-a420-cd500b288890', null)) d
      join public.purchase_credit_notes n on n.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and n.credit_note_number = d ->> 'note'
     where d ? 'lacks_document' and not exists (select 1 from public.journal_lines l where l.entry_id = n.journal_entry_id and l.account_code = '2125' and l.credit_amount > 0))
  then 1 else 0 end) as no_se_pide_de_mas;
