-- El precio que ya decidió una persona (20261217050000).
select 1 / case when position('changed_since' in pg_get_functiondef('public.chat_review_task_done_reason_internal(public.chat_review_actions)'::regprocedure)) > 0
    and (select bool_and(not has_function_privilege(r, 'public.chat_review_task_done_reason_internal(public.chat_review_actions)', 'execute')) from unnest(array['anon', 'authenticated']) r)
    -- Ninguna propuesta abierta pide un precio para una línea que ya tiene otro, salvo las que la próxima pasada cierra.
    and not exists (
      select 1 from public.chat_review_actions action
       cross join lateral jsonb_array_elements(action.payload->'cambios') change
        join public.mechanic_job_items item on item.id = (change->>'linea')::uuid and item.tenant_id = action.tenant_id
       where action.state = 'proposed' and jsonb_array_length(action.payload->'cambios') = 1
         and abs(item.unit_price - (change->>'antes')::numeric) >= 1
         and public.chat_review_task_done_reason_internal(action) is null)
    -- La lista se arma, y cada tarea que se da por hecha trae su dato.
    and not exists (
      select 1 from (select distinct s.tenant_id from public.company_settings s where s.key = 'chat_review_mode') taller
       cross join lateral jsonb_array_elements(public.agent_today_list_internal(taller.tenant_id, null, now())) l(item)
       where l.item->>'kind' = 'source_down' or (l.item#>'{data,task}' ? 'seen' and l.item#>>'{data,task,seen,proof}' is null))
  then 1 else 0 end as a_price_somebody_already_decided;
