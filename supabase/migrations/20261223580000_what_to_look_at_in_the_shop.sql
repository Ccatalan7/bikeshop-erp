-- Lo que hay que mirar en la mano (2026-12-23).
--
-- La lectura de una ficha avisa lo que no calza: el eje de la foto mide 115 y el nombre dice 118. Se veía sólo al
-- abrir ese producto. Esta lista junta los que hay en la bodega, por lugar, para mirarlos de una pasada; «Listo»
-- se puede deshacer.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

create or replace function public.product_sheet_doubts_v1()
returns jsonb
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'sku', p.sku, 'stock', p.inventory_qty,
             'image', coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')),
             'place', place.name, 'doubts', to_jsonb(r.doubts)) order by place.name, p.name, p.id), '[]'::jsonb)
    from public.product_sheet_reads r
    join public.products p on p.id = r.product_id and p.tenant_id = r.tenant_id
    left join public.product_categories c on c.id = p.category_id and c.tenant_id = p.tenant_id
    cross join lateral (select coalesce(nullif(btrim(split_part(c.full_path, '/', 2)), ''), nullif(btrim(c.full_path), ''), 'Otros') as name) place
   where r.tenant_id = (select public.user_tenant_id()) and r.mode = 'fill' and r.doubts_seen_at is null and cardinality(r.doubts) > 0
     and coalesce(p.is_active, true) and p.merged_into_product_id is null and p.inventory_qty > 0
     and (select public.product_sheet_reader_mode_internal((select public.user_tenant_id()))) = 'on'
$function$;

drop function if exists public.product_sheet_doubts_seen_v1(uuid);
create function public.product_sheet_doubts_seen_v1(p_product_id uuid, p_seen boolean default true)
returns void
language sql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  update public.product_sheet_reads set doubts_seen_at = case when p_seen then now() end
   where product_id = p_product_id and mode = 'fill' and tenant_id = (select public.user_tenant_id())
     and (doubts_seen_at is null) = p_seen
$function$;

revoke all on function public.product_sheet_doubts_v1() from public, anon;
revoke all on function public.product_sheet_doubts_seen_v1(uuid, boolean) from public, anon;
grant execute on function public.product_sheet_doubts_v1() to authenticated;
grant execute on function public.product_sheet_doubts_seen_v1(uuid, boolean) to authenticated;

notify pgrst, 'reload schema';

commit;
