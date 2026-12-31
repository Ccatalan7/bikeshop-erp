-- Pagó en el local una bici que ya estaba lista: a los veinte minutos queda Entregada, si nadie la marcó.
--
-- En 200 días hubo 106 pagos así, con tarjeta o en efectivo. En 94 alguien la marcó dentro de las dos horas; en los
-- otros doce la tabla siguió diciendo «Terminado» hasta el otro día o más, y el comprobante con la garantía salió
-- tarde. En once la bici ya se había ido. En una no: pagó, y a los doce minutos escribió «ya voy» y pidió que se la
-- guardaran. Por eso se espera, y si el cliente escribió después de pagar, lo dice una persona.
--
-- Una transferencia no cuenta: se paga desde la casa (12 de 36 la retiraron otro día). Tampoco lo que se pagó antes
-- de estar lista, ni una garantía.
--
-- Es un tipo más de los que se hacen solos: interruptor `claude_act_paid_gone`, «Deshacer» mientras nadie la mueva,
-- y a la primera deshecha vuelve a proponer, porque ésta le manda el comprobante al cliente.
--
-- Contrato: docs/architecture/lo-que-claude-hace-solo.md. Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231820000_paid_at_the_counter_is_delivered.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

-- Las bicis listas que se pagaron en el local y nadie ha marcado, y desde cuándo se pueden dar por entregadas.
create function public.paid_gone_pending_internal(p_now timestamptz)
returns table (tenant_id uuid, job_id uuid, payment_id uuid, due_at timestamptz)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with paid as (
    -- El último pago de la factura: el que la dejó en cero.
    select distinct on (payment.invoice_id) payment.tenant_id, payment.invoice_id, payment.id, payment.created_at, method.code
      from public.sales_payments payment
      join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = payment.tenant_id
     where payment.deleted_at is null and payment.created_at > p_now - interval '2 days'
     order by payment.invoice_id, payment.created_at desc, payment.id
  )
  select job.tenant_id, job.id, paid.id, paid.created_at + interval '20 minutes'
    from paid
    join public.mechanic_jobs job on job.tenant_id = paid.tenant_id and job.invoice_id = paid.invoice_id and job.deleted_at is null
    join public.sales_invoices invoice on invoice.tenant_id = paid.tenant_id and invoice.id = paid.invoice_id
   where paid.code in ('cash', 'card', 'card_credit', 'card_debit')
     and upper(btrim(coalesce(job.status, ''))) = 'FINALIZADO'
     -- Ya estaba lista cuando pagó.
     and job.status_updated_at <= paid.created_at
     and job.workflow_kind not in ('warranty', 'sale')
     and not coalesce(job.is_warranty_job, false)
     and invoice.total - (select coalesce(sum(other.amount), 0) from public.sales_payments other
                           where other.tenant_id = paid.tenant_id and other.invoice_id = paid.invoice_id and other.deleted_at is null) < 1
     and public.claude_act_on_internal(job.tenant_id, 'paid_gone')
     and not public.claude_act_touched_internal(job.tenant_id, job.id, paid.created_at, false)
     -- Se mira una vez por pago: lo que alguien devolvió no se mueve de nuevo.
     and not exists (
       select 1 from public.mechanic_job_status_transition_events done
        where done.tenant_id = job.tenant_id and done.operation_key = 'pago-en-el-local:' || paid.id::text)
     -- Escribió después de pagar: puede venir en camino.
     and not exists (
       select 1 from public.whatsapp_conversation_bindings binding
         join public.messages said on said.tenant_id = binding.tenant_id and said.conversation_id = binding.conversation_id
        where binding.tenant_id = job.tenant_id and binding.customer_id = job.customer_id
          and said.message_direction = 'inbound' and said.created_at > paid.created_at);
$$;
revoke all on function public.paid_gone_pending_internal(timestamptz) from public, anon, authenticated, service_role;
comment on function public.paid_gone_pending_internal(timestamptz) is
  'Bicis listas pagadas en el local (tarjeta o efectivo) que nadie ha marcado: a los 20 minutos se dan por entregadas (claude_act_paid_gone).';

create function public.paid_gone_run_internal(p_now timestamptz default clock_timestamp())
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_row record;
  v_signed text;
  v_moved integer := 0;
begin
  for v_row in select * from public.paid_gone_pending_internal(p_now) pending where pending.due_at <= p_now loop
    v_signed := public.change_sign_internal('system', 'rule', v_row.payment_id::text);
    perform public.claude_move_job_internal(
      v_row.tenant_id, v_row.job_id, 'deliver', 'accion', 'pago-en-el-local:' || v_row.payment_id::text);
    perform public.change_sign_back_internal(v_signed);
    v_moved := v_moved + 1;
  end loop;
  return jsonb_build_object('moved', v_moved);
end;
$$;
revoke all on function public.paid_gone_run_internal(timestamptz) from public, anon, authenticated, service_role;

create function public.paid_gone_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$ select min(pending.due_at) from public.paid_gone_pending_internal(p_now) pending $$;
revoke all on function public.paid_gone_next_due_internal(timestamptz) from public, anon, authenticated, service_role;

-- Un trabajador más de la pasada única.
select pg_temp.patch_function('public.work_workers_internal()'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    'problem_reports_cloud',
$old$,
$new$    'paid_gone',
    'problem_reports_cloud',
$new$)));
select pg_temp.patch_function('public.work_run_internal(text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    when 'ready_button' then
$old$,
$new$    when 'paid_gone' then
      return public.paid_gone_run_internal(clock_timestamp());
    when 'ready_button' then
$new$)));
select pg_temp.patch_function('public.work_next_due_internal(text,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    when 'ready_button' then
$old$,
$new$    when 'paid_gone' then
      return public.paid_gone_next_due_internal(p_now);
    when 'ready_button' then
$new$)));

create trigger work_wake_paid_gone
  after insert on public.sales_payments
  for each row
  execute function public.work_wake_from_row('paid_gone');

-- Un tipo más: con su interruptor, cómo le ha ido y su vuelta a proponer.
select pg_temp.patch_function('public.claude_act_name_internal(text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$when 'deliver' then '«ya la retiré»'$old$,
$new$when 'deliver' then '«ya la retiré»' when 'paid_gone' then 'pagó en el local'$new$)));
select pg_temp.patch_function('public.claude_act_set_v1(uuid,text,boolean)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$'finish', 'deliver', 'task')$old$,
$new$'finish', 'deliver', 'paid_gone', 'task')$new$)));
select pg_temp.patch_function('public.claude_act_log_internal(uuid,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$   where p_type <> 'ready_button' and action.tenant_id = p_tenant_id$old$,
$new$   where p_type not in ('ready_button', 'paid_gone') and action.tenant_id = p_tenant_id$new$),
  jsonb_build_array(
$old$         coalesce(moved.accounting_gate_result, '') in ('confirmada', 'facturada')
    from public.mechanic_job_status_transitions moved
   where p_type = 'ready_button' and moved.tenant_id = p_tenant_id
     and moved.step = 'finish' and moved.step_source = 'accion';$old$,
$new$         p_type = 'paid_gone' or coalesce(moved.accounting_gate_result, '') in ('confirmada', 'facturada')
    from public.mechanic_job_status_transitions moved
   where p_type in ('ready_button', 'paid_gone') and moved.tenant_id = p_tenant_id
     and moved.step = case p_type when 'ready_button' then 'finish' else 'deliver' end and moved.step_source = 'accion';$new$)));
select pg_temp.patch_function('public.claude_acts_json_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$('finish', 5), ('deliver', 6)) types(type, ord)$old$,
$new$('finish', 5), ('paid_gone', 6), ('deliver', 7)) types(type, ord)$new$)));
select pg_temp.patch_function('public.claude_acts_follow_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$  perform public.claude_act_rest_internal(p_tenant_id, 'ready_button');
$old$,
$new$  perform public.claude_act_rest_internal(p_tenant_id, 'ready_button'), public.claude_act_rest_internal(p_tenant_id, 'paid_gone');
$new$)));

-- «Hoy» › Automático la muestra, y se deshace.
select pg_temp.patch_function('public.claude_did_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$'type', case moved.step when 'finish' then 'ready_button' else 'approved' end$old$,
$new$'type', case moved.step when 'finish' then 'ready_button' when 'deliver' then 'paid_gone' else 'approved' end$new$),
  jsonb_build_array(
$old$case moved.step when 'finish' then 'avisada, a ' else 'aprobó, a ' end$old$,
$new$case moved.step when 'finish' then 'avisada, a ' when 'deliver' then 'pagó en el local, a ' else 'aprobó, a ' end$new$),
  jsonb_build_array(
$old$case moved.step when 'finish' then 'status:' || moved.id end$old$,
$new$case when moved.step in ('finish', 'deliver') then 'status:' || moved.id end$new$),
  jsonb_build_array(
$old$(moved.step = 'finish' or $old$,
$new$(moved.step in ('finish', 'deliver') or $new$)));
select pg_temp.patch_function(
  'public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)'::regprocedure,
  jsonb_build_array(jsonb_build_array(
$old$or v_undo.step is distinct from 'finish')) then$old$,
$new$or coalesce(v_undo.step, '') not in ('finish', 'deliver'))) then$new$)));

commit;
