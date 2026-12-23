-- El mismo repuesto, más barato o mejor, en «Ajustar presupuesto» (2026-12-22, R-179).
--
-- Contrato: BIKE_WORKSHOP_MASTER_SCHEMA.md §7.6. A «¿no hay algo más barato?» sólo se podía contestar
-- sacando el trabajo. En 100 de 298 trabajos de 180 días había en la bodega otro repuesto para lo
-- mismo, al menos 25 % más barato. Cada línea de repuesto dice ahora con qué más se hace, y
-- cambiarlo va en la misma orden que lo que queda para después: [{"id": línea, "to": producto}].
--
-- Qué sirve para lo mismo lo dicen las familias de «Lo que no puede faltar» (`stock_need_products`),
-- y se ofrece sólo lo que está en la bodega sin otro trabajo que lo espere. La persona elige: las
-- familias ordenan por uso, no certifican que calce.
--
-- Lo que la línea cobra sobre el catálogo se conserva, de a $500: en la mitad de los repuestos (184 de
-- 366 en 120 días) ponerlo va dentro del precio.
--
-- Mismo interruptor: `company_settings` `quote_kinds` = `on`. Ver
-- supabase/tests/the_same_part_for_less.sql.
begin;
set local lock_timeout = '5s';

-- Con qué otro repuesto se hace lo mismo en esa línea, y a cuánto quedaría.
create function public.same_part_options_internal(p_tenant uuid, p_item_id uuid)
returns table (product_id uuid, name text, brand text, sku text, price numeric, stock integer)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select product.id, btrim(regexp_replace(product.name, '\s+', ' ', 'g')), coalesce(nullif(btrim(brand.name), ''), nullif(btrim(product.brand), '')), product.sku, now_at.price, free.units
    from public.mechanic_job_items item
    join public.products current on current.id = item.product_id and current.tenant_id = p_tenant
    join public.stock_need_products mine on mine.tenant_id = p_tenant and mine.product_id = item.product_id
    join public.stock_need_products other on other.tenant_id = p_tenant and other.need_key = mine.need_key and other.product_id <> mine.product_id
    join public.products product on product.id = other.product_id and product.tenant_id = p_tenant
    left join public.product_brands brand on brand.id = product.brand_id
   cross join lateral (select round(product.price) + case when current.price > 0 then round(greatest(item.unit_price - current.price, 0) / 500) * 500 else 0 end as price) now_at
   cross join lateral (select public.inventory_available_quantity_v1(p_tenant, product.id) as units) free
   where item.id = p_item_id and item.tenant_id = p_tenant and public.quote_kinds_on_internal(p_tenant)
     and product.is_active and product.merged_into_product_id is null and not coalesce(product.is_service, false)
     and product.price > 0 and free.units >= greatest(item.quantity, 1)
     -- $10 menos no es otra opción.
     and abs(now_at.price - item.unit_price) >= 500
$$;

-- Lo mismo, como lo leen la hoja y el asistente. Nulo si no hay con qué.
create function public.line_same_part_internal(p_tenant uuid, p_item_id uuid)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object('name', btrim(regexp_replace(item.product_name, '\s+', ' ', 'g')), 'brand', coalesce(nullif(btrim(brand.name), ''), nullif(btrim(product.brand), '')), 'others', others.list)
    from public.mechanic_job_items item
    join public.products product on product.id = item.product_id and product.tenant_id = p_tenant
    left join public.product_brands brand on brand.id = product.brand_id
   cross join lateral (
     select jsonb_agg(jsonb_build_object('product_id', one.product_id, 'name', one.name, 'brand', one.brand, 'price', one.price, 'amount', round(one.price * item.quantity), 'stock', one.stock)
              order by one.price, one.name) as list
       from public.same_part_options_internal(p_tenant, item.id) one) others
   where item.id = p_item_id and item.tenant_id = p_tenant and others.list is not null
$$;

create function public.job_quote_swaps_internal(p_out jsonb)
returns table (id uuid, product_id uuid)
language sql immutable set search_path = pg_catalog, pg_temp as $$
  select distinct on (1) (raw.value->>'id')::uuid, (raw.value->>'to')::uuid
    from jsonb_array_elements(case when jsonb_typeof(p_out) = 'array' then p_out else '[]'::jsonb end) raw
   where raw.value->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and raw.value->>'to' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   order by 1, 2
$$;

-- Lo que cambia de repuesto no queda para después.
create or replace function public.job_quote_out_internal(p_out jsonb)
returns table (id uuid, side text)
language sql immutable set search_path = pg_catalog, pg_temp as $$
  select one.id, case when bool_or(one.side is null) or count(distinct one.side) > 1 then null else min(one.side) end
    from (
      select (raw.value->>'id')::uuid as id, nullif(btrim(raw.value->>'side'), '') as side
        from jsonb_array_elements(case when jsonb_typeof(p_out) = 'array' then p_out else '[]'::jsonb end) raw
       where raw.value->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         and not raw.value ? 'to'
    ) one
   group by one.id
$$;

-- Ese repuesto sigue en la bodega y es para esa línea.
create function public.job_quote_swaps_ok_internal(p_tenant uuid, p_job_id uuid, p_out jsonb)
returns boolean language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select not exists (
    select from public.job_quote_swaps_internal(p_out) swap
     where not exists (select from public.mechanic_job_items item cross join lateral public.same_part_options_internal(p_tenant, item.id) one
                        where item.id = swap.id and item.tenant_id = p_tenant and item.job_id = p_job_id and one.product_id = swap.product_id))
$$;

-- Las líneas como quedan con otro repuesto. El cliente lee la marca: «Disco de freno Tanke».
create function public.job_quote_lines_with_internal(p_tenant_id uuid, p_job_id uuid, p_out jsonb)
returns table (item_id uuid, rank integer, ord bigint, name text, part text, quantity numeric, unit_price numeric, amount numeric, sides text[], side text, reason text, side_reasons jsonb, safety boolean, says text)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select line.item_id, line.rank, line.ord, coalesce(new.called, line.name), line.part, line.quantity, coalesce(other.price, line.unit_price), coalesce(other.price * line.quantity, line.amount),
         line.sides, line.side, line.reason, line.side_reasons, line.safety, case when new.called is null then line.says else replace(line.says, line.name, new.called) end
    from public.job_quote_lines_internal(p_tenant_id, p_job_id) line
    left join (
      select swap.id, item.product_name as was, one.name, one.brand, one.price
        from public.job_quote_swaps_internal(p_out) swap
        join public.mechanic_job_items item on item.id = swap.id and item.tenant_id = p_tenant_id
       cross join lateral public.same_part_options_internal(p_tenant_id, item.id) one
       where one.product_id = swap.product_id) other on other.id = line.item_id
   cross join lateral (
     select case when other.id is null then null
              -- Una línea que se llama como el producto pasa a llamarse como el nuevo.
              when line.name = public.job_line_short_name_internal(false, null, other.was) then public.job_line_short_name_internal(false, null, other.name)
              else concat_ws(' ', line.name, other.brand) end as called) new
$$;

do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    -- El mensaje, con el repuesto que va a llevar.
    ('public.job_quote_text_internal(mechanic_jobs,text,jsonb)', $a$public.job_quote_lines_internal(p_job.tenant_id, p_job.id) line$a$, $b$public.job_quote_lines_with_internal(p_job.tenant_id, p_job.id, p_out) line$b$),

    -- La hoja: con qué más se hace cada línea.
    ('public.job_quote_adjust_v1(uuid,uuid,jsonb)', $a$jsonb_build_object('kind', needs.kind, 'place', needs.place)$a$,
     $b$jsonb_build_object('kind', needs.kind, 'place', needs.place, 'part', public.line_same_part_internal(v_tenant, line.item_id))$b$),
    -- Si ese repuesto ya no está, el mensaje no trae su huella y la hoja se vuelve a leer.
    ('public.job_quote_adjust_v1(uuid,uuid,jsonb)', $a$    return jsonb_build_object('ok', true, 'seen', public.job_quote_seen_internal(v_tenant, v_job.id))$a$,
     $b$    return jsonb_build_object('ok', true, 'seen', case when public.job_quote_swaps_ok_internal(v_tenant, v_job.id, p_out) then public.job_quote_seen_internal(v_tenant, v_job.id) end)$b$),

    -- El asistente: el más barato y el mejor, con lo que costaría la línea.
    ('public.job_quote_kinds_internal(uuid,uuid,numeric)', $a$'lowest', case when w.lowest < w.amount then round(w.lowest) end))$a$,
     $b$'lowest', case when w.lowest < w.amount then round(w.lowest) end,
           'other_parts', (select jsonb_agg(jsonb_build_object('name', other.one->>'name', 'amount', other.one->'amount') order by other.i)
              from (select part.part->'others' as list from (select public.line_same_part_internal(p_tenant, w.item_id) as part) part) same
             cross join lateral jsonb_array_elements(same.list) with ordinality other(one, i) where other.i in (1, jsonb_array_length(same.list)))))$b$),

    -- Aplicarlo: se comprueba, se cambia y queda dicho, en la misma orden.
    ('public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', $a$  v_names text;
$a$, $b$  v_names text;
  v_swapped text;
$b$),
    ('public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', $a$    select 1 from jsonb_array_elements(p_out) raw
     where $a$, $b$    select 1 from jsonb_array_elements(p_out) raw
     where raw.value ? 'to' and coalesce(raw.value->>'to', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or $b$),
    ('public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', $a$(gone.side is not null and not coalesce(gone.side = any (line.sides), false))) then$a$,
     $b$(gone.side is not null and not coalesce(gone.side = any (line.sides), false)))
     or not public.job_quote_swaps_ok_internal(v_tenant, v_job.id, p_out) then$b$),
    ('public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', $a$  begin
    for v_line in
      select line.item_id, line.name, line.sides, gone.side$a$, $b$  begin
    for v_line in
      select item.id as item_id, line.name, item.product_id as was_id, one.product_id, one.name as product_name, one.sku, one.price,
             coalesce(public.line_same_part_internal(v_tenant, item.id)->>'brand', public.job_line_short_name_internal(false, null, item.product_name)) as was_called,
             coalesce(one.brand, public.job_line_short_name_internal(false, null, one.name)) as called
        from public.job_quote_swaps_internal(p_out) swap
        join public.job_quote_lines_internal(v_tenant, v_job.id) line on line.item_id = swap.id
        join public.mechanic_job_items item on item.id = swap.id and item.tenant_id = v_tenant
       cross join lateral public.same_part_options_internal(v_tenant, item.id) one
       where one.product_id = swap.product_id
       order by line.rank, line.ord
    loop
      update public.mechanic_job_items item
         set product_id = v_line.product_id, product_name = v_line.product_name, product_sku = v_line.sku, unit_price = v_line.price
       where item.id = v_line.item_id and item.tenant_id = v_tenant;
      -- El de antes no quedó fuera: lo reemplaza éste.
      update public.mechanic_job_declined_items gone
         set restored_at = clock_timestamp(), restored_by = v_actor, restored_item_id = v_line.item_id
       where gone.tenant_id = v_tenant and gone.item_id = v_line.item_id and gone.product_id = v_line.was_id and gone.origin = 'left' and gone.restored_at is null;
      v_swapped := concat_ws(', ', v_swapped, v_line.name || ': ' || v_line.was_called || ' → ' || v_line.called);
    end loop;

    for v_line in
      select line.item_id, line.name, line.sides, gone.side$b$),
    ('public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', $a$    if v_names is not null then$a$, $b$    if v_names is not null or v_swapped is not null then$b$),
    ('public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', $a$ || ' · para después: ' || v_names, 500)$a$, $b$ || coalesce(' · ' || v_swapped, '') || coalesce(' · para después: ' || v_names, ''), 500)$b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %: %', change.fn, left(change.anchor, 60);
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;

comment on function public.job_quote_kinds_v1(uuid, numeric) is
  'Presupuestos de un trabajo: esencial (lo que pidió y lo que no puede esperar, con el trabajo que alcanza), recomendado (además lo que conviene) y completo (todo, también lo que pide el diagnóstico y nadie puso). Sirve para «algo más barato», «lo básico», «qué puede esperar» o «tiene $40.000»: en p_up_to va lo que el cliente puede gastar. works numera cada trabajo (work, why = motivo del diagnóstico, need = vital, soon o later, asked = lo pidió, risky_to_wait = dejarlo es andar con algo peligroso, missing = no está en el presupuesto, amount, lowest = con menos trabajo, other_parts = el repuesto más barato y el más caro que hay en la bodega para lo mismo, con lo que quedaría costando la línea); does y waits son esos números. En una bicicleta económica, de supermercado, conviene el barato; en una buena, nunca uno inferior al que trae. about = hay repuestos sin elegir, precio aproximado; open = cuántos quedan por cotizar. suggested = el que conviene ofrecer primero por lo que pidió. No cambia nada: para enviarlo se usa «Ajustar» en el trabajo.';

revoke all on function public.same_part_options_internal(uuid, uuid), public.line_same_part_internal(uuid, uuid), public.job_quote_swaps_internal(jsonb), public.job_quote_swaps_ok_internal(uuid, uuid, jsonb),
  public.job_quote_lines_with_internal(uuid, uuid, jsonb), public.job_quote_out_internal(jsonb) from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';
commit;
