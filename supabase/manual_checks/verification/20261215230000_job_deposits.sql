-- Verificación de 20261215230000_job_deposits: cada consulta divide por cero si
-- falta algo.

-- Parte apagado en todos los talleres.
select 1 / case when not exists (
  select 1 from public.tenants tenant
   where public.job_deposits_mode(tenant.id) <> 'off'
) then 1 else 0 end as parte_apagado;

-- Lo de adentro: del dueño y cerrado a quien llama.
select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.job_deposits_mode(uuid)'::regprocedure,
     'public.sales_payment_is_job_deposit_internal(uuid, uuid)'::regprocedure,
     'public.sales_invoice_has_only_deposits_internal(uuid, uuid)'::regprocedure,
     'public.apply_sales_deposits_internal(uuid, uuid)'::regprocedure,
     'public.sales_payments_to_deposits_internal(uuid, uuid)'::regprocedure)
     and p.prosecdef
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
) = 5 then 1 else 0 end as puertas_cerradas;

-- La app lee el interruptor; sólo quien edita el taller lo mueve.
select 1 / case when has_function_privilege('authenticated',
      'public.job_deposits_mode_v1()', 'execute')
  and not has_function_privilege('anon', 'public.job_deposits_mode_v1()', 'execute')
  and has_function_privilege('authenticated',
      'public.job_deposits_set_mode_v1(text)', 'execute')
  and not has_function_privilege('anon', 'public.job_deposits_set_mode_v1(text)', 'execute')
  and exists (select 1 from pg_proc
     where oid = 'public.job_deposits_set_mode_v1(text)'::regprocedure
       and prosrc like '%can_edit_tenant_settings%')
then 1 else 0 end as interruptor;

-- Cada función que cambió lleva su parte, y conserva quién la llama.
select 1 / case when (
  select count(*) from (values
    ('public.mechanic_job_invoice_lock_internal(uuid, uuid)', 'job_deposits_mode('),
    ('public.create_sales_payment_journal_entry(public.sales_payments)', 'Anticipos de Clientes'),
    ('public.delete_sales_payment_journal_entry(uuid)', 'sales_payment_applications'),
    ('public.recalculate_sales_invoice_settlement(uuid)', 'v_waits_for_job'),
    ('public.register_sales_payment_with_invoice_tax(uuid, uuid, text, numeric, timestamptz, text, text, text)',
      'sales_payment_is_job_deposit_internal('),
    ('public.correct_sales_payment(uuid, timestamptz, text, uuid, numeric, timestamptz, text, text, text)', '''2140'''),
    ('public.handle_sales_invoice_change()', 'apply_sales_deposits_internal('),
    ('public.handle_mechanic_job_change()', 'el borrador es lo que dice'),
    ('public.mechanic_job_invoice_follow_status_internal(uuid, uuid, text, text, text, text, boolean, boolean, text)',
      'abono_reabierto'),
    ('public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)',
      'sales_invoice_has_only_deposits_internal(')
  ) as expected(signature, piece)
  join pg_proc p on p.oid = expected.signature::regprocedure
  where position(expected.piece in p.prosrc) > 0
) = 10 then 1 else 0 end as funciones_puestas;

select 1 / case when has_function_privilege('authenticated',
      'public.register_sales_payment_with_invoice_tax(uuid, uuid, text, numeric, timestamptz, text, text, text)', 'execute')
  and has_function_privilege('authenticated',
      'public.correct_sales_payment(uuid, timestamptz, text, uuid, numeric, timestamptz, text, text, text)', 'execute')
  and not has_function_privilege('anon',
      'public.register_sales_payment_with_invoice_tax(uuid, uuid, text, numeric, timestamptz, text, text, text)', 'execute')
then 1 else 0 end as la_app_sigue_cobrando;

-- Apagado no mueve nada: sin anticipos en el libro ni pagos en un borrador.
select 1 / case when not exists (
    select 1 from public.journal_entries entry
     where entry.source_module = 'sales_payment_applications')
  and not exists (
    select 1 from public.sales_payments payment
      join public.sales_invoices invoice
        on invoice.id = payment.invoice_id and invoice.tenant_id = payment.tenant_id
     where payment.deleted_at is null
       and public.sales_invoice_is_unposted(invoice.status))
then 1 else 0 end as nada_se_movio;
