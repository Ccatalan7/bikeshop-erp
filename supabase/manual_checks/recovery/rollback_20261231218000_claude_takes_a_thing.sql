-- Vuelta atrás de 20261231218000: Claude deja de tomar cosas de «Hoy». Lo que una persona ya aprobó sigue en su trabajo.
-- La app sigue sirviendo: sin la clave `taken` no ofrece pasarle nada.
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

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($new$      -- Lo que se le pasó a Claude, y si se le puede pasar (20261231218000).
      || public.today_claude_internal(v_tenant, v_now)
$new$, '')));
select pg_temp.patch_function('public.workshop_backup_policy_internal()', jsonb_build_array(
  jsonb_build_array($new$
    ('Lo que Claude dejó armado en «Hoy» se vuelve a pedir; lo aprobado ya es del trabajo o del chat.',
       array['today_claude_work']),$new$, '')));

create or replace function public.chat_reply_proposal_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(setting.value)) from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'chat_reply_proposal_mode'), 'off') = 'on'
$$;

create or replace function public.chat_reply_propose_v1(p_conversation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_chat public.conversations%rowtype;
  v_wait record;
  v_span record;
  v_reply public.chat_after_hours_replies%rowtype;
  v_none constant jsonb := '{"state": "none"}'::jsonb;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'chat_reply_forbidden';
  end if;
  select chat.* into v_chat from public.conversations chat where chat.id = p_conversation_id and chat.tenant_id = v_tenant;
  if not found or not public.messaging_can_read_conversation_messages(v_chat.id) then
    raise exception using errcode = 'P0002', message = 'chat_reply_not_found';
  end if;
  if v_chat.channel not in ('whatsapp', 'instagram') or v_chat.counterparty_type is distinct from 'customer'
     or not public.chat_reply_proposal_on_internal(v_tenant)
     or not exists (select 1 from public.chat_after_hours_runtime runtime where runtime.singleton and runtime.enabled and runtime.endpoint is not null) then
    return v_none;
  end if;
  select waiting.* into v_wait from public.chat_reply_waiting_internal(v_tenant, v_chat.id, now()) waiting;
  if v_wait.last_id is null then return v_none; end if;

  -- Dos personas que la abren a la vez piden la misma.
  perform pg_advisory_xact_lock(hashtextextended('chat-reply:' || v_chat.id::text, 0));
  select reply.* into v_reply from public.chat_after_hours_replies reply
   where reply.tenant_id = v_tenant and reply.conversation_id = v_chat.id and reply.for_team
     and reply.to_sequence = v_wait.to_sequence and reply.created_at > now() - interval '12 hours'
   order by reply.created_at desc limit 1;
  if found then return public.chat_reply_proposal_json_internal(v_reply); end if;
  -- Unas ocho al día es lo normal: esto corta un error que las pida sin parar.
  if (select count(*) from public.chat_after_hours_replies reply
       where reply.tenant_id = v_tenant and reply.for_team and reply.created_at > now() - interval '24 hours') >= 60 then
    return v_none;
  end if;

  select span.* into v_span from public.chat_after_hours_stretch_internal(v_tenant, now()) span;
  insert into public.chat_after_hours_replies (
    tenant_id, conversation_id, channel, mode, replay, for_team, asked_by, as_of, closed_from, opens_at,
    from_sequence, to_sequence, trigger_message_id, state, while_open)
  values (
    v_tenant, v_chat.id, v_chat.channel, 'shadow', true, true, auth.uid(), now(),
    case when coalesce(v_span.is_open, true) then v_wait.first_at else v_span.closed_from end, v_span.opens_at,
    v_wait.from_sequence, v_wait.to_sequence, v_wait.last_id, 'dispatched', coalesce(v_span.is_open, true))
  returning * into v_reply;
  if not public.chat_after_hours_dispatch_internal(v_reply.id) then
    update public.chat_after_hours_replies reply set state = 'failed', error_code = 'sin_configuracion', finished_at = now() where reply.id = v_reply.id;
  end if;
  select reply.* into v_reply from public.chat_after_hours_replies reply where reply.id = v_reply.id;
  return public.chat_reply_proposal_json_internal(v_reply);
end;
$$;

drop trigger today_claude_reply_done on public.chat_after_hours_replies;
drop function public.today_claude_reply_done_internal();
drop function public.today_claude_take_v1(jsonb);
drop function public.today_claude_drop_v1(uuid[]);
drop function public.today_claude_quote_add_v1(uuid, integer[]);
drop function public.today_claude_quote_undo_v1(uuid);
drop function public.today_claude_redeem_v1(uuid, text);
drop function public.today_claude_finish_v1(uuid, text, jsonb, text, numeric);
drop function public.today_claude_internal(uuid, timestamptz);
drop function public.today_claude_works_internal(uuid, timestamptz);
drop function public.today_claude_dispatch_internal(uuid);
drop function public.today_claude_quote_context_internal(uuid, uuid, text);
drop function public.today_claude_quote_refusal_internal(uuid, uuid, text);
drop function public.today_claude_reply_refusal_internal(uuid, uuid);
drop function public.today_claude_on_internal(uuid);
drop function public.chat_reply_ask_internal(uuid, uuid, uuid);
drop table public.today_claude_work;
delete from public.claude_model_changes where route = 'today_prepare';
delete from public.claude_model_routes where route = 'today_prepare';

notify pgrst, 'reload schema';

commit;
