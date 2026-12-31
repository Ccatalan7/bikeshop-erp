-- Vuelta atrás de 20261231620000: «Unir» y «Convertir en juego» vuelven a pasar el paquete guardado a la ficha que
-- queda (y a caerse si la que se archiva lo tiene). No toca datos.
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
  jsonb_build_array($a$  -- Códigos de proveedor: la próxima compra la reconoce. El paquete de AliExpress queda como se confirmó y quien
  -- lo lee sigue a la que queda (20261231620000).
$a$, $b$  -- Códigos de proveedor y resolución de variantes: la próxima compra la reconoce.
$b$),
  jsonb_build_array($a$  -- Destacado de la tienda: uno, el de la que queda.
$a$, $b$  with old as (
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
$b$)));

select pg_temp.patch_function('private.product_set_join_identity_v1(uuid, uuid, uuid, uuid)', jsonb_build_array(
  jsonb_build_array($a$  -- El paquete de AliExpress queda como se confirmó; quien lo lee sigue al juego (20261231620000).
$a$, $b$  with old as (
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

$b$)));

select pg_temp.patch_function('public.aliexpress_variants_internal(uuid)', jsonb_build_array(
  jsonb_build_array($a$           edge.catalog_units_per_purchase as entered, edge.allocation_ratio as share, member.product_id, edge.product_id as bought_as,
$a$, $b$           edge.catalog_units_per_purchase as entered, edge.allocation_ratio as share, edge.product_id,
$b$),
  jsonb_build_array($a$      join public.products kept on kept.id = edge.product_id and kept.tenant_id = p_tenant_id
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = coalesce(kept.merged_into_product_id, kept.id)
$a$, $b$      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = edge.product_id
$b$),
  jsonb_build_array($a$         where l.tenant_id = p_tenant_id and l.product_id = parts.bought_as and invoice.status <> 'cancelled'
$a$, $b$         where l.tenant_id = p_tenant_id and l.product_id = parts.product_id and invoice.status <> 'cancelled'
$b$)));

select pg_temp.patch_function('public.stock_cart_identify_v1(text, text, text, text)', jsonb_build_array(
  jsonb_build_array($a$    left join public.products bought on bought.id=e.product_id and bought.tenant_id=t
    left join public.products p on p.id=coalesce(bought.merged_into_product_id,bought.id) and p.tenant_id=t and p.is_active and p.merged_into_product_id is null
$a$, $b$    left join public.products p on p.id=e.product_id and p.tenant_id=t and p.is_active and p.merged_into_product_id is null
$b$)));

commit;
