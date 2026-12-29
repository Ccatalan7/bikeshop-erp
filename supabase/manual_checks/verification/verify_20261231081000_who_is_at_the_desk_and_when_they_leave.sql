-- 20261231081000 · Quién está frente al computador y a qué hora se va. Sólo lectura: divide por cero si algo falta.
select 1 / (case when d like '%shop_person_at_internal(p_tenant_id, p_actor, p_now, false)%' and d like '%''leaves'', free.leaves_at%' then 1 else 0 end) as el_equipo_lo_dice
  from (select pg_get_functiondef('public.agent_today_team_internal(uuid, uuid, timestamptz)'::regprocedure) as d) f;
select 1 / (case when not has_function_privilege('authenticated', 'public.agent_today_team_internal(uuid, uuid, timestamptz)', 'execute') then 1 else 0 end) as sigue_cerrada;
select 1 / (case when count(*) = 0 then 1 else 0 end) as sigue_apagado from public.tenants t where public.today_handoff_mode_internal(t.id) = 'on';
-- En un taller de verdad contesta sin caerse.
select 1 / (case when bool_and(jsonb_typeof(public.agent_today_team_internal(t.id, null, now())->'people') = 'array') then 1 else 0 end) as responde from public.tenants t where t.is_active;
