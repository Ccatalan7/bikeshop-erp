-- Inspección nocturna 2026-12-14 · Taller · avisos al cliente y comprobantes.
--
-- Un aviso por WhatsApp queda «enviado» cuando entra a la cola de salida
-- (`enqueue_whatsapp_message_v1`), no cuando Meta lo entrega. Si después Meta
-- lo rechaza («Message undeliverable», 131026: el número no tiene WhatsApp) o
-- el envío muere antes de salir (el PDF del comprobante no estaba), el mensaje
-- queda con `external_status = 'failed'` y el aviso sigue «enviado» para
-- siempre. Medido el 2026-12-14: 6 de 218 avisos «enviados» por WhatsApp nunca
-- llegaron (5 por 131026 y una entrega sin su comprobante, PG-00708), y la
-- pantalla Taller › Avisos y garantía los contaba como enviados.
--
-- El estado del aviso no se cambia: 23 funciones leen `state = 'sent'` como
-- «el taller lo mandó» (métricas, chat, recordatorios, el presupuesto en dos
-- toques), y para ellas sigue siendo cierto. Lo que cambia es la cuenta que ve
-- el equipo: un aviso cuyo mensaje Meta dio por fallido cuenta como «fallido»,
-- con el motivo `not_delivered`. Nada se reenvía ni cambia lo que recibe el
-- cliente.

create or replace function public.workshop_customer_notice_overview_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_settings record;
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'workshop_notices_not_allowed' using errcode = '42501';
  end if;
  select * into v_settings from public.workshop_notice_settings_internal(p_tenant_id);
  return jsonb_build_object(
    'started_at', v_settings.started_at,
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'email_switch', coalesce((
      select btrim(setting.value) <> 'false' from public.company_settings setting
       where setting.tenant_id = p_tenant_id and setting.key = 'workshop_notices_email_enabled'
    ), true),
    'whatsapp_switch', coalesce((
      select btrim(setting.value) <> 'false' from public.company_settings setting
       where setting.tenant_id = p_tenant_id and setting.key = 'workshop_notices_whatsapp_enabled'
    ), true),
    'email_ready', exists (
      select 1 from public.transactional_email_settings email
       where email.tenant_id = p_tenant_id and email.enabled
         and email.delivery_mode = 'send' and email.from_email is not null),
    'reminders_mode', public.workshop_notice_reminders_mode_internal(p_tenant_id),
    'whatsapp_ready', exists (
      select 1 from public.whatsapp_channels channel
       where channel.tenant_id = p_tenant_id and channel.is_active),
    'counts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'kind', kind, 'channel', channel, 'state', state, 'reason', reason, 'count', total)
             order by kind, channel, state, reason)
        from (
          select notice.kind, notice.channel,
                 case when undelivered.id is not null then 'failed' else notice.state end as state,
                 case when undelivered.id is not null then 'not_delivered' else notice.reason end as reason,
                 count(*) as total
            from public.workshop_customer_notices notice
            left join public.messages undelivered
              on notice.state = 'sent'
             and notice.channel = 'whatsapp'
             and undelivered.id = notice.message_id
             and undelivered.tenant_id = notice.tenant_id
             and undelivered.external_status = 'failed'
           where notice.tenant_id = p_tenant_id
             and notice.created_at > clock_timestamp() - interval '30 days'
           group by 1, 2, 3, 4
        ) grouped
    ), '[]'::jsonb),
    'last_sent_at', (
      select max(notice.sent_at) from public.workshop_customer_notices notice
       where notice.tenant_id = p_tenant_id and notice.state = 'sent'),
    'templates', coalesce((
      select jsonb_agg(jsonb_build_object(
               'name', review.template_name, 'status', review.status,
               'category', review.category,
               'rejected_reason', review.rejected_reason, 'checked_at', review.checked_at)
             order by review.template_name)
        from public.whatsapp_template_reviews review
       where review.tenant_id = p_tenant_id
         and review.template_language = 'es_CL'
         and (left(review.template_name, 7) = 'taller_'
              or review.template_name in ('seguimiento_presupuesto_bicicleta', 'bicicleta_lista_retiro'))
    ), '[]'::jsonb),
    'warranty', (
      select jsonb_build_object('service_days', policy.service_days, 'parts_months', policy.parts_months)
        from public.workshop_warranty_policy_v1(p_tenant_id) policy
    )
  );
end;
$function$;

comment on function public.workshop_customer_notice_overview_v1(uuid) is
  'Taller › Avisos y garantía: interruptores, plantillas, garantía y lo que pasó con los avisos en 30 días. Un aviso «enviado» por WhatsApp que Meta dio por fallido cuenta como fallido (not_delivered), 20261214060000.';
