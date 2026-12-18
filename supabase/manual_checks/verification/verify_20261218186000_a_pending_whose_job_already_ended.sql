-- Verifica 20261218186000_a_pending_whose_job_already_ended.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Una tarea suelta que espera algo de un trabajo lo busca por el nombre de la bici.
select 1 / ('named_job' = any (public.agent_open_watch_internal('Hacer el trabajo de la Phoenix 04D', null, null, true)))::integer
       as suelta_busca_su_trabajo;

-- Las piezas vivas son las que se revisaron.
select 1 / (position('purchase_invoice_lines' in pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure)) > 0
            and position($$'FINALIZADO', 'ENTREGADO'$$ in pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure)) > 0
            and position('listed.evidence_hash is distinct from' in pg_get_functiondef('public.agent_open_apply_internal(uuid)'::regprocedure)) > 0)::integer
       as piezas_vivas;

-- Responde en todos los talleres con la lectura de chats.
select 1 / (select count(*) = count(*) filter (where due.n >= 0)
              from (select (select count(*) from public.agent_open_items_due_internal(setting.tenant_id, null, false)) as n
                      from public.company_settings setting where setting.key = 'chat_review_mode') due)::integer
       as responde;

-- Sigue siendo interna.
select 1 / (not exists (
              select 1
                from unnest(array['agent_open_watch_internal(text,jsonb,text,boolean)', 'agent_open_evidence_internal(uuid,text)']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')))::integer as interna;
