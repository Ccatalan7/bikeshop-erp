-- R-78 · Medición reproducible, sólo en la copia desechable de test_production_shape.sh --offline.
-- 5.000 fichas, 200 juegos de dos piezas y 4.600 filas de lista. Cada página lleva
-- hasta 100 padres, sus componentes y los totales. Sin red ni compresión HTTP.
-- El guion deja las medidas como líneas "# R-78" en el registro de la corrida.
begin;
select no_plan();
set local statement_timeout = '150s';

create function pg_temp.bench_id(n integer) returns uuid language sql immutable strict as $$
  select ('ca7a5000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (pg_temp.bench_id(0),'Catálogo de prueba','benchmark@example.invalid','America/Santiago',true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.bench_id(6000),'authenticated','authenticated','catalog-benchmark@example.invalid',
        '',now(),'{"account_type":"erp_staff"}','{}',now(),now());
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.bench_id(6000), pg_temp.bench_id(0), 'admin', '{}', true);
insert into public.product_categories(id,tenant_id,name,full_path,level,is_active)
select pg_temp.bench_id(7000+n),pg_temp.bench_id(0),'Familia '||n,'Familia '||n,0,true
from generate_series(0,39) n;

insert into public.products(
  id,tenant_id,name,sku,category_id,category_name,model,barcode,description,
  price,cost,inventory_qty,stock_quantity,min_stock_level,is_active,is_published,
  show_on_website,is_set,parent_set_id,component_position,component_label,
  product_type,is_service,purchase_treatment,track_stock,created_at,updated_at)
select pg_temp.bench_id(n),pg_temp.bench_id(0),
       'Repuesto '||lpad(n::text,4,'0')||' · serie '||(n%79),
       'R78-'||lpad(n::text,4,'0'),pg_temp.bench_id(7000+n%40),'Familia '||(n%40),
       'M-'||(n%79),lpad(n::text,13,'0'),'Pieza de prueba '||n||' para revisión de la bicicleta',
       1000+n, 10+n%143, qty,qty,2,true,n%3<>0,n%3<>0,
       pos=1,case when pos in (2,3) then pg_temp.bench_id(n-pos+1) end,
       case when pos in (2,3) then pos-1 end,case when pos in (2,3) then 'Pieza '||(pos-1) end,
       'product',false,'inventory',true,
       '2026-01-01'::timestamptz + (n%80)*interval '1 day','2026-12-01'::timestamptz
from (select i n, i%25 pos, case when i%25=1 then 0 else (i*17)%67 end qty
      from generate_series(1,5000) i) f;

insert into public.product_set_components(
  tenant_id,set_product_id,component_product_id,component_label,component_position,quantity_in_set)
select pg_temp.bench_id(0),pg_temp.bench_id(n),pg_temp.bench_id(n+pos),'Pieza '||pos,pos,pos
  from generate_series(1,5000,25) n cross join generate_series(1,2) pos;
set local session_replication_role = origin;
analyze public.products, public.product_set_components, public.product_categories;

-- Para cada consulta se mide por separado la función (incluye construir el
-- jsonb) y el total hasta recibir el texto JSON en el servidor. Las dos
-- primeras ejecuciones calientan los planes. No se mide el armado de datos.
create function pg_temp.bench_catalog(q jsonb)
returns table(n_rows integer, n_total integer, n_page integer, n_parts integer,
              bytes integer, p50_ms numeric, p95_ms numeric, p50_with_text_ms numeric)
language plpgsql as $$
declare
  started timestamptz;
  response jsonb;
  runtime numeric;
  duration numeric[] := '{}';
  duration_with_text numeric[] := '{}';
begin
  for i in 1..22 loop
    started := clock_timestamp();
    response := public.inventory_catalog_page_v1(q);
    runtime := 1000 * extract(epoch from clock_timestamp()-started);
    bytes := octet_length(response::text);
    if i > 2 then
      duration_with_text := array_append(duration_with_text,
        1000 * extract(epoch from clock_timestamp()-started));
      duration := array_append(duration,runtime);
    end if;
  end loop;
  n_rows := jsonb_array_length(response->'rows');
  n_total := (response->>'total')::int;
  n_page := (response->>'page')::int;
  n_parts := jsonb_array_length(response->'components');
  select round(percentile_disc(0.50) within group (order by t),2),
         round(percentile_disc(0.95) within group (order by t),2),
         round(percentile_disc(0.50) within group (order by t_text),2)
    into p50_ms,p95_ms,p50_with_text_ms
    from unnest(duration,duration_with_text) as d(t,t_text);
  return next;
end;
$$;

select set_config('request.jwt.claims',jsonb_build_object(
  'role','authenticated','sub',pg_temp.bench_id(6000))::text,true),
  set_config('request.jwt.claim.sub',pg_temp.bench_id(6000)::text,true);
set local role authenticated;

-- Product.listPreviewSelect y las 5.000 fichas anteriores a cualquier filtro.
-- Se informa tanto la representación de json_agg como la misma salida ::jsonb::text
-- que se mide en la nueva RPC. Excluye las consultas adicionales de cada juego.
with preview as (
  select id,tenant_id,name,sku,category_id,category_name,supplier_id,
         supplier_name,supplier_code,brand_id,brand,model,barcode,price,cost,
         gtin,description,website_description,
         inventory_qty,stock_quantity,min_stock_level,max_stock_level,
         image_url,image_url_optimized,image_fingerprint,image_urls,image_source_url,
         website_name,website_price,website_image_url,
         website_image_url_optimized,website_image_urls,
         website_seo_title,website_seo_description,website_search_terms,
         website_merchant_title,website_merchant_description,
         website_merchant_brand,website_merchant_gtin,
         website_merchant_mpn,website_google_product_category,
         is_whatsapp_catalog,whatsapp_catalog_title,
         whatsapp_catalog_description,whatsapp_catalog_price,
         whatsapp_catalog_sync_status,whatsapp_catalog_sync_error,
         whatsapp_catalog_meta_product_id,whatsapp_catalog_synced_at,
         whatsapp_catalog_synced_url,whatsapp_catalog_url_matches,
         whatsapp_catalog_verified_at,warehouse_location,tax_rate,is_active,
         is_published,is_google_merchant,purchase_treatment,product_type,
         track_stock,is_set,set_type,parent_set_id,component_label,
         component_position,merged_into_product_id,alternate_codes,created_at,updated_at
    from public.products where tenant_id=(select public.user_tenant_id())
), prior as materialized (
  select json_agg(preview) data from preview
)
select unnest(array[
       is(json_array_length(data),5000,'las 5.000 fichas de la lista anterior'),
       diag(format('R-78 anterior · 5000 fichas · json_agg %s bytes · jsonb::text %s bytes',
                   octet_length(data::text),octet_length(data::jsonb::text)))
     ]) from prior;

select is(jsonb_array_length(public.inventory_catalog_page_v1('{"page_size":5000}')->'rows'),100,
          'pedir el catálogo entero no supera el máximo por página');

select unnest(array[
       ok(b.n_rows=100 and b.n_page=p and b.n_total=4600,
          format('%s · página %s · total y cantidad de fichas',s,p)),
       diag(format('R-78 %s · página %s · %s fichas + %s piezas · %s bytes · p50 %s ms · p95 %s ms · p50 con texto %s ms',
                   s,b.n_page,b.n_rows,b.n_parts,b.bytes,b.p50_ms,b.p95_ms,b.p50_with_text_ms))
     ])
  from (values ('nameAsc',1),('nameAsc',46),('stockAsc',1),('stockAsc',46)) cases(s,p)
  cross join lateral pg_temp.bench_catalog(jsonb_build_object('sort',s,'page',p,'page_size',100)) b;

reset role;
select * from finish();
rollback;
