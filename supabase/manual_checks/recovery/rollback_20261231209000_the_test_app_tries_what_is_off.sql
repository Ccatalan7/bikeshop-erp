begin;
create or replace function public.today_handoff_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select case when exists (select 1 from public.company_settings s
    where s.tenant_id = p_tenant_id and s.key = 'today_handoff_mode' and lower(btrim(s.value)) = 'on') then 'on' else 'off' end
$$;
drop function if exists public.trying_new_things_internal(uuid);
commit;
