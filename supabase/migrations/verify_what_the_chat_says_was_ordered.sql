-- Lectura de 20261231710000: «ya se pidió» se lee en un solo lugar, lo confirma una persona, y sin su interruptor nadie lo ve.
select 1 / (case when count(*) = 0 then 1 else 0 end) as son_de_adentro
  from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
 where p.pronamespace = 'public'::regnamespace and p.proname like 'chat\_part\_ordered\_%' and has_function_privilege(r, p.oid, 'execute');
select 1 / (case when count(*) = 8 then 1 else 0 end) as estan_todas
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'chat\_part\_ordered\_%';
select 1 / (case when count(*) = 14 then 1 else 0 end) as cada_una_en_su_lugar
  from (values
    ('public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)', 'chat_part_ordered_read_internal'),
    ('public.chat_review_task_done_reason_internal(public.chat_review_actions)', 'chat_part_ordered_done_internal'),
    ('public.chat_review_supersedes_internal(public.chat_review_actions, public.chat_review_actions)', '''part_ordered'''),
    ('public.chat_review_apply_action_internal(uuid, uuid, boolean)', 'chat_part_ordered_apply_internal'),
    ('public.chat_review_undo_action_internal(uuid, uuid)', 'chat_part_ordered_undo_internal'),
    ('public.job_part_decide_v1(uuid, text, jsonb)', 'chat_part_ordered_follow_internal'),
    ('public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)', 'chat_part_ordered_mode_internal'),
    ('public.agent_today_work_internal(uuid, uuid, timestamptz)', '''part_ordered'''),
    ('public.agent_today_line_internal(text, jsonb, timestamptz, text)', 'Confirmar que ya se pidió'),
    ('public.agent_open_items_internal(uuid)', '''part_ordered'''),
    ('public.stock_orders_internal(uuid, jsonb)', '''heard'''),
    ('public.job_parts_text_internal(jsonb, text)', '''heard'''),
    ('public.home_queues_internal(uuid, timestamptz)', '''heard'''),
    ('public.team_needs_internal(uuid, uuid, uuid)', '''heard''')) patched(name, mark)
  join pg_proc p on p.oid = patched.name::regprocedure and position(patched.mark in p.prosrc) > 0;
-- Con los datos de verdad.
select 1 / (case when count(*) = 0 then 1 else 0 end) as nadie_lo_anoto_solo
  from public.chat_review_actions action where action.payload->>'paso' = 'part_ordered' and action.applied_auto;
select 1 / (case when count(*) = 0 then 1 else 0 end) as sin_prenderla_no_se_ve
  from public.tenants tenant
 cross join lateral jsonb_array_elements(public.job_parts_read_internal(tenant.id, array(
         select active.job_id from public.workshop_active_jobs_internal_v1(tenant.id) active), clock_timestamp())) job
 cross join lateral jsonb_array_elements(job.value->'parts') part
 where part.value ? 'heard' and public.chat_part_ordered_mode_internal(tenant.id) <> 'on';
