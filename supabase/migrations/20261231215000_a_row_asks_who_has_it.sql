-- Preguntar sin llamar (dueño, 2026-12-29): desde una fila de «Hoy» se le pregunta a quien la tiene, le suena en su
-- teléfono y la respuesta queda en la fila, para quien la abra después.
--
-- Es una sola conversación: la pregunta es un mensaje del chat de los dos (`team_questions`, 20261231046000), que dice de
-- qué cosa habla. Aquí sólo se guarda a cuál fila pertenece.
--
-- 1. `today_asks`: qué se preguntó desde qué cosa de «Hoy». La cosa se reconoce por lo que es (`thing.subject`,
--    20261231080000), no por su llave: la misma bici pasa por varias en un día.
-- 2. `today_ask_v1`: pregunta. Crea el chat de los dos si no existe; el mismo envío dos veces es uno.
-- 3. `today_asks_v1`: las de estos días, con su respuesta. Las ve quien ve esa fila; de una que es sólo de quien manda,
--    los dos que hablaron.
-- 4. `today_ask_read_v1`: quien preguntó ya leyó la respuesta y la fila vuelve a su tamaño.
--
-- Con `company_settings.team_chat_mode` (apagado). La app de prueba lo ve (20261231214000).
--
-- Prueba: supabase/tests/a_row_asks_who_has_it.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231215000_a_row_asks_who_has_it.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.today_asks (
  message_id uuid primary key references public.messages(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  subject text not null check (length(subject) between 3 and 240),
  title text not null check (length(title) between 1 and 200),
  -- Quién ve esa fila, como lo dice «Hoy».
  kind text not null,
  audience text not null,
  asked_by uuid not null references auth.users(id) on delete cascade,
  asked_to uuid not null references auth.users(id) on delete cascade,
  asked_at timestamptz not null default clock_timestamp(),
  -- Quien preguntó ya leyó la respuesta.
  read_at timestamptz
);
create index today_asks_recent on public.today_asks (tenant_id, asked_at desc);
create index today_asks_by_chat on public.today_asks (conversation_id);
comment on table public.today_asks is
  'Lo que alguien del equipo le preguntó a otro desde una fila de «Hoy» (20261231215000).';
alter table public.today_asks enable row level security;
revoke all on public.today_asks from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'array[''team_questions'', ''team_message_needs'']';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, 'array[''team_questions'', ''team_message_needs'', ''today_asks'']');
end
$policy$;

create function public.today_asks_internal(p_tenant_id uuid, p_me uuid, p_message_id uuid default null)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'id', ask.message_id, 'subject', ask.subject, 'title', ask.title, 'chat_id', ask.conversation_id, 'at', ask.asked_at,
           'mine', nullif(ask.asked_by = p_me, false), 'for_me', nullif(ask.asked_to = p_me, false),
           'by', ask.asked_by, 'by_name', nullif(split_part(btrim(public.erp_actor_display_name(ask.asked_by, p_tenant_id)), ' ', 1), ''),
           'to', ask.asked_to, 'to_name', nullif(split_part(btrim(public.erp_actor_display_name(ask.asked_to, p_tenant_id)), ' ', 1), ''),
           'words', left(btrim(message.content), 500),
           -- Lo último que dijo de esto: la respuesta o, si no la hay, «Lo reviso» o «¿cuál?».
           'answer', nullif(left(public.team_message_said_internal(answer.type, answer.content, answer.metadata), 500), ''),
           'answer_at', answer.created_at,
           'answered', nullif(question.answered_at is not null, false),
           'dropped', nullif(question.dropped_at is not null, false),
           'rang_at', case when ask.asked_by = p_me then notice.rang_at end,
           'seen_at', case when ask.asked_by = p_me then notice.seen_at end,
           'waits', case when ask.asked_by = p_me then nullif(notice.waits and notice.rang_at is null, false) end,
           'read_at', ask.read_at)) order by ask.asked_at desc), '[]'::jsonb)
    from (select * from public.today_asks recent
           where recent.tenant_id = p_tenant_id and recent.asked_at > now() - interval '14 days'
             and (p_message_id is null or recent.message_id = p_message_id)
             and (p_me in (recent.asked_by, recent.asked_to)
                  or (recent.audience = 'shop' and public.agent_today_kind_reaches_me_internal(p_tenant_id, recent.kind)))
           order by recent.asked_at desc limit 80) ask
    join public.messages message on message.id = ask.message_id
    left join public.team_questions question on question.message_id = ask.message_id
    left join public.team_message_notices notice on notice.message_id = ask.message_id and notice.user_id = ask.asked_to
    left join lateral (
      select said.type, said.content, said.metadata, said.created_at
        from public.messages said
       where said.conversation_id = ask.conversation_id and said.sender_id = ask.asked_to and said.created_at >= ask.asked_at
         and (said.id = question.answer_id or (question.answer_id is null and said.metadata #>> '{reply_to,message_id}' = ask.message_id::text))
       order by said.created_at desc limit 1) answer on true
$$;

create function public.today_asks_v1()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  return jsonb_build_object('mode', 'on', 'asks', public.today_asks_internal(shop, me));
end
$$;

create function public.today_ask_v1(p_id uuid, p_key text, p_to uuid, p_text text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
  v_text text := btrim(coalesce(p_text, ''));
  v_row public.agent_today_items%rowtype;
  v_subject text;
  v_title text;
  v_about jsonb;
  v_chat uuid;
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  if p_id is null or p_to is null or p_to = me or length(v_text) not between 1 and 2000 then
    raise exception 'Pregunta inválida' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('today_ask:' || p_id, 0));
  if exists (select 1 from public.messages message where message.id = p_id) then
    -- El mismo envío, otra vez: ya salió.
    if not exists (select 1 from public.today_asks ask where ask.message_id = p_id and ask.asked_by = me and ask.asked_to = p_to) then
      raise exception 'Ese mensaje es otro' using errcode = '23505';
    end if;
  else
    -- Qué cosa es lo dice la lista que alguien vio, no quien pregunta.
    select * into v_row from public.agent_today_items item
     where item.tenant_id = shop and item.item_key = p_key and item.day > current_date - 14
     order by item.day desc limit 1;
    if v_row.item_key is null
       or not coalesce(v_row.audience = 'shop' or public.agent_today_owner_internal(shop) = me
                       or (select public.can_manage_tenant_accounting(shop)), false)
       or not coalesce(public.agent_today_kind_reaches_me_internal(shop, v_row.kind), false) then
      raise exception 'Esa cosa no está en Hoy' using errcode = 'P0002';
    end if;
    v_subject := coalesce(v_row.snapshot #>> '{thing,subject}', 'job:' || (v_row.snapshot ->> 'job_id'), v_row.item_key);
    v_title := coalesce(nullif(btrim(v_row.snapshot ->> 'title'), ''), 'Pendiente');
    -- Lo que tiene ficha se cita con ella; lo demás, sólo con su nombre.
    v_about := case when v_subject ~ '^(job|web|bike|quote):[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
                      and v_row.kind <> 'order_pay' then
                 jsonb_build_object('kind', case split_part(v_subject, ':', 1) when 'job' then 'workshopJob' when 'web' then 'onlineOrder'
                                                 when 'bike' then 'bike' else 'customerQuote' end, 'id', split_part(v_subject, ':', 2))
               else '{}'::jsonb end || jsonb_build_object('label', left(v_title, 120));
    v_chat := (public.create_staff_internal_conversation(shop, array[p_to], null, false, 'today_ask:' || p_id) ->> 'conversation_id')::uuid;
    insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata)
    values (p_id, v_chat, me, shop, v_text, 'text',
            jsonb_build_object('awaits_reply', true, 'about', v_about, 'today', jsonb_build_object('subject', v_subject)));
    -- Desde una fila siempre se espera respuesta, aunque el disparador haya fallado.
    insert into public.team_questions (message_id, tenant_id, conversation_id, asked_by, asked_to)
    values (p_id, shop, v_chat, me, p_to) on conflict (message_id) do nothing;
    insert into public.today_asks (message_id, tenant_id, conversation_id, subject, title, kind, audience, asked_by, asked_to)
    values (p_id, shop, v_chat, v_subject, left(v_title, 200), v_row.kind, v_row.audience, me, p_to);
  end if;
  return jsonb_build_object('mode', 'on', 'asks', public.today_asks_internal(shop, me));
end
$$;

create function public.today_ask_read_v1(p_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  update public.today_asks ask set read_at = coalesce(ask.read_at, clock_timestamp())
   where ask.message_id = p_id and ask.tenant_id = shop and ask.asked_by = me;
  if not found then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  return jsonb_build_object('mode', 'on', 'asks', public.today_asks_internal(shop, me));
end
$$;

revoke all on function public.today_asks_internal(uuid, uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.today_asks_v1() from public, anon, service_role;
revoke all on function public.today_ask_v1(uuid, text, uuid, text) from public, anon, service_role;
revoke all on function public.today_ask_read_v1(uuid) from public, anon, service_role;
grant execute on function public.today_asks_v1() to authenticated;
grant execute on function public.today_ask_v1(uuid, text, uuid, text) to authenticated;
grant execute on function public.today_ask_read_v1(uuid) to authenticated;
commit;
