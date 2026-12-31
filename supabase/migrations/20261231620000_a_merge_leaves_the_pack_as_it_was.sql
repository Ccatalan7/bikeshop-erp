-- «Unir» y «Convertir en juego» se caían si la ficha que se archiva tenía guardado su paquete de AliExpress (R-373).
--
-- Las dos pasaban la resolución guardada (20260812040000) a la ficha que queda, y esa resolución no se edita: la base
-- contestaba «supplier_variant_resolution_edges rows are append-only evidence» y no unía nada. El 2026-12-31 eran 34
-- fichas activas. Aunque se pudiera, no serviría: la huella dejaría de calzar, y la compra que la usó también.
--
-- La resolución queda como se confirmó, y quien la lee sigue a la ficha que quedó. Así lo hacía ya la compra que entra
-- sola (`aliexpress_line_parts_internal`); faltaban la lista de lo que hay que pedir y el carrito. Lo que se pagó se
-- busca en la compra con la ficha de entonces, que tampoco se reescribe.
--
-- No escribe datos. Prueba: supabase/tests/a_merge_leaves_the_pack_as_it_was.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231620000_a_merge_leaves_the_pack_as_it_was.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('private.merge_products_internal_v1(uuid, uuid, uuid, uuid[], numeric, numeric, text)', jsonb_build_array(
  jsonb_build_array($a$  -- Códigos de proveedor y resolución de variantes: la próxima compra la reconoce.
$a$, $b$  -- Códigos de proveedor: la próxima compra la reconoce. El paquete de AliExpress queda como se confirmó y quien
  -- lo lee sigue a la que queda (20261231620000).
$b$),
  jsonb_build_array($a$  with old as (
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

$a$, '')));

select pg_temp.patch_function('private.product_set_join_identity_v1(uuid, uuid, uuid, uuid)', jsonb_build_array(
  jsonb_build_array($a$  with old as (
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

$a$, $b$  -- El paquete de AliExpress queda como se confirmó; quien lo lee sigue al juego (20261231620000).
$b$)));

-- Lo que se pide y a cuánto salió: la ficha que quedó, y su compra con la de entonces.
select pg_temp.patch_function('public.aliexpress_variants_internal(uuid)', jsonb_build_array(
  jsonb_build_array($a$           edge.catalog_units_per_purchase as entered, edge.allocation_ratio as share, edge.product_id,
$a$, $b$           edge.catalog_units_per_purchase as entered, edge.allocation_ratio as share, member.product_id, edge.product_id as bought_as,
$b$),
  jsonb_build_array($a$      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = edge.product_id
$a$, $b$      join public.products kept on kept.id = edge.product_id and kept.tenant_id = p_tenant_id
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = coalesce(kept.merged_into_product_id, kept.id)
$b$),
  jsonb_build_array($a$         where l.tenant_id = p_tenant_id and l.product_id = parts.product_id and invoice.status <> 'cancelled'
$a$, $b$         where l.tenant_id = p_tenant_id and l.product_id = parts.bought_as and invoice.status <> 'cancelled'
$b$)));

select pg_temp.patch_function('public.stock_cart_identify_v1(text, text, text, text)', jsonb_build_array(
  jsonb_build_array($a$    left join public.products p on p.id=e.product_id and p.tenant_id=t and p.is_active and p.merged_into_product_id is null
$a$, $b$    left join public.products bought on bought.id=e.product_id and bought.tenant_id=t
    left join public.products p on p.id=coalesce(bought.merged_into_product_id,bought.id) and p.tenant_id=t and p.is_active and p.merged_into_product_id is null
$b$)));

commit;
