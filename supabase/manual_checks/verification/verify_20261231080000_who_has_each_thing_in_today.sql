-- 20261231080000 · Quién tiene cada cosa de «Hoy». Sólo lectura: divide por cero si algo falta.
select 1 / (case when count(*) = 8 and count(*) filter (where has_function_privilege('authenticated', p.oid, 'execute')) = 2
                  and not bool_or(has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute')) then 1 else 0 end) as ocho_funciones_dos_abiertas
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('today_handoff_mode_internal', 'agent_today_thing_internal', 'agent_today_held_internal', 'agent_today_settle_held_internal',
         'agent_today_kind_reaches_internal', 'agent_today_team_internal', 'agent_today_assign_v1', 'agent_today_unassign_v1');

select 1 / (case when count(*) = 2 and bool_and(c.relrowsecurity) and not bool_or(has_table_privilege('authenticated', c.oid, 'select') or has_table_privilege('anon', c.oid, 'select')
                  or has_table_privilege('authenticated', c.oid, 'insert')) then 1 else 0 end) as dos_tablas_cerradas
  from pg_class c where c.oid in ('public.agent_today_handoffs'::regclass, 'public.agent_today_assignments'::regclass);

select 1 / (case when count(*) = 2 then 1 else 0 end) as con_politica_de_respaldo
  from public.workshop_backup_policy_internal() where table_name in ('agent_today_handoffs', 'agent_today_assignments');

select 1 / (case when count(*) = 2 then 1 else 0 end) as avisan_en_vivo
  from pg_trigger t where t.tgrelid = 'public.agent_today_assignments'::regclass and t.tgname in ('table_changes_broadcast_insert', 'table_changes_broadcast_update');

-- La lectura de siempre pasa por aquí y nadie más ganó permiso.
select 1 / (case when pg_get_functiondef('public.agent_today_rows_internal(uuid, uuid, timestamptz)'::regprocedure) like '%agent_today_held_internal(p_tenant_id, p_now%'
                  and pg_get_functiondef('public.agent_today_v1()'::regprocedure) like '%agent_today_settle_held_internal(v_tenant, v_now, v_rows)%'
                  and pg_get_functiondef('public.agent_today_v1()'::regprocedure) like '%agent_today_team_internal(v_tenant, v_actor, v_now)%'
                  and pg_get_functiondef('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)'::regprocedure) like '%{assignee,user_id}'' = p_actor::text%'
                  and has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute')
                  and not has_function_privilege('authenticated', 'public.agent_today_rows_internal(uuid, uuid, timestamptz)', 'execute') then 1 else 0 end) as la_lista_dice_de_quien_es;

-- Apagado en todos los talleres.
select 1 / (case when count(*) = 0 then 1 else 0 end) as apagado
  from public.tenants t where public.today_handoff_mode_internal(t.id) = 'on';

-- La misma bici, la misma cosa.
select 1 / (case when public.agent_today_thing_internal('job:J:reply:88', 'job_reply', 'first', '{"job": {"id": "J", "stage": "taller", "step": "finish", "status": "EN_CURSO"}}')
                    = '{"subject": "job:J", "work": "reply", "base": "fix", "turn": true}'::jsonb then 1 else 0 end) as la_cosa;
