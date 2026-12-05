-- Read-back de 20261205090000_sales_tool_brings_both_figures.
select 1 / (case when pg_get_functiondef(
    'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)'::regprocedure
  ) like all (array['%otherBasisTotalAmount%', '%collected_totals%', '%issued_totals%'])
then 1 else 0 end) as la_consulta_trae_las_dos_cifras;

select 1 / (case when has_function_privilege('authenticated',
    'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)', 'execute')
  and not has_function_privilege('anon',
    'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)', 'execute')
  and not has_function_privilege('service_role',
    'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)', 'execute')
then 1 else 0 end) as la_llama_solo_una_persona_con_sesion;
