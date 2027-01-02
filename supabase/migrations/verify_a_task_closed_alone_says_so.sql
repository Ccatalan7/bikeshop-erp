select 1 / (case when pg_get_functiondef('public.create_smart_task_erp_notification()'::regprocedure) like '%Se cerró sola: %'
                 then 1 else 0 end) as dice_que_se_cerro_sola;
select 1 / (case when not exists (
         select 1 from public.erp_notifications notice
          where notice.type = 'smart_task_completed' and notice.body like 'Alguien completó: %'
            and not exists (select 1 from public.smart_task_events done
                             where done.tenant_id = notice.tenant_id and done.task_id = notice.entity_id
                               and done.event_type = 'completed' and done.actor_user_id is not null))
                 then 1 else 0 end) as ninguno_culpa_a_alguien;
select 1 / (case when not has_function_privilege('authenticated', 'public.create_smart_task_erp_notification()', 'execute')
                 then 1 else 0 end) as es_del_servidor;
