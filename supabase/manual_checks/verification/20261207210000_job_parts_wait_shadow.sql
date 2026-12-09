-- Read-back de 20261207210000 (B6.4 en sombra): el registro de esperas, sus
-- siete disparadores, el interruptor en sombra y la lectura de B3.4 con las
-- reglas de un solo dueño.
select 1/(case
  when exists (select 1 from pg_class
                where oid = 'public.mechanic_job_parts_waits'::regclass and relrowsecurity)
   and (select count(*) from pg_trigger
         where not tgisinternal and tgenabled = 'O'
           and tgname in ('zz_mechanic_job_items_parts_wait_insert', 'zz_mechanic_job_items_parts_wait_update',
                          'zz_mechanic_job_items_parts_wait_delete', 'zz_mechanic_job_approvals_parts_wait',
                          'zz_mechanic_job_status_transitions_parts_wait', 'zz_mechanic_jobs_parts_wait',
                          'zz_products_parts_wait')) = 7
  then 1 else 0 end) as la_sombra_esta_puesta;

select 1/(case
  when public.job_parts_wait_mode('5443b130-cc28-45af-a420-cd500b288890') = 'shadow'
  then 1 else 0 end) as parte_en_sombra;

select 1/(case
  when position('mechanic_job_holds_parts' in pg_get_functiondef('public.mechanic_job_line_stock_v1(uuid)'::regprocedure)) > 0
   and position('product_counts_job_stock' in pg_get_functiondef('public.mechanic_job_line_stock_v1(uuid)'::regprocedure)) > 0
   and not (select prosecdef from pg_proc where oid = 'public.mechanic_job_line_stock_v1(uuid)'::regprocedure)
  then 1 else 0 end) as la_lectura_de_b34_usa_las_reglas;

select 1/(case
  when not has_table_privilege('anon', 'public.mechanic_job_parts_waits', 'select')
   and not has_table_privilege('authenticated', 'public.mechanic_job_parts_waits', 'insert')
   and not has_table_privilege('authenticated', 'public.mechanic_job_parts_waits', 'update')
   and not has_table_privilege('authenticated', 'public.mechanic_job_parts_waits', 'delete')
   and not has_function_privilege('authenticated', 'public.mechanic_job_parts_wait_evaluate_internal(uuid, uuid, text)', 'execute')
   and not has_function_privilege('anon', 'public.job_parts_wait_set_mode_v1(text)', 'execute')
  then 1 else 0 end) as nadie_de_afuera_escribe;
