-- Vuelta atrás de 20261231840000: un aviso del equipo que no contestó deja de pedirse otra vez.
--   bash scripts/db/query.sh production --write --file supabase/manual_checks/recovery/rollback_20261231840000_a_notice_with_no_answer_is_asked_again.sql
-- Lo que espera porque no había dónde avisar sigue sonando igual. La app no se entera.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;

select pg_temp.patch_function('public.team_message_plan_internal(timestamptz)', jsonb_build_array(
  jsonb_build_array($a$           -- El que no espera se pidió al guardarlo: se le dan dos minutos para contestar.
           max(coalesce(notice.asked_at + interval '5 minutes',
                        case when notice.waits then notice.created_at else notice.created_at + interval '2 minutes' end)) as ready_at$a$,
                    $b$           max(coalesce(notice.asked_at + interval '5 minutes', notice.created_at)) as ready_at$b$),
  jsonb_build_array($a$     where notice.rang_at is null and notice.seen_at is null and notice.asked < 3$a$,
                    $b$     where notice.waits and notice.rang_at is null and notice.seen_at is null and notice.asked < 3$b$),
  jsonb_build_array($a$     group by notice.tenant_id, notice.user_id, notice.waits
$a$, $b$     group by notice.tenant_id, notice.user_id
$b$)));

select pg_temp.patch_function('public.team_message_notices_from_message()', jsonb_build_array(
  jsonb_build_array($a$    insert into public.work_wakeups (worker) values ('team_messages');
  else
    -- Su aviso va saliendo: a los dos minutos se mira si contestó.
    insert into public.work_wakeups (worker, due_at, source)
    select 'team_messages', clock_timestamp() + interval '2 minutes', 'rearm'
     where not exists (select from public.work_wakeups clock
                        where clock.worker = 'team_messages' and clock.source <> 'heartbeat'
                          and clock.due_at <= clock_timestamp() + interval '2 minutes');
  end if;$a$, $b$    insert into public.work_wakeups (worker) values ('team_messages');
  end if;$b$)));

drop index public.team_message_notices_not_rung;
create index team_message_notices_waiting on public.team_message_notices (tenant_id, user_id)
  where waits and rang_at is null and seen_at is null;

commit;
