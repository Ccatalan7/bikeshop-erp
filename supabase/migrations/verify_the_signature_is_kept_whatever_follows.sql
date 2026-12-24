-- 20261224110000: la firma del enlace se guarda aunque falle lo que viene después, y la guardia
-- de los mensajes sólo deja pasar la anotación de una firma que existe.
select 1 / (count(*) = 1)::integer as the_guard_asks_for_the_signature
  from pg_proc p
 where p.oid = 'public.guard_whatsapp_outbox_message_v1()'::regprocedure and p.prosecdef
   and position('not public.whatsapp_message_signed_by_link_internal(old, new)' in p.prosrc) > 0
   and position('Accepted WhatsApp messages are server-owned' in p.prosrc) > 0;
select 1 / (count(*) = 1)::integer as the_guard_is_still_on
  from pg_trigger
 where tgrelid = 'public.messages'::regclass and tgname = 'trg_whatsapp_outbox_message_guard' and tgenabled = 'O';
select 1 / (count(*) = 1)::integer as the_fact_is_the_saved_signature
  from pg_proc p
 where p.oid = 'public.whatsapp_message_signed_by_link_internal(public.messages, public.messages)'::regprocedure
   and position('mechanic_job_reception_acceptances' in p.prosrc) > 0;
select 1 / (count(*) = 0)::integer as nobody_calls_it_from_outside
  from unnest(array['anon', 'authenticated', 'service_role']) role
 where has_function_privilege(role, 'public.whatsapp_message_signed_by_link_internal(public.messages, public.messages)', 'execute');
select 1 / (count(*) = 1)::integer as what_follows_cannot_drop_it
  from pg_proc p
 where p.oid = 'public.sign_job_reception_by_link_v1(text, text, jsonb)'::regprocedure and p.prosecdef
   and cardinality(string_to_array(p.prosrc, 'exception when others then')) = 3
   and has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute');
