-- Vuelta atrás de 20261231870000: se va «Avisar ahora». La app deja de mostrarlo sola, porque `team_chat_v1` ya no
-- dice `ring_now`. Se pierde sólo cuándo se pidió.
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

select pg_temp.patch_function('public.team_chat_v1(uuid)', jsonb_build_array(
  jsonb_build_array($a$ 'ring_now', public.team_may_ring_now_internal(shop, me),$a$, '')));
select pg_temp.patch_function('public.notice_devices_internal(uuid,uuid[],text,timestamptz,boolean)', jsonb_build_array(
  jsonb_build_array($a$
                 or (p_direct and exists (select from public.team_message_notices urgent
                                           where urgent.tenant_id = p_tenant_id and urgent.user_id = asked.user_id
                                             and urgent.now_at > p_at - interval '10 minutes'))))$a$, '))')));
drop function public.team_ring_now_v1(uuid);
drop function public.team_may_ring_now_internal(uuid, uuid);
drop index public.team_message_notices_ring_now;
alter table public.team_message_notices drop column now_at;

commit;
