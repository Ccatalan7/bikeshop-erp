-- «Avisar ahora»: un mensaje del equipo que espera a que abra puede llegar ya (R-393).
--
-- El dueño, 2026-12-31, con dos mensajes a un mecánico que decían «Le suena el sábado a las 10:30»: «necesito que le
-- lleguen esos mensajes». Que a los trabajadores les suene sólo en horario es regla suya (2026-12-26) y sigue
-- siendo lo que pasa solo; quien lleva la contabilidad puede decidir que uno salga igual.
--
-- `team_message_notices.now_at` guarda cuándo lo pidió quien lo escribió. Durante los diez minutos que siguen, a esa
-- persona le suenan los mensajes del equipo, no los demás avisos. Pedirlo sale al tiro, sin esperar la pasada de
-- cada minuto, y si ningún aparato contesta la pasada insiste como siempre.
--
-- `team_chat_v1` dice si quien mira puede pedirlo (`ring_now`): sin eso la app no muestra el botón.
--
-- Prueba: supabase/tests/a_message_waits_until_it_can_ring.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231870000_a_waiting_message_can_ring_now.sql
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

alter table public.team_message_notices add column now_at timestamptz;
comment on column public.team_message_notices.now_at is 'Quien lo escribió pidió que sonara sin esperar a que abra.';
create index team_message_notices_ring_now on public.team_message_notices (tenant_id, user_id, now_at) where now_at is not null;

create function public.team_may_ring_now_internal(p_tenant_id uuid, p_user_id uuid)
returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select exists (select from public.user_profiles profile
                  where profile.user_id = p_user_id and profile.tenant_id = p_tenant_id and profile.is_active is not false
                    and public.account_has_permission_internal(profile.role, profile.permissions, 'accounting'))
$$;
revoke all on function public.team_may_ring_now_internal(uuid, uuid) from public, anon, authenticated, service_role;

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

select pg_temp.patch_function('public.notice_devices_internal(uuid,uuid[],text,timestamptz,boolean)', jsonb_build_array(
  jsonb_build_array($a$                 or (p_direct and public.team_person_talking_internal(p_tenant_id, asked.user_id, p_at))))$a$,
                    $b$                 or (p_direct and public.team_person_talking_internal(p_tenant_id, asked.user_id, p_at))
                 or (p_direct and exists (select from public.team_message_notices urgent
                                           where urgent.tenant_id = p_tenant_id and urgent.user_id = asked.user_id
                                             and urgent.now_at > p_at - interval '10 minutes'))))$b$)));

select pg_temp.patch_function('public.team_chat_v1(uuid)', jsonb_build_array(
  jsonb_build_array($a$  return jsonb_build_object('mode', 'on',$a$,
                    $b$  return jsonb_build_object('mode', 'on', 'ring_now', public.team_may_ring_now_internal(shop, me),$b$)));

create function public.team_ring_now_v1(p_message_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
  moment timestamptz := clock_timestamp();
  v_chat uuid;
  v_person record;
  v_told integer := 0;
begin
  if me is null or shop is null or not public.team_may_ring_now_internal(shop, me) then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  select said.conversation_id into v_chat
    from public.messages said
    join public.conversations chat on chat.id = said.conversation_id and chat.tenant_id = said.tenant_id and chat.type = 'internal'
   where said.id = p_message_id and said.tenant_id = shop and said.sender_id = me;
  if v_chat is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  -- Lo mío que espera en ese chat va junto. Dos toques seguidos son un aviso.
  update public.team_message_notices notice
     set now_at = moment, asked = notice.asked + 1, asked_at = moment
    from public.messages said
   where said.id = notice.message_id and said.sender_id = me
     and notice.conversation_id = v_chat and notice.tenant_id = shop and notice.waits
     and notice.rang_at is null and notice.seen_at is null
     and (notice.asked_at is null or notice.asked_at <= moment - interval '1 minute');
  for v_person in
    select notice.user_id, array_agg(notice.message_id order by notice.message_sequence, notice.message_id) as messages
      from public.team_message_notices notice
     where notice.conversation_id = v_chat and notice.tenant_id = shop and notice.now_at = moment
     group by notice.user_id
  loop
    if public.team_message_post_internal(shop, v_person.user_id, v_person.messages) then
      v_told := v_told + 1;
    end if;
  end loop;
  insert into public.work_wakeups (worker) values ('team_messages');
  return jsonb_build_object('told', v_told);
end
$$;
revoke all on function public.team_ring_now_v1(uuid) from public, anon, service_role;
grant execute on function public.team_ring_now_v1(uuid) to authenticated;

commit;
