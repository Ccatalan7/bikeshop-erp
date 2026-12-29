-- Vuelta atrás de 20261231012000: el último mensaje vuelve a mandar en la fila, y nadie pregunta por lo viejo.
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

select pg_temp.patch_function('public.agent_today_line_internal(text, jsonb, timestamptz, text)', jsonb_build_array(
  jsonb_build_array($b$    bike, number,
    'empezarla antes de las ' || to_char((select (r.value->>'by')::timestamptz from jsonb_array_elements(p_data#>'{weight,why}') r where r.value ? 'by' limit 1)
                                         at time zone p_zone, 'HH24:MI'),
    case p_data#>>'{doubt,what}' when 'delivered' then 'ya pagó, ¿se la llevó?' when 'paid' then '¿ya se pagó?'
      when 'stale' then (p_data#>>'{doubt,days}') || ' días sin que nadie la toque, ¿sigue pendiente?' end,
    'la tiene ' || (p_data#>>'{assignee,name}'),
    case when p_data ? 'said'$b$, $a$    bike, number,
    case when p_data ? 'said'$a$)));

select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($b$  v_people uuid[];
  v_crew uuid[] := array(select shift.employee_id from public.shop_people_here_internal(p_tenant_id, p_now) shift);
$b$, $a$  v_people uuid[];
$a$),
  jsonb_build_array($b$'actor', p_actor, 'shown', v_shown,
    'opens', (select min(open.opens_at) from public.workshop_open_periods_internal(p_tenant_id, v_day, v_day) open),
    'closes', (select max(open.closes_at) from public.workshop_open_periods_internal(p_tenant_id, v_day, v_day) open),
$b$, $a$'actor', p_actor, 'shown', v_shown,
$a$),
  jsonb_build_array($b$           kept.kind in ('job_workshop', 'job_diagnose') as is_bench,
           -- La tiene otra persona que está aquí. Si se fue, vuelve a ser de todos.
           kept.data ? 'assignee' and kept.data#>'{assignee,always}' is null and kept.data#>>'{assignee,user_id}' is distinct from p_actor::text
             and coalesce((kept.data#>>'{assignee,employee_id}')::uuid = any (v_crew), false) as taken
      from kept
  ), stuck as (
    -- Cuatro días a la vista sin que nadie la toque, con alguien esperando o plata de por medio: se pregunta. De a una por día y
    -- por turno. La primera semana al taller; después a quien manda, que es quien puede destrabarla.
    select turn.item_key
      from (select weighed.item_key, row_number() over (order by (weighed.w->>'raw')::numeric desc, weighed.item_key) as n, count(*) over () as total
              from weighed
             where weighed.stays and weighed.shown >= 3 and not weighed.taken and not weighed.row_data ? 'doubt'
               and (weighed.kind in ('web_quote', 'job_pickup', 'job_unclaimed', 'job_no_answer', 'job_open_quote', 'job_paused', 'ask', 'order_enter', 'part_which')
                    or (weighed.kind = 'job_quote' and (weighed.data#>>'{job,without_bike}')::boolean)
                    or (weighed.kind = 'task' and weighed.rank <= 15)
                    -- Una pregunta de verdad; un comentario suelto no se vuelve a poner delante.
                    or (weighed.kind in ('chat_reply', 'job_reply') and (weighed.w->>'raw')::numeric >= 30
                        and public.agent_today_asks_internal(weighed.row_data#>>'{chat,text}') = 1))
               and case when v_owner = p_actor then weighed.shown >= 7 else weighed.shown < 7 or v_owner is null end) turn
     where turn.n = 1 + (v_day - date '2026-01-01') % turn.total
  ), mine as (
$b$, $a$           kept.kind in ('job_workshop', 'job_diagnose') as is_bench
      from kept
  ), mine as (
$a$),
  jsonb_build_array($b$    select weighed.*, exists (select 1 from stuck where stuck.item_key = weighed.item_key) as asked,
           case when exists (select 1 from stuck where stuck.item_key = weighed.item_key) then greatest(36, (weighed.w->>'score')::numeric)
                           when v_owner = p_actor and weighed.audience = 'owner' then least(100, (weighed.w->>'score')::numeric + 8)
$b$, $a$    select weighed.*, case when v_owner = p_actor and weighed.audience = 'owner' then least(100, (weighed.w->>'score')::numeric + 8)
$a$),
  jsonb_build_array($b$row_number() over (order by mine.listed_now desc, mine.aside, mine.taken, mine.score desc, mine.old_place) as new_place from mine$b$, $a$row_number() over (order by mine.listed_now desc, mine.aside, mine.score desc, mine.old_place) as new_place from mine$a$),
  jsonb_build_array($b$placed.listed_now and not placed.aside and not placed.taken and placed.new_place <= 5 and placed.score >= 30 as top from placed$b$, $a$placed.listed_now and not placed.aside and placed.new_place <= 5 and placed.score >= 30 as top from placed$a$),
  jsonb_build_array($b$           'out', nullif(not put.listed_now, false), 'data', case when put.row_data <> put.data or put.asked then put.row_data
             || case when put.asked then jsonb_build_object('doubt', jsonb_build_object('what', 'stale', 'days', put.shown)) else '{}'::jsonb end end,
           'put', case when put.aside then put.grp
                       when put.taken then case when put.is_bench then 'workshop' else 'calm' end
$b$, $a$           'out', nullif(not put.listed_now, false), 'data', case when put.row_data <> put.data then put.row_data end,
           'put', case when put.aside then put.grp
$a$)));

select pg_temp.patch_function('public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($b$  v_factor numeric := 1;
  v_sum numeric;
  v_opens timestamptz := (p_ctx->>'opens')::timestamptz;
  -- Dijo una hora. «Paso mañana» y un plazo por día no la traen.
  v_sure boolean := true;
  v_on date;
  v_by timestamptz;
$b$, $a$  v_factor numeric := 1;
  v_sum numeric;
$a$),
  jsonb_build_array($b$    if v_level = 1 and public.agent_today_asks_past_internal(p_data#>>'{chat,text}', v_at, v_zone, v_day) then
$b$, $a$    if v_level = 1 and (v_at at time zone v_zone)::date < v_day
       and public.mail_fold_internal(p_data#>>'{chat,text}') ~ '\m(h?abren|abiertos?|abrieron|atienden|horario|que hora|hoy)\M'
       and public.mail_fold_internal(p_data#>>'{chat,text}') !~ '\m(lista|listo|precio|cuanto|cuesta|presupuesto)\M' then
$a$),
  jsonb_build_array($b$  elsif p_kind = 'job_quote' and (p_data#>>'{job,without_bike}')::boolean then
    -- Pidió un precio y no dejó la bici: nadie la ve en el taller, y lo que se pierde es la venta.
    v_hours := greatest(0, extract(epoch from p_now - v_since) / 3600);
    v_why := v_why || jsonb_build_object('c', 'waits', 'p',
      round(30 + case when v_step in ('send_quote', 'resend_quote') then 6 else 0 end + least(15, v_hours / 2), 1), 'at', v_since);
    v_money := greatest(v_total, v_typical);
    v_owed := false;
  elsif p_kind = 'job_quote' then
$b$, $a$  elsif p_kind = 'job_quote' then
$a$),
  jsonb_build_array($b$      -- Se dice, pero no sube: no todo lo que se acabó es lo primero que hay que comprar.
      v_why := v_why || jsonb_build_object('c', 'gone', 'p', 0, 'n', (p_data#>>'{turn,gone}')::integer);
$b$, $a$      v_why := v_why || jsonb_build_object('c', 'gone', 'p', least(12, 4 * (p_data#>>'{turn,gone}')::integer), 'n', (p_data#>>'{turn,gone}')::integer);
$a$),
  jsonb_build_array($b$    v_at := null;
    if p_data#>>'{visit,purpose}' is distinct from 'dropoff'
       and ((p_data#>>'{visit,from}')::timestamptz at time zone v_zone)::date = v_day then
      v_at := (p_data#>>'{visit,from}')::timestamptz;
      -- Sin hora dicha, la ventana parte al abrir o antes. Nadie que dijo «paso mañana» llegó en las dos primeras horas.
      if v_at <= v_opens and (p_data#>>'{visit,to}')::timestamptz > v_at + interval '2 hours' then
        v_sure := false;
        v_at := least(v_opens + interval '2 hours', (p_data#>>'{visit,to}')::timestamptz);
      end if;
    elsif ((p_data#>>'{job,deadline}')::timestamptz at time zone v_zone)::date <= v_day then
      v_at := (p_data#>>'{job,deadline}')::timestamptz;
      -- Un plazo por día se guarda a las 00:00: vale hasta que cierra.
      if (v_at at time zone v_zone)::time = time '00:00' then
        v_sure := false;
        v_on := (v_at at time zone v_zone)::date;
        v_at := case when v_on = v_day and p_ctx->>'closes' is not null then (p_ctx->>'closes')::timestamptz else v_at + interval '19 hours' end;
      end if;
    end if;
    if v_at is not null then
      -- Lo que demoró un trabajo de ese precio cuando se hizo de una vez (25 trabajos, 2026-12-29); lo ya empezado, un poco menos.
      v_need := case when v_total >= 70000 then interval '180 minutes' when v_total >= 30000 then interval '120 minutes' else interval '60 minutes' end
                * case when v_step = 'finish' then 0.75 else 1 end
                + case when v_stage = 'taller' then interval '0 minutes' else interval '20 minutes' end;
      v_slack := extract(epoch from v_at - v_need - p_now) / 60;
      v_by := date_bin(interval '15 minutes', v_at - v_need, timestamptz '2000-01-01 00:00+00');
      v_why := v_why || jsonb_strip_nulls(jsonb_build_object('c', case when v_slack <= 0 then 'late' else 'clock' end,
        'at', case when v_sure then v_at end, 'on', v_on, 'by', case when v_by > p_now then v_by end,
        'p', case when v_slack <= 0 then 60 when v_slack <= 60 then 50 when v_slack <= 180 then 38 else 24 end));
    end if;
$b$, $a$    v_at := case when p_data#>>'{visit,purpose}' is distinct from 'dropoff'
                  and ((p_data#>>'{visit,from}')::timestamptz at time zone v_zone)::date = v_day then (p_data#>>'{visit,from}')::timestamptz end;
    if v_at is null and ((p_data#>>'{job,deadline}')::timestamptz at time zone v_zone)::date <= v_day then
      v_at := (p_data#>>'{job,deadline}')::timestamptz;
    end if;
    if v_at is not null then
      v_need := case when v_step = 'finish' then interval '45 minutes' when v_stage = 'taller' then interval '90 minutes' else interval '110 minutes' end;
      v_slack := extract(epoch from v_at - v_need - p_now) / 60;
      v_why := v_why || jsonb_build_object('c', case when v_slack <= 0 then 'late' else 'clock' end, 'at', v_at,
        'p', case when v_slack <= 0 then 60 when v_slack <= 60 then 50 when v_slack <= 180 then 38 else 24 end);
    end if;
$a$),
  jsonb_build_array($b$  return jsonb_build_object('score', round(least(100, greatest(0, v_sum * v_factor)))::integer, 'raw', round(v_sum), 'why', coalesce(($b$, $a$  return jsonb_build_object('score', round(least(100, greatest(0, v_sum * v_factor)))::integer, 'why', coalesce(($a$)));

select pg_temp.patch_function('public.agent_today_work_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$           coalesce((plans.plan#>>'{facts,received_at}')::timestamptz, case when bikeless.it then job.created_at end) as received_at,
           bikeless.it as without_bike,
$b$, $a$           (plans.plan#>>'{facts,received_at}')::timestamptz as received_at,
$a$),
  jsonb_build_array($b$           chat.answered_sequence, chat.asked_at, coalesce(chat.waits_answer, false) as waits_answer,
           coalesce(asked.said, chat.asked_text) as waiting_text, coalesce(asked.since, chat.asked_at) as waiting_since,
$b$, $a$           chat.answered_sequence, chat.asked_at, chat.asked_text, coalesce(chat.waits_answer, false) as waits_answer,
$a$),
  jsonb_build_array($b$      cross join lateral (select public.job_move_pending_step_internal_v1(plans.plan) as step) pending
      cross join lateral (select coalesce(active.intake_kind, '') not in ('bike', 'component') as it) bikeless
$b$, $a$      cross join lateral (select public.job_move_pending_step_internal_v1(plans.plan) as step) pending
$a$),
  jsonb_build_array($b$        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
      left join lateral public.agent_today_asked_internal(p_tenant_id, chat.conversation_id, chat.answered_sequence, p_now) asked on chat.waits_answer
$b$, $a$        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
$a$),
  jsonb_build_array($b$case when jobs.promised then 8 else 20 end, jobs.waiting_since, jobs.waits_answer),$b$, $a$case when jobs.promised then 8 else 20 end, jobs.asked_at, jobs.waits_answer),$a$),
  jsonb_build_array($b$                      or ((jobs.ready_to_quote or jobs.without_bike) and jobs.received_at < p_now - interval '1 hour')))),$b$, $a$                      or (jobs.ready_to_quote and jobs.received_at < p_now - interval '1 hour')))),$a$),
  jsonb_build_array($b$           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike, 'without_bike', nullif(jobs.without_bike, false),
$b$, $a$           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike,
$a$),
  jsonb_build_array($b$jsonb_build_object('text', left(jobs.waiting_text, 240), 'at', jobs.waiting_since,
$b$, $a$jsonb_build_object('text', left(jobs.asked_text, 240), 'at', jobs.asked_at,
$a$),
  jsonb_build_array($b$         case when c.promised then 8 else 25 end::numeric, coalesce(asked.since, c.asked_at), c.asked_at,
$b$, $a$         case when c.promised then 8 else 25 end::numeric, c.asked_at, c.asked_at,
$a$),
  jsonb_build_array($b$jsonb_build_object('text', left(coalesce(asked.said, c.asked_text), 240), 'at', coalesce(asked.since, c.asked_at), 'from_customer', true,
$b$, $a$jsonb_build_object('text', left(c.asked_text, 240), 'at', c.asked_at, 'from_customer', true,
$a$),
  jsonb_build_array($b$    from chats c
    left join lateral public.agent_today_asked_internal(p_tenant_id, c.conversation_id, c.answered_sequence, p_now) asked on c.waits_answer
   where c.waits_answer
$b$, $a$    from chats c
   where c.waits_answer
$a$)));

drop function public.agent_today_asked_internal(uuid, uuid, bigint, timestamptz);
drop function public.agent_today_asks_past_internal(text, timestamptz, text, date);

commit;
