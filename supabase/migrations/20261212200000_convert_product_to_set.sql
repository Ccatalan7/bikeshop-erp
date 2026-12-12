-- Convertir una ficha en juego (2026-12-12).
--
-- El dueño: «debería existir la función dentro del formulario de un producto
-- de poder transformarlo a set… si hay 3 unidades de un producto viejo que
-- pretendía ser un set… que dé la opción de transformarlo de una forma
-- guiada y fácil, y que haga toda la transformación contable y todo, que
-- sanee todo». R-76: `save_product_set_aggregate` rechaza una ficha que ya
-- existe y no es juego, y una con stock. Con el TX50 el coworker armó el
-- juego 23325 al lado y la ficha vieja quedó inactiva con sus 4 unidades
-- ($35.960): el juego vendía 0. Lienzo aprobado el mismo día: «Convertir un
-- producto en juego».
--
-- Un comando, dos caminos (`convert_product_to_set_v1`):
--   * build_here: la ficha pasa a ser el juego. Mismo id, código, fotos,
--     página web y su historia de compras y ventas. Sus piezas nacen en el
--     mismo paso y reciben las unidades: n juegos son n × (cantidad por
--     juego) de cada pieza.
--   * join_existing: la ficha entrega sus unidades a las piezas de un juego
--     que ya existe y queda unida a él como en «Unir»: archivada, con su
--     dirección web, sus códigos y sus códigos de proveedor en el juego.
--
-- La plata: un traspaso a costo, sin asiento. La ficha sale a su costo
-- promedio y cada pieza entra con su parte de ese costo, que queda en
-- `product_set_conversion_lines` y la tarjeta lee como lee la línea de una
-- compra. El reparto suma exacto: el resto va a la pieza de menor cantidad
-- por juego (la última si empatan). 1105 no se mueve porque el valor no sale
-- de la bodega.
--
-- Lo que llega después tampoco choca:
--   * a una ficha que ahora es juego (la anulación de una venta o de una
--     compra de antes de convertirla): `restore_sales_invoice_inventory` y
--     `restore_purchase_invoice_inventory` reparten entre sus piezas lo que
--     vuelve a un juego. Antes chocaba con «el juego no guarda stock» y
--     trababa la anulación;
--   * a una ficha unida a un juego: pasa a sus piezas al confirmar
--     (`product_merge_sweep_v1`), como pasa a la que quedó en una unión.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

create table if not exists public.product_set_conversions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  mode text not null check (mode in ('build_here', 'join_existing')),
  source_product_id uuid not null references public.products(id),
  set_product_id uuid not null references public.products(id),
  sets_moved integer not null default 0,
  set_unit_cost numeric(14,4),
  value_moved numeric(16,2) not null default 0,
  identity jsonb not null default '{}'::jsonb,
  result jsonb not null default '{}'::jsonb,
  operation_id uuid,
  operation_key text not null,
  actor_id uuid,
  created_at timestamptz not null default clock_timestamp(),
  unique (tenant_id, operation_key)
);

create index if not exists product_set_conversions_source_idx
  on public.product_set_conversions (tenant_id, source_product_id);

comment on table public.product_set_conversions is
  'Cada ficha convertida en juego: armado en la misma ficha (build_here) o unida a un juego que ya existía (join_existing), cuántos juegos pasaron a sus piezas, a qué costo y lo que pasó de su identidad al juego.';

create table if not exists public.product_set_conversion_lines (
  conversion_id uuid not null references public.product_set_conversions(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  piece_product_id uuid not null references public.products(id),
  quantity_in_set integer not null check (quantity_in_set > 0),
  units integer not null,
  unit_cost numeric(14,4) not null check (unit_cost >= 0),
  created_piece boolean not null default false,
  primary key (conversion_id, piece_product_id)
);

create index if not exists product_set_conversion_lines_piece_idx
  on public.product_set_conversion_lines (tenant_id, piece_product_id);

comment on table public.product_set_conversion_lines is
  'Lo que recibió cada pieza en una conversión a juego: unidades y costo unitario. La tarjeta de costo valoriza con esto la entrada product_set_conversion de la pieza.';

alter table public.product_set_conversions enable row level security;
alter table public.product_set_conversion_lines enable row level security;
revoke all on public.product_set_conversions from public, anon, authenticated;
revoke all on public.product_set_conversion_lines from public, anon, authenticated;

-- Reparte el costo de un juego entre sus piezas. p_pieces: arreglo en orden
-- de objetos con quantity_in_set y cost_ratio (se conservan los demás
-- campos). Devuelve el mismo arreglo con cost_ratio normalizado y unit_cost a
-- 4 decimales. La suma de quantity_in_set × unit_cost es p_set_cost: el resto
-- va a la pieza de menor cantidad por juego (la última si empatan). Sin
-- porcentajes, a partes iguales por pieza.
create or replace function private.product_set_cost_split_v1(
  p_set_cost numeric,
  p_pieces jsonb
)
returns jsonb
language plpgsql
immutable
set search_path = public, pg_temp
as $$
declare
  v_count integer := case when jsonb_typeof(p_pieces) = 'array'
                          then jsonb_array_length(p_pieces) else 0 end;
  v_cost numeric := greatest(coalesce(p_set_cost, 0), 0);
  v_sum numeric := 0;
  v_rest integer := 0;
  v_rest_qty integer;
  v_qty integer;
  v_ratio numeric;
  v_unit numeric;
  v_assigned numeric := 0;
  v_piece jsonb;
  v_result jsonb := '[]'::jsonb;
  v_units numeric[] := '{}'::numeric[];
  v_ratios numeric[] := '{}'::numeric[];
  v_qtys integer[] := '{}'::integer[];
  i integer;
begin
  if v_count = 0 then
    return '[]'::jsonb;
  end if;

  for i in 0 .. v_count - 1 loop
    v_piece := p_pieces -> i;
    v_qty := greatest(coalesce(nullif(v_piece->>'quantity_in_set', '')::integer, 1), 1);
    v_ratio := greatest(coalesce(nullif(v_piece->>'cost_ratio', '')::numeric, 0), 0);
    v_qtys := v_qtys || v_qty;
    v_ratios := v_ratios || v_ratio;
    v_sum := v_sum + v_ratio;
    if v_rest_qty is null or v_qty <= v_rest_qty then
      v_rest_qty := v_qty;
      v_rest := i + 1;
    end if;
  end loop;

  for i in 1 .. v_count loop
    v_ratios[i] := case when v_sum > 0 then v_ratios[i] / v_sum else 1.0 / v_count end;
  end loop;

  for i in 1 .. v_count loop
    if i <> v_rest then
      v_unit := round(v_cost * v_ratios[i] / v_qtys[i], 4);
      v_assigned := v_assigned + v_unit * v_qtys[i];
    else
      v_unit := null;
    end if;
    v_units := v_units || v_unit;
  end loop;
  v_units[v_rest] := greatest(round((v_cost - v_assigned) / v_qtys[v_rest], 4), 0);

  for i in 1 .. v_count loop
    v_result := v_result || jsonb_build_array(
      (p_pieces -> (i - 1)) || jsonb_build_object(
        'quantity_in_set', v_qtys[i],
        'cost_ratio', round(v_ratios[i], 4),
        'unit_cost', v_units[i]
      )
    );
  end loop;
  return v_result;
end;
$$;

-- Costo promedio vigente de una ficha: el de su tarjeta; si no tiene, el
-- anotado en la ficha.
create or replace function private.product_current_average_cost_v1(
  p_tenant_id uuid,
  p_product_id uuid
)
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (select l.average_cost_after
       from public.product_cost_ledger l
      where l.tenant_id = p_tenant_id
        and l.root_product_id = coalesce(p.merged_into_product_id, p.id)
      order by l.seq desc
      limit 1),
    p.cost,
    0
  )
  from public.products p
  where p.tenant_id = p_tenant_id
    and p.id = p_product_id
$$;

-- Por qué esta ficha no se puede convertir (o unir a p_set_id). null = se
-- puede.
create or replace function private.product_set_conversion_blocker_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_set_id uuid
)
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_product public.products%rowtype;
  v_set public.products%rowtype;
  v_parent_sku text;
begin
  select * into v_product
    from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_product_id;
  if v_product.id is null then
    return 'La ficha no existe';
  end if;
  if coalesce(v_product.is_set, false) then
    return 'Ya es un juego';
  end if;
  if v_product.parent_set_id is not null then
    select p.sku into v_parent_sku
      from public.products p
     where p.tenant_id = p_tenant_id and p.id = v_product.parent_set_id;
    return format('Es pieza del juego %s', coalesce(v_parent_sku, ''));
  end if;
  if v_product.merged_into_product_id is not null then
    return 'Está unida a otra ficha';
  end if;
  if not private.product_cost_tracked_v1(v_product)
     or coalesce(v_product.purchase_treatment, 'inventory') <> 'inventory' then
    return 'No lleva stock (servicio o consumible)';
  end if;
  if exists (
       select 1 from public.online_order_inventory_reservations r
        where r.tenant_id = p_tenant_id and r.product_id = v_product.id
          and r.state = 'active' and r.expires_at > clock_timestamp()
     ) or exists (
       select 1 from public.workshop_inventory_commitments c
        where c.tenant_id = p_tenant_id and c.product_id = v_product.id
          and c.state = 'active'
     ) then
    return 'Tiene unidades apartadas para un pedido o un trabajo';
  end if;

  if p_set_id is not null then
    select * into v_set
      from public.products p
     where p.tenant_id = p_tenant_id and p.id = p_set_id;
    if v_set.id is null then
      return 'El juego no existe';
    end if;
    if v_set.id = v_product.id then
      return 'Elija otro juego';
    end if;
    if not coalesce(v_set.is_set, false) then
      return format('%s no es un juego', v_set.sku);
    end if;
    if v_set.merged_into_product_id is not null then
      return format('%s está unido a otra ficha', v_set.sku);
    end if;
    if not exists (
      select 1 from public.product_set_components c
       where c.tenant_id = p_tenant_id and c.set_product_id = v_set.id
    ) then
      return format('El juego %s no tiene piezas', v_set.sku);
    end if;
  end if;

  return null;
end;
$$;

-- Saca todo el stock de una ficha hacia un juego dentro de una operación de
-- inventario ya abierta: deja la ficha en cero (si p_update_stock) y anota su
-- salida. La entrada a las piezas la hace product_set_pieces_receive_v1.
create or replace function private.product_set_source_release_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_quantity integer,
  p_stock_before integer,
  p_conversion_id uuid,
  p_operation_id uuid,
  p_reference text,
  p_actor_id uuid,
  p_note text,
  p_update_stock boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_prev_operation text := coalesce(current_setting('app.inventory_operation_id', true), '');
  v_prev_skip text := coalesce(current_setting('app.skip_stock_adjustment_trigger', true), '');
  v_prev_document_type text := coalesce(current_setting('app.inventory_source_document_type', true), '');
  v_prev_document_id text := coalesce(current_setting('app.inventory_source_document_id', true), '');
  v_now timestamptz := clock_timestamp();
begin
  if coalesce(p_quantity, 0) = 0 then
    return;
  end if;

  perform set_config('app.inventory_operation_id', p_operation_id::text, true);
  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
  perform set_config('app.inventory_source_document_type', 'product_set_conversion', true);
  perform set_config('app.inventory_source_document_id', coalesce(p_conversion_id::text, ''), true);

  if p_update_stock then
    update public.products
       set inventory_qty = p_stock_before - p_quantity,
           stock_quantity = p_stock_before - p_quantity,
           updated_at = v_now
     where tenant_id = p_tenant_id and id = p_product_id;
  end if;

  insert into public.stock_movements (
    tenant_id, product_id, type, movement_type, quantity, reference, notes,
    date, created_at, updated_at, operation_id, source_document_type,
    source_document_id, created_by, stock_before, stock_after
  ) values (
    p_tenant_id, p_product_id, case when p_quantity > 0 then 'OUT' else 'IN' end,
    'product_set_conversion', -p_quantity, p_reference, p_note,
    v_now, v_now, v_now, p_operation_id, 'product_set_conversion', p_conversion_id,
    p_actor_id, p_stock_before, p_stock_before - p_quantity
  );

  perform set_config('app.inventory_operation_id', v_prev_operation, true);
  perform set_config('app.skip_stock_adjustment_trigger', v_prev_skip, true);
  perform set_config('app.inventory_source_document_type', v_prev_document_type, true);
  perform set_config('app.inventory_source_document_id', v_prev_document_id, true);
end;
$$;

-- p_sets juegos entran a las piezas de p_set_id: p_sets × cantidad por juego
-- de cada una, en una operación de inventario ya abierta. Con p_conversion_id
-- la tarjeta de cada pieza toma su costo de product_set_conversion_lines.
-- Devuelve lo que recibió cada pieza.
create or replace function private.product_set_pieces_receive_v1(
  p_tenant_id uuid,
  p_set_id uuid,
  p_sets integer,
  p_conversion_id uuid,
  p_operation_id uuid,
  p_reference text,
  p_actor_id uuid,
  p_note text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_piece record;
  v_units integer;
  v_before integer;
  v_after integer;
  v_moved jsonb := '[]'::jsonb;
  v_prev_operation text := coalesce(current_setting('app.inventory_operation_id', true), '');
  v_prev_skip text := coalesce(current_setting('app.skip_stock_adjustment_trigger', true), '');
  v_prev_document_type text := coalesce(current_setting('app.inventory_source_document_type', true), '');
  v_prev_document_id text := coalesce(current_setting('app.inventory_source_document_id', true), '');
  v_now timestamptz;
begin
  if coalesce(p_sets, 0) = 0 then
    return '[]'::jsonb;
  end if;

  perform set_config('app.inventory_operation_id', p_operation_id::text, true);
  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
  perform set_config('app.inventory_source_document_type', 'product_set_conversion', true);
  perform set_config('app.inventory_source_document_id', coalesce(p_conversion_id::text, ''), true);

  for v_piece in
    select c.component_product_id as id, c.quantity_in_set, p.sku,
           coalesce(p.stock_quantity, p.inventory_qty, 0)::integer as stock
      from public.product_set_components c
      join public.products p
        on p.tenant_id = c.tenant_id and p.id = c.component_product_id
     where c.tenant_id = p_tenant_id
       and c.set_product_id = p_set_id
     order by c.component_position, c.component_product_id
       for update of p
  loop
    v_now := clock_timestamp();
    v_units := p_sets * v_piece.quantity_in_set;
    v_before := v_piece.stock;
    v_after := v_before + v_units;

    update public.products
       set inventory_qty = v_after, stock_quantity = v_after, updated_at = v_now
     where tenant_id = p_tenant_id and id = v_piece.id;

    insert into public.stock_movements (
      tenant_id, product_id, type, movement_type, quantity, reference, notes,
      date, created_at, updated_at, operation_id, source_document_type,
      source_document_id, created_by, stock_before, stock_after
    ) values (
      p_tenant_id, v_piece.id, case when v_units > 0 then 'IN' else 'OUT' end,
      'product_set_conversion', v_units, p_reference, p_note,
      v_now, v_now, v_now, p_operation_id, 'product_set_conversion', p_conversion_id,
      p_actor_id, v_before, v_after
    );

    v_moved := v_moved || jsonb_build_array(jsonb_build_object(
      'product_id', v_piece.id, 'sku', v_piece.sku, 'units', v_units,
      'stock_before', v_before, 'stock_after', v_after
    ));
  end loop;

  perform set_config('app.inventory_operation_id', v_prev_operation, true);
  perform set_config('app.skip_stock_adjustment_trigger', v_prev_skip, true);
  perform set_config('app.inventory_source_document_type', v_prev_document_type, true);
  perform set_config('app.inventory_source_document_id', v_prev_document_id, true);
  return v_moved;
end;
$$;

-- La ficha queda unida al juego como en «Unir» (merge_products_internal_v1):
-- archivada y apuntando a él; sus códigos, direcciones web, códigos de
-- proveedor, resolución de variantes, destacado, términos «a pedido» y lugar
-- en un modelo pasan al juego. No usa product_merges porque «Separar» le
-- devolvería stock a un juego, que no guarda stock: lo que pasó queda en
-- product_set_conversions.identity.
create or replace function private.product_set_join_identity_v1(
  p_tenant_id uuid,
  p_actor_id uuid,
  p_set_id uuid,
  p_product_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_set public.products%rowtype;
  v_codes text[];
  v_repointed jsonb := '[]'::jsonb;
  v_url_moves jsonb := '[]'::jsonb;
  v_url_added jsonb := '[]'::jsonb;
  v_supplier_moves jsonb := '[]'::jsonb;
  v_edge_moves jsonb := '[]'::jsonb;
  v_featured_before jsonb := '[]'::jsonb;
  v_on_order_from uuid;
  v_model_before jsonb := '[]'::jsonb;
  v_model_moved_from uuid;
  v_keep uuid;
begin
  select * into v_set
    from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_set_id;

  with old as (
    select p.id, p.merged_into_product_id as from_id
      from public.products p
     where p.tenant_id = p_tenant_id
       and p.merged_into_product_id = p_product_id
  ), moved as (
    update public.products p
       set merged_into_product_id = p_set_id, updated_at = clock_timestamp()
      from old
     where p.id = old.id
    returning p.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb)
    into v_repointed
    from moved;

  update public.products p
     set merged_into_product_id = p_set_id,
         merged_at = clock_timestamp(),
         is_active = false,
         updated_at = clock_timestamp()
   where p.tenant_id = p_tenant_id
     and p.id = p_product_id;

  -- Sus códigos identifican al juego. Un código sin dígitos (texto tecleado
  -- en el campo, como el «man» del código de barras de la ficha vieja del
  -- TX50) o puro cero (el «0» con que se libera un código) no identifica
  -- nada: de 1.869 fichas sólo un código no tenía dígitos (2026-12-12).
  select coalesce(array_agg(distinct code order by code), '{}'::text[]) into v_codes
    from (
      select btrim(c) as code
        from public.products p
       cross join lateral unnest(
         array[p.sku, p.barcode, p.gtin] || coalesce(p.alternate_codes, '{}'::text[])
       ) c
       where p.tenant_id = p_tenant_id
         and p.merged_into_product_id = p_set_id
    ) codes
   where code is not null
     and code ~ '[0-9]'
     and code !~ '^0+$'
     and code is distinct from btrim(coalesce(v_set.sku, ''))
     and code is distinct from btrim(coalesce(v_set.barcode, ''))
     and code is distinct from btrim(coalesce(v_set.gtin, ''));

  update public.products p
     set alternate_codes = array(
           select distinct c
             from unnest(coalesce(p.alternate_codes, '{}'::text[]) || v_codes) c
            where c is not null and c <> ''
            order by c
         ),
         updated_at = clock_timestamp()
   where p.tenant_id = p_tenant_id
     and p.id = p_set_id
     and cardinality(v_codes) > 0;

  with old as (
    select a.id, a.product_id as from_id
      from public.product_url_aliases a
     where a.tenant_id = p_tenant_id
       and a.product_id = p_product_id
  ), moved as (
    update public.product_url_aliases a
       set product_id = p_set_id, last_seen_at = now()
      from old
     where a.id = old.id
    returning a.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb)
    into v_url_moves
    from moved;

  with candidates as (
    select p.id as from_id,
           public.product_public_url_path(p.name, p.website_name, p.sku, p.id) as alias_path
      from public.products p
     where p.tenant_id = p_tenant_id
       and p.id = p_product_id
  ), inserted as (
    insert into public.product_url_aliases (tenant_id, product_id, alias_path, source)
    select p_tenant_id, p_set_id, c.alias_path, 'merged_product'
      from candidates c
     where c.alias_path like '/%'
       and c.alias_path is distinct from public.product_public_url_path(
         v_set.name, v_set.website_name, v_set.sku, v_set.id
       )
    on conflict (tenant_id, alias_path) do nothing
    returning id, alias_path
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'from', c.from_id)), '[]'::jsonb)
    into v_url_added
    from inserted i
    join candidates c on c.alias_path = i.alias_path;

  with old as (
    select a.id, a.product_id as from_id
      from public.supplier_product_aliases a
     where a.tenant_id = p_tenant_id
       and a.product_id = p_product_id
  ), moved as (
    update public.supplier_product_aliases a
       set product_id = p_set_id, updated_at = clock_timestamp(),
           updated_by = coalesce(p_actor_id, a.updated_by)
      from old
     where a.id = old.id
    returning a.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb)
    into v_supplier_moves
    from moved;

  with old as (
    select e.id, e.product_id as from_id
      from public.supplier_variant_resolution_edges e
     where e.tenant_id = p_tenant_id
       and e.product_id = p_product_id
  ), moved as (
    update public.supplier_variant_resolution_edges e
       set product_id = p_set_id
      from old
     where e.id = old.id
    returning e.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb)
    into v_edge_moves
    from moved;

  select coalesce(jsonb_agg(to_jsonb(f)), '[]'::jsonb) into v_featured_before
    from public.featured_products f
   where f.tenant_id = p_tenant_id and f.product_id = p_product_id;

  if exists (select 1 from public.featured_products f
              where f.tenant_id = p_tenant_id and f.product_id = p_set_id) then
    delete from public.featured_products f
     where f.tenant_id = p_tenant_id and f.product_id = p_product_id;
  else
    select f.id into v_keep
      from public.featured_products f
     where f.tenant_id = p_tenant_id and f.product_id = p_product_id
     order by f.order_index nulls last, f.created_at
     limit 1;
    if v_keep is not null then
      update public.featured_products f set product_id = p_set_id
       where f.id = v_keep;
      delete from public.featured_products f
       where f.tenant_id = p_tenant_id and f.product_id = p_product_id;
    end if;
  end if;

  if not exists (select 1 from public.product_on_order_terms t
                  where t.product_id = p_set_id) then
    select t.product_id into v_on_order_from
      from public.product_on_order_terms t
     where t.tenant_id = p_tenant_id and t.product_id = p_product_id
     limit 1;
    if v_on_order_from is not null then
      update public.product_on_order_terms t
         set product_id = p_set_id
       where t.product_id = v_on_order_from;
    end if;
  end if;

  select coalesce(jsonb_agg(to_jsonb(mm)), '[]'::jsonb) into v_model_before
    from public.product_model_members mm
   where mm.tenant_id = p_tenant_id and mm.product_id = p_product_id;

  if not exists (select 1 from public.product_model_members mm
                  where mm.product_id = p_set_id)
     and exists (select 1 from public.product_model_members mm
                  where mm.tenant_id = p_tenant_id and mm.product_id = p_product_id) then
    v_model_moved_from := p_product_id;
    update public.product_model_members mm
       set product_id = p_set_id
     where mm.tenant_id = p_tenant_id and mm.product_id = p_product_id;
  end if;
  delete from public.product_model_members mm
   where mm.tenant_id = p_tenant_id and mm.product_id = p_product_id;

  delete from public.smart_purchase_list s
   where s.tenant_id = p_tenant_id
     and s.product_id = p_product_id
     and s.status = 'pending';

  return jsonb_build_object(
    'codes_added', to_jsonb(v_codes),
    'repointed', v_repointed,
    'url_alias_moves', v_url_moves,
    'url_alias_added', v_url_added,
    'supplier_alias_moves', v_supplier_moves,
    'variant_edge_moves', v_edge_moves,
    'featured_before', v_featured_before,
    'on_order_from', v_on_order_from,
    'model_before', v_model_before,
    'model_moved_from', v_model_moved_from
  );
end;
$$;

-- Lo que la pantalla de un juego muestra de él y de sus piezas.
create or replace function private.product_set_card_v1(
  p_tenant_id uuid,
  p_set_id uuid
)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'id', s.id,
    'sku', s.sku,
    'name', s.name,
    'brand', s.brand,
    'model', s.model,
    'supplier_name', s.supplier_name,
    'image_url', coalesce(s.image_url_optimized, s.image_url),
    'is_active', s.is_active,
    'set_type', s.set_type,
    'cost', s.cost,
    'price', s.price,
    'created_at', s.created_at,
    'full_sets', public.get_full_sets_count(s.id),
    'pieces', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id,
               'sku', p.sku,
               'name', p.name,
               'label', c.component_label,
               'position', c.component_position,
               'quantity_in_set', c.quantity_in_set,
               'stock', coalesce(p.stock_quantity, p.inventory_qty, 0),
               'cost', p.cost,
               'price', p.price,
               'cost_ratio', c.cost_ratio,
               'price_ratio', c.price_ratio
             ) order by c.component_position)
        from public.product_set_components c
        join public.products p
          on p.tenant_id = c.tenant_id and p.id = c.component_product_id
       where c.tenant_id = p_tenant_id
         and c.set_product_id = s.id
    ), '[]'::jsonb)
  )
  from public.products s
  where s.tenant_id = p_tenant_id
    and s.id = p_set_id
$$;

-- Las piezas de un juego que ya existe con su parte del costo de la ficha:
-- los porcentajes de costo del juego; si no tiene, en proporción al costo de
-- cada pieza; si tampoco, a partes iguales.
create or replace function private.product_set_join_split_v1(
  p_tenant_id uuid,
  p_set_id uuid,
  p_set_cost numeric
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_pieces jsonb;
  v_ratio_sum numeric;
  v_cost_sum numeric;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
           'product_id', p.id,
           'sku', p.sku,
           'name', p.name,
           'label', c.component_label,
           'quantity_in_set', c.quantity_in_set,
           'stock', coalesce(p.stock_quantity, p.inventory_qty, 0),
           'piece_cost', coalesce(p.cost, 0),
           'cost_ratio', c.cost_ratio
         ) order by c.component_position), '[]'::jsonb),
         coalesce(sum(coalesce(c.cost_ratio, 0)), 0),
         coalesce(sum(coalesce(p.cost, 0) * c.quantity_in_set), 0)
    into v_pieces, v_ratio_sum, v_cost_sum
    from public.product_set_components c
    join public.products p
      on p.tenant_id = c.tenant_id and p.id = c.component_product_id
   where c.tenant_id = p_tenant_id
     and c.set_product_id = p_set_id;

  if v_ratio_sum <= 0 and v_cost_sum > 0 then
    select coalesce(jsonb_agg(piece || jsonb_build_object(
             'cost_ratio', (piece->>'piece_cost')::numeric
                           * (piece->>'quantity_in_set')::integer / v_cost_sum
           ) order by ordinality), '[]'::jsonb)
      into v_pieces
      from jsonb_array_elements(v_pieces) with ordinality as e(piece, ordinality);
  end if;

  return private.product_set_cost_split_v1(p_set_cost, v_pieces);
end;
$$;

-- Lo que la pantalla «Convertir en juego» muestra antes de confirmar. Con
-- p_set_id, cómo quedarían las piezas de ese juego; con p_pieces (armar en la
-- ficha), el reparto del borrador y qué códigos ya están en uso; con p_query,
-- los juegos que lo contienen en su nombre o código. Sin p_query propone los
-- juegos que se parecen a la ficha.
create or replace function private.product_set_conversion_preview_internal_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_set_id uuid,
  p_pieces jsonb,
  p_query text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_product public.products%rowtype;
  v_cost numeric;
  v_stock integer;
  v_name text;
  v_query text := nullif(btrim(coalesce(p_query, '')), '');
  v_candidates jsonb;
  v_selected jsonb;
  v_draft jsonb;
  v_conflicts jsonb;
  v_last_purchase jsonb;
  v_history jsonb;
begin
  select * into v_product
    from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_product_id;
  if v_product.id is null then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;

  v_cost := private.product_current_average_cost_v1(p_tenant_id, p_product_id);
  v_stock := coalesce(v_product.stock_quantity, v_product.inventory_qty, 0);
  v_name := lower(public.unaccent(coalesce(v_product.name, '')));

  select jsonb_build_object(
           'invoice_number', pi.invoice_number,
           'supplier_name', pi.supplier_name,
           'date', pi.date
         )
    into v_last_purchase
    from public.purchase_invoice_lines l
    join public.purchase_invoices pi
      on pi.tenant_id = l.tenant_id and pi.id = l.purchase_invoice_id
   where l.tenant_id = p_tenant_id
     and l.product_id = p_product_id
     and pi.status not in ('draft', 'cancelled')
   order by pi.date desc, pi.created_at desc
   limit 1;

  select jsonb_build_object(
           'sales', count(*) filter (where m.movement_type in ('sale', 'sales_invoice')),
           'purchases', count(*) filter (where m.movement_type in ('purchase_invoice', 'purchase_receipt')),
           'movements', count(*)
         )
    into v_history
    from public.stock_movements m
   where m.tenant_id = p_tenant_id
     and m.product_id = p_product_id;

  select coalesce(jsonb_agg(private.product_set_card_v1(p_tenant_id, ranked.id)
                              || jsonb_build_object(
                                   'similarity', round(ranked.score::numeric, 3),
                                   'same_name', ranked.same_name
                                 )
                            order by ranked.score desc, ranked.created_at desc), '[]'::jsonb)
    into v_candidates
    from (
      select s.id, s.created_at,
             lower(public.unaccent(coalesce(s.name, ''))) = v_name as same_name,
             case
               when v_query is not null then 1.0
               else greatest(
                 public.similarity(lower(public.unaccent(coalesce(s.name, ''))), v_name),
                 case when nullif(btrim(coalesce(v_product.model, '')), '') is not null
                       and lower(coalesce(s.model, '')) = lower(v_product.model)
                       and lower(coalesce(s.brand, '')) = lower(coalesce(v_product.brand, ''))
                      then 0.6 else 0 end
               )
             end as score
        from public.products s
       where s.tenant_id = p_tenant_id
         and coalesce(s.is_set, false)
         and s.merged_into_product_id is null
         and s.id <> p_product_id
         and exists (
           select 1 from public.product_set_components c
            where c.tenant_id = p_tenant_id and c.set_product_id = s.id
         )
         and (
           (v_query is not null and (
              lower(public.unaccent(coalesce(s.name, ''))) like '%' || lower(public.unaccent(v_query)) || '%'
              or lower(s.sku) like '%' || lower(v_query) || '%'
           ))
           or (v_query is null and (
              public.similarity(lower(public.unaccent(coalesce(s.name, ''))), v_name) >= 0.45
              or (nullif(btrim(coalesce(v_product.model, '')), '') is not null
                  and lower(coalesce(s.model, '')) = lower(v_product.model)
                  and lower(coalesce(s.brand, '')) = lower(coalesce(v_product.brand, '')))
           ))
         )
       order by score desc, s.created_at desc
       limit case when v_query is null then 5 else 8 end
    ) ranked;

  if p_set_id is not null then
    v_selected := private.product_set_card_v1(p_tenant_id, p_set_id);
    if v_selected is not null then
      v_selected := v_selected || jsonb_build_object(
        'blocker', private.product_set_conversion_blocker_v1(p_tenant_id, p_product_id, p_set_id),
        'split', private.product_set_join_split_v1(p_tenant_id, p_set_id, v_cost)
      );
    end if;
  end if;

  if jsonb_typeof(p_pieces) = 'array' and jsonb_array_length(p_pieces) > 0 then
    v_draft := private.product_set_cost_split_v1(v_cost, p_pieces);
    -- products_sku_key es un índice único global: el código no puede estar en
    -- ninguna otra ficha, de ningún taller.
    select coalesce(jsonb_agg(distinct btrim(piece->>'sku')), '[]'::jsonb)
      into v_conflicts
      from jsonb_array_elements(p_pieces) piece
     where nullif(btrim(piece->>'sku'), '') is not null
       and exists (select 1 from public.products p where p.sku = btrim(piece->>'sku'));
  end if;

  return jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_product.id,
      'sku', v_product.sku,
      'name', v_product.name,
      'brand', v_product.brand,
      'model', v_product.model,
      'supplier_name', v_product.supplier_name,
      'image_url', coalesce(v_product.image_url_optimized, v_product.image_url),
      'stock', v_stock,
      'average_cost', round(v_cost, 4),
      'cost', v_product.cost,
      'price', v_product.price,
      'website_price', v_product.website_price,
      'is_active', v_product.is_active,
      'is_published', v_product.is_published,
      'set_type', v_product.set_type,
      'updated_at', v_product.updated_at,
      'url_path', public.product_public_url_path(
        v_product.name, v_product.website_name, v_product.sku, v_product.id
      )
    ),
    'blocker', private.product_set_conversion_blocker_v1(p_tenant_id, p_product_id, null),
    'value', round(v_stock * v_cost, 2),
    'last_purchase', v_last_purchase,
    'history', v_history,
    'candidates', v_candidates,
    'selected_set', v_selected,
    'draft', v_draft,
    'sku_conflicts', coalesce(v_conflicts, '[]'::jsonb)
  );
end;
$$;

create or replace function public.product_set_conversion_preview_v1(
  p_product_id uuid,
  p_set_id uuid default null,
  p_pieces jsonb default null,
  p_query text default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  return private.product_set_conversion_preview_internal_v1(
    v_tenant_id, p_product_id, p_set_id, p_pieces, p_query
  );
end;
$$;

-- Convierte la ficha en juego. El cuerpo vive aquí para que la app y una
-- corrida del agente hagan lo mismo; la app entra por convert_product_to_set_v1.
--
-- p_mode 'build_here': p_pieces es un arreglo en orden de
--   {label, name, sku, quantity_in_set, cost_ratio, price, price_ratio}.
--   El costo de cada pieza sale del costo promedio de la ficha y cost_ratio;
--   el precio, de price o, si no viene, del precio de la ficha y price_ratio.
-- p_mode 'join_existing': p_set_id es el juego; sus piezas y sus porcentajes
--   no cambian.
create or replace function private.convert_product_to_set_internal_v1(
  p_tenant_id uuid,
  p_actor_id uuid,
  p_product_id uuid,
  p_mode text,
  p_set_id uuid,
  p_set_type text,
  p_pieces jsonb,
  p_expected_updated_at timestamptz,
  p_operation_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_mode text := lower(btrim(coalesce(p_mode, '')));
  v_key text;
  v_existing public.product_set_conversions%rowtype;
  v_conversion_id uuid := gen_random_uuid();
  v_product public.products%rowtype;
  v_set public.products%rowtype;
  v_set_id uuid;
  v_blocker text;
  v_cost numeric;
  v_stock integer;
  v_split jsonb;
  v_piece jsonb;
  v_piece_id uuid;
  v_label text;
  v_name text;
  v_sku text;
  v_qty integer;
  v_price numeric;
  v_price_ratio numeric;
  v_price_ratio_sum numeric := 0;
  v_count integer;
  v_position integer;
  v_operation_id uuid;
  v_before jsonb;
  v_received jsonb := '[]'::jsonb;
  v_identity jsonb := '{}'::jsonb;
  v_piece_ids uuid[] := '{}'::uuid[];
  v_value_in numeric;
  v_result jsonb;
  v_previous_writer text := coalesce(current_setting('app.product_set_composition_writer', true), '');
  v_prev_operation text := coalesce(current_setting('app.inventory_operation_id', true), '');
  v_prev_skip text := coalesce(current_setting('app.skip_stock_adjustment_trigger', true), '');
  v_prev_document_type text := coalesce(current_setting('app.inventory_source_document_type', true), '');
  v_prev_document_id text := coalesce(current_setting('app.inventory_source_document_id', true), '');
  v_note text;
  v_reference text;
begin
  if p_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  if p_product_id is null then
    raise exception 'Elija la ficha que se convierte' using errcode = '22023';
  end if;
  if v_mode not in ('build_here', 'join_existing') then
    raise exception 'Modo desconocido: %', p_mode using errcode = '22023';
  end if;
  if v_mode = 'join_existing' and p_set_id is null then
    raise exception 'Elija el juego al que se une' using errcode = '22023';
  end if;

  v_key := coalesce(nullif(btrim(p_operation_key), ''), 'convert_product_to_set:' || v_conversion_id::text);
  if length(v_key) > 200 then
    raise exception 'operation_key_too_long' using errcode = '22023';
  end if;

  select * into v_existing
    from public.product_set_conversions c
   where c.tenant_id = p_tenant_id and c.operation_key = v_key;
  if found then
    return v_existing.result || jsonb_build_object('replayed', true);
  end if;

  v_set_id := case when v_mode = 'join_existing' then p_set_id else p_product_id end;

  perform 1
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.id in (p_product_id, v_set_id)
   order by p.id
   for update;

  select * into v_product
    from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_product_id;
  if v_product.id is null then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;
  if p_expected_updated_at is not null
     and v_product.updated_at is distinct from p_expected_updated_at then
    raise exception 'La ficha cambió mientras se preparaba la conversión. Vuelva a abrirla.'
      using errcode = '40001';
  end if;

  v_blocker := private.product_set_conversion_blocker_v1(
    p_tenant_id, p_product_id, case when v_mode = 'join_existing' then p_set_id end
  );
  if v_blocker is not null then
    raise exception '%', v_blocker using errcode = '23514';
  end if;

  v_cost := private.product_current_average_cost_v1(p_tenant_id, p_product_id);
  v_stock := coalesce(v_product.stock_quantity, v_product.inventory_qty, 0);

  if v_mode = 'build_here' then
    if jsonb_typeof(p_pieces) <> 'array' then
      raise exception 'El juego necesita al menos una pieza' using errcode = '22023';
    end if;
    v_count := jsonb_array_length(p_pieces);
    if v_count = 0 then
      raise exception 'El juego necesita al menos una pieza' using errcode = '22023';
    end if;
    if v_count > 12 then
      raise exception 'Un juego tiene hasta 12 piezas' using errcode = '22023';
    end if;
    for v_piece in select value from jsonb_array_elements(p_pieces) loop
      if jsonb_typeof(v_piece) <> 'object'
         or nullif(btrim(v_piece->>'label'), '') is null
         or nullif(btrim(v_piece->>'name'), '') is null
         or nullif(btrim(v_piece->>'sku'), '') is null then
        raise exception 'Cada pieza necesita nombre, código y cómo se llama en el juego'
          using errcode = '22023';
      end if;
      if length(btrim(v_piece->>'label')) > 60
         or length(btrim(v_piece->>'name')) > 200
         or length(btrim(v_piece->>'sku')) > 60 then
        raise exception 'El nombre o el código de una pieza es demasiado largo'
          using errcode = '22023';
      end if;
      v_qty := coalesce(nullif(v_piece->>'quantity_in_set', '')::integer, 1);
      if v_qty < 1 or v_qty > 99 then
        raise exception 'La cantidad por juego va de 1 a 99' using errcode = '22023';
      end if;
      if (nullif(v_piece->>'cost_ratio', '')::numeric not between 0 and 1)
         or (nullif(v_piece->>'price_ratio', '')::numeric not between 0 and 1)
         or (nullif(v_piece->>'price', '')::numeric < 0) then
        raise exception 'Los porcentajes van de 0 a 100 y el precio no puede ser negativo'
          using errcode = '22023';
      end if;
      v_price_ratio_sum := v_price_ratio_sum
        + coalesce(nullif(v_piece->>'price_ratio', '')::numeric, 0);
    end loop;
    if exists (
      select 1 from jsonb_array_elements(p_pieces) piece
       group by lower(btrim(piece->>'sku'))
      having count(*) > 1
    ) then
      raise exception 'Dos piezas tienen el mismo código' using errcode = '23505';
    end if;
    -- products_sku_key es un índice único global.
    select btrim(piece->>'sku') into v_sku
      from jsonb_array_elements(p_pieces) piece
     where exists (select 1 from public.products p where p.sku = btrim(piece->>'sku'))
     limit 1;
    if v_sku is not null then
      raise exception 'El código % ya está en uso', v_sku using errcode = '23505';
    end if;
    v_split := private.product_set_cost_split_v1(v_cost, p_pieces);
  else
    select * into v_set
      from public.products p
     where p.tenant_id = p_tenant_id and p.id = p_set_id;
    v_split := private.product_set_join_split_v1(p_tenant_id, p_set_id, v_cost);
  end if;

  v_before := jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_product.id, 'sku', v_product.sku, 'stock', v_stock,
      'average_cost', v_cost, 'cost', v_product.cost, 'price', v_product.price,
      'is_set', coalesce(v_product.is_set, false), 'set_type', v_product.set_type,
      'is_active', v_product.is_active, 'updated_at', v_product.updated_at
    ),
    'set', case when v_mode = 'join_existing'
                then private.product_set_card_v1(p_tenant_id, p_set_id) end
  );

  insert into public.inventory_accounting_operations (
    tenant_id, operation_key, source_channel, action, document_type,
    document_id, actor_id, executor, before_snapshot, context
  ) values (
    p_tenant_id, 'product_set_conversion:' || v_key,
    case when p_actor_id is null then 'agent' else 'erp' end,
    'convert_product_to_set', 'product_set_conversion', v_conversion_id, p_actor_id,
    'convert_product_to_set_v1', v_before,
    jsonb_build_object(
      'mode', v_mode,
      'product_id', p_product_id,
      'set_product_id', v_set_id,
      'accounting_effect', 'none_transfer_at_average_cost'
    )
  ) returning id into v_operation_id;

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id, 'accepted', 'completed', 'product_set_conversion', v_conversion_id,
    jsonb_build_object('mode', v_mode, 'sets', v_stock)
  );
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id, 'source_snapshotted', 'completed', 'product_set_conversion',
    v_conversion_id, v_before
  );

  insert into public.product_set_conversions (
    id, tenant_id, mode, source_product_id, set_product_id, sets_moved,
    set_unit_cost, value_moved, operation_id, operation_key, actor_id
  ) values (
    v_conversion_id, p_tenant_id, v_mode, p_product_id, v_set_id, v_stock,
    round(v_cost, 4), round(v_stock * v_cost, 2), v_operation_id, v_key, p_actor_id
  );

  v_reference := 'product_set_conversion:' || v_conversion_id::text;

  if v_mode = 'build_here' then
    perform set_config('app.product_set_composition_writer', 'aggregate_rpc', true);
    perform set_config('app.inventory_operation_id', v_operation_id::text, true);
    perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
    perform set_config('app.inventory_source_document_type', 'product_set_conversion', true);
    perform set_config('app.inventory_source_document_id', v_conversion_id::text, true);

    -- La ficha pasa a ser el juego: sin stock propio desde este momento.
    update public.products p
       set is_set = true,
           set_type = coalesce(nullif(btrim(coalesce(p_set_type, '')), ''), p.set_type),
           inventory_qty = 0,
           stock_quantity = 0,
           purchase_treatment = 'inventory',
           product_type = 'product',
           is_service = false,
           track_stock = true,
           parent_set_id = null,
           updated_at = clock_timestamp()
     where p.tenant_id = p_tenant_id and p.id = p_product_id;

    perform private.product_set_source_release_v1(
      p_tenant_id, p_product_id, v_stock, v_stock, v_conversion_id, v_operation_id,
      v_reference, p_actor_id,
      'Convertida en juego: sus unidades pasan a sus piezas', false
    );

    v_position := 0;
    for v_piece in select value from jsonb_array_elements(v_split) loop
      v_position := v_position + 1;
      v_label := btrim(v_piece->>'label');
      v_name := btrim(v_piece->>'name');
      v_sku := btrim(v_piece->>'sku');
      v_qty := (v_piece->>'quantity_in_set')::integer;
      v_price_ratio := case
        when v_price_ratio_sum > 0
          then coalesce(nullif(v_piece->>'price_ratio', '')::numeric, 0) / v_price_ratio_sum
        else 1.0 / v_count
      end;
      v_price := coalesce(
        nullif(v_piece->>'price', '')::numeric,
        round(coalesce(v_product.price, 0) * v_price_ratio / v_qty)
      );
      v_piece_id := gen_random_uuid();

      insert into public.products (
        id, tenant_id, name, sku, description, category, category_id,
        category_name, brand_id, brand, supplier_id, supplier_name, price,
        cost, tax_rate, inventory_qty, stock_quantity, min_stock_level,
        max_stock_level, image_url, image_url_optimized, image_urls,
        is_active, is_published, show_on_website, product_type, is_service,
        purchase_treatment, track_stock, is_set, parent_set_id,
        component_label, component_position
      ) values (
        v_piece_id, p_tenant_id, v_name, v_sku,
        format('%s del juego %s', v_label, v_product.name),
        v_product.category, v_product.category_id, v_product.category_name,
        v_product.brand_id, v_product.brand, v_product.supplier_id,
        v_product.supplier_name, v_price, round((v_piece->>'unit_cost')::numeric, 2),
        v_product.tax_rate, 0, 0, coalesce(v_product.min_stock_level, 0),
        coalesce(v_product.max_stock_level, 0), v_product.image_url,
        v_product.image_url_optimized, v_product.image_urls, v_product.is_active,
        false, false, 'product', false, 'inventory', true, false, p_product_id,
        v_label, v_position
      );

      insert into public.product_set_components (
        tenant_id, set_product_id, component_product_id, component_label,
        component_position, quantity_in_set, cost_ratio, price_ratio
      ) values (
        p_tenant_id, p_product_id, v_piece_id, v_label, v_position, v_qty,
        least(greatest((v_piece->>'cost_ratio')::numeric, 0), 1),
        round(least(greatest(v_price_ratio, 0), 1), 4)
      );

      insert into public.product_set_conversion_lines (
        conversion_id, tenant_id, piece_product_id, quantity_in_set, units,
        unit_cost, created_piece
      ) values (
        v_conversion_id, p_tenant_id, v_piece_id, v_qty, v_stock * v_qty,
        (v_piece->>'unit_cost')::numeric, true
      );
      v_piece_ids := v_piece_ids || v_piece_id;
    end loop;

    perform set_config('app.product_set_composition_writer', v_previous_writer, true);
    v_note := format('Pieza del juego %s: recibe sus unidades', v_product.sku);
  else
    for v_piece in select value from jsonb_array_elements(v_split) loop
      insert into public.product_set_conversion_lines (
        conversion_id, tenant_id, piece_product_id, quantity_in_set, units,
        unit_cost, created_piece
      ) values (
        v_conversion_id, p_tenant_id, (v_piece->>'product_id')::uuid,
        (v_piece->>'quantity_in_set')::integer,
        v_stock * (v_piece->>'quantity_in_set')::integer,
        (v_piece->>'unit_cost')::numeric, false
      );
      v_piece_ids := v_piece_ids || (v_piece->>'product_id')::uuid;
    end loop;

    perform private.product_set_source_release_v1(
      p_tenant_id, p_product_id, v_stock, v_stock, v_conversion_id, v_operation_id,
      v_reference, p_actor_id,
      format('Unida al juego %s: sus unidades pasan a sus piezas', v_set.sku), true
    );
    v_note := format('Pieza del juego %s: recibe las unidades de %s', v_set.sku, v_product.sku);
  end if;

  v_received := private.product_set_pieces_receive_v1(
    p_tenant_id, v_set_id, v_stock, v_conversion_id, v_operation_id,
    v_reference, p_actor_id, v_note
  );

  if v_mode = 'join_existing' then
    v_identity := private.product_set_join_identity_v1(
      p_tenant_id, p_actor_id, p_set_id, p_product_id
    );
  end if;

  perform set_config('app.inventory_operation_id', v_prev_operation, true);
  perform set_config('app.skip_stock_adjustment_trigger', v_prev_skip, true);
  perform set_config('app.inventory_source_document_type', v_prev_document_type, true);
  perform set_config('app.inventory_source_document_id', v_prev_document_id, true);

  -- Tarjetas: la ficha (ahora juego, o unida a uno) deja de llevar la suya;
  -- cada pieza la arma con lo que recibió.
  perform private.product_cost_ledger_rebuild_v1(
    p_tenant_id, array[p_product_id] || v_piece_ids, true
  );
  perform public.refresh_product_set_purchase_list(p_tenant_id, v_set_id);

  select coalesce(sum(l.units * l.unit_cost), 0) into v_value_in
    from public.product_set_conversion_lines l
   where l.conversion_id = v_conversion_id;

  v_result := jsonb_build_object(
    'conversion_id', v_conversion_id,
    'mode', v_mode,
    'source_product_id', p_product_id,
    'set_product_id', v_set_id,
    'replayed', false,
    'sets_moved', v_stock,
    'set_unit_cost', round(v_cost, 4),
    'value_out', round(v_stock * v_cost, 2),
    'value_in', round(v_value_in, 2),
    'full_sets_available', public.get_full_sets_count(v_set_id),
    'pieces', coalesce((
      select jsonb_agg(jsonb_build_object(
               'product_id', p.id,
               'sku', p.sku,
               'name', p.name,
               'label', c.component_label,
               'quantity_in_set', c.quantity_in_set,
               'units', coalesce(l.units, 0),
               'unit_cost', l.unit_cost,
               'stock_after', coalesce(p.stock_quantity, p.inventory_qty, 0),
               'cost_after', p.cost,
               'created', coalesce(l.created_piece, false)
             ) order by c.component_position)
        from public.product_set_components c
        join public.products p
          on p.tenant_id = c.tenant_id and p.id = c.component_product_id
        left join public.product_set_conversion_lines l
          on l.conversion_id = v_conversion_id and l.piece_product_id = p.id
       where c.tenant_id = p_tenant_id
         and c.set_product_id = v_set_id
    ), '[]'::jsonb),
    'codes_added', coalesce(v_identity->'codes_added', '[]'::jsonb)
  );

  update public.product_set_conversions
     set identity = v_identity, result = v_result
   where id = v_conversion_id and tenant_id = p_tenant_id;

  update public.inventory_accounting_operations
     set after_snapshot = v_result || jsonb_build_object('received', v_received)
   where id = v_operation_id and tenant_id = p_tenant_id;

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id, 'invariants_verified', 'completed', 'product_set_conversion',
    v_conversion_id,
    jsonb_build_object(
      'source_stock_after', (select coalesce(p.stock_quantity, 0) from public.products p
                              where p.tenant_id = p_tenant_id and p.id = p_product_id),
      'value_out', round(v_stock * v_cost, 2),
      'value_in', round(v_value_in, 2)
    )
  );
  perform public.complete_inventory_accounting_operation(
    v_operation_id, p_tenant_id,
    jsonb_build_object('conversion_id', v_conversion_id, 'sets_moved', v_stock)
  );

  return v_result;
end;
$$;

create or replace function public.convert_product_to_set_v1(
  p_product_id uuid,
  p_mode text,
  p_set_id uuid default null,
  p_set_type text default null,
  p_pieces jsonb default null,
  p_expected_updated_at timestamptz default null,
  p_operation_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or auth.uid() is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  return private.convert_product_to_set_internal_v1(
    v_tenant_id, auth.uid(), p_product_id, p_mode, p_set_id, p_set_type,
    p_pieces, p_expected_updated_at, p_operation_key
  );
end;
$$;

-- Lo que llega a una ficha unida pasa a la que quedó al confirmar; si la que
-- quedó es un juego, a sus piezas (20261212200000). El resto es el cuerpo de
-- 20261212001000.
create or replace function private.product_merge_sweep_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_survivor_id uuid;
  v_survivor_is_set boolean;
  v_stock integer;
  v_operation_id uuid;
  v_moved integer;
  v_conversion_id uuid;
  v_sku text;
  v_survivor_sku text;
begin
  if coalesce(NEW.movement_type, '') in ('product_merge_transfer', 'product_set_conversion') then
    return null;
  end if;

  select p.merged_into_product_id, coalesce(p.stock_quantity, p.inventory_qty, 0), p.sku
    into v_survivor_id, v_stock, v_sku
    from public.products p
   where p.id = NEW.product_id
     and p.tenant_id = NEW.tenant_id;
  if v_survivor_id is null or coalesce(v_stock, 0) = 0 then
    return null;
  end if;

  select coalesce(s.is_set, false), s.sku into v_survivor_is_set, v_survivor_sku
    from public.products s
   where s.id = v_survivor_id
     and s.tenant_id = NEW.tenant_id;

  begin
    insert into public.inventory_accounting_operations (
      tenant_id, operation_key, source_channel, action, document_type,
      document_id, actor_id, executor, before_snapshot, context
    ) values (
      NEW.tenant_id, 'product_merge_sweep:' || NEW.id::text, 'database_trigger',
      'product_merge_sweep', 'product', v_survivor_id, auth.uid(),
      'product_merge_sweep_v1',
      jsonb_build_object('product_id', NEW.product_id, 'stock', v_stock),
      jsonb_build_object(
        'trigger_movement_id', NEW.id,
        'survivor_is_set', coalesce(v_survivor_is_set, false),
        'accounting_effect', 'none_transfer_at_average_cost'
      )
    ) returning id into v_operation_id;

    perform public.append_inventory_accounting_checkpoint(
      v_operation_id, 'accepted', 'completed', 'product', v_survivor_id,
      jsonb_build_object('from_product_id', NEW.product_id)
    );

    if coalesce(v_survivor_is_set, false) then
      select c.id into v_conversion_id
        from public.product_set_conversions c
       where c.tenant_id = NEW.tenant_id
         and c.source_product_id = NEW.product_id
         and c.set_product_id = v_survivor_id
       order by c.created_at desc
       limit 1;
      perform private.product_set_source_release_v1(
        NEW.tenant_id, NEW.product_id, v_stock, v_stock, v_conversion_id, v_operation_id,
        'product_merge_sweep:' || NEW.id::text, auth.uid(),
        format('Unida al juego %s: lo que llegó pasa a sus piezas', v_survivor_sku), true
      );
      perform private.product_set_pieces_receive_v1(
        NEW.tenant_id, v_survivor_id, v_stock, v_conversion_id, v_operation_id,
        'product_merge_sweep:' || NEW.id::text, auth.uid(),
        format('Pieza del juego %s: recibe lo que llegó a %s', v_survivor_sku, v_sku)
      );
      v_moved := v_stock;
    else
      v_moved := private.product_merge_transfer_v1(
        NEW.tenant_id, NEW.product_id, v_survivor_id, v_operation_id,
        'product_merge_sweep:' || NEW.id::text, auth.uid()
      );
    end if;

    perform public.complete_inventory_accounting_operation(
      v_operation_id, NEW.tenant_id,
      jsonb_build_object('quantity', v_moved, 'survivor_id', v_survivor_id)
    );
  exception when others then
    insert into public.product_merge_sweep_failures (
      tenant_id, product_id, survivor_id, movement_id, error_code, error_message
    ) values (
      NEW.tenant_id, NEW.product_id, v_survivor_id, NEW.id, sqlstate, left(sqlerrm, 500)
    );
  end;
  return null;
end;
$$;

-- La anulación de una venta devuelve el stock a lo que salió; si lo que salió
-- es ahora un juego (una ficha convertida después de la venta), a sus piezas.
-- El resto es el cuerpo vigente de restore_sales_invoice_inventory.
create or replace function public.restore_sales_invoice_inventory(p_invoice sales_invoices)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_reference text;
  v_movement record;
  v_component record;
  v_has_inventory_qty boolean := false;
  v_has_stock_quantity boolean := false;
  v_has_is_service boolean := false;
  v_has_track_stock boolean := false;
  v_has_updated_at boolean := false;
  v_update_assignments text := '';
  v_update_sql text;
  v_quantity_int integer;
  v_is_set boolean;
  v_set_name text;
  v_piece_qty integer;
begin
  if p_invoice.id is null then
    return;
  end if;

  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  v_reference := concat('sales_invoice:', p_invoice.id::text);

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'inventory_qty'
         )
    into v_has_inventory_qty;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'stock_quantity'
         )
    into v_has_stock_quantity;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'is_service'
         )
    into v_has_is_service;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'track_stock'
         )
    into v_has_track_stock;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'updated_at'
         )
    into v_has_updated_at;

  if not v_has_inventory_qty and not v_has_stock_quantity then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    return;
  end if;

  if v_has_inventory_qty then
    v_update_assignments := v_update_assignments || 'inventory_qty = coalesce(inventory_qty, 0) + $1';
  end if;

  if v_has_stock_quantity then
    if v_update_assignments <> '' then
      v_update_assignments := v_update_assignments || ', ';
    end if;
    v_update_assignments := v_update_assignments || 'stock_quantity = coalesce(stock_quantity, 0) + $1';
  end if;

  if v_has_updated_at then
    if v_update_assignments <> '' then
      v_update_assignments := v_update_assignments || ', ';
    end if;
    v_update_assignments := v_update_assignments || 'updated_at = now()';
  end if;

  if v_update_assignments = '' then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    return;
  end if;

  v_update_sql := 'update public.products set ' || v_update_assignments || ' where id = $2';

  if v_has_is_service then
    v_update_sql := v_update_sql || ' and coalesce(is_service, false) = false';
  end if;

  if v_has_track_stock then
    v_update_sql := v_update_sql || ' and coalesce(track_stock, true) = true';
  end if;

  for v_movement in
    select product_id, abs(sum(quantity))::integer as quantity
      from public.stock_movements
     where reference = v_reference
     group by product_id
    having sum(quantity) < 0
  loop
    if v_movement.product_id is null or v_movement.quantity = 0 then
      continue;
    end if;

    v_quantity_int := abs(coalesce(v_movement.quantity::int, 0));

    if v_quantity_int = 0 then
      continue;
    end if;

    select coalesce(product.is_set, false), product.name
      into v_is_set, v_set_name
      from public.products product
     where product.id = v_movement.product_id
       and product.tenant_id = p_invoice.tenant_id;

    if coalesce(v_is_set, false) then
      for v_component in
        select component.component_product_id, component.quantity_in_set
          from public.product_set_components component
         where component.tenant_id = p_invoice.tenant_id
           and component.set_product_id = v_movement.product_id
         order by component.component_position
      loop
        v_piece_qty := v_quantity_int * v_component.quantity_in_set;
        execute v_update_sql using v_piece_qty, v_component.component_product_id;

        insert into public.stock_movements (
          tenant_id, id, product_id, warehouse_id, type, movement_type,
          quantity, reference, notes, date, created_at, updated_at
        ) values (
          p_invoice.tenant_id, gen_random_uuid(), v_component.component_product_id,
          null, 'IN', 'sales_invoice_reversal', v_piece_qty, v_reference,
          concat(
            'Reversión de salida por factura ',
            coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text),
            ': vuelve a las piezas del juego "', v_set_name, '"'
          ),
          coalesce(p_invoice.date, now()), now(), now()
        );
      end loop;
      continue;
    end if;

    execute v_update_sql using v_quantity_int, v_movement.product_id;

    insert into public.stock_movements (
      tenant_id,
      id,
      product_id,
      warehouse_id,
      type,
      movement_type,
      quantity,
      reference,
      notes,
      date,
      created_at,
      updated_at
    ) values (
      p_invoice.tenant_id,
      gen_random_uuid(),
      v_movement.product_id,
      null,
      'IN',
      'sales_invoice_reversal',
      v_quantity_int,
      v_reference,
      concat(
        'Reversión de salida por factura ',
        coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text)
      ),
      coalesce(p_invoice.date, now()),
      now(),
      now()
    );
  end loop;

  perform set_config('app.skip_stock_adjustment_trigger', '', true);
end;
$function$;

-- La anulación de una compra saca el stock de lo que entró; si lo que entró
-- es ahora un juego, de sus piezas. El resto es el cuerpo vigente de
-- restore_purchase_invoice_inventory.
create or replace function public.restore_purchase_invoice_inventory(p_invoice purchase_invoices)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_reference text;
  v_item record;
  v_items jsonb;
  v_resolved_product_id uuid;
  v_quantity_numeric numeric;
  v_quantity_int integer;

  -- Set variables
  v_is_set boolean;
  v_set_name text;
  v_child record;
  v_child_qty integer;
begin
  if p_invoice.id is null then
    raise notice 'restore_purchase_invoice_inventory: invoice ID is null, returning';
    return;
  end if;

  -- Purchase restore is an automatic document operation, never a manual stock
  -- adjustment. Without this guard, the products trigger creates phantom
  -- "Ajuste Manual" rows alongside the real purchase reversal.
  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  v_reference := format('purchase_invoice:%s', p_invoice.id);

  -- DECREASE inventory (restore = undo IN movement) based on the current net ledger
  for v_item in
    select product_id, sum(quantity)::numeric as quantity
      from public.stock_movements
     where reference = v_reference
     group by product_id
    having sum(quantity) > 0
  loop
    if v_item.product_id is null then
      continue;
    end if;

    v_quantity_numeric := coalesce(v_item.quantity, 0);
    v_quantity_int := abs(v_quantity_numeric::integer);

    if v_quantity_int = 0 then
      continue;
    end if;

    select coalesce(product.is_set, false), product.name
      into v_is_set, v_set_name
      from public.products product
     where product.id = v_item.product_id
       and product.tenant_id = p_invoice.tenant_id;

    if coalesce(v_is_set, false) then
      for v_child in
        select component.component_product_id, component.quantity_in_set
          from public.product_set_components component
         where component.tenant_id = p_invoice.tenant_id
           and component.set_product_id = v_item.product_id
         order by component.component_position
      loop
        v_child_qty := v_quantity_int * v_child.quantity_in_set;

        update public.products
        set
          inventory_qty = greatest(inventory_qty - v_child_qty, 0),
          stock_quantity = greatest(stock_quantity - v_child_qty, 0)
        where id = v_child.component_product_id
          and tenant_id = p_invoice.tenant_id;

        insert into public.stock_movements (
          tenant_id, product_id, quantity, movement_type, type, reference,
          notes, date, created_at, updated_at
        ) values (
          p_invoice.tenant_id, v_child.component_product_id, -v_child_qty,
          'purchase_invoice_reversal', 'OUT', v_reference,
          concat(
            'Reversión de entrada por factura de compra ',
            coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text),
            ': sale de las piezas del juego "', v_set_name, '"'
          ),
          coalesce(p_invoice.date, now()), now(), now()
        );
      end loop;
      continue;
    end if;

    update public.products
    set
      inventory_qty = greatest(inventory_qty - v_quantity_int, 0),
      stock_quantity = greatest(stock_quantity - v_quantity_int, 0)
    where id = v_item.product_id;

    insert into public.stock_movements (
      tenant_id,
      product_id,
      quantity,
      movement_type,
      type,
      reference,
      notes,
      date,
      created_at,
      updated_at
    ) values (
      p_invoice.tenant_id,
      v_item.product_id,
      -v_quantity_int,
      'purchase_invoice_reversal',
      'OUT',
      v_reference,
      concat(
        'Reversión de entrada por factura de compra ',
        coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text)
      ),
      coalesce(p_invoice.date, now()),
      now(),
      now()
    );

  end loop;

  perform set_config('app.skip_stock_adjustment_trigger', '', true);
  raise notice 'restore_purchase_invoice_inventory: completed for invoice %', p_invoice.id;
exception
  when others then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    raise;
end;
$function$;

-- La tarjeta valoriza la entrada de una pieza en una conversión a juego con su
-- parte del costo (product_set_conversion_lines). El resto es el cuerpo de
-- 20261212000000.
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
           receipt_cost.unit_cost as receipt_line_cost,
           conversion_cost.unit_cost as conversion_line_cost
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
      if v_mov.movement_type in ('purchase_invoice', 'purchase_invoice_set_component_repair')
         and v_mov.purchase_line_cost is not null then
        v_cost := v_mov.purchase_line_cost;
        v_source := 'purchase';
      elsif v_mov.movement_type = 'purchase_receipt'
         and v_mov.receipt_line_cost is not null then
        v_cost := v_mov.receipt_line_cost;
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

revoke all on function private.product_set_cost_split_v1(numeric, jsonb) from public, anon, authenticated;
revoke all on function private.product_current_average_cost_v1(uuid, uuid) from public, anon, authenticated;
revoke all on function private.product_set_conversion_blocker_v1(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function private.product_set_source_release_v1(uuid, uuid, integer, integer, uuid, uuid, text, uuid, text, boolean) from public, anon, authenticated;
revoke all on function private.product_set_pieces_receive_v1(uuid, uuid, integer, uuid, uuid, text, uuid, text) from public, anon, authenticated;
revoke all on function private.product_set_join_identity_v1(uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function private.product_set_card_v1(uuid, uuid) from public, anon, authenticated;
revoke all on function private.product_set_join_split_v1(uuid, uuid, numeric) from public, anon, authenticated;
revoke all on function private.product_set_conversion_preview_internal_v1(uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke all on function private.convert_product_to_set_internal_v1(uuid, uuid, uuid, text, uuid, text, jsonb, timestamptz, text) from public, anon, authenticated;
revoke all on function private.product_merge_sweep_v1() from public, anon, authenticated;
revoke all on function private.product_cost_replay_v1(uuid, uuid[]) from public, anon, authenticated;
revoke all on function public.product_set_conversion_preview_v1(uuid, uuid, jsonb, text) from public, anon;
revoke all on function public.convert_product_to_set_v1(uuid, text, uuid, text, jsonb, timestamptz, text) from public, anon;
grant execute on function public.product_set_conversion_preview_v1(uuid, uuid, jsonb, text) to authenticated;
grant execute on function public.convert_product_to_set_v1(uuid, text, uuid, text, jsonb, timestamptz, text) to authenticated;

comment on function public.convert_product_to_set_v1(uuid, text, uuid, text, jsonb, timestamptz, text) is
  'Convierte una ficha en juego. build_here: la ficha pasa a ser el juego y sus piezas (p_pieces) nacen con sus unidades; join_existing: sus unidades pasan a las piezas de p_set_id y la ficha queda unida a ese juego. Traspaso a costo promedio, sin asiento. p_operation_key la hace idempotente.';
comment on function public.product_set_conversion_preview_v1(uuid, uuid, jsonb, text) is
  'Lo que la pantalla «Convertir en juego» muestra antes de confirmar: la ficha, su costo y stock, los juegos parecidos (o los que encuentra p_query), cómo quedarían las piezas de p_set_id o del borrador p_pieces y qué códigos ya están en uso.';

-- La tarjeta acepta el origen 'conversion'. Al final: toma la tabla un
-- instante.
alter table public.product_cost_ledger
  drop constraint if exists product_cost_ledger_cost_source_check;
alter table public.product_cost_ledger
  add constraint product_cost_ledger_cost_source_check
  check (cost_source in ('purchase', 'reversal', 'average', 'opening', 'conversion'));

commit;
