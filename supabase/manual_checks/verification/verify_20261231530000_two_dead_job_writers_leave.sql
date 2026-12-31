-- Verifica 20261231530000_two_dead_job_writers_leave.sql. Corre en solo lectura.
select 1 / (case when to_regprocedure('public.mark_whatsapp_job_quote_sent(uuid, text, jsonb)') is null
                  and to_regprocedure('public.migrate_job_statuses()') is null
             then 1 else 0 end) as las_dos_se_fueron;

-- El comando que sí cambia el estado de un trabajo sigue ahí, y la que conoce la conversación también.
select 1 / (case when exists (select from pg_proc where proname = 'transition_mechanic_job_status' and pronamespace = 'public'::regnamespace)
                  and exists (select from pg_proc where proname = 'mark_whatsapp_conversation_quote_sent' and pronamespace = 'public'::regnamespace)
             then 1 else 0 end) as lo_que_se_usa_sigue;
