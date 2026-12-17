-- Llegó la caja: lo que se pidió, revisado contra lo que viene, entra de una vez.
--
-- El ERP sabe qué se le pidió a un proveedor, a qué precio y cuándo se pagó
-- (20261216104123). Pero «Ingresar» abría el formulario de compra en blanco, y
-- después había que guardar, confirmar, pagar y recibir. Por eso una caja pasaba
-- días en el taller sin existir para el ERP: se vendían cosas que quedaban bajo
-- cero, el comprador volvía a pedir lo que ya estaba, y alguna no entró nunca.
--
-- `supplier_order_box_v1` trae la caja lista para revisar: las líneas con su
-- producto, las que todavía no lo tienen con las que se les parecen, y el pago
-- que está en el banco. `supplier_order_receive_v1` la ingresa entera o nada: la
-- factura con su asiento, el pago con la fecha del banco, la recepción que sube
-- el stock y lo que se eligió para cada código, que queda para la próxima.
--
-- No inventa un camino nuevo: usa la recepción profesional
-- (`create_purchase_goods_receipt`) y los mismos asientos que la compra a mano.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. El pago que ya está en el banco
-- ---------------------------------------------------------------------------

-- El banco escribe al mismo proveedor de varias formas y a veces corta el nombre.
create or replace function public.bank_counterparty_internal(p_text text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select nullif(btrim(regexp_replace(regexp_replace(public.mail_fold_internal(coalesce(p_text, '')), '\minternet\M', ' ', 'g'),
                                     '[^a-z0-9]+', ' ', 'g')), '')
$function$;

-- El movimiento que pagó este pedido, si está en la cartola y nadie lo usó: el
-- monto justo, o el nombre con que ese proveedor sale en los pagos ya conciliados.
create or replace function public.supplier_order_payment_internal(p_order public.supplier_orders, p_total numeric)
returns table (row_id uuid, import_id uuid, booked_on date, amount numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with zone as (
    select coalesce((select nullif(btrim(t.timezone), '') from public.tenants t where t.id = (p_order).tenant_id), 'America/Santiago') as name
  ), known as (
    select distinct public.bank_counterparty_internal(r.counterparty_observed) as name
      from public.purchase_invoices pi
      join public.purchase_payments pp on pp.tenant_id = pi.tenant_id and pp.invoice_id = pi.id
      join public.bank_reconciliation_allocations a
        on a.tenant_id = pi.tenant_id and a.target_kind = 'purchase_payment' and a.target_id = pp.id
      join public.bank_statement_rows r on r.tenant_id = a.tenant_id and r.id = a.row_id
     where pi.tenant_id = (p_order).tenant_id and pi.supplier_id = (p_order).supplier_id
       and public.bank_counterparty_internal(r.counterparty_observed) is not null
  ), open_rows as (
    select r.id, r.import_id, r.booking_date, r.amount,
           abs(r.amount - coalesce(p_total, (p_order).total_amount)) <= 1 as exact,
           abs(r.amount - (p_order).total_amount) <= 1 as as_ordered,
           public.bank_counterparty_internal(r.counterparty_observed) in (select known.name from known) as named
      from public.bank_statement_rows r
      cross join zone
      left join public.bank_reconciliation_row_decisions d on d.tenant_id = r.tenant_id and d.row_id = r.id
     where r.tenant_id = (p_order).tenant_id and r.direction = 'debit'
       and r.booking_date between ((p_order).ordered_at at time zone zone.name)::date - 2
                              and ((p_order).ordered_at at time zone zone.name)::date + 60
       and coalesce(d.disposition, 'pending') = 'pending'
       and not exists (
         select 1 from public.bank_reconciliation_allocations a where a.tenant_id = r.tenant_id and a.row_id = r.id)
       -- El que paga justo otro pedido abierto del mismo proveedor es de ese otro.
       and not exists (
         select 1 from public.supplier_orders other
          where other.tenant_id = (p_order).tenant_id and other.supplier_id = (p_order).supplier_id
            and other.id <> (p_order).id and other.closed_at is null
            and abs(other.total_amount - r.amount) <= 1
            and abs((p_order).total_amount - r.amount) > 1
            and not exists (
              select 1 from public.supplier_order_events e where e.order_id = other.id and e.kind = 'registered'))
  )
  select o.id, o.import_id, o.booking_date, o.amount
    from open_rows o
   where (o.named and (o.exact or o.as_ordered or o.amount between (p_order).total_amount * 0.5 and (p_order).total_amount * 1.1))
      or ((o.exact or o.as_ordered) and not exists (select 1 from known))
   order by o.exact desc, o.as_ordered desc, o.booking_date
   limit 1
$function$;

-- ---------------------------------------------------------------------------
-- 2. La caja, lista para revisar
-- ---------------------------------------------------------------------------

-- Los productos que se parecen a una línea que todavía no tiene el suyo. Son para
-- que una persona elija: ninguno se pone solo.
create or replace function public.supplier_line_candidates_internal(p_tenant_id uuid, p_description text)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with line as (
    select btrim(regexp_replace(public.mail_fold_internal(p_description), '\mcables?\M', 'piola', 'g')) as text
  ), goods as (
    select p.id, coalesce(nullif(btrim(p.website_name), ''), p.name) as name, p.sku, p.cost,
           coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')) as image,
           coalesce(p.stock_quantity, p.inventory_qty, 0) as stock,
           coalesce(p.purchase_treatment, 'inventory') = 'workshop_consumable' as supply,
           greatest(
             similarity(line.text, regexp_replace(public.mail_fold_internal(p.name), '\mcables?\M', 'piola', 'g')),
             similarity(line.text, regexp_replace(public.mail_fold_internal(coalesce(p.website_name, '')), '\mcables?\M', 'piola', 'g'))
           ) as likeness
      from public.products p
      cross join line
     where p.tenant_id = p_tenant_id and p.is_active and p.merged_into_product_id is null
       and coalesce(p.product_type, 'product') <> 'service' and not coalesce(p.is_service, false)
       and coalesce(p.purchase_treatment, 'inventory') in ('inventory', 'workshop_consumable')
  ), best as (
    select * from goods where goods.likeness >= 0.28 order by goods.likeness desc, goods.name, goods.id limit 4
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'id', best.id, 'name', best.name, 'sku', best.sku, 'image', best.image, 'stock', best.stock,
           'cost', best.cost, 'supply', nullif(best.supply, false))) order by best.likeness desc, best.name, best.id), '[]'::jsonb)
    from best
$function$;

-- La compra con que ya se ingresó, si alguien lo hizo por otro lado. Una recién
-- guardada todavía no está enlazada (`supplier_orders_settle_all_v1`, cada diez
-- minutos): se reconoce por el mismo total.
create or replace function public.supplier_order_purchase_internal(p_order public.supplier_orders)
returns uuid
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce((p_order).purchase_invoice_id, (
    select e.source_id::uuid
      from public.supplier_order_events e
      join public.purchase_invoices pi on pi.id::text = e.source_id and pi.tenant_id = e.tenant_id
     where e.order_id = (p_order).id and e.kind = 'registered' and e.source_type = 'purchase_invoice'
       and pi.status <> 'cancelled'
     order by e.occurred_at, e.id
     limit 1), (
    select pi.id
      from public.purchase_invoices pi
     where pi.tenant_id = (p_order).tenant_id and pi.supplier_id = (p_order).supplier_id
       and pi.status not in ('draft', 'cancelled')
       and pi.created_at >= (p_order).ordered_at - interval '1 day'
       and pi.created_at < (p_order).ordered_at + interval '90 days'
       and abs(pi.total - (p_order).total_amount) <= 5
       and not exists (
         select 1 from public.supplier_order_events e
          where e.tenant_id = pi.tenant_id and e.source_type = 'purchase_invoice'
            and e.source_id = pi.id::text and e.kind = 'registered')
     order by pi.created_at, pi.id
     limit 1))
$function$;

-- Las otras cajas que ya están en el taller y nadie ha ingresado.
create or replace function public.supplier_order_boxes_waiting_internal(p_tenant_id uuid, p_except uuid)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', box.id, 'supplier', box.supplier, 'lines', box.lines) order by box.arrived_at, box.id), '[]'::jsonb)
    from (
      select so.id, s.name as supplier, min(e.occurred_at) as arrived_at,
             (select count(*) from public.supplier_order_lines l where l.order_id = so.id) as lines
        from public.supplier_orders so
        join public.suppliers s on s.id = so.supplier_id and s.tenant_id = so.tenant_id
        join public.supplier_order_events e on e.order_id = so.id and e.kind = 'delivered'
       where so.tenant_id = p_tenant_id and so.id is distinct from p_except and so.closed_at is null and so.origin <> 'erp'
         and so.lines_state = 'ok'
         and not exists (
           select 1 from public.supplier_order_events done where done.order_id = so.id and done.kind in ('registered', 'received'))
       group by so.id, s.name) box
$function$;

create or replace function public.supplier_order_box_v1(p_order_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_order public.supplier_orders%rowtype;
  v_lines jsonb;
  v_paid jsonb;
  v_mail jsonb;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  select so.* into v_order from public.supplier_orders so where so.id = p_order_id and so.tenant_id = v_tenant;
  if not found then
    raise exception 'supplier_order_not_found' using errcode = 'P0002';
  end if;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'id', l.id, 'code', l.supplier_code, 'description', l.description, 'quantity', l.quantity::integer, 'unit', l.unit_net,
           'product', case when p.id is not null then jsonb_strip_nulls(jsonb_build_object(
              'id', p.id, 'name', coalesce(nullif(btrim(p.website_name), ''), p.name), 'sku', p.sku,
              'image', coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')),
              'stock', coalesce(p.stock_quantity, p.inventory_qty, 0), 'cost', p.cost,
              'supply', case when coalesce(p.purchase_treatment, 'inventory') = 'workshop_consumable' then true end)) end,
           'candidates', case when p.id is null then public.supplier_line_candidates_internal(v_tenant, l.description) end))
           order by l.line_no)
    into v_lines
    from public.supplier_order_lines l
    left join public.products chosen on chosen.id = l.product_id and chosen.tenant_id = v_tenant
    left join public.products p on p.id = coalesce(chosen.merged_into_product_id, chosen.id) and p.tenant_id = v_tenant and p.is_active
   where l.order_id = v_order.id and l.tenant_id = v_tenant;

  select jsonb_build_object('on', paid.booked_on, 'amount', paid.amount) into v_paid
    from public.supplier_order_payment_internal(v_order, null) paid;

  -- El número que el proveedor mandó por correo, si es uno solo.
  select jsonb_build_object('number', min(e.details->>'folio'), 'on', min(public.tenant_business_date(v_tenant, e.occurred_at))) into v_mail
    from public.supplier_order_events e
   where e.order_id = v_order.id and e.kind = 'invoiced' and nullif(btrim(e.details->>'folio'), '') is not null
  having count(distinct e.details->>'folio') = 1;

  return jsonb_strip_nulls(jsonb_build_object(
    'id', v_order.id, 'supplier_id', v_order.supplier_id,
    'supplier', (select s.name from public.suppliers s where s.id = v_order.supplier_id and s.tenant_id = v_tenant),
    'ref', v_order.order_ref, 'ordered_at', v_order.ordered_at,
    'arrived_at', (select min(e.occurred_at) from public.supplier_order_events e where e.order_id = v_order.id and e.kind = 'delivered'),
    'net', v_order.net_amount, 'total', v_order.total_amount,
    'ready', v_order.lines_state = 'ok' and v_order.origin <> 'erp' and v_lines is not null,
    'closed', case when v_order.closed_at is not null then true end,
    'purchase_id', public.supplier_order_purchase_internal(v_order),
    -- Donde se le reclama lo que cobró y no venía.
    'chat', public.supplier_order_chat_internal(v_tenant, v_order.supplier_id)->>'conversation_id',
    'paid', v_paid, 'document', v_mail, 'lines', coalesce(v_lines, '[]'::jsonb)))
    || jsonb_build_object('waiting', public.supplier_order_boxes_waiting_internal(v_tenant, v_order.id));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Ingresarla, entera o nada
-- ---------------------------------------------------------------------------

-- El movimiento del banco queda asociado a su pago. Si quien ingresa no lleva la
-- contabilidad, o alguien concilia en ese momento, queda para Conciliación.
create or replace function public.supplier_order_bank_link_internal(p_tenant_id uuid, p_import_id uuid, p_row_id uuid, p_payment_id uuid, p_key text)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_revision bigint;
  v_account uuid;
  v_target jsonb;
  v_amount numeric;
  v_actions jsonb;
begin
  if auth.uid() is null or not public.can_manage_tenant_accounting(p_tenant_id) then
    return false;
  end if;
  select i.revision, i.erp_account_id into v_revision, v_account
    from public.bank_statement_imports i where i.tenant_id = p_tenant_id and i.id = p_import_id;
  select r.amount into v_amount from public.bank_statement_rows r where r.tenant_id = p_tenant_id and r.id = p_row_id;
  v_target := public.bank_reconciliation_target_snapshot(p_tenant_id, v_account, 'purchase_payment', p_payment_id);
  if v_revision is null or v_target is null then
    return false;
  end if;
  -- El comando cubre todos los movimientos abiertos de esa cartola: los demás siguen pendientes.
  select jsonb_agg(case when r.id = p_row_id then jsonb_build_object(
           'row_id', r.id, 'action', 'associate_existing', 'allocations', jsonb_build_array(jsonb_build_object(
             'row_id', r.id, 'target_kind', 'purchase_payment', 'target_id', p_payment_id,
             'bank_amount', v_amount, 'target_amount', v_target->'amount',
             'match_kind', 'direct', 'confidence', 'high',
             'provider', coalesce(v_target->>'provider', 'none'), 'instrument', coalesce(v_target->>'instrument', 'unknown'),
             'rationale', jsonb_build_object('reasons', jsonb_build_array('Pago de la caja que se ingresó')))))
         else jsonb_build_object('row_id', r.id, 'action', 'pending') end order by r.ordinal)
    into v_actions
    from public.bank_statement_rows r
   where r.tenant_id = p_tenant_id and r.import_id = p_import_id
     and not exists (
       select 1 from public.bank_reconciliation_row_decisions d
        where d.tenant_id = p_tenant_id and d.import_id = p_import_id and d.row_id = r.id and d.disposition <> 'pending');
  perform public.apply_bank_reconciliation_actions_v3(p_import_id, v_revision, p_key, v_actions);
  return true;
exception when others then
  return false;
end;
$function$;

create or replace function public.supplier_order_receive_v1(p_order_id uuid, p_lines jsonb, p_document jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_order public.supplier_orders%rowtype;
  v_supplier record;
  v_invoice public.purchase_invoices%rowtype;
  v_purchase uuid;
  v_zone text;
  v_line record;
  v_product uuid;
  v_name text;
  v_sku text;
  v_treatment text;
  v_items jsonb := '[]'::jsonb;
  v_receipt_lines jsonb := '[]'::jsonb;
  v_index integer := 0;
  v_count integer;
  v_ordered_gross numeric := 0;
  v_gross numeric := 0;
  v_as_ordered boolean := true;
  v_total numeric;
  v_net numeric;
  v_number text := nullif(btrim(coalesce(p_document->>'number', '')), '');
  v_internal text;
  v_day date;
  v_paid record;
  v_method uuid;
  v_payment uuid;
  v_linked boolean := false;
  v_receipt jsonb;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) not between 1 and 300
     or length(v_number) > 60 then
    raise exception 'supplier_order_box_invalid' using errcode = '22023';
  end if;
  select so.* into v_order from public.supplier_orders so where so.id = p_order_id and so.tenant_id = v_tenant for update;
  if not found then
    raise exception 'supplier_order_not_found' using errcode = 'P0002';
  end if;

  -- Una caja entra una vez: el segundo envío, o quien la ingresó por otro lado,
  -- recibe la compra que ya existe.
  v_purchase := public.supplier_order_purchase_internal(v_order);
  if v_purchase is not null then
    return jsonb_build_object('already', true, 'invoice', (
        select jsonb_build_object('id', pi.id, 'number', coalesce(nullif(pi.supplier_invoice_number, ''), pi.invoice_number),
                                  'total', pi.total, 'balance', pi.balance)
          from public.purchase_invoices pi where pi.id = v_purchase and pi.tenant_id = v_tenant),
      'waiting', public.supplier_order_boxes_waiting_internal(v_tenant, v_order.id));
  end if;
  if v_order.closed_at is not null then
    raise exception 'supplier_order_closed' using errcode = '55000';
  end if;
  if v_order.lines_state <> 'ok' or v_order.origin = 'erp' then
    raise exception 'supplier_order_without_lines' using errcode = '55000';
  end if;
  -- Todas las líneas, una vez cada una.
  select count(*) into v_count from public.supplier_order_lines l where l.order_id = v_order.id;
  if v_count <> jsonb_array_length(p_lines)
     or v_count <> (select count(distinct l.id) from jsonb_array_elements(p_lines) entry
                      join public.supplier_order_lines l on l.order_id = v_order.id and l.id::text = entry->>'line') then
    raise exception 'supplier_order_lines_changed' using errcode = '55000';
  end if;

  for v_line in
    select l.id, l.supplier_code, l.description, l.quantity::integer as ordered, l.unit_net,
           (entry->>'charged')::integer as charged, (entry->>'arrived')::integer as arrived,
           nullif(entry->>'product', '')::uuid as product_id, coalesce((entry->>'supply')::boolean, false) as supply
      from jsonb_array_elements(p_lines) entry
      join public.supplier_order_lines l on l.order_id = v_order.id and l.id::text = entry->>'line'
     order by l.line_no
  loop
    if v_line.unit_net is null or v_line.charged is null or v_line.arrived is null
       or v_line.charged not between 0 and 99999 or v_line.arrived not between 0 and v_line.charged then
      raise exception 'supplier_order_box_invalid' using errcode = '22023';
    end if;
    v_ordered_gross := v_ordered_gross + v_line.ordered * v_line.unit_net;
    v_as_ordered := v_as_ordered and v_line.charged = v_line.ordered;

    v_product := null;
    v_sku := v_line.supplier_code;
    v_name := v_line.description;
    v_treatment := 'workshop_consumable';
    if v_line.product_id is not null then
      select p.id, p.sku, coalesce(nullif(btrim(p.website_name), ''), p.name), coalesce(p.purchase_treatment, 'inventory')
        into v_product, v_sku, v_name, v_treatment
        from public.products chosen
        join public.products p on p.id = coalesce(chosen.merged_into_product_id, chosen.id) and p.tenant_id = v_tenant
       where chosen.id = v_line.product_id and chosen.tenant_id = v_tenant and p.is_active
         and coalesce(p.product_type, 'product') <> 'service' and not coalesce(p.is_service, false);
      if not found then
        raise exception 'supplier_order_product_missing' using errcode = '22023', detail = v_line.id::text;
      end if;
      -- Lo que se eligió queda para la próxima caja de ese proveedor.
      update public.supplier_order_lines l set product_id = v_product
       where l.id = v_line.id and l.product_id is distinct from v_product;
    elsif v_line.charged > 0 and not v_line.supply then
      raise exception 'supplier_order_product_missing' using errcode = '22023', detail = v_line.id::text;
    end if;
    continue when v_line.charged = 0;

    v_gross := v_gross + v_line.charged * v_line.unit_net;
    v_items := v_items || jsonb_strip_nulls(jsonb_build_object(
      'line_id', v_line.id, 'product_id', v_product, 'product_name', v_name, 'product_sku', v_sku,
      'description', v_line.description, 'purchase_treatment', v_treatment,
      'quantity', v_line.charged, 'unit_cost', v_line.unit_net, 'discount', 0, 'iva_rate', 0.19, 'created_at', now()));
    v_receipt_lines := v_receipt_lines || jsonb_strip_nulls(jsonb_build_object(
      'line_index', v_index, 'accepted_quantity', v_line.arrived,
      'shortage_quantity', nullif(v_line.charged - v_line.arrived, 0),
      'discrepancy_reason', case when v_line.arrived < v_line.charged then 'No venía en la caja' end));
    v_index := v_index + 1;
  end loop;
  if v_index = 0 or v_gross <= 0 then
    raise exception 'supplier_order_box_empty' using errcode = '22023';
  end if;

  -- El total del papel manda. Sin él, el del pedido; y si cambió lo que cobraron,
  -- la misma proporción con que el proveedor descontó sus líneas.
  v_total := public.clp_round(nullif(p_document->>'total', '')::numeric);
  if coalesce(v_total, 0) <= 0 then
    v_total := case when v_as_ordered and v_order.total_amount > 0 then public.clp_round(v_order.total_amount)
                    else public.clp_round(public.clp_round(v_gross * case when v_order.net_amount > 0 and v_ordered_gross > 0
                                                                          then v_order.net_amount / v_ordered_gross else 1 end) * 1.19) end;
  end if;
  v_net := public.clp_round(v_total / 1.19);

  select coalesce((select nullif(btrim(t.timezone), '') from public.tenants t where t.id = v_tenant), 'America/Santiago') into v_zone;
  v_day := coalesce(nullif(p_document->>'on', '')::date, public.tenant_business_date(v_tenant, now()));
  select s.name, s.rut into v_supplier from public.suppliers s where s.id = v_order.supplier_id and s.tenant_id = v_tenant;

  -- Los asientos de una compra se buscan por su número: si otro proveedor ya usó
  -- ese, éste lleva las letras del suyo y el del papel queda en su campo.
  if v_number is not null and exists (
       select 1 from public.purchase_invoices pi
        where pi.tenant_id = v_tenant and pi.supplier_id = v_order.supplier_id
          and lower(btrim(pi.invoice_number)) = lower(v_number) and pi.status <> 'cancelled') then
    raise exception 'supplier_order_number_used' using errcode = '23505';
  end if;
  v_internal := coalesce(v_number, public.get_next_document_number(v_tenant, 'purchase_invoice'));
  if exists (select 1 from public.purchase_invoices pi where pi.tenant_id = v_tenant and lower(btrim(pi.invoice_number)) = lower(v_internal))
     or exists (select 1 from public.journal_entries j
                 where j.tenant_id = v_tenant and j.source_module = 'purchase_invoices' and j.source_reference = v_internal) then
    v_internal := v_internal || '-' || upper(left(regexp_replace(public.mail_fold_internal(v_supplier.name), '[^a-z0-9]', '', 'g'), 4));
  end if;

  insert into public.purchase_invoices (
    tenant_id, invoice_number, source_document_kind, supplier_id, supplier_name, supplier_rut, date, due_date, status,
    items, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment,
    discount_type, discount_value, discount_amount, is_discount_before_tax, prepayment_model,
    supplier_invoice_number, supplier_invoice_date, reference)
  values (
    v_tenant, v_internal, 'tax_invoice', v_order.supplier_id, v_supplier.name, v_supplier.rut,
    v_day::timestamp at time zone v_zone, (v_day + 30)::timestamp at time zone v_zone, 'draft',
    v_items, v_net, v_net, v_total - v_net, v_total - v_net, v_total, v_total, 'tax_included',
    'amount', greatest(public.clp_round(v_gross) - v_net, 0), greatest(public.clp_round(v_gross) - v_net, 0), true, true,
    v_number, case when v_number is not null then v_day::timestamp at time zone v_zone end, v_order.order_ref)
  returning * into v_invoice;
  update public.purchase_invoices pi set status = 'confirmed', sent_date = now(), confirmed_date = now() where pi.id = v_invoice.id;
  if not exists (select 1 from public.journal_entries j
                  where j.tenant_id = v_tenant and j.source_module = 'purchase_invoices' and j.source_reference = v_internal and j.status = 'posted') then
    raise exception 'supplier_order_journal_missing' using errcode = '55000';
  end if;

  -- Las llaves son de esta compra y no del pedido: si se anula, la caja se puede
  -- ingresar de nuevo.
  -- El pago que ya salió del banco, con su fecha. Quien no puede anotar pagos
  -- ingresa la caja igual, y la compra queda por pagar.
  select * into v_paid from public.supplier_order_payment_internal(v_order, v_total);
  if v_paid.row_id is not null then
    select m.id into v_method from public.payment_methods m
      join public.bank_statement_imports i on i.id = v_paid.import_id and i.tenant_id = v_tenant and i.erp_account_id = m.account_id
     where m.tenant_id = v_tenant and m.is_active and m.code = 'transfer'
     order by m.sort_order, m.id limit 1;
    if v_method is not null then
      begin
        insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference, idempotency_key)
        values (v_tenant, v_invoice.id, v_method, least(v_paid.amount, v_total), (v_paid.booked_on + time '12:00') at time zone v_zone,
                coalesce(v_number, v_internal), 'supplier-order:' || v_invoice.id)
        returning id into v_payment;
      exception when insufficient_privilege then
        v_payment := null;
      end;
      if v_payment is not null and abs(v_paid.amount - v_total) <= 1 then
        v_linked := public.supplier_order_bank_link_internal(v_tenant, v_paid.import_id, v_paid.row_id, v_payment, 'supplier-order:' || v_invoice.id);
      end if;
    end if;
  end if;

  v_receipt := public.create_purchase_goods_receipt(v_invoice.id, v_receipt_lines, now(), v_order.order_ref, null, null,
                                                    'supplier-order:' || v_invoice.id);

  insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
  values (v_tenant, v_order.supplier_id, v_order.id, 'registered', now(), 'purchase_invoice', v_invoice.id::text,
          jsonb_build_object('folio', v_internal, 'total', v_total)),
         (v_tenant, v_order.supplier_id, v_order.id, 'received', now(), 'purchase_receipt', v_receipt->>'receipt_id',
          jsonb_build_object('receipt', v_receipt->>'receipt_number', 'received_at', now()))
  on conflict (tenant_id, source_type, source_id, kind) do nothing;
  update public.supplier_orders so set updated_at = clock_timestamp() where so.id = v_order.id;

  return (
    select jsonb_build_object(
      'invoice', (select jsonb_build_object('id', pi.id, 'number', coalesce(v_number, pi.invoice_number), 'total', pi.total, 'balance', pi.balance)
                    from public.purchase_invoices pi where pi.id = v_invoice.id),
      'paid_on', case when v_payment is not null then v_paid.booked_on end,
      'bank_linked', v_linked,
      'units', coalesce(sum(line.accepted_quantity), 0),
      'missing', coalesce(sum(line.shortage_quantity), 0),
      'supplies', count(*) filter (where line.purchase_treatment = 'workshop_consumable'),
      'products', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'id', p.id, 'name', coalesce(nullif(btrim(p.website_name), ''), p.name),
          'image', coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')),
          'before', coalesce(p.stock_quantity, 0) - line.accepted_quantity, 'after', coalesce(p.stock_quantity, 0)))
          order by line.accepted_quantity desc, p.name, p.id)
        filter (where p.id is not null and line.purchase_treatment = 'inventory' and line.accepted_quantity > 0 and not coalesce(p.is_set, false)), '[]'::jsonb),
      'waiting', public.supplier_order_boxes_waiting_internal(v_tenant, v_order.id))
      from public.purchase_receipt_lines line
      left join public.products p on p.id = line.product_id and p.tenant_id = v_tenant
     where line.receipt_id = (v_receipt->>'receipt_id')::uuid and line.tenant_id = v_tenant);
end;
$function$;

comment on function public.supplier_order_receive_v1(uuid, jsonb, jsonb) is
  'Ingresa la caja de un pedido a proveedor entera o nada: compra con su asiento, pago con la fecha del banco, recepción que sube el stock y el producto elegido para cada código (20261218020000).';

-- ---------------------------------------------------------------------------
-- 4. Permisos
-- ---------------------------------------------------------------------------

revoke all on function public.bank_counterparty_internal(text) from public, anon, authenticated;
revoke all on function public.supplier_order_payment_internal(public.supplier_orders, numeric) from public, anon, authenticated;
revoke all on function public.supplier_line_candidates_internal(uuid, text) from public, anon, authenticated;
revoke all on function public.supplier_order_purchase_internal(public.supplier_orders) from public, anon, authenticated;
revoke all on function public.supplier_order_boxes_waiting_internal(uuid, uuid) from public, anon, authenticated;
revoke all on function public.supplier_order_bank_link_internal(uuid, uuid, uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.supplier_order_box_v1(uuid) from public, anon;
revoke all on function public.supplier_order_receive_v1(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.supplier_order_box_v1(uuid) to authenticated, service_role;
grant execute on function public.supplier_order_receive_v1(uuid, jsonb, jsonb) to authenticated, service_role;

commit;
