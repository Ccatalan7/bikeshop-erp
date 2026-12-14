begin;

select no_plan();

-- Una foto de producto con la dirección de otro servidor se copia a
-- vinabike-assets al guardarse (20261205084500). Las direcciones de esta
-- prueba son inventadas.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('f0700000-0000-4000-8000-000000000001', 'Taller de las fotos',
   'fotos@example.invalid', 'America/Santiago', true),
  ('f0700000-0000-4000-8000-000000000002', 'Otro taller',
   'otro@example.invalid', 'America/Santiago', true);

-- Saved before the rule existed (replica mode: no trigger runs). The other
-- shop's product has the same foreign photo.
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_search_terms, tags,
  image_url, image_url_optimized, image_urls
) values
  ('f0700000-0000-4000-8000-000000000101', 'f0700000-0000-4000-8000-000000000001',
   'Pata de cambio', 'FT-101', 5000, 2000, 19, 'product', false, 'inventory',
   true, 1, 1, true, true, true, '{}', '{}',
   'https://cdn.example.com/kf/S1.jpg_220x220.jpg',
   'https://cdn.example.com/kf/S1.jpg_220x220.jpg',
   array['https://cdn.example.com/kf/S1.jpg_220x220.jpg',
         'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/gallery/g.jpg']),
  ('f0700000-0000-4000-8000-000000000103', 'f0700000-0000-4000-8000-000000000002',
   'Pata de cambio del otro taller', 'FT-103', 5000, 2000, 19, 'product', false,
   'inventory', true, 1, 1, true, true, true, '{}', '{}',
   'https://cdn.example.com/kf/S1.jpg_220x220.jpg', null, '{}');

set local session_replication_role = origin;

create temporary table photo_calls on commit drop as
select coalesce(max(id), 0) as last_id from net.http_request_queue;

create or replace function pg_temp.calls_since_start() returns bigint language sql as $$
  select count(*) from net.http_request_queue q, photo_calls c
  where q.id > c.last_id and q.url like '%/functions/v1/product-photo-copy';
$$;

create or replace function pg_temp.last_token() returns text language sql as $$
  select q.body ->> 'token' from net.http_request_queue q
  where q.url like '%/functions/v1/product-photo-copy'
  order by q.id desc limit 1;
$$;

create or replace function pg_temp.job(p_product uuid) returns private.product_photo_copies
language sql as $$
  select job.* from private.product_photo_copies job
  where job.product_id = p_product
    and job.source_url = 'https://cdn.example.com/kf/S1.jpg_220x220.jpg';
$$;

-- Ours and theirs.
select ok(private.product_photo_is_foreign_v1('https://cdn.example.com/kf/S1.jpg'),
  'a photo on another server is foreign');
select ok(not private.product_photo_is_foreign_v1(
  'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/a.jpg'),
  'a photo in our storage is ours');
select ok(not private.product_photo_is_foreign_v1('https://www.vinabike.cl/fotos/a.jpg'),
  'a photo on our site is ours');
select ok(not private.product_photo_is_foreign_v1('inventory/products/main/a.jpg'),
  'a storage path without a server is not copied');
select ok(not coalesce(private.product_photo_is_foreign_v1(null), true),
  'no photo is not foreign');

-- What was already saved: the shop's foreign photo is asked once, even if
-- three columns carry it.
select is(private.copy_foreign_product_photos_for_tenant_v1('f0700000-0000-4000-8000-000000000001'),
  1, 'the saved foreign photo is asked once');
select is(pg_temp.calls_since_start(), 1::bigint, 'one call to the copying function');
select is((pg_temp.job('f0700000-0000-4000-8000-000000000101')).status, 'pending',
  'the copy waits for the function');
select ok((pg_temp.job('f0700000-0000-4000-8000-000000000101')).token_hash
            = encode(extensions.digest(pg_temp.last_token(), 'sha256'), 'hex'),
  'only the hash of the ticket is kept');
select is(private.copy_foreign_product_photos_for_tenant_v1('f0700000-0000-4000-8000-000000000001'),
  0, 'a copy on its way is not asked again');

update public.products set image_url = image_url, name = 'Pata de cambio trasera'
where id = 'f0700000-0000-4000-8000-000000000101';
select is(pg_temp.calls_since_start(), 1::bigint, 'saving again while it copies asks nothing');

-- New products: the trigger asks for foreign photos only.
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_search_terms, tags, image_url
) values
  ('f0700000-0000-4000-8000-000000000104', 'f0700000-0000-4000-8000-000000000001',
   'Puño con foto propia', 'FT-104', 3000, 1000, 19, 'product', false, 'inventory',
   true, 1, 1, true, true, true, '{}', '{}',
   'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/main/1_p.jpg'),
  ('f0700000-0000-4000-8000-000000000105', 'f0700000-0000-4000-8000-000000000001',
   'Puño de la factura', 'FT-105', 3000, 1000, 19, 'product', false, 'inventory',
   true, 1, 1, true, true, true, '{}', '{}',
   'https://cdn.example.com/kf/S5.jpg_220x220.jpg');
select is(pg_temp.calls_since_start(), 2::bigint, 'a new product with a foreign photo is copied');
select is((select count(*) from private.product_photo_copies
           where product_id = 'f0700000-0000-4000-8000-000000000104'), 0::bigint,
  'a product with our own photo asks nothing');

-- The function redeems its ticket: a wrong one gets nothing.
select is(public.redeem_product_photo_copy_v1(
  (pg_temp.job('f0700000-0000-4000-8000-000000000101')).id, repeat('0', 64)), null,
  'a wrong ticket redeems nothing');

create temporary table ticket on commit drop as
select job.id as job_id, (
  select q.body ->> 'token' from net.http_request_queue q
  where q.url like '%/functions/v1/product-photo-copy'
    and (q.body ->> 'job_id')::uuid = job.id
  order by q.id desc limit 1
) as token
from private.product_photo_copies job
where job.product_id = 'f0700000-0000-4000-8000-000000000101';

select is((select public.redeem_product_photo_copy_v1(job_id, token) ->> 'source_url' from ticket),
  'https://cdn.example.com/kf/S1.jpg_220x220.jpg', 'the right ticket says which photo to copy');
select is((pg_temp.job('f0700000-0000-4000-8000-000000000101')).status, 'copying',
  'the copy is now in the function''s hands');
select is((select public.redeem_product_photo_copy_v1(job_id, token) from ticket), null,
  'a ticket is redeemed once');

-- Only our storage, in the shop's own folder, is accepted.
select throws_ok(
  $$select public.finish_product_photo_copy_v1(job_id, token,
      'https://other.example.com/a.jpg', null, null) from ticket$$,
  '22023', null, 'a copy on another server is refused');
select throws_ok(
  $$select public.finish_product_photo_copy_v1(job_id, token,
      'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/main/f0700000-0000-4000-8000-000000000002/a.jpg',
      null, null) from ticket$$,
  '22023', null, 'a copy in another shop''s folder is refused');

select is((select public.finish_product_photo_copy_v1(job_id, token,
  'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/main/f0700000-0000-4000-8000-000000000001/abc.jpg',
  'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/optimized/f0700000-0000-4000-8000-000000000001/abc_optimized.jpg',
  null) ->> 'replaced' from ticket), 'true', 'the copy lands');

select is((select array[image_url, image_url_optimized, image_urls[1], image_urls[2], image_source_url]
           from public.products where id = 'f0700000-0000-4000-8000-000000000101'),
  array[
    'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/main/f0700000-0000-4000-8000-000000000001/abc.jpg',
    'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/optimized/f0700000-0000-4000-8000-000000000001/abc_optimized.jpg',
    'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/main/f0700000-0000-4000-8000-000000000001/abc.jpg',
    'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/gallery/g.jpg',
    'https://cdn.example.com/kf/S1.jpg_220x220.jpg'
  ],
  'every column that had the foreign photo now has the copy, and its origin is kept apart');
select is((pg_temp.job('f0700000-0000-4000-8000-000000000101')).status, 'done', 'the copy is done');
select is(pg_temp.calls_since_start(), 2::bigint, 'landing the copy asks for nothing else');
select is((select image_url from public.products where id = 'f0700000-0000-4000-8000-000000000103'),
  'https://cdn.example.com/kf/S1.jpg_220x220.jpg',
  'another shop''s product with the same address is not touched by this copy');

-- A form left open writes the old address back: it is copied again.
update public.products
set image_url = 'https://cdn.example.com/kf/S1.jpg_220x220.jpg'
where id = 'f0700000-0000-4000-8000-000000000101';
select is((pg_temp.job('f0700000-0000-4000-8000-000000000101')).status, 'pending',
  'a foreign photo written back is copied again');
select is(pg_temp.calls_since_start(), 3::bigint, 'with a new call');

-- The photo changes before the function arrives: nothing to copy.
update public.products
set image_url = 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/main/1_n.jpg'
where id = 'f0700000-0000-4000-8000-000000000101';
select is(public.redeem_product_photo_copy_v1(
  (pg_temp.job('f0700000-0000-4000-8000-000000000101')).id, pg_temp.last_token()), null,
  'a photo no longer used is not copied');
select is((pg_temp.job('f0700000-0000-4000-8000-000000000101')).error_code, 'no_longer_used',
  'and the copy says why');

-- A failure waits an hour before the same photo is asked again.
create temporary table failing on commit drop as
select job.id as job_id, (
  select q.body ->> 'token' from net.http_request_queue q
  where q.url like '%/functions/v1/product-photo-copy'
    and (q.body ->> 'job_id')::uuid = job.id
  order by q.id desc limit 1
) as token
from private.product_photo_copies job
where job.product_id = 'f0700000-0000-4000-8000-000000000105';
select isnt((select public.redeem_product_photo_copy_v1(job_id, token) from failing), null,
  'the second product''s copy is redeemed');
select is((select public.finish_product_photo_copy_v1(job_id, token, null, null, 'http_404')
           ->> 'status' from failing), 'failed', 'a photo that cannot be read is reported');
update public.products set image_url = image_url
where id = 'f0700000-0000-4000-8000-000000000105';
select is(pg_temp.calls_since_start(), 3::bigint, 'a recent failure is not asked again');
update private.product_photo_copies set finished_at = clock_timestamp() - interval '2 hours'
where product_id = 'f0700000-0000-4000-8000-000000000105';
update public.products set image_url = image_url
where id = 'f0700000-0000-4000-8000-000000000105';
select is(pg_temp.calls_since_start(), 4::bigint, 'an hour later the next save asks again');

-- A failed dispatch never stops the save. (Replacing the body keeps the
-- function's identity, so the plan already cached by the rule hits it.)
create or replace function net.http_post(
  url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb,
  headers jsonb default '{}'::jsonb, timeout_milliseconds integer default 5000
) returns bigint language plpgsql as $$
begin
  raise exception 'the request queue is down';
end;
$$;
select lives_ok(
  $$insert into public.products (
      id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
      purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
      is_published, show_on_website, website_search_terms, tags, image_url
    ) values (
      'f0700000-0000-4000-8000-000000000106', 'f0700000-0000-4000-8000-000000000001',
      'Cubierta sin servicio de copias', 'FT-106', 3000, 1000, 19, 'product', false,
      'inventory', true, 1, 1, true, true, true, '{}', '{}',
      'https://cdn.example.com/kf/S6.jpg')$$,
  'a product saves even when the copy cannot be asked');
select is((select status from private.product_photo_copies
           where product_id = 'f0700000-0000-4000-8000-000000000106'), 'pending',
  'and its copy stays in line for the pass of each minute');

-- Who can do what.
select ok(has_column_privilege('authenticated', 'public.products', 'image_source_url', 'select'),
  'the ERP reads where a photo came from');
select ok(not has_column_privilege('anon', 'public.products', 'image_source_url', 'select'),
  'a customer never does');
select ok(not has_column_privilege('authenticated', 'public.products', 'image_source_url', 'update'),
  'and the app never writes it');
select ok(not has_function_privilege('authenticated',
  'public.redeem_product_photo_copy_v1(uuid,text)', 'execute'), 'only the function redeems');
select ok(not has_function_privilege('anon',
  'public.finish_product_photo_copy_v1(uuid,text,text,text,text)', 'execute'),
  'only the function finishes');
select ok(has_function_privilege('service_role',
  'public.finish_product_photo_copy_v1(uuid,text,text,text,text)', 'execute'),
  'with service_role');
select ok(not has_table_privilege('authenticated', 'private.product_photo_copies', 'select'),
  'the queue stays inside');

select * from finish();

rollback;
