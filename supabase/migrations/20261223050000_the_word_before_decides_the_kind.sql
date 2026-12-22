-- 20261223050000: «factura #12» es la factura, no el trabajo 12.
--
-- Al mandar el mensaje la palabra de antes ya decidía la clase. En la lista que se
-- abre con «#» no: llegaba sólo «12», el trabajo salía primero y Enter lo citaba. Lo
-- vio GPT al revisar (2026-12-22). Ahora las dos partes leen la palabra con la misma
-- función, y «factura #» sin número trae las facturas recientes.
--
-- Recuperación: volver a crear `assistant_reference_search_v1` sin `p_before` y
-- `assistant_turn_references_v1` como quedaron en 20261223030000 y 20261223010000.

begin;

set local lock_timeout = '5s';

-- Qué clase de registro nombra la última palabra de un texto («la factura», «la
-- factura n°»), o nulo.
create function public.assistant_reference_noun_kind_internal_v1(p_text text)
returns text
language sql
immutable
set search_path = pg_catalog, public, pg_temp
as $$
  select case
    when noun.word in ('trabajo', 'trabajos', 'pega', 'pegas', 'ot', 'presupuesto', 'presupuestos')
      then 'workshopJob'
    when noun.word in ('factura', 'facturas', 'boleta', 'boletas', 'venta', 'ventas')
      then 'salesInvoice'
    when noun.word in ('compra', 'compras') then 'purchaseInvoice'
    when noun.word in ('gasto', 'gastos') then 'expense'
    when noun.word in ('cotizacion', 'cotizaciones') then 'customerQuote'
    when noun.word in ('pedido', 'pedidos') then 'onlineOrder'
    when noun.word in ('cliente', 'clienta', 'clientes') then 'customer'
    when noun.word in ('bici', 'bicis', 'bicicleta', 'bicicletas') then 'bike'
    when noun.word in ('producto', 'productos', 'repuesto', 'repuestos') then 'product'
  end
  from (select substring(public.global_search_fold(right(coalesce(p_text, ''), 60))
    from '([a-z]+)(?:[^a-z0-9]+(?:numero|nro|num|n))?[^a-z0-9]*$') as word) noun
$$;

-- Lo que se ofrece al escribir «#». Cambia de firma: la anterior no salió en ninguna
-- versión publicada, y quien la llame sin `p_before` recibe lo mismo de antes.
drop function public.assistant_reference_search_v1(text, jsonb, integer);

create function public.assistant_reference_search_v1(
  p_query text default '',
  p_open jsonb default '[]'::jsonb,
  p_limit integer default 6,
  p_before text default ''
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
  -- «factura #12» o «#factura 12»: lo que dice la palabra va primero, y Enter lo
  -- elige.
  v_kind text := coalesce(
    public.assistant_reference_noun_kind_internal_v1(p_before),
    public.assistant_reference_noun_kind_internal_v1(substring(v_query from '^\S+(?=\s)')));
  v_answer jsonb;
  v_tokens jsonb;
  v_refs jsonb := '[]'::jsonb;
  v_more jsonb;
begin
  select authority.tenant_id, authority.capabilities
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.operational') authority;

  if octet_length(v_query) > 160 or octet_length(coalesce(p_before, '')) > 240
     or not public.assistant_refs_valid_internal_v1(p_open, 6) then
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
          order by job.updated_at desc nulls last
          limit case when v_kind = 'workshopJob' then 12 else 8 end)
        union all
        (select 'salesInvoice', invoice.id, invoice.updated_at
           from public.sales_invoices invoice
          where invoice.tenant_id = v_authority.tenant_id
          order by invoice.updated_at desc nulls last
          limit case when v_kind = 'salesInvoice' then 12 else 5 end)
        union all
        (select 'purchaseInvoice', invoice.id, invoice.updated_at
           from public.purchase_invoices invoice
          where invoice.tenant_id = v_authority.tenant_id
          order by invoice.updated_at desc nulls last
          limit case when v_kind = 'purchaseInvoice' then 12 else 2 end)
        union all
        (select 'expense', expense.id, expense.updated_at
           from public.expenses expense
          where expense.tenant_id = v_authority.tenant_id
          order by expense.updated_at desc nulls last
          limit case when v_kind = 'expense' then 12 else 2 end)
        union all
        (select 'customerQuote', quote.id, quote.updated_at
           from public.customer_quotes quote
          where quote.tenant_id = v_authority.tenant_id
          order by quote.updated_at desc nulls last
          limit case when v_kind = 'customerQuote' then 12 else 2 end)
        union all
        (select 'onlineOrder', web.id, web.updated_at
           from public.online_orders web
          where web.tenant_id = v_authority.tenant_id and web.is_test is not true
          order by web.updated_at desc nulls last
          limit case when v_kind = 'onlineOrder' then 12 else 2 end)
        -- Clientes, bicis y productos salen sólo si la palabra de antes los nombra:
        -- entre lo reciente taparían los documentos.
        union all
        (select 'customer', customer.id, customer.updated_at
           from public.customers customer
          where customer.tenant_id = v_authority.tenant_id and v_kind = 'customer'
          order by customer.updated_at desc nulls last limit 12)
        union all
        (select 'bike', bike.id, bike.updated_at
           from public.bikes bike
          where bike.tenant_id = v_authority.tenant_id and v_kind = 'bike'
          order by bike.updated_at desc nulls last limit 12)
        union all
        (select 'product', product.id, product.updated_at
           from public.products product
          where product.tenant_id = v_authority.tenant_id and v_kind = 'product'
            and product.merged_into_product_id is null and product.is_active is not false
          order by product.updated_at desc nulls last limit 12)
      ) recent;
    v_refs := v_refs || v_more;
    -- Lo de otra clase queda después y aparte, por si la palabra decía otra cosa.
    if v_kind is not null then
      select jsonb_agg(case when item.value ->> 'kind' = v_kind then item.value
               else item.value || jsonb_build_object('group', 'other') end
               order by item.ordinality)
        into v_refs from jsonb_array_elements(v_refs) with ordinality item;
    end if;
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

  if v_kind is not null then
    select coalesce(jsonb_agg(item.value
             order by (item.value ->> 'kind' = v_kind) desc, item.ordinality), '[]'::jsonb)
      into v_refs from jsonb_array_elements(v_refs) with ordinality item;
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

-- Lo que un mensaje cita: la misma función decide la clase de «factura #12».
create or replace function public.assistant_turn_references_v1(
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
        '(?:\m([a-z]+)\s+(?:(?:numero|nro|num|n)[.°º]*\s*)?|(,|/|\my|\me|\mo)\s*)?'
        || '(?:(?:#\s*)?\m((?:pg|fv|gto|fc)[ -]?[0-9]{1,8}|(?:cot|web|inv)-[0-9]{1,8}-[0-9]{1,8})\M'
        || '|#\s*([0-9]{1,8})\M)', 'g') with ordinality hit(parts, ordinality)
     order by hit.ordinality limit 5
  loop
    -- «facturas #12 y #13»: la segunda sigue siendo una factura.
    v_kind := case
      when v_found.parts[3] is not null then null
      when v_found.parts[1] in ('y', 'e', 'o') or v_found.parts[2] is not null then v_kind
      else public.assistant_reference_noun_kind_internal_v1(v_found.parts[1])
    end;
    for v_hit in
      select numbered.kind, numbered.id
        from public.assistant_references_numbered_internal_v1(
          v_authority.tenant_id, v_authority.capabilities,
          coalesce(v_found.parts[3], v_found.parts[4]), v_kind) numbered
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
  public.assistant_reference_noun_kind_internal_v1(text),
  public.assistant_reference_search_v1(text, jsonb, integer, text)
  from public, anon, authenticated, service_role;
grant execute on function public.assistant_reference_search_v1(text, jsonb, integer, text)
  to authenticated;

notify pgrst, 'reload schema';

commit;
