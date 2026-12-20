-- 20261220083311: lo que no espera a nadie no sale en «Hoy».
select 1 / (case when
  not public.agent_today_is_question_internal('slds 👋')
  and not public.agent_today_is_question_internal('Nos vemos, un abrazo')
  -- Una pregunta con despedida sigue siendo una pregunta, y un saludo espera respuesta.
  and public.agent_today_is_question_internal('Chao, ¿y la cadena?')
  and public.agent_today_is_question_internal('Hola buenas tardes')
  and public.agent_today_is_question_internal('No me llego el correo')
then 1 else 0 end) as despedidas;

-- Ninguna cotización web de una cuenta del propio taller sale en «Hoy», y las demás siguen.
select 1 / (case when not exists (
  select 1 from public.tenants tenant
    cross join lateral public.agent_today_orders_internal(tenant.id, null, now()) row
    join public.customer_quotes quote on 'quote:' || quote.id = row.item_key
    join public.customers asking on asking.id = quote.customer_id
    join public.user_profiles staff on staff.user_id = asking.auth_user_id and staff.tenant_id = tenant.id and staff.is_active)
  and position('asking.auth_user_id' in pg_get_functiondef('public.agent_today_orders_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
then 1 else 0 end) as cotizaciones;

-- Un adjunto que el canal no deja ver, seguido de una despedida, no queda esperando.
select 1 / (case when not exists (
  select 1 from public.tenants tenant
    cross join lateral public.agent_today_chats_internal(tenant.id, now()) chat
    join public.messages asked on asked.conversation_id = chat.conversation_id and asked.created_at = chat.asked_at
   where chat.waits_answer and asked.metadata->>'message_type' = 'unsupported'
     and exists (select 1 from public.messages later where later.conversation_id = asked.conversation_id and later.message_direction = 'inbound'
                  and later.message_sequence > asked.message_sequence and later.type = 'text'
                  and coalesce(later.metadata->>'message_type', '') <> 'unsupported'))
  and position('unsupported' in pg_get_functiondef('public.agent_today_chats_internal(uuid,timestamptz)'::regprocedure)) > 0
then 1 else 0 end) as chats;
