-- El asiento manual se escribe entero en la base (20261218006000).
select 1 / case when has_function_privilege('authenticated',
    'public.post_manual_journal_v1(text, date, text, text, text, jsonb)', 'execute')
  and has_function_privilege('authenticated',
    'public.reverse_manual_journal_v1(text, uuid, text, date)', 'execute')
  and not has_function_privilege('anon',
    'public.post_manual_journal_v1(text, date, text, text, text, jsonb)', 'execute')
  and not has_function_privilege('authenticated',
    'public.manual_journal_content_internal(uuid)', 'execute')
  then 1 else 0 end as permisos;

select 1 / case when (
    select count(*) from pg_indexes
     where schemaname = 'public'
       and indexname in ('uq_journal_entries_manual_reference', 'uq_journal_entries_manual_reversal')) = 2
  then 1 else 0 end as no_se_duplica;
