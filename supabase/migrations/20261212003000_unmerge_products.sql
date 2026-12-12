-- Separar fichas unidas (2026-12-11).
--
-- El dueño, viendo «Unir» del grupo de cadenas KMC HV410 (una plata, otra
-- gris/café): «ojo con este tipo de detalles, esas cadenas solo algunas son
-- las mismas… ojo con ese tipo de detalles en otros productos también».
-- Revisadas una por una, de las 28 uniones de la primera pasada cuatro no eran
-- el mismo producto (un eje de pedalier VP-BC73 de caja 73 con uno de 68, dos
-- asientos Radical Mountain del mismo color que MKR vende como modelos
-- distintos, un candado OnGuard «NS» con uno «NS Coil», una cámara RBX con
-- una Ornate) y en otras diez una de las fichas no decía la variante. Unir sin
-- poder separar era un candado; este archivo agrega la vuelta.
--
-- Separar no borra nada ni reescribe la historia. La ficha vuelve a ser la
-- que era:
--   * recupera el stock que le salió por la unión y por los traspasos que
--     llegaron después (`product_merge_transfer` de vuelta, a costo, sin
--     asiento), y las fichas que estaban unidas a ella vuelven a ella;
--   * vuelve a estar activa si lo estaba, sin `merged_into_product_id`;
--   * sus códigos salen de `alternate_codes` de la que quedó;
--   * sus direcciones web vuelven a apuntarle y se borra la que la unión creó
--     para su dirección de ese día;
--   * sus códigos de proveedor, su resolución de variantes, su destacado, sus
--     términos «a pedido» y su lugar en un modelo de tallas y colores vuelven
--     con lo que la unión deja anotado desde esta versión (las uniones de la
--     primera pasada no movieron ninguno: se midió);
--   * si se separan todas y nadie tocó el precio después, la que quedó vuelve
--     al precio que tenía;
--   * se recalculan las dos tarjetas de costo.
-- Las sugerencias pendientes de la lista de compras que la unión borró no
-- vuelven: la regla de stock bajo las crea de nuevo con el próximo movimiento.
--
-- El grupo vuelve a «Por revisar» con lo que falta saber, o queda descartado
-- («No son el mismo producto») para que la revisión del catálogo no lo
-- proponga otra vez.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

alter table public.product_merges
  add column if not exists repointed jsonb not null default '[]'::jsonb,
  add column if not exists url_alias_moves jsonb not null default '[]'::jsonb,
  add column if not exists url_alias_added jsonb not null default '[]'::jsonb,
  add column if not exists supplier_alias_moves jsonb not null default '[]'::jsonb,
  add column if not exists variant_edge_moves jsonb not null default '[]'::jsonb,
  add column if not exists featured_before jsonb not null default '[]'::jsonb,
  add column if not exists on_order_from uuid,
  add column if not exists model_before jsonb not null default '[]'::jsonb,
  add column if not exists model_moved_from uuid,
  add column if not exists separated_member_ids uuid[] not null default '{}'::uuid[],
  add column if not exists separated_at timestamptz;

comment on column public.product_merges.repointed is
  'Fichas que estaban unidas a una de las archivadas y pasaron a la que quedó: [{id, from}].';
comment on column public.product_merges.url_alias_moves is
  'Direcciones web que la unión pasó a la que quedó: [{id, from}]. Vacío en las uniones anteriores a 20261212003000.';
comment on column public.product_merges.url_alias_added is
  'Direcciones web que la unión creó para la dirección de cada ficha archivada: [{id, from}].';
comment on column public.product_merges.separated_member_ids is
  'Fichas de esta unión que se separaron después (product_unmerges).';

create table if not exists public.product_unmerges (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  merge_id uuid not null references public.product_merges(id),
  survivor_id uuid not null references public.products(id),
  member_ids uuid[] not null check (cardinality(member_ids) between 1 and 20),
  operation_id uuid,
  operation_key text not null,
  actor_id uuid,
  decision text not null check (decision in ('review', 'dismiss')),
  missing text,
  note text,
  stock_moved jsonb not null default '[]'::jsonb,
  codes_removed text[] not null default '{}'::text[],
  url_aliases integer not null default 0,
  group_id uuid references public.product_duplicate_groups(id),
  created_at timestamptz not null default clock_timestamp(),
  unique (tenant_id, operation_key)
);

comment on table public.product_unmerges is
  'Cada vez que se separan fichas unidas: de qué unión, cuáles, qué stock y códigos volvieron y si el grupo quedó por revisar o descartado.';

alter table public.product_unmerges enable row level security;
revoke all on public.product_unmerges from public, anon, authenticated;

-- Pasa una cantidad de una ficha a otra dentro de una operación de inventario
-- ya abierta (la vuelta de una unión). Devuelve lo traspasado.
create or replace function private.product_unmerge_transfer_v1(
  p_tenant_id uuid,
  p_from_id uuid,
  p_to_id uuid,
  p_quantity integer,
  p_operation_id uuid,
  p_reference text,
  p_actor_id uuid,
  p_unmerge_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_from public.products%rowtype;
  v_to public.products%rowtype;
  v_from_before integer;
  v_from_after integer;
  v_to_before integer;
  v_to_after integer;
  v_prev_operation text := coalesce(current_setting('app.inventory_operation_id', true), '');
  v_prev_skip text := coalesce(current_setting('app.skip_stock_adjustment_trigger', true), '');
  v_prev_document_type text := coalesce(current_setting('app.inventory_source_document_type', true), '');
  v_prev_document_id text := coalesce(current_setting('app.inventory_source_document_id', true), '');
  v_now timestamptz := clock_timestamp();
begin
  if coalesce(p_quantity, 0) = 0 then
    return 0;
  end if;

  perform 1
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.id in (p_from_id, p_to_id)
   order by p.id
   for update;

  select * into v_from from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_from_id;
  select * into v_to from public.products p
   where p.tenant_id = p_tenant_id and p.id = p_to_id;
  if v_from.id is null or v_to.id is null then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;

  v_from_before := coalesce(v_from.stock_quantity, v_from.inventory_qty, 0);
  v_from_after := v_from_before - p_quantity;
  v_to_before := coalesce(v_to.stock_quantity, v_to.inventory_qty, 0);
  v_to_after := v_to_before + p_quantity;

  perform set_config('app.inventory_operation_id', p_operation_id::text, true);
  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
  perform set_config('app.inventory_source_document_type', 'product_unmerge', true);
  perform set_config('app.inventory_source_document_id', p_unmerge_id::text, true);

  update public.products
     set inventory_qty = v_from_after, stock_quantity = v_from_after, updated_at = v_now
   where tenant_id = p_tenant_id and id = p_from_id;

  insert into public.stock_movements (
    tenant_id, product_id, type, movement_type, quantity, reference, notes,
    date, created_at, updated_at, operation_id, source_document_type,
    source_document_id, created_by, stock_before, stock_after
  ) values (
    p_tenant_id, p_from_id, case when p_quantity > 0 then 'OUT' else 'IN' end,
    'product_merge_transfer', -p_quantity, p_reference,
    format('Separada %s: su stock vuelve a esa ficha', v_to.sku),
    v_now, v_now, v_now, p_operation_id, 'product_unmerge', p_unmerge_id,
    p_actor_id, v_from_before, v_from_after
  );

  update public.products
     set inventory_qty = v_to_after, stock_quantity = v_to_after, updated_at = v_now
   where tenant_id = p_tenant_id and id = p_to_id;

  insert into public.stock_movements (
    tenant_id, product_id, type, movement_type, quantity, reference, notes,
    date, created_at, updated_at, operation_id, source_document_type,
    source_document_id, created_by, stock_before, stock_after
  ) values (
    p_tenant_id, p_to_id, case when p_quantity > 0 then 'IN' else 'OUT' end,
    'product_merge_transfer', p_quantity, p_reference,
    format('Separada de %s: vuelve su stock', v_from.sku),
    v_now, v_now, v_now, p_operation_id, 'product_unmerge', p_unmerge_id,
    p_actor_id, v_to_before, v_to_after
  );

  perform set_config('app.inventory_operation_id', v_prev_operation, true);
  perform set_config('app.skip_stock_adjustment_trigger', v_prev_skip, true);
  perform set_config('app.inventory_source_document_type', v_prev_document_type, true);
  perform set_config('app.inventory_source_document_id', v_prev_document_id, true);
  return p_quantity;
end;
$$;

-- Unir, ahora anotando lo que mueve para poder separar después. Igual que
-- 20261212001000 salvo: anota las fichas reasignadas, las direcciones web, los
-- códigos de proveedor, las aristas de variantes, el destacado, los términos
-- «a pedido» y el modelo; y la dirección web de una ficha archivada ya no le
-- quita a una tercera ficha una dirección que esa tenga.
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
  v_repointed jsonb := '[]'::jsonb;
  v_url_moves jsonb := '[]'::jsonb;
  v_url_added_rows jsonb := '[]'::jsonb;
  v_supplier_moves jsonb := '[]'::jsonb;
  v_edge_moves jsonb := '[]'::jsonb;
  v_featured_before jsonb := '[]'::jsonb;
  v_on_order_from uuid;
  v_model_before jsonb := '[]'::jsonb;
  v_model_moved_from uuid;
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
  with old as (
    select p.id, p.merged_into_product_id as from_id
      from public.products p
     where p.tenant_id = p_tenant_id
       and p.merged_into_product_id = any(v_members)
  ), moved as (
    update public.products p
       set merged_into_product_id = p_survivor_id, updated_at = clock_timestamp()
      from old
     where p.id = old.id
    returning p.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb)
    into v_repointed
    from moved;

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
  with old as (
    select a.id, a.product_id as from_id
      from public.product_url_aliases a
     where a.tenant_id = p_tenant_id
       and a.product_id = any(v_members)
  ), moved as (
    update public.product_url_aliases a
       set product_id = p_survivor_id, last_seen_at = now()
      from old
     where a.id = old.id
    returning a.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb),
         count(*)::integer
    into v_url_moves, v_url_moved
    from moved;

  with candidates as (
    select p.id as from_id,
           public.product_public_url_path(p.name, p.website_name, p.sku, p.id) as alias_path
      from public.products p
     where p.tenant_id = p_tenant_id
       and p.id = any(v_members)
  ), inserted as (
    insert into public.product_url_aliases (tenant_id, product_id, alias_path, source)
    select p_tenant_id, p_survivor_id, c.alias_path, 'merged_product'
      from candidates c
     where c.alias_path like '/%'
       and c.alias_path is distinct from public.product_public_url_path(
         v_survivor.name, v_survivor.website_name, v_survivor.sku, v_survivor.id
       )
    on conflict (tenant_id, alias_path) do nothing
    returning id, alias_path
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'from', c.from_id)), '[]'::jsonb),
         count(*)::integer
    into v_url_added_rows, v_url_added
    from inserted i
    join candidates c on c.alias_path = i.alias_path;

  -- Códigos de proveedor y resolución de variantes: la próxima compra la reconoce.
  with old as (
    select a.id, a.product_id as from_id
      from public.supplier_product_aliases a
     where a.tenant_id = p_tenant_id
       and a.product_id = any(v_members)
  ), moved as (
    update public.supplier_product_aliases a
       set product_id = p_survivor_id, updated_at = clock_timestamp(),
           updated_by = coalesce(p_actor_id, a.updated_by)
      from old
     where a.id = old.id
    returning a.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb),
         count(*)::integer
    into v_supplier_moves, v_supplier_moved
    from moved;

  with old as (
    select e.id, e.product_id as from_id
      from public.supplier_variant_resolution_edges e
     where e.tenant_id = p_tenant_id
       and e.product_id = any(v_members)
  ), moved as (
    update public.supplier_variant_resolution_edges e
       set product_id = p_survivor_id
      from old
     where e.id = old.id
    returning e.id, old.from_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', moved.id, 'from', moved.from_id)), '[]'::jsonb)
    into v_edge_moves
    from moved;

  -- Destacado de la tienda: uno, el de la que queda.
  select coalesce(jsonb_agg(to_jsonb(f)), '[]'::jsonb) into v_featured_before
    from public.featured_products f
   where f.tenant_id = p_tenant_id and f.product_id = any(v_members);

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
    select t2.product_id into v_on_order_from
      from public.product_on_order_terms t2
     where t2.tenant_id = p_tenant_id and t2.product_id = any(v_members)
     order by t2.updated_at desc nulls last
     limit 1;
    if v_on_order_from is not null then
      update public.product_on_order_terms t
         set product_id = p_survivor_id
       where t.product_id = v_on_order_from;
    end if;
  end if;

  select coalesce(jsonb_agg(to_jsonb(mm)), '[]'::jsonb) into v_model_before
    from public.product_model_members mm
   where mm.tenant_id = p_tenant_id and mm.product_id = any(v_members);

  if not exists (select 1 from public.product_model_members mm
                  where mm.product_id = p_survivor_id) then
    select mm2.product_id into v_model_moved_from
      from public.product_model_members mm2
     where mm2.tenant_id = p_tenant_id and mm2.product_id = any(v_members)
     order by mm2.created_at
     limit 1;
    if v_model_moved_from is not null then
      update public.product_model_members mm
         set product_id = p_survivor_id
       where mm.product_id = v_model_moved_from;
    end if;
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
    cost_before, cost_after, repointed, url_alias_moves, url_alias_added,
    supplier_alias_moves, variant_edge_moves, featured_before, on_order_from,
    model_before, model_moved_from
  ) values (
    v_merge_id, p_tenant_id, p_survivor_id, v_members, v_operation_id, v_key,
    p_actor_id, v_moved, v_codes, v_url_moved + v_url_added, v_supplier_moved,
    v_survivor.price, v_after.price, v_survivor.website_price, v_after.website_price,
    v_survivor.cost, v_after.cost, v_repointed, v_url_moves, v_url_added_rows,
    v_supplier_moves, v_edge_moves, v_featured_before, v_on_order_from,
    v_model_before, v_model_moved_from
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

-- Separa fichas de una unión. p_member_ids null = todas las que siguen unidas.
-- p_decision: 'review' (el grupo vuelve a «Por revisar» con p_missing) o
-- 'dismiss' (no son el mismo producto; queda descartado con p_note).
create or replace function private.unmerge_products_internal_v1(
  p_tenant_id uuid,
  p_actor_id uuid,
  p_merge_id uuid,
  p_member_ids uuid[],
  p_decision text,
  p_missing text,
  p_note text,
  p_operation_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_merge public.product_merges%rowtype;
  v_unmerge_id uuid := gen_random_uuid();
  v_key text;
  v_existing public.product_unmerges%rowtype;
  v_decision text := lower(coalesce(nullif(btrim(p_decision), ''), 'review'));
  v_missing text := nullif(btrim(coalesce(p_missing, '')), '');
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_members uuid[];
  v_returning uuid[];
  v_departing uuid[];
  v_survivor public.products%rowtype;
  v_after public.products%rowtype;
  v_merge_operation public.inventory_accounting_operations%rowtype;
  v_merge_started timestamptz;
  v_pre_codes text[];
  v_operation_id uuid;
  v_before jsonb;
  v_member record;
  v_qty integer;
  v_moved jsonb := '[]'::jsonb;
  v_codes_removed text[];
  v_url_back integer := 0;
  v_url_removed integer := 0;
  v_rows integer;
  v_all_separated boolean;
  v_group public.product_duplicate_groups%rowtype;
  v_group_id uuid;
  v_remaining_ids uuid[];
begin
  if p_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;
  if v_decision not in ('review', 'dismiss') then
    raise exception 'Decisión inválida: review o dismiss' using errcode = '22023';
  end if;
  if length(coalesce(v_missing, '')) > 300 or length(coalesce(v_note, '')) > 500 then
    raise exception 'Texto demasiado largo' using errcode = '22023';
  end if;

  v_key := coalesce(nullif(btrim(p_operation_key), ''), 'unmerge_products:' || v_unmerge_id::text);
  if length(v_key) > 200 then
    raise exception 'operation_key_too_long' using errcode = '22023';
  end if;

  select * into v_existing from public.product_unmerges u
   where u.tenant_id = p_tenant_id and u.operation_key = v_key;
  if found then
    return jsonb_build_object(
      'unmerge_id', v_existing.id, 'merge_id', v_existing.merge_id,
      'survivor_id', v_existing.survivor_id, 'member_ids', to_jsonb(v_existing.member_ids),
      'replayed', true, 'decision', v_existing.decision,
      'stock_moved', v_existing.stock_moved, 'group_id', v_existing.group_id
    );
  end if;

  select * into v_merge from public.product_merges m
   where m.tenant_id = p_tenant_id and m.id = p_merge_id
   for update;
  if v_merge.id is null then
    raise exception 'Unión no encontrada' using errcode = 'P0002';
  end if;

  select coalesce(array_agg(distinct m order by m), '{}'::uuid[]) into v_members
    from unnest(coalesce(p_member_ids, v_merge.member_ids)) m
   where m = any(v_merge.member_ids)
     and not (m = any(v_merge.separated_member_ids));
  if cardinality(v_members) = 0 then
    raise exception 'Esas fichas no están en esta unión o ya se separaron' using errcode = '22023';
  end if;

  -- Las fichas que esta unión reasignó desde una de las que se separan vuelven con ella.
  select coalesce(array_agg(distinct (r->>'id')::uuid), '{}'::uuid[]) into v_returning
    from jsonb_array_elements(v_merge.repointed) r
   where (r->>'from')::uuid = any(v_members);
  v_departing := v_members || v_returning;

  perform 1
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.id = any(v_departing || v_merge.survivor_id)
   order by p.id
   for update;

  if exists (select 1 from public.products p
              where p.tenant_id = p_tenant_id and p.id = any(v_members)
                and p.merged_into_product_id is distinct from v_merge.survivor_id) then
    raise exception 'Una de las fichas ya no está unida a esta' using errcode = '23514';
  end if;

  select * into v_survivor from public.products p
   where p.tenant_id = p_tenant_id and p.id = v_merge.survivor_id;
  if v_survivor.id is null then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;

  select * into v_merge_operation from public.inventory_accounting_operations o
   where o.tenant_id = p_tenant_id and o.id = v_merge.operation_id;
  v_merge_started := coalesce(v_merge_operation.created_at, v_merge.created_at - interval '10 minutes');
  select coalesce(array_agg(btrim(c)), '{}'::text[]) into v_pre_codes
    from jsonb_array_elements_text(
      case jsonb_typeof(v_merge_operation.before_snapshot->'survivor'->'alternate_codes')
        when 'array' then v_merge_operation.before_snapshot->'survivor'->'alternate_codes'
        else '[]'::jsonb
      end
    ) c;

  v_before := jsonb_build_object(
    'merge_id', v_merge.id,
    'survivor', jsonb_build_object(
      'id', v_survivor.id, 'sku', v_survivor.sku,
      'stock', coalesce(v_survivor.stock_quantity, 0), 'cost', v_survivor.cost,
      'price', v_survivor.price, 'website_price', v_survivor.website_price,
      'alternate_codes', to_jsonb(v_survivor.alternate_codes)
    ),
    'members', (
      select jsonb_agg(jsonb_build_object(
               'id', p.id, 'sku', p.sku, 'stock', coalesce(p.stock_quantity, 0),
               'cost', p.cost, 'is_active', p.is_active,
               'merged_into_product_id', p.merged_into_product_id
             ) order by p.sku)
        from public.products p
       where p.tenant_id = p_tenant_id and p.id = any(v_departing)
    )
  );

  insert into public.inventory_accounting_operations (
    tenant_id, operation_key, source_channel, action, document_type,
    document_id, actor_id, executor, before_snapshot, context
  ) values (
    p_tenant_id, v_key, case when p_actor_id is null then 'agent' else 'erp' end,
    'unmerge_products', 'product_merge', v_merge.id, p_actor_id,
    'unmerge_products_v1', v_before,
    jsonb_build_object(
      'merge_id', v_merge.id,
      'unmerge_id', v_unmerge_id,
      'survivor_id', v_merge.survivor_id,
      'member_ids', to_jsonb(v_members),
      'decision', v_decision,
      'accounting_effect', 'none_transfer_at_average_cost'
    )
  ) returning id into v_operation_id;

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id, 'accepted', 'completed', 'product_merge', v_merge.id,
    jsonb_build_object('members', cardinality(v_members), 'decision', v_decision)
  );
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id, 'source_snapshotted', 'completed', 'product_merge', v_merge.id,
    v_before
  );

  -- 1. Salen del grupo: activas si lo estaban, sin la que quedó.
  update public.products p
     set merged_into_product_id = null,
         merged_at = null,
         is_active = coalesce((
           select (x->>'is_active')::boolean
             from jsonb_array_elements(
               case jsonb_typeof(v_merge_operation.before_snapshot->'members')
                 when 'array' then v_merge_operation.before_snapshot->'members'
                 else '[]'::jsonb
               end
             ) x
            where x->>'id' = p.id::text
            limit 1
         ), true),
         updated_at = clock_timestamp()
   where p.tenant_id = p_tenant_id
     and p.id = any(v_members);

  update public.products p
     set merged_into_product_id = (r->>'from')::uuid, updated_at = clock_timestamp()
    from jsonb_array_elements(v_merge.repointed) r
   where p.tenant_id = p_tenant_id
     and p.id = (r->>'id')::uuid
     and (r->>'from')::uuid = any(v_members)
     and p.merged_into_product_id = v_merge.survivor_id;

  -- 2. El stock que les salió por la unión y por los traspasos de después.
  for v_member in
    select p.id, p.sku,
           case when p.id = any(v_members) then p.id else p.merged_into_product_id end as target_id
      from public.products p
     where p.tenant_id = p_tenant_id and p.id = any(v_departing)
     order by p.id
  loop
    select coalesce(-sum(m.quantity), 0)::integer into v_qty
      from public.stock_movements m
     where m.tenant_id = p_tenant_id
       and m.product_id = v_member.id
       and m.movement_type = 'product_merge_transfer'
       and m.source_document_type = 'product_merge'
       and m.source_document_id = v_merge.survivor_id
       and m.created_at >= v_merge_started;
    if v_qty <> 0 and v_member.target_id is not null then
      perform private.product_unmerge_transfer_v1(
        p_tenant_id, v_merge.survivor_id, v_member.target_id, v_qty, v_operation_id,
        'product_unmerge:' || v_unmerge_id::text, p_actor_id, v_unmerge_id
      );
      v_moved := v_moved || jsonb_build_array(jsonb_build_object(
        'product_id', v_member.target_id, 'from_product_id', v_member.id,
        'sku', v_member.sku, 'quantity', v_qty
      ));
    end if;
  end loop;

  -- 3. Sus códigos dejan de identificar a la que quedó, salvo los de una ficha
  --    que sigue en el grupo o los que ya tenía antes de unir.
  select coalesce(array_agg(distinct d.code order by d.code), '{}'::text[]) into v_codes_removed
    from (
      select btrim(c) as code
        from public.products p
       cross join lateral unnest(
         array[p.sku, p.barcode, p.gtin] || coalesce(p.alternate_codes, '{}'::text[])
       ) c
       where p.tenant_id = p_tenant_id and p.id = any(v_departing)
    ) d
   where d.code is not null
     and d.code <> ''
     and d.code = any(coalesce(v_survivor.alternate_codes, '{}'::text[]))
     and not (d.code = any(v_pre_codes))
     and not exists (
       select 1
         from public.products s
        cross join lateral unnest(
          array[s.sku, s.barcode, s.gtin] || coalesce(s.alternate_codes, '{}'::text[])
        ) sc
        where s.tenant_id = p_tenant_id
          and s.merged_into_product_id = v_merge.survivor_id
          and btrim(sc) = d.code
     );

  update public.products p
     set alternate_codes = array(
           select c from unnest(coalesce(p.alternate_codes, '{}'::text[])) c
            where not (c = any(v_codes_removed))
            order by c
         ),
         updated_at = clock_timestamp()
   where p.tenant_id = p_tenant_id and p.id = v_merge.survivor_id;

  -- 4. Direcciones web: vuelven las suyas; se borra la que creó la unión.
  update public.product_url_aliases a
     set product_id = (r->>'from')::uuid, last_seen_at = now()
    from jsonb_array_elements(v_merge.url_alias_moves) r
   where a.tenant_id = p_tenant_id
     and a.id = (r->>'id')::uuid
     and a.product_id = v_merge.survivor_id
     and (r->>'from')::uuid = any(v_departing);
  get diagnostics v_rows = row_count;
  v_url_back := v_url_back + v_rows;

  if jsonb_array_length(v_merge.url_alias_moves) = 0 then
    -- Uniones anteriores a esta versión: la dirección es suya si lleva su id o
    -- termina en su SKU (así las arma product_public_url_path).
    update public.product_url_aliases a
       set product_id = p.id, last_seen_at = now()
      from public.products p
     where a.tenant_id = p_tenant_id
       and a.product_id = v_merge.survivor_id
       and coalesce(a.source, '') <> 'merged_product'
       and p.tenant_id = p_tenant_id
       and p.id = any(v_members)
       and (
         position(p.id::text in a.alias_path) > 0
         or (
           nullif(btrim(p.sku), '') is not null
           and right(a.alias_path, length(btrim(p.sku)) + 1) = '/' || btrim(p.sku)
         )
       );
    get diagnostics v_rows = row_count;
    v_url_back := v_url_back + v_rows;
  end if;

  delete from public.product_url_aliases a
   using jsonb_array_elements(v_merge.url_alias_added) r
   where a.tenant_id = p_tenant_id
     and a.id = (r->>'id')::uuid
     and a.product_id = v_merge.survivor_id
     and (r->>'from')::uuid = any(v_departing);
  get diagnostics v_rows = row_count;
  v_url_removed := v_url_removed + v_rows;

  if jsonb_array_length(v_merge.url_alias_added) = 0 then
    delete from public.product_url_aliases a
     using public.products p
     where a.tenant_id = p_tenant_id
       and a.product_id = v_merge.survivor_id
       and a.source = 'merged_product'
       and p.tenant_id = p_tenant_id
       and p.id = any(v_members)
       and (
         a.alias_path = public.product_public_url_path(p.name, p.website_name, p.sku, p.id)
         or (
           nullif(btrim(p.sku), '') is not null
           and right(a.alias_path, length(btrim(p.sku)) + 1) = '/' || btrim(p.sku)
         )
       );
    get diagnostics v_rows = row_count;
    v_url_removed := v_url_removed + v_rows;
  end if;

  -- 5. Códigos de proveedor y aristas de variantes que la unión movió.
  update public.supplier_product_aliases a
     set product_id = (r->>'from')::uuid, updated_at = clock_timestamp(),
         updated_by = coalesce(p_actor_id, a.updated_by)
    from jsonb_array_elements(v_merge.supplier_alias_moves) r
   where a.tenant_id = p_tenant_id
     and a.id = (r->>'id')::uuid
     and a.product_id = v_merge.survivor_id
     and (r->>'from')::uuid = any(v_departing);

  update public.supplier_variant_resolution_edges e
     set product_id = (r->>'from')::uuid
    from jsonb_array_elements(v_merge.variant_edge_moves) r
   where e.tenant_id = p_tenant_id
     and e.id = (r->>'id')::uuid
     and e.product_id = v_merge.survivor_id
     and (r->>'from')::uuid = any(v_departing);

  -- 6. Destacado, «a pedido» y modelo de tallas y colores.
  update public.featured_products f
     set product_id = (r->>'product_id')::uuid
    from jsonb_array_elements(v_merge.featured_before) r
   where f.tenant_id = p_tenant_id
     and f.id = (r->>'id')::uuid
     and f.product_id = v_merge.survivor_id
     and (r->>'product_id')::uuid = any(v_members);

  insert into public.featured_products (id, product_id, active, order_index, created_at, tenant_id)
  select (r->>'id')::uuid, (r->>'product_id')::uuid, (r->>'active')::boolean,
         (r->>'order_index')::integer, (r->>'created_at')::timestamptz, p_tenant_id
    from jsonb_array_elements(v_merge.featured_before) r
   where (r->>'product_id')::uuid = any(v_members)
     and not exists (select 1 from public.featured_products f where f.id = (r->>'id')::uuid)
  on conflict do nothing;

  if v_merge.on_order_from = any(v_members)
     and not exists (select 1 from public.product_on_order_terms t
                      where t.product_id = v_merge.on_order_from) then
    update public.product_on_order_terms t
       set product_id = v_merge.on_order_from
     where t.tenant_id = p_tenant_id
       and t.product_id = v_merge.survivor_id;
  end if;

  if v_merge.model_moved_from = any(v_members)
     and not exists (select 1 from public.product_model_members mm
                      where mm.product_id = v_merge.model_moved_from) then
    update public.product_model_members mm
       set product_id = v_merge.model_moved_from
     where mm.tenant_id = p_tenant_id
       and mm.product_id = v_merge.survivor_id
       and mm.model_id = (
         select (r->>'model_id')::uuid
           from jsonb_array_elements(v_merge.model_before) r
          where (r->>'product_id')::uuid = v_merge.model_moved_from
          limit 1
       );
  end if;

  insert into public.product_model_members (product_id, tenant_id, model_id, options, position, created_at)
  select (r->>'product_id')::uuid, p_tenant_id, (r->>'model_id')::uuid, r->'options',
         (r->>'position')::integer, (r->>'created_at')::timestamptz
    from jsonb_array_elements(v_merge.model_before) r
   where (r->>'product_id')::uuid = any(v_members)
     and (r->>'product_id')::uuid is distinct from v_merge.model_moved_from
  on conflict do nothing;

  -- 7. El precio que la unión le puso a la que quedó, si se separan todas y
  --    nadie lo cambió después.
  v_all_separated := not exists (
    select 1 from unnest(v_merge.member_ids) m
     where not (m = any(v_merge.separated_member_ids || v_members))
  );
  if v_all_separated
     and (v_survivor.price is not distinct from v_merge.price_after)
     and (v_survivor.website_price is not distinct from v_merge.website_price_after)
     and (
       v_merge.price_before is distinct from v_merge.price_after
       or v_merge.website_price_before is distinct from v_merge.website_price_after
     ) then
    update public.products p
       set price = coalesce(v_merge.price_before, p.price),
           website_price = v_merge.website_price_before,
           updated_at = clock_timestamp()
     where p.tenant_id = p_tenant_id and p.id = v_merge.survivor_id;
  end if;

  -- 8. Las dos tarjetas, enteras.
  perform private.product_cost_ledger_rebuild_v1(
    p_tenant_id, array[v_merge.survivor_id] || v_departing, true
  );

  update public.product_merges m
     set separated_member_ids = array(
           select distinct x from unnest(m.separated_member_ids || v_members) x order by x
         ),
         separated_at = clock_timestamp()
   where m.id = v_merge.id;

  -- 9. El grupo: vuelve a «Por revisar» o queda descartado.
  select * into v_group
    from public.product_duplicate_groups g
   where g.tenant_id = p_tenant_id and g.merge_id = v_merge.id
   order by g.updated_at desc
   limit 1
   for update;

  if v_group.id is not null then
    select coalesce(array_agg(x order by o), '{}'::uuid[]) into v_remaining_ids
      from unnest(v_group.product_ids) with ordinality u(x, o)
     where not (x = any(v_members));
  end if;

  if v_group.id is not null and (v_all_separated or cardinality(v_remaining_ids) < 2) then
    update public.product_duplicate_groups g
       set status = case when v_decision = 'dismiss' then 'dismissed' else 'pending' end,
           confidence = 'review',
           missing = case when v_decision = 'review' then coalesce(v_missing, g.missing) else g.missing end,
           note = coalesce(v_note, g.note),
           merge_id = null,
           decided_by = case when v_decision = 'dismiss' then p_actor_id end,
           decided_at = case when v_decision = 'dismiss' then clock_timestamp() end,
           updated_at = clock_timestamp()
     where g.id = v_group.id
    returning g.id into v_group_id;
  else
    if v_group.id is not null then
      update public.product_duplicate_groups g
         set product_ids = v_remaining_ids, updated_at = clock_timestamp()
       where g.id = v_group.id;
    end if;
    insert into public.product_duplicate_groups (
      tenant_id, product_ids, confidence, missing, status, note, source,
      decided_by, decided_at
    ) values (
      p_tenant_id, array[v_merge.survivor_id] || v_members, 'review',
      case when v_decision = 'review' then v_missing end,
      case when v_decision = 'dismiss' then 'dismissed' else 'pending' end,
      v_note, 'unmerge',
      case when v_decision = 'dismiss' then p_actor_id end,
      case when v_decision = 'dismiss' then clock_timestamp() end
    ) returning id into v_group_id;
  end if;

  select * into v_after from public.products p
   where p.tenant_id = p_tenant_id and p.id = v_merge.survivor_id;

  insert into public.product_unmerges (
    id, tenant_id, merge_id, survivor_id, member_ids, operation_id, operation_key,
    actor_id, decision, missing, note, stock_moved, codes_removed, url_aliases, group_id
  ) values (
    v_unmerge_id, p_tenant_id, v_merge.id, v_merge.survivor_id, v_members, v_operation_id,
    v_key, p_actor_id, v_decision, v_missing, v_note, v_moved, v_codes_removed,
    v_url_back + v_url_removed, v_group_id
  );

  update public.inventory_accounting_operations
     set after_snapshot = jsonb_build_object(
       'survivor', jsonb_build_object(
         'id', v_after.id, 'sku', v_after.sku, 'stock', coalesce(v_after.stock_quantity, 0),
         'cost', v_after.cost, 'price', v_after.price, 'website_price', v_after.website_price,
         'alternate_codes', to_jsonb(v_after.alternate_codes)
       ),
       'stock_moved', v_moved,
       'codes_removed', to_jsonb(v_codes_removed)
     )
   where id = v_operation_id and tenant_id = p_tenant_id;

  perform public.complete_inventory_accounting_operation(
    v_operation_id, p_tenant_id,
    jsonb_build_object('unmerge_id', v_unmerge_id, 'merge_id', v_merge.id, 'stock_moved', v_moved)
  );

  return jsonb_build_object(
    'unmerge_id', v_unmerge_id,
    'merge_id', v_merge.id,
    'survivor_id', v_merge.survivor_id,
    'member_ids', to_jsonb(v_members),
    'replayed', false,
    'decision', v_decision,
    'stock_moved', v_moved,
    'codes_removed', to_jsonb(v_codes_removed),
    'url_aliases', v_url_back + v_url_removed,
    'group_id', v_group_id,
    'survivor_stock', coalesce(v_after.stock_quantity, 0),
    'survivor_negative', coalesce(v_after.stock_quantity, 0) < 0
  );
end;
$$;

create or replace function public.unmerge_products_v1(
  p_merge_id uuid,
  p_member_ids uuid[] default null,
  p_decision text default 'review',
  p_missing text default null,
  p_note text default null,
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
  return private.unmerge_products_internal_v1(
    v_tenant_id, auth.uid(), p_merge_id, p_member_ids,
    p_decision, p_missing, p_note, p_operation_key
  );
end;
$$;

revoke all on function private.product_unmerge_transfer_v1(uuid, uuid, uuid, integer, uuid, text, uuid, uuid) from public, anon, authenticated;
revoke all on function private.merge_products_internal_v1(uuid, uuid, uuid, uuid[], numeric, numeric, text) from public, anon, authenticated;
revoke all on function private.unmerge_products_internal_v1(uuid, uuid, uuid, uuid[], text, text, text, text) from public, anon, authenticated;
revoke all on function public.unmerge_products_v1(uuid, uuid[], text, text, text, text) from public, anon;
grant execute on function public.unmerge_products_v1(uuid, uuid[], text, text, text, text) to authenticated;

comment on function public.unmerge_products_v1(uuid, uuid[], text, text, text, text) is
  'Separa fichas de una unión (p_member_ids null = todas): les devuelve el stock a costo, la actividad, sus códigos y direcciones web, recalcula las dos tarjetas y deja el grupo por revisar (p_decision review, p_missing) o descartado (dismiss, p_note). p_operation_key la hace idempotente.';

commit;
