-- Vuelta atrás de 20261231214000: la app de prueba deja de verlo mientras esté apagado, y sólo contesta una pregunta
-- quien la cita. Lo que ya se contestó queda contestado.
begin;
set local lock_timeout = '5s';
create or replace function public.team_chat_mode_internal(p_tenant_id uuid)
returns text language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select case when lower(btrim(setting.value)) = 'on' then 'on' else 'off' end
                     from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'team_chat_mode' limit 1), 'off')
$$;

create or replace function public.team_questions_from_message()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_mate uuid;
  v_answers uuid := case when new.metadata #>> '{reply_to,message_id}' ~* '^[0-9a-f-]{36}$'
                         then (new.metadata #>> '{reply_to,message_id}')::uuid end;
  -- El nombre de un archivo no es algo que alguien dijo.
  v_typed text := case when coalesce(new.type, 'text') = 'text' then new.content else new.metadata ->> 'caption' end;
begin
  if public.team_chat_mode_internal(new.tenant_id) <> 'on' then
    return null;
  end if;
  v_mate := public.team_chat_mate_internal(new.conversation_id, new.sender_id);
  if v_mate is null then
    return null;
  end if;
  if v_answers is not null then
    -- «¿Cuál?» no contesta: la pregunta sigue, y ahora hay otra de vuelta.
    if new.metadata ->> 'team_quick' = 'on_it' or public.team_asks_back_internal(v_typed) then
      update public.team_questions question set on_it_at = clock_timestamp()
       where question.message_id = v_answers and question.asked_to = new.sender_id
         and question.answered_at is null and question.dropped_at is null;
    else
      update public.team_questions question set answered_at = clock_timestamp(), answer_id = new.id
       where question.message_id = v_answers and question.asked_to = new.sender_id
         and question.answered_at is null and question.dropped_at is null;
    end if;
  end if;
  -- Quien escribe decide. Si no lo dijo (una versión anterior, una foto, una nota de voz), lo dicen sus palabras.
  if coalesce(new.metadata ->> 'awaits_reply' = 'true', public.team_asks_internal(v_typed)) then
    insert into public.team_questions (message_id, tenant_id, conversation_id, asked_by, asked_to)
    values (new.id, new.tenant_id, new.conversation_id, new.sender_id, v_mate)
    on conflict (message_id) do nothing;
  end if;
  return null;
exception when others then
  -- La pregunta es aparte: nunca impide guardar el mensaje.
  raise warning 'team question: %', sqlstate;
  return null;
end
$$;
commit;
