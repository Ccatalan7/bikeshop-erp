-- Verifica 20261218180000_what_was_done_elsewhere_leaves_today.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- «Escuchar los audios y responderle» se cierra con la respuesta, aunque el detalle dude.
select 1 / (public.chat_review_task_closes_with_internal(
              '{"tarea_titulo": "Escuchar los audios y responderle", "tarea_detalle": "ver si es un reclamo"}') = 'reply'
            and public.chat_review_task_closes_with_internal('{"tarea_titulo": "Comprar el repuesto y responderle"}') = 'person')::integer
       as audios_con_respuesta;

-- Un reclamo sigue siendo de una persona, también si sólo lo dice el cliente.
select 1 / (public.chat_review_is_complaint_internal('{"tarea_titulo": "Responder si tiene arreglo"}', 'quiero hacer un reclamo')
            and not public.chat_review_is_complaint_internal('{"tarea_titulo": "Escuchar los audios", "tarea_detalle": "ver si es un reclamo"}', null))::integer
       as reclamo_y_duda;

-- Lo que era trabajo sobre la bici; la plata y corregir la ficha no.
select 1 / (public.agent_task_moot_after_delivery_internal('Mirar el freno de adelante antes de entregar la bici')
            and public.agent_task_moot_after_delivery_internal('Sumar los patines de freno al trabajo')
            and not public.agent_task_moot_after_delivery_internal('Revisar el pago del trabajo')
            and not public.agent_task_moot_after_delivery_internal('Corregir el modelo de la bici en el ERP'))::integer
       as trabajo_sobre_la_bici;

-- Las piezas vivas son las que se revisaron.
select 1 / (position('not v_seen.by_claude' in pg_get_functiondef('public.agent_open_apply_internal(uuid)'::regprocedure)) = 0
            and position('agent_item_reopened_internal' in pg_get_functiondef('public.agent_open_apply_internal(uuid)'::regprocedure)) > 0
            and position('agent_item_reopened_internal' in pg_get_functiondef('public.chat_review_settle_action_internal(uuid)'::regprocedure)) > 0
            and position($$when v_reason = 'moot_delivered' then 'cancelled'$$ in pg_get_functiondef('public.chat_review_settle_action_internal(uuid)'::regprocedure)) > 0
            and position('moot_delivered' in pg_get_functiondef('public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure)) > 0
            and position('smart_task_settle_moot_internal' in pg_get_functiondef('public.chat_review_settle_internal(uuid,uuid,uuid)'::regprocedure)) > 0)::integer
       as piezas_vivas;

-- Ninguna tarea que Claude escribió para un trabajo sigue abierta con la bici ya entregada.
select 1 / (not exists (
              select 1
                from public.smart_tasks task
               where task.status = 'pending' and task.task_kind = 'task' and task.visibility <> 'private'
                 and task.created_by is null and task.linked_job_id is not null
                 and not exists (select 1 from public.chat_review_actions source
                                  where source.tenant_id = task.tenant_id and source.state = 'applied'
                                    and source.result->>'task_id' = task.id::text)
                 and public.agent_task_moot_after_delivery_internal(task.title)
                 and lower(concat_ws(' ', task.title, task.description)) !~ '(reclam|sernac|devoluci|reembols|garant)'
                 and not public.agent_item_reopened_internal(task.tenant_id, null, task.id)
                 and exists (select 1 from public.mechanic_job_delivery_events event
                              where event.tenant_id = task.tenant_id and event.job_id = task.linked_job_id
                                and event.event_kind = 'delivered' and event.occurred_at > task.created_at)))::integer
       as nada_para_una_bici_entregada;

-- «Hoy» responde en todos los talleres activos.
select 1 / (select count(*) = count(*) filter (where answered)
              from (select tenant.id, (select count(*) >= 0 from public.agent_open_items_internal(tenant.id)) as answered
                      from public.tenants tenant where tenant.is_active) t)::integer
       as hoy_responde;

-- Es interna.
select 1 / (not exists (
              select 1
                from unnest(array['agent_item_reopened_internal(uuid,uuid,uuid)', 'agent_task_moot_after_delivery_internal(text)',
                                  'smart_task_settle_moot_internal(uuid,uuid)']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
            and not exists (
              select 1
                from unnest(array['chat_review_is_complaint_internal(jsonb,text)', 'chat_review_task_closes_with_internal(jsonb)',
                                  'agent_open_apply_internal(uuid)']) f
                cross join unnest(array['anon', 'authenticated']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')))::integer as interna;
