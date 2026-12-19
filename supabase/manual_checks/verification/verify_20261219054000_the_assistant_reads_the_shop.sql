-- Verifica 20261219054000_the_assistant_reads_the_shop.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La consulta corre como la persona y no como el dueño de la función; la sesión es obligatoria.
select 1 / (not p.prosecdef and p.provolatile = 'v'
            and p.proconfig::text like '%statement_timeout=8000ms%'
            and has_function_privilege('authenticated', p.oid, 'execute')
            and not has_function_privilege('anon', p.oid, 'execute'))::integer as corre_como_la_persona
  from pg_proc p where p.oid = 'assistant_runtime.assistant_query_data_v2(text,text,text)'::regprocedure;

select 1 / (bool_and(p.prosecdef and has_function_privilege('authenticated', p.oid, 'execute')
            and not has_function_privilege('anon', p.oid, 'execute')))::integer as abrir_y_mirar
  from pg_proc p
 where p.oid in ('assistant_runtime.assistant_open_data_query_v2(text,text,text)'::regprocedure,
                 'public.assistant_explore_data_v1(text[],text[])'::regprocedure);

select 1 / (bool_and(not has_function_privilege(r, f, 'execute')))::integer as lo_interno_no_se_llama
  from unnest(array['anon', 'authenticated']) r
 cross join unnest(array[
   'assistant_runtime.data_table_internal_v1(text)',
   'assistant_runtime.data_calculations_internal_v1()',
   'assistant_runtime.require_data_reads_internal_v1()']) f;

-- Se ofrecen las tablas del negocio y ninguna de las que no.
select 1 / (count(*) filter (where relation is not null) = 4 and bool_and(offered = (relation is not null)))::integer
       as lo_que_se_ofrece
  from (values
    ('purchase_invoice_lines', true), ('mechanic_jobs', true), ('products', true), ('sales_invoices', true),
    ('messages', false), ('mail_messages', false), ('assistant_runs', false), ('supplier_credentials', false),
    ('google_oauth_connections', false), ('user_fcm_tokens', false)) asked(name, offered)
  left join lateral assistant_runtime.data_table_internal_v1(asked.name) shown on true;

select 1 / (count(*) = 0)::integer as ninguna_columna_de_claves
  from pg_class c
 cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
 cross join lateral unnest(offered.columns) shown
 where c.relnamespace = 'public'::regnamespace
   and shown ~* '(password|secret|token|credential|api_key|private_key|authorization_code)';

-- De lo que calcula el ERP, está lo que le falta a cada trabajo.
select 1 / (count(*) filter (where name = 'mechanic_job_next_steps_v1') = 1 and count(*) > 100)::integer
       as los_calculos
  from assistant_runtime.data_calculations_internal_v1();

select 1 / (count(*) = 2 and bool_and(c.risk = 'read' and c.policy_decision = 'allowed'))::integer as los_recibos
  from unnest(array['explore_data', 'query_data']) tool(name)
 cross join lateral assistant_runtime.assistant_tool_receipt_contract_internal_v1(tool.name) c;

-- La firma y la capacidad quedaron puestas, una vez cada una.
select 1 / ((length(def) - length(replace(def, '''assistant_query_data_v2''', ''))) = length('''assistant_query_data_v2'''))::integer
       as la_firma
  from pg_get_functiondef('assistant_runtime.assistant_verify_attestation_internal_v1(text,text,text,text)'::regprocedure) def;
select 1 / (def like '%"ai.read.data"%' and def like '%assistant_data_reads%')::integer as la_capacidad
  from pg_get_functiondef('public.assistant_current_authority_internal_v1()'::regprocedure) def;

select 1 / (c.relrowsecurity and not has_table_privilege('authenticated', c.oid, 'select'))::integer as el_registro
  from pg_class c where c.oid = 'assistant_runtime.data_queries'::regclass;
