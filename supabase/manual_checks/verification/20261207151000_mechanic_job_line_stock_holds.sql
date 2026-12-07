-- Read-back de 20261207151000 (B3.4, sólo apartan los trabajos que siguen
-- adelante): la lectura trae job_holds, lee como quien llama y sólo con
-- sesión.
select 1/(case
  when (select prosecdef from pg_proc
         where oid = 'public.mechanic_job_line_stock_v1(uuid)'::regprocedure) = false
   and has_function_privilege('authenticated', 'public.mechanic_job_line_stock_v1(uuid)', 'EXECUTE')
   and not has_function_privilege('anon', 'public.mechanic_job_line_stock_v1(uuid)', 'EXECUTE')
  then 1 else 0 end) as el_stock_de_cada_linea_se_lee_por_taller;

select 1/(case
  when pg_get_function_result('public.mechanic_job_line_stock_v1(uuid)'::regprocedure)
       like '%job_holds boolean%'
  then 1 else 0 end) as dice_si_el_trabajo_aparta;

-- Sin sesión no devuelve nada.
select 1/(case
  when (select count(*) from public.mechanic_job_line_stock_v1(
          (select id from public.mechanic_jobs order by created_at desc limit 1))) = 0
  then 1 else 0 end) as sin_sesion_no_se_lee;
