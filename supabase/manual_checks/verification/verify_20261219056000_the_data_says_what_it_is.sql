-- Verifica 20261219056000_the_data_says_what_it_is.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».
select 1 / (count(*) = 2 and bool_and(p.prosecdef and p.provolatile = 's'
            and has_function_privilege('authenticated', p.oid, 'execute')
            and not has_function_privilege('anon', p.oid, 'execute')
            and obj_description(p.oid, 'pg_proc') is not null))::integer as la_tabla_y_los_de_prueba
  from pg_proc p where p.oid in ('public.workshop_board_v1()'::regprocedure, 'public.workshop_test_jobs_v1()'::regprocedure);

select 1 / (count(*) = 2)::integer as el_asistente_las_encuentra
  from assistant_runtime.data_calculations_internal_v1() where name in ('workshop_board_v1', 'workshop_test_jobs_v1');

select 1 / (bool_and(obj_description(to_regclass('public.' || t), 'pg_class') is not null))::integer as las_principales_dicen_que_son
  from unnest(array['mechanic_jobs', 'mechanic_job_items', 'products', 'purchase_invoices', 'purchase_invoice_lines',
    'sales_invoices', 'sales_payments', 'expenses', 'stock_movements', 'customers', 'journal_lines']) t;
