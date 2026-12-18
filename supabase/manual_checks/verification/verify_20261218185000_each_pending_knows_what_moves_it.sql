-- Verifica 20261218185000_each_pending_knows_what_moves_it.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Cada pendiente sabe qué lo mueve; un reclamo, nada.
select 1 / (public.agent_open_watch_internal('Responder si la rueda sirve', null, null, false) = array['message_in', 'message_out']
            and public.agent_open_watch_internal('COMPRAR ALLEN 4MM USO TALLER', null, null, true) = array['purchase']
            and public.agent_open_watch_internal('Contactar por el reclamo de la cadena', null, null, false) = '{}'::text[])::integer
       as cada_uno_sabe;

-- Las piezas vivas son las que se revisaron.
select 1 / (position('agent_open_check_items' in pg_get_functiondef('public.redeem_agent_open_check(uuid,text)'::regprocedure)) > 0
            and position('answered = true' in pg_get_functiondef('public.finish_agent_open_check(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure)) > 0
            and position('agent_open_items_due_internal' in pg_get_functiondef('public.dispatch_agent_open_checks(uuid,text[],boolean,text)'::regprocedure)) > 0
            and position('agent_open_items_due_internal' in pg_get_functiondef('public.agent_open_due_internal(uuid,text[],boolean)'::regprocedure)) > 0
            and position($$checked.mode = 'on'$$ in pg_get_functiondef('public.agent_today_tasks_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0)::integer
       as piezas_vivas;

-- Responde en todos los talleres con la lectura de chats, y lo que sale tiene sentido.
select 1 / (select count(*) = count(*) filter (where due.n >= 0 and due.n <= due.open_items)
              from (select setting.tenant_id,
                           (select count(*) from public.agent_open_items_due_internal(setting.tenant_id, null, false)) as n,
                           (select count(*) from public.agent_open_items_internal(setting.tenant_id)) as open_items
                      from public.company_settings setting where setting.key = 'chat_review_mode') due)::integer
       as responde;

-- Un reclamo abierto nunca queda por revisar.
select 1 / (not exists (
              select 1
                from public.company_settings setting
                cross join lateral public.agent_open_items_due_internal(setting.tenant_id, null, false) due
                join public.agent_open_items_internal(setting.tenant_id) item on item.item_kind = due.item_kind and item.item_id = due.item_id
               where setting.key = 'chat_review_mode'
                 and lower(item.title) ~ '(reclam|sernac)'))::integer
       as reclamo_quieto;

-- Es interna.
select 1 / (not exists (
              select 1
                from unnest(array['agent_open_watch_internal(text,jsonb,text,boolean)', 'agent_open_evidence_internal(uuid,text)',
                                  'agent_open_evidence_hash_internal(uuid,text)', 'agent_open_items_due_internal(uuid,text[],boolean)',
                                  'agent_open_facts_items_internal(uuid,text,uuid[])']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
            and not has_table_privilege('authenticated', 'public.agent_open_check_items', 'select'))::integer as interna;
