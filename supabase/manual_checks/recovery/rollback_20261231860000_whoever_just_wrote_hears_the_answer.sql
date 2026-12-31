-- Vuelta atrás de 20261231860000: con el taller cerrado, un mensaje del equipo vuelve a esperar a que abra aunque
-- la persona acabe de escribir. No toca datos.
begin;
set local lock_timeout = '3s';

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
  jsonb_build_array($a$                                           where inside.user_id = asked.user_id))
                 or (p_direct and public.team_person_talking_internal(p_tenant_id, asked.user_id, p_at))))$a$,
                    $b$                                           where inside.user_id = asked.user_id))))$b$)));
select pg_temp.patch_function('public.team_people_v1()', jsonb_build_array(
  jsonb_build_array($a$when person.always or closes is not null or person.here or person.talking then 'now'$a$,
                    $b$when person.always or closes is not null or person.here then 'now'$b$),
  jsonb_build_array($a$and closes is null and not person.here and not person.talking then opens end$a$,
                    $b$and closes is null and not person.here then opens end$b$),
  jsonb_build_array($a$ where inside.employee_id = worker.id) as here,
               public.team_person_talking_internal(shop, profile.user_id, moment) as talking,$a$,
                    $b$ where inside.employee_id = worker.id) as here,$b$)));
select pg_temp.patch_function('public.team_message_notices_from_message()', jsonb_build_array(
  jsonb_build_array($a$  if exists (select from public.team_message_notices notice where notice.message_id = new.id and notice.waits)
     or exists (select from public.team_message_notices notice
                 where notice.tenant_id = new.tenant_id and notice.user_id = new.sender_id and notice.waits
                   and notice.rang_at is null and notice.seen_at is null) then$a$,
                    $b$  if exists (select from public.team_message_notices notice where notice.message_id = new.id and notice.waits) then$b$)));
drop function public.team_person_talking_internal(uuid, uuid, timestamptz);

commit;
