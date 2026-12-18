-- Vuelta atrás de 20261218201000_automatic_messages_do_not_read_the_chat.sql.
-- Devuelve el disparador de los mensajes a su cuerpo de 20260719210000 (cualquier
-- saliente a nombre de una persona del equipo vuelve a leer el chat, también los
-- automáticos), saca la regla de las dos mediciones del mesón y borra la regla. El
-- cursor que la migración bajó no se vuelve a subir: lo sube la próxima lectura o
-- respuesta, como siempre.

begin;

set local lock_timeout = '3s';

create or replace function public.update_conversation_timestamp()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_sender_is_staff boolean := false;
  v_message_direction text := to_jsonb(new)->>'message_direction';
  v_staff_reply boolean := false;
begin
  if new.sender_id is not null then
    select exists (
      select 1
      from public.user_profiles profile
      where profile.user_id = new.sender_id
        and profile.tenant_id = new.tenant_id
        and coalesce(profile.is_active, true)
    ) into v_sender_is_staff;
  end if;

  v_staff_reply := v_sender_is_staff
    and coalesce(new.type, 'text') <> 'system'
    and coalesce(v_message_direction, 'outbound') <> 'inbound';

  update public.conversations conversation
  set last_message_at = greatest(
        coalesce(conversation.last_message_at, new.created_at),
        new.created_at
      ),
      updated_at = greatest(
        coalesce(conversation.updated_at, new.created_at),
        new.created_at
      ),
      staff_last_read_at = case
        when conversation.type = 'support'
          and v_staff_reply
          and new.message_sequence > coalesce(
            conversation.staff_last_read_message_sequence,
            0
          )
        then new.created_at
        else conversation.staff_last_read_at
      end,
      staff_last_read_message_sequence = case
        when conversation.type = 'support' and v_staff_reply
        then greatest(
          coalesce(conversation.staff_last_read_message_sequence, 0),
          new.message_sequence
        )
        else conversation.staff_last_read_message_sequence
      end
  where conversation.id = new.conversation_id
    and conversation.tenant_id = new.tenant_id;

  if not found then
    raise exception 'Message tenant does not match its parent conversation'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

do $share$
declare
  v_function regprocedure := 'public.counter_work_share_internal(uuid,timestamptz,timestamptz)'::regprocedure;
  v_line text := $l$
       and public.chat_message_written_by_a_person_internal(m.metadata)$l$;
  v_body text := pg_get_functiondef(v_function);
begin
  if position(v_line in v_body) > 0 then
    execute replace(v_body, v_line, '');
  end if;
end;
$share$;

do $cover$
declare
  v_function regprocedure := 'public.counter_cover_waits_internal(uuid,timestamptz,timestamptz)'::regprocedure;
  v_line text := $l$
               and public.chat_message_written_by_a_person_internal(o.metadata)$l$;
  v_previous text := $l$
                        and (p.message_direction = 'inbound'
                             or public.chat_message_written_by_a_person_internal(p.metadata))$l$;
  v_body text := pg_get_functiondef(v_function);
begin
  if position(v_line in v_body) > 0 or position(v_previous in v_body) > 0 then
    execute replace(replace(v_body, v_line, ''), v_previous, '');
  end if;
end;
$cover$;

drop function if exists public.chat_message_written_by_a_person_internal(jsonb);

notify pgrst, 'reload schema';

commit;
