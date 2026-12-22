-- Sólo lectura. Las dos lecturas existen, corren con los permisos de quien pregunta y sólo con sesión.
select 1 / (count(*) = 2)::integer as the_ledger_reads_exist
  from pg_proc p
 where p.oid in (to_regprocedure('public.account_ledger_v1(uuid,date,date,integer,integer)'),
                 to_regprocedure('public.search_text(public.journal_entries)'))
   and not p.prosecdef
   and has_function_privilege('authenticated', p.oid, 'execute')
   and not has_function_privilege('anon', p.oid, 'execute');
