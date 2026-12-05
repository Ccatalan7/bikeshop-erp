-- Read-back de 20261205080000_claude_web_search_for_the_assistant.
select 1 / (case when exists (
    select 1 from pg_constraint con
     where con.conrelid = 'public.assistant_tool_receipts'::regclass
       and con.conname = 'assistant_tool_receipts_external_usage_check'
       and pg_get_constraintdef(con.oid) like '%web_search_request%')
then 1 else 0 end) as la_tabla_acepta_la_busqueda_de_claude;

select 1 / (case when pg_get_functiondef(
    'assistant_runtime.assistant_record_tool_receipt_usage_v1(uuid,uuid,text,uuid,uuid,bigint,integer,integer,text,text,text,text,text,text,text,text,integer,integer,boolean,boolean,text,text,text,text,bigint,bigint,text,integer,bigint,timestamptz,timestamptz)'::regprocedure
  ) like '%web_search_request%'
then 1 else 0 end) as el_comando_del_recibo_la_anota;

select 1 / (case when pg_get_functiondef(
    'private.ai_claude_spend(uuid,timestamptz)'::regprocedure
  ) like '%assistant_tool_receipts%'
then 1 else 0 end) as el_medidor_suma_las_busquedas;

select 1 / (case when not has_function_privilege('authenticated',
    'assistant_runtime.assistant_record_tool_receipt_usage_v1(uuid,uuid,text,uuid,uuid,bigint,integer,integer,text,text,text,text,text,text,text,text,integer,integer,boolean,boolean,text,text,text,text,bigint,bigint,text,integer,bigint,timestamptz,timestamptz)',
    'execute')
then 1 else 0 end) as el_comando_interno_sigue_cerrado;
