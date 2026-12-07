-- Read-back de 20261207150000 (B3.4): la lectura del stock por línea existe,
-- lee como quien llama y sólo con sesión.
select 1/(case
  when (select prosecdef from pg_proc
         where oid = 'public.mechanic_job_line_stock_v1(uuid)'::regprocedure) = false
   and has_function_privilege('authenticated', 'public.mechanic_job_line_stock_v1(uuid)', 'EXECUTE')
   and not has_function_privilege('anon', 'public.mechanic_job_line_stock_v1(uuid)', 'EXECUTE')
  then 1 else 0 end) as el_stock_de_cada_linea_se_lee_por_taller;

-- Sin sesión no devuelve nada.
select 1/(case
  when (select count(*) from public.mechanic_job_line_stock_v1(
          (select id from public.mechanic_jobs order by created_at desc limit 1))) = 0
  then 1 else 0 end) as sin_sesion_no_se_lee;
