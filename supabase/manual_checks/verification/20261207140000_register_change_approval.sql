-- Read-back de 20261207140000 (B3.2): el comando del ERP anota un cambio
-- cuando ya hay un sí vigente, y conserva sus permisos.
select 1/(case
  when position('then ''change''' in pg_get_functiondef(
         'public.register_mechanic_job_approval_v1(uuid,text,text,text)'::regprocedure)) > 0
   and position('mechanic_job_approval_open_gate_internal' in pg_get_functiondef(
         'public.register_mechanic_job_approval_v1(uuid,text,text,text)'::regprocedure)) > 0
   and has_function_privilege('authenticated',
         'public.register_mechanic_job_approval_v1(uuid,text,text,text)', 'EXECUTE')
   and not has_function_privilege('anon',
         'public.register_mechanic_job_approval_v1(uuid,text,text,text)', 'EXECUTE')
  then 1 else 0 end) as el_erp_anota_el_si_a_un_cambio;
