-- Lectura después de aplicar 20261229070000_a_due_says_if_a_credit_note_is_missing.sql.
select 1/(case when pg_get_functiondef('public.supplier_dues_rows_internal(uuid,uuid)'::regprocedure) like '%''formal_note''%'
  and not has_function_privilege('authenticated', 'public.supplier_dues_rows_internal(uuid,uuid)', 'execute') then 1 else 0 end) as lo_dice;
-- La que falta y la que no hace falta no se contradicen.
select 1/(case when not exists (
    select 1 from jsonb_array_elements(public.supplier_dues_rows_internal('5443b130-cc28-45af-a420-cd500b288890', null)) d
     where (d ? 'lacks_document') <> (coalesce(d ->> 'formal_note', '') like 'Falta%'))
  then 1 else 0 end) as no_se_contradicen;
