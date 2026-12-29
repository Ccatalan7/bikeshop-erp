-- 20261231000000 · «Hoy» pesa lo que muestra. Sólo lectura: divide por cero si algo falta.
select proname as de_mas_o_abierta from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and proname in ('agent_today_weight_mode_internal', 'agent_today_asks_internal', 'agent_today_streak_key_internal', 'agent_today_shown_internal',
         'agent_today_points_internal', 'agent_today_weights_internal', 'agent_today_photo_internal', 'agent_today_exam_internal')
   and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute'));

select 1 / (case when count(*) = 8 and not bool_or(has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')) then 1 else 0 end) as ocho_funciones_cerradas
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and proname in ('agent_today_weight_mode_internal', 'agent_today_asks_internal', 'agent_today_streak_key_internal', 'agent_today_shown_internal',
         'agent_today_points_internal', 'agent_today_weights_internal', 'agent_today_photo_internal', 'agent_today_exam_internal');

select 1 / (case when c.relrowsecurity and not has_table_privilege('authenticated', c.oid, 'select') and not has_table_privilege('anon', c.oid, 'select') then 1 else 0 end) as foto_cerrada
  from pg_class c where c.oid = 'public.agent_today_photos'::regclass;

select 1 / (case when count(*) = 1 then 1 else 0 end) as foto_con_politica
  from public.workshop_backup_policy_internal() where table_name = 'agent_today_photos';

-- La lectura de siempre pesa, deja la foto y no cambió su orden ni su permiso.
select 1 / (case when d like '%agent_today_weights_internal(v_tenant, v_actor, v_now, v_rows)%' and d like '%agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights)%'
                  and d like '%n.rank, n.sort_at nulls last, (n.data#>>''{chat,at}'')::timestamptz desc nulls last, n.item_key)%'
                  and has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute') then 1 else 0 end) as la_lista_pesa
  from (select pg_get_functiondef('public.agent_today_v1()'::regprocedure) as d) f;

-- Un saludo automático no pesa; una pregunta por la bici, sí.
select 1 / (case when public.agent_today_asks_internal('Hola! gracias por comunicarte con EMPRESA ¿Cómo te puedo ayudar?') = 0
                  and public.agent_today_asks_internal('¿Está lista la bici?') = 1 and public.agent_today_asks_internal('Voy en camino') = 0.2 then 1 else 0 end) as lee_bien;
