-- Verifica 20261219050000_messaging_permissions_keep_their_plans.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (count(*) = 18 and bool_and(l.lanname = 'plpgsql' and p.prosecdef and p.provolatile = 's'
            and p.proconfig is not null))::integer as todas_guardan_su_plan
  from (values
    ('public.messaging_attachment_storage_can_delete(text,text)'),
    ('public.messaging_context_belongs_to_tenant(text,uuid,uuid)'),
    ('public.messaging_context_customer_id(text,uuid,uuid)'),
    ('public.messaging_context_entity_exists_any_tenant(text,uuid)'),
    ('public.messaging_is_customer_in_tenant(uuid)'),
    ('public.messaging_is_staff_in_tenant(uuid)'),
    ('public.messaging_user_belongs_to_tenant(uuid,uuid)'),
    ('public.messaging_can_manage_conversation(uuid)'),
    ('public.messaging_context_customer_user_id(text,uuid,uuid)'),
    ('public.messaging_customer_can_reference_context(text,uuid,uuid)'),
    ('public.messaging_is_conversation_participant(uuid)'),
    ('public.messaging_can_access_conversation(uuid)'),
    ('public.messaging_can_read_conversation_messages(uuid)'),
    ('public.messaging_is_customer_counterparty(uuid,uuid,uuid)'),
    ('public.messaging_attachment_storage_can_read(text,text)'),
    ('public.messaging_can_add_participant(uuid,uuid,uuid)'),
    ('public.messaging_can_write_conversation(uuid)'),
    ('public.messaging_attachment_storage_can_insert(text,text)')
  ) expected(fn)
  join pg_proc p on p.oid = expected.fn::regprocedure
  join pg_language l on l.oid = p.prolang;

select 1 / (bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')))::integer
       as las_politicas_siguen_pudiendo_preguntar
  from unnest(array[
    'public.messaging_attachment_storage_can_delete(text,text)',
    'public.messaging_context_belongs_to_tenant(text,uuid,uuid)',
    'public.messaging_is_customer_in_tenant(uuid)',
    'public.messaging_is_staff_in_tenant(uuid)',
    'public.messaging_user_belongs_to_tenant(uuid,uuid)',
    'public.messaging_can_manage_conversation(uuid)',
    'public.messaging_customer_can_reference_context(text,uuid,uuid)',
    'public.messaging_is_conversation_participant(uuid)',
    'public.messaging_can_access_conversation(uuid)',
    'public.messaging_can_read_conversation_messages(uuid)',
    'public.messaging_attachment_storage_can_read(text,text)',
    'public.messaging_can_add_participant(uuid,uuid,uuid)',
    'public.messaging_can_write_conversation(uuid)',
    'public.messaging_attachment_storage_can_insert(text,text)']) f;

select 1 / (not bool_or(has_function_privilege(r, f, 'execute')))::integer as lo_cerrado_sigue_cerrado
  from unnest(array['anon', 'authenticated', 'service_role']) r
  cross join unnest(array[
    'public.messaging_context_customer_id(text,uuid,uuid)',
    'public.messaging_context_entity_exists_any_tenant(text,uuid)',
    'public.messaging_context_customer_user_id(text,uuid,uuid)',
    'public.messaging_is_customer_counterparty(uuid,uuid,uuid)']) f;
