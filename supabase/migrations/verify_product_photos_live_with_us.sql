-- Read-back for 20261205084500_product_photos_live_with_us.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.

-- Where a copied photo came from: the ERP reads it, a customer never does.
select 1 / count(*)::integer as the_source_stays_inside
from information_schema.columns
where table_schema = 'public'
  and table_name = 'products'
  and column_name = 'image_source_url'
  and has_column_privilege('authenticated', 'public.products', 'image_source_url', 'select')
  and not has_column_privilege('anon', 'public.products', 'image_source_url', 'select')
  and not has_column_privilege('authenticated', 'public.products', 'image_source_url', 'insert')
  and not has_column_privilege('authenticated', 'public.products', 'image_source_url', 'update');

select 1 / count(*)::integer as every_photo_is_checked_when_saved
from pg_trigger t
where t.tgname = 'trg_products_copy_foreign_photos'
  and t.tgrelid = 'public.products'::regclass
  and not t.tgisinternal
  and t.tgfoid = 'private.copy_foreign_product_photos_v1()'::regprocedure
  -- The seven photo columns.
  and cardinality(t.tgattr::int2[]) = 7;

-- Ours is ours; anything else is copied.
select 1 / count(*)::integer as ours_and_theirs
where not private.product_photo_is_foreign_v1(
        'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/a.jpg')
  and private.product_photo_is_foreign_v1('https://ae01.alicdn.com/kf/S1.jpg_220x220.jpg')
  and not private.product_photo_is_foreign_v1('inventory/products/main/a.jpg')
  and not private.product_photo_is_foreign_v1(null);

-- Only the copying function redeems and finishes, with service_role.
select 1 / count(*)::integer as only_the_function_copies
from pg_proc p
where p.oid in (
    'public.redeem_product_photo_copy_v1(uuid,text)'::regprocedure,
    'public.finish_product_photo_copy_v1(uuid,text,text,text,text)'::regprocedure
  )
  and p.prosecdef
  and has_function_privilege('service_role', p.oid, 'execute')
  and not has_function_privilege('anon', p.oid, 'execute')
  and not has_function_privilege('authenticated', p.oid, 'execute')
having count(*) = 2;

select 1 / count(*)::integer as the_queue_stays_inside
where not has_table_privilege('anon', 'private.product_photo_copies', 'select')
  and not has_table_privilege('authenticated', 'private.product_photo_copies', 'select')
  and not has_function_privilege('authenticated',
        'private.copy_foreign_product_photos_for_tenant_v1(uuid)'::regprocedure, 'execute');

-- What was already saved: the copies were requested (the function may have
-- finished some already, so the queue is counted, not the foreign photos)...
select 1 / count(*)::integer as the_saved_photos_were_requested
from private.product_photo_copies;

-- ...and no foreign photo is left without its copy.
select 1 / (count(*) = 0)::integer as no_foreign_photo_without_its_copy
from public.products product
cross join lateral unnest(private.product_photo_urls_v1(product)) as photo(url)
left join private.product_photo_copies job
  on job.product_id = product.id
 and job.source_url = photo.url
where private.product_photo_is_foreign_v1(photo.url)
  and job.id is null;
