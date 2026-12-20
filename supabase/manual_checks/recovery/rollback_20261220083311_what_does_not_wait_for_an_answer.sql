-- Vuelta atrás de 20261220083311: las despedidas cortas, lo que Instagram no deja ver y la
-- cotización web del propio taller vuelven a «Hoy».
begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_change record;
  v_def text;
begin
  for v_change in
    select * from (values
      ('public.agent_today_orders_internal(uuid,uuid,timestamptz)',
       $b$   where quote.tenant_id = p_tenant_id and quote.status = 'confirming'
     -- La que pidió alguien del taller con su cuenta es una prueba.
     and not exists (select 1 from public.customers asking
                       join public.user_profiles staff on staff.user_id = asking.auth_user_id
                                                      and staff.tenant_id = quote.tenant_id and staff.is_active
                      where asking.id = quote.customer_id and asking.tenant_id = quote.tenant_id)
$b$,
       $a$   where quote.tenant_id = p_tenant_id and quote.status = 'confirming'
$a$),
      ('public.agent_today_chats_internal(uuid,timestamptz)',
       $b$         and public.agent_today_is_question_internal(m.content)
         -- Lo que el canal no deja ver (una publicación compartida) no queda esperando si
         -- después escribió y se despidió.
         and not (coalesce(m.metadata->>'message_type', '') = 'unsupported' and exists (
               select 1 from public.messages later
                where later.conversation_id = conv.id and later.tenant_id = p_tenant_id and later.message_direction = 'inbound'
                  and later.message_sequence > m.message_sequence and later.type = 'text'
                  and coalesce(later.metadata->>'message_type', '') <> 'unsupported'))
$b$,
       $a$         and public.agent_today_is_question_internal(m.content)
$a$),
      ('public.agent_today_is_question_internal(text)',
       $b$|buenas noches|saludos|slds|sldos|salu2|chao|chau|adios|nos vemos|hasta luego|hasta pronto|un abrazo|abrazos?)$b$,
       $a$|buenas noches|saludos)$a$)
    ) as change(fn, was, becomes)
  loop
    v_def := pg_get_functiondef(v_change.fn::regprocedure);
    if position(v_change.was in v_def) = 0 then
      raise exception '% no tiene el texto esperado', v_change.fn;
    end if;
    execute replace(v_def, v_change.was, v_change.becomes);
  end loop;
end;
$patch$;

commit;
