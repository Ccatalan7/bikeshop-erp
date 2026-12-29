-- Vuelta atrás de 20261231082000: un traspaso deja de avisar. Lo repartido queda como estaba.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

drop trigger work_wake_today_handoff on public.agent_today_handoffs;
drop trigger work_wake_today_handoff_mode on public.company_settings;
drop trigger work_wake_today_handoff on public.attendances;
drop trigger table_changes_broadcast_insert on public.attendances;
drop trigger table_changes_broadcast_update on public.attendances;

select pg_temp.patch_function('public.work_workers_internal()', jsonb_build_array(jsonb_build_array($a$    'today_handoff',
$a$, '')));
select pg_temp.patch_function('public.work_next_due_internal(text, timestamptz)', jsonb_build_array(jsonb_build_array($a$    when 'today_handoff' then
      return public.today_handoff_next_due_internal(p_now);
$a$, '')));
select pg_temp.patch_function('public.work_run_internal(text)', jsonb_build_array(jsonb_build_array($a$    when 'today_handoff' then
      return public.today_handoff_run_internal(clock_timestamp());
$a$, '')));
delete from public.work_wakeups where worker = 'today_handoff';

drop function public.today_handoff_run_internal(timestamptz);
drop function public.today_handoff_next_due_internal(timestamptz);
drop function public.today_handoff_words_internal(uuid, uuid[]);
drop function public.today_handoff_plan_internal(timestamptz);
drop index public.agent_today_handoffs_untold;

commit;
