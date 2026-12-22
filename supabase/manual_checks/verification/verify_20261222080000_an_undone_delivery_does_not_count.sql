-- Sólo lectura. Debe fallar antes de la migración y pasar después.
-- Nadie más lee una entrega o un comprobante sin saber si sigue en pie.
select 1 / (case when (
  select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'private') and p.prosrc ~ 'mechanic_job_delivery_(events|documents)\M'
     and p.proname !~ '(backup|restore)') = array[
  'capture_mechanic_job_delivery_event', 'create_job_delivery_document_internal',
  'extend_mechanic_job_service_warranty_mode_ledger', 'job_delivery_document_projection_internal',
  'job_move_stamp_internal_v1', 'register_mechanic_job_warranty_claim_mode_070',
  'workshop_notice_dispatch_whatsapp_internal', 'workshop_notice_document_ready_internal',
  'workshop_notice_email_payload_internal'] then 1 else 0 end) as leen_las_que_siguen_en_pie;

-- La garantía que ve la app sale de las entregas en pie, con la sesión de cada persona.
select 1 / (case when c.reloptions @> array['security_invoker=true']
    and pg_get_viewdef(c.oid) !~ 'mechanic_job_delivery_events'
    and (select count(*) from regexp_matches(pg_get_viewdef(c.oid), 'mechanic_job_standing_deliveries event', 'g')) = 2
  then 1 else 0 end) as la_garantia_tambien
  from pg_class c where c.oid = 'public.mechanic_job_service_warranty_view'::regclass;
select 1 / (case when count(*) = 3 and bool_and(c.reloptions @> array['security_invoker=true'])
    and has_table_privilege('authenticated', 'public.mechanic_job_standing_deliveries', 'SELECT')
    and has_table_privilege('authenticated', 'public.mechanic_job_standing_moves', 'SELECT')
    and not has_table_privilege('authenticated', 'public.mechanic_job_standing_delivery_documents', 'SELECT')
    and not has_table_privilege('anon', 'public.mechanic_job_standing_deliveries', 'SELECT')
    and not has_table_privilege('anon', 'public.mechanic_job_standing_moves', 'SELECT')
  then 1 else 0 end) as cada_taller_lo_suyo
  from pg_class c where c.relname in ('mechanic_job_standing_moves', 'mechanic_job_standing_deliveries', 'mechanic_job_standing_delivery_documents');

-- Deshacer puede rearmar un aviso que calló, nunca crear uno.
select 1 / (case when position('silenced.state = ''skipped''' in p.prosrc) > 0 then 1 else 0 end) as deshacer_no_escribe_al_cliente
  from pg_proc p where p.oid = 'public.process_workshop_customer_notices_v1(timestamptz)'::regprocedure;

-- Toda entrega que no sigue en pie tiene su movimiento deshecho o nació de deshacer.
select 1 / (case when count(*) = 0 then 1 else 0 end) as ninguna_de_mas
  from public.mechanic_job_delivery_events e
 where not exists (select 1 from public.mechanic_job_standing_deliveries s where s.id = e.id)
   and not exists (select 1 from public.mechanic_job_status_transitions undo
                    where undo.tenant_id = e.tenant_id and undo.job_id = e.job_id and undo.undoes_transition_id is not null
                      and undo.occurred_at >= e.occurred_at and undo.occurred_at < e.occurred_at + interval '11 minutes');

-- Ningún comprobante quedó con la hora de una entrega devuelta al momento, y la
-- corrección está anotada con lo que decía antes.
select 1 / (case when count(*) = 0 then 1 else 0 end) as comprobantes_de_la_entrega_real
  from public.mechanic_job_delivery_documents d
  join public.mechanic_job_delivery_events e on e.id = d.delivery_event_id and e.source = 'status_transition'
  join lateral (select t.occurred_at from public.mechanic_job_status_transitions t
                 where t.tenant_id = d.tenant_id and t.job_id = d.job_id and t.occurred_at > e.occurred_at
                   and not t.to_triggers_delivery order by t.occurred_at limit 1) back on back.occurred_at < e.occurred_at + interval '10 minutes'
 where exists (select 1 from public.mechanic_job_delivery_events later
                where later.tenant_id = d.tenant_id and later.job_id = d.job_id and later.event_kind = 'redelivered' and later.occurred_at > back.occurred_at);
select 1 / (case when count(*) = 2 and bool_and(e.metadata #>> '{antes,delivered_at}' is not null and d.delivered_at = e.warranty_started_at
    and d.parts_warranty_expires_at = e.parts_warranty_expires_at) then 1 else 0 end) as las_dos_corregidas_con_su_rastro
  from public.mechanic_job_delivery_events e join public.mechanic_job_delivery_documents d on d.tenant_id = e.tenant_id and d.job_id = e.job_id
 where e.operation_key like 'entrega-por-error:20261222080000:%';
