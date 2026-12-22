-- 20261223010000: citar registros en el asistente (dueño, 2026-12-22: «el
-- asistente no permite citar trabajos, facturas, etc?»).
--
-- Qué hace:
--   1. `assistant_messages.record_refs`: lo que ese mensaje cita, como tipo e
--      id. Va en el mensaje y no en una tabla aparte: vence y se borra con él.
--   2. `assistant_reference_search_v1`: la lista que se abre con «#». Con
--      texto usa el buscador de siempre (`global_search_v1`, que perdona
--      tildes y letras cambiadas) y le suma cotizaciones y pedidos web; el
--      número exacto va primero («764» es PG-00764). Sin texto, lo abierto y
--      lo reciente.
--   3. `assistant_turn_references_v1`: el gateway deja en el mensaje de la
--      corrida lo que la persona eligió, le suma los números que escribió
--      («#764», «PG-764») y recibe cada registro con lo que dice hoy, más lo
--      citado antes en el hilo.
--
-- Quién ve qué: las capacidades del asistente (`ai.read.*`), revisadas en cada
-- lectura. Una cita que ya no existe o no se puede ver vuelve sin datos.
--
-- Locks: agregar una columna con default constante no reescribe la tabla.
-- Recuperación: borrar las funciones nuevas y la columna. Un gateway anterior
-- no llama a ninguna.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.assistant_messages
  add column record_refs jsonb not null default '[]'::jsonb
  constraint assistant_messages_record_refs_shape
    check (jsonb_typeof(record_refs) = 'array'
      and jsonb_array_length(record_refs) <= 13);

comment on column public.assistant_messages.record_refs is
  'Lo que cita el mensaje: [{kind, id, source}], con source = cited (elegido en la lista) o named (escrito como número). Sólo lo escribe assistant_turn_references_v1.';

-- Con qué capacidad se ve cada clase. Una clase desconocida no se ve.
create function public.assistant_reference_visible_internal_v1(
  p_kind text, p_capabilities jsonb
)
returns boolean
language sql
immutable
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce(p_capabilities ? case
    when p_kind in ('workshopJob', 'customer', 'bike', 'product') then 'ai.read.operational'
    when p_kind in ('salesInvoice', 'customerQuote', 'onlineOrder') then 'ai.read.sales'
    when p_kind = 'purchaseInvoice' then 'ai.read.purchases'
    when p_kind = 'expense' then 'ai.read.accounting'
  end, false)
$$;

-- «PG-00764», «pg 764» y «PG764» son el mismo número: PG-764.
create function public.assistant_document_key_internal_v1(p_number text)
returns text
language sql
immutable
set search_path = pg_catalog, public, pg_temp
as $$
  select regexp_replace(
    btrim(regexp_replace(regexp_replace(upper(coalesce(p_number, '')),
      '([A-Z])([0-9])', '\1-\2', 'g'), '[^A-Z0-9]+', '-', 'g'), '-'),
    '(^|-)0+([0-9])', '\1\2', 'g')
$$;

-- Una fila por registro pedido que exista en el taller y se pueda ver. Es la
-- única dueña de cómo se llama un registro citado.
create function public.assistant_reference_rows_internal_v1(
  p_tenant_id uuid, p_capabilities jsonb, p_refs jsonb
)
returns table (kind text, id uuid, label text, title text, subtitle text,
  status text, happened_at timestamptz)
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  with asked as (
    select distinct item.value ->> 'kind' as kind, (item.value ->> 'id')::uuid as id
      from jsonb_array_elements(coalesce(p_refs, '[]'::jsonb)) item(value)
     where public.assistant_reference_visible_internal_v1(
       item.value ->> 'kind', p_capabilities)
  ), named as (
    select 'workshopJob'::text as kind, job.id,
           case when job.job_type = 'quotation' then 'Presupuesto' else 'Trabajo' end as noun,
           job.job_number as title,
           concat_ws(' · ', customer.name, (
             select string_agg(nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''), ', '
                               order by coalesce(link.order_index, 0), bike.id)
               from public.mechanic_job_bikes link
               join public.bikes bike on bike.id = link.bike_id and bike.tenant_id = link.tenant_id
              where link.job_id = job.id and link.tenant_id = p_tenant_id)) as subtitle,
           coalesce(state.name, job.status) as status,
           coalesce(job.updated_at, job.created_at) as happened_at
      from asked
      join public.mechanic_jobs job on job.id = asked.id
       and job.tenant_id = p_tenant_id and job.deleted_at is null
      left join public.customers customer on customer.id = job.customer_id
       and customer.tenant_id = p_tenant_id
      left join public.job_statuses state on state.id = job.status_id
       and state.tenant_id = p_tenant_id
     where asked.kind = 'workshopJob'
    union all
    select 'salesInvoice', invoice.id, 'Factura', invoice.invoice_number,
           invoice.customer_name,
           case invoice.status when 'draft' then 'Borrador' when 'sent' then 'Enviada'
             when 'confirmed' then 'Confirmada' when 'paid' then 'Pagada'
             when 'overdue' then 'Vencida' when 'cancelled' then 'Anulada'
             else invoice.status end,
           coalesce(invoice.updated_at, invoice.date)
      from asked join public.sales_invoices invoice on invoice.id = asked.id
       and invoice.tenant_id = p_tenant_id
     where asked.kind = 'salesInvoice'
    union all
    select 'customerQuote', quote.id, 'Cotización', quote.quote_number,
           quote.customer_name,
           case quote.status when 'confirming' then 'Por confirmar' when 'offered' then 'Enviada'
             when 'accepted' then 'Aceptada' when 'rejected' then 'Rechazada'
             when 'expired' then 'Vencida' when 'cancelled' then 'Anulada'
             else quote.status end,
           coalesce(quote.updated_at, quote.created_at)
      from asked join public.customer_quotes quote on quote.id = asked.id
       and quote.tenant_id = p_tenant_id
     where asked.kind = 'customerQuote'
    union all
    select 'purchaseInvoice', invoice.id, 'Compra', invoice.invoice_number,
           invoice.supplier_name,
           case invoice.status when 'draft' then 'Borrador' when 'sent' then 'Enviada'
             when 'confirmed' then 'Confirmada' when 'received' then 'Recibida'
             when 'paid' then 'Pagada' when 'cancelled' then 'Anulada'
             else invoice.status end,
           coalesce(invoice.updated_at, invoice.date)
      from asked join public.purchase_invoices invoice on invoice.id = asked.id
       and invoice.tenant_id = p_tenant_id
     where asked.kind = 'purchaseInvoice'
    union all
    select 'expense', expense.id, 'Gasto', expense.expense_number,
           concat_ws(' · ', nullif(expense.supplier_name, ''), category.name),
           case when expense.posting_status = 'void' then 'Anulado'
             when expense.payment_status = 'paid' then 'Pagado' else 'Por pagar' end,
           coalesce(expense.updated_at, expense.issue_date)
      from asked join public.expenses expense on expense.id = asked.id
       and expense.tenant_id = p_tenant_id
      left join public.expense_categories category on category.id = expense.category_id
       and category.tenant_id = p_tenant_id
     where asked.kind = 'expense'
    union all
    select 'onlineOrder', web.id, 'Pedido', web.order_number, web.customer_name,
           case web.status when 'pending' then 'Pendiente' when 'confirmed' then 'Confirmado'
             when 'processing' then 'En preparación' when 'ready_for_pickup' then 'Para retirar'
             when 'shipped' then 'Despachado' when 'delivered' then 'Entregado'
             when 'cancelled' then 'Anulado' else web.status end,
           coalesce(web.updated_at, web.created_at)
      from asked join public.online_orders web on web.id = asked.id
       and web.tenant_id = p_tenant_id
     where asked.kind = 'onlineOrder'
    union all
    select 'customer', customer.id, 'Cliente', customer.name,
           concat_ws(' · ', nullif(customer.rut, ''), nullif(customer.phone, '')),
           case when customer.is_active is false then 'Inactivo' end,
           coalesce(customer.updated_at, customer.created_at)
      from asked join public.customers customer on customer.id = asked.id
       and customer.tenant_id = p_tenant_id
     where asked.kind = 'customer'
    union all
    select 'bike', bike.id, 'Bicicleta',
           coalesce(nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''), 'sin marca'),
           concat_ws(' · ', owner.name, nullif(bike.color, '')),
           null, coalesce(bike.updated_at, bike.created_at)
      from asked join public.bikes bike on bike.id = asked.id
       and bike.tenant_id = p_tenant_id
      left join public.customers owner on owner.id = bike.customer_id
       and owner.tenant_id = p_tenant_id
     where asked.kind = 'bike'
    union all
    select 'product', product.id,
           case when product.is_service then 'Servicio' else 'Producto' end, product.name,
           concat_ws(' · ', nullif(product.sku, ''), nullif(product.brand, '')),
           case when product.is_active is false then 'Archivado'
             when product.is_service then null
             when coalesce(product.stock_quantity, 0) <= 0 then 'Sin stock'
             else trim(to_char(product.stock_quantity, 'FM999G999')) || ' en stock' end,
           product.updated_at
      from asked join public.products product on product.id = asked.id
       and product.tenant_id = p_tenant_id and product.merged_into_product_id is null
     where asked.kind = 'product'
  )
  select named.kind, named.id,
         public.assistant_truncate_utf8_internal_v1(
           named.noun || ' ' || coalesce(nullif(btrim(regexp_replace(
             named.title, '\s+', ' ', 'g')), ''), 'sin número'), 120),
         public.assistant_truncate_utf8_internal_v1(coalesce(nullif(btrim(regexp_replace(
           named.title, '\s+', ' ', 'g')), ''), 'Sin número'), 160),
         nullif(public.assistant_truncate_utf8_internal_v1(coalesce(named.subtitle, ''), 200), ''),
         nullif(public.assistant_truncate_utf8_internal_v1(coalesce(named.status, ''), 60), ''),
         named.happened_at
    from named
$$;

-- Los registros que llevan exactamente ese número. Un número suelto es primero
-- un trabajo, que es como se habla en el taller; sólo si no hay trabajo con ese
-- número se mira lo demás. [p_kind] lo acota cuando la frase dice qué es.
create function public.assistant_references_numbered_internal_v1(
  p_tenant_id uuid, p_capabilities jsonb, p_number text, p_kind text default null
)
returns table (kind text, id uuid)
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  with wanted as (
    select public.assistant_document_key_internal_v1(p_number) as key
  ), candidates as (
    select 'workshopJob'::text as kind, job.id, job.job_number as number, 1 as place
      from public.mechanic_jobs job
     where job.tenant_id = p_tenant_id and job.deleted_at is null
    union all
    select 'salesInvoice', invoice.id, invoice.invoice_number, 2
      from public.sales_invoices invoice where invoice.tenant_id = p_tenant_id
    union all
    select 'purchaseInvoice', invoice.id, invoice.invoice_number, 3
      from public.purchase_invoices invoice where invoice.tenant_id = p_tenant_id
    union all
    select 'expense', expense.id, expense.expense_number, 4
      from public.expenses expense where expense.tenant_id = p_tenant_id
    union all
    select 'customerQuote', quote.id, quote.quote_number, 5
      from public.customer_quotes quote where quote.tenant_id = p_tenant_id
    union all
    select 'onlineOrder', web.id, web.order_number, 6
      from public.online_orders web where web.tenant_id = p_tenant_id
  ), matched as (
    select candidate.kind, candidate.id, candidate.place, candidate.number,
           min(candidate.place) over () as first_place
      from candidates candidate, wanted
     where wanted.key ~ '[0-9]'
       and (p_kind is null or candidate.kind = p_kind)
       and public.assistant_reference_visible_internal_v1(candidate.kind, p_capabilities)
       and case when wanted.key ~ '^[0-9]+$'
             then public.assistant_document_key_internal_v1(candidate.number)
                  ~ ('(^|-)' || wanted.key || '$')
             else public.assistant_document_key_internal_v1(candidate.number) = wanted.key
           end
  )
  select matched.kind, matched.id
    from matched
   where matched.place = matched.first_place
   order by matched.number desc
   limit 3
$$;

-- Lo que dice hoy cada registro, para el modelo. Sin ids ni teléfonos.
create function public.assistant_reference_facts_internal_v1(
  p_tenant_id uuid, p_capabilities jsonb, p_kind text, p_id uuid
)
returns jsonb
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  select jsonb_strip_nulls(case p_kind
    when 'workshopJob' then (
      select jsonb_build_object(
        'number', job.job_number, 'type', job.job_type, 'customer', customer.name,
        'status', coalesce(state.name, job.status), 'priority', job.priority,
        'arrivedAt', job.arrival_date, 'deadline', job.deadline,
        'deliveredAt', job.delivered_at, 'quotationStatus', job.quotation_status,
        'technician', job.assigned_technician_name,
        'clientRequest', left(job.client_request, 500),
        'invoiceNumber', (select invoice.invoice_number from public.sales_invoices invoice
          where invoice.id = job.invoice_id and invoice.tenant_id = p_tenant_id),
        'bikes', (select jsonb_agg(btrim(concat_ws(' ', bike.brand, bike.model, bike.color)))
          from public.mechanic_job_bikes link
          join public.bikes bike on bike.id = link.bike_id and bike.tenant_id = link.tenant_id
          where link.job_id = job.id and link.tenant_id = p_tenant_id))
        from public.mechanic_jobs job
        left join public.customers customer on customer.id = job.customer_id
         and customer.tenant_id = p_tenant_id
        left join public.job_statuses state on state.id = job.status_id
         and state.tenant_id = p_tenant_id
       where job.id = p_id and job.tenant_id = p_tenant_id)
    when 'salesInvoice' then (
      select jsonb_build_object(
        'number', invoice.invoice_number, 'customer', invoice.customer_name,
        'status', invoice.status, 'date', invoice.date, 'dueDate', invoice.due_date,
        'total', invoice.total, 'paid', invoice.paid_amount, 'balance', invoice.balance,
        'jobNumber', coalesce((select job.job_number from public.mechanic_jobs job
          where job.invoice_id = invoice.id and job.tenant_id = p_tenant_id limit 1),
          nullif(invoice.job_number, '')),
        'lineCount', jsonb_array_length(case when jsonb_typeof(invoice.items) = 'array'
          then invoice.items else '[]'::jsonb end),
        'lines', (select jsonb_agg(jsonb_build_object(
            'name', left(line.value ->> 'product_name', 120),
            'quantity', line.value -> 'quantity',
            'unitPrice', coalesce(line.value -> 'unit_price', line.value -> 'price'))
            order by line.ordinality)
          from jsonb_array_elements(case when jsonb_typeof(invoice.items) = 'array'
            then invoice.items else '[]'::jsonb end) with ordinality line
          where line.ordinality <= 12))
        from public.sales_invoices invoice
       where invoice.id = p_id and invoice.tenant_id = p_tenant_id)
    when 'purchaseInvoice' then (
      select jsonb_build_object(
        'number', invoice.invoice_number, 'supplier', invoice.supplier_name,
        'supplierInvoiceNumber', nullif(invoice.supplier_invoice_number, ''),
        'status', invoice.status, 'date', invoice.date, 'dueDate', invoice.due_date,
        'receivedAt', invoice.received_date, 'total', invoice.total,
        'paid', invoice.paid_amount, 'balance', invoice.balance,
        'lineCount', jsonb_array_length(case when jsonb_typeof(invoice.items) = 'array'
          then invoice.items else '[]'::jsonb end),
        'lines', (select jsonb_agg(jsonb_build_object(
            'name', left(line.value ->> 'product_name', 120),
            'quantity', line.value -> 'quantity', 'unitCost', line.value -> 'unit_cost')
            order by line.ordinality)
          from jsonb_array_elements(case when jsonb_typeof(invoice.items) = 'array'
            then invoice.items else '[]'::jsonb end) with ordinality line
          where line.ordinality <= 12))
        from public.purchase_invoices invoice
       where invoice.id = p_id and invoice.tenant_id = p_tenant_id)
    when 'expense' then (
      select jsonb_build_object(
        'number', expense.expense_number, 'supplier', nullif(expense.supplier_name, ''),
        'category', category.name, 'documentNumber', nullif(expense.document_number, ''),
        'date', expense.issue_date, 'total', expense.total_amount,
        'balance', expense.balance, 'paymentStatus', expense.payment_status,
        'postingStatus', expense.posting_status, 'notes', left(expense.notes, 300))
        from public.expenses expense
        left join public.expense_categories category on category.id = expense.category_id
         and category.tenant_id = p_tenant_id
       where expense.id = p_id and expense.tenant_id = p_tenant_id)
    when 'customerQuote' then (
      select jsonb_build_object(
        'number', quote.quote_number, 'customer', quote.customer_name,
        'status', quote.status, 'requestedAt', quote.requested_at,
        'expiresAt', quote.expires_at, 'customerNotes', left(quote.customer_notes, 300),
        'offerTotal', (select offer.total from public.customer_quote_offers offer
          where offer.id = quote.current_offer_id and offer.tenant_id = p_tenant_id),
        'lines', (select jsonb_agg(jsonb_build_object(
            'name', left(line.product_name, 120), 'quantity', line.quantity)
            order by line.line_no)
          from public.customer_quote_lines line
          where line.quote_id = quote.id and line.tenant_id = p_tenant_id
            and line.line_no <= 12))
        from public.customer_quotes quote
       where quote.id = p_id and quote.tenant_id = p_tenant_id)
    when 'onlineOrder' then (
      select jsonb_build_object(
        'number', web.order_number, 'customer', web.customer_name, 'status', web.status,
        'paymentStatus', web.payment_status, 'paymentMethod', web.payment_method,
        'deliveryType', web.delivery_type, 'createdAt', web.created_at,
        'total', web.total, 'isTest', nullif(web.is_test, false),
        'invoiceNumber', (select invoice.invoice_number from public.sales_invoices invoice
          where invoice.id = web.sales_invoice_id and invoice.tenant_id = p_tenant_id),
        'lines', (select jsonb_agg(jsonb_build_object(
            'name', left(line.product_name, 120), 'quantity', line.quantity,
            'unitPrice', line.unit_price))
          from (select item.product_name, item.quantity, item.unit_price
            from public.online_order_items item
            where item.order_id = web.id and item.tenant_id = p_tenant_id
            order by item.created_at, item.id limit 12) line))
        from public.online_orders web
       where web.id = p_id and web.tenant_id = p_tenant_id)
    when 'customer' then (
      select jsonb_build_object(
        'name', customer.name, 'isActive', customer.is_active,
        'recentJobs', (select jsonb_agg(jsonb_build_object('number', recent.job_number,
            'status', recent.status, 'arrivedAt', recent.arrival_date))
          from (select job.job_number, coalesce(state.name, job.status) as status, job.arrival_date
            from public.mechanic_jobs job
            left join public.job_statuses state on state.id = job.status_id
             and state.tenant_id = p_tenant_id
            where job.customer_id = customer.id and job.tenant_id = p_tenant_id
              and job.deleted_at is null
            order by job.arrival_date desc nulls last, job.id limit 6) recent),
        'recentInvoices', case when p_capabilities ? 'ai.read.sales' then (
          select jsonb_agg(jsonb_build_object('number', recent.invoice_number,
            'status', recent.status, 'date', recent.date, 'total', recent.total,
            'balance', recent.balance))
          from (select invoice.invoice_number, invoice.status, invoice.date, invoice.total,
              invoice.balance
            from public.sales_invoices invoice
            where invoice.customer_id = customer.id and invoice.tenant_id = p_tenant_id
            order by invoice.date desc nulls last, invoice.id limit 6) recent) end)
        from public.customers customer
       where customer.id = p_id and customer.tenant_id = p_tenant_id)
    when 'bike' then (
      select jsonb_build_object(
        'brand', bike.brand, 'model', bike.model, 'year', bike.year, 'color', bike.color,
        'frameSize', bike.frame_size, 'wheelSize', bike.wheel_size, 'type', bike.bike_type,
        'customer', owner.name,
        'recentJobs', (select jsonb_agg(jsonb_build_object('number', recent.job_number,
            'status', recent.status, 'arrivedAt', recent.arrival_date))
          from (select job.job_number, coalesce(state.name, job.status) as status, job.arrival_date
            from public.mechanic_jobs job
            left join public.job_statuses state on state.id = job.status_id
             and state.tenant_id = p_tenant_id
            where job.tenant_id = p_tenant_id and job.deleted_at is null
              and (job.bike_id = bike.id or exists (
                select 1 from public.mechanic_job_bikes link
                where link.job_id = job.id and link.bike_id = bike.id
                  and link.tenant_id = p_tenant_id))
            order by job.arrival_date desc nulls last, job.id limit 6) recent))
        from public.bikes bike
        left join public.customers owner on owner.id = bike.customer_id
         and owner.tenant_id = p_tenant_id
       where bike.id = p_id and bike.tenant_id = p_tenant_id)
    when 'product' then (
      select jsonb_build_object(
        'name', product.name, 'sku', product.sku, 'brand', product.brand,
        'category', product.category_name, 'price', product.price,
        'stock', case when product.is_service then null else product.stock_quantity end,
        'isService', product.is_service, 'isActive', product.is_active)
        from public.products product
       where product.id = p_id and product.tenant_id = p_tenant_id)
  end)
$$;

create function public.assistant_reference_search_v1(
  p_query text default '',
  p_open jsonb default '[]'::jsonb,
  p_limit integer default 6
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '8s'
as $$
declare
  v_authority record;
  v_query text := btrim(coalesce(p_query, ''), E' \t\n#');
  v_limit integer := least(greatest(coalesce(p_limit, 6), 1), 10);
  v_answer jsonb;
  v_tokens jsonb;
  v_refs jsonb := '[]'::jsonb;
  v_more jsonb;
begin
  select authority.tenant_id, authority.capabilities
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.operational') authority;

  if octet_length(v_query) > 160 or not public.assistant_refs_valid_internal_v1(p_open, 6) then
    raise exception 'Invalid reference search' using errcode = '22023';
  end if;

  if v_query = '' then
    select coalesce(jsonb_agg(item.value || jsonb_build_object('group', 'open')
             order by item.ordinality), '[]'::jsonb)
      into v_refs from jsonb_array_elements(p_open) with ordinality item;
    select coalesce(jsonb_agg(jsonb_build_object(
             'kind', recent.kind, 'id', recent.id, 'group', 'recent')
             order by recent.at desc nulls last), '[]'::jsonb)
      into v_more
      from (
        (select 'workshopJob' as kind, job.id, job.updated_at as at
           from public.mechanic_jobs job
          where job.tenant_id = v_authority.tenant_id and job.deleted_at is null
          order by job.updated_at desc nulls last limit 8)
        union all
        (select 'salesInvoice', invoice.id, invoice.updated_at
           from public.sales_invoices invoice
          where invoice.tenant_id = v_authority.tenant_id
          order by invoice.updated_at desc nulls last limit 5)
        union all
        (select 'purchaseInvoice', invoice.id, invoice.updated_at
           from public.purchase_invoices invoice
          where invoice.tenant_id = v_authority.tenant_id
          order by invoice.updated_at desc nulls last limit 2)
        union all
        (select 'expense', expense.id, expense.updated_at
           from public.expenses expense
          where expense.tenant_id = v_authority.tenant_id
          order by expense.updated_at desc nulls last limit 2)
        union all
        (select 'customerQuote', quote.id, quote.updated_at
           from public.customer_quotes quote
          where quote.tenant_id = v_authority.tenant_id
          order by quote.updated_at desc nulls last limit 2)
        union all
        (select 'onlineOrder', web.id, web.updated_at
           from public.online_orders web
          where web.tenant_id = v_authority.tenant_id and web.is_test is not true
          order by web.updated_at desc nulls last limit 2)
      ) recent;
    v_refs := v_refs || v_more;
  else
    -- El número exacto primero, con el código entero o sin él.
    if v_query ~ '^[A-Za-z]{0,4}[ -]?[0-9][0-9 -]*$' then
      select coalesce(jsonb_agg(jsonb_build_object(
               'kind', numbered.kind, 'id', numbered.id, 'group', 'match')), '[]'::jsonb)
        into v_refs
        from public.assistant_references_numbered_internal_v1(
          v_authority.tenant_id, v_authority.capabilities, v_query) numbered;
    end if;

    v_answer := public.global_search_v1(v_authority.tenant_id, v_query, v_limit,
      array['job', 'sales_invoice', 'purchase', 'expense', 'customer', 'bike', 'product']);
    select v_refs || coalesce(jsonb_agg(jsonb_build_object(
             'kind', names.kind, 'id', hit.value ->> 'id', 'group', 'match')
             order by names.place, hit.ordinality), '[]'::jsonb)
      into v_refs
      from (values ('job', 'workshopJob', 1), ('customer', 'customer', 2),
              ('bike', 'bike', 3), ('sales_invoice', 'salesInvoice', 4),
              ('purchase', 'purchaseInvoice', 5), ('expense', 'expense', 6),
              ('product', 'product', 7)) names(source, kind, place)
      cross join lateral jsonb_array_elements(
        coalesce(v_answer #> array['kinds', names.source, 'rows'], '[]'::jsonb))
        with ordinality hit;

    -- Cotizaciones y pedidos web, que el buscador global no tiene, con las
    -- palabras que él mismo leyó (ya corregidas si traían una letra mal).
    v_tokens := coalesce(public.global_search_parse_v1(
      coalesce(v_answer ->> 'corrected', v_query)) -> 'tokens', '[]'::jsonb);
    if jsonb_array_length(v_tokens) > 0 then
      select coalesce(jsonb_agg(jsonb_build_object(
               'kind', extra.kind, 'id', extra.id, 'group', 'match')
               order by extra.at desc nulls last), '[]'::jsonb)
        into v_more
        from (
          (select 'customerQuote' as kind, quote.id, quote.updated_at as at
             from public.customer_quotes quote
            where quote.tenant_id = v_authority.tenant_id
              and not exists (select 1 from jsonb_array_elements(v_tokens) token(value)
                where position(token.value ->> 't' in public.global_search_fold(
                  'cotizacion presupuesto ' || coalesce(quote.quote_number, '') || ' '
                  || coalesce(quote.customer_name, ''))) = 0)
            order by quote.updated_at desc nulls last limit v_limit)
          union all
          (select 'onlineOrder', web.id, web.updated_at
             from public.online_orders web
            where web.tenant_id = v_authority.tenant_id and web.is_test is not true
              and not exists (select 1 from jsonb_array_elements(v_tokens) token(value)
                where position(token.value ->> 't' in public.global_search_fold(
                  'pedido web ' || coalesce(web.order_number, '') || ' '
                  || coalesce(web.customer_name, ''))) = 0)
            order by web.updated_at desc nulls last limit v_limit)
        ) extra;
      v_refs := v_refs || v_more;
    end if;
  end if;

  return jsonb_build_object('v', 1, 'items', coalesce((
    select jsonb_agg(jsonb_build_object(
             'kind', shown.kind, 'id', shown.id, 'label', shown.label,
             'title', shown.title, 'subtitle', shown.subtitle,
             'status', shown.status, 'group', shown.part)
             order by shown.place)
      from (
        select row_data.*, first.part, first.place
          from (
            select distinct on (item.value ->> 'kind', item.value ->> 'id')
                   item.value ->> 'kind' as kind, (item.value ->> 'id')::uuid as id,
                   item.value ->> 'group' as part, item.ordinality as place
              from jsonb_array_elements(v_refs) with ordinality item
             order by item.value ->> 'kind', item.value ->> 'id', item.ordinality
          ) first
          join public.assistant_reference_rows_internal_v1(
            v_authority.tenant_id, v_authority.capabilities, v_refs) row_data
            on row_data.kind = first.kind and row_data.id = first.id
         order by first.place limit 40
      ) shown
  ), '[]'::jsonb));
end;
$$;

-- La forma de una lista de citas: tipo conocido e id, sin repetir, y nada más.
create function public.assistant_refs_valid_internal_v1(p_refs jsonb, p_max integer)
returns boolean
language plpgsql
immutable
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if p_refs is null or jsonb_typeof(p_refs) <> 'array'
     or jsonb_array_length(p_refs) > p_max then
    return false;
  end if;
  return not exists (
      select 1 from jsonb_array_elements(p_refs) item(value)
       where case when jsonb_typeof(item.value) <> 'object' then true
         else item.value - 'kind' - 'id' <> '{}'::jsonb
           or coalesce(item.value ->> 'kind', '') not in ('workshopJob', 'salesInvoice',
             'customerQuote', 'purchaseInvoice', 'expense', 'customer', 'product',
             'bike', 'onlineOrder')
           or coalesce(item.value ->> 'id', '') !~*
             '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         end)
    and (select count(*) = count(distinct (item.value ->> 'kind') || lower(item.value ->> 'id'))
           from jsonb_array_elements(p_refs) item(value)
          where jsonb_typeof(item.value) = 'object');
end;
$$;

create function public.assistant_turn_references_v1(
  p_run_id uuid, p_references jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '8s'
as $$
declare
  v_authority record;
  v_run record;
  v_found record;
  v_hit record;
  v_kind text;
  v_refs jsonb;
  v_earlier jsonb;
  v_items jsonb;
begin
  select authority.tenant_id, authority.actor_user_id, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.operational') authority;

  if p_run_id is null or not public.assistant_refs_valid_internal_v1(p_references, 8) then
    raise exception 'Invalid assistant references' using errcode = '22023';
  end if;

  select run.thread_id, run.request_message_id, run.status, message.sequence_no,
         message.content, message.record_refs
  into v_run
  from public.assistant_runs run
  join public.assistant_messages message on message.id = run.request_message_id
  where run.id = p_run_id
    and run.tenant_id = v_authority.tenant_id
    and run.actor_user_id = v_authority.actor_user_id
    and run.authority_fingerprint = v_authority.authority_fingerprint;
  if not found or v_run.status <> 'running' then
    raise exception 'Assistant run is unavailable' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('kind', item.value ->> 'kind',
           'id', lower(item.value ->> 'id'), 'source', 'cited')
           order by item.ordinality), '[]'::jsonb)
    into v_refs from jsonb_array_elements(p_references) with ordinality item;

  -- Los números que la persona escribió sin elegir nada: un código completo
  -- («PG-764») o «#764», con la palabra de adelante si dice qué es.
  for v_found in
    select hit.parts, hit.ordinality
      from regexp_matches(public.global_search_fold(left(v_run.content, 8192)),
        '(?:\m(trabajo|pega|ot|presupuesto|factura|boleta|venta|compra|gasto|cotizacion|pedido)\s+)?'
        || '(?:(?:#\s*)?\m((?:pg|fv|gto|fc)[ -]?[0-9]{1,8}|(?:cot|web|inv)-[0-9]{1,8}-[0-9]{1,8})\M'
        || '|#\s*([0-9]{1,8})\M)', 'g') with ordinality hit(parts, ordinality)
     order by hit.ordinality limit 5
  loop
    v_kind := case
      when v_found.parts[2] is not null then null
      when v_found.parts[1] in ('trabajo', 'pega', 'ot', 'presupuesto') then 'workshopJob'
      when v_found.parts[1] in ('factura', 'boleta', 'venta') then 'salesInvoice'
      when v_found.parts[1] = 'compra' then 'purchaseInvoice'
      when v_found.parts[1] = 'gasto' then 'expense'
      when v_found.parts[1] = 'cotizacion' then 'customerQuote'
      when v_found.parts[1] = 'pedido' then 'onlineOrder'
    end;
    for v_hit in
      select numbered.kind, numbered.id
        from public.assistant_references_numbered_internal_v1(
          v_authority.tenant_id, v_authority.capabilities,
          coalesce(v_found.parts[2], v_found.parts[3]), v_kind) numbered
    loop
      if jsonb_array_length(v_refs) < 13 and not exists (
        select 1 from jsonb_array_elements(v_refs) item(value)
         where item.value ->> 'kind' = v_hit.kind and item.value ->> 'id' = v_hit.id::text
      ) then
        v_refs := v_refs || jsonb_build_object(
          'kind', v_hit.kind, 'id', v_hit.id, 'source', 'named');
      end if;
    end loop;
  end loop;

  if v_run.record_refs is distinct from v_refs then
    if v_run.record_refs <> '[]'::jsonb then
      raise exception 'Assistant references were already attached' using errcode = '22023';
    end if;
    update public.assistant_messages message set record_refs = v_refs
     where message.id = v_run.request_message_id
       and message.tenant_id = v_authority.tenant_id;
  end if;

  -- Lo citado antes en este hilo, lo más nuevo primero, sin repetir lo de
  -- ahora. Un turno que falló no se ve en la conversación y no cuenta.
  select coalesce(jsonb_agg(earlier.ref order by earlier.sequence_no desc, earlier.place),
                  '[]'::jsonb)
    into v_earlier
    from (
      select once.*
        from (
          select distinct on (item.value ->> 'kind', item.value ->> 'id')
                 jsonb_build_object('kind', item.value ->> 'kind', 'id', item.value ->> 'id',
                   'source', 'earlier') as ref,
                 message.sequence_no, item.ordinality as place
            from public.assistant_messages message
            cross join lateral jsonb_array_elements(message.record_refs) with ordinality item
           where message.thread_id = v_run.thread_id
             and message.tenant_id = v_authority.tenant_id
             and message.actor_user_id = v_authority.actor_user_id
             and message.sequence_no < v_run.sequence_no
             and message.record_refs <> '[]'::jsonb
             and message.expires_at > statement_timestamp()
             and not exists (select 1 from public.assistant_runs failed
               where failed.request_message_id = message.id
                 and failed.status in ('failed', 'cancelled', 'timed_out'))
             and not exists (select 1 from jsonb_array_elements(v_refs) now_ref(value)
               where now_ref.value ->> 'kind' = item.value ->> 'kind'
                 and now_ref.value ->> 'id' = item.value ->> 'id')
           order by item.value ->> 'kind', item.value ->> 'id', message.sequence_no desc
        ) once
       order by once.sequence_no desc, once.place limit 4
    ) earlier;

  select coalesce(jsonb_agg(jsonb_build_object(
           'kind', item.value ->> 'kind', 'id', item.value ->> 'id',
           'source', item.value ->> 'source', 'available', row_data.id is not null,
           'label', row_data.label,
           'facts', case when row_data.id is null then null
             else public.assistant_reference_facts_internal_v1(v_authority.tenant_id,
               v_authority.capabilities, row_data.kind, row_data.id) end)
           order by item.ordinality), '[]'::jsonb)
    into v_items
    from jsonb_array_elements(v_refs || v_earlier) with ordinality item
    left join public.assistant_reference_rows_internal_v1(
      v_authority.tenant_id, v_authority.capabilities, v_refs || v_earlier) row_data
      on row_data.kind = item.value ->> 'kind' and row_data.id::text = item.value ->> 'id';

  return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'items', v_items);
end;
$$;

revoke all on function
  public.assistant_reference_visible_internal_v1(text, jsonb),
  public.assistant_document_key_internal_v1(text),
  public.assistant_refs_valid_internal_v1(jsonb, integer),
  public.assistant_reference_rows_internal_v1(uuid, jsonb, jsonb),
  public.assistant_references_numbered_internal_v1(uuid, jsonb, text, text),
  public.assistant_reference_facts_internal_v1(uuid, jsonb, text, uuid),
  public.assistant_reference_search_v1(text, jsonb, integer),
  public.assistant_turn_references_v1(uuid, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function
  public.assistant_reference_search_v1(text, jsonb, integer),
  public.assistant_turn_references_v1(uuid, jsonb)
  to authenticated;

commit;
