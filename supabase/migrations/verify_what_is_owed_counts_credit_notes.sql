-- Lo que falta cobrar por un trabajo es el saldo de su factura (20261229233000).
select 1/(case when not exists (
  select from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('conversation_jobs_v1', 'home_queues_internal', 'mechanic_job_step_facts_internal', 'workshop_active_jobs_internal_v1')
   and p.prosrc like '%coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0)%') then 1 else 0 end) as nadie_resta_solo;
select 1/(case when pg_get_functiondef('public.home_queues_internal(uuid,timestamptz)'::regprocedure) like '%invoice.balance%'
  and pg_get_functiondef('public.mechanic_job_step_facts_internal(uuid,uuid[])'::regprocedure) like '%invoice.balance%'
  and pg_get_functiondef('public.conversation_jobs_v1(uuid)'::regprocedure) like '%invoice.credited_amount%'
  and pg_get_functiondef('public.workshop_active_jobs_internal_v1(uuid)'::regprocedure) like '%invoice.credited_amount%' then 1 else 0 end) as las_cuatro_miran_la_nota;
-- El saldo guardado es el que dan los montos, en todos los talleres.
select 1/(case when not exists (select from public.sales_invoices i
  where abs(coalesce(i.balance, 0) - greatest(greatest(coalesce(i.total, 0) - coalesce(i.credited_amount, 0), 0) - greatest(coalesce(i.paid_amount, 0) - coalesce(i.refunded_amount, 0), 0), 0)) > 0.5)
  then 1 else 0 end) as el_saldo_esta_al_dia;
-- Los permisos no cambiaron.
select 1/(case when has_function_privilege('authenticated', 'public.conversation_jobs_v1(uuid)', 'execute')
  and not has_function_privilege('anon', 'public.conversation_jobs_v1(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.home_queues_internal(uuid,timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'public.mechanic_job_step_facts_internal(uuid,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.workshop_active_jobs_internal_v1(uuid)', 'execute') then 1 else 0 end) as mismos_permisos;
