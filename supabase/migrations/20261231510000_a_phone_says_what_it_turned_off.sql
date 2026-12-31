-- Lo que alguien apaga en Configuración vale también con la app cerrada (R-357).
--
-- «Activar notificaciones», «Mensajes» y «Correo» se guardaban sólo en el teléfono y los miraba sólo la app abierta: con ella cerrada
-- llegaba todo igual. Además quien le escribía a esa persona leía «le suena».
--
-- El teléfono lo dice al anotarse (`user_fcm_tokens.turned_off`), y la base lo deja fuera donde ya decide a quién le suena:
-- 1. `notice_devices_internal`: de qué es un aviso lo dice la pantalla que abre (`/chat`, `/mail`). Un mensaje del equipo ya se
--    distinguía.
-- 2. `staff_phones_internal`: con todo apagado no es un teléfono al que se le pueda mandar una tarea.
-- 3. `team_people_v1`: con los mensajes apagados, «no le suena», y dónde.
-- 4. `team_message_plan_internal`: su mensaje espera sin hora, y al encenderlos se despierta la pasada.
--
-- «Entrar con el teléfono» (`shop_sign_in_push_v1`) queda igual: lo pide la misma persona, parada frente al computador.
--
-- Prueba: supabase/tests/a_phone_says_what_it_turned_off.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231510000_a_phone_says_what_it_turned_off.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '30s';

alter table public.user_fcm_tokens
  add column turned_off text[] not null default '{}' check (turned_off <@ array['all', 'messages', 'email']);
comment on column public.user_fcm_tokens.turned_off is
  'Lo que la persona apagó en la Configuración de ese teléfono: todo, los mensajes o el correo (20261231510000).';

-- Lo que esperaba suena al encenderlos, igual que con un teléfono nuevo.
create trigger work_wake_team_messages_turned_on after update of turned_off on public.user_fcm_tokens
  for each row when (old.turned_off is distinct from new.turned_off) execute function public.work_wake_from_row('team_messages');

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
  jsonb_build_array($a$    from people join public.user_fcm_tokens token on token.user_id = people.user_id
$a$, $b$    from people join public.user_fcm_tokens token on token.user_id = people.user_id
   -- Lo que se apagó en ese teléfono.
   where not token.turned_off && array['all', case when p_direct or p_route ~ '^/chat([/?]|$)' then 'messages'
                                                   when p_route ~ '^/mail([/?]|$)' then 'email' else 'all' end]
$b$)));

select pg_temp.patch_function('public.staff_phones_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$   where token.device_type in ('android', 'ios') and nullif(btrim(token.device_name), '') is not null
$a$, $b$   where token.device_type in ('android', 'ios') and nullif(btrim(token.device_name), '') is not null
     and 'all' <> all (token.turned_off)
$b$)));

select pg_temp.patch_function('public.team_message_plan_internal(timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$exists (select from public.user_fcm_tokens token where token.user_id = waiting.user_id)$a$,
                    $b$exists (select from public.user_fcm_tokens token where token.user_id = waiting.user_id
                    and not token.turned_off && array['all', 'messages'])$b$)));

select pg_temp.patch_function('public.team_people_v1()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$                              and refused.told_status between 400 and 428)
$a$, $b$                              and refused.told_status between 400 and 428)
           and not exists (select from public.user_fcm_tokens quiet
                            where quiet.user_id = rung.user_id and btrim(quiet.device_name) = rung.name and quiet.updated_at = rung.seen_at
                              and 'messages' = any (quiet.turned_off))
$b$),
  jsonb_build_array($a$        select said.phone_name, said.state from public.staff_browser_notices said
         where said.user_id = person.user_id and said.tenant_id = shop and said.state <> 'on'
           and said.seen_at > moment - interval '45 days'
$a$, $b$        select said.phone_name, said.state
          from (select told.phone_name, told.state, told.seen_at from public.staff_browser_notices told
                 where told.user_id = person.user_id and told.tenant_id = shop and told.state <> 'on'
                union all
                select btrim(quiet.device_name), 'off', quiet.updated_at from public.user_fcm_tokens quiet
                 where quiet.user_id = person.user_id and nullif(btrim(quiet.device_name), '') is not null
                   and quiet.turned_off && array['all', 'messages']) said
         where said.seen_at > moment - interval '45 days'
$b$)));

commit;
