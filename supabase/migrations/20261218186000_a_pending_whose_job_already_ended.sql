-- Un pendiente cuyo trabajo ya terminó también se mira (2026-12-18, R-125).
--
-- GPT, al revisar `20261218185000`, encontró dos pendientes que podían quedar dormidos:
-- * una tarea suelta que pide algo de un trabajo («Hacer el trabajo de la Phoenix») no
--   tiene trabajo vinculado, así que sólo lo encuentra por el nombre de la bici;
-- * un pendiente cuyo trabajo ya había terminado al anotarlo nunca tenía un hecho
--   posterior, así que nunca se miraba aunque ya no correspondiera.
-- Ahora el trabajo que ya terminó cuenta como un hecho para mirarlo una vez.
--
-- De paso:
-- * una compra se reconoce por su línea (`purchase_invoice_lines`), que no cambia si
--   alguien edita la factura;
-- * si los hechos de un pendiente cambiaron mientras Claude contestaba, no se cierra
--   con lo que vio: se vuelve a mirar.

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
    -- Una tarea suelta que espera algo de un trabajo lo encuentra por el nombre de la bici.
    when cardinality(known.kinds) > 0 and p_loose
         and known.kinds && array['delivery', 'job_line', 'job_status', 'quote_sent', 'quote_decided']
      then array(select distinct kind from unnest(known.kinds || array['named_job']) kind order by kind)
    when cardinality(known.kinds) > 0 then known.kinds
    -- Lo que no se sabe qué lo cierra mira todo lo de antes.
    when p_loose then array['purchase', 'named_job', 'stock_count']
    else array['message_in', 'message_out', 'job_line', 'job_status', 'quote_sent', 'quote_decided', 'delivery',
               'bike_sheet', 'payment', 'invoice']
  end
  from known
$function$;

revoke all on function public.agent_open_watch_internal(text, jsonb, text, boolean) from public, anon, authenticated, service_role;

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
  -- El estado del trabajo: lo que cambió después de dejarlo, o un trabajo que ya había
  -- terminado (para mirarlo una vez: lo pedido puede no corresponder desde antes).
  select items.item_kind, items.item_id, items.subject, 'job_status', 'js:' || job.id, job.status,
         greatest(job.status_updated_at, items.left_at)
    from items
    join jobs on jobs.item_kind = items.item_kind and jobs.item_id = items.item_id
    join public.mechanic_jobs job on job.id = jobs.job_id
   where 'job_status' = any (items.kinds)
     and (job.status_updated_at > items.left_at
          or job.status in ('FINALIZADO', 'ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'))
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
  -- Compras parecidas: todas, no las ocho más parecidas, cada una por su línea.
  select items.item_kind, items.item_id, items.subject, 'purchase', 'pl:' || line.id,
         md5(concat_ws('|', line.product_id, line.quantity, coalesce(line.product_name_snapshot, line.description), purchase.status)),
         greatest(line.created_at, purchase.created_at)
    from items
    join words on words.item_kind = items.item_kind and words.item_id = items.item_id
    join public.purchase_invoices purchase
      on purchase.tenant_id = p_tenant_id and purchase.created_at > items.left_at
     and coalesce(purchase.status, '') not in ('cancelled', 'void', 'voided')
    join public.purchase_invoice_lines line
      on line.tenant_id = p_tenant_id and line.purchase_invoice_id = purchase.id and line.line_kind = 'item'
   where 'purchase' = any (items.kinds) and cardinality(words.w) > 0
     and (select count(*) from unnest(words.w) token
           where public.mail_fold_internal(coalesce(line.product_name_snapshot, line.description, '')) ~ case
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
  select items.item_kind, items.item_id, items.subject, 'named_job', 'nj:' || job.id, job.status,
         greatest(job.status_updated_at, items.left_at)
    from items
    cross join lateral public.agent_open_named_jobs_internal(p_tenant_id, items.title, items.left_at) job
   where 'named_job' = any (items.kinds)
     and (job.status_updated_at > items.left_at
          or job.status in ('FINALIZADO', 'ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'))
$function$;

revoke all on function public.agent_open_evidence_internal(uuid, text) from public, anon, authenticated, service_role;

-- No se cierra con lo que vio si los hechos del pendiente cambiaron mientras contestaba.
do $apply$
declare
  v_def text := pg_get_functiondef('public.agent_open_apply_internal(uuid)'::regprocedure);
  v_was constant text := $a$  -- Se cierra lo mismo que se juzgó: si alguien cambió el pendiente después, se vuelve a mirar.
  if v_seen.title is distinct from v_item.title then
    return false;
  end if;
$a$;
  v_now constant text := $b$  -- Se cierra lo mismo que se juzgó: si alguien cambió el pendiente después, se vuelve a mirar.
  if v_seen.title is distinct from v_item.title then
    return false;
  end if;
  -- Y con los mismos hechos que vio Claude.
  if exists (
       select 1
         from public.agent_open_check_items listed
         join public.agent_open_items_internal(v_seen.tenant_id) open_item
           on open_item.item_kind = listed.item_kind and open_item.item_id = listed.item_id
        where listed.check_id = v_seen.check_id and listed.item_kind = v_seen.item_kind and listed.item_id = v_seen.item_id
          and listed.evidence_hash is not null
          and listed.evidence_hash is distinct from (
                select seen.hash from public.agent_open_evidence_hash_internal(v_seen.tenant_id, open_item.subject) seen
                 where seen.item_kind = listed.item_kind and seen.item_id = listed.item_id)) then
    return false;
  end if;
$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'agent_open_apply_internal no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$apply$;

commit;
