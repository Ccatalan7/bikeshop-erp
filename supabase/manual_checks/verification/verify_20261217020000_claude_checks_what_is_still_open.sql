-- Lo pendiente se vuelve a mirar (20261217020000).
select 1 / case when (select bool_and(c.relrowsecurity) and count(*) = 2 from pg_class c where c.oid in ('public.agent_open_checks'::regclass, 'public.agent_open_verdicts'::regclass))
    and not exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) a,
          unnest(array['public.agent_open_checks', 'public.agent_open_verdicts']) t where has_table_privilege(r, t, a))
    -- La app sólo puede volver a abrir, y la función sólo canjear y entregar.
    and (select string_agg(p.proname || ':' || r, ',' order by r, p.proname) from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
          where p.pronamespace = 'public'::regnamespace and p.proname like '%agent_open%' and has_function_privilege(r, p.oid, 'execute'))
        = 'agent_open_reopen_v1:authenticated,finish_agent_open_check:service_role,redeem_agent_open_check:service_role'
    and position('no_llego' in pg_get_functiondef('public.chat_review_message_json_internal(public.messages)'::regprocedure)) > 0
    and position('agent_open_checks' in pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure)) > 0
    and exists (select 1 from cron.job where jobname = 'vinabike_agent_open_checks' and active)
    -- Los hechos de cada pendiente real se arman sin error.
    and not exists (
      select 1 from (select distinct s.tenant_id from public.company_settings s where s.key = 'chat_review_mode') t
       cross join lateral (select distinct item.subject from public.agent_open_items_internal(t.tenant_id) item) pending
       where public.agent_open_facts_internal(t.tenant_id, pending.subject)->'pendientes' is null)
  then 1 else 0 end as claude_checks_what_is_still_open;
