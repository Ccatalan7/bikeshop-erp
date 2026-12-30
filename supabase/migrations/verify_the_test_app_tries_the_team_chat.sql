-- Sólo lectura, después de 20261231214000.
select
  1 / (case when position('trying_new_things_internal' in pg_get_functiondef('public.team_chat_mode_internal(uuid)'::regprocedure)) > 0
    and not has_function_privilege('authenticated', 'public.team_chat_mode_internal(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.team_chat_mode_internal(uuid)', 'execute') then 1 else 0 end) as se_prueba,
  -- Sin el encabezado de la app de prueba, el taller sigue como estaba.
  1 / (case when (select bool_and(public.team_chat_mode_internal(tenant.id) = case when exists (select 1 from public.company_settings setting
        where setting.tenant_id = tenant.id and setting.key = 'team_chat_mode' and lower(btrim(setting.value)) = 'on') then 'on' else 'off' end)
      from public.tenants tenant) then 1 else 0 end) as nadie_mas_lo_ve,
  1 / (case when position('la más antigua que le espera' in pg_get_functiondef('public.team_questions_from_message()'::regprocedure)) > 0 then 1 else 0 end) as se_contesta_sin_citar;
