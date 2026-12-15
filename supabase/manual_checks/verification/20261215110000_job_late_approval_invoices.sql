-- Verificación de 20261215110000_job_late_approval_invoices: cada consulta
-- divide por cero si falta algo.

-- La puerta de la aprobación tardía: del dueño y cerrada a quien llama.
select 1 / case when exists (
  select 1 from pg_proc
   where oid = 'public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text)'::regprocedure
     and prosecdef
) and not has_function_privilege('authenticated',
    'public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text)', 'execute')
  and not has_function_privilege('service_role',
    'public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text)', 'execute')
  and not has_function_privilege('anon',
    'public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text)', 'execute')
then 1 else 0 end as puerta_cerrada;

-- Los tres caminos de la aprobación la llaman, y cada uno conserva sus permisos.
select 1 / case when (
  select count(*) from pg_proc
   where oid in (
     'public.register_mechanic_job_approval_v1(uuid, text, text, text)'::regprocedure,
     'public.apply_whatsapp_job_action(uuid, text, text, jsonb, text, bigint)'::regprocedure,
     'public.respond_to_action_request(uuid, text, text, jsonb)'::regprocedure)
     and prosrc like '%mechanic_job_invoice_late_approval_internal%'
) = 3
  and has_function_privilege('authenticated',
    'public.register_mechanic_job_approval_v1(uuid, text, text, text)', 'execute')
  and has_function_privilege('service_role',
    'public.apply_whatsapp_job_action(uuid, text, text, jsonb, text, bigint)', 'execute')
  and not has_function_privilege('authenticated',
    'public.apply_whatsapp_job_action(uuid, text, text, jsonb, text, bigint)', 'execute')
  and has_function_privilege('authenticated',
    'public.respond_to_action_request(uuid, text, text, jsonb)', 'execute')
then 1 else 0 end as tres_caminos;

-- La factura al terminar se contabiliza por dentro, sin pedir permiso de
-- contabilidad a quien termina.
select 1 / case when (
  select prosrc from pg_proc
   where oid = 'public.mechanic_job_invoice_at_finish_internal(uuid, uuid, text)'::regprocedure
) like '%ensure_sales_invoice_journal_entry_internal(v_invoice_id)%'
then 1 else 0 end as contabiliza_por_dentro;

-- La respuesta automática distingue un trabajo ya terminado.
select 1 / case when (
  select prosrc from pg_proc
   where oid = 'public.whatsapp_card_reply_internal(uuid, uuid, uuid, text, uuid, text, text)'::regprocedure
) like '%v_finished%'
then 1 else 0 end as respuesta_cierta;
