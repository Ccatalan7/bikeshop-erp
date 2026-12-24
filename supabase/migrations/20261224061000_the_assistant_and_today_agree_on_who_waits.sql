-- «¿Quién espera respuesta?» tiene una sola regla.
--
-- Medido el 2026-12-24, con los chats de clientes de 30 días: el asistente
-- decía que 17 esperaban respuesta (y 3 proveedores) y «Hoy» mostraba 3.
-- `assistant_search_conversations_v1` tenía su regla propia, del 11 de
-- agosto: el último mensaje es de ellos. Así contaba «gracias», «voy en
-- camino» y lo que Claude ya leyó sin que pidiera nada, y daba por
-- contestado un chat cuya respuesta rebotó. Un chat de cliente por WhatsApp,
-- Instagram o Messenger ahora se le pregunta a la regla de «Hoy»; un
-- proveedor, el portal y lo interno siguen con el último mensaje.
begin;

do $search$
declare
  src text := pg_get_functiondef(
    'public.assistant_search_conversations_v1(text,text,text,text,boolean,boolean,integer,integer)'::regprocedure);
  ctes text := '  ), classified as materialized (';
  kase text := '        and case
          when channel in (''whatsapp'', ''instagram'', ''facebook_messenger'')';
  origin text := '    from contextualized
  ), matched as materialized (';
begin
  if position('agent_today_chats_internal' in src) > 0 then return; end if;
  if position(ctes in src) = 0 or position(kase in src) = 0 or position(origin in src) = 0 then
    raise exception 'Revisar assistant_search_conversations_v1';
  end if;
  src := replace(src, ctes, '  ), waiting as materialized (
    select today.conversation_id
    from public.agent_today_chats_internal(v_authority.tenant_id, now()) today
    where today.waits_answer
  ), classified as materialized (');
  src := replace(src, kase, '        and case
          when channel in (''whatsapp'', ''instagram'', ''facebook_messenger'')
            and counterparty_type = ''customer''
            then exists (select 1 from waiting
              where waiting.conversation_id = contextualized.entity_id)
          when channel in (''whatsapp'', ''instagram'', ''facebook_messenger'')');
  execute src;
end $search$;

-- Las siete lecturas de los documentos del cliente (20261224020000) buscan el
-- trabajo con esta función: el taller se pregunta una vez, no por fila (R-134).
do $job$
declare
  src text := pg_get_functiondef('public.job_for_staff_internal(uuid)'::regprocedure);
  anchor text := 'job.tenant_id = public.user_tenant_id()';
begin
  if position('(select public.user_tenant_id())' in src) > 0 then return; end if;
  if position(anchor in src) = 0 then raise exception 'Revisar job_for_staff_internal'; end if;
  execute replace(src, anchor, 'job.tenant_id = (select public.user_tenant_id())');
end $job$;

commit;
