-- Claude revisa los chats sabiendo lo que pasa en el ERP (dueño, 2026-12-03).
--
-- «¿cómo propones un sistema de ayuda con un agente que no tiene acceso a
-- data? es ridículo»: la revisión leía el chat y, de cada trabajo, sólo el
-- estado, el presupuesto, las líneas y la entrega. En PG-00722 propuso
-- confirmar una transferencia que llevaba siete horas registrada; de las 13
-- propuestas de la sombra, 6 sobraban por lo mismo: no veía los pagos, quién
-- movió el trabajo ni cuándo, los avisos que el ERP manda solo, ni que el
-- taller refleja el sí pasando el trabajo a su estado de partida.
--
-- * chat_review_job_card_internal(): la ficha de un trabajo como la vería
--   quien abre el ERP: cobro (factura, saldo y cada pago con hora y medio),
--   historia del presupuesto y de los estados con quién y cuándo, líneas con
--   su hora, avisos automáticos, garantía y repuestos por conseguir.
-- * redeem_chat_review(): el contexto parte con esa ficha por cada trabajo
--   del cliente, cómo trabaja el taller (estado de partida, estados de
--   espera, avisos automáticos), el cliente (deuda, pedidos web,
--   cotizaciones), las tareas abiertas y las cerradas hace poco, y quién
--   escribió cada mensaje.
-- * chat_review_lookup(): lo que Claude puede consultar mientras revisa:
--   otro trabajo por su número, el historial del cliente, el catálogo con
--   precio y stock, un adjunto del chat y los mensajes más antiguos. Sólo
--   lectura, sólo con una revisión en curso y sólo del taller de esa revisión.
-- * La base comprueba antes de aplicar («la regla va en la base»): un sí de un
--   trabajo que ya partió, un pago que ya está registrado, un adicional cuyas
--   líneas ya están o una entrega que ya pasó no se proponen ni se aplican.
-- * chat_review_settle_internal(): lo que Claude dejó pendiente se cierra
--   solo cuando el ERP muestra que alguien ya lo hizo.

alter table public.chat_review_actions
  drop constraint if exists chat_review_actions_reason_check;
alter table public.chat_review_actions
  add constraint chat_review_actions_reason_check
  check (length(reason) between 1 and 900);

create or replace function public.chat_review_stamp_internal(p_at timestamptz)
returns text
language sql
stable
set search_path = public, pg_temp
as $$
  select to_char(p_at at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI');
$$;

revoke all on function public.chat_review_stamp_internal(timestamptz)
  from public, anon, authenticated, service_role;

-- La fase del estado en que está un trabajo: «todo», «in_progress» o
-- «complete» (terminado, probado, entregado, cancelado).
create or replace function public.chat_review_job_phase_internal(
  p_job public.mechanic_jobs
)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select status.phase
    from public.job_statuses status
   where status.tenant_id = p_job.tenant_id
     and (status.id = p_job.status_id
          or (p_job.status_id is null
              and upper(btrim(status.code)) = upper(btrim(p_job.status))))
   order by (status.id = p_job.status_id) desc nulls last, status.sort_order
   limit 1;
$$;

revoke all on function public.chat_review_job_phase_internal(public.mechanic_jobs)
  from public, anon, authenticated, service_role;

-- El trabajo ya partió: está o alguna vez estuvo en el estado de partida del
-- taller, en un estado que inicia, termina o entrega, o en uno cerrado. Desde
-- ahí el sí del cliente ya está reflejado: alguien lo puso en la tabla.
create or replace function public.chat_review_job_started_internal(
  p_job public.mechanic_jobs
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with start as (
    select (public.chat_review_approved_status_internal(p_job.tenant_id)).*
  )
  select p_job.started_at is not null
      or p_job.completed_at is not null
      or p_job.delivered_at is not null
      or public.chat_review_job_phase_internal(p_job) = 'complete'
      or exists (
        select 1
          from start
         where start.id is not null
           and (p_job.status_id = start.id
                or upper(btrim(p_job.status)) = upper(btrim(start.code)))
      )
      or exists (
        select 1
          from public.mechanic_job_status_transitions step
          left join start on true
         where step.tenant_id = p_job.tenant_id
           and step.job_id = p_job.id
           and (step.to_status_id = start.id
                or upper(btrim(step.to_status)) = upper(btrim(start.code))
                or step.to_triggers_start
                or step.to_triggers_completion
                or step.to_triggers_delivery
                or step.to_phase = 'complete')
      );
$$;

revoke all on function public.chat_review_job_started_internal(public.mechanic_jobs)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- La ficha del trabajo
-- ---------------------------------------------------------------------------

create or replace function public.chat_review_job_card_internal(
  p_job public.mechanic_jobs
)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'numero', p_job.job_number,
    'estado', p_job.status,
    'estado_desde', public.chat_review_stamp_internal(p_job.status_updated_at),
    'es_garantia', case
      when coalesce(p_job.is_warranty_job, false) or p_job.job_type = 'warranty'
      then true end,
    'bici', (
      select nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '')
        from public.bikes bike
       where bike.tenant_id = p_job.tenant_id
         and bike.id = p_job.bike_id
    ),
    'mecanico', nullif(btrim(coalesce(p_job.assigned_technician_name, '')), ''),
    'pedido_del_cliente',
      nullif(left(btrim(coalesce(p_job.client_request, '')), 300), ''),
    'diagnostico', nullif(left(btrim(coalesce(p_job.diagnosis, '')), 300), ''),
    'notas', nullif(left(btrim(coalesce(p_job.notes, '')), 300), ''),
    'creado', public.chat_review_stamp_internal(p_job.created_at),
    'plazo', public.chat_review_stamp_internal(p_job.deadline),
    'terminado', public.chat_review_stamp_internal(p_job.completed_at),
    'entregado', public.chat_review_stamp_internal(p_job.delivered_at),
    'presupuesto', nullif(jsonb_strip_nulls(jsonb_build_object(
      'estado', p_job.quotation_status,
      'historia', (
        select jsonb_agg(event.item order by event.occurred_at)
          from (
            select e.occurred_at,
                   jsonb_strip_nulls(jsonb_build_object(
                     'cuando', public.chat_review_stamp_internal(e.occurred_at),
                     'paso', case e.event_type
                       when 'converted_to_billable' then 'se facturó'
                       else concat(coalesce(e.from_quotation_status, '—'),
                                   ' → ',
                                   coalesce(e.to_quotation_status, '—'))
                     end,
                     'quien', coalesce(
                       public.erp_actor_display_name(e.actor_id, e.tenant_id),
                       case when e.reason ilike '%por cliente%'
                         then 'el cliente, con el botón de WhatsApp' end),
                     'motivo', nullif(left(btrim(regexp_replace(
                       coalesce(e.reason, ''), '\s*\(wamid[^)]*\)?', '')), 140), '')
                   )) as item
              from public.mechanic_job_mode_events e
             where e.tenant_id = p_job.tenant_id
               and e.job_id = p_job.id
               and e.event_type in ('quotation_status_changed',
                                    'converted_to_billable')
             order by e.occurred_at desc
             limit 10
          ) event
      )
    )), '{}'::jsonb),
    'total', public.workshop_notice_quote_total_internal(p_job),
    'lineas', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'nombre', left(regexp_replace(item.product_name, '\s+', ' ', 'g'), 120),
               'cantidad', item.quantity,
               'precio', item.unit_price,
               'total', item.total_price,
               'tipo', case item.item_type
                 when 'product' then 'producto'
                 when 'service' then 'servicio'
                 else 'libre' end,
               'lado', nullif(item.location_key, 'none'),
               'agregada', public.chat_review_stamp_internal(item.created_at),
               'cambiada', case
                 when item.updated_at > item.created_at + interval '1 minute'
                 then public.chat_review_stamp_internal(item.updated_at) end
             )) order by item.created_at, item.id)
        from public.mechanic_job_items item
       where item.tenant_id = p_job.tenant_id
         and item.job_id = p_job.id
    ),
    'cobro', coalesce((
      select jsonb_strip_nulls(jsonb_build_object(
               'factura', invoice.invoice_number,
               'estado', case
                 when invoice.voided_at is not null then 'anulada'
                 when invoice.status = 'paid' then 'pagada'
                 when invoice.status = 'draft' then 'borrador'
                 when coalesce(invoice.balance, 0) > 0 then 'emitida, con saldo'
                 else invoice.status end,
               'total', invoice.total,
               'pagado', invoice.paid_amount,
               'saldo', invoice.balance,
               'pagos', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                          'cuando', public.chat_review_stamp_internal(payment.created_at),
                          'monto', payment.amount,
                          'medio', method.name
                        )) order by payment.created_at, payment.id)
                   from public.sales_payments payment
                   left join public.payment_methods method
                     on method.id = payment.payment_method_id
                    and method.tenant_id = payment.tenant_id
                  where payment.tenant_id = invoice.tenant_id
                    and payment.invoice_id = invoice.id
                    and payment.deleted_at is null
               )
             ))
        from public.sales_invoices invoice
       where invoice.tenant_id = p_job.tenant_id
         and invoice.id = p_job.invoice_id
    ), jsonb_build_object(
      'estado', 'sin factura: todavía no se cobra',
      'pagos', '[]'::jsonb
    )),
    'estados', (
      select jsonb_agg(step.item order by step.occurred_at)
        from (
          select t.occurred_at,
                 jsonb_strip_nulls(jsonb_build_object(
                   'cuando', public.chat_review_stamp_internal(t.occurred_at),
                   'de', t.from_status,
                   'a', t.to_status,
                   'quien', public.erp_actor_display_name(
                     t.actor_user_id, t.tenant_id)
                 )) as item
            from public.mechanic_job_status_transitions t
           where t.tenant_id = p_job.tenant_id
             and t.job_id = p_job.id
           order by t.occurred_at desc
           limit 12
        ) step
    ),
    'avisos', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'cuando', public.chat_review_stamp_internal(
                 coalesce(notice.sent_at, notice.created_at)),
               'aviso', case notice.kind
                 when 'received' then 'bici recibida'
                 when 'quote_ready' then 'presupuesto listo, con botones'
                 when 'ready' then 'bici lista para retiro'
                 when 'delivered' then 'bici entregada, con su garantía'
                 else notice.kind end,
               'estado', case notice.state
                 when 'sent' then 'enviado'
                 when 'skipped' then
                   'no se envió' || coalesce(' (' || notice.reason || ')', '')
                 else notice.state end
             )) order by notice.created_at, notice.id)
        from public.workshop_customer_notices notice
       where notice.tenant_id = p_job.tenant_id
         and notice.job_id = p_job.id
         and notice.channel = 'whatsapp'
    ),
    'garantia', (
      select jsonb_build_object(
               'estado', case warranty.warranty_state
                 when 'active' then 'vigente'
                 when 'expired' then 'vencida'
                 else warranty.warranty_state end,
               'vence', to_char(
                 warranty.warranty_expires_at at time zone 'America/Santiago',
                 'YYYY-MM-DD')
             )
        from public.mechanic_job_service_warranty_view warranty
       where warranty.tenant_id = p_job.tenant_id
         and warranty.job_id = p_job.id
         and warranty.warranty_expires_at is not null
       limit 1
    ),
    'repuestos_por_conseguir', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'que', left(coalesce(product.name, need.original_description), 120),
               'cantidad', need.quantity,
               'anotado', public.chat_review_stamp_internal(need.created_at)
             )) order by need.created_at, need.id)
        from public.supply_needs need
        left join public.products product
          on product.id = need.product_id
         and product.tenant_id = need.tenant_id
       where need.tenant_id = p_job.tenant_id
         and need.mechanic_job_id = p_job.id
         and need.cancelled_at is null
         and need.supply_state = 'open'
    )
  ));
$$;

revoke all on function public.chat_review_job_card_internal(public.mechanic_jobs)
  from public, anon, authenticated, service_role;

comment on function public.chat_review_job_card_internal(public.mechanic_jobs) is
  'La ficha de un trabajo para la revisión de chats: cobro con cada pago, historia del presupuesto y de los estados (quién y cuándo), líneas con su hora, avisos automáticos, garantía y repuestos por conseguir.';

-- Un mensaje como lo lee Claude: quién lo escribió (el cliente, una persona
-- del taller con su nombre, o el ERP solo), si es el toque de un botón y si
-- trae un adjunto que se puede abrir.
create or replace function public.chat_review_message_json_internal(
  p_message public.messages
)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_message.id,
    'n', p_message.message_sequence,
    'cuando', public.chat_review_stamp_internal(p_message.created_at),
    'de', case p_message.message_direction
      when 'inbound' then 'cliente' else 'taller' end,
    'quien', case when p_message.message_direction <> 'inbound' then
      case
        when p_message.metadata->>'source' in (
               'workshop_notice', 'review_request', 'workshop_card_reply')
             or p_message.metadata ? 'workshop_notice_id'
          then 'el ERP, automático'
        else public.erp_actor_display_name(
               p_message.sender_id, p_message.tenant_id)
      end
    end,
    'aviso', nullif(p_message.metadata->>'template_purpose', ''),
    'tipo', case
      when p_message.metadata->'raw_payload'->'message'->>'type' = 'sticker'
        then 'sticker'
      else p_message.type end,
    'texto', nullif(left(coalesce(p_message.content, ''), 1500), ''),
    'boton', nullif(p_message.metadata->'whatsapp_job_action'->>'action', ''),
    'archivo', case when p_message.type in ('file', 'image', 'audio', 'video')
      then nullif(p_message.metadata->>'filename', '') end,
    'adjunto', case
      when p_message.metadata ? 'storage_path'
       and coalesce(p_message.metadata->'raw_payload'->'message'->>'type', '')
             <> 'sticker'
      then jsonb_strip_nulls(jsonb_build_object(
        'formato', p_message.metadata->>'content_type',
        'kb', case
          when coalesce(p_message.metadata->>'size_bytes', '') ~ '^\d{1,12}$'
          then ceil((p_message.metadata->>'size_bytes')::numeric / 1024) end,
        'se_puede_abrir', coalesce(p_message.metadata->>'content_type', '') in (
          'image/jpeg', 'image/png', 'image/webp', 'image/gif',
          'application/pdf')
      )) end,
    'tarjeta', case when p_message.type = 'action_request' then
      jsonb_strip_nulls(jsonb_build_object(
        'accion', p_message.metadata->>'action_type',
        'estado', p_message.metadata->>'status',
        'monto', p_message.metadata->>'amount',
        'trabajo', (
          select card_job.job_number
            from public.mechanic_jobs card_job
           where card_job.tenant_id = p_message.tenant_id
             and (p_message.metadata->>'jobId') ~*
               '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
             and card_job.id = (p_message.metadata->>'jobId')::uuid
        )
      )) end
  ));
$$;

revoke all on function public.chat_review_message_json_internal(public.messages)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- El contexto con que parte la revisión
-- ---------------------------------------------------------------------------

create or replace function public.redeem_chat_review(
  p_review_id uuid,
  p_token text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_review public.chat_reviews%rowtype;
  v_customer_id uuid;
  v_job_ids uuid[];
  v_local timestamp := clock_timestamp() at time zone 'America/Santiago';
  v_start public.job_statuses%rowtype;
begin
  if v_role <> 'service_role' then
    raise exception 'chat-review requiere service role'
      using errcode = '42501';
  end if;

  -- Un solo uso: el boleto se borra al canjearlo. Con consultas al ERP una
  -- revisión dura más que una sola llamada: seis minutos de plazo.
  update public.chat_reviews review
     set state = 'running',
         token_hash = null,
         started_at = clock_timestamp(),
         lease_until = clock_timestamp() + interval '6 minutes'
   where review.id = p_review_id
     and review.state = 'dispatched'
     and review.lease_until > clock_timestamp()
     and review.token_hash
       = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning review.* into v_review;
  if not found then
    return null;
  end if;

  select binding.customer_id into v_customer_id
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  -- Trabajos abiertos del cliente, y los cerrados en las últimas tres
  -- semanas (un «dale», un pago o un reclamo pueden llegar tarde).
  select coalesce(array_agg(job.id), '{}') into v_job_ids
    from (
      select j.id
        from public.mechanic_jobs j
       where j.tenant_id = v_review.tenant_id
         and j.customer_id = v_customer_id
         and j.deleted_at is null
         and (j.status not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO')
              or j.updated_at > clock_timestamp() - interval '21 days')
       order by j.created_at desc
       limit 6
    ) job;

  v_start := public.chat_review_approved_status_internal(v_review.tenant_id);

  return jsonb_strip_nulls(jsonb_build_object(
    'review_id', v_review.id,
    'ahora', to_char(v_local, 'YYYY-MM-DD HH24:MI'),
    'dia', (array['domingo', 'lunes', 'martes', 'miércoles', 'jueves',
                  'viernes', 'sábado'])[extract(dow from v_local)::int + 1],
    'desde_secuencia', v_review.from_sequence,
    'taller', jsonb_strip_nulls(jsonb_build_object(
      'estado_de_partida', upper(btrim(v_start.code)),
      'estados_de_espera', to_jsonb(
        public.chat_review_waiting_statuses_internal(v_review.tenant_id)),
      'estados', (
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'codigo', status.code,
                 'nombre', status.name,
                 'fase', case status.phase
                   when 'todo' then 'por hacer'
                   when 'in_progress' then 'en proceso'
                   when 'complete' then 'cerrado'
                   else status.phase end,
                 'termina_el_trabajo', case when status.triggers_completion
                   then true end,
                 'entrega', case when status.triggers_delivery then true end
               )) order by status.phase desc, status.sort_order, status.code)
          from public.job_statuses status
         where status.tenant_id = v_review.tenant_id
           and status.is_active
      ),
      -- Los avisos por WhatsApp que el ERP manda solo, sin que nadie escriba.
      'avisos_automaticos', case when exists (
          select 1
            from public.company_settings setting
           where setting.tenant_id = v_review.tenant_id
             and setting.key = 'workshop_notices_started_at'
             and nullif(btrim(setting.value), '') is not null
        ) then jsonb_build_array(
          'al recibir la bici',
          'cuando el presupuesto está listo (con botones para aprobar)',
          'cuando la bici está lista para retiro (al terminar el trabajo)',
          'al entregarla (con la garantía)'
        ) end
    )),
    'cliente', (
      select jsonb_strip_nulls(jsonb_build_object(
               'nombre', customer.name,
               'cliente_desde', to_char(
                 customer.created_at at time zone 'America/Santiago', 'YYYY-MM'),
               'trabajos_en_total', (
                 select count(*)
                   from public.mechanic_jobs j
                  where j.tenant_id = customer.tenant_id
                    and j.customer_id = customer.id
                    and j.deleted_at is null
               ),
               'debe', (
                 select nullif(sum(invoice.balance), 0)
                   from public.sales_invoices invoice
                  where invoice.tenant_id = customer.tenant_id
                    and invoice.customer_id = customer.id
                    and invoice.voided_at is null
                    and invoice.status <> 'draft'
                    and coalesce(invoice.balance, 0) > 0
               ),
               'pedidos_web', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                          'numero', web_order.order_number,
                          'estado', web_order.status,
                          'pago', web_order.payment_status,
                          'total', web_order.total,
                          'creado', public.chat_review_stamp_internal(
                            web_order.created_at)
                        )) order by web_order.created_at desc)
                   from (
                     select o.*
                       from public.online_orders o
                      where o.tenant_id = customer.tenant_id
                        and o.customer_id = customer.id
                        and not coalesce(o.is_test, false)
                        and o.created_at > clock_timestamp() - interval '60 days'
                      order by o.created_at desc
                      limit 3
                   ) web_order
               ),
               'cotizaciones_a_pedido', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                          'numero', quote.quote_number,
                          'estado', quote.status,
                          'pedida', public.chat_review_stamp_internal(
                            quote.requested_at)
                        )) order by quote.requested_at desc)
                   from (
                     select q.*
                       from public.customer_quotes q
                      where q.tenant_id = customer.tenant_id
                        and q.customer_id = customer.id
                        and q.requested_at
                              > clock_timestamp() - interval '60 days'
                      order by q.requested_at desc
                      limit 3
                   ) quote
               )
             ))
        from public.customers customer
       where customer.tenant_id = v_review.tenant_id
         and customer.id = v_customer_id
    ),
    'mensajes', coalesce((
      select jsonb_agg(message.item order by message.sequence)
        from (
          select m.message_sequence as sequence,
                 public.chat_review_message_json_internal(m) as item
            from public.messages m
           where m.tenant_id = v_review.tenant_id
             and m.conversation_id = v_review.conversation_id
             and m.message_sequence <= v_review.to_sequence
           order by m.message_sequence desc
           limit 60
        ) message
    ), '[]'::jsonb),
    'trabajos', coalesce((
      select jsonb_agg(public.chat_review_job_card_internal(j)
                       order by j.created_at desc)
        from public.mechanic_jobs j
       where j.tenant_id = v_review.tenant_id
         and j.id = any (v_job_ids)
    ), '[]'::jsonb),
    -- Las tareas del cliente y de sus trabajos: las abiertas y las que se
    -- cerraron hace poco, para no volver a crear lo que alguien ya hizo.
    'tareas', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'titulo', task.title,
               'estado', case task.status
                 when 'pending' then 'pendiente'
                 when 'completed' then 'hecha'
                 when 'cancelled' then 'cancelada'
                 else task.status end,
               'creada', public.chat_review_stamp_internal(task.created_at),
               'cerrada', public.chat_review_stamp_internal(
                 coalesce(task.completed_at, task.cancelled_at)),
               'vence', to_char(task.due_date, 'YYYY-MM-DD'),
               'trabajo', (
                 select task_job.job_number
                   from public.mechanic_jobs task_job
                  where task_job.tenant_id = task.tenant_id
                    and task_job.id = task.linked_job_id
               ),
               'la_dejo', case when exists (
                   select 1
                     from public.chat_review_actions source
                    where source.tenant_id = task.tenant_id
                      and source.result->>'task_id' = task.id::text
                 ) then 'Claude' else 'una persona' end
             )) order by task.created_at desc)
        from (
          select t.*
            from public.smart_tasks t
           where t.tenant_id = v_review.tenant_id
             and (t.linked_customer_id = v_customer_id
                  or t.linked_job_id = any (v_job_ids))
             and (t.status not in ('completed', 'cancelled')
                  or coalesce(t.completed_at, t.cancelled_at, t.updated_at)
                       > clock_timestamp() - interval '14 days')
           order by t.created_at desc
           limit 20
        ) task
    ), '[]'::jsonb),
    'propuestas_previas', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'tipo', action.kind,
               'trabajo', (
                 select action_job.job_number
                   from public.mechanic_jobs action_job
                  where action_job.tenant_id = action.tenant_id
                    and action_job.id = action.job_id
               ),
               'cuando', public.chat_review_stamp_internal(action.created_at),
               'cita', action.quote,
               'detalle', action.payload,
               'estado', action.state,
               'por_que_no', action.result->>'skip_reason'
             )) order by action.created_at desc)
        from (
          select previous_action.*
            from public.chat_review_actions previous_action
           where previous_action.tenant_id = v_review.tenant_id
             and previous_action.conversation_id = v_review.conversation_id
           order by previous_action.created_at desc
           limit 20
        ) action
    ), '[]'::jsonb)
  ));
end;
$$;

revoke all on function public.redeem_chat_review(uuid, text)
  from public, anon, authenticated;
grant execute on function public.redeem_chat_review(uuid, text) to service_role;

comment on function public.redeem_chat_review(uuid, text) is
  'chat-review canjea su boleto de un solo uso y recibe el contexto: los mensajes con quién los escribió, cómo trabaja el taller, el cliente, la ficha completa de cada trabajo (cobro, historias, avisos, garantía), las tareas y lo ya propuesto.';

-- ---------------------------------------------------------------------------
-- Lo que Claude puede consultar mientras revisa
-- ---------------------------------------------------------------------------

create or replace function public.chat_review_lookup(
  p_review_id uuid,
  p_tool text,
  p_args jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_review public.chat_reviews%rowtype;
  v_customer_id uuid;
  v_args jsonb := case when jsonb_typeof(p_args) = 'object'
    then p_args else '{}'::jsonb end;
  v_text text;
  v_number text;
  v_job public.mechanic_jobs%rowtype;
  v_message public.messages%rowtype;
  v_before bigint;
  v_tokens text[];
  v_result jsonb;
begin
  if v_role <> 'service_role' then
    raise exception 'chat-review requiere service role'
      using errcode = '42501';
  end if;

  -- Sólo mientras la revisión corre, y sólo del taller de esa revisión: el
  -- taller nunca sale de lo que pide Claude.
  select * into v_review
    from public.chat_reviews review
   where review.id = p_review_id
     and review.state = 'running'
     and review.lease_until > clock_timestamp();
  if not found then
    return jsonb_build_object('error', 'La revisión ya terminó.');
  end if;

  select binding.customer_id into v_customer_id
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  if p_tool = 'ver_trabajo' then
    v_number := upper(btrim(coalesce(v_args->>'numero', '')));
    if v_number ~ '^\d{1,6}$' then
      v_number := 'PG-' || lpad(v_number, 5, '0');
    end if;
    select * into v_job
      from public.mechanic_jobs j
     where j.tenant_id = v_review.tenant_id
       and j.deleted_at is null
       and upper(j.job_number) = v_number;
    if not found then
      return jsonb_build_object(
        'error', 'No hay un trabajo con ese número en este taller.');
    end if;
    return public.chat_review_job_card_internal(v_job)
      || jsonb_strip_nulls(jsonb_build_object(
           'cliente', (
             select customer.name
               from public.customers customer
              where customer.tenant_id = v_job.tenant_id
                and customer.id = v_job.customer_id
           ),
           'es_del_cliente_del_chat',
             v_job.customer_id is not distinct from v_customer_id
         ));

  elsif p_tool = 'ver_cliente' then
    if v_customer_id is null then
      return jsonb_build_object(
        'error', 'Este chat no está enlazado a un cliente.');
    end if;
    select jsonb_strip_nulls(jsonb_build_object(
             'nombre', customer.name,
             'cliente_desde', to_char(
               customer.created_at at time zone 'America/Santiago', 'YYYY-MM-DD'),
             'bicis', (
               select jsonb_agg(nullif(btrim(concat_ws(
                        ' ', bike.brand, bike.model, bike.year::text)), ''))
                 from public.bikes bike
                where bike.tenant_id = customer.tenant_id
                  and bike.customer_id = customer.id
                  and coalesce(bike.is_active, true)
             ),
             'trabajos', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'numero', job.job_number,
                        'estado', job.status,
                        'es_garantia', case
                          when coalesce(job.is_warranty_job, false)
                               or job.job_type = 'warranty' then true end,
                        'bici', (
                          select nullif(btrim(concat_ws(
                                   ' ', bike.brand, bike.model)), '')
                            from public.bikes bike
                           where bike.tenant_id = job.tenant_id
                             and bike.id = job.bike_id
                        ),
                        'creado', public.chat_review_stamp_internal(job.created_at),
                        'entregado', public.chat_review_stamp_internal(
                          job.delivered_at),
                        'total', public.workshop_notice_quote_total_internal(job),
                        'cobro', case
                          when job.invoice_id is null then 'sin factura'
                          when coalesce(job.is_paid, false) then 'pagado'
                          else 'facturado, sin pagar' end
                      )) order by job.created_at desc)
                 from (
                   select j.*
                     from public.mechanic_jobs j
                    where j.tenant_id = customer.tenant_id
                      and j.customer_id = customer.id
                      and j.deleted_at is null
                    order by j.created_at desc
                    limit 15
                 ) job
             ),
             'compras_en_tienda', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'factura', sale.invoice_number,
                        'fecha', to_char(sale.date, 'YYYY-MM-DD'),
                        'total', sale.total,
                        'saldo', nullif(sale.balance, 0),
                        'productos', (
                          select left(string_agg(
                                   concat(item->>'quantity', ' × ',
                                          left(item->>'product_name', 60)),
                                   ', '), 400)
                            from jsonb_array_elements(
                              case when jsonb_typeof(sale.items) = 'array'
                                then sale.items else '[]'::jsonb end) item
                        )
                      )) order by sale.date desc)
                 from (
                   select i.*
                     from public.sales_invoices i
                    where i.tenant_id = customer.tenant_id
                      and i.customer_id = customer.id
                      and i.voided_at is null
                      and coalesce(i.source, '') <> 'mechanic_job'
                      and i.date > clock_timestamp() - interval '12 months'
                    order by i.date desc
                    limit 10
                 ) sale
             ),
             'pedidos_web', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'numero', web_order.order_number,
                        'estado', web_order.status,
                        'pago', web_order.payment_status,
                        'entrega', web_order.delivery_type,
                        'total', web_order.total,
                        'creado', public.chat_review_stamp_internal(
                          web_order.created_at)
                      )) order by web_order.created_at desc)
                 from (
                   select o.*
                     from public.online_orders o
                    where o.tenant_id = customer.tenant_id
                      and o.customer_id = customer.id
                      and not coalesce(o.is_test, false)
                    order by o.created_at desc
                    limit 10
                 ) web_order
             ),
             'cotizaciones_a_pedido', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'numero', quote.quote_number,
                        'estado', quote.status,
                        'pedida', public.chat_review_stamp_internal(
                          quote.requested_at),
                        'ofrecida', public.chat_review_stamp_internal(
                          quote.offered_at)
                      )) order by quote.requested_at desc)
                 from (
                   select q.*
                     from public.customer_quotes q
                    where q.tenant_id = customer.tenant_id
                      and q.customer_id = customer.id
                    order by q.requested_at desc
                    limit 10
                 ) quote
             )
           ))
      into v_result
      from public.customers customer
     where customer.tenant_id = v_review.tenant_id
       and customer.id = v_customer_id;
    return coalesce(v_result, jsonb_build_object(
      'error', 'No se encontró al cliente.'));

  elsif p_tool = 'buscar_catalogo' then
    v_text := public.unaccent(lower(left(coalesce(v_args->>'texto', ''), 80)));
    -- Cada palabra tiene que estar; un plural se busca por su singular.
    select array_agg(distinct case when length(word) > 4
                              then regexp_replace(word, 's$', '')
                              else word end)
      into v_tokens
      from regexp_split_to_table(
             regexp_replace(v_text, '[^a-z0-9]+', ' ', 'g'), '\s+') word
     where length(word) >= 2;
    if coalesce(cardinality(v_tokens), 0) = 0 then
      return jsonb_build_object('error', 'Falta qué buscar.');
    end if;
    select jsonb_agg(found.item)
      into v_result
      from (
        select jsonb_strip_nulls(jsonb_build_object(
                 'nombre', left(regexp_replace(product.name, '\s+', ' ', 'g'), 140),
                 'sku', product.sku,
                 'tipo', case
                   when product.product_type = 'service'
                        or coalesce(product.is_service, false)
                   then 'servicio' else 'producto' end,
                 'marca', nullif(btrim(coalesce(product.brand, '')), ''),
                 'precio', product.price,
                 'stock', case
                   when product.product_type = 'service'
                        or coalesce(product.is_service, false) then null
                   else coalesce(product.inventory_qty, 0) end
               )) as item
          from public.products product
         where product.tenant_id = v_review.tenant_id
           and product.is_active
           and (
             select bool_and(
                      public.unaccent(lower(concat_ws(
                        ' ', product.name, product.sku, product.brand,
                        product.model, product.category_name)))
                        like '%' || token || '%')
               from unnest(v_tokens) token
           )
         order by (product.product_type = 'service'
                   or coalesce(product.inventory_qty, 0) > 0) desc,
                  public.similarity(
                    public.unaccent(lower(product.name)), v_text) desc,
                  product.name
         limit 8
      ) found;
    return jsonb_build_object(
      'resultados', coalesce(v_result, '[]'::jsonb),
      'nota', case when v_result is null then
        'Nada con todas esas palabras: prueba con menos palabras o con otra forma de decirlo.'
      end
    );

  elsif p_tool = 'ver_adjunto' then
    if coalesce(v_args->>'mensaje_id', '') !~*
         '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      return jsonb_build_object('error', 'Falta el id del mensaje.');
    end if;
    select * into v_message
      from public.messages m
     where m.tenant_id = v_review.tenant_id
       and m.conversation_id = v_review.conversation_id
       and m.message_sequence <= v_review.to_sequence
       and m.id = (v_args->>'mensaje_id')::uuid;
    if not found or not (v_message.metadata ? 'storage_path') then
      return jsonb_build_object(
        'error', 'Ese mensaje no tiene un adjunto guardado.');
    end if;
    return jsonb_strip_nulls(jsonb_build_object(
      'bucket', v_message.metadata->>'storage_bucket',
      'path', v_message.metadata->>'storage_path',
      'formato', v_message.metadata->>'content_type',
      'bytes', case
        when coalesce(v_message.metadata->>'size_bytes', '') ~ '^\d{1,12}$'
        then (v_message.metadata->>'size_bytes')::bigint end,
      'archivo', v_message.metadata->>'filename',
      'de', case v_message.message_direction
        when 'inbound' then 'cliente' else 'taller' end,
      'cuando', public.chat_review_stamp_internal(v_message.created_at)
    ));

  elsif p_tool = 'ver_mensajes_anteriores' then
    v_before := case
      when coalesce(v_args->>'antes_de_n', '') ~ '^\d{1,12}$'
      then (v_args->>'antes_de_n')::bigint end;
    if v_before is null then
      return jsonb_build_object(
        'error', 'Falta «antes_de_n»: el «n» del mensaje más antiguo que tienes.');
    end if;
    return jsonb_build_object('mensajes', coalesce((
      select jsonb_agg(message.item order by message.sequence)
        from (
          select m.message_sequence as sequence,
                 public.chat_review_message_json_internal(m) as item
            from public.messages m
           where m.tenant_id = v_review.tenant_id
             and m.conversation_id = v_review.conversation_id
             and m.message_sequence < v_before
           order by m.message_sequence desc
           limit 60
        ) message
    ), '[]'::jsonb));
  end if;

  return jsonb_build_object('error', 'Consulta desconocida.');
end;
$$;

revoke all on function public.chat_review_lookup(uuid, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.chat_review_lookup(uuid, text, jsonb)
  to service_role;

comment on function public.chat_review_lookup(uuid, text, jsonb) is
  'Lo que Claude consulta mientras revisa un chat: otro trabajo por su número, el historial del cliente, el catálogo con precio y stock, dónde está un adjunto del chat y los mensajes más antiguos. Sólo lectura, sólo con la revisión en curso y sólo del taller de esa revisión.';

-- ---------------------------------------------------------------------------
-- La base comprueba que lo propuesto todavía falta
-- ---------------------------------------------------------------------------

-- Por qué una tarea ya no hace falta, según el ERP: el pago que el cliente
-- dijo haber hecho ya está registrado, o las líneas del adicional ya están en
-- el trabajo. `null` cuando no se puede afirmar.
create or replace function public.chat_review_task_done_reason_internal(
  p_action public.chat_review_actions
)
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_first_at timestamptz;
  v_amount numeric;
  v_line jsonb;
  v_used uuid[] := '{}';
  v_item_id uuid;
  v_tokens text[];
begin
  if p_action.kind <> 'task' or p_action.job_id is null then
    return null;
  end if;
  select * into v_job
    from public.mechanic_jobs job
   where job.tenant_id = p_action.tenant_id
     and job.id = p_action.job_id
     and job.deleted_at is null;
  if not found then
    return null;
  end if;
  select min(m.created_at) into v_first_at
    from public.messages m
   where m.tenant_id = p_action.tenant_id
     and m.id = any (p_action.evidence_message_ids);
  if v_first_at is null then
    return null;
  end if;

  if p_action.payload->>'tarea_tipo' = 'pago' then
    if v_job.invoice_id is null then
      return null;
    end if;
    select * into v_invoice
      from public.sales_invoices invoice
     where invoice.tenant_id = v_job.tenant_id
       and invoice.id = v_job.invoice_id;
    if not found or v_invoice.voided_at is not null then
      return null;
    end if;
    -- Pagada entera, o con un pago por ese monto registrado cerca del aviso
    -- del cliente o después (la gente avisa después de transferir, y a veces
    -- el taller lo registra antes de que avise).
    if coalesce(v_invoice.total, 0) > 0
       and coalesce(v_invoice.balance, 0) <= 0 then
      return 'already_paid';
    end if;
    v_amount := case
      when coalesce(p_action.payload->>'monto', '') ~ '^\d{1,9}(\.\d{1,2})?$'
      then (p_action.payload->>'monto')::numeric end;
    if exists (
      select 1
        from public.sales_payments payment
       where payment.tenant_id = v_job.tenant_id
         and payment.invoice_id = v_job.invoice_id
         and payment.deleted_at is null
         and payment.created_at >= v_first_at - interval '12 hours'
         and (coalesce(v_amount, 0) <= 0
              or abs(payment.amount - v_amount) < 1)
    ) then
      return 'already_paid';
    end if;
    return null;
  end if;

  if jsonb_typeof(p_action.payload->'lineas') = 'array'
     and jsonb_array_length(p_action.payload->'lineas') > 0 then
    -- Cada línea acordada tiene la suya en el trabajo: mismo precio, alguna
    -- palabra del nombre, y agregada o cambiada desde esa conversación. Una
    -- línea que estaba de antes con el mismo precio no cuenta.
    for v_line in
      select value from jsonb_array_elements(p_action.payload->'lineas')
    loop
      select array_agg(distinct case when length(word) > 4
                                then regexp_replace(word, 's$', '')
                                else word end)
        into v_tokens
        from regexp_split_to_table(
               regexp_replace(
                 public.unaccent(lower(coalesce(v_line->>'nombre', ''))),
                 '[^a-z0-9]+', ' ', 'g'), '\s+') word
       where length(word) >= 4;
      if coalesce(cardinality(v_tokens), 0) = 0 then
        return null;
      end if;
      select item.id into v_item_id
        from public.mechanic_job_items item
       where item.tenant_id = v_job.tenant_id
         and item.job_id = v_job.id
         and not (item.id = any (v_used))
         and abs(item.unit_price - (v_line->>'precio')::numeric) < 1
         and greatest(item.created_at, coalesce(item.updated_at, item.created_at))
               >= v_first_at - interval '1 hour'
         and exists (
           select 1
             from unnest(v_tokens) token
            where public.unaccent(lower(item.product_name))
                    like '%' || token || '%'
         )
       order by item.created_at
       limit 1;
      if v_item_id is null then
        return null;
      end if;
      v_used := v_used || v_item_id;
      v_item_id := null;
    end loop;
    return 'already_added';
  end if;

  return null;
end;
$$;

revoke all on function public.chat_review_task_done_reason_internal(public.chat_review_actions)
  from public, anon, authenticated, service_role;

-- Pone una acción al día con el ERP. Una propuesta que ya no hace falta (el
-- trabajo partió, el pago está, las líneas están, la entrega pasó) queda
-- descartada con su motivo; una tarea que Claude creó y que el ERP muestra
-- hecha se completa sola. Devuelve el estado en que quedó.
create or replace function public.chat_review_settle_action_internal(
  p_action_id uuid
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_task public.smart_tasks%rowtype;
  v_reason text := null;
  v_deadline timestamptz;
  v_phase text;
begin
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    return null;
  end if;

  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
    if found then
      v_phase := public.chat_review_job_phase_internal(v_job);
    end if;
  end if;

  if v_action.state = 'proposed' then
    if v_action.kind in ('quote_approval', 'deadline') and v_job.id is null then
      v_reason := 'job_gone';
    elsif v_action.kind = 'quote_approval' then
      if v_job.status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
        v_reason := 'job_closed';
      elsif not (upper(btrim(v_job.status)) = any (
                   public.chat_review_waiting_statuses_internal(
                     v_action.tenant_id)))
            and public.chat_review_job_started_internal(v_job)
      then
        v_reason := 'already_started';
      end if;
    elsif v_action.kind = 'deadline' then
      v_deadline := public.chat_review_local_time_internal(
        v_action.payload->>'plazo');
      if v_deadline is not null
         and v_job.deadline is not distinct from v_deadline then
        v_reason := 'same_deadline';
      elsif v_phase = 'complete' then
        v_reason := 'job_closed';
      elsif v_deadline is not null and v_deadline < clock_timestamp() then
        v_reason := 'expired';
      end if;
    elsif v_action.kind = 'task' then
      v_reason := public.chat_review_task_done_reason_internal(v_action);
    end if;

    if v_reason is not null then
      update public.chat_review_actions action
         set state = 'skipped',
             dismissed_at = clock_timestamp(),
             result = action.result || jsonb_build_object(
               'skip_reason', v_reason, 'settled', true)
       where action.id = v_action.id;
      return 'skipped';
    end if;
    return v_action.state;
  end if;

  if v_action.state = 'applied' and v_action.kind = 'task'
     and v_action.result->>'task_id' is not null
     and v_action.result->>'closed_reason' is null
     and v_action.result->>'lines_added_at' is null then
    v_reason := public.chat_review_task_done_reason_internal(v_action);
    if v_reason is null then
      return v_action.state;
    end if;
    select * into v_task
      from public.smart_tasks task
     where task.tenant_id = v_action.tenant_id
       and task.id::text = v_action.result->>'task_id'
     for update;
    if not found
       or v_task.status in ('completed', 'cancelled') then
      return v_action.state;
    end if;
    update public.smart_tasks task
       set status = 'completed'
     where task.id = v_task.id
       and task.tenant_id = v_action.tenant_id;
    update public.chat_review_actions action
       set result = action.result || jsonb_strip_nulls(jsonb_build_object(
             'closed_reason', v_reason,
             'closed_at', clock_timestamp(),
             'lines_added_at', case when v_reason = 'already_added'
               then clock_timestamp() end))
     where action.id = v_action.id;
  end if;
  return v_action.state;
end;
$$;

revoke all on function public.chat_review_settle_action_internal(uuid)
  from public, anon, authenticated, service_role;

-- El barrido: todo lo que Claude dejó pendiente en un taller (o en una
-- conversación o un trabajo), puesto al día con el ERP.
create or replace function public.chat_review_settle_internal(
  p_tenant_id uuid,
  p_conversation_id uuid default null,
  p_job_id uuid default null
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
  v_before text;
  v_changed integer := 0;
begin
  for v_id, v_before in
    select action.id, action.state
      from public.chat_review_actions action
     where action.tenant_id = p_tenant_id
       and (p_conversation_id is null
            or action.conversation_id = p_conversation_id)
       and (p_job_id is null or action.job_id = p_job_id)
       and action.created_at > clock_timestamp() - interval '60 days'
       and (action.state = 'proposed'
            or (action.state = 'applied'
                and action.kind = 'task'
                and action.result->>'task_id' is not null
                and action.result->>'closed_reason' is null
                and action.result->>'lines_added_at' is null
                and (action.payload->>'tarea_tipo' = 'pago'
                     or action.payload->'lineas' is not null)))
     order by action.created_at
     limit 300
  loop
    if public.chat_review_settle_action_internal(v_id)
         is distinct from v_before then
      v_changed := v_changed + 1;
    end if;
  end loop;
  return v_changed;
end;
$$;

revoke all on function public.chat_review_settle_internal(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Aplicar, con lo que el ERP muestra en ese momento
-- ---------------------------------------------------------------------------

create or replace function public.chat_review_apply_action_internal(
  p_action_id uuid,
  p_actor uuid,
  p_auto boolean
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_target public.job_statuses%rowtype;
  v_customer_id uuid;
  v_deadline timestamptz;
  v_due timestamptz;
  v_task_id uuid;
  v_before jsonb := null;
  v_result jsonb := '{}'::jsonb;
  v_state text := 'applied';
  v_closed boolean := false;
  v_waiting boolean := false;
  v_moves boolean := false;
  v_already boolean := false;
  v_error text;
begin
  -- Antes de nada, lo que el ERP muestra hoy: lo que ya está hecho no se
  -- aplica, lo pida Claude o una persona.
  if public.chat_review_settle_action_internal(p_action_id) = 'skipped' then
    return 'skipped';
  end if;

  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;
  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;

  -- Sin tomar la fila del trabajo: el cambio de estado canónico toma primero
  -- la factura y después el trabajo, y tomarlo aquí antes invertiría ese
  -- orden frente a un pago que se esté registrando.
  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
    v_closed := coalesce(
      v_job.status in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'),
      false);
  end if;

  begin
    if v_action.kind = 'quote_approval' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_target := public.chat_review_approved_status_internal(
        v_action.tenant_id);
      v_waiting := upper(btrim(v_job.status)) = any (
        public.chat_review_waiting_statuses_internal(v_action.tenant_id));
      -- Claude mueve solo un trabajo que espera el sí. Uno que todavía no
      -- parte y está en otro estado (diagnóstico, pendiente) lo mueve una
      -- persona, al aplicar.
      v_moves := v_target.id is not null
        and v_job.status_id is distinct from v_target.id
        and (v_waiting or not p_auto);
      -- Ya consta: el cliente aprobó con el botón, o este mismo sí ya se
      -- registró desde otro mensaje.
      v_already := v_job.quotation_status = 'approved'
        or exists (
          select 1
            from public.chat_review_actions other
           where other.tenant_id = v_action.tenant_id
             and other.job_id = v_job.id
             and other.kind = 'quote_approval'
             and other.state = 'applied'
             and other.id <> v_action.id
        );
      -- Ya consta y no hay adónde moverlo: nada que hacer. Un trabajo que
      -- el cliente aprobó con el botón y sigue fuera de la espera sin haber
      -- partido queda para una persona, igual que cualquier otro.
      if v_already and not v_moves and (v_waiting or not p_auto) then
        v_state := 'skipped';
        v_result := jsonb_build_object('skip_reason', 'already_approved');
      elsif p_auto and (
              v_action.confidence <> 'alta'
              or v_closed
              or not v_waiting
              or coalesce(v_job.quotation_status, 'pending')
                   not in ('pending', 'approved')
            ) then
        return 'proposed';
      else
        v_before := jsonb_build_object(
          'status', v_job.status,
          'status_id', v_job.status_id
        );
        if v_moves then
          perform public.transition_mechanic_job_status(
            v_job.id, v_target.id,
            'chat-review-approval:' || v_action.id::text);
        end if;
        if not v_already then
          perform public.log_mechanic_job_timeline(
            v_job.id, 'approved', null, null,
            left('El cliente aprobó por escrito en WhatsApp: «'
                 || v_action.quote || '»', 500));
        end if;
        v_result := jsonb_strip_nulls(jsonb_build_object(
          'total', public.workshop_notice_quote_total_internal(v_job),
          'job_status', v_job.status,
          'moved_to', case when v_moves then upper(btrim(v_target.code)) end,
          'moved_to_id', case when v_moves then v_target.id end,
          'moved_to_name', case when v_moves then v_target.name end,
          'by_button', case when v_already then true end
        ));
      end if;

    elsif v_action.kind = 'deadline' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_deadline := public.chat_review_local_time_internal(
        v_action.payload->>'plazo');
      if v_deadline is null then
        raise exception 'La fecha de entrega no se entiende.';
      end if;
      if p_auto and v_action.confidence not in ('alta', 'media') then
        return 'proposed';
      end if;
      v_before := jsonb_build_object('deadline', v_job.deadline);
      update public.mechanic_jobs job
         set deadline = v_deadline
       where job.id = v_job.id
         and job.tenant_id = v_action.tenant_id;
      v_result := jsonb_build_object('deadline', v_deadline);

    elsif v_action.kind = 'task' then
      -- Un adicional o un pago de un trabajo ya cerrado no se arregla con
      -- una tarea más: lo mira una persona.
      if p_auto and (
           v_action.confidence not in ('alta', 'media')
           or (v_closed and (v_action.payload->'lineas' is not null
                             or v_action.payload->>'tarea_tipo' = 'pago'))
         ) then
        return 'proposed';
      end if;
      -- Una tarea tiene un solo contexto: el trabajo, o el cliente cuando no
      -- hay trabajo.
      if v_job.id is null then
        select binding.customer_id into v_customer_id
          from public.whatsapp_conversation_bindings binding
         where binding.tenant_id = v_action.tenant_id
           and binding.conversation_id = v_action.conversation_id
           and binding.customer_id is not null
         order by binding.last_inbound_at desc nulls last
         limit 1;
      end if;
      v_due := public.chat_review_local_time_internal(
        (v_action.payload->>'tarea_vence') || ' 18:00');
      insert into public.smart_tasks (
        tenant_id, title, description, task_kind, visibility, status,
        priority, due_date, created_by, linked_job_id, linked_customer_id
      ) values (
        v_action.tenant_id,
        left(v_action.payload->>'tarea_titulo', 200),
        left(concat_ws(
          E'\n\n',
          nullif(v_action.payload->>'tarea_detalle', ''),
          'Del chat de WhatsApp: «' || v_action.quote || '»',
          'En el ERP: ' || nullif(v_action.payload->>'erp', ''),
          'La dejó Claude al leer el chat.'
        ), 2000),
        'task',
        'team',
        'pending',
        'normal',
        v_due,
        p_actor,
        v_job.id,
        v_customer_id
      )
      returning id into v_task_id;
      v_result := jsonb_build_object('task_id', v_task_id);

    else
      raise exception 'Tipo de acción desconocido.';
    end if;
  exception
    when others then
      get stacked diagnostics v_error = message_text;
      update public.chat_review_actions action
         set state = 'failed',
             apply_error = left(v_error, 400)
       where action.id = v_action.id;
      return 'failed';
  end;

  update public.chat_review_actions action
     set state = v_state,
         applied_at = case when v_state = 'applied'
           then clock_timestamp() end,
         applied_by = case when v_state = 'applied' then p_actor end,
         applied_auto = v_state = 'applied' and p_auto,
         dismissed_at = case when v_state = 'skipped'
           then clock_timestamp() end,
         before = v_before,
         result = v_result,
         apply_error = null
   where action.id = v_action.id;
  return v_state;
end;
$$;

revoke all on function public.chat_review_apply_action_internal(uuid, uuid, boolean)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Guardar el resultado de una revisión
-- ---------------------------------------------------------------------------

create or replace function public.finish_chat_review(
  p_review_id uuid,
  p_result jsonb,
  p_usage jsonb,
  p_model text,
  p_cost_usd numeric,
  p_error_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_review public.chat_reviews%rowtype;
  v_customer_id uuid;
  v_action jsonb;
  v_action_id uuid;
  v_kind text;
  v_job_id uuid;
  v_evidence uuid[];
  v_lines jsonb;
  v_task_kind text;
  v_state text;
  v_saved integer := 0;
  v_dropped integer := 0;
  v_repeated integer := 0;
  v_applied integer := 0;
  v_done integer := 0;
begin
  if v_role <> 'service_role' then
    raise exception 'chat-review requiere service role'
      using errcode = '42501';
  end if;

  select * into v_review
    from public.chat_reviews review
   where review.id = p_review_id
     and review.state = 'running'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_running');
  end if;

  if p_error_code is not null then
    update public.chat_reviews review
       set state = 'failed',
           error_code = left(p_error_code, 80),
           usage = coalesce(p_usage, '{}'::jsonb),
           model = left(p_model, 80),
           cost_usd = p_cost_usd,
           lease_until = null,
           finished_at = clock_timestamp()
     where review.id = v_review.id;
    perform public.chat_review_notify_failure_internal(
      v_review.tenant_id, left(p_error_code, 80));
    return jsonb_build_object('ok', true, 'state', 'failed');
  end if;

  select binding.customer_id into v_customer_id
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  for v_action in
    select value
      from jsonb_array_elements(
        case when jsonb_typeof(p_result->'acciones') = 'array'
          then p_result->'acciones' else '[]'::jsonb end
      )
     limit 12
  loop
    v_kind := case v_action->>'tipo'
      when 'aprobacion_presupuesto' then 'quote_approval'
      when 'plazo' then 'deadline'
      when 'tarea' then 'task'
    end;

    -- La prueba tiene que ser un mensaje de esta conversación, de lo leído.
    select array_agg(m.id order by m.message_sequence) into v_evidence
      from public.messages m
     where m.tenant_id = v_review.tenant_id
       and m.conversation_id = v_review.conversation_id
       and m.message_sequence <= v_review.to_sequence
       and m.id::text in (
         select jsonb_array_elements_text(
           case when jsonb_typeof(v_action->'mensajes_evidencia') = 'array'
             then v_action->'mensajes_evidencia' else '[]'::jsonb end
         )
       );

    v_job_id := null;
    if nullif(btrim(v_action->>'trabajo'), '') is not null then
      select j.id into v_job_id
        from public.mechanic_jobs j
       where j.tenant_id = v_review.tenant_id
         and j.customer_id = v_customer_id
         and j.deleted_at is null
         and j.job_number = btrim(v_action->>'trabajo');
    end if;

    if v_kind is null
       or coalesce(cardinality(v_evidence), 0) = 0
       or nullif(btrim(v_action->>'cita'), '') is null
       or nullif(btrim(v_action->>'motivo'), '') is null
       or coalesce(v_action->>'seguridad', '') not in ('alta', 'media', 'baja')
       or (v_kind in ('quote_approval', 'deadline') and v_job_id is null)
       or (v_kind = 'deadline'
           and public.chat_review_local_time_internal(v_action->>'plazo')
                 is null)
       or (v_kind = 'task' and nullif(btrim(v_action->>'tarea_titulo'), '') is null)
    then
      v_dropped := v_dropped + 1;
      continue;
    end if;

    -- Lo mismo, del mismo mensaje y para el mismo trabajo, ya se propuso en
    -- otra revisión: no se repite (ni vuelve lo que alguien deshizo).
    if exists (
      select 1
        from public.chat_review_actions previous
       where previous.tenant_id = v_review.tenant_id
         and previous.conversation_id = v_review.conversation_id
         and previous.review_id <> v_review.id
         and previous.kind = v_kind
         and previous.job_id is not distinct from v_job_id
         and previous.evidence_message_ids && v_evidence
    ) then
      v_repeated := v_repeated + 1;
      continue;
    end if;

    -- Las líneas de un adicional: nombre, cantidad y precio unitario. Sólo
    -- con trabajo, y sólo las que se entienden.
    v_lines := null;
    if v_kind = 'task' and v_job_id is not null
       and jsonb_typeof(v_action->'lineas') = 'array' then
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'nombre', left(btrim(line.value->>'nombre'), 160),
               'cantidad', (line.value->>'cantidad')::numeric,
               'precio', round((line.value->>'precio')::numeric),
               'sku', nullif(left(btrim(coalesce(line.value->>'sku', '')), 80), '')
             )) order by line.ordinality)
        into v_lines
        from jsonb_array_elements(v_action->'lineas')
               with ordinality as line(value, ordinality)
       where line.ordinality <= 8
         and jsonb_typeof(line.value) = 'object'
         and nullif(btrim(line.value->>'nombre'), '') is not null
         and case
               when coalesce(line.value->>'cantidad', '')
                      ~ '^\d{1,2}(\.\d{1,2})?$'
               then (line.value->>'cantidad')::numeric > 0
               else false
             end
         and coalesce(line.value->>'precio', '') ~ '^\d{1,8}(\.\d{1,2})?$';
    end if;
    v_task_kind := case
      when v_kind <> 'task' then null
      when v_lines is not null then 'adicional'
      when v_action->>'tarea_tipo' = 'pago' then 'pago'
      else 'otra' end;

    insert into public.chat_review_actions (
      tenant_id, review_id, conversation_id, job_id, kind, confidence,
      quote, reason, evidence_message_ids, payload, state
    ) values (
      v_review.tenant_id,
      v_review.id,
      v_review.conversation_id,
      v_job_id,
      v_kind,
      v_action->>'seguridad',
      left(btrim(v_action->>'cita'), 600),
      left(btrim(v_action->>'motivo'), 900),
      v_evidence[1:10],
      jsonb_strip_nulls(jsonb_build_object(
        'plazo', case when v_kind = 'deadline' then v_action->>'plazo' end,
        'plazo_acordado', case when v_kind = 'deadline'
          then nullif(left(btrim(v_action->>'plazo_acordado'), 200), '') end,
        'tarea_titulo', case when v_kind = 'task'
          then left(btrim(v_action->>'tarea_titulo'), 200) end,
        'tarea_detalle', case when v_kind = 'task'
          then nullif(left(btrim(v_action->>'tarea_detalle'), 1000), '') end,
        'tarea_vence', case when v_kind = 'task'
          and public.chat_review_local_time_internal(
                (v_action->>'tarea_vence') || ' 18:00') is not null
          then v_action->>'tarea_vence' end,
        'tarea_tipo', v_task_kind,
        'monto', case
          when v_task_kind = 'pago'
           and coalesce(v_action->>'monto', '') ~ '^\d{1,9}(\.\d{1,2})?$'
           and (v_action->>'monto')::numeric > 0
          then round((v_action->>'monto')::numeric) end,
        'lineas', v_lines,
        -- Lo que Claude comprobó en el ERP antes de proponerlo.
        'erp', nullif(left(btrim(coalesce(v_action->>'en_el_erp', '')), 400), '')
      )),
      'proposed'
    )
    returning id into v_action_id;
    v_saved := v_saved + 1;

    -- La base comprueba lo mismo por su cuenta: lo que ya está hecho queda
    -- descartado con su motivo, en sombra o actuando.
    v_state := public.chat_review_settle_action_internal(v_action_id);
    if v_state = 'skipped' then
      v_done := v_done + 1;
    elsif v_review.mode = 'act' then
      v_state := public.chat_review_apply_action_internal(
        v_action_id, null, true);
      if v_state = 'applied' then
        v_applied := v_applied + 1;
      elsif v_state = 'skipped' then
        v_done := v_done + 1;
      end if;
    end if;
  end loop;

  update public.chat_reviews review
     set state = 'done',
         summary = nullif(left(btrim(coalesce(p_result->>'resumen', '')), 600), ''),
         usage = coalesce(p_usage, '{}'::jsonb)
           || jsonb_build_object('acciones_guardadas', v_saved,
                                 'acciones_descartadas', v_dropped,
                                 'acciones_repetidas', v_repeated,
                                 'acciones_aplicadas', v_applied,
                                 'acciones_ya_hechas', v_done),
         model = left(p_model, 80),
         cost_usd = p_cost_usd,
         lease_until = null,
         finished_at = clock_timestamp()
   where review.id = v_review.id;

  perform public.chat_review_notify_internal(v_review.id);

  return jsonb_build_object('ok', true, 'state', 'done',
                            'saved', v_saved, 'dropped', v_dropped,
                            'applied', v_applied, 'already_done', v_done);
end;
$$;

revoke all on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)
  from public, anon, authenticated;
grant execute on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)
  to service_role;

comment on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text) is
  'chat-review entrega el resultado: cada acción se valida contra la conversación (la prueba es un mensaje leído) y los trabajos del cliente; lo inválido y lo repetido se descarta, y lo que el ERP muestra ya hecho queda descartado con su motivo. En modo «act», lo que cumple las reglas de seguridad se aplica en el mismo paso.';

-- ---------------------------------------------------------------------------
-- La agenda y lo que lee el ERP ponen al día lo pendiente antes de mostrarlo
-- ---------------------------------------------------------------------------

create or replace function public.dispatch_chat_reviews(
  p_conversation_ids uuid[] default null,
  p_force boolean default false,
  p_restart boolean default false
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_local timestamp := clock_timestamp() at time zone 'America/Santiago';
  v_row record;
  v_token text;
  v_review_id uuid;
  v_mode text;
  v_count integer := 0;
begin
  select * into v_runtime
    from public.chat_review_runtime runtime
   where runtime.singleton;
  if not found then
    return 0;
  end if;
  -- Volver a leer desde el principio es a mano y conversación por
  -- conversación: nunca un barrido.
  if p_restart and (not p_force or p_conversation_ids is null) then
    raise exception 'chat_review_restart_needs_force_and_conversations'
      using errcode = '22023';
  end if;

  -- Cada vuelta de la agenda, a cualquier hora y con la revisión encendida o
  -- no: lo que Claude dejó pendiente se pone al día con el ERP.
  if not p_force then
    perform public.chat_review_settle_internal(pending.tenant_id)
       from (
         select distinct action.tenant_id
           from public.chat_review_actions action
          where action.state in ('proposed', 'applied')
            and action.created_at > clock_timestamp() - interval '60 days'
       ) pending;
  end if;

  -- La agenda sólo corre encendida y en horario de atención. Forzar (para
  -- revisar a mano unas conversaciones) se salta el interruptor, el horario y
  -- la calma, pero nunca el boleto ni la validación.
  if not p_force and (
       not v_runtime.enabled
       or extract(hour from v_local) < 9
       or extract(hour from v_local) >= 21
     ) then
    return 0;
  end if;

  -- Una revisión que no terminó en su plazo se da por fallida, para que la
  -- conversación vuelva a la fila.
  update public.chat_reviews review
     set state = 'failed',
         error_code = coalesce(review.error_code, 'timeout'),
         token_hash = null,
         lease_until = null,
         finished_at = clock_timestamp()
   where review.state in ('dispatched', 'running')
     and review.lease_until < clock_timestamp();

  for v_row in
    select binding.tenant_id,
           binding.conversation_id,
           last_message.max_sequence,
           case when p_restart then 0
                else coalesce(previous.to_sequence, 0) end as from_sequence,
           public.chat_review_tenant_mode_internal(binding.tenant_id)
             as tenant_mode
      from (
        select distinct on (b.conversation_id)
               b.tenant_id, b.conversation_id
          from public.whatsapp_conversation_bindings b
         where b.customer_id is not null
           and (p_conversation_ids is null
                or b.conversation_id = any (p_conversation_ids))
         order by b.conversation_id, b.last_inbound_at desc nulls last
      ) binding
      join lateral (
        select max(m.message_sequence) as max_sequence,
               max(m.created_at) as last_at,
               max(m.message_sequence)
                 filter (where m.message_direction = 'inbound')
                 as max_inbound_sequence
          from public.messages m
         where m.tenant_id = binding.tenant_id
           and m.conversation_id = binding.conversation_id
      ) last_message on true
      left join lateral (
        select review.to_sequence
          from public.chat_reviews review
         where review.tenant_id = binding.tenant_id
           and review.conversation_id = binding.conversation_id
           and review.state = 'done'
         order by review.to_sequence desc
         limit 1
      ) previous on true
     where last_message.max_inbound_sequence
             > case when p_restart then 0
                    else coalesce(previous.to_sequence, 0) end
       and (p_force
            or public.chat_review_tenant_mode_internal(binding.tenant_id)
                 in ('shadow', 'act'))
       and (p_force
            or last_message.last_at < clock_timestamp()
                 - make_interval(mins => v_runtime.quiet_minutes))
       and not exists (
         select 1
           from public.chat_reviews open_review
          where open_review.conversation_id = binding.conversation_id
            and open_review.state in ('dispatched', 'running')
       )
       -- Tras una falla (sin saldo, proveedor caído) se espera media hora
       -- antes de reintentar la misma conversación.
       and (p_force or not exists (
         select 1
           from public.chat_reviews failed_review
          where failed_review.tenant_id = binding.tenant_id
            and failed_review.conversation_id = binding.conversation_id
            and failed_review.state = 'failed'
            and failed_review.finished_at
                  > clock_timestamp() - interval '30 minutes'
       ))
     order by last_message.last_at
     limit case when p_force then 30 else v_runtime.max_per_run end
  loop
    -- Una revisión forzada en un taller apagado sólo propone.
    v_mode := case when v_row.tenant_mode = 'act' then 'act' else 'shadow' end;
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.chat_reviews (
      tenant_id, conversation_id, mode, state, token_hash, lease_until,
      from_sequence, to_sequence
    ) values (
      v_row.tenant_id,
      v_row.conversation_id,
      v_mode,
      'dispatched',
      encode(extensions.digest(v_token, 'sha256'), 'hex'),
      clock_timestamp() + interval '2 minutes',
      least(v_row.from_sequence, v_row.max_sequence),
      v_row.max_sequence
    )
    returning id into v_review_id;

    perform net.http_post(
      url := v_runtime.endpoint,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('review_id', v_review_id, 'token', v_token),
      timeout_milliseconds := 10000
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.dispatch_chat_reviews(uuid[], boolean, boolean)
  from public, anon, authenticated, service_role;

comment on function public.dispatch_chat_reviews(uuid[], boolean, boolean) is
  'Agenda: pone al día con el ERP lo que Claude dejó pendiente y manda a chat-review un boleto de un solo uso por cada conversación de WhatsApp con mensajes nuevos del cliente y 10 minutos de calma, en el modo del taller. Forzar y volver a leer desde el principio, sólo desde la base.';

-- La pantalla y las notas ponen al día lo pendiente antes de leerlo: lo que
-- alguien acaba de hacer en el ERP deja de aparecer como pendiente al tiro,
-- sin esperar la próxima vuelta de la agenda.
create or replace function public.chat_review_overview_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_month_start timestamptz := date_trunc(
    'month', clock_timestamp() at time zone 'America/Santiago'
  ) at time zone 'America/Santiago';
  v_last_done timestamptz;
  v_failure jsonb;
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;

  perform public.chat_review_settle_internal(p_tenant_id);

  select * into v_runtime
    from public.chat_review_runtime runtime
   where runtime.singleton;

  select max(review.finished_at) into v_last_done
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id
     and review.state = 'done';

  -- Dejó de revisar: desde la última revisión buena sólo hay fallas. Una
  -- falla que arregla una persona se dice a la primera; una pasajera
  -- (proveedor caído, límite), recién a la tercera seguida.
  select case
           when count(*) = 0 then null
           when bool_or(review.error_code in (
                  'sin_saldo', 'clave_invalida', 'sin_permiso',
                  'sin_configuracion', 'modelo_no_disponible'))
                or count(*) >= 3
           then jsonb_build_object(
                  'code', (array_agg(review.error_code
                                     order by review.finished_at desc))[1],
                  'since', min(review.finished_at),
                  'count', count(*))
         end
    into v_failure
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id
     and review.state = 'failed'
     and review.finished_at > coalesce(v_last_done, '-infinity'::timestamptz)
     and review.finished_at > clock_timestamp() - interval '7 days';

  return jsonb_strip_nulls(jsonb_build_object(
    'mode', public.chat_review_tenant_mode_internal(p_tenant_id),
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'enabled', coalesce(v_runtime.enabled, false),
    'quiet_minutes', coalesce(v_runtime.quiet_minutes, 10),
    'last_review_at', v_last_done,
    'month_cost_usd', coalesce((
      select round(sum(review.cost_usd), 2)
        from public.chat_reviews review
       where review.tenant_id = p_tenant_id
         and review.dispatched_at >= v_month_start
    ), 0),
    'month_cap_usd', coalesce(v_runtime.monthly_cap_usd, 60),
    'failure', v_failure,
    'items', coalesce((
      select jsonb_agg(
               public.chat_review_action_json_internal(recent.action)
               order by (recent.action).created_at desc, (recent.action).id)
        from (
          select action
            from public.chat_review_actions action
           where action.tenant_id = p_tenant_id
             and action.created_at > clock_timestamp() - interval '60 days'
           order by action.created_at desc
           limit 200
        ) recent
    ), '[]'::jsonb)
  ));
end;
$$;

revoke all on function public.chat_review_overview_v1(uuid)
  from public, anon;
grant execute on function public.chat_review_overview_v1(uuid) to authenticated;

create or replace function public.chat_review_notes_v1(
  p_tenant_id uuid,
  p_conversation_id uuid default null,
  p_job_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  if p_conversation_id is null and p_job_id is null then
    raise exception 'chat_review_notes_need_a_scope' using errcode = '22023';
  end if;

  perform public.chat_review_settle_internal(
    p_tenant_id, p_conversation_id, p_job_id);

  return jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(
               public.chat_review_action_json_internal(recent.action)
               order by (recent.action).created_at, (recent.action).id)
        from (
          select action
            from public.chat_review_actions action
           where action.tenant_id = p_tenant_id
             and (p_conversation_id is null
                  or action.conversation_id = p_conversation_id)
             and (p_job_id is null or action.job_id = p_job_id)
             and action.state in ('applied', 'proposed', 'failed')
             and action.created_at > clock_timestamp() - interval '90 days'
           order by action.created_at desc
           limit 60
        ) recent
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.chat_review_notes_v1(uuid, uuid, uuid)
  from public, anon;
grant execute on function public.chat_review_notes_v1(uuid, uuid, uuid)
  to authenticated;
