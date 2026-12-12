-- «Convertir en juego»: la vista previa dice qué tan parecido es cada juego
-- también en una búsqueda y en el juego elegido (2026-12-12).
--
-- 20261212200000 le daba puntaje 1 a todo lo que encontraba una búsqueda, y la
-- pantalla lo mostraba como «Mismo producto» aunque fuera otro juego; el
-- juego elegido no traía same_name ni similarity y salía como «Parecido»
-- aunque tuviera el mismo nombre (visto en la app con el TX50). Ahora la
-- búsqueda sólo filtra y el puntaje es siempre el parecido del nombre (o la
-- misma marca y modelo); el juego elegido trae los dos datos. Sólo lectura.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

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
             greatest(
               public.similarity(lower(public.unaccent(coalesce(s.name, ''))), v_name),
               case when nullif(btrim(coalesce(v_product.model, '')), '') is not null
                     and lower(coalesce(s.model, '')) = lower(v_product.model)
                     and lower(coalesce(s.brand, '')) = lower(coalesce(v_product.brand, ''))
                    then 0.6 else 0 end
             ) as score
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
        'split', private.product_set_join_split_v1(p_tenant_id, p_set_id, v_cost),
        'same_name', lower(public.unaccent(coalesce(v_selected->>'name', ''))) = v_name,
        'similarity', round(public.similarity(
          lower(public.unaccent(coalesce(v_selected->>'name', ''))), v_name
        )::numeric, 3)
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

revoke all on function private.product_set_conversion_preview_internal_v1(uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;

commit;
