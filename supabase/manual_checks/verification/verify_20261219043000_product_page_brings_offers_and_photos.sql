-- Verifica 20261219043000_product_page_brings_offers_and_photos.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

with one as materialized (
  select p.tenant_id, p.id from public.products p
   where p.is_active and p.is_published and p.show_on_website and coalesce(p.stock_quantity, 0) > 0
     and not coalesce(p.is_service, false) and p.image_url is not null
   order by p.id limit 8
), page as materialized (
  select public.get_public_product_page_v2(p_tenant_id := one.tenant_id, p_product_id := one.id, p_group_models := true) as answer from one
)
select 1 / (count(*) filter (where answer is not null) > 0
            and bool_and(answer is null or (jsonb_typeof(answer -> 'sold_out_offers') = 'object' and jsonb_typeof(answer -> 'photo_copies') = 'array'))
            and sum(jsonb_array_length(answer -> 'photo_copies')) > 0)::integer as la_ficha_trae_ofertas_y_copias
  from page;

select 1 / (bool_and(l.lanname = 'plpgsql') and bool_and(has_function_privilege('anon', p.oid, 'execute')))::integer as guardan_su_plan_y_la_tienda_las_pide
  from pg_proc p join pg_language l on l.oid = p.prolang
 where p.oid in ('public.get_public_product_page_v2(uuid,text,uuid,boolean)'::regprocedure, 'public.get_public_image_thumbnails_v1(uuid,text[])'::regprocedure);
