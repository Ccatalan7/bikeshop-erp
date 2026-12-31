-- Vuelve a preguntar en «Hoy» por la bici pagada que nadie marcó. Lo ya entregado queda como está.
begin;
set local lock_timeout = '3s';
create function pg_temp.vuelve(p_function regprocedure, p_new text, p_old text) returns void language plpgsql as $$
declare v_source text := pg_get_functiondef(p_function);
begin
  if position(p_new in v_source) = 0 then raise exception '%: no está: %', p_function, left(p_new, 60); end if;
  execute replace(v_source, p_new, p_old);
end;
$$;
drop trigger if exists work_wake_paid_gone on public.sales_payments;
select pg_temp.vuelve('public.work_workers_internal()'::regprocedure, E'    \'paid_gone\',\n', '');
select pg_temp.vuelve('public.work_run_internal(text)'::regprocedure, $a$    when 'paid_gone' then
      return public.paid_gone_run_internal(clock_timestamp());
$a$, '');
select pg_temp.vuelve('public.work_next_due_internal(text,timestamptz)'::regprocedure, $a$    when 'paid_gone' then
      return public.paid_gone_next_due_internal(p_now);
$a$, '');
select pg_temp.vuelve('public.claude_acts_follow_internal(uuid)'::regprocedure, $a$, public.claude_act_rest_internal(p_tenant_id, 'paid_gone')$a$, '');
select pg_temp.vuelve('public.claude_acts_json_internal(uuid)'::regprocedure, $a$('paid_gone', 6), ('deliver', 7)$a$, $a$('deliver', 6)$a$);
select pg_temp.vuelve('public.claude_act_set_v1(uuid,text,boolean)'::regprocedure, $a$'deliver', 'paid_gone', 'task'$a$, $a$'deliver', 'task'$a$);
delete from public.company_settings where key = 'claude_act_paid_gone';
delete from public.work_wakeups where worker = 'paid_gone';
drop function public.paid_gone_next_due_internal(timestamptz);
drop function public.paid_gone_run_internal(timestamptz);
drop function public.paid_gone_pending_internal(timestamptz);
commit;
