-- 20261223030000: tres correcciones de citar registros, halladas al releerlo.
--
--   1. **Las fechas.** Lo citado le llegaba al modelo con la hora en UTC. Un
--      documento que sólo guarda el día queda a medianoche UTC, y pasado a la hora
--      de Chile es el día anterior: 174 de 347 gastos y 39 de 53 plazos de
--      trabajos. Ahora llega el día escrito, o la fecha y hora del taller. La
--      regla es la de siempre (`accounting_day_internal`).
--   2. **El número.** Encontrar «764» calculaba la clave de los 2.900 documentos
--      del taller (137 ms, y otra vez por cada número del mensaje). Ahora se mira
--      primero qué números traen esos dígitos.
--   3. **Un solo dueño del número exacto.** La lista y el turno tenían cada uno su
--      copia de las seis consultas. Los pedidos web de prueba salen sólo con su
--      código entero.
--
-- No cambia la forma de ninguna respuesta. Recuperación: volver las tres funciones
-- a su texto de 20261223010000 y 20261223020000 y borrar las dos nuevas.

begin;
set local lock_timeout = '5s';

-- Cuándo pasó algo, como lo diría el taller: el día solo si el documento guarda
-- sólo el día, o el día y la hora de aquí.
create function public.assistant_moment_internal_v1(p_tenant_id uuid, p_at timestamptz)
returns text
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  select case
    when p_at is null then null
    when (p_at at time zone 'UTC')::time = time '00:00'
      or (p_at at time zone public.workshop_time_zone_internal(p_tenant_id))::time = time '00:00'
      then public.accounting_day_internal(p_tenant_id, p_at)::text
    else to_char(p_at at time zone public.workshop_time_zone_internal(p_tenant_id),
      'YYYY-MM-DD HH24:MI')
  end
$$;

-- Los documentos que llevan exactamente ese número, en todas las clases que esa
-- persona ve. Un número sin letras calza con el final («764» es PG-00764 y también
-- FV-00764); un código entero, sólo con el suyo.
create function public.assistant_documents_numbered_internal_v1(
  p_tenant_id uuid, p_capabilities jsonb, p_number text, p_kind text default null
)
returns table (kind text, id uuid, place integer, number text)
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  with wanted as (
    -- Sin los dígitos de su último grupo un documento no puede calzar: se filtra
    -- por ellos antes de calcular la clave de cada uno.
    select written.key, written.key ~ '^[0-9-]+$' as bare,
           '%' || substring(written.key from '([0-9]+)$') || '%' as digits
      from (select public.assistant_document_key_internal_v1(p_number) as key) written
     where written.key ~ '[0-9]$'
  ), candidates as (
    select 'workshopJob'::text as kind, job.id, job.job_number as number, 1 as place
      from wanted join public.mechanic_jobs job on job.job_number like wanted.digits
     where job.tenant_id = p_tenant_id and job.deleted_at is null
    union all
    select 'salesInvoice', invoice.id, invoice.invoice_number, 2
      from wanted join public.sales_invoices invoice on invoice.invoice_number like wanted.digits
     where invoice.tenant_id = p_tenant_id
    union all
    select 'purchaseInvoice', invoice.id, invoice.invoice_number, 3
      from wanted join public.purchase_invoices invoice on invoice.invoice_number like wanted.digits
     where invoice.tenant_id = p_tenant_id
    union all
    select 'expense', expense.id, expense.expense_number, 4
      from wanted join public.expenses expense on expense.expense_number like wanted.digits
     where expense.tenant_id = p_tenant_id
    union all
    select 'customerQuote', quote.id, quote.quote_number, 5
      from wanted join public.customer_quotes quote on quote.quote_number like wanted.digits
     where quote.tenant_id = p_tenant_id
    union all
    select 'onlineOrder', web.id, web.order_number, 6
      from wanted join public.online_orders web on web.order_number like wanted.digits
     where web.tenant_id = p_tenant_id and (web.is_test is not true or not wanted.bare)
  )
  select candidate.kind, candidate.id, candidate.place, candidate.number
    from candidates candidate, wanted
   where (p_kind is null or candidate.kind = p_kind)
     and public.assistant_reference_visible_internal_v1(candidate.kind, p_capabilities)
     and case when wanted.bare
           then public.assistant_document_key_internal_v1(candidate.number)
                ~ ('(^|-)' || wanted.key || '$')
           else public.assistant_document_key_internal_v1(candidate.number) = wanted.key
         end
$$;

-- En el turno, un número suelto es primero un trabajo, que es como se habla en el
-- taller; sólo si no hay trabajo con ese número se mira lo demás. [p_kind] lo acota
-- cuando la frase dice qué es.
create or replace function public.assistant_references_numbered_internal_v1(
  p_tenant_id uuid, p_capabilities jsonb, p_number text, p_kind text default null
)
returns table (kind text, id uuid)
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  select found.kind, found.id
    from (select document.*, min(document.place) over () as first_place
            from public.assistant_documents_numbered_internal_v1(
              p_tenant_id, p_capabilities, p_number, p_kind) document) found
   where found.place = found.first_place
   order by found.number desc
   limit 3
$$;

-- Lo que dice hoy cada registro, para el modelo. Sin ids ni teléfonos.
create or replace function public.assistant_reference_facts_internal_v1(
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
        'arrivedAt', public.assistant_moment_internal_v1(p_tenant_id, job.arrival_date),
        'deadline', public.assistant_moment_internal_v1(p_tenant_id, job.deadline),
        'deliveredAt', public.assistant_moment_internal_v1(p_tenant_id, job.delivered_at),
        'quotationStatus', job.quotation_status,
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
        'status', invoice.status,
        'date', public.assistant_moment_internal_v1(p_tenant_id, invoice.date),
        'dueDate', public.assistant_moment_internal_v1(p_tenant_id, invoice.due_date),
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
        'status', invoice.status,
        'date', public.assistant_moment_internal_v1(p_tenant_id, invoice.date),
        'dueDate', public.assistant_moment_internal_v1(p_tenant_id, invoice.due_date),
        'receivedAt', public.assistant_moment_internal_v1(p_tenant_id, invoice.received_date),
        'total', invoice.total,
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
        'date', public.assistant_moment_internal_v1(p_tenant_id, expense.issue_date),
        'total', expense.total_amount,
        'balance', expense.balance, 'paymentStatus', expense.payment_status,
        'postingStatus', expense.posting_status, 'notes', left(expense.notes, 300))
        from public.expenses expense
        left join public.expense_categories category on category.id = expense.category_id
         and category.tenant_id = p_tenant_id
       where expense.id = p_id and expense.tenant_id = p_tenant_id)
    when 'customerQuote' then (
      select jsonb_build_object(
        'number', quote.quote_number, 'customer', quote.customer_name,
        'status', quote.status,
        'requestedAt', public.assistant_moment_internal_v1(p_tenant_id, quote.requested_at),
        'expiresAt', public.assistant_moment_internal_v1(p_tenant_id, quote.expires_at), 'customerNotes', left(quote.customer_notes, 300),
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
        'deliveryType', web.delivery_type,
        'createdAt', public.assistant_moment_internal_v1(p_tenant_id, web.created_at),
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
            'status', recent.status,
            'arrivedAt', public.assistant_moment_internal_v1(p_tenant_id, recent.arrival_date)))
          from (select job.job_number, coalesce(state.name, job.status) as status, job.arrival_date
            from public.mechanic_jobs job
            left join public.job_statuses state on state.id = job.status_id
             and state.tenant_id = p_tenant_id
            where job.customer_id = customer.id and job.tenant_id = p_tenant_id
              and job.deleted_at is null
            order by job.arrival_date desc nulls last, job.id limit 6) recent),
        'recentInvoices', case when p_capabilities ? 'ai.read.sales' then (
          select jsonb_agg(jsonb_build_object('number', recent.invoice_number,
            'status', recent.status,
            'date', public.assistant_moment_internal_v1(p_tenant_id, recent.date),
            'total', recent.total,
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
            'status', recent.status,
            'arrivedAt', public.assistant_moment_internal_v1(p_tenant_id, recent.arrival_date)))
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

create or replace function public.assistant_reference_search_v1(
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
    -- El número exacto primero, con el código entero o sin él, y en todas las
    -- clases: detrás del trabajo 764 va la factura 764, y no los teléfonos que
    -- traen ese número adentro.
    if v_query ~ '^[A-Za-z]{0,4}[ -]?[0-9][0-9 -]*$' then
      select coalesce(jsonb_agg(jsonb_build_object(
               'kind', exact.kind, 'id', exact.id, 'group', 'match')
               order by exact.place, exact.number desc), '[]'::jsonb)
        into v_refs
        from (select document.*
                from public.assistant_documents_numbered_internal_v1(
                  v_authority.tenant_id, v_authority.capabilities, v_query) document
               order by document.place, document.number desc limit 12) exact;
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

revoke all on function
  public.assistant_moment_internal_v1(uuid, timestamptz),
  public.assistant_documents_numbered_internal_v1(uuid, jsonb, text, text)
  from public, anon, authenticated, service_role;

commit;
