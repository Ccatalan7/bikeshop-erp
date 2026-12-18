-- Deshace 20261218186000_a_pending_whose_job_already_ended.sql: vuelven lo que mueve a
-- cada pendiente y sus hechos de 20261218185000, y el cierre sin comparar la huella.
--
-- Correr con:
--   VINABIKE_DB_WRITE_CONFIRM=production bash scripts/db/query.sh production --write \
--     --file supabase/manual_checks/recovery/rollback_20261218186000_a_pending_whose_job_already_ended.sql

begin;

set local lock_timeout = '5s';

create or replace function public.agent_open_watch_internal(p_title text, p_payload jsonb, p_quote text, p_loose boolean)
returns text[]
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  with task as (
    select lower(btrim(coalesce(p_title, ''))) as title,
           coalesce(p_payload, jsonb_build_object('tarea_titulo', p_title)) as payload
  ), read as (
    select task.title, task.payload,
           public.chat_review_task_closes_with_internal(task.payload) as closes,
           public.chat_review_is_complaint_internal(task.payload, p_quote) as complaint
      from task
  ), known as (
    select read.complaint,
           array(select distinct kind from unnest(
                case when read.payload->>'tarea_tipo' = 'pago' then array['payment'] else '{}'::text[] end
             || case when read.payload->>'tarea_tipo' in ('adicional', 'cambio', 'ajustar')
                       or jsonb_typeof(read.payload->'lineas') = 'array' or jsonb_typeof(read.payload->'cambios') = 'array'
                     then array['job_line', 'quote_sent', 'quote_decided', 'delivery'] else '{}'::text[] end
             || case when read.payload->>'tarea_tipo' = 'estado' then array['job_status', 'delivery'] else '{}'::text[] end
             || case when read.closes = 'reply' then array['message_out', 'message_in'] else '{}'::text[] end
             || case when read.closes = 'quote' then array['quote_sent', 'quote_decided', 'job_line', 'message_in'] else '{}'::text[] end
             || case when read.title ~ '^(comprar|traer|conseguir|pedir|encargar|reponer)\M' then array['purchase'] else '{}'::text[] end
             || case when read.title ~ '^(corregir|actualizar|completar|cambiar|arreglar|anotar)\M'
                       and read.title ~ '(modelo|marca|talla|ficha|\maro|color|serie|a[nñ]o)' then array['bike_sheet'] else '{}'::text[] end
             || case when read.title ~ '(inventario|stock|conteo|contar)' then array['stock_count', 'purchase'] else '{}'::text[] end
             || case when public.agent_task_moot_after_delivery_internal(read.title)
                     then array['delivery', 'job_line', 'job_status'] else '{}'::text[] end
           ) kind order by kind) as kinds
      from read
  )
  select case
    -- Un reclamo lo cierra una persona: no hay nada que volver a mirar.
    when known.complaint then '{}'::text[]
    when cardinality(known.kinds) > 0 then known.kinds
    -- Lo que no se sabe qué lo cierra mira todo lo de antes.
    when p_loose then array['purchase', 'named_job', 'stock_count']
    else array['message_in', 'message_out', 'job_line', 'job_status', 'quote_sent', 'quote_decided', 'delivery',
               'bike_sheet', 'payment', 'invoice']
  end
  from known
$function$;

create or replace function public.agent_open_evidence_internal(p_tenant_id uuid, p_subject text default null)
returns table (item_kind text, item_id uuid, subject text, kind text, ref text, rev text, at timestamptz)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with items as materialized (
    select item.item_kind, item.item_id, item.subject, item.customer_id, item.job_id, item.left_at, item.title,
           coalesce(action.conversation_id, source.conversation_id) as conversation_id,
           public.agent_open_watch_internal(item.title, coalesce(action.payload, source.payload), item.quote,
                                            item.job_id is null and item.customer_id is null) as kinds
      from public.agent_open_items_internal(p_tenant_id) item
      left join public.chat_review_actions action
        on item.item_kind = 'action' and action.id = item.item_id and action.tenant_id = p_tenant_id
      left join public.chat_review_actions source
        on item.item_kind = 'task' and source.tenant_id = p_tenant_id and source.state = 'applied'
       and source.result->>'task_id' = item.item_id::text
     where p_subject is null or item.subject = p_subject
  ), convs as materialized (
    select distinct items.item_kind, items.item_id, conv.id as conversation_id
      from items
      cross join lateral (
        select items.conversation_id as id
        union
        select binding.conversation_id from public.whatsapp_conversation_bindings binding
         where binding.tenant_id = p_tenant_id and binding.customer_id = items.customer_id
      ) conv
     where conv.id is not null and items.kinds && array['message_in', 'message_out']
  ), jobs as materialized (
    select distinct items.item_kind, items.item_id, job.id as job_id, job.bike_id
      from items
      join public.mechanic_jobs job
        on job.tenant_id = p_tenant_id and job.deleted_at is null
       and (job.id = items.job_id
            or (items.job_id is null and items.customer_id is not null and job.customer_id = items.customer_id
                and (job.status not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO') or job.updated_at > items.left_at)))
     where items.kinds && array['job_line', 'job_status', 'quote_sent', 'quote_decided', 'delivery', 'bike_sheet']
  ), words as materialized (
    select items.item_kind, items.item_id, public.agent_open_words_internal(items.title) as w
      from items
     where items.kinds && array['purchase', 'stock_count']
  )
  -- Mensajes de esa conversación (y de las del cliente). Lo que mandó solo el ERP no cuenta.
  select items.item_kind, items.item_id, items.subject,
         case m.message_direction when 'inbound' then 'message_in' else 'message_out' end,
         'm:' || m.id, coalesce(m.external_status, '') || '/' || coalesce(m.metadata->>'whatsapp_status', ''), m.created_at
    from items
    join convs on convs.item_kind = items.item_kind and convs.item_id = items.item_id
    join public.messages m on m.tenant_id = p_tenant_id and m.conversation_id = convs.conversation_id
   where m.created_at > items.left_at and coalesce(m.type, 'text') <> 'system'
     and ((m.message_direction = 'inbound' and 'message_in' = any (items.kinds))
          or (m.message_direction = 'outbound' and 'message_out' = any (items.kinds)
              and not public.chat_after_hours_is_automatic_internal(m.metadata)))
  union all
  -- Líneas del trabajo: lo que se agregó o cambió, y cuántas hay.
  select items.item_kind, items.item_id, items.subject, 'job_line', 'l:' || line.id,
         md5(concat_ws('|', line.product_id, line.service_product_id, line.quantity, line.unit_price, line.total_price,
                       line.job_bike_id, line.item_type)),
         greatest(line.created_at, line.updated_at)
    from items
    join jobs on jobs.item_kind = items.item_kind and jobs.item_id = items.item_id
    join public.mechanic_job_items line on line.tenant_id = p_tenant_id and line.job_id = jobs.job_id
   where 'job_line' = any (items.kinds) and greatest(line.created_at, line.updated_at) > items.left_at
  union all
  select items.item_kind, items.item_id, items.subject, 'job_line', 'l#:' || jobs.job_id,
         (select count(*)::text from public.mechanic_job_items line where line.tenant_id = p_tenant_id and line.job_id = jobs.job_id),
         null::timestamptz
    from items
    join jobs on jobs.item_kind = items.item_kind and jobs.item_id = items.item_id
   where 'job_line' = any (items.kinds)
  union all
  select items.item_kind, items.item_id, items.subject, 'job_status', 'js:' || job.id, job.status, job.status_updated_at
    from items
    join jobs on jobs.item_kind = items.item_kind and jobs.item_id = items.item_id
    join public.mechanic_jobs job on job.id = jobs.job_id
   where 'job_status' = any (items.kinds) and job.status_updated_at > items.left_at
  union all
  select items.item_kind, items.item_id, items.subject, 'quote_sent', 'q:' || version.id,
         concat_ws('|', version.sends, version.last_sent_at), version.last_sent_at
    from items
    join jobs on jobs.item_kind = items.item_kind and jobs.item_id = items.item_id
    join public.mechanic_job_quote_versions version on version.tenant_id = p_tenant_id and version.job_id = jobs.job_id
   where 'quote_sent' = any (items.kinds) and version.last_sent_at > items.left_at
  union all
  select items.item_kind, items.item_id, items.subject, 'quote_decided', 'qd:' || job.id,
         concat_ws('|', job.quotation_status, job.approved_by_customer), coalesce(job.approved_at, job.updated_at)
    from items
    join jobs on jobs.item_kind = items.item_kind and jobs.item_id = items.item_id
    join public.mechanic_jobs job on job.id = jobs.job_id
   where 'quote_decided' = any (items.kinds) and job.quotation_status in ('approved', 'rejected')
     and coalesce(job.approved_at, job.updated_at) > items.left_at
  union all
  select items.item_kind, items.item_id, items.subject, 'delivery', 'd:' || event.id, event.event_kind, event.occurred_at
    from items
    join jobs on jobs.item_kind = items.item_kind and jobs.item_id = items.item_id
    join public.mechanic_job_delivery_events event on event.tenant_id = p_tenant_id and event.job_id = jobs.job_id
   where 'delivery' = any (items.kinds) and event.occurred_at > items.left_at
  union all
  select items.item_kind, items.item_id, items.subject, 'bike_sheet', 'b:' || bike.id,
         md5(concat_ws('|', bike.brand, bike.model, bike.year, bike.color, bike.frame_size, bike.wheel_size, bike.bike_type,
                       bike.serial_number)),
         bike.updated_at
    from items
    join public.bikes bike
      on bike.tenant_id = p_tenant_id
     and (bike.customer_id = items.customer_id
          or bike.id in (select jobs.bike_id from jobs where jobs.item_kind = items.item_kind and jobs.item_id = items.item_id))
   where 'bike_sheet' = any (items.kinds) and bike.updated_at > items.left_at
  union all
  select items.item_kind, items.item_id, items.subject, 'payment', 'p:' || payment.id,
         concat_ws('|', payment.amount, payment.deleted_at is not null),
         greatest(payment.created_at, payment.deleted_at)
    from items
    join public.sales_invoices invoice on invoice.tenant_id = p_tenant_id and invoice.customer_id = items.customer_id
    join public.sales_payments payment on payment.tenant_id = p_tenant_id and payment.invoice_id = invoice.id
   where 'payment' = any (items.kinds) and greatest(payment.created_at, payment.deleted_at) > items.left_at
  union all
  select items.item_kind, items.item_id, items.subject, 'invoice', 'i:' || invoice.id,
         concat_ws('|', invoice.status, invoice.total, invoice.paid_amount, invoice.balance), invoice.updated_at
    from items
    join public.sales_invoices invoice on invoice.tenant_id = p_tenant_id and invoice.customer_id = items.customer_id
   where 'invoice' = any (items.kinds) and invoice.updated_at > items.left_at
  union all
  -- Compras parecidas: todas, no las ocho más parecidas.
  select items.item_kind, items.item_id, items.subject, 'purchase', 'pi:' || purchase.id || ':' || line.n,
         md5(concat_ws('|', line.value->>'product_name', line.value->>'quantity', purchase.status)), purchase.created_at
    from items
    join words on words.item_kind = items.item_kind and words.item_id = items.item_id
    join public.purchase_invoices purchase
      on purchase.tenant_id = p_tenant_id and purchase.created_at > items.left_at
     and coalesce(purchase.status, '') not in ('cancelled', 'void', 'voided')
    cross join lateral jsonb_array_elements(case when jsonb_typeof(purchase.items) = 'array' then purchase.items else '[]'::jsonb end)
         with ordinality as line(value, n)
   where 'purchase' = any (items.kinds) and cardinality(words.w) > 0
     and (select count(*) from unnest(words.w) token
           where public.mail_fold_internal(coalesce(line.value->>'product_name', '')) ~ case
             when token ~ '^\d+$' then '(^|[^a-z0-9.,/])' || token || '([^0-9]|$)'
             else '(^|[^a-z0-9])' || token end) >= greatest(1, ceil(cardinality(words.w) / 2.0))
  union all
  select items.item_kind, items.item_id, items.subject, 'stock_count', 'sc:' || counted.id, counted.counted::text, counted.counted_at
    from items
    join words on words.item_kind = items.item_kind and words.item_id = items.item_id
    join public.stock_counts counted on counted.tenant_id = p_tenant_id and counted.counted_at > items.left_at
    join public.products product on product.id = counted.product_id and product.tenant_id = p_tenant_id
   where 'stock_count' = any (items.kinds) and cardinality(words.w) > 0
     and (select count(*) from unnest(words.w) token
           where public.mail_fold_internal(coalesce(product.name, '')) ~ ('(^|[^a-z0-9])' || token))
         >= greatest(1, ceil(cardinality(words.w) / 2.0))
  union all
  -- Una tarea suelta que nombra una bici: el trabajo de esa bici.
  select items.item_kind, items.item_id, items.subject, 'named_job', 'nj:' || job.id, job.status, job.status_updated_at
    from items
    cross join lateral public.agent_open_named_jobs_internal(p_tenant_id, items.title, items.left_at) job
   where 'named_job' = any (items.kinds) and job.status_updated_at > items.left_at
$function$;

CREATE OR REPLACE FUNCTION public.agent_open_apply_internal(p_verdict_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_seen public.agent_open_verdicts%rowtype;
  v_item record;
  v_looked_at timestamptz;
  v_done boolean := false;
begin
  select * into v_seen from public.agent_open_verdicts seen where seen.id = p_verdict_id and seen.applied_at is null for update;
  if not found or v_seen.verdict not in ('done', 'gone') or nullif(btrim(v_seen.proof), '') is null then
    return false;
  end if;
  if public.agent_item_reopened_internal(v_seen.tenant_id,
       case when v_seen.item_kind = 'action' then v_seen.item_id end,
       case when v_seen.item_kind = 'task' then v_seen.item_id end) then
    return false;
  end if;
  select item.title, item.detail, item.quote, item.by_claude into v_item
    from public.agent_open_items_internal(v_seen.tenant_id) item
   where item.item_kind = v_seen.item_kind and item.item_id = v_seen.item_id;
  if not found or v_item.title is null
     or lower(concat_ws(' ', v_item.title, v_item.detail, v_item.quote)) ~ '(reclam|sernac|devoluci|reembols|garant)' then
    return false;
  end if;
  -- Se cierra lo mismo que se juzgó: si alguien cambió el pendiente después, se vuelve a mirar.
  if v_seen.title is distinct from v_item.title then
    return false;
  end if;
  select coalesce(checked.started_at, checked.dispatched_at) into v_looked_at
    from public.agent_open_checks checked where checked.id = v_seen.check_id;
  if v_seen.item_kind = 'task' and exists (
       select 1 from public.smart_tasks task
        where task.id = v_seen.item_id and task.tenant_id = v_seen.tenant_id
          and (task.updated_at > v_looked_at
               or (not v_item.by_claude and task.status <> 'pending'))) then
    return false;
  end if;
  if not v_item.by_claude and v_seen.proof_at is null then
    return false;
  end if;

  if v_seen.item_kind = 'task' then
    update public.smart_tasks task
       set status = case v_seen.verdict when 'done' then 'completed' else 'cancelled' end
     where task.id = v_seen.item_id and task.tenant_id = v_seen.tenant_id and task.status in ('pending', 'in_progress', 'blocked');
    v_done := found;
    -- La propuesta de donde salió la tarea sabe por qué se cerró.
    update public.chat_review_actions action
       set result = action.result || jsonb_build_object('closed_reason', 'seen_' || v_seen.verdict, 'closed_at', clock_timestamp(),
                                                        'closed_proof', v_seen.proof)
     where action.tenant_id = v_seen.tenant_id and action.kind = 'task' and action.state = 'applied'
       and action.result->>'task_id' = v_seen.item_id::text and v_done;
  else
    update public.chat_review_actions action
       set state = 'skipped', dismissed_at = clock_timestamp(),
           result = action.result || jsonb_build_object('skip_reason', 'seen_' || v_seen.verdict, 'settled', true,
                                                        'closed_proof', v_seen.proof)
     where action.id = v_seen.item_id and action.tenant_id = v_seen.tenant_id and action.state = 'proposed';
    v_done := found;
  end if;
  if v_done then
    update public.agent_open_verdicts seen set applied_at = clock_timestamp() where seen.id = v_seen.id;
  end if;
  return v_done;
end;
$function$;

commit;
