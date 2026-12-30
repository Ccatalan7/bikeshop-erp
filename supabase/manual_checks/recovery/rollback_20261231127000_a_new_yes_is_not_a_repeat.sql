-- Vuelta atrás de 20261231127000: la base vuelve a comparar sólo tipo, trabajo, paso y un mensaje en común.
-- Lo que quedó reemplazado (`superseded`) o escrito en `usage.botadas` se queda como está.
begin;

set local lock_timeout = '3s';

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

select pg_temp.patch_function('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$new$  v_todo uuid[] := '{}';
  v_repeats uuid;
  v_thrown jsonb := '[]'::jsonb;
begin$new$,
$old$  v_todo uuid[] := '{}';
begin$old$),
  jsonb_build_array(
$new$      v_dropped := v_dropped + 1;
      v_thrown := v_thrown || jsonb_strip_nulls(jsonb_build_object('por', 'incompleta', 'tipo', left(v_action->>'tipo', 40),
        'trabajo', nullif(left(btrim(v_action->>'trabajo'), 40), ''), 'cita', nullif(left(btrim(v_action->>'cita'), 300), '')));
      continue;$new$,
$old$      v_dropped := v_dropped + 1;
      continue;$old$),
  jsonb_build_array(
$new$      when v_action->>'tarea_tipo' = 'pago' then 'pago'
      else 'otra' end;

    -- Lo mismo que ya se propuso en otra lectura, y sin un mensaje nuevo detrás: no se repite, ni vuelve lo que
    -- alguien deshizo. Citar la misma oferta no lo hace repetido: el sí que llegó después es otra cosa (20261231127000).
    v_repeats := public.chat_review_repeats_internal(v_review, v_kind, v_job_id, v_step, v_task_kind,
      jsonb_build_object('lineas', v_lines, 'cambios', v_changes), v_evidence);
    if v_repeats is not null then
      v_repeated := v_repeated + 1;
      v_thrown := v_thrown || jsonb_strip_nulls(jsonb_build_object('por', 'repetida', 'tipo', coalesce(v_step, v_task_kind, v_kind),
        'trabajo', nullif(left(btrim(v_action->>'trabajo'), 40), ''), 'cita', left(btrim(v_action->>'cita'), 300), 'repite_a', v_repeats));
      continue;
    end if;
$new$,
$old$      when v_action->>'tarea_tipo' = 'pago' then 'pago'
      else 'otra' end;
$old$),
  jsonb_build_array(
$new$         and previous.kind = 'task' and previous.state = 'proposed' and previous.payload->>'paso' = 'adjust_quote';
    end if;
    -- Vale lo último que se dijo: terminar una bici a la que después se le agregó algo la facturaría sin eso.
    update public.chat_review_actions previous
       set state = 'skipped', dismissed_at = clock_timestamp(),
           result = previous.result || jsonb_build_object('skip_reason', 'superseded', 'settled', true, 'superseded_by', v_action_id)
      from public.chat_review_actions fresh
     where fresh.id = v_action_id and previous.tenant_id = v_review.tenant_id and previous.job_id = v_job_id
       and previous.state = 'proposed' and public.chat_review_supersedes_internal(fresh, previous);
$new$,
$old$         and previous.kind = 'task' and previous.state = 'proposed' and previous.payload->>'paso' = 'adjust_quote';
    end if;
$old$),
  jsonb_build_array(
$new$                                 'acciones_ya_hechas', v_done)
           || case when v_thrown <> '[]'::jsonb then jsonb_build_object('botadas', v_thrown) else '{}'::jsonb end,
$new$,
$old$                                 'acciones_ya_hechas', v_done),
$old$),
  jsonb_build_array(
$new$    -- Las líneas de un adicional: nombre, cantidad y precio unitario. Sólo
$new$,
$old$    -- Lo mismo, del mismo mensaje y para el mismo trabajo, ya se propuso en
    -- otra revisión: no se repite (ni vuelve lo que alguien deshizo). Un mismo
    -- mensaje puede decir dos cosas: que está lista y que cuesta más.
    if exists (
      select 1
        from public.chat_review_actions previous
       where previous.tenant_id = v_review.tenant_id
         and previous.conversation_id = v_review.conversation_id
         and previous.review_id <> v_review.id
         and previous.kind = v_kind
         and previous.job_id is not distinct from v_job_id
         and previous.payload->>'paso' is not distinct from v_step
         and previous.evidence_message_ids && v_evidence
    ) then
      v_repeated := v_repeated + 1;
      continue;
    end if;

    -- Las líneas de un adicional: nombre, cantidad y precio unitario. Sólo
$old$)));

select pg_temp.patch_function('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$new$    return 'sin_mensaje';
  end if;
  -- Una persona ya dijo que no a esto mismo en este trabajo: puede volver, pero preguntando.
  if exists (select 1 from public.chat_review_actions earlier
              where earlier.tenant_id = p_action.tenant_id and earlier.job_id = p_action.job_id and earlier.id <> p_action.id
                and (earlier.state = 'undone' or earlier.dismissed_by is not null)
                and public.claude_act_type_internal(earlier) = v_type) then
    return 'ya_se_deshizo';
  end if;
$new$,
$old$    return 'sin_mensaje';
  end if;
$old$)));

select pg_temp.patch_function('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$new$           -- Y lo que el cliente escribió después de esa lectura: puede cambiarlo.
           nullif(coalesce(public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote), '[]'::jsonb)
                    || coalesce(since.item, '[]'::jsonb), '[]'::jsonb) as messages, since.item as said_after
      from public.chat_review_actions action
      cross join lateral (select public.chat_review_said_after_internal(p_tenant_id, action.review_id) as item) since
$new$,
$old$           public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote) as messages
      from public.chat_review_actions action
$old$),
  jsonb_build_array(
$new$             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id, 'after', said.said_after) end as said_item,
$new$,
$old$             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id) end as said_item,
$old$)));

select pg_temp.patch_function('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$new$      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone)
        || coalesce(', y después escribió «' || left(p_data#>>'{said,after,text}', 120) || '»', '') end,
$new$,
$old$      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
$old$)));

drop function public.chat_review_said_after_internal(uuid, uuid);
drop function public.chat_review_supersedes_internal(public.chat_review_actions, public.chat_review_actions);
drop function public.chat_review_repeats_internal(public.chat_reviews, text, uuid, text, text, jsonb, uuid[]);
drop function public.chat_review_same_lines_internal(jsonb, jsonb);
drop function public.chat_only_thanks_internal(text);

commit;
