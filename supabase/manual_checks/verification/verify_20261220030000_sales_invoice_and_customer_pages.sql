-- Sólo lectura. Definiciones, permisos y avisos de las seis tablas.
with unexpected as (
  select expected.signature from (values
      ('public.invoice_list_status_v1(text)','a276d0908bcb894070167d5a5e4fd2a5',false,'i','pg_catalog'),
      ('public.sales_invoice_page_v1(jsonb)','47f339e01000ba10d4f801a8aa556305',false,'s','pg_catalog, public'),
      ('public.customer_directory_typo_v1(text,text)','c9ab5cfe9dd51474acb3a26256802bf7',false,'i','pg_catalog'),
      ('public.customer_directory_score_v1(text,text[],integer[],text[])','bfa93ac30b162378d028722fc92a9f93',false,'i','pg_catalog, public'),
      ('public.customer_directory_fixture_v1(text,text,text,text,text,text,text,text,integer,text)','37e49c52c8c7455ef73184dd27f8f685',true,'i','pg_catalog, public'),
      ('public.customer_directory_page_v1(jsonb)','c20bbc048392a3718af2fc5d8ae63035',false,'s','pg_catalog, public')
    ) expected(signature, checksum, definer, volatility, path)
    left join pg_proc p on p.oid=to_regprocedure(expected.signature)
  where p.oid is null or md5(p.prosrc) <> expected.checksum or p.prosecdef <> expected.definer
     or p.provolatile::text <> expected.volatility
     or p.proconfig is distinct from array['search_path='||expected.path]
     or not has_function_privilege('authenticated',p.oid,'execute')
     or has_function_privilege('anon',p.oid,'execute')
     or has_function_privilege('service_role',p.oid,'execute')
), notices as (
  select t.* from pg_trigger t
   where t.tgrelid in ('public.bikes'::regclass,'public.customers'::regclass,
                       'public.mechanic_jobs'::regclass,'public.mechanic_job_bikes'::regclass,
                       'public.job_statuses'::regclass,'public.sales_invoices'::regclass)
     and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure
     and t.tgenabled = 'O' and t.tgnargs=case when t.tgrelid='public.mechanic_job_bikes'::regclass then 1 else 0 end and not t.tgisinternal
     and ((t.tgname = 'table_changes_broadcast_insert' and t.tgtype = 4 and t.tgnewtable='changed_rows')
       or (t.tgname = 'table_changes_broadcast_update' and t.tgtype = 16 and t.tgnewtable='changed_rows')
       or (t.tgname = 'table_changes_broadcast_delete' and t.tgtype = 8 and t.tgoldtable='changed_rows'))
)
select 1 / ((select count(*)=18 from notices) and not exists (select from unexpected))::integer
  as sales_invoice_and_customer_pages;
