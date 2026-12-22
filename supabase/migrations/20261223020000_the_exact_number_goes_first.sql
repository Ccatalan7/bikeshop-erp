-- 20261223020000: al citar, el número exacto va antes que lo parecido, en todas
-- las clases de documento.
--
-- `20261223010000` ponía primero el número exacto de una sola clase. Con los
-- datos reales, «764» mostraba el trabajo, seis clientes con 764 dentro del
-- teléfono y recién después la factura FV-00764.
--
-- Sólo cambia `assistant_reference_search_v1` (la lista). Lo que se resuelve en
-- el turno sigue siendo una sola clase: ahí «#764» tiene que ser un registro.
-- Recuperación: volver la función a su texto de 20261223010000.

begin;
set local lock_timeout = '5s';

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
        from (
          select document.kind, document.id, document.place, document.number
            from (
              select 'workshopJob'::text as kind, job.id, job.job_number as number, 1 as place
                from public.mechanic_jobs job
               where job.tenant_id = v_authority.tenant_id and job.deleted_at is null
              union all
              select 'salesInvoice', invoice.id, invoice.invoice_number, 2
                from public.sales_invoices invoice
               where invoice.tenant_id = v_authority.tenant_id
              union all
              select 'purchaseInvoice', invoice.id, invoice.invoice_number, 3
                from public.purchase_invoices invoice
               where invoice.tenant_id = v_authority.tenant_id
              union all
              select 'expense', expense.id, expense.expense_number, 4
                from public.expenses expense where expense.tenant_id = v_authority.tenant_id
              union all
              select 'customerQuote', quote.id, quote.quote_number, 5
                from public.customer_quotes quote where quote.tenant_id = v_authority.tenant_id
              union all
              select 'onlineOrder', web.id, web.order_number, 6
                from public.online_orders web
               where web.tenant_id = v_authority.tenant_id and web.is_test is not true
            ) document
           where document.number ~ '[0-9]'
             and public.assistant_document_key_internal_v1(document.number) ~ (
               case when v_query ~ '^[0-9 -]+$' then '(^|-)' else '^' end
               || public.assistant_document_key_internal_v1(v_query) || '$')
           order by document.place, document.number desc limit 12
        ) exact;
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

commit;
