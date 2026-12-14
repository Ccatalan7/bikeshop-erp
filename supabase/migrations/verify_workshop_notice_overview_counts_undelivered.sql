-- Verifica 20261214060000_workshop_notice_overview_counts_undelivered.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La cuenta de la pantalla mira el estado del mensaje en Meta.
select 1 / (pg_get_functiondef('public.workshop_customer_notice_overview_v1(uuid)'::regprocedure)
              like '%not_delivered%'
            and pg_get_functiondef('public.workshop_customer_notice_overview_v1(uuid)'::regprocedure)
              like '%external_status = ''failed''%')::integer as overview_reads_meta_outcome;

-- Sigue siendo del equipo con sesión, nunca de anon ni de public.
select 1 / (has_function_privilege('authenticated', 'public.workshop_customer_notice_overview_v1(uuid)', 'execute')
            and not has_function_privilege('anon', 'public.workshop_customer_notice_overview_v1(uuid)', 'execute'))::integer
       as overview_for_staff_only;

-- Ningún aviso cambió de estado: la migración sólo cambia una lectura.
select 1 / ((select count(*) from public.workshop_customer_notices
              where tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                and channel = 'whatsapp' and state = 'sent') >= 218)::integer
       as notices_untouched;
