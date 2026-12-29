-- Comprobación de 20261230090000: se divide por cero si no se cumple.
select 1 / (exists (select 1 from pg_trigger t
  where t.tgrelid = 'public.expenses'::regclass and t.tgname = 'trg_expenses_set_created_by' and t.tgenabled = 'O'))::integer as it_is_written;
