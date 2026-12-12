-- Unir fichas repetidas (2026-12-11).
--
-- El dueño y su coworker: «encuentres la solución más limpia para hacer un
-- merge de todos los productos duplicados… unificar sus movimientos,
-- unificar su contabilidad… precio único». R-72: el mismo producto vivía en
-- una ficha por proveedor (el cassette CS-HG200 de 8 velocidades en cuatro,
-- de $19.000 a $28.000). Medido el mismo día: 29 productos seguros en 64
-- fichas y 18 grupos por revisar. Lienzo aprobado: «Costo promedio y
-- productos repetidos».
--
-- Unir no reescribe la historia. Las facturas, recepciones, conteos y
-- trabajos confirmados siguen apuntando a la ficha con que se hicieron (el
-- único candado del ERP es el documento confirmado). Lo que cambia:
--
--   * La ficha que queda recibe el stock de las otras con un traspaso a costo
--     (`product_merge_transfer`, una salida y una entrada en la misma
--     operación de inventario, sin asiento: el valor no sale del grupo).
--   * Las otras quedan archivadas (`is_active = false`) y apuntan a la que
--     queda (`merged_into_product_id`). Su tarjeta de existencias pasa a ser
--     la del grupo, que se recalcula entera con costo promedio ponderado.
--   * Sus SKU, códigos de barras y GTIN pasan a `alternate_codes` de la que
--     queda: escanear la etiqueta vieja encuentra la ficha nueva.
--   * Sus direcciones web (las de hoy y las viejas) quedan en
--     `product_url_aliases` hacia la que queda: la tienda responde 301.
--   * Sus códigos de proveedor (`supplier_product_aliases`) y su resolución
--     de variantes pasan a la que queda, para que la próxima compra la
--     reconozca; también el destacado, los términos «a pedido» y el modelo
--     de tallas y colores si la que queda no los tenía. Salen de la lista de
--     compras sus sugerencias pendientes.
--   * Un precio: el de tienda que se elige, y el online vacío salvo que se
--     elija otro (vacío = igual a tienda).
--
-- Lo que llega después a una ficha unida (la devolución de una venta
-- anterior, una factura en borrador, un trabajo abierto, una app vieja) se
-- registra donde corresponde y, al confirmar la transacción, su stock pasa
-- solo a la que queda (`zzz_product_merge_sweep`, diferido). Si ese traspaso
-- falla, el documento pasa igual y el fallo queda en
-- `product_merge_sweep_failures`.
--
-- `product_duplicate_groups` guarda los grupos para revisar (sembrados por
-- la revisión del catálogo) y en qué terminaron: unidos o descartados.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

create table if not exists public.product_merges (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  survivor_id uuid not null references public.products(id),
  member_ids uuid[] not null check (cardinality(member_ids) between 1 and 20),
  operation_id uuid,
  operation_key text not null,
  actor_id uuid,
  stock_moved jsonb not null default '[]'::jsonb,
  codes_added text[] not null default '{}'::text[],
  url_aliases integer not null default 0,
  supplier_aliases integer not null default 0,
  price_before numeric,
  price_after numeric,
  website_price_before numeric,
  website_price_after numeric,
  cost_before numeric,
  cost_after numeric,
  created_at timestamptz not null default clock_timestamp(),
  unique (tenant_id, operation_key)
);

comment on table public.product_merges is
  'Cada unión de fichas: cuál quedó, cuáles se archivaron, qué stock se traspasó, qué códigos y direcciones pasaron y el precio y costo antes y después.';

create table if not exists public.product_duplicate_groups (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_ids uuid[] not null check (cardinality(product_ids) between 2 and 20),
  confidence text not null check (confidence in ('sure', 'review')),
  missing text,
  status text not null default 'pending'
    check (status in ('pending', 'merged', 'dismissed')),
  merge_id uuid references public.product_merges(id),
  note text,
  source text not null default 'catalog_review',
  decided_by uuid,
  decided_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);

create index if not exists product_duplicate_groups_status_idx
  on public.product_duplicate_groups (tenant_id, status);

comment on table public.product_duplicate_groups is
  'Fichas que parecen el mismo producto: sure (revisadas, se pueden unir) o review (falta un dato, dicho en missing). La primera de product_ids es la que se propone que quede.';

create table if not exists public.product_merge_sweep_failures (
  id bigint generated always as identity primary key,
  tenant_id uuid not null,
  product_id uuid not null,
  survivor_id uuid,
  movement_id uuid,
  error_code text,
  error_message text,
  created_at timestamptz not null default clock_timestamp()
);

comment on table public.product_merge_sweep_failures is
  'Stock que llegó a una ficha unida y no se pudo pasar solo a la que quedó. El documento pasó igual.';

alter table public.product_merges enable row level security;
alter table public.product_duplicate_groups enable row level security;
alter table public.product_merge_sweep_failures enable row level security;
revoke all on public.product_merges from public, anon, authenticated;
revoke all on public.product_duplicate_groups from public, anon, authenticated;
revoke all on public.product_merge_sweep_failures from public, anon, authenticated;

-- Traspasa todo el stock (positivo o negativo) de una ficha a otra dentro de
-- una operación de inventario ya abierta. Devuelve lo traspasado.
create or replace function private.product_merge_transfer_v1(
  p_tenant_id uuid,
  p_member_id uuid,
  p_survivor_id uuid,
  p_operation_id uuid,
  p_reference text,
  p_actor_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_member public.products%rowtype;
  v_survivor public.products%rowtype;
  v_qty integer;
  v_survivor_before integer;
  v_survivor_after integer;
  v_prev_operation text := coalesce(current_setting('app.inventory_operation_id', true), '');
  v_prev_skip text := coalesce(current_setting('app.skip_stock_adjustment_trigger', true), '');
  v_prev_document_type text := coalesce(current_setting('app.inventory_source_document_type', true), '');
  v_prev_document_id text := coalesce(current_setting('app.inventory_source_document_id', true), '');
  v_now timestamptz := clock_timestamp();
begin
  perform 1
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.id in (p_member_id, p_survivor_id)
   order by p.id
   for update;

  select * into v_member from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_member_id;
  select * into v_survivor from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_survivor_id;
  if v_member.id is null or v_survivor.id is null then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;

  v_qty := coalesce(v_member.stock_quantity, v_member.inventory_qty, 0);
  if v_qty = 0 then
    return 0;
  end if;
  v_survivor_before := coalesce(v_survivor.stock_quantity, v_survivor.inventory_qty, 0);
  v_survivor_after := v_survivor_before + v_qty;

  perform set_config('app.inventory_operation_id', p_operation_id::text, true);
  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
  perform set_config('app.inventory_source_document_type', 'product_merge', true);
  perform set_config('app.inventory_source_document_id', p_survivor_id::text, true);

  update public.products
     set inventory_qty = 0, stock_quantity = 0, updated_at = v_now
   where tenant_id = p_tenant_id and id = p_member_id;

  insert into public.stock_movements (
    tenant_id, product_id, type, movement_type, quantity, reference, notes,
    date, created_at, updated_at, operation_id, source_document_type,
    source_document_id, created_by, stock_before, stock_after
  ) values (
    p_tenant_id, p_member_id, case when v_qty > 0 then 'OUT' else 'IN' end,
    'product_merge_transfer', -v_qty, p_reference,
    format('Unida a %s: su stock pasa a esa ficha', v_survivor.sku),
    v_now, v_now, v_now, p_operation_id, 'product_merge', p_survivor_id,
    p_actor_id, v_qty, 0
  );

  update public.products
     set inventory_qty = v_survivor_after, stock_quantity = v_survivor_after,
         updated_at = v_now
   where tenant_id = p_tenant_id and id = p_survivor_id;

  insert into public.stock_movements (
    tenant_id, product_id, type, movement_type, quantity, reference, notes,
    date, created_at, updated_at, operation_id, source_document_type,
    source_document_id, created_by, stock_before, stock_after
  ) values (
    p_tenant_id, p_survivor_id, case when v_qty > 0 then 'IN' else 'OUT' end,
    'product_merge_transfer', v_qty, p_reference,
    format('Stock de %s, unida a esta ficha', v_member.sku),
    v_now, v_now, v_now, p_operation_id, 'product_merge', p_survivor_id,
    p_actor_id, v_survivor_before, v_survivor_after
  );

  perform set_config('app.inventory_operation_id', v_prev_operation, true);
  perform set_config('app.skip_stock_adjustment_trigger', v_prev_skip, true);
  perform set_config('app.inventory_source_document_type', v_prev_document_type, true);
  perform set_config('app.inventory_source_document_id', v_prev_document_id, true);
  return v_qty;
end;
$$;

-- Lo que llega a una ficha unida pasa a la que quedó al confirmar.
create or replace function private.product_merge_sweep_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_survivor_id uuid;
  v_stock integer;
  v_operation_id uuid;
  v_moved integer;
begin
  if coalesce(NEW.movement_type, '') = 'product_merge_transfer' then
    return null;
  end if;

  select p.merged_into_product_id, coalesce(p.stock_quantity, p.inventory_qty, 0)
    into v_survivor_id, v_stock
    from public.products p
   where p.id = NEW.product_id
     and p.tenant_id = NEW.tenant_id;
  if v_survivor_id is null or coalesce(v_stock, 0) = 0 then
    return null;
  end if;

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
        'accounting_effect', 'none_transfer_at_average_cost'
      )
    ) returning id into v_operation_id;

    perform public.append_inventory_accounting_checkpoint(
      v_operation_id, 'accepted', 'completed', 'product', v_survivor_id,
      jsonb_build_object('from_product_id', NEW.product_id)
    );
    v_moved := private.product_merge_transfer_v1(
      NEW.tenant_id, NEW.product_id, v_survivor_id, v_operation_id,
      'product_merge_sweep:' || NEW.id::text, auth.uid()
    );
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

drop trigger if exists zzz_product_merge_sweep on public.stock_movements;
create constraint trigger zzz_product_merge_sweep
  after insert on public.stock_movements
  deferrable initially deferred
  for each row
  execute function private.product_merge_sweep_v1();

-- Por qué no se pueden unir estas fichas (null = se pueden).
create or replace function private.product_merge_blocker_v1(
  p_tenant_id uuid,
  p_survivor_id uuid,
  p_member_ids uuid[]
)
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_all uuid[] := p_member_ids || p_survivor_id;
  v_found integer;
  v_sku text;
begin
  select count(*) into v_found
    from public.products p
   where p.tenant_id = p_tenant_id and p.id = any(v_all);
  if v_found <> cardinality(v_all) then
    return 'Una de las fichas no existe';
  end if;

  if exists (select 1 from public.products p
              where p.tenant_id = p_tenant_id and p.id = p_survivor_id
                and p.merged_into_product_id is not null) then
    return 'La ficha que queda ya está unida a otra';
  end if;

  select p.sku into v_sku from public.products p
   where p.tenant_id = p_tenant_id and p.id = any(p_member_ids)
     and p.merged_into_product_id is not null
     and p.merged_into_product_id <> p_survivor_id
   limit 1;
  if v_sku is not null then
    return format('%s ya está unida a otra ficha', v_sku);
  end if;

  select p.sku into v_sku from public.products p
   where p.tenant_id = p_tenant_id and p.id = any(v_all)
     and not private.product_cost_tracked_v1(p)
   limit 1;
  if v_sku is not null then
    return format('%s no lleva stock (servicio, juego o consumible)', v_sku);
  end if;

  select p.sku into v_sku
    from public.product_set_components c
    join public.products p on p.id = c.component_product_id
   where c.tenant_id = p_tenant_id and c.component_product_id = any(v_all)
   limit 1;
  if v_sku is not null then
    return format('%s es parte de un juego', v_sku);
  end if;

  select p.sku into v_sku
    from public.products p
   where p.tenant_id = p_tenant_id and p.id = any(p_member_ids)
     and (
       exists (select 1 from public.online_order_inventory_reservations r
                where r.tenant_id = p_tenant_id and r.product_id = p.id
                  and r.state = 'active' and r.expires_at > clock_timestamp())
       or exists (select 1 from public.workshop_inventory_commitments c
                   where c.tenant_id = p_tenant_id and c.product_id = p.id
                     and c.state = 'active')
     )
   limit 1;
  if v_sku is not null then
    return format('%s tiene unidades apartadas para un pedido o un trabajo', v_sku);
  end if;

  return null;
end;
$$;

-- Lo que la pantalla «Unir» muestra antes de confirmar.
create or replace function private.product_merge_preview_internal_v1(
  p_tenant_id uuid,
  p_survivor_id uuid,
  p_member_ids uuid[]
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_members uuid[];
  v_all uuid[];
  v_group uuid[];
  v_last record;
  v_products jsonb;
  v_counts jsonb;
begin
  select coalesce(array_agg(distinct m), '{}'::uuid[]) into v_members
    from unnest(coalesce(p_member_ids, '{}'::uuid[])) m
   where m is not null and m <> p_survivor_id;
  v_all := v_members || p_survivor_id;

  -- El grupo después de unir: estas fichas y las ya unidas a cualquiera.
  select array_agg(distinct p.id) into v_group
    from public.products p
   where p.tenant_id = p_tenant_id
     and (p.id = any(v_all) or p.merged_into_product_id = any(v_all));

  select replay.average_cost_after, replay.stock_after into v_last
    from private.product_cost_replay_v1(p_tenant_id, v_group) replay
   order by replay.seq desc
   limit 1;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id,
           'sku', p.sku,
           'name', p.name,
           'brand', p.brand,
           'supplier_name', p.supplier_name,
           'image_url', coalesce(p.image_url_optimized, p.image_url),
           'stock', coalesce(p.stock_quantity, p.inventory_qty, 0),
           'cost', p.cost,
           'price', p.price,
           'website_price', p.website_price,
           'tax_rate', p.tax_rate,
           'is_active', p.is_active,
           'survivor', p.id = p_survivor_id,
           'sold_units', coalesce(sold.units, 0),
           'last_sold_at', sold.last_at,
           'url_path', public.product_public_url_path(p.name, p.website_name, p.sku, p.id)
         ) order by (p.id = p_survivor_id) desc, p.sku), '[]'::jsonb)
    into v_products
    from public.products p
    left join lateral (
      select sum(abs(m.quantity)) as units, max(m.date) as last_at
        from public.stock_movements m
       where m.tenant_id = p_tenant_id and m.product_id = p.id
         and m.movement_type in ('sale', 'sales_invoice')
    ) sold on true
   where p.tenant_id = p_tenant_id and p.id = any(v_all);

  select jsonb_build_object(
           'sales', count(distinct m.id) filter (where m.movement_type in ('sale', 'sales_invoice')),
           'purchases', count(distinct m.id) filter (where m.movement_type in ('purchase_invoice', 'purchase_receipt')),
           'counts', count(distinct m.id) filter (where m.movement_type in ('count_gain', 'count_loss', 'manual', 'correction')),
           'movements', count(distinct m.id) filter (where m.movement_type <> 'product_merge_transfer')
         )
    into v_counts
    from public.stock_movements m
   where m.tenant_id = p_tenant_id and m.product_id = any(v_members);

  return jsonb_build_object(
    'survivor_id', p_survivor_id,
    'member_ids', to_jsonb(v_members),
    'blocker', private.product_merge_blocker_v1(p_tenant_id, p_survivor_id, v_members),
    'products', v_products,
    'stock', (select coalesce(sum(coalesce(p.stock_quantity, p.inventory_qty, 0)), 0)
                from public.products p
               where p.tenant_id = p_tenant_id and p.id = any(v_group)),
    'average_cost', v_last.average_cost_after,
    'ledger_stock', v_last.stock_after,
    'history', v_counts,
    'url_aliases', (select count(*) from public.product_url_aliases a
                     where a.tenant_id = p_tenant_id and a.product_id = any(v_members))
                   + cardinality(v_members),
    'supplier_aliases', (select count(*) from public.supplier_product_aliases a
                          where a.tenant_id = p_tenant_id and a.product_id = any(v_all))
  );
end;
$$;

create or replace function public.product_merge_preview_v1(
  p_survivor_id uuid,
  p_member_ids uuid[]
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.products p
                  where p.tenant_id = v_tenant_id and p.id = p_survivor_id) then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;
  return private.product_merge_preview_internal_v1(v_tenant_id, p_survivor_id, p_member_ids);
end;
$$;

-- Une las fichas. El cuerpo vive aquí para que la app y una corrida del
-- agente hagan exactamente lo mismo; la app entra por merge_products_v1.
create or replace function private.merge_products_internal_v1(
  p_tenant_id uuid,
  p_actor_id uuid,
  p_survivor_id uuid,
  p_member_ids uuid[],
  p_price numeric,
  p_website_price numeric,
  p_operation_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_members uuid[];
  v_key text;
  v_existing public.product_merges%rowtype;
  v_blocker text;
  v_survivor public.products%rowtype;
  v_after public.products%rowtype;
  v_member record;
  v_merge_id uuid := gen_random_uuid();
  v_operation_id uuid;
  v_before jsonb;
  v_moved jsonb := '[]'::jsonb;
  v_qty integer;
  v_codes text[];
  v_url_moved integer := 0;
  v_url_added integer := 0;
  v_supplier_moved integer := 0;
  v_keep uuid;
begin
  if p_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  if p_survivor_id is null then
    raise exception 'Elija la ficha que queda' using errcode = '22023';
  end if;

  select coalesce(array_agg(distinct m order by m), '{}'::uuid[]) into v_members
    from unnest(coalesce(p_member_ids, '{}'::uuid[])) m
   where m is not null and m <> p_survivor_id;
  if cardinality(v_members) = 0 then
    raise exception 'Elija al menos una ficha para unir' using errcode = '22023';
  end if;
  if cardinality(v_members) > 20 then
    raise exception 'Se unen hasta 20 fichas a la vez' using errcode = '22023';
  end if;
  if (p_price is not null and p_price < 0)
     or (p_website_price is not null and p_website_price < 0) then
    raise exception 'El precio no puede ser negativo' using errcode = '22023';
  end if;

  v_key := coalesce(nullif(btrim(p_operation_key), ''), 'merge_products:' || v_merge_id::text);
  if length(v_key) > 200 then
    raise exception 'operation_key_too_long' using errcode = '22023';
  end if;

  select * into v_existing from public.product_merges m
   where m.tenant_id = p_tenant_id and m.operation_key = v_key;
  if found then
    return jsonb_build_object(
      'merge_id', v_existing.id, 'survivor_id', v_existing.survivor_id,
      'member_ids', to_jsonb(v_existing.member_ids), 'replayed', true,
      'stock_moved', v_existing.stock_moved, 'codes_added', to_jsonb(v_existing.codes_added),
      'cost_after', v_existing.cost_after, 'price_after', v_existing.price_after,
      'website_price_after', v_existing.website_price_after
    );
  end if;

  perform 1
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.id = any(v_members || p_survivor_id)
   order by p.id
   for update;

  v_blocker := private.product_merge_blocker_v1(p_tenant_id, p_survivor_id, v_members);
  if v_blocker is not null then
    raise exception '%', v_blocker using errcode = '23514';
  end if;

  select * into v_survivor from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_survivor_id;

  v_before := jsonb_build_object(
    'survivor', jsonb_build_object(
      'id', v_survivor.id, 'sku', v_survivor.sku,
      'stock', coalesce(v_survivor.stock_quantity, 0), 'cost', v_survivor.cost,
      'price', v_survivor.price, 'website_price', v_survivor.website_price,
      'alternate_codes', to_jsonb(v_survivor.alternate_codes)
    ),
    'members', (
      select jsonb_agg(jsonb_build_object(
               'id', p.id, 'sku', p.sku, 'stock', coalesce(p.stock_quantity, 0),
               'cost', p.cost, 'price', p.price, 'website_price', p.website_price,
               'is_active', p.is_active
             ) order by p.sku)
        from public.products p
       where p.tenant_id = p_tenant_id and p.id = any(v_members)
    )
  );

  insert into public.inventory_accounting_operations (
    tenant_id, operation_key, source_channel, action, document_type,
    document_id, actor_id, executor, before_snapshot, context
  ) values (
    p_tenant_id, v_key, case when p_actor_id is null then 'agent' else 'erp' end,
    'merge_products', 'product_merge', v_merge_id, p_actor_id,
    'merge_products_v1', v_before,
    jsonb_build_object(
      'survivor_id', p_survivor_id,
      'member_ids', to_jsonb(v_members),
      'accounting_effect', 'none_transfer_at_average_cost'
    )
  ) returning id into v_operation_id;

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id, 'accepted', 'completed', 'product_merge', v_merge_id,
    jsonb_build_object('members', cardinality(v_members))
  );
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id, 'source_snapshotted', 'completed', 'product_merge', v_merge_id,
    v_before
  );

  -- Las fichas que ya estaban unidas a las que se archivan pasan a la que queda.
  update public.products p
     set merged_into_product_id = p_survivor_id, updated_at = clock_timestamp()
   where p.tenant_id = p_tenant_id
     and p.merged_into_product_id = any(v_members);

  update public.products p
     set merged_into_product_id = p_survivor_id,
         merged_at = clock_timestamp(),
         is_active = false,
         updated_at = clock_timestamp()
   where p.tenant_id = p_tenant_id
     and p.id = any(v_members);

  for v_member in
    select p.id, p.sku
      from public.products p
     where p.tenant_id = p_tenant_id and p.id = any(v_members)
     order by p.id
  loop
    v_qty := private.product_merge_transfer_v1(
      p_tenant_id, v_member.id, p_survivor_id, v_operation_id,
      'product_merge:' || v_merge_id::text, p_actor_id
    );
    if v_qty <> 0 then
      v_moved := v_moved || jsonb_build_array(jsonb_build_object(
        'product_id', v_member.id, 'sku', v_member.sku, 'quantity', v_qty
      ));
    end if;
  end loop;

  -- Los códigos de las fichas unidas identifican a la que queda.
  select coalesce(array_agg(distinct code order by code), '{}'::text[]) into v_codes
    from (
      select btrim(c) as code
        from public.products p
       cross join lateral unnest(
         array[p.sku, p.barcode, p.gtin] || coalesce(p.alternate_codes, '{}'::text[])
       ) c
       where p.tenant_id = p_tenant_id
         and p.merged_into_product_id = p_survivor_id
    ) codes
   where code is not null
     and code <> ''
     and code is distinct from btrim(coalesce(v_survivor.sku, ''))
     and code is distinct from btrim(coalesce(v_survivor.barcode, ''))
     and code is distinct from btrim(coalesce(v_survivor.gtin, ''));

  -- Direcciones web: las viejas de las fichas unidas y las de hoy.
  update public.product_url_aliases a
     set product_id = p_survivor_id, last_seen_at = now()
   where a.tenant_id = p_tenant_id
     and a.product_id = any(v_members);
  get diagnostics v_url_moved = row_count;

  insert into public.product_url_aliases (tenant_id, product_id, alias_path, source)
  select p_tenant_id, p_survivor_id, path.alias_path, 'merged_product'
    from public.products p
   cross join lateral (
     select public.product_public_url_path(p.name, p.website_name, p.sku, p.id) as alias_path
   ) path
   where p.tenant_id = p_tenant_id
     and p.id = any(v_members)
     and path.alias_path like '/%'
     and path.alias_path is distinct from public.product_public_url_path(
       v_survivor.name, v_survivor.website_name, v_survivor.sku, v_survivor.id
     )
  on conflict (tenant_id, alias_path)
  do update set product_id = excluded.product_id, last_seen_at = now();
  get diagnostics v_url_added = row_count;

  -- Códigos de proveedor y resolución de variantes: la próxima compra la reconoce.
  update public.supplier_product_aliases a
     set product_id = p_survivor_id, updated_at = clock_timestamp(),
         updated_by = coalesce(p_actor_id, a.updated_by)
   where a.tenant_id = p_tenant_id
     and a.product_id = any(v_members);
  get diagnostics v_supplier_moved = row_count;

  update public.supplier_variant_resolution_edges e
     set product_id = p_survivor_id
   where e.tenant_id = p_tenant_id
     and e.product_id = any(v_members);

  -- Destacado de la tienda: uno, el de la que queda.
  if exists (select 1 from public.featured_products f
              where f.tenant_id = p_tenant_id and f.product_id = p_survivor_id) then
    delete from public.featured_products f
     where f.tenant_id = p_tenant_id and f.product_id = any(v_members);
  else
    select f.id into v_keep
      from public.featured_products f
     where f.tenant_id = p_tenant_id and f.product_id = any(v_members)
     order by f.order_index nulls last, f.created_at
     limit 1;
    if v_keep is not null then
      update public.featured_products f set product_id = p_survivor_id
       where f.id = v_keep;
      delete from public.featured_products f
       where f.tenant_id = p_tenant_id and f.product_id = any(v_members);
    end if;
  end if;

  -- Términos «a pedido» y modelo de tallas y colores, si la que queda no tenía.
  if not exists (select 1 from public.product_on_order_terms t
                  where t.product_id = p_survivor_id) then
    update public.product_on_order_terms t
       set product_id = p_survivor_id
     where t.product_id = (
       select t2.product_id from public.product_on_order_terms t2
        where t2.tenant_id = p_tenant_id and t2.product_id = any(v_members)
        order by t2.updated_at desc nulls last
        limit 1
     );
  end if;

  if not exists (select 1 from public.product_model_members mm
                  where mm.product_id = p_survivor_id) then
    update public.product_model_members mm
       set product_id = p_survivor_id
     where mm.product_id = (
       select mm2.product_id from public.product_model_members mm2
        where mm2.tenant_id = p_tenant_id and mm2.product_id = any(v_members)
        order by mm2.created_at
        limit 1
     );
  end if;
  delete from public.product_model_members mm
   where mm.tenant_id = p_tenant_id and mm.product_id = any(v_members);

  delete from public.smart_purchase_list s
   where s.tenant_id = p_tenant_id
     and s.product_id = any(v_members)
     and s.status = 'pending';

  -- Un precio.
  update public.products p
     set price = coalesce(p_price, p.price),
         website_price = p_website_price,
         alternate_codes = array(
           select distinct c
             from unnest(coalesce(p.alternate_codes, '{}'::text[]) || v_codes) c
            where c is not null and c <> ''
            order by c
         ),
         updated_at = clock_timestamp()
   where p.tenant_id = p_tenant_id and p.id = p_survivor_id;

  -- La tarjeta del grupo, entera, y su promedio a la ficha.
  perform private.product_cost_ledger_rebuild_v1(p_tenant_id, array[p_survivor_id], true);

  select * into v_after from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_survivor_id;

  insert into public.product_merges (
    id, tenant_id, survivor_id, member_ids, operation_id, operation_key,
    actor_id, stock_moved, codes_added, url_aliases, supplier_aliases,
    price_before, price_after, website_price_before, website_price_after,
    cost_before, cost_after
  ) values (
    v_merge_id, p_tenant_id, p_survivor_id, v_members, v_operation_id, v_key,
    p_actor_id, v_moved, v_codes, v_url_moved + v_url_added, v_supplier_moved,
    v_survivor.price, v_after.price, v_survivor.website_price, v_after.website_price,
    v_survivor.cost, v_after.cost
  );

  -- Un grupo queda unido cuando todas sus fichas son la que queda o están unidas a ella.
  update public.product_duplicate_groups g
     set status = 'merged', merge_id = v_merge_id, decided_by = p_actor_id,
         decided_at = clock_timestamp(), updated_at = clock_timestamp()
   where g.tenant_id = p_tenant_id
     and g.status = 'pending'
     and p_survivor_id = any(g.product_ids)
     and not exists (
       select 1 from public.products p
        where p.id = any(g.product_ids)
          and p.id <> p_survivor_id
          and p.merged_into_product_id is distinct from p_survivor_id
     );

  update public.inventory_accounting_operations
     set after_snapshot = jsonb_build_object(
       'survivor', jsonb_build_object(
         'id', v_after.id, 'sku', v_after.sku, 'stock', coalesce(v_after.stock_quantity, 0),
         'cost', v_after.cost, 'price', v_after.price, 'website_price', v_after.website_price,
         'alternate_codes', to_jsonb(v_after.alternate_codes)
       ),
       'stock_moved', v_moved
     )
   where id = v_operation_id and tenant_id = p_tenant_id;

  perform public.complete_inventory_accounting_operation(
    v_operation_id, p_tenant_id,
    jsonb_build_object('merge_id', v_merge_id, 'stock_moved', v_moved)
  );

  return jsonb_build_object(
    'merge_id', v_merge_id,
    'survivor_id', p_survivor_id,
    'member_ids', to_jsonb(v_members),
    'replayed', false,
    'stock', coalesce(v_after.stock_quantity, 0),
    'stock_moved', v_moved,
    'codes_added', to_jsonb(v_codes),
    'url_aliases', v_url_moved + v_url_added,
    'supplier_aliases', v_supplier_moved,
    'cost_before', v_survivor.cost,
    'cost_after', v_after.cost,
    'price_after', v_after.price,
    'website_price_after', v_after.website_price
  );
end;
$$;

create or replace function public.merge_products_v1(
  p_survivor_id uuid,
  p_member_ids uuid[],
  p_price numeric default null,
  p_website_price numeric default null,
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
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  return private.merge_products_internal_v1(
    v_tenant_id, auth.uid(), p_survivor_id, p_member_ids,
    p_price, p_website_price, p_operation_key
  );
end;
$$;

-- Los grupos de fichas repetidas, con lo que la pantalla necesita de cada una.
create or replace function public.product_duplicate_groups_v1()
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

  return jsonb_build_object(
    'counts', (
      select jsonb_build_object(
               'sure', count(*) filter (where g.status = 'pending' and g.confidence = 'sure'),
               'review', count(*) filter (where g.status = 'pending' and g.confidence = 'review'),
               'merged', count(*) filter (where g.status = 'merged'),
               'dismissed', count(*) filter (where g.status = 'dismissed')
             )
        from public.product_duplicate_groups g
       where g.tenant_id = v_tenant_id
    ),
    'groups', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', g.id,
               'confidence', g.confidence,
               'missing', g.missing,
               'status', g.status,
               'merge_id', g.merge_id,
               'note', g.note,
               'decided_at', g.decided_at,
               'products', (
                 select jsonb_agg(jsonb_build_object(
                          'id', p.id,
                          'sku', p.sku,
                          'name', p.name,
                          'brand', p.brand,
                          'supplier_name', p.supplier_name,
                          'image_url', coalesce(p.image_url_optimized, p.image_url),
                          'stock', coalesce(p.stock_quantity, p.inventory_qty, 0),
                          'cost', p.cost,
                          'price', p.price,
                          'website_price', p.website_price,
                          'is_active', p.is_active,
                          'merged_into_product_id', p.merged_into_product_id,
                          'sold_units', coalesce(sold.units, 0),
                          'last_sold_at', sold.last_at
                        ) order by member.ordinality)
                   from unnest(g.product_ids) with ordinality as member(product_id, ordinality)
                   join public.products p
                     on p.tenant_id = v_tenant_id and p.id = member.product_id
                   left join lateral (
                     select sum(abs(m.quantity)) as units, max(m.date) as last_at
                       from public.stock_movements m
                      where m.tenant_id = v_tenant_id and m.product_id = p.id
                        and m.movement_type in ('sale', 'sales_invoice')
                   ) sold on true
               )
             ) order by
               case g.status when 'pending' then 0 when 'merged' then 1 else 2 end,
               case g.confidence when 'sure' then 0 else 1 end,
               g.decided_at desc nulls last,
               g.created_at)
        from public.product_duplicate_groups g
       where g.tenant_id = v_tenant_id
    ), '[]'::jsonb)
  );
end;
$$;

create or replace function public.product_duplicate_group_dismiss_v1(
  p_group_id uuid,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_status text;
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  update public.product_duplicate_groups g
     set status = 'dismissed',
         note = coalesce(nullif(btrim(p_note), ''), g.note),
         decided_by = auth.uid(),
         decided_at = clock_timestamp(),
         updated_at = clock_timestamp()
   where g.tenant_id = v_tenant_id
     and g.id = p_group_id
     and g.status = 'pending'
  returning g.status into v_status;
  if v_status is null then
    raise exception 'Group not found or already decided' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', p_group_id, 'status', v_status);
end;
$$;

revoke all on function private.product_merge_transfer_v1(uuid, uuid, uuid, uuid, text, uuid) from public, anon, authenticated;
revoke all on function private.product_merge_sweep_v1() from public, anon, authenticated;
revoke all on function private.product_merge_blocker_v1(uuid, uuid, uuid[]) from public, anon, authenticated;
revoke all on function private.product_merge_preview_internal_v1(uuid, uuid, uuid[]) from public, anon, authenticated;
revoke all on function private.merge_products_internal_v1(uuid, uuid, uuid, uuid[], numeric, numeric, text) from public, anon, authenticated;
revoke all on function public.product_merge_preview_v1(uuid, uuid[]) from public, anon;
revoke all on function public.merge_products_v1(uuid, uuid[], numeric, numeric, text) from public, anon;
revoke all on function public.product_duplicate_groups_v1() from public, anon;
revoke all on function public.product_duplicate_group_dismiss_v1(uuid, text) from public, anon;
grant execute on function public.product_merge_preview_v1(uuid, uuid[]) to authenticated;
grant execute on function public.merge_products_v1(uuid, uuid[], numeric, numeric, text) to authenticated;
grant execute on function public.product_duplicate_groups_v1() to authenticated;
grant execute on function public.product_duplicate_group_dismiss_v1(uuid, text) to authenticated;

comment on function public.merge_products_v1(uuid, uuid[], numeric, numeric, text) is
  'Une fichas repetidas en p_survivor_id: traspasa el stock a costo, archiva las otras con 301 web, pasa sus códigos y sus códigos de proveedor, deja un precio (p_website_price null = igual a tienda) y recalcula la tarjeta del grupo con costo promedio ponderado. p_operation_key la hace idempotente.';
comment on function public.product_merge_preview_v1(uuid, uuid[]) is
  'Lo que resultaría de unir estas fichas: stock, costo promedio del grupo, historia, direcciones y códigos de proveedor, y por qué no se puede si algo lo impide.';

commit;
