-- Cada pendiente sabe qué lo mueve (2026-12-18, R-125, primera parte).
--
-- La revisión con IA de lo pendiente (20261217020000) se disparaba por cliente:
-- cualquier mensaje o cambio de ese cliente mandaba otra vez todos sus pendientes.
-- Ese día, dos tareas que ya no podían cambiar llevaban quince revisiones, todas
-- «sigue», y cada revisión de más es otra oportunidad de cerrar mal algo pendiente.
--
-- Ahora cada pendiente sabe qué hechos lo mueven:
-- * contestar: los mensajes de esa conversación;
-- * mandar un presupuesto: el envío, la decisión y las líneas;
-- * comprar: las compras parecidas;
-- * corregir la ficha: la ficha de la bici.
-- Lo que no se sabe qué lo mueve mira todo, como antes, y un reclamo no se vuelve a
-- mirar porque lo cierra una persona.
--
-- Cada pendiente tiene una huella de esos hechos. Se vuelve a mirar sólo el
-- pendiente cuya huella cambió desde la última vez que Claude lo contestó, y la
-- revisión anota qué pendientes viajaron (`agent_open_check_items`): una respuesta
-- sobre otro pendiente no cuenta, y uno que Claude no contestó se vuelve a preguntar.
--
-- También arregla dos cosas que encontró GPT al revisar el diseño:
-- * una compra nueva podía no despertar nunca la revisión, porque se buscaba entre
--   las ocho más parecidas;
-- * un veredicto de una revisión en sombra cambiaba lo que ve el taller.

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- Qué pendientes viajaron en cada revisión, y qué huella tenían
-- ---------------------------------------------------------------------------

create table if not exists public.agent_open_check_items (
  check_id uuid not null references public.agent_open_checks(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  item_kind text not null check (item_kind in ('action', 'task')),
  item_id uuid not null,
  -- Los hechos que vio Claude: se guarda al armar lo que se le manda.
  evidence_hash text,
  -- Claude lo contestó: recién entonces esa huella cuenta como mirada.
  answered boolean not null default false,
  primary key (check_id, item_kind, item_id)
);

create index if not exists agent_open_check_items_item
  on public.agent_open_check_items (tenant_id, item_kind, item_id);

alter table public.agent_open_check_items enable row level security;
revoke all on table public.agent_open_check_items from public, anon, authenticated;

comment on table public.agent_open_check_items is
  'Qué pendientes viajaron en cada revisión de lo pendiente y la huella de lo que se vio de cada uno (20261218185000).';

-- ---------------------------------------------------------------------------
-- Qué hechos mueven a cada pendiente
-- ---------------------------------------------------------------------------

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

revoke all on function public.agent_open_watch_internal(text, jsonb, text, boolean) from public, anon, authenticated, service_role;

-- Los hechos de cada pendiente, posteriores a dejarlo: tipo, cuál, en qué versión y
-- cuándo. Una línea que se borró cambia la cuenta de líneas de su trabajo.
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

revoke all on function public.agent_open_evidence_internal(uuid, text) from public, anon, authenticated, service_role;

-- La huella de cada pendiente abierto: el conjunto de sus hechos. Sin hechos, la huella
-- de un conjunto vacío y sin hora.
create or replace function public.agent_open_evidence_hash_internal(p_tenant_id uuid, p_subject text default null)
returns table (item_kind text, item_id uuid, subject text, hash text, moved_at timestamptz)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select item.item_kind, item.item_id, item.subject,
         md5(coalesce(string_agg(evidence.kind || '|' || evidence.ref || '|' || coalesce(evidence.rev, ''), ','
                                 order by evidence.kind, evidence.ref), '')),
         max(evidence.at)
    from public.agent_open_items_internal(p_tenant_id) item
    left join public.agent_open_evidence_internal(p_tenant_id, p_subject) evidence
      on evidence.item_kind = item.item_kind and evidence.item_id = item.item_id
   where p_subject is null or item.subject = p_subject
   group by item.item_kind, item.item_id, item.subject
$function$;

revoke all on function public.agent_open_evidence_hash_internal(uuid, text) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Volver a mirar sólo lo que cambió
-- ---------------------------------------------------------------------------

create or replace function public.agent_open_items_due_internal(p_tenant_id uuid, p_subjects text[], p_force boolean)
returns table (tenant_id uuid, subject text, item_kind text, item_id uuid, moved_at timestamptz, mode text)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with tenants as (
    select distinct setting.tenant_id, public.agent_open_checks_mode_internal(setting.tenant_id) as mode
      from public.company_settings setting
     where setting.key = 'chat_review_mode' and (p_tenant_id is null or setting.tenant_id = p_tenant_id)
  ), hashes as (
    select tenants.tenant_id, tenants.mode, seen.*
      from tenants
      cross join lateral public.agent_open_evidence_hash_internal(tenants.tenant_id, null) seen
     where p_subjects is null or seen.subject = any (p_subjects)
  ), last_seen as (
    -- Lo último que Claude contestó de cada pendiente.
    select distinct on (listed.tenant_id, listed.item_kind, listed.item_id)
           listed.tenant_id, listed.item_kind, listed.item_id, listed.evidence_hash
      from public.agent_open_check_items listed
      join public.agent_open_checks checked on checked.id = listed.check_id and checked.state = 'done' and checked.case_id is null
     where listed.answered and (p_tenant_id is null or listed.tenant_id = p_tenant_id)
     order by listed.tenant_id, listed.item_kind, listed.item_id, checked.finished_at desc
  )
  select hashes.tenant_id, hashes.subject, hashes.item_kind, hashes.item_id, hashes.moved_at, hashes.mode
    from hashes
    left join last_seen
      on last_seen.tenant_id = hashes.tenant_id and last_seen.item_kind = hashes.item_kind and last_seen.item_id = hashes.item_id
   where (p_force
          or (hashes.mode <> 'off'
              and hashes.hash is distinct from last_seen.evidence_hash
              -- Lo que nunca se miró necesita un hecho con hora; lo ya mirado, cualquier
              -- cambio (también una línea que se borró).
              and (hashes.moved_at is not null or last_seen.evidence_hash is not null)
              -- Con calma: nadie está escribiendo ni guardando en este momento.
              and coalesce(hashes.moved_at, '-infinity'::timestamptz) < clock_timestamp() - interval '4 minutes'))
     -- No mientras otra revisión lo tiene.
     and not exists (
           select 1 from public.agent_open_check_items listed
             join public.agent_open_checks busy on busy.id = listed.check_id
            where listed.tenant_id = hashes.tenant_id and listed.item_kind = hashes.item_kind and listed.item_id = hashes.item_id
              and busy.state in ('dispatched', 'running'))
     -- Ni enseguida después de una que falló o que no lo contestó.
     and (p_force or not exists (
           select 1 from public.agent_open_check_items listed
             join public.agent_open_checks recent on recent.id = listed.check_id
            where listed.tenant_id = hashes.tenant_id and listed.item_kind = hashes.item_kind and listed.item_id = hashes.item_id
              and recent.finished_at > clock_timestamp() - interval '30 minutes'
              and (recent.state = 'failed' or (recent.state = 'done' and not listed.answered))))
$function$;

revoke all on function public.agent_open_items_due_internal(uuid, text[], boolean) from public, anon, authenticated, service_role;

-- El de siempre, por cliente, ahora a partir de sus pendientes.
create or replace function public.agent_open_due_internal(p_tenant_id uuid, p_subjects text[], p_force boolean)
returns table (tenant_id uuid, subject text, moved_at timestamptz, mode text)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select due.tenant_id, due.subject, max(due.moved_at), min(due.mode)
    from public.agent_open_items_due_internal(p_tenant_id, p_subjects, p_force) due
   group by due.tenant_id, due.subject
   order by max(due.moved_at) desc nulls last
$function$;

-- Lo que se le manda a Claude: sólo los pendientes de esa revisión.
create or replace function public.agent_open_facts_items_internal(p_tenant_id uuid, p_subject text, p_item_ids uuid[])
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select public.agent_open_facts_for_internal(p_tenant_id,
           case when p_subject like 'customer:%' then split_part(p_subject, ':', 2)::uuid end,
           jsonb_agg(jsonb_build_object('id', item.item_id, 'title', item.title, 'detail', item.detail, 'quote', item.quote,
             'left_at', item.left_at, 'by_claude', item.by_claude, 'due', item.due, 'job_id', item.job_id,
             'seen', (
               select jsonb_strip_nulls(jsonb_build_object(
                        'cuando', public.chat_review_stamp_internal(seen.created_at),
                        'falta', seen.missing,
                        'reabierto', case when seen.reopened_at is not null
                          then 'Se había dado por hecho y una persona lo volvió a abrir' end))
                 from public.agent_open_verdicts seen
                where seen.tenant_id = p_tenant_id and seen.item_kind = item.item_kind and seen.item_id = item.item_id
                order by (seen.reopened_at is not null) desc, seen.created_at desc
                limit 1))))
    from (select * from public.agent_open_items_internal(p_tenant_id) open_item
           where open_item.subject = p_subject and open_item.item_id = any (p_item_ids)
           order by open_item.left_at limit 12) item
$function$;

revoke all on function public.agent_open_facts_items_internal(uuid, text, uuid[]) from public, anon, authenticated, service_role;

create or replace function public.dispatch_agent_open_checks(p_tenant_id uuid default null, p_subjects text[] default null,
  p_force boolean default false, p_model text default null)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_row record;
  v_token text;
  v_check uuid;
  v_count integer := 0;
begin
  select * into v_runtime from public.chat_review_runtime runtime where runtime.singleton;
  if not found then
    return 0;
  end if;
  if not p_force and (not v_runtime.enabled
       or extract(hour from clock_timestamp() at time zone 'America/Santiago') not between 9 and 20) then
    return 0;
  end if;

  update public.agent_open_checks stuck
     set state = 'failed', error_code = coalesce(stuck.error_code, 'timeout'), token_hash = null, lease_until = null,
         finished_at = clock_timestamp()
   where stuck.state in ('dispatched', 'running') and stuck.lease_until < clock_timestamp();

  -- Los pendientes de un cliente van juntos, pero sólo los que cambiaron.
  for v_row in
    select due.tenant_id, due.subject, max(due.moved_at) as moved_at, min(due.mode) as mode,
           array_agg(due.item_kind || ':' || due.item_id) as items
      from public.agent_open_items_due_internal(p_tenant_id, p_subjects, p_force) due
     group by due.tenant_id, due.subject
     order by max(due.moved_at) desc nulls last
     limit case when p_force then 40 else 6 end
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.agent_open_checks (tenant_id, subject, mode, token_hash, lease_until, moved_at, asked_model)
    values (v_row.tenant_id, v_row.subject, case when v_row.mode = 'on' then 'on' else 'shadow' end,
            encode(extensions.digest(v_token, 'sha256'), 'hex'), clock_timestamp() + interval '2 minutes',
            coalesce(v_row.moved_at, clock_timestamp()), p_model)
    returning id into v_check;
    insert into public.agent_open_check_items (check_id, tenant_id, item_kind, item_id)
    select v_check, v_row.tenant_id, split_part(listed, ':', 1), split_part(listed, ':', 2)::uuid
      from unnest(v_row.items) listed
    on conflict do nothing;
    perform net.http_post(
      url := v_runtime.endpoint,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('check_id', v_check, 'token', v_token),
      timeout_milliseconds := 10000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- Al canjear el boleto: lo que ve Claude es lo que queda anotado como mirado.
do $redeem$
declare
  v_def text := pg_get_functiondef('public.redeem_agent_open_check(uuid,text)'::regprocedure);
  v_was constant text := $a$    v_facts := public.agent_open_facts_internal(v_check.tenant_id, v_check.subject);
$a$;
  v_now constant text := $b$    if exists (select 1 from public.agent_open_check_items listed where listed.check_id = v_check.id) then
      update public.agent_open_check_items listed
         set evidence_hash = seen.hash
        from public.agent_open_evidence_hash_internal(v_check.tenant_id, v_check.subject) seen
       where listed.check_id = v_check.id and listed.item_kind = seen.item_kind and listed.item_id = seen.item_id;
      v_facts := public.agent_open_facts_items_internal(v_check.tenant_id, v_check.subject,
                   array(select listed.item_id from public.agent_open_check_items listed where listed.check_id = v_check.id));
    else
      v_facts := public.agent_open_facts_internal(v_check.tenant_id, v_check.subject);
    end if;
$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'redeem_agent_open_check no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$redeem$;

-- Al recibir la respuesta: sólo cuentan los pendientes que viajaron, y se marca cuáles
-- contestó Claude.
do $finish$
declare
  v_def text := pg_get_functiondef('public.finish_agent_open_check(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure);
  v_was_join constant text := $a$      join public.agent_open_items_internal(v_check.tenant_id) item
        on item.subject = v_check.subject and item.item_id::text = said.value->>'id'
$a$;
  v_now_join constant text := $b$      join public.agent_open_items_internal(v_check.tenant_id) item
        on item.subject = v_check.subject and item.item_id::text = said.value->>'id'
       and (not exists (select 1 from public.agent_open_check_items listed where listed.check_id = v_check.id)
            or exists (select 1 from public.agent_open_check_items listed
                        where listed.check_id = v_check.id and listed.item_kind = item.item_kind and listed.item_id = item.item_id))
$b$;
  v_was_seen constant text := $a$    v_seen := v_seen + 1;
$a$;
  v_now_seen constant text := $b$    v_seen := v_seen + 1;
    update public.agent_open_check_items listed set answered = true
     where listed.check_id = v_check.id and listed.item_kind = v_item.item_kind and listed.item_id = v_item.item_id;
$b$;
begin
  if position(v_now_join in v_def) > 0 and position(v_now_seen in v_def) > 0 then
    return;
  end if;
  if position(v_was_join in v_def) = 0 or position(v_was_seen in v_def) = 0 then
    raise exception 'finish_agent_open_check no es la que se revisó';
  end if;
  execute replace(replace(v_def, v_was_join, v_now_join), v_was_seen, v_now_seen);
end;
$finish$;

-- Lo que vio una revisión en sombra no cambia lo que ve el taller.
do $today$
declare
  v_def text := pg_get_functiondef('public.agent_today_tasks_internal(uuid,uuid,timestamptz)'::regprocedure);
  v_was constant text := $a$join public.agent_open_checks checked on checked.id = verdict.check_id and checked.case_id is null
$a$;
  v_now constant text := $b$join public.agent_open_checks checked on checked.id = verdict.check_id and checked.case_id is null
                                              and checked.mode = 'on'
$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'agent_today_tasks_internal no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$today$;

notify pgrst, 'reload schema';

commit;
