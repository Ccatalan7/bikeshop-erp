-- Read-back de 20261207220000 (B6.4): el disparador que lleva lo no aceptado
-- a la memoria de la bici está puesto, y la memoria del trabajo no lo borra.
select 1/(case
  when exists (select 1 from pg_trigger
                where tgrelid = 'public.mechanic_job_declined_items'::regclass
                  and tgname = 'zz_mechanic_job_declined_items_bike_memory'
                  and tgenabled = 'O')
   and not has_function_privilege('authenticated', 'public.mechanic_job_declined_items_bike_memory()', 'execute')
  then 1 else 0 end) as lo_no_aceptado_llega_a_la_bici;

select 1/(case
  when position('job_declined_item' in pg_get_functiondef(
         'public.apply_job_bike_memory_v1(uuid, jsonb, boolean)'::regprocedure)) = 0
  then 1 else 0 end) as la_memoria_del_trabajo_no_lo_borra;
