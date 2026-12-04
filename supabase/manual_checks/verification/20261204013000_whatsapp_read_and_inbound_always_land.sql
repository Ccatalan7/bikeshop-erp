-- Read-back of 20261204013000. Fails before the migration and passes after:
-- * a WhatsApp status no longer writes to the job history (the event type
--   'whatsapp_read' is not one the table has), and still keeps Meta's notice
--   and applies it to the message;
-- * an inbound message takes its customer from the contact's own binding and
--   only falls back to the phone number for a contact without one;
-- * the binding still refuses to move a number to another customer;
-- * both functions are still the service's alone, with their search path.

select 1 / (case when
  position('log_mechanic_job_timeline' in pg_get_functiondef(
    'public.record_whatsapp_message_status(text,text,text,jsonb)'::regprocedure)) = 0
  -- It no longer looks for the job of the conversation at all.
  and position('conversation_contexts' in pg_get_functiondef(
    'public.record_whatsapp_message_status(text,text,text,jsonb)'::regprocedure)) = 0
  and position('insert into public.whatsapp_webhook_events' in pg_get_functiondef(
    'public.record_whatsapp_message_status(text,text,text,jsonb)'::regprocedure)) > 0
  and position('public.replay_whatsapp_message_status(p_external_message_id)' in pg_get_functiondef(
    'public.record_whatsapp_message_status(text,text,text,jsonb)'::regprocedure)) > 0
then 1 else 0 end) as el_leido_no_escribe_en_la_historia;

select 1 / (case when
  position('from public.whatsapp_conversation_bindings binding
  join public.customers customer' in pg_get_functiondef(
    'public.ingest_whatsapp_inbound_message(text,text,text,text,text,text,text,jsonb,text,uuid)'::regprocedure)) > 0
  -- The binding is asked first; the phone number only when it names nobody.
  and position('from public.whatsapp_conversation_bindings binding
  join public.customers customer' in pg_get_functiondef(
    'public.ingest_whatsapp_inbound_message(text,text,text,text,text,text,text,jsonb,text,uuid)'::regprocedure))
    < position('if not found then
    select id, auth_user_id, tenant_id' in pg_get_functiondef(
    'public.ingest_whatsapp_inbound_message(text,text,text,text,text,text,text,jsonb,text,uuid)'::regprocedure))
  and position('v_binding := public.ensure_whatsapp_conversation_binding(' in pg_get_functiondef(
    'public.ingest_whatsapp_inbound_message(text,text,text,text,text,text,text,jsonb,text,uuid)'::regprocedure)) > 0
  -- What production had on 2026-12-03 is all still there.
  and position('public.whatsapp_number_supplier(' in pg_get_functiondef(
    'public.ingest_whatsapp_inbound_message(text,text,text,text,text,text,text,jsonb,text,uuid)'::regprocedure)) > 0
  and position('''reaction_target_not_found''' in pg_get_functiondef(
    'public.ingest_whatsapp_inbound_message(text,text,text,text,text,text,text,jsonb,text,uuid)'::regprocedure)) > 0
then 1 else 0 end) as el_entrante_pregunta_primero_al_vinculo;

select 1 / (case when
  (select count(*) = 1 and bool_and(position('WhatsApp customer binding is immutable' in p.prosrc) > 0)
     from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname = 'ensure_whatsapp_conversation_binding')
then 1 else 0 end) as el_vinculo_sigue_sin_cambiar_de_cliente;

select 1 / (case when
  (select bool_and(
            has_function_privilege('service_role', p.oid, 'EXECUTE')
            and not has_function_privilege('anon', p.oid, 'EXECUTE')
            and not has_function_privilege('authenticated', p.oid, 'EXECUTE')
            and p.prosecdef
            and p.proconfig @> array['search_path=public']
          ) and count(*) = 2
     from pg_proc p
    where p.oid in (
      'public.record_whatsapp_message_status(text,text,text,jsonb)'::regprocedure,
      'public.ingest_whatsapp_inbound_message(text,text,text,text,text,text,text,jsonb,text,uuid)'::regprocedure
    ))
then 1 else 0 end) as siguen_siendo_del_servicio;
