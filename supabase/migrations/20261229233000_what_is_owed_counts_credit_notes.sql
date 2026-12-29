-- Lo que falta cobrar por un trabajo es el saldo de su factura (R-236).
--
-- Cuatro lecturas lo sacaban solas, total menos pagado, sin mirar las notas de crédito ni lo
-- devuelto: las colas del Inicio, el paso siguiente, los trabajos de un chat y los trabajos en
-- curso que lee el asistente. Ninguna cifra cambia hoy, porque ninguna factura de un trabajo
-- tiene nota; con la primera habrían cobrado de más.
--
-- Aparte, un trabajo cancelado y sin factura traía como saldo su total: no debe nada.

do $patch$
declare
  v_function regprocedure;
  v_def text;
  pair text[];
  edits text[] := array[
    ['public.home_queues_internal(uuid,timestamptz)',
     'greatest(coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0), 0)',
     'greatest(coalesce(invoice.balance, 0), 0)'],
    ['public.mechanic_job_step_facts_internal(uuid,uuid[])',
     'greatest(coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0), 0)
      when coalesce(job.is_paid, false) then 0',
     'greatest(coalesce(invoice.balance, 0), 0)
      when coalesce(job.is_paid, false) then 0
      when coalesce(upper(btrim(status.code)), upper(btrim(job.status))) = ''CANCELADO'' then 0'],
    ['public.conversation_jobs_v1(uuid)',
     'coalesce(invoice.total, job.total_cost, 0) as total',
     'case when invoice.total is not null
           then greatest(invoice.total - coalesce(invoice.credited_amount, 0), 0)
           else coalesce(job.total_cost, 0) end as total'],
    ['public.conversation_jobs_v1(uuid)',
     '        invoice.paid_amount,
',
     '        case when invoice.paid_amount is not null
          then greatest(invoice.paid_amount - coalesce(invoice.refunded_amount, 0), 0) end,
'],
    ['public.workshop_active_jobs_internal_v1(uuid)',
     'coalesce(invoice.total, 0) as invoice_total,',
     'greatest(coalesce(invoice.total, 0) - coalesce(invoice.credited_amount, 0), 0) as invoice_total,
      coalesce(invoice.total > 0 and invoice.credited_amount >= invoice.total, false) as invoice_undone,'],
    ['public.workshop_active_jobs_internal_v1(uuid)',
     'coalesce(invoice.paid_amount, 0) as invoice_paid,',
     'greatest(coalesce(invoice.paid_amount, 0) - coalesce(invoice.refunded_amount, 0), 0) as invoice_paid,'],
    ['public.workshop_active_jobs_internal_v1(uuid)',
     'when job.invoice_status in (''paid'', ''pagado'', ''pagada'') then true',
     'when job.invoice_status in (''paid'', ''pagado'', ''pagada'') or job.invoice_undone then true']];
begin
  foreach pair slice 1 in array edits loop
    v_function := pair[1]::regprocedure;
    v_def := pg_get_functiondef(v_function);
    if cardinality(string_to_array(v_def, pair[2])) <> 2 then
      raise exception 'Revisar %: cambió «%»', v_function, left(pair[2], 60);
    end if;
    execute replace(v_def, pair[2], pair[3]);
  end loop;
end
$patch$;
