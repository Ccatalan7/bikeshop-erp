-- Vuelta atrás de 20261231128000: «Responder» vuelve a abrir el chat. Las propuestas ya escritas quedan como ensayos.
-- La app sigue sirviendo sin estas funciones: la ficha muestra lo que la fila sabe y abre el chat.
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

select pg_temp.patch_function('public.claude_exam_spent_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$and reply.created_at >= p_since and reply.replay and not reply.for_team), 0);$new$,
$old$and reply.created_at >= p_since and reply.replay), 0);$old$)));
select pg_temp.patch_function('public.claude_exam_queue_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$                and reply.kind is not null and reply.facts ? 'bicicletas' and not reply.for_team$new$,
$old$                and reply.kind is not null and reply.facts ? 'bicicletas'$old$)));
select pg_temp.patch_function('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$  if v_reply.for_team then
    v_problem := case
      when v_kind = 'no_responder' then 'nada_que_responder'
      when not v_answer or v_text = '' then 'para_el_equipo'
      when char_length(v_text) not between 2 and 900 then 'respuesta_invalida'
      else public.chat_reply_check_internal(v_reply, v_text) end;
    update public.chat_after_hours_replies reply set
      state = case when v_problem is null then 'drafted' else 'skipped' end, skip_reason = v_problem, kind = v_kind,
      reason = v_reason, reply_text = nullif(left(v_text, 1000), ''), finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_strip_nulls(jsonb_build_object('state', case when v_problem is null then 'drafted' else 'skipped' end, 'skip_reason', v_problem));
  end if;

  -- Con el taller abierto no se avisa que alguien va a responder: eso no contesta nada.
  if v_kind = 'persona' and (v_reply.while_open or not v_answer) then$new$,
$old$  -- Con el taller abierto no se avisa que alguien va a responder: eso no contesta nada.
  if v_kind = 'persona' and (v_reply.while_open or not v_answer) then$old$)));
select pg_temp.patch_function('public.chat_after_hours_context_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$    'mensajes', coalesce(v_messages, '[]'::jsonb),
    'responder_desde_n', v_reply.from_sequence
  )) || case when v_reply.for_team then jsonb_strip_nulls(jsonb_build_object(
    'para', 'equipo',
    'quien_responde', public.erp_actor_display_name(v_reply.asked_by, v_reply.tenant_id),
    'trabajos', public.chat_reply_jobs_internal(v_reply))) else '{}'::jsonb end;$new$,
$old$    'mensajes', coalesce(v_messages, '[]'::jsonb),
    'responder_desde_n', v_reply.from_sequence
  ));$old$)));

drop function public.chat_reply_propose_v1(uuid);
drop function public.chat_reply_sheet_v1(uuid);
drop function public.chat_reply_proposal_json_internal(public.chat_after_hours_replies);
drop function public.chat_reply_check_internal(public.chat_after_hours_replies, text);
drop function public.chat_reply_jobs_internal(public.chat_after_hours_replies);
drop function public.chat_reply_waiting_internal(uuid, uuid, timestamptz);
drop function public.chat_reply_proposal_on_internal(uuid);
drop index public.chat_after_hours_replies_for_team;
alter table public.chat_after_hours_replies drop constraint chat_after_hours_replies_for_team_never_leaves;
alter table public.chat_after_hours_replies drop column for_team, drop column asked_by;

commit;
