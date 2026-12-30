-- El chat del equipo se prueba con datos de verdad antes de encenderlo, y una respuesta sirve aunque salga de la
-- app de antes (dueño, 2026-12-29).
--
-- 1. `team_chat_mode_internal` contesta «on» también a un administrador en la app de prueba
--    (`trying_new_things_internal`, 20261231209000). En el taller sigue como diga `company_settings.team_chat_mode`.
-- 2. Quien tiene una versión anterior, o lo tiene apagado, contesta sin citar la pregunta: su mensaje contesta la
--    más antigua que le espera, igual que la caja de escribir de la app nueva. Sin esto quedaba «sin contestar»
--    para siempre. Una pregunta de vuelta («¿cuál?») sigue sin contestar.
--
-- Prueba: supabase/tests/the_test_app_tries_the_team_chat.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231214000_the_test_app_tries_the_team_chat.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.team_chat_mode_internal(p_tenant_id uuid)
returns text language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select case when coalesce((select lower(btrim(setting.value)) = 'on'
                               from public.company_settings setting
                              where setting.tenant_id = p_tenant_id and setting.key = 'team_chat_mode' limit 1), false)
                or public.trying_new_things_internal(p_tenant_id) then 'on' else 'off' end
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
  v_mate := public.team_chat_mate_internal(new.conversation_id, new.sender_id);
  if v_mate is null then
    return null;
  end if;
  -- Una versión anterior no cita: lo escrito contesta la más antigua que le espera a esa persona.
  if v_answers is null and coalesce(new.type, 'text') = 'text' and not coalesce(new.metadata ? 'awaits_reply', false) then
    select question.message_id into v_answers from public.team_questions question
     where question.conversation_id = new.conversation_id and question.asked_to = new.sender_id
       and question.answered_at is null and question.dropped_at is null
     order by question.asked_at limit 1;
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
  if public.team_chat_mode_internal(new.tenant_id) = 'on'
     and coalesce(new.metadata ->> 'awaits_reply' = 'true', public.team_asks_internal(v_typed)) then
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
