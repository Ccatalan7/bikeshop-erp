-- Después de 20261218014800: el conteo va entre las primeras de «Con calma». Sólo lee.
select 1 / (case when not exists (
    select 1 from public.tenants t
      cross join lateral public.agent_today_counts_internal(t.id, null, now()) c
     where c.rank <> 8 or c.grp <> 'calm' or c.audience <> 'shop') then 1 else 0 end) as se_ve_al_abrir;

select 1 / (case when not has_function_privilege('authenticated', 'public.agent_today_counts_internal(uuid, uuid, timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.agent_today_counts_internal(uuid, uuid, timestamptz)', 'execute') then 1 else 0 end) as sigue_interna;
