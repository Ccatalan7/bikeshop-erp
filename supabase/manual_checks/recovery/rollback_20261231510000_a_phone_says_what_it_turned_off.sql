-- Vuelta atrás de 20261231510000_a_phone_says_what_it_turned_off.sql.
--
-- Antes: que nadie tenga la app que manda `turned_off` (1.30.0 en adelante). Sin la columna, esa app no se anota y no le suena nada: con ella
-- publicada, esta vuelta atrás deja la columna y saca sólo lo demás.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$    from people join public.user_fcm_tokens token on token.user_id = people.user_id
   -- Lo que se apagó en ese teléfono.
   where not token.turned_off && array['all', case when p_direct or p_route ~ '^/chat([/?]|$)' then 'messages'
                                                   when p_route ~ '^/mail([/?]|$)' then 'email' else 'all' end]
$b$,
                    $a$    from people join public.user_fcm_tokens token on token.user_id = people.user_id
$a$)));

select pg_temp.patch_function('public.staff_phones_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$   where token.device_type in ('android', 'ios') and nullif(btrim(token.device_name), '') is not null
     and 'all' <> all (token.turned_off)
$b$,
                    $a$   where token.device_type in ('android', 'ios') and nullif(btrim(token.device_name), '') is not null
$a$)));

select pg_temp.patch_function('public.team_message_plan_internal(timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$exists (select from public.user_fcm_tokens token where token.user_id = waiting.user_id
                    and not token.turned_off && array['all', 'messages'])$b$,
                    $a$exists (select from public.user_fcm_tokens token where token.user_id = waiting.user_id)$a$)));

select pg_temp.patch_function('public.team_people_v1()'::regprocedure, jsonb_build_array(
  jsonb_build_array($b$                              and refused.told_status between 400 and 428)
           and not exists (select from public.user_fcm_tokens quiet
                            where quiet.user_id = rung.user_id and btrim(quiet.device_name) = rung.name and quiet.updated_at = rung.seen_at
                              and 'messages' = any (quiet.turned_off))
$b$,
                    $a$                              and refused.told_status between 400 and 428)
$a$),
  jsonb_build_array($b$        select said.phone_name, said.state
          from (select told.phone_name, told.state, told.seen_at from public.staff_browser_notices told
                 where told.user_id = person.user_id and told.tenant_id = shop and told.state <> 'on'
                union all
                select btrim(quiet.device_name), 'off', quiet.updated_at from public.user_fcm_tokens quiet
                 where quiet.user_id = person.user_id and nullif(btrim(quiet.device_name), '') is not null
                   and quiet.turned_off && array['all', 'messages']) said
         where said.seen_at > moment - interval '45 days'
$b$,
                    $a$        select said.phone_name, said.state from public.staff_browser_notices said
         where said.user_id = person.user_id and said.tenant_id = shop and said.state <> 'on'
           and said.seen_at > moment - interval '45 days'
$a$)));


drop trigger if exists work_wake_team_messages_turned_on on public.user_fcm_tokens;
-- Sólo si ninguna app publicada la manda:
-- alter table public.user_fcm_tokens drop column turned_off;

commit;
