-- Vuelta atrás de 20261231500000: el aviso de un compañero vuelve a tomar su nombre de `erp_actor_display_name`.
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

select pg_temp.patch_function('public.chat_notice_v1(uuid, uuid[])'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$                  when told.type = 'internal' then public.team_member_name_internal(told.sender_id, told.tenant_id)
$a$, ''),
  jsonb_build_array($a$public.team_member_name_internal(unread.sender_id, told.tenant_id)$a$, $b$public.erp_actor_display_name(unread.sender_id, told.tenant_id)$b$)));
drop function public.team_member_name_internal(uuid, uuid);
commit;
