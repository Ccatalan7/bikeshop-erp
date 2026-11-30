-- The three «Packs Lo Vásquez» as services of the catalog (M017, M018,
-- M019), copied from the service M001 (category, tax, unit, image, website
-- flags) with their own names, words and prices: the prices the owner
-- approved on 2026-11-29 (sketch v97). The packs page and the home's link read
-- their prices from these rows (`{precio}`), so a price changed in the ERP
-- changes on the site by itself.
--
-- Run by apply_packs_lo_vasquez_2026_11.sh («items»). Creates what is absent
-- and leaves alone a pack already created by it (same id and SKU); refuses
-- when a SKU or an id belongs to another product.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do $packs$
declare
  v_tenant constant uuid := '5443b130-cc28-45af-a420-cd500b288890';
  -- M001 «Mantención Básica»: the service the packs are made like.
  v_template constant uuid := 'edb85b24-115c-4ee1-b735-af4652836ca0';
  v_packs constant jsonb := $json$[
    {"id": "385df36a-5295-4e91-91da-3a7b73195169", "sku": "M017",
     "name": "Pack Lo Vásquez: Puesta a punto", "price": 14990, "mode": "exact",
     "website_description": "Tu bici lista para subir a Lo Vásquez: regulamos los dos frenos y los cambios, lubricamos la cadena, ajustamos la presión de los neumáticos y revisamos los aprietes. Sólo servicio, en nuestro taller de Viña del Mar.",
     "description": "Pack Lo Vásquez (diciembre 2026). Incluye: M003 Regulación de frenos ×2 (delantero y trasero), M004 Regulación de cambios ×2, NNV84 Lubricación, NNV137 Presión de neumáticos y NNV156 Revisión general de aprietes."},
    {"id": "0abd6ce9-3d65-4834-97b1-b51d2a7a928f", "sku": "M018",
     "name": "Pack Lo Vásquez: Noche segura", "price": 27990, "mode": "exact",
     "website_description": "La puesta a punto completa más luces para ir de noche: una luz delantera recargable de 1000 lúmenes y una luz trasera de seguridad, instaladas en tu bici.",
     "description": "Pack Lo Vásquez (diciembre 2026). Incluye lo del pack M017 más la luz delantera AE0322 y la luz trasera AE0253: agrégalas a la orden en $0 para que descuenten stock."},
    {"id": "eda737ca-84a0-43a9-9dc1-2e2a1e4099f4", "sku": "M019",
     "name": "Pack Lo Vásquez: Completo", "price": 37990, "mode": "from",
     "website_description": "La puesta a punto y las luces del pack Noche segura, más una cámara de repuesto de la medida de tu rueda y un bombín de mano para llevar en la ruta. El precio parte con la cámara más económica y cambia según la medida.",
     "description": "Pack Lo Vásquez (diciembre 2026). Incluye lo del pack M018 más una cámara de la medida de la rueda y el bombín 180GP46L: agrégalos a la orden en $0 para que descuenten stock. El precio parte con la cámara más económica (23211); con una más cara se suma la diferencia."}
  ]$json$::jsonb;
  v_cols text;
  v_pack jsonb;
  v_row jsonb;
  v_rows integer;
begin
  perform 1 from products
   where id = v_template and tenant_id = v_tenant and sku = 'M001'
     and product_type = 'service' and is_published and show_on_website;
  if not found then
    raise exception 'The service M001 is not as it was reviewed: nothing written';
  end if;

  -- Every stored column of the table (a generated one takes its own value).
  select string_agg(quote_ident(column_name), ', ' order by ordinal_position)
    into v_cols
    from information_schema.columns
   where table_schema = 'public' and table_name = 'products'
     and is_generated = 'NEVER';

  for v_pack in select value from jsonb_array_elements(v_packs) loop
    if exists (select 1 from products
                where id = (v_pack->>'id')::uuid or sku = v_pack->>'sku') then
      perform 1 from products
       where id = (v_pack->>'id')::uuid and sku = v_pack->>'sku'
         and tenant_id = v_tenant;
      if not found then
        raise exception 'SKU % or its id belongs to another product: nothing written', v_pack->>'sku';
      end if;
      raise notice '% ya estaba: no se toca', v_pack->>'sku';
      continue;
    end if;

    select (to_jsonb(m) - 'embedding' - 'image_fingerprint'
                        - 'image_url_optimized' - 'spec_template_active_guard')
           || jsonb_build_object(
                'id', v_pack->>'id',
                'sku', v_pack->>'sku',
                'supplier_code', v_pack->>'sku',
                'name', v_pack->>'name',
                'description', v_pack->>'description',
                'website_description', v_pack->>'website_description',
                'website_name', null,
                'price', (v_pack->>'price')::numeric,
                'website_price', null,
                'website_price_mode', v_pack->>'mode',
                'cost', 0,
                'website_featured', false,
                'spec_revision', 0,
                'whatsapp_catalog_sync_status', 'not_synced',
                'whatsapp_catalog_sync_error', null,
                'whatsapp_catalog_sync_requested_at', null,
                'whatsapp_catalog_synced_at', null,
                'whatsapp_catalog_meta_product_id', null,
                'whatsapp_catalog_synced_url', null,
                'whatsapp_catalog_url_matches', null,
                'whatsapp_catalog_verified_at', null,
                -- What names one product only.
                'barcode', null, 'gtin', null, 'manufacturer_sku', null,
                'supplier_reference', null, 'website_merchant_gtin', null,
                'website_merchant_mpn', null, 'spec_reference_id', null,
                'created_at', clock_timestamp(),
                'updated_at', clock_timestamp())
      into v_row
      from products m
     where m.id = v_template;

    execute format(
      'insert into products (%1$s) select %1$s from jsonb_populate_record(null::products, $1)',
      v_cols)
      using v_row;
    get diagnostics v_rows = row_count;
    if v_rows <> 1 then
      raise exception 'Expected to create %, created % rows', v_pack->>'sku', v_rows;
    end if;
    raise notice '% creado', v_pack->>'sku';
  end loop;
end
$packs$;
commit;
