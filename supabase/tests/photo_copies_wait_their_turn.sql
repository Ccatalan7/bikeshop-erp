begin;

select no_plan();

-- Las copias de fotos hacen fila, se reintentan y dejan su versión liviana
-- (20261214234000). Las direcciones de esta prueba son inventadas.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('f0710000-0000-4000-8000-000000000001', 'Taller de la fila',
   'fila@example.invalid', 'America/Santiago', true),
  ('f0710000-0000-4000-8000-000000000002', 'Otro taller',
   'otra-fila@example.invalid', 'America/Santiago', true);
set local session_replication_role = origin;

delete from private.product_photo_copies;
delete from public.work_wakeups;

create temporary table photo_calls on commit drop as
select coalesce(max(id), 0) as last_id from net.http_request_queue;

create or replace function pg_temp.calls() returns bigint language sql as $$
  select count(*) from net.http_request_queue q, photo_calls c
  where q.id > c.last_id and q.url like '%/functions/v1/product-photo-copy';
$$;

-- The ticket the function received last for one photo of one product.
create or replace function pg_temp.ticket(p_product text, p_photo text)
returns table (job_id uuid, token text) language sql as $$
  select job.id, (
    select q.body ->> 'token' from net.http_request_queue q
    where q.url like '%/functions/v1/product-photo-copy'
      and (q.body ->> 'job_id')::uuid = job.id
    order by q.id desc limit 1)
  from private.product_photo_copies job
  where job.product_id = ('f0710000-0000-4000-8000-0000000001' || p_product)::uuid
    and job.source_url = 'https://cdn.example.com/' || p_photo;
$$;

create or replace function pg_temp.job(p_product text, p_photo text)
returns private.product_photo_copies language sql as $$
  select job.* from private.product_photo_copies job
  where job.product_id = ('f0710000-0000-4000-8000-0000000001' || p_product)::uuid
    and job.source_url = 'https://cdn.example.com/' || p_photo;
$$;

create or replace function pg_temp.ours(p_name text) returns text language sql as $$
  select 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/'
    || p_name;
$$;

-- What the function does with a photo it could copy.
create or replace function pg_temp.copy(p_product text, p_photo text, p_name text)
returns jsonb language plpgsql as $$
declare
  v_ticket record;
begin
  select * into v_ticket from pg_temp.ticket(p_product, p_photo);
  perform public.redeem_product_photo_copy_v1(v_ticket.job_id, v_ticket.token);
  return public.finish_product_photo_copy_v1(v_ticket.job_id, v_ticket.token,
    pg_temp.ours('main/f0710000-0000-4000-8000-000000000001/' || p_name || '.jpg'),
    pg_temp.ours('optimized/f0710000-0000-4000-8000-000000000001/' || p_name || '_optimized.jpg'),
    null);
end;
$$;

create or replace function pg_temp.fail(p_product text, p_photo text, p_error text)
returns jsonb language plpgsql as $$
declare
  v_ticket record;
begin
  select * into v_ticket from pg_temp.ticket(p_product, p_photo);
  perform public.redeem_product_photo_copy_v1(v_ticket.job_id, v_ticket.token);
  return public.finish_product_photo_copy_v1(v_ticket.job_id, v_ticket.token, null, null, p_error);
end;
$$;

select ok('product_photos' = any (public.work_workers_internal()), 'the pass knows the worker');
select is(public.work_next_due_internal('product_photos', clock_timestamp()), null,
  'with nothing in line it is never called');

-- Three sizes of one model: they share two photos and each has its own.
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_search_terms, tags, image_url, image_urls
)
select ('f0710000-0000-4000-8000-0000000001' || n)::uuid,
  'f0710000-0000-4000-8000-000000000001', 'Cuadro talla ' || n, 'FILA-' || n,
  250000, 120000, 19, 'product', false, 'inventory', true, 0, 0, true, true, true, '{}', '{}',
  'https://cdn.example.com/color.jpg',
  array['https://cdn.example.com/color.jpg', 'https://cdn.example.com/puntera.jpg',
        'https://cdn.example.com/talla' || n || '.jpg']
from unnest(array['01', '02', '03']) as n;

select is((select count(*) from private.product_photo_copies where status = 'pending'), 9::bigint,
  'every photo of every size is in line');
select is(pg_temp.calls(), 2::bigint, 'and two leave at a time');
select is((select count(distinct source_url) from private.product_photo_copies
           where lease_until is not null), 2::bigint, 'never the same photo twice');
select is((select string_agg(source_url, ' ' order by requested_at) from private.product_photo_copies
           where lease_until is not null),
  'https://cdn.example.com/color.jpg https://cdn.example.com/puntera.jpg',
  'the main photo goes first');
select ok(exists (select 1 from public.work_wakeups where worker = 'product_photos'),
  'the line wakes the pass of each minute');

-- The one that ends calls the next, and serves the three sizes.
select is(pg_temp.copy('01', 'color.jpg', 'color') ->> 'replaced', 'true', 'the copy lands');
select is((select count(*) from public.products
           where tenant_id = 'f0710000-0000-4000-8000-000000000001'
             and image_url = pg_temp.ours('main/f0710000-0000-4000-8000-000000000001/color.jpg')),
  3::bigint, 'one copy serves every size that had that photo');
select is((select count(*) from private.product_photo_copies
           where source_url = 'https://cdn.example.com/color.jpg' and status = 'done'), 3::bigint,
  'and the three requests are done');
select is((select count(*) from public.products
           where tenant_id = 'f0710000-0000-4000-8000-000000000001'
             and image_url_optimized
                 = pg_temp.ours('optimized/f0710000-0000-4000-8000-000000000001/color_optimized.jpg')),
  3::bigint, 'a product saved without its light photo gets it');
select is(pg_temp.calls(), 3::bigint, 'the next one leaves as soon as there is room');

-- The function was cut before it could say how it ended.
select is(public.work_next_due_internal('product_photos', clock_timestamp()),
  (select min(lease_until) from private.product_photo_copies where lease_until is not null),
  'the pass comes back when a copy runs out of time');
update private.product_photo_copies set lease_until = clock_timestamp() - interval '1 second'
where lease_until is not null;
select is(public.work_run_internal('product_photos') ->> 'lost', '2', 'the pass finds the two that were cut');
select is((select count(*) from private.product_photo_copies where lease_until > clock_timestamp()),
  2::bigint, 'and two are on their way again');
select is((select max(attempts) from private.product_photo_copies), 2, 'the second try is counted');
select is((select public.redeem_product_photo_copy_v1(t.job_id, t.token) ->> 'attempts'
           from private.product_photo_copies job
           cross join lateral (
             select job.id as job_id, (
               select q.body ->> 'token' from net.http_request_queue q
               where (q.body ->> 'job_id')::uuid = job.id order by q.id desc limit 1) as token) t
           where job.attempts = 2 limit 1), '2',
  'the function knows which try it is');

-- Five cuts: it stops asking.
update private.product_photo_copies set attempts = 5, lease_until = clock_timestamp() - interval '1 second'
where lease_until is not null;
select is((private.dispatch_product_photo_copies_v1()) ->> 'lost', '2', 'the fifth cut is the last');
select is((select count(*) from private.product_photo_copies
           where status = 'failed' and error_code = 'interrupted'), 2::bigint, 'and it says why');

-- A new line, to see what happens when the other server does not answer.
delete from private.product_photo_copies;
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_search_terms, tags, image_url, image_url_optimized
)
select ('f0710000-0000-4000-8000-0000000001' || n)::uuid,
  'f0710000-0000-4000-8000-000000000001', 'Tee ' || n, 'FILA-' || n,
  50000, 20000, 19, 'product', false, 'inventory', true, 0, 0, true, true, true, '{}', '{}',
  'https://cdn.example.com/tee.jpg', 'https://cdn.example.com/tee.jpg'
from unnest(array['11', '12']) as n;

select is(pg_temp.fail('11', 'tee.jpg', 'http_503') ->> 'status', 'waiting',
  'a server that does not answer is asked again later');
select is((pg_temp.job('11', 'tee.jpg')).lease_until, null, 'it goes back to the line');
select ok((pg_temp.job('11', 'tee.jpg')).retry_at between clock_timestamp() + interval '4 minutes'
            and clock_timestamp() + interval '6 minutes', 'five minutes later');
select is((select lease_until is not null from private.product_photo_copies
           where product_id = 'f0710000-0000-4000-8000-000000000112'), true,
  'the other product that has it asks on its own');
select is(pg_temp.fail('12', 'tee.jpg', 'http_404') ->> 'status', 'failed',
  'a photo that does not exist is not asked again');
select is((select count(*) from private.product_photo_copies where status = 'failed'
             and error_code = 'http_404'), 2::bigint, 'not even for the other product');
select is(public.work_next_due_internal('product_photos', clock_timestamp()), null, 'nothing is left to wait for');

-- The waits grow, and the clock of the worker knows them.
delete from private.product_photo_copies;
update public.products set image_url = image_url where id = 'f0710000-0000-4000-8000-000000000111';
update private.product_photo_copies set attempts = 4;
select is(pg_temp.fail('11', 'tee.jpg', 'unreachable') ->> 'status', 'waiting', 'the fourth try waits too');
select ok(public.work_next_due_internal('product_photos', clock_timestamp())
            between clock_timestamp() + interval '11 hours' and clock_timestamp() + interval '13 hours',
  'twelve hours, and the pass is not called before');
update private.product_photo_copies set retry_at = clock_timestamp() - interval '1 second';
select is((private.dispatch_product_photo_copies_v1()) ->> 'sent', '1', 'when its time comes it leaves');
select is(pg_temp.fail('11', 'tee.jpg', 'unreachable') ->> 'status', 'failed', 'the fifth is the last');

-- A copy that comes back after its time: its ticket is no longer good.
delete from private.product_photo_copies;
update public.products set image_url = image_url where id = 'f0710000-0000-4000-8000-000000000111';
create temporary table late on commit drop as select * from pg_temp.ticket('11', 'tee.jpg');
select isnt((select public.redeem_product_photo_copy_v1(job_id, token) from late), null, 'it is redeemed');
update private.product_photo_copies set lease_until = clock_timestamp() - interval '1 second';
select is((private.dispatch_product_photo_copies_v1()) ->> 'sent', '1', 'the pass sends it again');
select is((select public.finish_product_photo_copy_v1(job_id, token,
  pg_temp.ours('main/f0710000-0000-4000-8000-000000000001/tee.jpg'), null, null) from late), null,
  'the late one changes nothing');
select is(pg_temp.copy('11', 'tee.jpg', 'tee') ->> 'replaced', 'true', 'the new one does');

-- A light photo that was ours is not overwritten.
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_search_terms, tags, image_url, image_url_optimized
) values (
  'f0710000-0000-4000-8000-000000000121', 'f0710000-0000-4000-8000-000000000001',
  'Asiento', 'FILA-21', 50000, 20000, 19, 'product', false, 'inventory', true, 0, 0, true, true,
  true, '{}', '{}', 'https://cdn.example.com/asiento.jpg',
  pg_temp.ours('optimized/mia.jpg'));
select is(pg_temp.copy('21', 'asiento.jpg', 'asiento') ->> 'replaced', 'true', 'the large photo is copied');
select is((select image_url_optimized from public.products
           where id = 'f0710000-0000-4000-8000-000000000121'), pg_temp.ours('optimized/mia.jpg'),
  'the light one it already had stays');

-- The same address in another shop waits for its own copy.
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_search_terms, tags, image_url
) values
  ('f0710000-0000-4000-8000-000000000131', 'f0710000-0000-4000-8000-000000000001',
   'Luz', 'FILA-31', 9000, 3000, 19, 'product', false, 'inventory', true, 0, 0, true, true, true,
   '{}', '{}', 'https://cdn.example.com/luz.jpg'),
  ('f0710000-0000-4000-8000-000000000132', 'f0710000-0000-4000-8000-000000000002',
   'Luz', 'FILA-32', 9000, 3000, 19, 'product', false, 'inventory', true, 0, 0, true, true, true,
   '{}', '{}', 'https://cdn.example.com/luz.jpg');
select is(pg_temp.copy('31', 'luz.jpg', 'luz') ->> 'replaced', 'true', 'one shop''s copy lands');
select is((select image_url from public.products where id = 'f0710000-0000-4000-8000-000000000132'),
  'https://cdn.example.com/luz.jpg', 'the other shop''s product is not touched');

-- Who can do what.
select ok(not has_function_privilege('authenticated',
  'private.dispatch_product_photo_copies_v1()', 'execute'), 'nobody moves the line by hand');
select ok(not has_function_privilege('service_role',
  'public.product_photos_next_due_internal(timestamptz)', 'execute'), 'nor reads its clock');
select ok(has_function_privilege('service_role',
  'public.redeem_product_photo_copy_v1(uuid,text)', 'execute'), 'the function still redeems');

select * from finish();

rollback;
