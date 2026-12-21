-- The reference is the object itself. A replacement has a new URL and leaves
-- the previous version intact. No writes to bikes, bike_models or job media.
begin;
create or replace view public.bike_model_reference_images
with (security_invoker = true) as
with models as (
  select m.tenant_id, m.id as model_id, b.id as brand_id, b.name as brand,
         m.name as model,
         count(*) over (partition by m.tenant_id, lower(btrim(b.name)),
                                     lower(btrim(m.name))) = 1 as unique_name
  from public.bike_models m
  join public.bike_brands b on b.tenant_id = m.tenant_id and b.id = m.brand_id
), versions as (
  select m.tenant_id, m.model_id, m.brand_id, m.brand, m.model, m.unique_name,
         split_part(o.name, '/', 4) as color_key, o.name as object_path,
         o.created_at, o.id
  from storage.objects o
  join models m on split_part(o.name, '/', 1) = m.tenant_id::text
               and split_part(o.name, '/', 3) = m.model_id::text
  where o.bucket_id = 'bike-images'
    and o.name ~ '^[^/]+/models/[^/]+/[a-z0-9]+(-[a-z0-9]+)*/[a-z0-9-]+[.](jpg|jpeg|png|webp)$'
)
select distinct on (tenant_id, model_id, color_key)
       tenant_id, model_id, brand_id, brand, model, unique_name, color_key, object_path
from versions
order by tenant_id, model_id, color_key, created_at desc nulls last, id desc;

revoke all on public.bike_model_reference_images from public, anon, authenticated;
grant select on public.bike_model_reference_images to authenticated;
commit;
