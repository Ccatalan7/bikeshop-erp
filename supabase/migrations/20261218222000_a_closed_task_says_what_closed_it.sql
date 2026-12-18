-- Una tarea cerrada dice qué mensaje la cerró (R-128, cierre, 2026-12-18).
--
-- Cuando el dueño pregunta por qué desapareció una tarea de «Hoy», el ERP tiene que
-- poder mostrarle el mensaje exacto. `chat_review_settle_action_internal` guardaba
-- sólo el motivo (`answered`, `quote_sent`). Ahora guarda también el mensaje y su
-- clase (R-128: escrito en el chat, automático, desde otra pantalla), con la misma
-- regla que decidió el cierre:
--   * `answered`: la primera respuesta escrita en el chat y aceptada por el proveedor
--     después de lo que Claude leyó;
--   * `quote_sent`: el aviso que llevó la versión del presupuesto o, si no hay, el PDF
--     mandado en el chat.
-- Lo propuso GPT al revisar R-128.
--
-- Prueba: supabase/tests/claude_closes_what_it_opens.sql.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

create or replace function public.chat_review_closing_message_internal(
  p_action public.chat_review_actions,
  p_reason text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_review public.chat_reviews%rowtype;
  v_read_at timestamptz;
  v_message public.messages%rowtype;
begin
  if p_reason not in ('answered', 'quote_sent') then
    return null;
  end if;
  select * into v_review
    from public.chat_reviews review
   where review.tenant_id = p_action.tenant_id
     and review.id = p_action.review_id;
  if not found then
    return null;
  end if;
  v_read_at := coalesce(v_review.started_at, v_review.dispatched_at);

  if p_reason = 'answered' then
    select * into v_message
      from public.messages m
     where m.tenant_id = p_action.tenant_id
       and m.conversation_id = p_action.conversation_id
       and m.message_direction = 'outbound'
       and m.message_sequence > v_review.to_sequence
       and public.chat_message_class_internal(m.metadata) = 'chat'
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
       and (m.external_provider is null or m.external_message_id is not null)
     order by m.message_sequence
     limit 1;
  else
    select m.* into v_message
      from public.mechanic_job_quote_versions version
      join public.messages m on m.id = version.last_message_id and m.tenant_id = version.tenant_id
     where version.tenant_id = p_action.tenant_id
       and version.job_id = p_action.job_id
       and version.last_sent_at > v_read_at
     order by version.last_sent_at desc
     limit 1;
    if v_message.id is null then
      select * into v_message
        from public.messages m
       where m.tenant_id = p_action.tenant_id
         and m.conversation_id = p_action.conversation_id
         and m.message_direction = 'outbound'
         and m.type = 'file'
         and m.content ilike 'presupuesto%'
         and m.message_sequence > v_review.to_sequence
         and not public.chat_after_hours_is_automatic_internal(m.metadata)
         and coalesce(m.external_status, '') <> 'failed'
       order by m.message_sequence
       limit 1;
    end if;
  end if;

  if v_message.id is null then
    return null;
  end if;
  return jsonb_build_object(
    'closing_message_id', v_message.id,
    'closing_message_class', public.chat_message_class_internal(v_message.metadata));
end;
$$;

revoke all on function public.chat_review_closing_message_internal(public.chat_review_actions, text)
  from public, anon, authenticated, service_role;

do $patch$
declare
  v_patch record;
  v_body text;
  v_count integer;
begin
  for v_patch in
    select * from (values
      ('public.chat_review_settle_action_internal(uuid)',
       $l$             result = action.result || jsonb_build_object(
               'skip_reason', v_reason, 'settled', true)$l$,
       $l$             result = action.result || jsonb_build_object(
               'skip_reason', v_reason, 'settled', true)
               || coalesce(public.chat_review_closing_message_internal(v_action, v_reason), '{}'::jsonb)$l$),
      ('public.chat_review_settle_action_internal(uuid)',
       $l$             'lines_added_at', case when v_reason = 'already_added'
               then clock_timestamp() end))$l$,
       $l$             'lines_added_at', case when v_reason = 'already_added'
               then clock_timestamp() end))
             || coalesce(public.chat_review_closing_message_internal(v_action, v_reason), '{}'::jsonb)$l$)
    ) as p(signature, old_text, new_text)
  loop
    v_body := pg_get_functiondef(v_patch.signature::regprocedure);
    v_count := (length(v_body) - length(replace(v_body, v_patch.old_text, ''))) / length(v_patch.old_text);
    if v_count <> 1 then
      raise exception 'R-128: % no es la que se revisó (% coincidencias)', v_patch.signature, v_count;
    end if;
    execute replace(v_body, v_patch.old_text, v_patch.new_text);
  end loop;
end
$patch$;

notify pgrst, 'reload schema';

commit;
