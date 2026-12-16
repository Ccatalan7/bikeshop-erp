-- La tabla sigue al chat, y ningún trabajo se cae de «Hoy» (20261217040000).
with taller as (select distinct s.tenant_id from public.company_settings s where s.key = 'chat_review_mode'),
hoy as (
  select taller.tenant_id, l.item
    from taller cross join lateral jsonb_array_elements(public.agent_today_list_internal(taller.tenant_id, null, now())) l(item))
select 1 / case when
      (select bool_and(not has_function_privilege(r, p.oid, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r
         cross join unnest(array['public.chat_review_step_pending_internal(public.mechanic_jobs,text)', 'public.chat_review_is_complaint_internal(jsonb,text)',
           'public.chat_review_named_line_internal(uuid,uuid,text,uuid[])', 'public.chat_review_quoted_message_internal(uuid,uuid[],text)',
           'public.agent_today_ask_internal(uuid,jsonb,text,timestamptz)']) f join pg_proc p on p.oid = f::regprocedure)
    and has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute')
    and has_function_privilege('authenticated', 'public.agent_today_mark_v1(text,text,text,timestamptz,text)', 'execute')
    and has_function_privilege('authenticated', 'public.chat_review_action_command_v1(uuid,uuid,text)', 'execute')
    and not has_function_privilege('anon', 'public.agent_today_v1()', 'execute')
    and has_function_privilege('service_role', 'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'execute')
    and not has_function_privilege('authenticated', 'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'execute')
    and position('cambios' in pg_get_functiondef('public.chat_review_settle_internal(uuid,uuid,uuid)'::regprocedure)) > 0
    and position('dismissed_by = auth.uid()' in pg_get_functiondef('public.agent_today_mark_v1(text,text,text,timestamptz,text)'::regprocedure)) > 0
    -- Con los datos de hoy: la lista se arma, y ningún trabajo sale dos veces.
    and not exists (select 1 from hoy where hoy.item#>>'{data,job,id}' is not null
                     group by hoy.tenant_id, hoy.item#>>'{data,job,id}' having count(*) filter (where hoy.item->>'kind' not in ('ask', 'task')) > 1)
    -- Cada cita va firmada con el mensaje que la dice.
    and not exists (
      select 1 from taller join public.chat_review_actions action on action.tenant_id = taller.tenant_id
        join public.messages said on said.id = (public.chat_review_action_json_internal(action)#>>'{evidence,message_id}')::uuid
       where position(btrim(regexp_replace(public.unaccent(lower(action.quote)), '[^a-z0-9$]+', ' ', 'g'))
                   in btrim(regexp_replace(public.unaccent(lower(coalesce(said.content, ''))), '[^a-z0-9$]+', ' ', 'g'))) = 0
         and exists (select 1 from public.messages other where other.id = any (action.evidence_message_ids)
                      and position(btrim(regexp_replace(public.unaccent(lower(action.quote)), '[^a-z0-9$]+', ' ', 'g'))
                                in btrim(regexp_replace(public.unaccent(lower(coalesce(other.content, ''))), '[^a-z0-9$]+', ' ', 'g'))) > 0))
    -- Todo trabajo activo con alguien que viene hoy está en la lista.
    and not exists (
      select 1 from taller
        join public.customer_visits visit on visit.tenant_id = taller.tenant_id and visit.job_id is not null
        join public.mechanic_jobs job on job.id = visit.job_id and job.tenant_id = taller.tenant_id
       where visit.replaced_at is null and job.deleted_at is null
         and (visit.expected_from at time zone 'America/Santiago')::date = (now() at time zone 'America/Santiago')::date
         and upper(job.status) not in ('ENTREGADO', 'CANCELADO')
         and not exists (select 1 from hoy where hoy.tenant_id = taller.tenant_id and hoy.item#>>'{data,job,id}' = job.id::text))
  then 1 else 0 end as the_table_follows_the_chat;
