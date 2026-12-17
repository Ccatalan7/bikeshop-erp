-- Cuando el presupuesto le parece caro al cliente (2026-12-17).
--
-- La hoja de ajuste (20261217180000) servía si alguien se acordaba de abrirla. Claude ya lee
-- los chats: ahora distingue «creo que es muy caro», «¿se puede prescindir de algo?» o «dale,
-- pero sin la cadena», y deja el ajuste listo. «Hoy» pone ese trabajo con «Ajustar», y la
-- hoja abre con esas líneas apagadas. Nada cambia hasta que una persona lo envía.
--
--   - Claude recibe el motivo de cada línea y cuáles son de seguridad, para no proponer
--     dejar los frenos.
--   - Un sí a una parte ya no se confunde con aprobar el presupuesto entero.
--   - La propuesta se va sola cuando alguien ajusta, reenvía, aprueba o cierra el trabajo,
--     por el camino que sea; y una lectura nueva reemplaza a la anterior.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217200000_a_quote_that_seems_expensive.sql

begin;

set local lock_timeout = '5s';

-- Si todavía se puede ajustar: está por decidir, tiene líneas y el trabajo sigue abierto.
create function public.job_quote_open_internal(p_job public.mechanic_jobs)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select p_job.id is not null and p_job.deleted_at is null
     and public.job_quote_state_refusal_internal(p_job, clock_timestamp()) is null
     and public.chat_review_job_phase_internal(p_job) is distinct from 'complete'
     and upper(btrim(coalesce(p_job.status, ''))) not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO')
     and exists (select 1 from public.mechanic_job_items item where item.tenant_id = p_job.tenant_id and item.job_id = p_job.id)
$$;

-- La línea que nombró Claude: la que se llama igual antes que la que se parece.
CREATE OR REPLACE FUNCTION public.chat_review_named_line_internal(p_tenant_id uuid, p_job_id uuid, p_name text, p_taken uuid[] DEFAULT '{}'::uuid[])
 RETURNS TABLE(id uuid, unit_price numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with words as (
    select distinct case when length(word) > 4 then regexp_replace(word, 's$', '') else word end as token
      from regexp_split_to_table(regexp_replace(public.unaccent(lower(coalesce(p_name, ''))), '[^a-z0-9]+', ' ', 'g'), '\s+') word
     where length(word) >= 4)
  select item.id, item.unit_price
    from public.mechanic_job_items item
   cross join lateral (
     select count(*) as hits from words where public.unaccent(lower(item.product_name)) like '%' || words.token || '%') shared
   where item.tenant_id = p_tenant_id and item.job_id = p_job_id and shared.hits > 0
     and not (item.id = any (coalesce(p_taken, '{}')))
   order by public.job_line_name_key_internal(item.product_name) = public.job_line_name_key_internal(p_name) desc,
            shared.hits desc, item.created_at, item.id
   limit 1
$function$;

-- La ficha que ve Claude. Si el presupuesto sigue por decidir, cada línea trae el motivo que
-- anotó el diagnóstico y si dejarla es andar con algo peligroso.
CREATE OR REPLACE FUNCTION public.chat_review_job_card_internal(p_job mechanic_jobs)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
      'por_decidir', case when public.job_quote_open_internal(p_job) then true end,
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
               'motivo', why.reason,
               'seguridad', case when why.safety then true end,
               'agregada', public.chat_review_stamp_internal(item.created_at),
               'cambiada', case
                 when item.updated_at > item.created_at + interval '1 minute'
                 then public.chat_review_stamp_internal(item.updated_at) end
             )) order by item.created_at, item.id)
        from public.mechanic_job_items item
        left join public.job_quote_lines_internal(p_job.tenant_id, p_job.id) why
          on why.item_id = item.id and public.job_quote_open_internal(p_job)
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
                 when 'released' then 'puede retirarla, sin servicio'
                 when 'quote_reminder' then 'recordatorio del presupuesto'
                 when 'pickup_reminder' then 'recordatorio de retiro'
                 when 'change_approval' then 'pedido de aprobación de un cambio'
                 when 'change_notice' then 'aviso de un cambio, autorizado por el taller'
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
         -- Lo anotado en sombra no salió ni iba a salir.
         and notice.reason is distinct from 'shadow'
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
$function$;

-- El paso que dijo el chat y la tabla no muestra. Ajustar el presupuesto falta mientras
-- siga por decidir.
CREATE OR REPLACE FUNCTION public.chat_review_step_pending_internal(p_job mechanic_jobs, p_step text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select case p_step
           when 'finish' then not job.closed
           when 'decline' then job.code not in ('RETIRO_SIN_SERVICIO', 'CANCELADO', 'ENTREGADO')
           when 'deliver' then job.code not in ('RETIRO_SIN_SERVICIO', 'CANCELADO', 'ENTREGADO')
           when 'start' then job.code <> 'EN_CURSO' and not job.closed
           when 'missing_part' then job.code <> 'ESPERANDO_REPUESTOS' and not job.closed
           when 'pause' then job.code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS') and not job.closed
           when 'approve' then job.code = any (public.chat_review_waiting_statuses_internal(p_job.tenant_id))
           when 'adjust_quote' then public.job_quote_open_internal(p_job)
           else false end
    from (select upper(btrim(p_job.status)) as code,
                 public.chat_review_job_phase_internal(p_job) is not distinct from 'complete' as closed) job
$function$;

-- Cuándo ya no hace falta ajustar: se decidió, alguien lo ajustó o lo envió de nuevo después
-- de lo que leyó Claude, o ya sacaron lo que se proponía dejar.
create function public.chat_review_adjust_done_internal(p_action public.chat_review_actions, p_job public.mechanic_jobs)
returns text
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_read_at timestamptz := coalesce(
    (select coalesce(review.started_at, review.dispatched_at) from public.chat_reviews review
      where review.tenant_id = p_action.tenant_id and review.id = p_action.review_id), p_action.created_at);
begin
  if not public.job_quote_open_internal(p_job) then
    return 'quote_closed';
  elsif exists (select 1 from public.mechanic_job_timeline event
                 where event.job_id = p_job.id and event.event_type = 'quote_adjusted' and event.created_at > v_read_at) then
    return 'quote_adjusted';
  elsif exists (select 1 from public.mechanic_job_quote_versions version
                 where version.tenant_id = p_job.tenant_id and version.job_id = p_job.id and version.last_sent_at > v_read_at) then
    return 'quote_sent';
  elsif jsonb_typeof(p_action.payload->'dejar') = 'array'
        and not exists (select 1 from jsonb_array_elements(p_action.payload->'dejar') gone
                          join public.mechanic_job_items item on item.id = (gone.value->>'linea')::uuid
                         where item.tenant_id = p_job.tenant_id and item.job_id = p_job.id) then
    return 'quote_adjusted';
  end if;
  return null;
end;
$$;

CREATE OR REPLACE FUNCTION public.chat_review_task_done_reason_internal(p_action chat_review_actions)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_first_at timestamptz;
  v_amount numeric;
  v_line jsonb;
  v_used uuid[] := '{}';
  v_item_id uuid;
  v_tokens text[];
  v_equal boolean;
  v_decided boolean;
  -- Lo acordado con precio: líneas que faltan, o el precio nuevo de una que está.
  v_lines jsonb := case
    when jsonb_typeof(p_action.payload->'lineas') = 'array' and p_action.payload->'lineas' <> '[]'::jsonb then p_action.payload->'lineas'
    when jsonb_typeof(p_action.payload->'cambios') = 'array' then p_action.payload->'cambios'
    else '[]'::jsonb end;
begin
  if p_action.kind <> 'task' then
    return null;
  end if;
  -- El paso que dijo el chat: hecho cuando la tabla lo muestra, o cuando alguien
  -- movió el trabajo después de lo que Claude leyó (20261217040000).
  if p_action.payload->>'paso' is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.tenant_id = p_action.tenant_id
       and job.id = p_action.job_id
       and job.deleted_at is null;
    if not found then
      return 'job_gone';
    end if;
    -- Mover el trabajo no es ajustar su presupuesto: eso se ve en el presupuesto.
    if p_action.payload->>'paso' = 'adjust_quote' then
      return public.chat_review_adjust_done_internal(p_action, v_job);
    end if;
    if not public.chat_review_step_pending_internal(v_job, p_action.payload->>'paso')
       or exists (
         select 1
           from public.mechanic_job_status_transitions moved
          where moved.tenant_id = p_action.tenant_id
            and moved.job_id = p_action.job_id
            and moved.occurred_at > (
              select coalesce(review.started_at, review.dispatched_at)
                from public.chat_reviews review
               where review.tenant_id = p_action.tenant_id
                 and review.id = p_action.review_id)
       ) then
      return 'already_moved';
    end if;
    return null;
  end if;
  -- Lo que no es un pago ni lleva líneas (contestar, mandar el presupuesto)
  -- se da por hecho con lo que muestran el chat y el trabajo (20261216080000).
  if coalesce(p_action.payload->>'tarea_tipo', 'otra')
       not in ('pago', 'adicional')
     and v_lines = '[]'::jsonb then
    return public.chat_review_other_task_done_internal(p_action);
  end if;
  if p_action.job_id is null then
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
  -- El precio nuevo de una línea que ya está: hecho cuando esa línea lo tiene, lo
  -- haya cambiado quien sea y cuando sea.
  if p_action.payload->>'tarea_tipo' = 'cambio' then
    select bool_and(seen.equal), bool_and(seen.equal or seen.decided) into v_equal, v_decided
      from jsonb_array_elements(v_lines) change
      left join lateral (
        select item.unit_price
          from public.mechanic_job_items item
         where item.tenant_id = v_job.tenant_id
           and item.job_id = v_job.id
           and item.id = coalesce(
                 (change->>'linea')::uuid,
                 (select line.id from public.chat_review_named_line_internal(
                    v_job.tenant_id, v_job.id, change->>'nombre') line))) item on true
      cross join lateral (
        select coalesce(abs(item.unit_price - (change->>'precio')::numeric) < 1, false) as equal,
               -- Ya no cuesta lo que costaba al leer el chat, o ya no está.
               change ? 'linea' and coalesce(abs(item.unit_price - (change->>'antes')::numeric) >= 1, true) as decided) seen;
    if v_equal then
      return 'already_added';
    elsif v_decided then
      return 'changed_since';
    end if;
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

  if jsonb_array_length(v_lines) > 0 then
    -- Cada línea acordada tiene la suya en el trabajo: mismo precio, alguna
    -- palabra del nombre, y agregada o cambiada desde esa conversación. Una
    -- línea que estaba de antes con el mismo precio no cuenta.
    for v_line in
      select value from jsonb_array_elements(v_lines)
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
$function$;

-- Al guardar lo que leyó Claude: «ajustar» es un paso del trabajo, con las líneas que
-- quedarían para después. Uno nuevo reemplaza al que había para ese trabajo.
CREATE OR REPLACE FUNCTION public.finish_chat_review(p_review_id uuid, p_result jsonb, p_usage jsonb, p_model text, p_cost_usd numeric, p_error_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  v_changes jsonb;
  v_change jsonb;
  v_line record;
  v_taken uuid[];
  v_step text;
  v_leaves jsonb;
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
    return public.finish_chat_review_case_internal(p_review_id, p_result, p_usage, p_model, p_cost_usd, p_error_code);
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

    -- En qué paso está el trabajo, según lo que escribió el taller.
    v_step := case
      when v_kind = 'task' and v_job_id is not null and v_action->>'tarea_tipo' = 'estado' then
        case v_action->>'paso' when 'terminar' then 'finish' when 'no_acepto' then 'decline' when 'empezar' then 'start'
          when 'falta_repuesto' then 'missing_part' when 'pausar' then 'pause' when 'entregado' then 'deliver' end
      -- Le parece mucho, y todavía se puede ajustar. Si ya no, es una tarea como cualquiera.
      when v_kind = 'task' and v_action->>'tarea_tipo' = 'ajustar' and exists (
             select 1 from public.mechanic_jobs job
              where job.id = v_job_id and job.tenant_id = v_review.tenant_id and public.job_quote_open_internal(job)) then 'adjust_quote'
      end;

    -- Lo mismo, del mismo mensaje y para el mismo trabajo, ya se propuso en
    -- otra revisión: no se repite (ni vuelve lo que alguien deshizo). Un mismo
    -- mensaje puede decir dos cosas: que está lista y que cuesta más.
    if exists (
      select 1
        from public.chat_review_actions previous
       where previous.tenant_id = v_review.tenant_id
         and previous.conversation_id = v_review.conversation_id
         and previous.review_id <> v_review.id
         and previous.kind = v_kind
         and previous.job_id is not distinct from v_job_id
         and previous.payload->>'paso' is not distinct from v_step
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
    -- Las que quedarían para después, por su línea del trabajo. La que no se reconoce no va.
    v_leaves := null;
    if v_action->>'tarea_tipo' = 'ajustar' then
      if v_step is not null and v_lines is not null then
        v_taken := '{}';
        for v_change in select value from jsonb_array_elements(v_lines)
        loop
          select line.* into v_line
            from public.chat_review_named_line_internal(v_review.tenant_id, v_job_id, v_change->>'nombre', v_taken) line;
          if found then
            v_taken := v_taken || v_line.id;
            v_leaves := coalesce(v_leaves, '[]'::jsonb) || jsonb_build_object('linea', v_line.id, 'nombre', v_change->>'nombre');
          end if;
        end loop;
      end if;
      v_lines := null;
    end if;
    -- El precio nuevo de una línea que ya está no es otra línea: agregarla la
    -- cobraría dos veces.
    v_changes := null;
    if v_action->>'tarea_tipo' = 'cambio' and v_lines is not null then
      v_changes := '[]'::jsonb;
      v_taken := '{}';
      for v_change in select value from jsonb_array_elements(v_lines)
      loop
        select line.* into v_line
          from public.chat_review_named_line_internal(v_review.tenant_id, v_job_id, v_change->>'nombre', v_taken) line;
        if found then
          v_taken := v_taken || v_line.id;
          v_change := v_change || jsonb_build_object('linea', v_line.id, 'antes', round(v_line.unit_price));
        end if;
        v_changes := v_changes || v_change;
      end loop;
      v_lines := null;
    end if;
    v_task_kind := case
      when v_kind <> 'task' then null
      when v_step = 'adjust_quote' then 'ajustar'
      when v_step is not null then 'estado'
      when v_changes is not null then 'cambio'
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
        'lineas', case when v_step is null then v_lines end,
        'cambios', case when v_step is null then v_changes end,
        'paso', v_step,
        'dejar', v_leaves,
        -- Ya dijo que sí a lo demás: «dale, pero sin la cadena».
        'acepta', case when v_step = 'adjust_quote' and v_action->>'paso' = 'aprueba_el_resto' then true end,
        -- Lo que Claude comprobó en el ERP antes de proponerlo.
        'erp', nullif(left(btrim(coalesce(v_action->>'en_el_erp', '')), 400), '')
      )),
      'proposed'
    )
    returning id into v_action_id;
    v_saved := v_saved + 1;
    if v_step = 'adjust_quote' then
      update public.chat_review_actions previous
         set state = 'skipped', dismissed_at = clock_timestamp(),
             result = previous.result || jsonb_build_object('skip_reason', 'superseded', 'settled', true)
       where previous.tenant_id = v_review.tenant_id and previous.job_id = v_job_id and previous.id <> v_action_id
         and previous.kind = 'task' and previous.state = 'proposed' and previous.payload->>'paso' = 'adjust_quote';
    end if;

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
$function$;

-- Lo que Claude propone dejar para después, con las líneas como están ahora y en cuánto
-- quedaría. Lo que ya salió del presupuesto no va.
create function public.chat_review_leaves_internal(p_tenant_id uuid, p_job_id uuid, p_payload jsonb)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with gone as (
    select line.item_id, line.name, line.amount, line.safety, line.rank, line.ord
      from jsonb_array_elements(case when jsonb_typeof(p_payload->'dejar') = 'array' then p_payload->'dejar' else '[]'::jsonb end) leave
      join public.job_quote_lines_internal(p_tenant_id, p_job_id) line on line.item_id::text = leave.value->>'linea'
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'agreed', case when p_payload->>'acepta' = 'true' then true end,
    'leaves', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', gone.item_id, 'name', gone.name, 'amount', round(gone.amount),
                        'safety', nullif(gone.safety, false))) order by gone.rank, gone.ord) from gone),
    'total_after', (select round(greatest(public.workshop_notice_quote_total_internal(job) - (select sum(gone.amount) from gone), 0))
                      from public.mechanic_jobs job where job.id = p_job_id and job.tenant_id = p_tenant_id)))
$$;

-- La hoja trae lo que Claude propone dejar, ya con su mensaje: se abre así y se cambia de
-- un toque.
CREATE OR REPLACE FUNCTION public.job_quote_adjust_v1(p_job_id uuid, p_conversation_id uuid DEFAULT NULL::uuid, p_out jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_now timestamptz := clock_timestamp();
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_first text;
  v_reason text;
  v_check record;
  v_version public.mechanic_job_quote_versions%rowtype;
  v_conversation uuid;
begin
  if auth.uid() is null or v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  select * into v_job from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = v_tenant and job.deleted_at is null;
  if not found then
    return public.job_quote_send_refusal_internal('job_not_found');
  end if;
  select * into v_check from public.job_quote_send_check_internal(v_job, p_conversation_id, v_now);
  v_reason := public.job_quote_state_refusal_internal(v_job, v_now);
  if v_reason is not null or v_check.reason = 'no_lines' then
    return public.job_quote_send_refusal_internal(coalesce(v_reason, v_check.reason));
  end if;
  select * into v_customer from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_tenant;
  v_first := coalesce(public.customer_greeting_internal(v_customer), 'Hola');

  if p_out is not null then
    return jsonb_build_object('ok', true, 'seen', public.job_quote_seen_internal(v_tenant, v_job.id))
      || public.job_quote_text_internal(v_job, v_first, p_out);
  end if;

  select * into v_version from public.mechanic_job_quote_versions version
   where version.tenant_id = v_tenant and version.job_id = v_job.id
   order by version.version desc limit 1;
  v_conversation := coalesce(v_check.conversation_id,
    (select message.conversation_id from public.messages message where message.id = v_version.last_message_id and message.tenant_id = v_tenant));

  return jsonb_build_object(
    'ok', true,
    'job_id', v_job.id,
    'job_number', v_job.job_number,
    'customer', v_first,
    'item', public.workshop_notice_item_internal(v_job),
    'seen', public.job_quote_seen_internal(v_tenant, v_job.id),
    'discount', round(coalesce(v_job.discount_amount, 0)),
    'version', v_version.version,
    'sent_total', v_version.total,
    'sent_at', v_version.last_sent_at,
    -- Escrito en el chat, el PDF de siempre, o por qué no se puede enviar.
    'via', case when v_check.reason is not null then null when v_check.window_open then 'chat' else 'pdf' end,
    'refusal', case when v_check.reason is not null then public.job_quote_send_refusal_internal(v_check.reason) end,
    'said', coalesce((
      select jsonb_agg(jsonb_build_object('text', said.content, 'at', said.created_at) order by said.created_at)
        from (
          select left(btrim(message.content), 280) as content, message.created_at
            from public.messages message
           where message.tenant_id = v_tenant
             and message.conversation_id = v_conversation
             and message.message_direction = 'inbound'
             and message.created_at > coalesce(v_version.last_sent_at, v_now - interval '2 days')
             and (message.type = 'text' or message.content = 'Audio recibido')
             and nullif(btrim(message.content), '') is not null
           order by message.created_at desc
           limit 3
        ) said), '[]'::jsonb),
    'lines', (
      select jsonb_agg(jsonb_build_object(
          'id', line.item_id,
          'name', line.name,
          'quantity', line.quantity,
          'unit_price', round(line.unit_price),
          'amount', round(line.amount),
          'sides', line.sides,
          'side', public.job_side_for_customer_internal(line.name, line.part, line.side),
          'reason', line.reason,
          'side_reasons', line.side_reasons,
          'safety', line.safety,
          'cleaning', coalesce(line.part = 'cleaning', false))
        order by line.rank, line.ord)
        from public.job_quote_lines_internal(v_tenant, v_job.id) line),
    'proposal', (
      select leaves.value || jsonb_build_object('id', action.id)
               || case when leaves.value ? 'leaves' then jsonb_build_object('message',
                    jsonb_build_object('ok', true, 'seen', public.job_quote_seen_internal(v_tenant, v_job.id))
                    || public.job_quote_text_internal(v_job, v_first, leaves.value->'leaves')) else '{}'::jsonb end
        from public.chat_review_actions action
       cross join lateral (select public.chat_review_leaves_internal(v_tenant, v_job.id, action.payload) as value) leaves
       where action.tenant_id = v_tenant and action.job_id = v_job.id and action.kind = 'task' and action.state = 'proposed'
         and action.payload->>'paso' = 'adjust_quote' and public.chat_review_adjust_done_internal(action, v_job) is null
       order by action.created_at desc
       limit 1)
  ) || public.job_quote_text_internal(v_job, v_first, '[]'::jsonb);
end;
$function$;

-- Al aplicar la hoja, lo que Claude había dejado de ese trabajo se pone al día ahí mismo.
CREATE OR REPLACE FUNCTION public.adjust_job_quote_v1(p_job_id uuid, p_out jsonb, p_seen text, p_then text, p_channel text DEFAULT NULL::text, p_conversation_id uuid DEFAULT NULL::uuid, p_operation_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_key text := nullif(btrim(coalesce(p_operation_key, '')), '');
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_line record;
  v_stays text;
  v_before numeric;
  v_after numeric;
  v_names text;
  v_text jsonb;
  v_result jsonb;
begin
  if v_actor is null or v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  if v_key is null or length(v_key) > 100 or p_then is null or p_then not in ('send', 'approve', 'save') then
    raise exception 'Falta qué hacer con el presupuesto.' using errcode = '22023';
  end if;
  -- Una línea que no se entiende no puede pasar por «nada que sacar»: saldría completo.
  if jsonb_typeof(p_out) is distinct from 'array' or exists (
    select 1 from jsonb_array_elements(p_out) raw
     where coalesce(raw.value->>'id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then
    raise exception 'No se entiende qué queda para después.' using errcode = '22023';
  end if;

  select * into v_job from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = v_tenant and job.deleted_at is null
   for update;
  if not found then
    return public.job_quote_send_refusal_internal('job_not_found');
  end if;

  -- La misma orden otra vez, porque la respuesta no llegó: ya está hecha.
  if exists (select 1 from public.mechanic_job_timeline event
              where event.job_id = v_job.id and event.event_type = 'quote_adjusted' and event.new_value = v_key)
     or exists (select 1 from public.mechanic_job_approvals approval
                 where approval.tenant_id = v_tenant and approval.operation_key = v_key)
     or exists (select 1 from public.whatsapp_outbox sent
                 where sent.tenant_id = v_tenant and sent.actor_id = v_actor and sent.client_message_id = 'quote-adjust:' || v_key) then
    return jsonb_build_object('ok', true, 'duplicate', true, 'then', p_then,
      'total', public.workshop_notice_quote_total_internal(v_job));
  end if;

  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null then
    return public.job_quote_send_refusal_internal(public.job_quote_state_refusal_internal(v_job, clock_timestamp()));
  end if;
  if p_seen is distinct from public.job_quote_seen_internal(v_tenant, v_job.id)
     or exists (
       select 1 from public.job_quote_out_internal(p_out) gone
         left join public.job_quote_lines_internal(v_tenant, v_job.id) line on line.item_id = gone.id
        where line.item_id is null or (gone.side is not null and not coalesce(gone.side = any (line.sides), false))) then
    return public.job_quote_send_refusal_internal('quote_changed');
  end if;

  select * into v_customer from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_tenant;
  v_before := public.workshop_notice_quote_total_internal(v_job);
  v_text := public.job_quote_text_internal(v_job, coalesce(public.customer_greeting_internal(v_customer), 'Hola'), p_out);
  if (v_text->>'lines_left')::integer = 0 or (v_text->>'total')::numeric <= 0 then
    return public.job_quote_send_refusal_internal('nothing_left');
  end if;

  begin
    for v_line in
      select line.item_id, line.name, line.sides, gone.side
        from public.job_quote_out_internal(p_out) gone
        join public.job_quote_lines_internal(v_tenant, v_job.id) line on line.item_id = gone.id
       order by line.rank, line.ord
    loop
      v_names := concat_ws(', ', v_names, v_line.name || coalesce(' ' || case v_line.side when 'front' then 'adelante' when 'rear' then 'atrás'
        when 'left' then 'izquierda' when 'right' then 'derecha' end, ''));
      if v_line.side is null then
        delete from public.mechanic_job_items item where item.id = v_line.item_id and item.tenant_id = v_tenant;
      else
        v_stays := (select one.side from unnest(v_line.sides) one(side) where one.side <> v_line.side limit 1);
        update public.mechanic_job_items item
           set quantity = 1,
               location_key = v_stays,
               service_configuration_data = case when item.service_configuration_data ? 'which_wheel'
                 then item.service_configuration_data || jsonb_build_object('which_wheel', v_stays)
                 else item.service_configuration_data end
         where item.id = v_line.item_id and item.tenant_id = v_tenant;
        -- Lo que salió es el otro lado: así vuelve, y así se sabe si después se hizo.
        update public.mechanic_job_declined_items gone
           set item = gone.item || jsonb_build_object('location_key', v_line.side)
                 || case when gone.item->'service_configuration_data' ? 'which_wheel'
                      then jsonb_build_object('service_configuration_data',
                             (gone.item->'service_configuration_data') || jsonb_build_object('which_wheel', v_line.side))
                      else '{}'::jsonb end
         where gone.id = (select newest.id from public.mechanic_job_declined_items newest
                           where newest.tenant_id = v_tenant and newest.item_id = v_line.item_id
                             and newest.origin = 'left' and newest.restored_at is null
                           order by newest.declined_at desc limit 1);
      end if;
    end loop;

    select * into v_job from public.mechanic_jobs job where job.id = v_job.id;
    v_after := public.workshop_notice_quote_total_internal(v_job);
    if v_after is distinct from (v_text->>'total')::numeric then
      -- El cliente no puede leer un total y aprobar otro.
      raise exception 'El total no calza con el mensaje: % y %', v_after, v_text->>'total' using errcode = 'P0001';
    end if;
    if v_names is not null then
      insert into public.mechanic_job_timeline (job_id, tenant_id, event_type, new_value, description, created_by, created_at)
      values (v_job.id, v_tenant, 'quote_adjusted', v_key,
        left('Presupuesto ajustado · ' || public.workshop_notice_money_internal(v_before) || ' → '
          || public.workshop_notice_money_internal(v_after) || ' · para después: ' || v_names, 500),
        v_actor, clock_timestamp());
    end if;

    v_result := case p_then
      when 'send' then public.job_quote_send_internal(v_job.id, p_conversation_id, v_text->>'text', 'quote-adjust:' || v_key)
      when 'approve' then jsonb_build_object('ok', true, 'approval',
        public.register_mechanic_job_approval_v1(v_job.id, p_channel, null, v_key))
      else jsonb_build_object('ok', true) end;
    if not coalesce((v_result->>'ok')::boolean, false) then
      raise exception 'not_sent' using errcode = 'VB409';
    end if;
  exception when sqlstate 'VB409' then
    return v_result;
  end;

  begin
    perform public.chat_review_settle_internal(v_tenant, null, v_job.id);
  exception when others then
    -- La agenda lo hace en cinco minutos: el presupuesto ya quedó.
    raise warning 'chat_review_not_settled job=% error=%', v_job.id, sqlerrm;
  end;
  return v_result || jsonb_build_object('then', p_then, 'before', v_before, 'total', v_after,
    'later_total', (v_text->>'later_total')::numeric, 'later_count', (v_text->>'later_count')::integer);
end;
$function$;

-- «Hoy»: el trabajo cuyo presupuesto le pareció caro a su dueño va con «Ajustar», antes que
-- «Responder»: ajustarlo es contestarle.
CREATE OR REPLACE FUNCTION public.agent_today_work_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), active as (
    select a.job_id, a.job_number, a.intake_kind, a.deadline
      from public.workshop_active_jobs_internal_v1(p_tenant_id) a
  ), plans as (
    select p.job_id, p.plan
      from public.mechanic_job_step_plans_internal(
             p_tenant_id, coalesce((select array_agg(job_id) from active), '{}'::uuid[])) p
  ), chats as materialized (
    select * from public.agent_today_chats_internal(p_tenant_id, p_now)
  ), asks as materialized (
    -- Lo que Claude leyó en un chat y todavía nadie resolvió.
    select action.id, action.kind, action.job_id, action.conversation_id, action.payload, action.quote, action.created_at,
           jsonb_typeof(coalesce(nullif(action.payload->'lineas', '[]'::jsonb), nullif(action.payload->'cambios', '[]'::jsonb)))
             is not distinct from 'array' as has_lines,
           -- En qué paso está el trabajo según el chat. El sí escrito a un
           -- presupuesto también es un paso.
           case when action.kind = 'quote_approval' then 'approve' else action.payload->>'paso' end as step,
           public.chat_review_task_closes_with_internal(action.payload) as closes_with,
           public.chat_review_is_complaint_internal(action.payload, action.quote) as complaint,
           told.at as told_at, told.item as told,
           public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote) as messages
      from public.chat_review_actions action
      left join lateral (
        select m.created_at as at, jsonb_strip_nulls(jsonb_build_object('at', m.created_at, 'from_customer', m.message_direction = 'inbound',
                 'by', case when m.message_direction = 'outbound'
                   then nullif(split_part(btrim(coalesce(public.erp_actor_display_name(m.sender_id, m.tenant_id), '')), ' ', 1), '') end)) as item
          from public.messages m
         where m.tenant_id = p_tenant_id
           and m.id = public.chat_review_quoted_message_internal(p_tenant_id, action.evidence_message_ids, action.quote)) told on true
     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized (
    -- Pasada su hora deja de mandar en la lista: si la bici sigue aquí, vuelve
    -- a su lugar y dice que quedó de venir.
    select visit.*, (visit.expected_from at time zone zone.z)::date = (p_now at time zone zone.z)::date
             and visit.expected_to > p_now - interval '1 hour' as today,
           jsonb_strip_nulls(jsonb_build_object('id', visit.id, 'from', visit.expected_from, 'to', visit.expected_to,
             'purpose', visit.purpose, 'said', visit.said, 'said_at', visit.said_at)) as item
      from public.customer_visits visit cross join zone
     where visit.tenant_id = p_tenant_id and visit.replaced_at is null
       and (visit.expected_to at time zone zone.z)::date >= (p_now at time zone zone.z)::date
       and visit.expected_from < p_now + interval '8 days'
  ), missing as materialized (
    select public.agent_today_missing_internal(p_tenant_id, array(
             select plans.job_id from plans where plans.plan->>'stage' in ('recepcion', 'con_cliente', 'taller'))) as by_job
  ), jobs as materialized (
    select active.job_id, active.job_number, active.intake_kind, active.deadline,
           plans.plan->>'stage' as stage, plans.plan->>'status_code' as status_code,
           -- Como se llama en la tabla de este taller.
           (select status.name from public.job_statuses status
             where status.id = job.status_id and status.tenant_id = p_tenant_id) as status_name,
           plans.plan#>>'{steps,0,code}' as step,
           coalesce((plans.plan->>'balance')::numeric, 0) as balance,
           coalesce((plans.plan->>'total')::numeric, 0) as total,
           customer.id as customer_id, customer.name as customer_name,
           nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '') as bike,
           chat.conversation_id, chat.last_at as chat_at, chat.last_text, chat.last_from_customer, chat.channel,
           chat.answered_sequence, chat.asked_at, chat.asked_text, coalesce(chat.waits_answer, false) as waits_answer,
           coalesce(chat.promised, false) as promised, job.status_updated_at,
           (plans.plan#>>'{facts,finished_at}')::timestamptz as finished_at,
           (plans.plan#>>'{facts,received_at}')::timestamptz as received_at,
           (plans.plan#>>'{facts,queued_at}')::timestamptz as queued_at,
           (plans.plan->>'quote_sent_at')::timestamptz as quote_sent_at,
           missing.by_job->(active.job_id::text) as missing,
           lines.id as lines_id, lines.created_at as lines_at,
           public.agent_today_ask_internal(lines.id, lines.payload, lines.quote, lines.created_at, lines.messages)
             || jsonb_strip_nulls(jsonb_build_object('total_after', case when lines.id is not null then (
                  select coalesce((plans.plan->>'total')::numeric, 0) + public.chat_review_lines_delta_internal(lines.payload)
                    from public.mechanic_job_items item
                   where item.tenant_id = p_tenant_id and item.job_id = active.job_id
                  having abs(coalesce(sum(item.quantity * item.unit_price), 0) - coalesce((plans.plan->>'total')::numeric, 0)) < 1) end)) as lines_item,
           public.agent_today_ask_internal(reply.id, reply.payload, reply.quote, reply.created_at, reply.messages) as reply_item,
           public.agent_today_ask_internal(quoting.id, quoting.payload, quoting.quote, quoting.created_at, quoting.messages) as quoting_item,
           said.id as said_id, said.step as said_step, said.told_at as said_at,
           public.agent_today_ask_internal(said.id, said.payload, said.quote, said.created_at, said.messages)
             || case when said.step = 'adjust_quote'
                  then public.chat_review_leaves_internal(p_tenant_id, active.job_id, said.payload) else '{}'::jsonb end as said_ask,
           case when said.id is not null then coalesce(said.told, '{}'::jsonb)
             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id) end as said_item,
           visit.id as visit_id, visit.expected_from as visit_from, coalesce(visit.today, false) as visit_today,
           visit.item as visit_item
      from active
      join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
      join plans on plans.job_id = active.job_id
      cross join missing
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join lateral (
        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.has_lines order by a.created_at desc limit 1) lines on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and (a.closes_with = 'reply' or a.complaint) order by a.created_at desc limit 1) reply on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and a.closes_with = 'quote' order by a.created_at desc limit 1) quoting on true
      left join lateral (
        -- El chat va más adelante que la tabla, y nadie movió el trabajo desde
        -- que Claude lo leyó.
        select a.* from asks a where a.job_id = active.job_id and a.step is not null
           and public.chat_review_step_pending_internal(job, a.step)
           -- Mover el trabajo no contesta lo del precio.
           and (a.step = 'adjust_quote' or coalesce(job.status_updated_at, job.created_at) <= a.created_at)
         order by a.created_at desc limit 1) said on true
      left join lateral (
        -- Quien viene a dejar otra bici no viene por este trabajo.
        select v.id, v.expected_from, v.today, v.item from visits v
         where v.job_id = active.job_id
            or (v.job_id is null and v.customer_id = job.customer_id and v.purpose <> 'dropoff')
         order by v.expected_from limit 1) visit on true
  ), picked as materialized (
    select jobs.job_id, pick.place, pick.kind, pick.grp, pick.rank, pick.sort_at
      from jobs
      cross join lateral (
        select v.place, v.kind, v.grp, v.rank, v.sort_at
          from (values
            -- Lo acordado en el chat con líneas que el trabajo no tiene, o con
            -- otro precio.
            (1, 'job_lines', 'first', 10, jobs.lines_at, jobs.lines_id is not null),
            -- Le pareció caro. Para las versiones que no lo conocen, es contestarle.
            (1.5, 'job_reply', 'first', case when jobs.promised then 8 else 11 end, jobs.said_at, jobs.said_step = 'adjust_quote'),
            (2, 'job_reply', 'first', case when jobs.promised then 8 else 20 end, jobs.asked_at, jobs.waits_answer),
            -- El taller ya lo dijo en el chat y falta en la tabla. Va con el tipo
            -- de siempre para las versiones que no conocen `said`.
            (3, case jobs.stage when 'taller' then 'job_workshop' when 'recepcion' then 'job_diagnose' when 'para_retirar' then 'job_pickup'
                  else case when jobs.visit_today then 'visit' else 'ask' end end,
                case when jobs.visit_today then 'pickup' else 'first' end, case when jobs.visit_today then 4 else 12 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.said_at),
                jobs.said_step in ('finish', 'decline', 'deliver', 'approve')),
            (4, 'job_quote', 'first', 30, jobs.received_at,
                jobs.step in ('send_quote', 'resend_quote')
                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null))),
            -- El presupuesto salió sin algo que pide el diagnóstico: antes de que
            -- conteste es cuando sirve.
            (4.5, 'job_quote', 'first', 35, jobs.quote_sent_at,
                jobs.missing is not null and jobs.stage = 'con_cliente' and jobs.quote_sent_at > p_now - interval '4 days'),
            -- Terminada, y quedó de venir o se conversó hace poco.
            (5, 'job_pickup', 'pickup', case when jobs.visit_today then 5 when jobs.visit_id is null then 10 else 30 end,
                jobs.visit_from,
                jobs.stage = 'para_retirar'
                and (jobs.visit_id is not null or jobs.chat_at > p_now - interval '72 hours')),
            -- Primero la que vienen a buscar hoy, después la prometida, después
            -- la que ya está en curso.
            (6, 'job_workshop', 'workshop', case when jobs.visit_today then 2
                                                 when jobs.deadline < p_now + interval '1 day' then 5
                                                 when jobs.status_code = 'EN_CURSO' then 10 else 20 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.deadline, jobs.queued_at, jobs.received_at),
                jobs.stage = 'taller' and jobs.status_code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS')),
            (7, 'job_diagnose', 'workshop', case when jobs.visit_today then 3 else 60 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.received_at),
                jobs.stage = 'recepcion' and coalesce(jobs.intake_kind, '') in ('bike', 'component')
                and jobs.quote_sent_at is null),
            -- Viene hoy por un trabajo que ninguna regla de arriba muestra.
            (8, 'visit', 'pickup', 5, jobs.visit_from, jobs.visit_today),
            (9, 'job_unclaimed', 'calm', 20, jobs.finished_at, jobs.stage = 'para_retirar'),
            (10, 'job_paused', 'calm', 30, jobs.status_updated_at,
                jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'),
            (11, 'job_no_answer', 'calm', 40, jobs.quote_sent_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at < p_now - interval '4 days'
                and coalesce(jobs.chat_at, jobs.quote_sent_at) < p_now - interval '3 days'),
            (12, 'job_open_quote', 'calm', 50, jobs.received_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at is null
                and jobs.received_at < p_now - interval '10 days')
          ) v(place, kind, grp, rank, sort_at, applies)
         where v.applies
         order by v.place
         limit 1) pick
  )
  select case
           -- Desde que contestó una persona: más mensajes del cliente son la
           -- misma cosa por hacer.
           when picked.place = 2 then 'job:' || jobs.job_id || ':reply:' || jobs.answered_sequence
           when picked.place = 1 then 'ask:' || jobs.lines_id
           when picked.place in (1.5, 3) then 'ask:' || jobs.said_id
           when picked.place = 8 then 'visit:' || jobs.visit_id
           else 'job:' || jobs.job_id || ':' || picked.kind end,
         picked.kind, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,
         -- Una marca vale hasta que haya algo nuevo: otro mensaje, otro estado.
         case when picked.place = 2 then jobs.asked_at when picked.place in (1, 1.5, 3) then null
              when picked.place = 8 then (jobs.visit_item->>'said_at')::timestamptz else jobs.status_updated_at end,
         jsonb_strip_nulls(jsonb_build_object(
           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike,
             'stage', jobs.stage, 'status', jobs.status_code, 'status_name', jobs.status_name, 'step', jobs.step, 'total', jobs.total,
             'balance', jobs.balance, 'deadline', jobs.deadline, 'since', case case when picked.place = 4.5 then 'sent' else picked.kind end
               when 'sent' then jobs.quote_sent_at when 'job_pickup' then jobs.finished_at when 'job_unclaimed' then coalesce(jobs.finished_at, jobs.status_updated_at)
               when 'job_paused' then jobs.status_updated_at when 'job_no_answer' then jobs.quote_sent_at
               when 'job_workshop' then coalesce(jobs.queued_at, jobs.status_updated_at) else jobs.received_at end),
           'customer', case when jobs.customer_id is not null
             then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
           'conversation_id', jobs.conversation_id,
           'visit', jobs.visit_item,
           'said', jobs.said_item,
           'missing', jobs.missing || jsonb_strip_nulls(jsonb_build_object('sent', case when picked.place = 4.5 then jobs.quote_sent_at end)),
           'chat', case
             when picked.place = 2 then jsonb_build_object('text', left(jobs.asked_text, 240), 'at', jobs.asked_at,
               'from_customer', true, 'channel', jobs.channel, 'promised', nullif(jobs.promised, false))
             when jobs.chat_at > p_now - interval '10 days' then jsonb_build_object('text', left(jobs.last_text, 240),
               'at', jobs.chat_at, 'from_customer', jobs.last_from_customer, 'channel', jobs.channel) end,
           'ask', case picked.place when 1 then jobs.lines_item when 1.5 then jobs.said_ask when 2 then jobs.reply_item when 3 then jobs.said_ask
                                    when 4 then coalesce(jobs.quoting_item, jobs.reply_item) end))
    from picked join jobs using (job_id)

  union all
  -- Quien escribió sin tener un trabajo activo. Si Claude ya leyó qué pide, va
  -- con ese título.
  select 'chat:' || c.conversation_id || ':' || c.answered_sequence, 'chat_reply', 'first', 'shop',
         case when c.promised then 8 else 25 end::numeric, c.asked_at, c.asked_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', c.customer_id,
             'name', coalesce((select customer.name from public.customers customer
                                where customer.id = c.customer_id and customer.tenant_id = p_tenant_id), c.contact_name)),
           'conversation_id', c.conversation_id,
           'ask', (select public.agent_today_ask_internal(a.id, a.payload, a.quote, a.created_at, a.messages) from asks a
                    where a.conversation_id = c.conversation_id and a.kind = 'task' and (a.closes_with = 'reply' or a.complaint)
                    order by a.created_at desc limit 1),
           'chat', jsonb_build_object('text', left(c.asked_text, 240), 'at', c.asked_at, 'from_customer', true,
             'channel', c.channel, 'promised', nullif(c.promised, false))))
    from chats c
   where c.waits_answer
     and not exists (select 1 from jobs where jobs.conversation_id = c.conversation_id)

  union all
  -- Quien quedó de venir hoy y no es por un trabajo que ya está en la lista.
  select 'visit:' || v.id, 'visit', 'pickup', 'shop', 5::numeric, v.expected_from, v.said_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', v.customer_id, 'name', coalesce(customer.name, c.contact_name)),
           'conversation_id', v.conversation_id, 'visit', v.item))
    from visits v
    left join public.customers customer on customer.id = v.customer_id and customer.tenant_id = p_tenant_id
    left join chats c on c.conversation_id = v.conversation_id
   where v.today
     and not exists (select 1 from jobs where jobs.visit_id = v.id or jobs.job_id = v.job_id
                       or (v.purpose <> 'dropoff' and jobs.customer_id = v.customer_id))
     -- Ya vino: su trabajo se abrió o se cerró después de que lo dijo, también
     -- si se llevó la bici sin arreglarla.
     and not exists (
       select 1 from public.mechanic_jobs job
        where job.tenant_id = p_tenant_id and job.customer_id = v.customer_id and job.deleted_at is null
          and greatest(job.created_at, job.delivered_at,
                case when not exists (select 1 from active where active.job_id = job.id) then job.status_updated_at end) > v.said_at)

  union all
  -- Lo que Claude leyó y no es lo que ya dice la fila de su trabajo o de su chat.
  -- Un reclamo no espera a que haya calma.
  select 'ask:' || asks.id, 'ask', case when asks.complaint then 'first' else 'calm' end, 'shop',
         case when asks.complaint then 9 else 10 end::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asks.conversation_id,
           'job', (select jsonb_build_object('id', job.id, 'number', job.job_number,
                     'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''))
                     from public.mechanic_jobs job
                     left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
                    where job.id = asks.job_id and job.tenant_id = p_tenant_id),
           'customer', coalesce(
             case when jobs.customer_id is not null then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
             (select jsonb_build_object('id', c.customer_id, 'name', coalesce(customer.name, c.contact_name))
                from chats c
                left join public.customers customer on customer.id = c.customer_id and customer.tenant_id = p_tenant_id
               where c.conversation_id = asks.conversation_id limit 1)),
           'ask', public.agent_today_ask_internal(asks.id, asks.payload, asks.quote, asks.created_at, asks.messages)))
    from asks
    left join jobs on jobs.job_id = asks.job_id
    left join picked on picked.job_id = asks.job_id
   where asks.kind = 'task'
     and not ((asks.closes_with = 'reply' or asks.complaint)
              and exists (select 1 from chats c where c.conversation_id = asks.conversation_id and c.waits_answer)
              and (jobs.job_id is null or picked.place = 2))
     and (jobs.job_id is null
          or (not asks.has_lines and asks.step is null
              -- El presupuesto ya es la fila del trabajo, o lo será.
              and not (asks.closes_with = 'quote' and jobs.step in ('prepare_quote', 'send_quote', 'resend_quote'))
              and not (picked.place = 4 and asks.closes_with = 'reply')))
$function$;

-- Cómo lo dice el asistente: «Ajustar el presupuesto de Ana · quedaría en $67.000».
CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_kind = 'job_reply' and p_data#>>'{said,step}' = 'adjust_quote' then 'Ajustar el presupuesto de ' || coalesce(who, number)
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{missing,sent}' is not null then 'Completar el presupuesto de '
                                 when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total)
           || coalesce(', quedaría en ' || public.agent_money_internal(case when p_data#>>'{said,step}' = 'adjust_quote' then (p_data#>>'{ask,total_after}')::numeric end)
                       || ' sin ' || (select string_agg(lower(gone->>'name'), ', ') from jsonb_array_elements(p_data#>'{ask,leaves}') gone), '') end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

revoke all on function public.job_quote_open_internal(public.mechanic_jobs) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_adjust_done_internal(public.chat_review_actions, public.mechanic_jobs) from public, anon, authenticated, service_role;
revoke all on function public.chat_review_leaves_internal(uuid, uuid, jsonb) from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';

commit;
