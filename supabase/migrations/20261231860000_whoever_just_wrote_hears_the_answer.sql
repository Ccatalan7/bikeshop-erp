-- A quien acaba de escribir le suena la respuesta (R-393).
--
-- Con el taller cerrado, a quien no lleva la contabilidad un mensaje del equipo le sonaba al abrir. El 31 de
-- diciembre un mecánico contestó desde su casa a las 19:11 y la respuesta, de las 19:18, iba a sonarle el sábado
-- a las 10:30: ni sonido ni aviso, con la persona ahí esperando.
--
-- Ahora quien escribió en un chat del equipo durante la última hora está ahí, y lo que le contesten le suena. Es
-- sólo para los mensajes del equipo (`p_direct`): los demás avisos siguen esperando a que abra. Al escribir, además,
-- le suena lo que ya le esperaba.
--
-- Una consulta por persona a sus chats del equipo, que son pocos, con el índice (conversation_id, created_at).
--
-- Prueba: supabase/tests/a_message_waits_until_it_can_ring.sql y who_hears_a_message.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231860000_whoever_just_wrote_hears_the_answer.sql
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

create function public.team_person_talking_internal(p_tenant_id uuid, p_user_id uuid, p_at timestamptz)
returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select exists (
    select from public.conversation_participants member
      join public.conversations chat on chat.id = member.conversation_id and chat.tenant_id = member.tenant_id and chat.type = 'internal'
      join public.messages said on said.conversation_id = chat.id and said.tenant_id = chat.tenant_id
     where member.user_id = p_user_id and member.tenant_id = p_tenant_id
       and said.sender_id = p_user_id and said.type is distinct from 'system'
       and said.created_at > p_at - interval '1 hour')
$$;
revoke all on function public.team_person_talking_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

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
  jsonb_build_array($a$                                           where inside.user_id = asked.user_id))))$a$,
                    $b$                                           where inside.user_id = asked.user_id))
                 or (p_direct and public.team_person_talking_internal(p_tenant_id, asked.user_id, p_at))))$b$)));

-- Quien escribe lo lee igual: «le suena» es ahora.
select pg_temp.patch_function('public.team_people_v1()', jsonb_build_array(
  jsonb_build_array($a$when person.always or closes is not null or person.here then 'now'$a$,
                    $b$when person.always or closes is not null or person.here or person.talking then 'now'$b$),
  jsonb_build_array($a$and closes is null and not person.here then opens end$a$,
                    $b$and closes is null and not person.here and not person.talking then opens end$b$),
  jsonb_build_array($a$ where inside.employee_id = worker.id) as here,$a$,
                    $b$ where inside.employee_id = worker.id) as here,
               public.team_person_talking_internal(shop, profile.user_id, moment) as talking,$b$)));

-- Al escribir, lo que le esperaba a quien escribe puede sonarle: se mira al tiro.
select pg_temp.patch_function('public.team_message_notices_from_message()', jsonb_build_array(
  jsonb_build_array($a$  if exists (select from public.team_message_notices notice where notice.message_id = new.id and notice.waits) then$a$,
                    $b$  if exists (select from public.team_message_notices notice where notice.message_id = new.id and notice.waits)
     or exists (select from public.team_message_notices notice
                 where notice.tenant_id = new.tenant_id and notice.user_id = new.sender_id and notice.waits
                   and notice.rang_at is null and notice.seen_at is null) then$b$)));

-- Lo que hoy espera a alguien que está conversando sale en la próxima pasada.
insert into public.work_wakeups (worker) values ('team_messages');

commit;
