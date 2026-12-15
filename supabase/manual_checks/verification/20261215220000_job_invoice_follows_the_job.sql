-- Verificación de 20261215220000_job_invoice_follows_the_job: cada consulta
-- divide por cero si falta algo.

-- Las puertas y la anulación por dentro: del dueño y cerradas a quien llama.
select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.void_sales_invoice_internal(uuid, uuid, uuid, text, text, uuid, text)'::regprocedure,
     'public.mechanic_job_invoice_recover_internal(uuid, uuid)'::regprocedure,
     'public.mechanic_job_invoice_follow_status_internal(uuid, uuid, text, text, text, text, boolean, boolean, text)'::regprocedure)
     and p.prosecdef
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('service_role', p.oid, 'execute')
) = 3 then 1 else 0 end as puertas_cerradas;

-- La anulación tiene un solo dueño: el comando de Ventas pide el permiso y la
-- llama, y sigue abierto a la app.
select 1 / case when exists (
  select 1 from pg_proc
   where oid = 'public.void_sales_invoice(uuid, text, text)'::regprocedure
     and prosrc like '%No tienes permiso para descartar facturas.%'
     and prosrc like '%public.void_sales_invoice_internal(%'
     and prosrc not like '%inventory_accounting_operations%'
) and has_function_privilege('authenticated',
    'public.void_sales_invoice(uuid, text, text)', 'execute')
  and not has_function_privilege('anon',
    'public.void_sales_invoice(uuid, text, text)', 'execute')
then 1 else 0 end as anulacion_un_duenio;

-- El cambio de estado llama la puerta después del cambio y recupera antes.
select 1 / case when exists (
  select 1 from pg_proc
   where oid = 'public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)'::regprocedure
     and position('mechanic_job_invoice_recover_internal(' in prosrc)
         between 1 and position('v_response := public.transition_mechanic_job_status(' in prosrc)
     and position('mechanic_job_invoice_follow_status_internal(' in prosrc)
         > position('v_response := public.transition_mechanic_job_status(' in prosrc)
) and has_function_privilege('authenticated',
    'public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)', 'execute')
  and not has_function_privilege('anon',
    'public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)', 'execute')
then 1 else 0 end as el_comando_la_llama;

-- La aprobación tardía también alcanza a un trabajo entregado.
select 1 / case when (
  select prosrc from pg_proc
   where oid = 'public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text)'::regprocedure
) like '%(''FINALIZADO'', ''ENTREGADO'')%'
then 1 else 0 end as aprobacion_con_el_trabajo_entregado;
