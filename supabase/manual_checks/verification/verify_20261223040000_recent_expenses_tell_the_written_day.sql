-- 20261223040000: falla si «gastos recientes» del asistente vuelve a sacar el día de
-- un gasto pasándolo a la hora de Chile, o si cambió quién la puede usar.
select 1 / (count(*) = 1)::integer as afirma_el_dia_escrito
  from pg_proc
 where oid = 'public.assistant_list_recent_expenses_v1(text,integer,text,text,text,integer)'::regprocedure
   and prosecdef
   and prosrc !~ 'tenant_business_date\([^)]*(issue|due)_date'
   and (select count(*) from regexp_matches(prosrc, 'accounting_day_internal', 'g')) = 3;

select 1 / (
  has_function_privilege('authenticated',
    'public.assistant_list_recent_expenses_v1(text,integer,text,text,text,integer)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_list_recent_expenses_v1(text,integer,text,text,text,integer)', 'EXECUTE')
)::integer as afirma_quien_la_usa;
