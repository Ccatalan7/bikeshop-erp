-- Verificación de 20261215070000_job_invoice_at_finish: cada consulta divide
-- por cero si falta algo.

-- Las tres columnas del registro del cambio.
select 1 / case when count(*) = 3 then 1 else 0 end as columnas
  from information_schema.columns
 where table_schema = 'public'
   and table_name = 'mechanic_job_status_transitions'
   and column_name in ('accounting_gate_result', 'accounting_gate_error', 'accounting_gate_invoice_id');

-- La función de la factura al terminar: del dueño y sin permiso para la app.
select 1 / case when exists (
  select 1 from pg_proc
   where oid = 'public.mechanic_job_invoice_at_finish_internal(uuid, uuid, text)'::regprocedure
     and prosecdef
) and not has_function_privilege(
  'authenticated', 'public.mechanic_job_invoice_at_finish_internal(uuid, uuid, text)', 'execute'
) then 1 else 0 end as factura_al_terminar;

-- El comando de estado y el registro del sí la llaman, y la app los sigue llamando.
select 1 / case when (
  select prosrc from pg_proc
   where oid = 'public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)'::regprocedure
) like '%mechanic_job_invoice_at_finish_internal%'
  and has_function_privilege('authenticated',
    'public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)', 'execute')
then 1 else 0 end as comando_de_estado;

select 1 / case when (
  select prosrc from pg_proc
   where oid = 'public.register_mechanic_job_approval_v1(uuid, text, text, text)'::regprocedure
) like '%mechanic_job_invoice_at_finish_internal%'
  and has_function_privilege('authenticated',
    'public.register_mechanic_job_approval_v1(uuid, text, text, text)', 'execute')
then 1 else 0 end as si_con_el_trabajo_terminado;

-- Una factura `sent` es un borrador para la puerta.
select 1 / case when (
  select prosrc from pg_proc
   where oid = 'public.mechanic_job_accounting_gate_action(uuid, uuid, text)'::regprocedure
) like '%(''draft'', ''sent'', ''enviado'') then ''borrador''%'
then 1 else 0 end as sent_es_borrador;
