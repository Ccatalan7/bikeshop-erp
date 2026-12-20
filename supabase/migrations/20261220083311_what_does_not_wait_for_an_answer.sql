-- Lo que no espera a nadie no sale en «Hoy» (2026-12-20, R-125).
--
-- Dos filas del lunes no pedían nada:
-- * «Responderle» a quien se despidió con «slds 👋». La lista de despedidas no lo conocía, y
--   sin ella mandaba un adjunto que Instagram no deja ver. De 606 mensajes de clientes que hoy
--   cuentan como pregunta, cambia sólo ése. Las llegadas («voy», «llego», «aquí») se midieron y
--   quedaron afuera: las mismas palabras están en un reclamo.
-- * «Confirmarle el precio» a una cuenta del propio taller: una prueba de noviembre.
--
-- La raíz de la primera es que Claude lee los chats de WhatsApp y no los de Instagram: en
-- Instagram decide esta regla sola. Está anotado en R-125.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261220083311_what_does_not_wait_for_an_answer.sql

begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_change record;
  v_def text;
begin
  for v_change in
    select * from (values
      ('public.agent_today_is_question_internal(text)',
       $a$|buenas noches|saludos)$a$,
       $b$|buenas noches|saludos|slds|sldos|salu2|chao|chau|adios|nos vemos|hasta luego|hasta pronto|un abrazo|abrazos?)$b$),
      ('public.agent_today_chats_internal(uuid,timestamptz)',
       $a$         and public.agent_today_is_question_internal(m.content)
$a$,
       $b$         and public.agent_today_is_question_internal(m.content)
         -- Lo que el canal no deja ver (una publicación compartida) no queda esperando si
         -- después escribió y se despidió.
         and not (coalesce(m.metadata->>'message_type', '') = 'unsupported' and exists (
               select 1 from public.messages later
                where later.conversation_id = conv.id and later.tenant_id = p_tenant_id and later.message_direction = 'inbound'
                  and later.message_sequence > m.message_sequence and later.type = 'text'
                  and coalesce(later.metadata->>'message_type', '') <> 'unsupported'))
$b$),
      ('public.agent_today_orders_internal(uuid,uuid,timestamptz)',
       $a$   where quote.tenant_id = p_tenant_id and quote.status = 'confirming'
$a$,
       $b$   where quote.tenant_id = p_tenant_id and quote.status = 'confirming'
     -- La que pidió alguien del taller con su cuenta es una prueba.
     and not exists (select 1 from public.customers asking
                       join public.user_profiles staff on staff.user_id = asking.auth_user_id
                                                      and staff.tenant_id = quote.tenant_id and staff.is_active
                      where asking.id = quote.customer_id and asking.tenant_id = quote.tenant_id)
$b$)
    ) as change(fn, was, becomes)
  loop
    v_def := pg_get_functiondef(v_change.fn::regprocedure);
    -- Aplicada de nuevo, no hay nada que cambiar.
    continue when position(v_change.becomes in v_def) > 0;
    if position(v_change.was in v_def) = 0 then
      raise exception '% no tiene el texto esperado', v_change.fn;
    end if;
    execute replace(v_def, v_change.was, v_change.becomes);
  end loop;
end;
$patch$;

commit;
