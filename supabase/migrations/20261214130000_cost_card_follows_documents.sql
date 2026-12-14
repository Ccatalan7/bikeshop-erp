-- La tarjeta de costo y la cuenta Inventarios salen del mismo documento
-- (2026-12-14).
--
-- Dos días después de poner en marcha el costo promedio (20261212000000) se
-- comparó, documento por documento, lo que la tarjeta dice que entró o salió
-- con lo que el libro puso en 1105. Aparecieron cuatro diferencias, todas de
-- dos lecturas distintas del mismo papel:
--
--   1. Compras con descuento global. El asiento reparte el descuento del
--      documento entre sus líneas; la tarjeta tomaba la línea sin él. En 29
--      compras el costo quedó entre 1 % y 17 % más alto que lo pagado.
--   2. Ventas. El asiento usaba el costo que la línea guardó al agregarse al
--      trabajo (semanas antes, o de un insumo del taller que nunca estuvo en
--      la bodega); la tarjeta, el promedio con que salió.
--   3. Juegos. La pieza de un juego comprado entero entraba al costo del juego
--      completo. Nunca había pasado: se arregla antes de la primera vez.
--   4. Ventas sin stock. La unidad sale a un costo supuesto y la compra que
--      llega después trae el de verdad: la bodega cambia de valor y el libro
--      no se entera. Hasta diez al mes.
--
-- Y una quinta que destapó la prueba, por el camino real de una recepción: la
-- tarjeta se rehacía con el movimiento, antes de que la línea recibida quedara
-- enlazada a él, así que la compra entraba al promedio de antes y no a su
-- costo. No alcanzó a pasar: no hubo recepciones desde el 12 de diciembre.
--
-- Desde aquí el costo de una venta lo pone la tarjeta, la compra entra a lo
-- que dice el documento con su descuento, y cada madrugada
-- `settle_inventory_cost_v1` compara cada documento y lleva al costo de ventas
-- lo que cambió. Lo que no puede explicar no lo tapa: queda en
-- `inventory_account_gaps_v1` y lo muestra `just db-accounting`.
--
-- Volver atrás: las definiciones anteriores de las cuatro funciones
-- (20261212200000 y 20261207190000), rehacer las tarjetas, y el reverso de los
-- asientos `inventory_regularization` e `inventory_cost_settlement` de esta
-- fecha.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '300s';

-- ---------------------------------------------------------------------------
-- 1. Lo que de verdad costó una línea de compra.

-- Cuánto del precio de sus líneas cobra el documento: 1 sin descuento global,
-- 0,95 con 5 %. Es la misma proporción con que el asiento de la compra lleva
-- las líneas a 1105.
create or replace function private.purchase_invoice_cost_factor_v1(
  p_tenant_id uuid,
  p_invoice_id uuid
)
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((
    select invoice.subtotal / lines.net
      from public.purchase_invoices invoice
      cross join lateral (
        select sum(line.net_amount) as net
          from public.purchase_invoice_lines line
         where line.tenant_id = p_tenant_id
           and line.purchase_invoice_id = p_invoice_id
           and line.line_kind = 'item'
           and line.net_amount > 0
      ) lines
     where invoice.tenant_id = p_tenant_id
       and invoice.id = p_invoice_id
       and invoice.subtotal > 0
       and lines.net > 0
  ), 1)
$$;

comment on function private.purchase_invoice_cost_factor_v1(uuid, uuid) is
  'Proporción del precio de las líneas que cobra la factura de compra (descuento global del documento). La usa la tarjeta de costo; el asiento de la compra reparte igual.';

-- Costo de una pieza cuando el documento trae el juego entero, o null si la
-- pieza no es de ese juego. Una ficha unida a un juego se lee como el juego.
create or replace function private.product_set_piece_cost_v1(
  p_tenant_id uuid,
  p_line_product_id uuid,
  p_piece_product_id uuid,
  p_set_cost numeric
)
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with header as (
    select coalesce(product.merged_into_product_id, product.id) as id
      from public.products product
     where product.tenant_id = p_tenant_id
       and product.id = p_line_product_id
  )
  select (piece.value->>'unit_cost')::numeric
    from header
    cross join lateral jsonb_array_elements(
      private.product_set_cost_split_v1(p_set_cost, (
        select jsonb_agg(jsonb_build_object(
                 'id', component.component_product_id,
                 'quantity_in_set', component.quantity_in_set,
                 'cost_ratio', component.cost_ratio
               ) order by component.component_position, component.component_product_id)
          from public.product_set_components component
         where component.tenant_id = p_tenant_id
           and component.set_product_id = header.id
      ))
    ) piece
   where (piece.value->>'id')::uuid = p_piece_product_id
   limit 1
$$;

-- Lo que costó la unidad de un movimiento de compra según su documento: la
-- línea, menos su parte del descuento global, y a la parte de la pieza si la
-- línea es un juego. Null si el documento no lo dice.
create or replace function private.purchase_movement_unit_cost_v1(
  p_tenant_id uuid,
  p_movement_id uuid,
  p_movement_type text,
  p_product_id uuid,
  p_document_id uuid
)
returns numeric
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_invoice_id uuid;
  v_line_product_id uuid;
  v_cost numeric;
begin
  if p_movement_type in ('purchase_receipt', 'purchase_receipt_component') then
    select receipt_line.purchase_invoice_id,
           receipt_line.product_id,
           coalesce(
             invoice_line.net_amount / nullif(invoice_line.quantity, 0),
             receipt_line.unit_cost
           )
      into v_invoice_id, v_line_product_id, v_cost
      from public.purchase_receipt_line_movements line_movement
      join public.purchase_receipt_lines receipt_line
        on receipt_line.tenant_id = line_movement.tenant_id
       and receipt_line.id = line_movement.receipt_line_id
      left join public.purchase_invoice_lines invoice_line
        on invoice_line.tenant_id = receipt_line.tenant_id
       and invoice_line.purchase_invoice_id = receipt_line.purchase_invoice_id
       and invoice_line.source_line_index = receipt_line.source_line_index
       and invoice_line.product_id = receipt_line.product_id
       and invoice_line.quantity > 0
     where line_movement.tenant_id = p_tenant_id
       and line_movement.stock_movement_id = p_movement_id
     limit 1;
  elsif p_movement_type in (
    'purchase_invoice', 'purchase_invoice_reversal',
    'purchase_invoice_set_component_repair'
  ) then
    v_invoice_id := p_document_id;
    v_line_product_id := p_product_id;
    select sum(line.net_amount) / nullif(sum(line.quantity), 0)
      into v_cost
      from public.purchase_invoice_lines line
     where line.tenant_id = p_tenant_id
       and line.purchase_invoice_id = v_invoice_id
       and line.product_id = p_product_id
       and line.quantity > 0;
    if v_cost is null then
      select line.product_id, sum(line.net_amount) / nullif(sum(line.quantity), 0)
        into v_line_product_id, v_cost
        from public.purchase_invoice_lines line
       where line.tenant_id = p_tenant_id
         and line.purchase_invoice_id = v_invoice_id
         and line.quantity > 0
         and private.product_set_piece_cost_v1(
               p_tenant_id, line.product_id, p_product_id, 1
             ) is not null
       group by line.product_id
       limit 1;
    end if;
  end if;
  if v_cost is null then
    return null;
  end if;

  v_cost := v_cost * private.purchase_invoice_cost_factor_v1(p_tenant_id, v_invoice_id);
  if v_line_product_id is distinct from p_product_id then
    v_cost := coalesce(
      private.product_set_piece_cost_v1(p_tenant_id, v_line_product_id, p_product_id, v_cost),
      v_cost
    );
  end if;
  return v_cost;
end;
$$;

-- La tarjeta: el costo de una compra lo dice su documento (arriba) y la
-- reversión de una venta de juego devuelve cada pieza al costo con que salió.
-- Lo demás es igual a 20261212200000.
create or replace function private.product_cost_replay_v1(p_tenant_id uuid, p_member_ids uuid[])
 RETURNS TABLE(movement_id uuid, product_id uuid, seq integer, occurred_at timestamp with time zone, movement_type text, direction text, quantity numeric, unit_cost numeric, cost_source text, average_cost_after numeric, stock_after numeric, value_after numeric, document_type text, document_id uuid)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
declare
  v_mov record;
  v_stock numeric;
  v_avg numeric;
  v_seq integer;
  v_qty numeric;
  v_dir text;
  v_cost numeric;
  v_source text;
  v_remaining_value numeric;
  v_out_costs jsonb;
  v_in_costs jsonb;
begin
  if p_tenant_id is null or p_member_ids is null or cardinality(p_member_ids) = 0 then
    return;
  end if;

  v_stock := 0;
  v_avg := null;
  v_seq := 0;
  v_out_costs := '{}'::jsonb;
  v_in_costs := '{}'::jsonb;

  for v_mov in
    with moves as (
      select m.id, m.product_id, m.type, m.movement_type, m.quantity,
             m.date, m.created_at, m.reversal_of_id,
             coalesce(
               m.source_document_id,
               substring(m.reference from '^[a-z_]+:([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})')::uuid
             ) as doc_id,
             coalesce(
               m.source_document_type,
               nullif(substring(m.reference from '^([a-z_]+):[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'), '')
             ) as doc_type
        from public.stock_movements m
       where m.tenant_id = p_tenant_id
         and m.product_id = any(p_member_ids)
         and coalesce(m.movement_type, '') <> 'product_merge_transfer'
    )
    select moves.*,
           private.purchase_movement_unit_cost_v1(
             p_tenant_id, moves.id, moves.movement_type, moves.product_id, moves.doc_id
           ) as purchase_cost,
           conversion_cost.unit_cost as conversion_line_cost
      from moves
      left join lateral (
        select conversion_line.unit_cost
          from public.product_set_conversion_lines conversion_line
         where moves.movement_type = 'product_set_conversion'
           and conversion_line.tenant_id = p_tenant_id
           and conversion_line.conversion_id = moves.doc_id
           and conversion_line.piece_product_id = moves.product_id
      ) conversion_cost on true
     order by moves.date, moves.created_at, moves.id
  loop
    v_qty := abs(coalesce(v_mov.quantity, 0));
    continue when v_qty = 0;

    v_dir := case
      when v_mov.type in ('IN', 'TRANSFER_IN') then 'in'
      when v_mov.type in ('OUT', 'TRANSFER_OUT') then 'out'
      when v_mov.quantity > 0 then 'in'
      else 'out'
    end;
    v_cost := null;
    v_source := null;

    if v_dir = 'in' then
      if v_mov.movement_type in (
           'purchase_invoice', 'purchase_invoice_set_component_repair',
           'purchase_receipt', 'purchase_receipt_component'
         )
         and v_mov.purchase_cost is not null then
        v_cost := v_mov.purchase_cost;
        v_source := 'purchase';
      elsif v_mov.movement_type = 'product_set_conversion'
         and v_mov.conversion_line_cost is not null then
        v_cost := v_mov.conversion_line_cost;
        v_source := 'conversion';
      elsif v_mov.movement_type = 'sales_invoice_reversal'
         and v_mov.doc_id is not null
         and v_out_costs ? (v_mov.doc_id::text || ':' || v_mov.product_id::text) then
        v_cost := (v_out_costs ->> (v_mov.doc_id::text || ':' || v_mov.product_id::text))::numeric;
        v_source := 'reversal';
      end if;

      if v_cost is null then
        if v_avg is not null then
          v_cost := v_avg;
          v_source := 'average';
        else
          v_cost := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
          v_source := 'opening';
        end if;
      end if;

      if v_avg is null or v_stock <= 0 then
        v_avg := v_cost;
      else
        v_avg := (v_stock * v_avg + v_qty * v_cost) / (v_stock + v_qty);
      end if;
      v_stock := v_stock + v_qty;
      v_in_costs := v_in_costs || jsonb_build_object(v_mov.id::text, v_cost);
    else
      if v_avg is null then
        v_avg := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
        v_cost := v_avg;
        v_source := 'opening';
      else
        if v_mov.movement_type = 'purchase_invoice_reversal'
           and v_mov.purchase_cost is not null then
          v_cost := v_mov.purchase_cost;
        elsif v_mov.movement_type = 'purchase_receipt_reversal'
           and v_mov.reversal_of_id is not null
           and v_in_costs ? v_mov.reversal_of_id::text then
          v_cost := (v_in_costs ->> v_mov.reversal_of_id::text)::numeric;
        end if;

        if v_cost is not null then
          v_remaining_value := v_stock * v_avg - v_qty * v_cost;
          if v_stock - v_qty > 0 and v_remaining_value >= 0 then
            v_avg := v_remaining_value / (v_stock - v_qty);
            v_source := 'reversal';
          elsif v_stock - v_qty <= 0 then
            v_source := 'reversal';
          else
            v_cost := null;
          end if;
        end if;

        if v_cost is null then
          v_cost := v_avg;
          v_source := 'average';
        end if;
      end if;

      v_stock := v_stock - v_qty;
      if v_mov.movement_type in (
           'sale', 'sales_invoice', 'sales_invoice_component',
           'sales_invoice_legacy_repair'
         )
         and v_mov.doc_id is not null then
        v_out_costs := v_out_costs || jsonb_build_object(
          v_mov.doc_id::text || ':' || v_mov.product_id::text, v_cost
        );
      end if;
    end if;

    v_seq := v_seq + 1;
    movement_id := v_mov.id;
    product_id := v_mov.product_id;
    seq := v_seq;
    occurred_at := coalesce(v_mov.date, v_mov.created_at);
    movement_type := v_mov.movement_type;
    direction := v_dir;
    quantity := v_qty;
    unit_cost := v_cost;
    cost_source := v_source;
    average_cost_after := v_avg;
    stock_after := v_stock;
    value_after := v_stock * v_avg;
    document_type := v_mov.doc_type;
    document_id := v_mov.doc_id;
    return next;
  end loop;

  return;
end;
$function$;

-- La tarjeta también sigue a la compra, no sólo al movimiento: la recepción se
-- enlaza a su línea después de mover el stock, y una factura se puede corregir
-- con la mercadería ya adentro. Rehace sólo las fichas cuyo costo cambió.
create or replace function private.product_cost_ledger_follow_purchases_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_group record;
begin
  for v_group in
    with touched as (
      select distinct changed.tenant_id, changed.purchase_invoice_id
        from purchase_changed_rows changed
    ), bought as materialized (
      select ledger.tenant_id, ledger.movement_id, ledger.movement_type,
             ledger.product_id, ledger.document_id, ledger.unit_cost
        from touched
        join public.product_cost_ledger ledger
          on ledger.tenant_id = touched.tenant_id
         and ledger.movement_type in (
               'purchase_invoice', 'purchase_invoice_reversal',
               'purchase_invoice_set_component_repair',
               'purchase_receipt', 'purchase_receipt_component'
             )
        left join public.purchase_receipts receipt
          on ledger.movement_type in ('purchase_receipt', 'purchase_receipt_component')
         and receipt.tenant_id = ledger.tenant_id
         and receipt.id = ledger.document_id
       where coalesce(receipt.purchase_invoice_id, ledger.document_id)
             = touched.purchase_invoice_id
    ), priced as (
      select bought.tenant_id, bought.product_id, bought.unit_cost,
             private.purchase_movement_unit_cost_v1(
               bought.tenant_id, bought.movement_id, bought.movement_type,
               bought.product_id, bought.document_id
             ) as document_cost
        from bought
    )
    select priced.tenant_id, array_agg(distinct priced.product_id) as product_ids
      from priced
     where priced.document_cost is not null
       and priced.unit_cost is distinct from round(priced.document_cost, 4)
     group by priced.tenant_id
  loop
    begin
      perform private.product_cost_ledger_rebuild_v1(v_group.tenant_id, v_group.product_ids, true);
    exception when others then
      insert into public.product_cost_ledger_failures (
        tenant_id, product_ids, error_code, error_message
      ) values (
        v_group.tenant_id, v_group.product_ids, sqlstate, left(sqlerrm, 500)
      );
    end;
  end loop;
  return null;
end;
$$;

-- Lo mismo para la línea recibida que se enlaza a su movimiento.
create or replace function private.product_cost_ledger_follow_receipts_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_group record;
begin
  for v_group in
    select linked.tenant_id, array_agg(distinct linked.product_id) as product_ids
      from receipt_linked_rows linked
     where linked.product_id is not null
     group by linked.tenant_id
  loop
    begin
      perform private.product_cost_ledger_rebuild_v1(v_group.tenant_id, v_group.product_ids, true);
    exception when others then
      insert into public.product_cost_ledger_failures (
        tenant_id, product_ids, error_code, error_message
      ) values (
        v_group.tenant_id, v_group.product_ids, sqlstate, left(sqlerrm, 500)
      );
    end;
  end loop;
  return null;
end;
$$;

create index if not exists product_cost_ledger_document_idx
  on public.product_cost_ledger (tenant_id, document_id);

drop trigger if exists zz_product_cost_ledger_receipt on public.purchase_receipt_line_movements;
create trigger zz_product_cost_ledger_receipt
  after insert on public.purchase_receipt_line_movements
  referencing new table as receipt_linked_rows
  for each statement
  execute function private.product_cost_ledger_follow_receipts_v1();

drop trigger if exists zz_product_cost_ledger_purchase_insert on public.purchase_invoice_lines;
create trigger zz_product_cost_ledger_purchase_insert
  after insert on public.purchase_invoice_lines
  referencing new table as purchase_changed_rows
  for each statement
  execute function private.product_cost_ledger_follow_purchases_v1();

drop trigger if exists zz_product_cost_ledger_purchase_update on public.purchase_invoice_lines;
create trigger zz_product_cost_ledger_purchase_update
  after update on public.purchase_invoice_lines
  referencing new table as purchase_changed_rows
  for each statement
  execute function private.product_cost_ledger_follow_purchases_v1();

-- ---------------------------------------------------------------------------
-- 2. El costo de una venta es lo que salió de la bodega.

-- Lo que esta venta sacó de la bodega según la tarjeta de costo, neto de lo
-- que volvió. Un movimiento sin tarjeta (una ficha que dejó de llevar stock)
-- vale el costo de su ficha.
create or replace function private.sales_invoice_stock_cost_v1(
  p_tenant_id uuid,
  p_invoice_id uuid
)
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(round(sum(
           case coalesce(
                  card.direction,
                  case
                    when movement.type in ('OUT', 'TRANSFER_OUT') then 'out'
                    when movement.type in ('IN', 'TRANSFER_IN') then 'in'
                    when movement.quantity < 0 then 'out'
                    else 'in'
                  end
                )
             when 'out' then 1
             else -1
           end
           * abs(movement.quantity)
           * coalesce(card.unit_cost, product.cost, 0)
         ), 2), 0)
    from public.stock_movements movement
    join public.products product
      on product.id = movement.product_id
     and product.tenant_id = movement.tenant_id
    left join public.product_cost_ledger card
      on card.movement_id = movement.id
     and card.tenant_id = movement.tenant_id
   where movement.tenant_id = p_tenant_id
     and movement.reference = 'sales_invoice:' || p_invoice_id::text
     and movement.movement_type in (
       'sale', 'sales_invoice', 'sales_invoice_component',
       'sales_invoice_legacy_repair', 'sales_invoice_reversal'
     )
$$;

comment on function private.sales_invoice_stock_cost_v1(uuid, uuid) is
  'Costo de lo que una factura de venta sacó de la bodega, según la tarjeta de costo promedio. Es el costo de su asiento.';

create or replace function public.create_sales_invoice_journal_entry(p_invoice sales_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_exists boolean;
  v_entry_id uuid := gen_random_uuid();
  v_receivable_account_code text := '1130';
  v_receivable_account_name text := 'Cuentas por Cobrar Comerciales';
  v_receivable_account_id uuid;
  v_revenue_account_code text := '4100';
  v_revenue_account_name text := 'Ingresos Operacionales';
  v_revenue_account_id uuid;
  v_iva_account_code text := '2150';
  v_iva_account_name text := 'IVA Débito Fiscal';
  v_iva_account_id uuid;
  v_inventory_account_code text := '1105';
  v_inventory_account_name text := 'Inventarios';
  v_inventory_account_id uuid;
  v_cogs_account_code text := '5100';
  v_cogs_account_name text := 'Costo de Ventas';
  v_cogs_account_id uuid;
  v_invoice_number text;
  v_customer_name text;
  v_description text;
  v_subtotal numeric(12,2);
  v_iva numeric(12,2);
  v_total numeric(12,2);
  v_total_cost numeric(12,2);
  v_tenant_id uuid;
begin
  if p_invoice.id is null then
    return;
  end if;

  if coalesce(p_invoice.status, 'draft') in ('draft', 'cancelled') then
    return;
  end if;

  v_tenant_id := p_invoice.tenant_id;

  if v_tenant_id is null then
    raise warning 'create_sales_invoice_journal_entry: No tenant_id on invoice %, skipping', p_invoice.id;
    return;
  end if;

  select exists (
           select 1
             from public.journal_entries
            where source_module = 'sales_invoices'
              and source_reference = p_invoice.invoice_number
              and tenant_id = v_tenant_id
       )
    into v_exists;

  if v_exists then
    raise notice 'create_sales_invoice_journal_entry: Entry already exists for invoice %, skipping', p_invoice.invoice_number;
    return;
  end if;

  raise notice 'create_sales_invoice_journal_entry: Creating entry for invoice % (status: %)', p_invoice.invoice_number, p_invoice.status;

  v_subtotal := coalesce(nullif(p_invoice.net_amount, 0), p_invoice.subtotal, 0);
  v_iva := coalesce(nullif(p_invoice.iva_amount, 0), 0);

  if p_invoice.tax_treatment = 'tax_included' and (v_iva = 0 or v_subtotal = p_invoice.total) then
    v_subtotal := round(p_invoice.total / 1.19, 2);
    v_iva := p_invoice.total - v_subtotal;
  end if;

  v_total := coalesce(p_invoice.total, v_subtotal + v_iva);

  if v_total = 0 then
    return;
  end if;

  v_receivable_account_id := public.ensure_account(
    v_tenant_id,
    v_receivable_account_code,
    v_receivable_account_name,
    'asset',
    'currentAsset',
    'Cuentas por cobrar a clientes',
    null
  );

  v_revenue_account_id := public.ensure_account(
    v_tenant_id,
    v_revenue_account_code,
    v_revenue_account_name,
    'income',
    'operatingIncome',
    'Ingresos operacionales por ventas',
    null
  );

  v_iva_account_id := public.ensure_account(
    v_tenant_id,
    v_iva_account_code,
    v_iva_account_name,
    'liability',
    'currentLiability',
    'IVA generado en ventas',
    null
  );

  -- El costo de la venta es lo que salió de la bodega según la tarjeta de
  -- costo: ni el costo que la línea guardó al agregarse al trabajo, ni el de
  -- un insumo del taller que nunca estuvo en la bodega.
  v_total_cost := private.sales_invoice_stock_cost_v1(v_tenant_id, p_invoice.id);

  if v_total_cost > 0 then
    v_inventory_account_id := public.ensure_account(
      v_tenant_id,
      v_inventory_account_code,
      v_inventory_account_name,
      'asset',
      'currentAsset',
      'Inventario disponible para la venta',
      null
    );

    v_cogs_account_id := public.ensure_account(
      v_tenant_id,
      v_cogs_account_code,
      v_cogs_account_name,
      'expense',
      'costOfGoodsSold',
      'Costo de ventas',
      null
    );
  end if;

  v_invoice_number := coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text);
  v_customer_name := coalesce(nullif(p_invoice.customer_name, ''), 'Cliente');
  v_description := format('Factura %s - %s', v_invoice_number, v_customer_name);

  insert into public.journal_entries (
    id,
    tenant_id,
    entry_number,
    entry_date,
    description,
    type,
    source_module,
    source_reference,
    status,
    total_debit,
    total_credit,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    v_tenant_id,
    public.get_next_document_number(v_tenant_id, 'journal_entry'),
    coalesce(p_invoice.date, now()),
    v_description,
    'sales',
    'sales_invoices',
    p_invoice.invoice_number,
    'posted',
    v_total,
    v_total,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_receivable_account_id,
    v_receivable_account_code,
    v_receivable_account_name,
    v_description,
    v_total,
    0,
    now(),
    now()
  );

  if v_total - v_iva <> 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_revenue_account_id,
      v_revenue_account_code,
      v_revenue_account_name,
      format('Ingreso por venta %s', v_invoice_number),
      0,
      v_total - v_iva,
      now(),
      now()
    );
  end if;

  if v_iva <> 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_iva_account_id,
      v_iva_account_code,
      v_iva_account_name,
      format('IVA débito factura %s', v_invoice_number),
      0,
      v_iva,
      now(),
      now()
    );
  end if;

  if v_total_cost > 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_cogs_account_id,
      v_cogs_account_code,
      v_cogs_account_name,
      format('Costo de ventas %s', v_invoice_number),
      v_total_cost,
      0,
      now(),
      now()
    ), (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_inventory_account_id,
      v_inventory_account_code,
      v_inventory_account_name,
      format('Salida inventario factura %s', v_invoice_number),
      0,
      v_total_cost,
      now(),
      now()
    );
  end if;
end;
$function$;

create or replace function public.create_service_warranty_cost_journal(p_invoice sales_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_total_cost numeric(14,2);
  v_entry_id uuid := gen_random_uuid();
  v_expense_account_id uuid;
  v_inventory_account_id uuid;
  v_operation_id uuid;
  v_operation_text text;
  v_description text;
begin
  if p_invoice.id is null
     or lower(coalesce(p_invoice.status, 'draft')) in (
       'draft','borrador','sent','enviado','enviada','issued','emitido','emitida',
       'cancelled','cancelado','cancelada','anulado','anulada'
     ) then
    return;
  end if;

  select * into v_job
  from public.mechanic_jobs
  where tenant_id = p_invoice.tenant_id
    and invoice_id = p_invoice.id
    and job_type = 'warranty'
    and warranty_outcome = 'covered';
  if not found then return; end if;

  if exists (
    select 1 from public.journal_entries entry
    where entry.tenant_id = p_invoice.tenant_id
      and entry.source_module = 'sales_invoices'
      and entry.source_reference = p_invoice.invoice_number
  ) then
    return;
  end if;

  -- Lo que salió de la bodega según la tarjeta de costo, como en la venta.
  v_total_cost := private.sales_invoice_stock_cost_v1(p_invoice.tenant_id, p_invoice.id);
  if v_total_cost <= 0 then return; end if;

  v_expense_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '5115',
    'Garantías de Servicio Técnico',
    'expense',
    'operatingExpense',
    'Costo de repuestos asumido por garantías de servicio técnico',
    null
  );
  v_inventory_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '1105',
    'Inventarios',
    'asset',
    'currentAsset',
    'Inventario disponible para la venta',
    null
  );

  v_operation_text := nullif(
    current_setting('app.inventory_operation_id', true),
    ''
  );
  if v_operation_text ~* '^[0-9a-f-]{36}$' then
    v_operation_id := v_operation_text::uuid;
  end if;

  v_description := format(
    'Garantía cubierta %s - trabajo %s',
    p_invoice.invoice_number,
    v_job.job_number
  );

  insert into public.journal_entries (
    id,
    tenant_id,
    entry_number,
    entry_date,
    description,
    type,
    source_module,
    source_reference,
    status,
    total_debit,
    total_credit,
    operation_id,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    p_invoice.tenant_id,
    public.get_next_document_number(p_invoice.tenant_id, 'journal_entry'),
    coalesce(p_invoice.date, clock_timestamp()),
    v_description,
    'warranty',
    'sales_invoices',
    p_invoice.invoice_number,
    'posted',
    v_total_cost,
    v_total_cost,
    v_operation_id,
    clock_timestamp(),
    clock_timestamp()
  );

  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount, created_at, updated_at
  ) values (
    p_invoice.tenant_id, v_entry_id, v_expense_account_id, '5115',
    'Garantías de Servicio Técnico', v_description, v_total_cost, 0,
    clock_timestamp(), clock_timestamp()
  ), (
    p_invoice.tenant_id, v_entry_id, v_inventory_account_id, '1105',
    'Inventarios', v_description, 0, v_total_cost,
    clock_timestamp(), clock_timestamp()
  );
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. La cuenta y la bodega, documento por documento.

create table if not exists public.inventory_cost_settlements (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  document_type text not null,
  document_id uuid not null,
  settled_value numeric(16, 4) not null,
  journal_entry_id uuid,
  settled_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, document_type, document_id)
);

comment on table public.inventory_cost_settlements is
  'Cuánto de la diferencia entre la tarjeta de costo y la cuenta 1105 ya está resuelto para cada documento. Lo escribe private.settle_inventory_cost_v1.';

alter table public.inventory_cost_settlements enable row level security;
revoke all on public.inventory_cost_settlements from public, anon, authenticated;

-- Una fila por documento que tocó la bodega o la cuenta:
--   card_value     lo que entró (+) o salió (−) según la tarjeta de costo
--   book_value     lo que sus asientos pusieron en 1105
--   settled_value  lo ya resuelto por una regularización anterior
--   gap            lo que falta en la cuenta (+) o sobra (−)
--   settles_alone  es sólo una diferencia de costo: el cierre de la madrugada
--                  la lleva al costo de ventas
-- `cost_change` es el cambio de valor de la bodega que no es de un documento:
-- unidades vendidas sin stock que la compra siguiente trajo a otro costo.
-- La suma de gap es la bodega menos la cuenta.
create or replace function private.inventory_account_gaps_v1(p_tenant_id uuid)
returns table (
  document_type text,
  document_id uuid,
  card_value numeric,
  book_value numeric,
  settled_value numeric,
  gap numeric,
  settles_alone boolean
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with card_rows as (
    select ledger.movement_id,
           case
             when receipt.id is not null then 'purchase_invoice'
             when ledger.document_type is not null and ledger.document_id is not null
               then ledger.document_type
             else 'stock_movement'
           end as document_type,
           case
             when receipt.id is not null then receipt.purchase_invoice_id
             when ledger.document_type is not null and ledger.document_id is not null
               then ledger.document_id
             else ledger.movement_id
           end as document_id,
           case ledger.direction when 'in' then 1 else -1 end
             * ledger.quantity * ledger.unit_cost as own_value,
           ledger.value_after - coalesce(lag(ledger.value_after) over (
             partition by ledger.root_product_id order by ledger.seq
           ), 0) as value_change
      from public.product_cost_ledger ledger
      left join public.purchase_receipts receipt
        on ledger.document_type = 'purchase_receipt'
       and receipt.tenant_id = ledger.tenant_id
       and receipt.id = ledger.document_id
     where ledger.tenant_id = p_tenant_id
  ), card as (
    select parts.document_type, parts.document_id, sum(parts.amount) as amount
      from (
        select card_rows.document_type, card_rows.document_id, card_rows.own_value as amount
          from card_rows
        union all
        select 'cost_change', card_rows.movement_id,
               card_rows.value_change - card_rows.own_value
          from card_rows
         where abs(card_rows.value_change - card_rows.own_value) >= 1
        union all
        -- Los centavos del promedio, juntos.
        select 'cost_rounding', p_tenant_id,
               card_rows.value_change - card_rows.own_value
          from card_rows
         where abs(card_rows.value_change - card_rows.own_value) < 1
      ) parts
     group by 1, 2
  ), book as (
    select coalesce(entry.source_document_type, 'journal_entry') as document_type,
           coalesce(entry.source_document_id, entry.id) as document_id,
           sum(line.debit_amount - line.credit_amount) as amount
      from public.journal_lines line
      join public.journal_entries entry
        on entry.id = line.entry_id
       and entry.tenant_id = line.tenant_id
     where line.tenant_id = p_tenant_id
       and line.account_code = '1105'
       and entry.status = 'posted'
       and coalesce(entry.source_module, '') not in (
         'inventory_regularization', 'inventory_cost_settlement'
       )
     group by 1, 2
  ), settled as (
    select settlement.document_type, settlement.document_id, settlement.settled_value as amount
      from public.inventory_cost_settlements settlement
     where settlement.tenant_id = p_tenant_id
  ), compared as (
    select keys.document_type, keys.document_id,
           coalesce(card.amount, 0) as card_value,
           coalesce(book.amount, 0) as book_value,
           coalesce(settled.amount, 0) as settled_value
      from (
        select card.document_type, card.document_id from card
        union
        select book.document_type, book.document_id from book
        union
        select settled.document_type, settled.document_id from settled
      ) keys
      left join card using (document_type, document_id)
      left join book using (document_type, document_id)
      left join settled using (document_type, document_id)
  )
  select compared.document_type,
         compared.document_id,
         compared.card_value,
         compared.book_value,
         compared.settled_value,
         compared.card_value - compared.book_value - compared.settled_value,
         case
           when compared.document_type in ('cost_change', 'cost_rounding') then true
           when compared.document_type not in (
                  'sales_invoice', 'stock_adjustment', 'purchase_invoice',
                  'sales_return', 'purchase_supplier_return'
                )
             then false
           when compared.card_value - compared.book_value - compared.settled_value = 0 then true
           -- Una devolución con movimiento y asiento: sólo difieren en el costo.
           when compared.document_type in ('sales_return', 'purchase_supplier_return')
                and (compared.card_value = 0 or compared.book_value = 0)
             then false
           -- Una compra sólo por el redondeo: más que eso es otra cosa.
           when compared.document_type = 'purchase_invoice'
                and (compared.card_value = 0 or compared.book_value = 0
                     or abs(compared.card_value - compared.book_value - compared.settled_value) >= 10)
             then false
           -- Con todos sus movimientos en la tarjeta. Una ficha que pasó a
           -- insumo o a juego saca los suyos, y su asiento ya lo descontó.
           else not exists (
             select 1
               from public.stock_movements movement
              where movement.tenant_id = p_tenant_id
                and coalesce(movement.movement_type, '') <> 'product_merge_transfer'
                and movement.quantity <> 0
                and (
                  movement.source_document_id = compared.document_id
                  or movement.reference = compared.document_type || ':' || compared.document_id::text
                )
                and not exists (
                  select 1
                    from public.product_cost_ledger ledger
                   where ledger.movement_id = movement.id
                )
           )
         end
    from compared
$$;

comment on function private.inventory_account_gaps_v1(uuid) is
  'Bodega (tarjeta de costo) contra la cuenta 1105, documento por documento. La suma de gap es lo que las separa.';

-- Deja 1105 igual a la bodega: lleva al costo de ventas (5100) las
-- diferencias que son sólo de costo, en un asiento con su lista. Lo que no es
-- de costo no se toca y vuelve en `remainder`.
create or replace function private.settle_inventory_cost_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_inventory public.accounts%rowtype;
  v_cost_of_sales public.accounts%rowtype;
  v_amount numeric;
  v_documents integer;
  v_detail text;
  v_settlement_id uuid := gen_random_uuid();
  v_operation_id uuid;
  v_entry_id uuid;
  v_entry_number text;
  v_description text;
  v_remainder numeric;
  v_now timestamptz := clock_timestamp();
begin
  perform pg_advisory_xact_lock(
    hashtextextended('inventory_cost_settlement:' || p_tenant_id::text, 0)
  );

  select * into v_inventory from public.accounts
   where tenant_id = p_tenant_id and code = '1105';
  select * into v_cost_of_sales from public.accounts
   where tenant_id = p_tenant_id and code = '5100';
  if v_inventory.id is null or v_cost_of_sales.id is null then
    return jsonb_build_object('skipped', 'missing_accounts');
  end if;
  -- Con una tarjeta atrasada la comparación no vale.
  if exists (
    select 1 from public.product_cost_ledger_failures failure
     where failure.tenant_id = p_tenant_id
       and failure.created_at > v_now - interval '1 day'
  ) then
    return jsonb_build_object('skipped', 'card_failures');
  end if;

  select round(coalesce(sum(gaps.gap), 0), 2),
         count(*) filter (where abs(gaps.gap) >= 1),
         string_agg(
           coalesce(sale.invoice_number, purchase.invoice_number, product.sku,
                    gaps.document_type)
             || ' ' || replace(to_char(gaps.gap, 'FMSG999,999,990'), ',', '.'),
           ' · ' order by abs(gaps.gap) desc
         ) filter (where abs(gaps.gap) >= 1)
    into v_amount, v_documents, v_detail
    from private.inventory_account_gaps_v1(p_tenant_id) gaps
    left join public.sales_invoices sale
      on gaps.document_type = 'sales_invoice'
     and sale.tenant_id = p_tenant_id and sale.id = gaps.document_id
    left join public.purchase_invoices purchase
      on gaps.document_type = 'purchase_invoice'
     and purchase.tenant_id = p_tenant_id and purchase.id = gaps.document_id
    left join public.product_cost_ledger ledger
      on gaps.document_type = 'cost_change'
     and ledger.movement_id = gaps.document_id
    left join public.products product
      on product.id = ledger.root_product_id
     and product.tenant_id = p_tenant_id
   where gaps.settles_alone
     and gaps.gap <> 0;

  if abs(v_amount) >= 1 then
    insert into public.inventory_accounting_operations (
      tenant_id, operation_key, source_channel, action, document_type,
      document_id, actor_id, executor, context
    ) values (
      p_tenant_id,
      'inventory_cost_settlement:' || v_settlement_id::text,
      'accounting', 'settle_inventory_cost', 'inventory_cost_settlement',
      v_settlement_id, null, 'database_command',
      jsonb_build_object('amount', v_amount, 'documents', v_documents)
    )
    returning id into v_operation_id;

    v_entry_id := gen_random_uuid();
    v_entry_number := public.get_next_document_number(p_tenant_id, 'journal_entry');
    v_description := 'Costo de ventas según la tarjeta de costo promedio';
    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type, entry_type,
      source_module, source_reference, source_document_type, source_document_id,
      status, total_debit, total_credit, operation_id, notes, created_at, updated_at
    ) values (
      v_entry_id, p_tenant_id, v_entry_number,
      (v_now at time zone 'America/Santiago')::date, v_description,
      'adjustment', 'adjustment', 'inventory_cost_settlement',
      v_settlement_id::text, 'inventory_cost_settlement', v_settlement_id,
      'posted', abs(v_amount), abs(v_amount), v_operation_id,
      left(coalesce(v_detail, ''), 2000), v_now, v_now
    );
    insert into public.journal_lines (
      id, entry_id, account_id, tenant_id, account_code, account_name,
      description, debit_amount, credit_amount, created_at, updated_at
    ) values
      (gen_random_uuid(), v_entry_id, v_inventory.id, p_tenant_id,
       v_inventory.code, v_inventory.name, v_description,
       greatest(v_amount, 0), greatest(-v_amount, 0), v_now, v_now),
      (gen_random_uuid(), v_entry_id, v_cost_of_sales.id, p_tenant_id,
       v_cost_of_sales.code, v_cost_of_sales.name, v_description,
       greatest(-v_amount, 0), greatest(v_amount, 0), v_now, v_now);

    insert into public.inventory_cost_settlements (
      tenant_id, document_type, document_id, settled_value, journal_entry_id, settled_at
    )
    select p_tenant_id, gaps.document_type, gaps.document_id,
           gaps.card_value - gaps.book_value, v_entry_id, v_now
      from private.inventory_account_gaps_v1(p_tenant_id) gaps
     where gaps.settles_alone
       and gaps.gap <> 0
    on conflict (tenant_id, document_type, document_id) do update
      set settled_value = excluded.settled_value,
          journal_entry_id = excluded.journal_entry_id,
          settled_at = excluded.settled_at;

    perform public.complete_inventory_accounting_operation(
      v_operation_id, p_tenant_id,
      jsonb_build_object('entry_id', v_entry_id, 'entry_number', v_entry_number)
    );
  end if;

  select round(coalesce(sum(gaps.gap), 0), 2) into v_remainder
    from private.inventory_account_gaps_v1(p_tenant_id) gaps
   where not gaps.settles_alone;

  -- Documentos que se compensan entre sí (una ficha que pasó a insumo o a
  -- juego): la cuenta y la bodega calzan, y ésa es la nueva línea de partida.
  if abs(v_remainder) < 1 then
    insert into public.inventory_cost_settlements (
      tenant_id, document_type, document_id, settled_value, settled_at
    )
    select p_tenant_id, gaps.document_type, gaps.document_id,
           gaps.card_value - gaps.book_value, v_now
      from private.inventory_account_gaps_v1(p_tenant_id) gaps
     where not gaps.settles_alone
       and gaps.gap <> 0
    on conflict (tenant_id, document_type, document_id) do update
      set settled_value = excluded.settled_value,
          settled_at = excluded.settled_at;
  end if;

  return jsonb_build_object(
    'amount', case when abs(v_amount) >= 1 then v_amount else 0 end,
    'entry_number', v_entry_number,
    'documents', v_documents,
    'remainder', v_remainder
  );
end;
$$;

-- El cierre de cada madrugada, un taller a la vez: lo que falle en uno no
-- detiene a los otros.
create or replace function public.settle_inventory_cost_all_v1()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_results jsonb := '[]'::jsonb;
begin
  for v_tenant in
    select distinct settlement.tenant_id
      from public.inventory_cost_settlements settlement
     order by 1
  loop
    begin
      v_results := v_results || jsonb_build_array(
        private.settle_inventory_cost_v1(v_tenant)
          || jsonb_build_object('tenant_id', v_tenant)
      );
    exception when others then
      v_results := v_results || jsonb_build_array(jsonb_build_object(
        'tenant_id', v_tenant, 'error', left(sqlerrm, 300)
      ));
      raise warning 'El cierre de costo del taller % falló: %', v_tenant, sqlerrm;
    end;
  end loop;
  return v_results;
end;
$$;

revoke all on function private.purchase_invoice_cost_factor_v1(uuid, uuid) from public, anon, authenticated;
revoke all on function private.purchase_movement_unit_cost_v1(uuid, uuid, text, uuid, uuid) from public, anon, authenticated;
revoke all on function private.product_cost_ledger_follow_purchases_v1() from public, anon, authenticated;
revoke all on function private.product_cost_ledger_follow_receipts_v1() from public, anon, authenticated;
revoke all on function private.product_set_piece_cost_v1(uuid, uuid, uuid, numeric) from public, anon, authenticated;
revoke all on function private.sales_invoice_stock_cost_v1(uuid, uuid) from public, anon, authenticated;
revoke all on function private.inventory_account_gaps_v1(uuid) from public, anon, authenticated;
revoke all on function private.settle_inventory_cost_v1(uuid) from public, anon, authenticated;
revoke all on function public.settle_inventory_cost_all_v1() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Lo que ya existe: se rehacen las tarjetas y la regularización del 12 de
--    diciembre queda con el costo bueno. Aquella dejó 1105 igual a la bodega
--    con las compras sin su descuento; la diferencia va contra las mismas
--    cuentas (6198 si sobra, 4203 si falta). Lo vendido después de ella lo
--    corrige el cierre, contra el costo de ventas.
do $$
declare
  v_tenant uuid;
  v_since timestamptz;
  v_inventory public.accounts%rowtype;
  v_loss public.accounts%rowtype;
  v_gain public.accounts%rowtype;
  v_other public.accounts%rowtype;
  v_value_before numeric;
  v_value_after numeric;
  v_settled numeric;
  v_regularized numeric;
  v_amount numeric;
  v_products integer;
  v_regularization_id uuid;
  v_operation_id uuid;
  v_entry_id uuid;
  v_entry_number text;
  v_now timestamptz := clock_timestamp();
  v_description text :=
    'El costo de las compras lleva el descuento global de su factura: corrige la regularización del 12-12-2026';
  v_result jsonb;
begin
  for v_tenant in
    select distinct ledger.tenant_id from public.product_cost_ledger ledger order by 1
  loop
    select coalesce(sum(last_row.value_after), 0) into v_value_before
      from (
        select distinct on (ledger.root_product_id) ledger.value_after
          from public.product_cost_ledger ledger
         where ledger.tenant_id = v_tenant
         order by ledger.root_product_id, ledger.seq desc
      ) last_row;

    select count(*) into v_products
      from private.product_cost_ledger_rebuild_v1(
        v_tenant,
        (select array_agg(distinct ledger.root_product_id)
           from public.product_cost_ledger ledger
          where ledger.tenant_id = v_tenant),
        true
      );

    select coalesce(sum(last_row.value_after), 0) into v_value_after
      from (
        select distinct on (ledger.root_product_id) ledger.value_after
          from public.product_cost_ledger ledger
         where ledger.tenant_id = v_tenant
         order by ledger.root_product_id, ledger.seq desc
      ) last_row;

    select max(operation.created_at) into v_since
      from public.inventory_accounting_operations operation
     where operation.tenant_id = v_tenant
       and operation.document_type = 'inventory_regularization';
    if v_since is null then
      raise notice 'Taller %: sin regularización, no se compara su cuenta', v_tenant;
      continue;
    end if;

    select * into v_inventory from public.accounts where tenant_id = v_tenant and code = '1105';
    select * into v_loss from public.accounts where tenant_id = v_tenant and code = '6198';
    select * into v_gain from public.accounts where tenant_id = v_tenant and code = '4203';
    if v_inventory.id is null or v_loss.id is null or v_gain.id is null then
      raise exception 'Taller % sin las cuentas 1105, 6198 o 4203', v_tenant;
    end if;

    -- La línea de partida: todo documento anterior a la regularización queda
    -- resuelto como está hoy. Lo posterior lo mira el cierre.
    insert into public.inventory_cost_settlements (
      tenant_id, document_type, document_id, settled_value, settled_at
    )
    select v_tenant, gaps.document_type, gaps.document_id,
           gaps.card_value - gaps.book_value, v_now
      from private.inventory_account_gaps_v1(v_tenant) gaps
     where gaps.card_value <> gaps.book_value
       and not exists (
         select 1
           from public.journal_entries entry
          where gaps.document_type = 'sales_invoice'
            and entry.tenant_id = v_tenant
            and entry.source_document_type = 'sales_invoice'
            and entry.source_document_id = gaps.document_id
            and entry.created_at > v_since
       )
       and not exists (
         select 1
           from public.stock_movements movement
          where gaps.document_type = 'cost_change'
            and movement.id = gaps.document_id
            and movement.created_at > v_since
       )
    on conflict (tenant_id, document_type, document_id) do nothing;

    select coalesce(sum(settlement.settled_value), 0) into v_settled
      from public.inventory_cost_settlements settlement
     where settlement.tenant_id = v_tenant;
    select coalesce(sum(line.debit_amount - line.credit_amount), 0) into v_regularized
      from public.journal_lines line
      join public.journal_entries entry
        on entry.id = line.entry_id
       and entry.tenant_id = line.tenant_id
     where line.tenant_id = v_tenant
       and line.account_code = '1105'
       and entry.status = 'posted'
       and entry.source_module in ('inventory_regularization', 'inventory_cost_settlement');
    v_amount := round(v_settled - v_regularized, 2);

    if abs(v_amount) >= 1 then
      v_regularization_id := gen_random_uuid();
      insert into public.inventory_accounting_operations (
        tenant_id, operation_key, source_channel, action, document_type,
        document_id, actor_id, executor, before_snapshot, context
      ) values (
        v_tenant,
        'inventory_regularization:' || v_regularization_id::text,
        'migration', 'regularize_inventory_account', 'inventory_regularization',
        v_regularization_id, null, 'migration',
        jsonb_build_object('stock_value', v_value_before),
        jsonb_build_object(
          'migration', '20261214130000_cost_card_follows_documents',
          'reason', v_description
        )
      )
      returning id into v_operation_id;

      v_entry_id := gen_random_uuid();
      v_entry_number := public.get_next_document_number(v_tenant, 'journal_entry');
      if v_amount < 0 then
        v_other := v_loss;
      else
        v_other := v_gain;
      end if;
      insert into public.journal_entries (
        id, tenant_id, entry_number, entry_date, description, type, entry_type,
        source_module, source_reference, source_document_type, source_document_id,
        status, total_debit, total_credit, operation_id, notes, created_at, updated_at
      ) values (
        v_entry_id, v_tenant, v_entry_number,
        (v_now at time zone 'America/Santiago')::date, v_description,
        'adjustment', 'adjustment', 'inventory_regularization',
        v_regularization_id::text, 'inventory_regularization', v_regularization_id,
        'posted', abs(v_amount), abs(v_amount), v_operation_id,
        'La tarjeta tomaba el precio de la línea sin el descuento global del documento.',
        v_now, v_now
      );
      insert into public.journal_lines (
        id, entry_id, account_id, tenant_id, account_code, account_name,
        description, debit_amount, credit_amount, created_at, updated_at
      ) values
        (gen_random_uuid(), v_entry_id, v_inventory.id, v_tenant,
         v_inventory.code, v_inventory.name, v_description,
         greatest(v_amount, 0), greatest(-v_amount, 0), v_now, v_now),
        (gen_random_uuid(), v_entry_id, v_other.id, v_tenant,
         v_other.code, v_other.name, v_description,
         greatest(-v_amount, 0), greatest(v_amount, 0), v_now, v_now);
      update public.inventory_accounting_operations
         set after_snapshot = jsonb_build_object(
               'stock_value', v_value_after,
               'difference', v_amount,
               'entry_number', v_entry_number
             )
       where id = v_operation_id;
      perform public.complete_inventory_accounting_operation(
        v_operation_id, v_tenant,
        jsonb_build_object('entry_id', v_entry_id, 'entry_number', v_entry_number)
      );
    end if;

    v_result := private.settle_inventory_cost_v1(v_tenant);
    raise notice 'Bodega % -> %; regularización % (%); cierre %',
      v_value_before, v_value_after, v_amount, coalesce(v_entry_number, '-'), v_result;

    if abs((
      select coalesce(sum(gaps.gap), 0) from private.inventory_account_gaps_v1(v_tenant) gaps
    )) >= 1 then
      raise exception 'Taller %: la cuenta 1105 no quedó igual a la bodega', v_tenant;
    end if;
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- 5. El cierre de cada madrugada (04:37 en Chile).
do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise notice 'pg_cron no está: el cierre de costo no quedó programado';
    return;
  end if;
  perform cron.schedule(
    'vinabike_inventory_cost_settlement', '37 7 * * *',
    'select public.settle_inventory_cost_all_v1();'
  );
end
$$;

commit;
