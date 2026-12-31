-- Un aviso del equipo que no contestó se pide otra vez (R-387).
--
-- Al guardar un mensaje la base mira si a esa persona le suena algún aparato ahora. Si no hay ninguno, el mensaje
-- espera (`waits`) y la pasada de cada minuto lo hace sonar cuando se puede. Si hay, el aviso sale con el mensaje y
-- la función push-notification contesta a quién le llegó (`team_message_rang_v1`). Si esa llamada se perdía —la
-- función se cae a la mitad, la base se reinicia con la llamada en la fila, que no se guarda en disco— no lo repetía
-- nadie: no sonaba, y quien lo escribió no tenía cómo saberlo.
--
-- Ahora lo que a los dos minutos no dijo que sonó se pide como lo que espera, con sus mismas vueltas: tres
-- intentos, cinco minutos entre uno y otro, y nunca si ya lo vio. Al guardar el mensaje queda puesto ese reloj, uno
-- para los que se escriban juntos; si todos contestaron, la pasada no hace nada.
--
-- Una nota de voz espera su texto hasta quince segundos antes de sonar: dos minutos alcanzan de sobra.
--
-- Prueba: supabase/tests/a_message_waits_until_it_can_ring.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231840000_a_notice_with_no_answer_is_asked_again.sql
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

-- La fila de lo que falta por sonar, espere o no.
drop index public.team_message_notices_waiting;
create index team_message_notices_not_rung on public.team_message_notices (tenant_id, user_id)
  where rang_at is null and seen_at is null;

select pg_temp.patch_function('public.team_message_plan_internal(timestamptz)', jsonb_build_array(
  jsonb_build_array($a$           max(coalesce(notice.asked_at + interval '5 minutes', notice.created_at)) as ready_at$a$,
                    $b$           -- El que no espera se pidió al guardarlo: se le dan dos minutos para contestar.
           max(coalesce(notice.asked_at + interval '5 minutes',
                        case when notice.waits then notice.created_at else notice.created_at + interval '2 minutes' end)) as ready_at$b$),
  jsonb_build_array($a$     where notice.waits and notice.rang_at is null$a$, $b$     where notice.rang_at is null$b$),
  -- Aparte: el que va saliendo no atrasa al que ya puede sonar.
  jsonb_build_array($a$     group by notice.tenant_id, notice.user_id
$a$, $b$     group by notice.tenant_id, notice.user_id, notice.waits
$b$)));

select pg_temp.patch_function('public.team_message_notices_from_message()', jsonb_build_array(
  jsonb_build_array($a$    insert into public.work_wakeups (worker) values ('team_messages');
  end if;$a$, $b$    insert into public.work_wakeups (worker) values ('team_messages');
  else
    -- Su aviso va saliendo: a los dos minutos se mira si contestó.
    insert into public.work_wakeups (worker, due_at, source)
    select 'team_messages', clock_timestamp() + interval '2 minutes', 'rearm'
     where not exists (select from public.work_wakeups clock
                        where clock.worker = 'team_messages' and clock.source <> 'heartbeat'
                          and clock.due_at <= clock_timestamp() + interval '2 minutes');
  end if;$b$)));

commit;
