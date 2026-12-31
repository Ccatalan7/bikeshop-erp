-- El aviso de un compañero lo nombra como el chat de la app (R-354).
--
-- La cuenta con que se entra en el computador no tiene ficha de trabajo: en la app se llama como se puso en su perfil
-- (`get_erp_chat_principal_directory`), y el aviso tomaba el nombre de su cuenta de Google o el de su ficha de cliente. En el
-- teléfono del dueño salió «Usuario» (2026-12-30).
--
-- `team_member_name_internal` contesta como ese directorio. `erp_actor_display_name` queda igual: firma los cambios, y ahí la
-- letra de esa cuenta no puede ser la de otra persona.
--
-- Prueba: supabase/tests/a_chat_notice_says_what_is_unread.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231500000_a_team_chat_is_named_as_in_the_app.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '30s';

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

create function public.team_member_name_internal(p_user_id uuid, p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select coalesce(nullif(btrim(coalesce(worker.first_name, '') || ' ' || coalesce(worker.last_name, '')), ''),
                  nullif(btrim(account.raw_user_meta_data->>'display_name'), ''),
                  nullif(btrim(account.raw_user_meta_data->>'full_name'), ''),
                  nullif(btrim(account.raw_user_meta_data->>'name'), ''))
    from public.user_profiles profile
    join auth.users account on account.id = profile.user_id
    left join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = profile.tenant_id
   where profile.user_id = p_user_id and profile.tenant_id = p_tenant_id
   limit 1
$$;
comment on function public.team_member_name_internal(uuid, uuid) is
  'Cómo se llama alguien del equipo en un chat: su ficha de trabajo o, sin ella, el nombre que la cuenta se puso en el ERP (20261231500000).';
revoke all on function public.team_member_name_internal(uuid, uuid) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.chat_notice_v1(uuid, uuid[])'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$                  else concat_ws(' · ', supplier.name, supplier.person) end,$a$,
                    $b$                  when told.type = 'internal' then public.team_member_name_internal(told.sender_id, told.tenant_id)
                  else concat_ws(' · ', supplier.name, supplier.person) end,$b$),
  jsonb_build_array($a$case when told.type = 'internal' then public.erp_actor_display_name(unread.sender_id, told.tenant_id) end,$a$,
                    $b$case when told.type = 'internal' then public.team_member_name_internal(unread.sender_id, told.tenant_id) end,$b$)));

commit;
