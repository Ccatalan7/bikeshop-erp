-- Costo promedio ponderado con su tarjeta de existencias (2026-12-11).
--
-- El dueño y su coworker: «hacer la aplicación del seguimiento de sus costos
-- utilizando las reglas de contabilidad más utilizadas por empresas
-- grandes… en el módulo de productos uno abre un sidebar que exista ese
-- seguimiento de costos con fecha y todo». Lienzo aprobado el mismo día
-- («Costo promedio y productos repetidos»).
--
-- Hasta hoy `products.cost` era el último número que alguien anotó (216 de
-- 331 productos comprados lo tenían igual a la última compra), y la venta lo
-- copiaba a la línea como costo de venta. Ni el SII (art. 30 LIR: FIFO o
-- promedio ponderado, por cinco años) ni la NIC 2 (FIFO o promedio; nunca
-- LIFO) aceptan eso. Se adopta el promedio ponderado móvil:
--
--   * Una entrada con costo propio (la línea de la compra: neto ÷ cantidad;
--     la recepción, la de su línea de factura) mueve el promedio:
--     (stock × promedio + cantidad × costo) ÷ (stock + cantidad). Si el
--     stock era cero o negativo, el promedio pasa a ser el costo de la
--     entrada.
--   * Una salida (venta, conteo, ajuste, paso a consumible) sale al
--     promedio y no lo cambia.
--   * La anulación de una venta vuelve al costo con que salió; la de una
--     compra sale al costo con que entró, salvo que lo que queda no alcance a
--     absorberlo (entonces al promedio).
--   * Lo que entra sin documento (saldo inicial, conteo, ajuste) entra al
--     promedio vigente o, si todavía no hay, al costo de partida del
--     producto: `product_cost_openings`, que se toma una sola vez del costo
--     anotado en la ficha (150 de las 151 fichas con saldo inicial y una
--     venta anterior a su primera compra tenían ese mismo costo en la venta).
--     Desde entonces queda fijo: el costo de la ficha ya no lo escribe nadie
--     más que esta tarjeta, así que no puede volver a entrar como partida.
--
-- `product_cost_ledger` es la tarjeta: una fila por movimiento, con el costo
-- con que entró o salió, el promedio, el stock y el valor después. Se arma
-- por grupo: un producto y las fichas unidas a él (`merged_into_product_id`,
-- que llena la unión de fichas en la migración siguiente), con los traspasos
-- de la unión fuera de la cuenta porque no salen del grupo. Se rehace entera
-- cuando cambia un movimiento del grupo (un disparador por sentencia) y deja
-- el promedio en `products.cost`, que es lo que la venta copia como costo.
-- Si rehacerla falla, el movimiento pasa igual y el fallo queda en
-- `product_cost_ledger_failures`: una regla nunca detiene un trabajo.
--
-- `products.cost` de un producto con tarjeta sólo lo cambia la tarjeta: una
-- app que guarda la ficha con el costo que leyó antes (o una importación)
-- deja el promedio como estaba (`zz_product_cost_follows_ledger`). Un
-- producto sin movimientos conserva su costo anotado, que será su partida.
--
-- La cuenta 1105 no se toca aquí: el asiento que la deja igual a la bodega
-- valorizada se decide con el contador (R-73).

begin;
set local lock_timeout = '5s';
set local statement_timeout = '300s';

-- Lo que la unión de fichas necesita en la ficha. Se agregan aquí porque la
-- tarjeta ya arma el grupo con ellas.
alter table public.products
  add column if not exists merged_into_product_id uuid
    references public.products(id) on delete set null,
  add column if not exists merged_at timestamptz,
  add column if not exists alternate_codes text[] not null default '{}'::text[];

comment on column public.products.merged_into_product_id is
  'Ficha que quedó al unir esta con otras (merge_products_v1). Su stock, sus códigos y su URL pasan a esa; su historia se ve en la tarjeta de esa.';
comment on column public.products.merged_at is
  'Cuándo se unió esta ficha a merged_into_product_id.';
comment on column public.products.alternate_codes is
  'Otros códigos que identifican este producto (SKU, código de barras o GTIN de fichas unidas a él): escanearlos o buscarlos encuentra esta ficha.';

create index if not exists products_merged_into_idx
  on public.products (tenant_id, merged_into_product_id)
  where merged_into_product_id is not null;

create index if not exists products_alternate_codes_idx
  on public.products using gin (alternate_codes)
  where cardinality(alternate_codes) > 0;

-- La app lee la ficha por columnas: estas se leen, nunca se escriben a mano.
grant select (merged_into_product_id, merged_at, alternate_codes)
  on public.products to authenticated;

create table if not exists public.product_cost_openings (
  product_id uuid primary key references public.products(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  unit_cost numeric(14,4) not null check (unit_cost >= 0),
  source text not null
    check (source in ('product_cost', 'first_sale_cost', 'first_purchase_cost', 'none')),
  captured_at timestamptz not null default clock_timestamp()
);

comment on table public.product_cost_openings is
  'Costo de partida de cada producto en la tarjeta de existencias: con él entra lo que no trae costo propio antes de la primera compra. Se toma una vez y queda fijo.';

create table if not exists public.product_cost_ledger (
  movement_id uuid primary key references public.stock_movements(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  root_product_id uuid not null references public.products(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  seq integer not null check (seq > 0),
  occurred_at timestamptz not null,
  movement_type text,
  direction text not null check (direction in ('in', 'out')),
  quantity numeric(14,3) not null check (quantity > 0),
  unit_cost numeric(14,4) not null,
  cost_source text not null
    check (cost_source in ('purchase', 'reversal', 'average', 'opening')),
  average_cost_after numeric(14,4) not null,
  stock_after numeric(14,3) not null,
  value_after numeric(16,2) not null,
  document_type text,
  document_id uuid,
  rebuilt_at timestamptz not null default clock_timestamp()
);

create unique index if not exists product_cost_ledger_root_seq_idx
  on public.product_cost_ledger (tenant_id, root_product_id, seq);

comment on table public.product_cost_ledger is
  'Tarjeta de existencias con costo promedio ponderado móvil: una fila por movimiento de stock del producto y de las fichas unidas a él. La rehace private.product_cost_ledger_rebuild_v1.';

create table if not exists public.product_cost_ledger_failures (
  id bigint generated always as identity primary key,
  tenant_id uuid not null,
  product_ids uuid[] not null,
  error_code text,
  error_message text,
  created_at timestamptz not null default clock_timestamp()
);

comment on table public.product_cost_ledger_failures is
  'Tarjetas que no se pudieron rehacer al registrar un movimiento. El movimiento pasó igual; la tarjeta queda atrasada hasta el próximo movimiento o una reconstrucción.';

alter table public.product_cost_openings enable row level security;
alter table public.product_cost_ledger enable row level security;
alter table public.product_cost_ledger_failures enable row level security;
revoke all on public.product_cost_openings from public, anon, authenticated;
revoke all on public.product_cost_ledger from public, anon, authenticated;
revoke all on public.product_cost_ledger_failures from public, anon, authenticated;

-- ¿Este producto lleva tarjeta? Lo que lleva stock físico propio.
create or replace function private.product_cost_tracked_v1(p public.products)
returns boolean
language sql
immutable
set search_path = public, pg_temp
as $$
  select coalesce(p.track_stock, true)
     and not coalesce(p.is_service, false)
     and coalesce(p.product_type, 'product') <> 'service'
     and not coalesce(p.is_set, false)
$$;

-- Costo de partida: se toma una vez, del costo anotado en la ficha; si no
-- tiene, el de la primera venta; si tampoco, el de la primera compra.
create or replace function private.product_cost_opening_v1(
  p_tenant_id uuid,
  p_product_id uuid
)
returns numeric
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cost numeric;
  v_source text;
begin
  select o.unit_cost into v_cost
    from public.product_cost_openings o
   where o.product_id = p_product_id
     and o.tenant_id = p_tenant_id;
  if found then
    return v_cost;
  end if;

  select nullif(p.cost, 0) into v_cost
    from public.products p
   where p.id = p_product_id
     and p.tenant_id = p_tenant_id;
  v_source := 'product_cost';

  if v_cost is null then
    select nullif(item->>'cost', '')::numeric into v_cost
      from public.sales_invoices si
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(si.items) = 'array' then si.items else '[]'::jsonb end
      ) item
     where si.tenant_id = p_tenant_id
       and si.status in ('confirmed', 'paid')
       and item->>'product_id' = p_product_id::text
       and coalesce(item->>'cost', '') ~ '^[0-9]+(\.[0-9]+)?$'
       and (item->>'cost')::numeric > 0
     order by si.date, si.created_at
     limit 1;
    v_source := 'first_sale_cost';
  end if;

  if v_cost is null then
    select sum(l.net_amount) / nullif(sum(l.quantity), 0) into v_cost
      from public.purchase_invoice_lines l
      join public.purchase_invoices pi
        on pi.tenant_id = l.tenant_id and pi.id = l.purchase_invoice_id
     where l.tenant_id = p_tenant_id
       and l.product_id = p_product_id
       and l.quantity > 0
       and pi.status not in ('draft', 'cancelled')
       and pi.id = (
         select pi2.id
           from public.purchase_invoice_lines l2
           join public.purchase_invoices pi2
             on pi2.tenant_id = l2.tenant_id and pi2.id = l2.purchase_invoice_id
          where l2.tenant_id = p_tenant_id
            and l2.product_id = p_product_id
            and l2.quantity > 0
            and pi2.status not in ('draft', 'cancelled')
          order by pi2.date, pi2.created_at
          limit 1
       );
    v_source := 'first_purchase_cost';
  end if;

  if v_cost is null or v_cost < 0 then
    v_cost := 0;
    v_source := 'none';
  end if;

  insert into public.product_cost_openings (product_id, tenant_id, unit_cost, source)
  values (p_product_id, p_tenant_id, round(v_cost, 4), v_source)
  on conflict (product_id) do nothing;

  select o.unit_cost into v_cost
    from public.product_cost_openings o
   where o.product_id = p_product_id;
  return v_cost;
end;
$$;

-- Repasa en orden los movimientos de estas fichas como si fueran un solo
-- producto y devuelve su tarjeta, sin escribirla. La usan la reconstrucción
-- y la vista previa de la unión de fichas. Los traspasos de la unión
-- (`product_merge_transfer`) quedan fuera: no salen del grupo.
create or replace function private.product_cost_replay_v1(
  p_tenant_id uuid,
  p_member_ids uuid[]
)
returns table (
  movement_id uuid,
  product_id uuid,
  seq integer,
  occurred_at timestamptz,
  movement_type text,
  direction text,
  quantity numeric,
  unit_cost numeric,
  cost_source text,
  average_cost_after numeric,
  stock_after numeric,
  value_after numeric,
  document_type text,
  document_id uuid
)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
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
           purchase_cost.unit_cost as purchase_line_cost,
           receipt_cost.unit_cost as receipt_line_cost
      from moves
      left join lateral (
        select sum(l.net_amount) / nullif(sum(l.quantity), 0) as unit_cost
          from public.purchase_invoice_lines l
         where moves.movement_type in (
                 'purchase_invoice', 'purchase_invoice_reversal',
                 'purchase_invoice_set_component_repair'
               )
           and l.tenant_id = p_tenant_id
           and l.purchase_invoice_id = moves.doc_id
           and l.product_id = moves.product_id
           and l.quantity > 0
      ) purchase_cost on true
      left join lateral (
        select coalesce(
                 invoice_line.net_amount / nullif(invoice_line.quantity, 0),
                 receipt_line.unit_cost
               ) as unit_cost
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
         where moves.movement_type = 'purchase_receipt'
           and line_movement.tenant_id = p_tenant_id
           and line_movement.stock_movement_id = moves.id
         limit 1
      ) receipt_cost on true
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
      if v_mov.movement_type in ('purchase_invoice', 'purchase_invoice_set_component_repair')
         and v_mov.purchase_line_cost is not null then
        v_cost := v_mov.purchase_line_cost;
        v_source := 'purchase';
      elsif v_mov.movement_type = 'purchase_receipt'
         and v_mov.receipt_line_cost is not null then
        v_cost := v_mov.receipt_line_cost;
        v_source := 'purchase';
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
           and v_mov.purchase_line_cost is not null then
          v_cost := v_mov.purchase_line_cost;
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
      if v_mov.movement_type in ('sale', 'sales_invoice', 'sales_invoice_legacy_repair')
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
$$;

-- Rehace la tarjeta de los grupos de estos productos y, si p_sync_cost,
-- deja el promedio en products.cost de la ficha que encabeza cada grupo.
create or replace function private.product_cost_ledger_rebuild_v1(
  p_tenant_id uuid,
  p_product_ids uuid[],
  p_sync_cost boolean default true
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_root uuid;
  v_root_row public.products%rowtype;
  v_members uuid[];
  v_count integer;
  v_rows integer := 0;
  v_avg numeric;
begin
  if p_tenant_id is null or p_product_ids is null or cardinality(p_product_ids) = 0 then
    return 0;
  end if;

  for v_root in
    select distinct coalesce(p.merged_into_product_id, p.id) as root_id
      from public.products p
     where p.tenant_id = p_tenant_id
       and p.id = any(p_product_ids)
     order by 1
  loop
    perform pg_advisory_xact_lock(hashtextextended('product_cost_ledger:' || v_root::text, 0));

    select * into v_root_row
      from public.products p
     where p.id = v_root
       and p.tenant_id = p_tenant_id;

    select array_agg(p.id order by p.id) into v_members
      from public.products p
     where p.tenant_id = p_tenant_id
       and (p.id = v_root or p.merged_into_product_id = v_root);

    delete from public.product_cost_ledger l
     where l.tenant_id = p_tenant_id
       and (l.root_product_id = v_root or l.product_id = any(v_members));

    if v_root_row.id is null or not private.product_cost_tracked_v1(v_root_row) then
      continue;
    end if;

    insert into public.product_cost_ledger (
      movement_id, tenant_id, root_product_id, product_id, seq, occurred_at,
      movement_type, direction, quantity, unit_cost, cost_source,
      average_cost_after, stock_after, value_after, document_type, document_id
    )
    select replay.movement_id, p_tenant_id, v_root, replay.product_id, replay.seq,
           replay.occurred_at, replay.movement_type, replay.direction,
           replay.quantity, round(replay.unit_cost, 4), replay.cost_source,
           round(replay.average_cost_after, 4), replay.stock_after,
           round(replay.value_after, 2), replay.document_type, replay.document_id
      from private.product_cost_replay_v1(p_tenant_id, v_members) replay;
    get diagnostics v_count = row_count;
    v_rows := v_rows + v_count;

    if p_sync_cost and v_count > 0 then
      select l.average_cost_after into v_avg
        from public.product_cost_ledger l
       where l.tenant_id = p_tenant_id
         and l.root_product_id = v_root
       order by l.seq desc
       limit 1;
      perform set_config('vinabike.cost_ledger_sync', 'on', true);
      update public.products p
         set cost = round(v_avg, 2)
       where p.id = v_root
         and p.tenant_id = p_tenant_id
         and p.cost is distinct from round(v_avg, 2);
      perform set_config('vinabike.cost_ledger_sync', '', true);
    end if;
  end loop;

  return v_rows;
end;
$$;

-- Un movimiento nuevo, cambiado o borrado rehace la tarjeta de su grupo.
-- Nunca detiene el movimiento: si falla, lo anota y sigue.
create or replace function private.product_cost_ledger_follow_movements_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_group record;
begin
  for v_group in
    select changed.tenant_id, array_agg(distinct changed.product_id) as product_ids
      from (
        select tenant_id, product_id from cost_changed_rows
      ) changed
     where changed.product_id is not null
     group by changed.tenant_id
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

drop trigger if exists zz_product_cost_ledger_insert on public.stock_movements;
create trigger zz_product_cost_ledger_insert
  after insert on public.stock_movements
  referencing new table as cost_changed_rows
  for each statement
  execute function private.product_cost_ledger_follow_movements_v1();

drop trigger if exists zz_product_cost_ledger_update on public.stock_movements;
create trigger zz_product_cost_ledger_update
  after update on public.stock_movements
  referencing new table as cost_changed_rows
  for each statement
  execute function private.product_cost_ledger_follow_movements_v1();

drop trigger if exists zz_product_cost_ledger_delete on public.stock_movements;
create trigger zz_product_cost_ledger_delete
  after delete on public.stock_movements
  referencing old table as cost_changed_rows
  for each statement
  execute function private.product_cost_ledger_follow_movements_v1();

-- El costo de un producto con tarjeta lo escribe la tarjeta.
create or replace function private.product_cost_follows_ledger_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if NEW.cost is distinct from OLD.cost
     and coalesce(current_setting('vinabike.cost_ledger_sync', true), '') <> 'on'
     and exists (
       select 1
         from public.product_cost_ledger l
        where l.tenant_id = OLD.tenant_id
          and l.root_product_id = OLD.id
        limit 1
     ) then
    NEW.cost := OLD.cost;
  end if;
  return NEW;
end;
$$;

drop trigger if exists zz_product_cost_follows_ledger on public.products;
create trigger zz_product_cost_follows_ledger
  before update of cost on public.products
  for each row
  execute function private.product_cost_follows_ledger_v1();

-- La tarjeta de un producto para el panel «Costo».
create or replace function public.product_cost_card_v1(p_product_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_product public.products%rowtype;
  v_root public.products%rowtype;
  v_group_stock numeric;
  v_last record;
  v_rows jsonb;
  v_merged jsonb;
  v_opening jsonb;
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;

  select * into v_product
    from public.products p
   where p.id = p_product_id
     and p.tenant_id = v_tenant_id;
  if not found then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;

  select * into v_root
    from public.products p
   where p.tenant_id = v_tenant_id
     and p.id = coalesce(v_product.merged_into_product_id, v_product.id);

  select coalesce(sum(coalesce(p.stock_quantity, p.inventory_qty, 0)), 0) into v_group_stock
    from public.products p
   where p.tenant_id = v_tenant_id
     and (p.id = v_root.id or p.merged_into_product_id = v_root.id);

  select l.average_cost_after, l.stock_after, l.value_after, l.occurred_at
    into v_last
    from public.product_cost_ledger l
   where l.tenant_id = v_tenant_id
     and l.root_product_id = v_root.id
   order by l.seq desc
   limit 1;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'sku', p.sku, 'name', p.name, 'merged_at', p.merged_at
         ) order by p.merged_at, p.sku), '[]'::jsonb)
    into v_merged
    from public.products p
   where p.tenant_id = v_tenant_id
     and p.merged_into_product_id = v_root.id;

  select jsonb_build_object('unit_cost', o.unit_cost, 'source', o.source, 'captured_at', o.captured_at)
    into v_opening
    from public.product_cost_openings o
   where o.tenant_id = v_tenant_id
     and o.product_id = v_root.id;

  select coalesce(jsonb_agg(jsonb_build_object(
           'movement_id', l.movement_id,
           'seq', l.seq,
           'occurred_at', l.occurred_at,
           'movement_type', l.movement_type,
           'direction', l.direction,
           'quantity', l.quantity,
           'unit_cost', l.unit_cost,
           'cost_source', l.cost_source,
           'average_cost_after', l.average_cost_after,
           'stock_after', l.stock_after,
           'value_after', l.value_after,
           'document_type', l.document_type,
           'document_id', l.document_id,
           'document_number', coalesce(sale.invoice_number, purchase.invoice_number, receipt_invoice.invoice_number),
           'reference', movement.reference,
           'counterparty', coalesce(purchase.supplier_name, receipt_invoice.supplier_name),
           'product_id', l.product_id,
           'from_merged_sku', case when l.product_id <> v_root.id then source_product.sku end
         ) order by l.seq), '[]'::jsonb)
    into v_rows
    from public.product_cost_ledger l
    join public.stock_movements movement
      on movement.id = l.movement_id
    join public.products source_product
      on source_product.id = l.product_id
    left join public.sales_invoices sale
      on l.movement_type in ('sale', 'sales_invoice', 'sales_invoice_reversal', 'sales_invoice_legacy_repair')
     and sale.tenant_id = v_tenant_id
     and sale.id = l.document_id
    left join public.purchase_invoices purchase
      on l.movement_type in ('purchase_invoice', 'purchase_invoice_reversal', 'purchase_invoice_set_component_repair')
     and purchase.tenant_id = v_tenant_id
     and purchase.id = l.document_id
    left join public.purchase_receipts receipt
      on l.movement_type in ('purchase_receipt', 'purchase_receipt_reversal')
     and receipt.tenant_id = v_tenant_id
     and receipt.id = l.document_id
    left join public.purchase_invoices receipt_invoice
      on receipt_invoice.tenant_id = v_tenant_id
     and receipt_invoice.id = receipt.purchase_invoice_id
   where l.tenant_id = v_tenant_id
     and l.root_product_id = v_root.id;

  return jsonb_build_object(
    'product_id', v_root.id,
    'requested_product_id', v_product.id,
    'merged_into_product_id', v_product.merged_into_product_id,
    'sku', v_root.sku,
    'name', v_root.name,
    'method', 'weighted_average',
    'tracked', private.product_cost_tracked_v1(v_root),
    'average_cost', v_last.average_cost_after,
    'product_cost', v_root.cost,
    'ledger_stock', v_last.stock_after,
    'stock', v_group_stock,
    'value', case when v_last.average_cost_after is null then null
                  else round(v_group_stock * v_last.average_cost_after, 2) end,
    'price', v_root.price,
    'website_price', v_root.website_price,
    'tax_rate', v_root.tax_rate,
    'opening', v_opening,
    'merged', v_merged,
    'rows', v_rows
  );
end;
$$;

revoke all on function private.product_cost_tracked_v1(public.products) from public, anon, authenticated;
revoke all on function private.product_cost_opening_v1(uuid, uuid) from public, anon, authenticated;
revoke all on function private.product_cost_replay_v1(uuid, uuid[]) from public, anon, authenticated;
revoke all on function private.product_cost_ledger_rebuild_v1(uuid, uuid[], boolean) from public, anon, authenticated;
revoke all on function private.product_cost_ledger_follow_movements_v1() from public, anon, authenticated;
revoke all on function private.product_cost_follows_ledger_v1() from public, anon, authenticated;
revoke all on function public.product_cost_card_v1(uuid) from public, anon;
grant execute on function public.product_cost_card_v1(uuid) to authenticated;

comment on function public.product_cost_card_v1(uuid) is
  'Tarjeta de existencias con costo promedio ponderado de un producto (y de las fichas unidas a él) para el panel «Costo». Pedir una ficha unida devuelve la de la que quedó.';

-- Una ficha unida a otra no se repone: la que quedó la representa. El resto
-- es el cuerpo vigente de auto_add_low_stock_to_purchase_list.
create or replace function public.auto_add_low_stock_to_purchase_list()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_supplier_id uuid;
  v_supplier_name text;
  v_rotation_kpi numeric(5,2);
  v_avg_daily_consumption numeric(10,2);
  v_days_since_last_purchase integer;
  v_suggested_qty integer;
  v_priority numeric(5,2);
  v_lead_time_days integer;
  v_estimated_stockout_date timestamp with time zone;
  v_current_stock integer;
begin
  -- Sync inventory_qty to match stock_quantity (stock_quantity is source of truth)
  if NEW.stock_quantity != NEW.inventory_qty then
    NEW.inventory_qty := NEW.stock_quantity;
  end if;

  v_current_stock := coalesce(NEW.stock_quantity, NEW.inventory_qty, 0);

  -- Un servicio, o algo que no lleva stock, nunca se repone. Lo decía
  -- 20260425093000, que nunca se desplegó (R-36, 2026-12-07).
  if coalesce(NEW.is_service, false)
     or coalesce(NEW.product_type, 'product') = 'service'
     or coalesce(NEW.track_stock, true) = false then
    return NEW;
  end if;

  -- Una ficha unida a otra tampoco (20261212000000): sus pendientes salen.
  if NEW.merged_into_product_id is not null then
    delete from smart_purchase_list
    where product_id = NEW.id
    and status = 'pending'
    and tenant_id = NEW.tenant_id;
    return NEW;
  end if;

  -- AUTO-REMOVAL: If stock is now ABOVE minimum level, remove from pending list
  if v_current_stock > NEW.min_stock_level then
    delete from smart_purchase_list
    where product_id = NEW.id
    and status = 'pending'
    and tenant_id = NEW.tenant_id;

    if found then
      raise notice '🗑️ Auto-removed product % (%) from purchase list - stock restored to %', NEW.name, NEW.sku, v_current_stock;
    end if;

    return NEW;
  end if;

  -- AUTO-ADD: Trigger when stock is at or below minimum level
  if v_current_stock <= NEW.min_stock_level then

    -- Check if product is already in the purchase list with pending/ordered status
    if exists (
      select 1 from smart_purchase_list
      where product_id = NEW.id
      and status in ('pending', 'ordered')
      and tenant_id = NEW.tenant_id
    ) then
      -- Already in list, just update the current stock
      update smart_purchase_list
      set current_stock = v_current_stock,
          updated_at = now()
      where product_id = NEW.id
      and status in ('pending', 'ordered')
      and tenant_id = NEW.tenant_id;

      return NEW;
    end if;

    -- Lo que se vende a pedido y nunca se compró para tener no es reposición:
    -- se le pide al proveedor cuando un cliente lo paga (20261120140000).
    if public.purchase_list_on_order_only_internal_v1(NEW.tenant_id, NEW.id) then
      return NEW;
    end if;

    -- Get supplier info
    select s.id, s.name into v_supplier_id, v_supplier_name
    from suppliers s
    where s.tenant_id = NEW.tenant_id
    and s.is_active = true
    order by s.created_at asc
    limit 1;

    -- Calculate rotation KPI (sales per day over last 30 days)
    -- NOTE: sales_invoices stores items in JSONB 'items' column, not a separate table
    -- Use text comparison to avoid UUID casting errors with null/empty product_ids
    select
      coalesce(sum((item->>'quantity')::numeric), 0)::numeric / 30.0
    into v_avg_daily_consumption
    from sales_invoices si,
         jsonb_array_elements(si.items) as item
    where item->>'product_id' = NEW.id::text
    and si.tenant_id = NEW.tenant_id
    and si.date >= now() - interval '30 days'
    and si.status in ('confirmed', 'paid');

    v_rotation_kpi := coalesce(v_avg_daily_consumption * 100, 0);

    -- Days since last purchase
    -- NOTE: purchase_invoices stores items in JSONB 'items' column
    -- Use text comparison to avoid UUID casting errors with null/empty product_ids
    select extract(day from now() - max(pi.date))::integer
    into v_days_since_last_purchase
    from purchase_invoices pi,
         jsonb_array_elements(pi.items) as item
    where item->>'product_id' = NEW.id::text
    and pi.tenant_id = NEW.tenant_id;

    v_days_since_last_purchase := coalesce(v_days_since_last_purchase, 999);

    -- Lead time (use 7 days default)
    v_lead_time_days := 7;

    -- Calculate suggested quantity
    v_suggested_qty := greatest(
      NEW.max_stock_level - v_current_stock,
      ceil(coalesce(v_avg_daily_consumption, 0.1) * v_lead_time_days * 1.5)::integer,
      1
    );

    -- Calculate priority (0-100 scale)
    v_priority := least(100, greatest(0,
      (case when v_current_stock = 0 then 50 else 0 end) +
      (case when v_current_stock <= NEW.min_stock_level * 0.5 then 25 else 0 end) +
      least(v_rotation_kpi, 25)
    ));

    -- Estimate stockout date
    if v_avg_daily_consumption > 0 then
      v_estimated_stockout_date := now() + (v_current_stock / v_avg_daily_consumption) * interval '1 day';
    end if;

    -- Insert into purchase list with CORRECT column name: suggested_quantity
    insert into smart_purchase_list (
      tenant_id,
      product_id,
      product_name,
      product_sku,
      supplier_id,
      supplier_name,
      suggested_quantity,  -- FIXED: was suggested_qty
      status,
      priority,
      rotation_kpi,
      days_since_last_purchase,
      current_stock,
      min_stock_level,
      avg_daily_consumption,
      lead_time_days,
      estimated_stockout_date,
      notes,
      added_date
    ) values (
      NEW.tenant_id,
      NEW.id,
      NEW.name,
      NEW.sku,
      v_supplier_id,
      v_supplier_name,
      v_suggested_qty,
      'pending',
      v_priority,
      v_rotation_kpi,
      v_days_since_last_purchase,
      v_current_stock,
      NEW.min_stock_level,
      v_avg_daily_consumption,
      v_lead_time_days,
      v_estimated_stockout_date,
      'Auto-added: stock at or below minimum level',
      now()
    );

    raise notice '✅ Auto-added product % (%) to purchase list with priority %', NEW.name, NEW.sku, v_priority;
  end if;

  return NEW;
end;
$function$;

-- Adopción: partida de cada producto con movimientos, tarjeta de todos y el
-- promedio a la ficha en una sola sentencia (un solo aviso a las apps).
do $$
declare
  v_tenant record;
begin
  for v_tenant in
    select distinct m.tenant_id from public.stock_movements m
  loop
    perform private.product_cost_ledger_rebuild_v1(
      v_tenant.tenant_id,
      array(
        select distinct m.product_id
          from public.stock_movements m
         where m.tenant_id = v_tenant.tenant_id
      ),
      false
    );
  end loop;
end;
$$;

set local vinabike.cost_ledger_sync = 'on';
update public.products p
   set cost = round(last_row.average_cost_after, 2)
  from (
    select distinct on (l.root_product_id)
           l.root_product_id, l.tenant_id, l.average_cost_after
      from public.product_cost_ledger l
     order by l.root_product_id, l.seq desc
  ) last_row
 where p.id = last_row.root_product_id
   and p.tenant_id = last_row.tenant_id
   and p.cost is distinct from round(last_row.average_cost_after, 2);
set local vinabike.cost_ledger_sync = '';

commit;
