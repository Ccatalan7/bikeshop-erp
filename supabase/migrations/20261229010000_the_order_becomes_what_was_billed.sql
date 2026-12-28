-- La factura electrónica deja la compra lista (2026-12-28).
--
-- Un pedido dice lo que se pidió; la factura, lo que de verdad viene. Hasta ahora la
-- caja se revisaba contra el pedido: a Comercial Ciclo se le pidieron 8 productos y
-- facturó 7, y a TeknoBike, que sólo manda la factura, había que escribirle todo a
-- mano. Desde que se lee entera (20261229000000), el pedido pasa a ser lo facturado:
-- sus líneas, su total, su número y su fecha. Lo que no vino en ella queda anotado
-- (`unbilled`) y deja de contarse como en camino.
--
-- Probado con las seis que habían llegado: las seis suman su neto al peso.

set lock_timeout = '5s';

-- 1. Dónde queda -------------------------------------------------------------------

alter table public.supplier_orders
  add column if not exists tax_document_id uuid references public.received_tax_documents(id) on delete set null,
  add column if not exists unbilled jsonb;
do $check$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.supplier_orders'::regclass and conname = 'supplier_orders_unbilled') then
    alter table public.supplier_orders add constraint supplier_orders_unbilled check (unbilled is null or jsonb_typeof(unbilled) = 'array');
  end if;
end
$check$;
create unique index if not exists supplier_orders_tax_document_key on public.supplier_orders (tax_document_id) where tax_document_id is not null;
comment on column public.supplier_orders.tax_document_id is 'La factura electrónica de este pedido. Sus líneas y su total son los de ella.';
comment on column public.supplier_orders.unbilled is 'Lo que se pidió y no vino en su factura: [{code, description, quantity, product_id}].';

-- 2. Las líneas de una factura, como las guarda un pedido ----------------------------

-- Cada una con su neto ya descontado. Nulo si no suman lo que dice el documento: ahí
-- valen su número y su fecha, y las líneas las pone una persona.
create or replace function public.tax_document_lines_internal(p_document public.received_tax_documents)
returns jsonb
language plpgsql
stable
set search_path = pg_catalog, public
as $$
declare
  v_lines jsonb;
  v_sum numeric;
  v_adjust jsonb;
  v_said numeric := p_document.net_amount + p_document.exempt_amount;
begin
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'code', nullif(btrim(said.code), ''),
           -- Media docena de metros no es una cantidad que se cuente en una caja.
           'description', left(said.name || case when whole then '' else ' (' || trim_scale(said.quantity) || coalesce(' ' || said.measure, '') || ')' end, 300),
           'quantity', case when whole then said.quantity::integer else 1 end,
           'unit', round(said.amount / case when whole then said.quantity else 1 end, 4), 'total', said.amount)) order by said.n), sum(said.amount)
    into v_lines, v_sum
    from (select (l->>'n')::integer as n, l->>'code' as code, l->>'measure' as measure, (l->>'amount')::numeric as amount, coalesce((l->>'quantity')::numeric, 1) as quantity,
                 concat_ws(' ', l->>'name', case when l->>'detail' is not null and position(public.mail_fold_internal(l->>'detail') in public.mail_fold_internal(coalesce(l->>'name', ''))) = 0
                                                 then l->>'detail' end) as name
            from jsonb_array_elements(coalesce(p_document.metadata->'lines', '[]'::jsonb)) l
           where coalesce((l->>'amount')::numeric, 0) > 0 and coalesce(l->>'name', l->>'detail') is not null) said
   cross join lateral (select said.quantity >= 1 and said.quantity = trunc(said.quantity) and said.quantity < 100000 as whole) kind;
  if v_lines is null or jsonb_array_length(v_lines) > 300 then return null; end if;
  for v_adjust in select a from jsonb_array_elements(coalesce(p_document.metadata->'adjustments', '[]'::jsonb)) a loop
    v_sum := v_sum + case when v_adjust->>'kind' = 'R' then 1 else -1 end
                     * case when v_adjust->>'unit' = '%' then v_sum * (v_adjust->>'value')::numeric / 100 else (v_adjust->>'value')::numeric end;
  end loop;
  return case when abs(v_sum - v_said) <= greatest(2, v_said * 0.0005) then v_lines end;
end
$$;

-- 3. El pedido pasa a ser lo facturado ----------------------------------------------

-- Un pedido lleva una factura. La segunda del mismo pedido es otra compra, con su
-- número y su caja.
create or replace function public.supplier_order_bill_internal(p_document_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  d public.received_tax_documents%rowtype;
  o public.supplier_orders%rowtype;
  v_lines jsonb;
  v_refs text[];
  v_done boolean;
  v_unbilled jsonb;
  v_known jsonb;
  v_new uuid;
begin
  select doc.* into d from public.received_tax_documents doc where doc.id = p_document_id for update;
  if not found or d.document_type_code not in ('33', '34') or d.supplier_id is null then return null; end if;
  select so.* into o from public.supplier_orders so where so.tenant_id = d.tenant_id and so.tax_document_id = d.id;
  if found then return o.id; end if;
  v_lines := public.tax_document_lines_internal(d);
  select coalesce(array_agg(distinct regexp_replace(r->>'folio', '\s', '', 'g')), '{}') into v_refs
    from jsonb_array_elements(coalesce(d.metadata->'references', '[]'::jsonb)) r
   where r->>'folio' is not null and coalesce(r->>'type', '') not in ('33', '34', '39', '52', '56', '61', 'SET');

  -- Primero el pedido que ya nombra este folio; después el que nombra la factura, el
  -- del mismo total y el que tiene la mitad de sus productos.
  select so.* into o
    from public.supplier_orders so
    left join lateral (
      select count(*) filter (where exists (
               select 1 from public.supplier_order_lines ol where ol.order_id = so.id and ol.supplier_code = l->>'code'))::numeric / nullif(count(*), 0) as part
        from jsonb_array_elements(coalesce(v_lines, '[]'::jsonb)) l) same on true
    cross join lateral (select case
      when so.order_ref = 'Factura ' || d.normalized_folio or exists (
        select 1 from public.supplier_order_events e where e.order_id = so.id and e.kind = 'invoiced'
           and regexp_replace(e.details->>'folio', '[^0-9]', '', 'g') = d.normalized_folio) then 1
      when so.order_ref = any (v_refs) or so.other_refs && v_refs then 2
      when abs(so.total_amount - d.total_amount) <= 5 then 3
      when same.part >= 0.5 then 4 end as step) match
   where so.tenant_id = d.tenant_id and so.supplier_id = d.supplier_id and so.origin <> 'erp' and so.tax_document_id is null
     and match.step is not null and so.closed_at is null
     and so.ordered_at < d.received_at + interval '1 day' and so.ordered_at > d.received_at - interval '60 days'
     -- Dos facturas nombradas en el mismo pedido: se lo queda la que trae más de lo suyo.
     and (match.step <> 1 or so.order_ref = 'Factura ' || d.normalized_folio or so.lines_state <> 'ok' or same.part >= 0.5)
     and (match.step <= 2 or not exists (
       select 1 from public.supplier_order_events e where e.order_id = so.id and e.kind in ('registered', 'received')))
   order by match.step, same.part desc nulls last, so.ordered_at desc
   limit 1;

  if o.id is null then
    -- Nadie vio el pedido: sólo si a ese proveedor se le compran productos (el dominio
    -- y la luz también mandan factura) y nadie la registró ya.
    if d.received_at < now() - interval '120 days' or exists (
         select 1 from public.purchase_invoices pi
          where pi.tenant_id = d.tenant_id and pi.supplier_id = d.supplier_id and pi.status not in ('draft', 'cancelled')
            and regexp_replace(coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number, ''), '[^0-9]', '', 'g') = d.normalized_folio)
       or not exists (
         select 1 from public.purchase_invoice_lines pil
           join public.purchase_invoices pi on pi.id = pil.purchase_invoice_id
          where pi.tenant_id = d.tenant_id and pi.supplier_id = d.supplier_id and pil.product_id is not null) then
      update public.received_tax_documents set status = 'validated' where id = d.id;
      return null;
    end if;
    v_new := public.supplier_order_save_internal(d.tenant_id, d.supplier_id, 'mail', d.received_at,
      jsonb_strip_nulls(jsonb_build_object('ref', 'Factura ' || d.normalized_folio, 'net', d.net_amount + d.exempt_amount, 'tax', d.tax_amount, 'total', d.total_amount,
        'lines', v_lines, 'lines_state', case when v_lines is null then 'none' else 'ok' end)));
    select so.* into o from public.supplier_orders so where so.id = v_new;
  else
    v_done := exists (select 1 from public.supplier_order_events e where e.order_id = o.id and e.kind in ('registered', 'received'));
    -- Lo que ya entró no se reescribe; si estaba sin su detalle, se le pone para que la
    -- próxima compra traiga sus productos.
    if v_lines is not null and (not v_done or o.lines_state <> 'ok') then
      with ordered as (
        select l.supplier_code as code, public.mail_fold_internal(l.description) as name, (array_agg(l.description order by l.line_no))[1] as description,
               sum(l.quantity) as quantity, (array_agg(l.product_id order by l.line_no) filter (where l.product_id is not null))[1] as product_id
          from public.supplier_order_lines l where l.order_id = o.id group by 1, 2
      ), billed as (
        select l->>'code' as code, public.mail_fold_internal(l->>'description') as name, sum((l->>'quantity')::numeric) as quantity
          from jsonb_array_elements(v_lines) l group by 1, 2
      )
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('code', ordered.code, 'description', ordered.description,
               'quantity', (ordered.quantity - coalesce(got.quantity, 0))::integer, 'product_id', ordered.product_id)) order by ordered.description)
        into v_unbilled
        from ordered
        left join lateral (
          select sum(billed.quantity) as quantity from billed
           where billed.code = ordered.code or (billed.code is null or ordered.code is null) and billed.name = ordered.name) got on true
       where o.lines_state = 'ok' and ordered.quantity > coalesce(got.quantity, 0);

      -- Si dice lo mismo, las líneas se quedan: alguien puede estar revisando la caja.
      if not (o.lines_state = 'ok' and v_unbilled is null
              and (select jsonb_agg(jsonb_build_array(l.supplier_code, l.quantity::integer) order by l.supplier_code, l.quantity) from public.supplier_order_lines l where l.order_id = o.id)
                is not distinct from (select jsonb_agg(jsonb_build_array(l->>'code', (l->>'quantity')::integer) order by l->>'code', (l->>'quantity')::numeric) from jsonb_array_elements(v_lines) l)) then
        select coalesce(jsonb_agg(jsonb_build_object('code', l.supplier_code, 'name', public.mail_fold_internal(l.description), 'product', l.product_id) order by l.line_no), '[]'::jsonb)
          into v_known from public.supplier_order_lines l where l.order_id = o.id and l.product_id is not null;
        delete from public.supplier_order_lines l where l.order_id = o.id;
        insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id)
        select o.tenant_id, o.id, e.ord::integer, e.l->>'code', e.l->>'description', (e.l->>'quantity')::numeric, (e.l->>'unit')::numeric, (e.l->>'total')::numeric,
               (select (k->>'product')::uuid from jsonb_array_elements(v_known) k
                 where k->>'code' = e.l->>'code' or (k->>'code' is null or e.l->>'code' is null) and k->>'name' = public.mail_fold_internal(e.l->>'description') limit 1)
          from jsonb_array_elements(v_lines) with ordinality as e(l, ord);
      end if;
      update public.supplier_orders so set lines_state = 'ok' where so.id = o.id;
    end if;
    if not v_done then
      update public.supplier_orders so
         set net_amount = d.net_amount + d.exempt_amount, tax_amount = d.tax_amount, total_amount = d.total_amount, unbilled = v_unbilled
       where so.id = o.id;
    elsif o.total_amount is null then
      update public.supplier_orders so
         set net_amount = d.net_amount + d.exempt_amount, tax_amount = d.tax_amount, total_amount = d.total_amount
       where so.id = o.id;
    end if;
  end if;

  update public.supplier_orders so set tax_document_id = d.id, updated_at = clock_timestamp() where so.id = o.id;
  -- Lo que faltaba en otra factura del mismo proveedor y viene en ésta ya no falta.
  update public.supplier_orders so
     set unbilled = (select jsonb_agg(u) from jsonb_array_elements(so.unbilled) u
                      where not exists (select 1 from jsonb_array_elements(coalesce(v_lines, '[]'::jsonb)) l where l->>'code' = u->>'code'))
   where so.tenant_id = d.tenant_id and so.supplier_id = d.supplier_id and so.id <> o.id and so.unbilled is not null
     and so.ordered_at > d.received_at - interval '60 days'
     and exists (select 1 from jsonb_array_elements(so.unbilled) u, jsonb_array_elements(coalesce(v_lines, '[]'::jsonb)) l where l->>'code' = u->>'code');

  -- Su señal: la del correo, si ya estaba, pasa a este pedido con lo que dice el papel.
  update public.supplier_order_events e
     set order_id = o.id, details = e.details || jsonb_build_object('folio', d.normalized_folio, 'total', d.total_amount, 'on', d.issued_on)
   where e.tenant_id = d.tenant_id and e.supplier_id = d.supplier_id and e.kind = 'invoiced'
     and (regexp_replace(e.details->>'folio', '[^0-9]', '', 'g') = d.normalized_folio
          or (e.source_type = 'mail' and e.source_id = d.metadata->>'message' and nullif(e.details->>'folio', '') is null));
  if not found then
    insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
    values (d.tenant_id, d.supplier_id, o.id, 'invoiced', d.received_at, 'mail', coalesce(d.metadata->>'message', d.id::text) || ':' || d.normalized_folio,
            jsonb_build_object('folio', d.normalized_folio, 'total', d.total_amount, 'on', d.issued_on))
    on conflict (tenant_id, source_type, source_id, kind) do nothing;
  end if;
  update public.received_tax_documents set status = 'validated' where id = d.id;
  return o.id;
end
$$;

-- 4. En la pasada de los pedidos -----------------------------------------------------

do $settle$
declare
  source text := pg_get_functiondef('public.supplier_orders_settle_internal(uuid)'::regprocedure);
  anchor text := '  -- 4.4 La compra ya registrada.';
begin
  if source like '%supplier_order_bill_internal%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la pasada de los pedidos a proveedores';
  end if;
  execute replace(source, anchor, $new$  -- 4.35 La factura electrónica: el pedido pasa a ser lo que facturaron
  -- (20261229010000). La que trae más primero: se queda con el pedido.
  for e in
    select doc.id from public.received_tax_documents doc
     where doc.tenant_id = p_tenant_id and doc.source = 'integration' and doc.status = 'captured'
       and doc.document_type_code in ('33', '34') and doc.supplier_id is not null
       and doc.received_at > now() - interval '120 days'
     order by doc.received_at::date, doc.total_amount desc, doc.id
  loop
    begin
      if public.supplier_order_bill_internal(e.id) is not null then v_attached := v_attached + 1; end if;
    exception when others then
      v_failed := v_failed + 1;
    end;
  end loop;

$new$ || anchor);
end
$settle$;

-- 5. En la caja: el número y la fecha del papel, y lo que no facturaron ----------------

do $box$
declare
  source text := pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure);
  mail_anchor text := '  -- El número que el proveedor mandó por correo, si es uno solo.' || chr(10);
  json_anchor text := '''paid'', v_paid, ''document'', v_mail,';
begin
  if source like '%tax_document_id%' then return; end if;
  if cardinality(string_to_array(source, mail_anchor)) <> 2 or cardinality(string_to_array(source, json_anchor)) <> 2
     or cardinality(string_to_array(source, '  select jsonb_build_object(''number'', min(e.details->>''folio'')')) <> 2 then
    raise exception 'Revisar la caja del proveedor';
  end if;
  source := replace(source, mail_anchor, $new$  -- El de su factura electrónica, con su fecha (20261229010000).
  select jsonb_build_object('number', coalesce(doc.display_folio, doc.normalized_folio), 'on', doc.issued_on) into v_bill
    from public.received_tax_documents doc where doc.id = v_order.tax_document_id and doc.tenant_id = v_tenant;
$new$ || mail_anchor);
  source := replace(source, '  v_mail jsonb;' || chr(10), '  v_mail jsonb;' || chr(10) || '  v_bill jsonb;' || chr(10));
  source := replace(source, json_anchor, $new$'paid', v_paid, 'document', coalesce(v_bill, v_mail),
    'unbilled', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('description', coalesce(nullif(btrim(p.website_name), ''), p.name, u->>'description'), 'quantity', (u->>'quantity')::integer)))
                   from jsonb_array_elements(coalesce(v_order.unbilled, '[]'::jsonb)) u
                   left join public.products p on p.id = (u->>'product_id')::uuid and p.tenant_id = v_tenant),$new$);
  execute source;
end
$box$;

-- Vence el día que dice la factura.
do $receive$
declare
  source text := pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure);
  anchor text := '(v_day + 30)::timestamp at time zone v_zone';
begin
  if source like '%tax_document_id%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar el ingreso de la caja del proveedor';
  end if;
  execute replace(source, anchor, $new$coalesce((
      select greatest((doc.metadata->>'due_on')::date, v_day) from public.received_tax_documents doc
       where doc.id = v_order.tax_document_id and doc.tenant_id = v_tenant and doc.normalized_folio = regexp_replace(v_number, '[^0-9]', '', 'g')), v_day + 30)::timestamp at time zone v_zone$new$);
end
$receive$;

revoke all on function public.tax_document_lines_internal(public.received_tax_documents), public.supplier_order_bill_internal(uuid) from public, anon, authenticated;
comment on function public.supplier_order_bill_internal(uuid) is
  'Une una factura electrónica a su pedido y lo deja como lo facturado: líneas, total, número y fecha. Sin pedido, la compra nace de ella.';
