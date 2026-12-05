-- Read-back de 20261205093000_sales_tool_v1_retired.
select 1 / (case when to_regprocedure(
    'public.assistant_analyze_sales_period_v1(text,text,text,text,text,text)'
  ) is null
  and to_regprocedure(
    'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)'
  ) is not null
then 1 else 0 end) as queda_solo_la_v2;
