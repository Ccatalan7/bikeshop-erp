-- Lectura de 20261231620000: unir y convertir en juego ya no tocan el paquete guardado, y quien lo lee sigue a la
-- ficha que quedó.
select 1 / (case when count(*) = 2 and bool_and(p.prosrc not like '%update public.supplier_variant_resolution_edges%') then 1 else 0 end) as unir_no_toca_el_paquete
  from pg_proc p where p.oid in ('private.merge_products_internal_v1(uuid, uuid, uuid, uuid[], numeric, numeric, text)'::regprocedure,
                                 'private.product_set_join_identity_v1(uuid, uuid, uuid, uuid)'::regprocedure);
select 1 / (case when p.prosrc like '%coalesce(kept.merged_into_product_id, kept.id)%' and p.prosrc like '%l.product_id = parts.bought_as%' then 1 else 0 end) as la_lista_sigue_a_la_que_queda
  from pg_proc p where p.oid = 'public.aliexpress_variants_internal(uuid)'::regprocedure;
select 1 / (case when p.prosrc like '%coalesce(bought.merged_into_product_id,bought.id)%' then 1 else 0 end) as el_carrito_tambien
  from pg_proc p where p.oid = 'public.stock_cart_identify_v1(text, text, text, text)'::regprocedure;
-- Con los datos de verdad: nada de lo guardado cambió de ficha ni de huella.
select 1 / (case when count(*) = 0 then 1 else 0 end) as las_huellas_calzan
  from (
    select edge.revision_id, min(revision.edge_set_hash) as saved,
           public.supplier_resolution_sha256(jsonb_agg(jsonb_build_object('edge_ordinal', edge.edge_ordinal, 'product_id', edge.product_id::text,
             'catalog_units_per_purchase', edge.catalog_units_per_purchase, 'allocation_ratio', edge.allocation_ratio, 'component_role', edge.component_role)
             order by edge.edge_ordinal)) as rebuilt
      from public.supplier_variant_resolution_edges edge
      join public.supplier_variant_resolution_revisions revision on revision.id = edge.revision_id and revision.tenant_id = edge.tenant_id
     group by edge.revision_id) each_one
 where saved <> rebuilt;
