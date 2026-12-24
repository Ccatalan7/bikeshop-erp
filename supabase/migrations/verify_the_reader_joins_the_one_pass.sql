-- Lectura de 20261223610000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when 'product_sheets' = any(public.work_workers_internal())
  and pg_get_functiondef('public.work_run_internal(text)'::regprocedure) like '%dispatch_product_sheet_reads%'
  and pg_get_functiondef('public.work_next_due_internal(text,timestamptz)'::regprocedure) like '%product_sheets_next_due_internal%' then 1 else 0 end) as es_un_trabajador_de_la_pasada;
select 1 / (case when exists (select from pg_trigger where tgrelid = 'public.product_sheet_reads'::regclass and tgname = 'work_wake_product_sheets' and tgenabled <> 'D') then 1 else 0 end) as lo_despierta_su_fila;
select 1 / (case when not exists (select from cron.job where jobname = 'vinabike_product_sheet_reads') then 1 else 0 end) as sin_reloj_propio;
