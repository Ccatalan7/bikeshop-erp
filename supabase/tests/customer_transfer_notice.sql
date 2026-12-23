-- The signed-in portal must not ask anyone to transfer before the shop's
-- confirmation. No worker, remote session or real order is needed.
begin;
select plan(9);

select ok(not has_function_privilege(
  'anon','public.customer_transfer_notice(public.online_orders)','EXECUTE'
), 'anonymous users cannot project a portal notice');

select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
insert into public.tenants(id,shop_name) values
  ('fa120000-0000-4000-8000-000000000001','Portal de prueba');
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
                       raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('fa120000-0000-4000-8000-000000000002','authenticated','authenticated',
        'portal-transfer@example.invalid','',now(),'{}','{"account_type":"public_store_customer"}',now(),now());

-- Seed the catalog outside the buyer session. Only checkout creates the order.
select set_config('request.jwt.claim.role','service_role',true);
insert into public.products(
  id,tenant_id,name,sku,price,website_price,cost,tax_rate,product_type,is_service,
  purchase_treatment,track_stock,inventory_qty,stock_quantity,min_stock_level,max_stock_level,
  is_active,is_published,show_on_website)
values ('fa120000-0000-4000-8000-000000000011','fa120000-0000-4000-8000-000000000001',
        'Cámara','PORTAL-001',11900,11900,3000,19,'product',false,'inventory',true,1,1,0,10,true,true,true);
select set_config('request.jwt.claim.role','',true);

insert into public.customers(id,tenant_id,auth_user_id,name,email,is_active)
values ('fa120000-0000-4000-8000-000000000003','fa120000-0000-4000-8000-000000000001',
        'fa120000-0000-4000-8000-000000000002','Comprador','portal-transfer@example.invalid',true);
insert into public.website_settings(tenant_id,key,value)
select 'fa120000-0000-4000-8000-000000000001','payment_transfer_'||k,
       case k when 'contact_email' then 'transfer@example.invalid' else 'Texto '||k end
from unnest(array['bank_name','account_number','account_type','account_holder','rut','contact_email',
  'checkout','received_subject','received_body','confirmed_subject','confirmed_body',
  'missing_subject','missing_body','paid_subject','paid_body','ready_subject','ready_body']) as k
on conflict (tenant_id,key) do update set value = excluded.value;

select set_config('request.jwt.claims',
  '{"sub":"fa120000-0000-4000-8000-000000000002","role":"authenticated"}',true);
select set_config('request.jwt.claim.sub','fa120000-0000-4000-8000-000000000002',true);

-- Inserting a bare header triggers processing without a tax-classified item.
-- Go through checkout, so the buyer must really own a processed order.
set local role authenticated;
select set_config('test.portal_order_id', public.create_public_online_order_with_access(
  jsonb_build_object('tenant_id','fa120000-0000-4000-8000-000000000001',
    'customer_id','fa120000-0000-4000-8000-000000000003',
    'checkout_idempotency_key',gen_random_uuid(),
    'customer_email','portal-transfer@example.invalid','customer_name','Comprador',
    'delivery_type','pickup','payment_method','transfer'),
  '[{"product_id":"fa120000-0000-4000-8000-000000000011","quantity":1}]'::jsonb
)->>'order_id',true);
select ok(exists (
  select from public.online_orders o
   where o.id=current_setting('test.portal_order_id')::uuid
     and o.customer_id='fa120000-0000-4000-8000-000000000003'
     and o.status='confirmed' and o.payment_status='pending' and o.sales_invoice_id is not null
     and exists (select from public.online_order_items i where i.order_id=o.id
         and i.tenant_id=o.tenant_id and i.product_id='fa120000-0000-4000-8000-000000000011')
), 'the signed-in buyer sees the processed order and its line before stock approval');
select is((select public.customer_transfer_notice(o) from public.online_orders o
  where id=current_setting('test.portal_order_id')::uuid),null::jsonb,'shadow leaves old portal alone');
reset role;
insert into public.online_transfer_settings(tenant_id,mode)
values ('fa120000-0000-4000-8000-000000000001','live')
on conflict (tenant_id) do update set mode='live';

-- El portal de quien compró antes de encender sigue mostrando la cuenta.
set local role authenticated;
select is((select public.customer_transfer_notice(o) from public.online_orders o
  where id=current_setting('test.portal_order_id')::uuid),null::jsonb,
  'an order bought before the switch keeps the account it was given');
reset role;
update public.online_transfer_stock set waiting_since=clock_timestamp()
 where order_id=current_setting('test.portal_order_id')::uuid;

set local role authenticated;
select is((select public.customer_transfer_notice(o) from public.online_orders o
  where id=current_setting('test.portal_order_id')::uuid),
  '{"transferNotice":"Texto received_body","transferSubject":"Texto received_subject",
     "transferStockConfirmed":false}'::jsonb,
  'the customer sees the editor notice and no instructions before stock');

select is((select public.customer_transfer_notice(jsonb_populate_record(o,'{"status":"ready_for_pickup",
         "payment_status":"paid"}')) ->> 'transferNotice' from public.online_orders o
  where id=current_setting('test.portal_order_id')::uuid),'Texto received_body',
  'forging paid and ready cannot change the actual state');
select is((select public.customer_transfer_notice(jsonb_populate_record(o,
         '{"tenant_id":"fa120000-0000-4000-8000-000000000005"}')) from public.online_orders o
  where id=current_setting('test.portal_order_id')::uuid),null::jsonb,'wrong shop cannot match');
reset role;

-- Provide a row even when RLS would hide it to test the function itself.

select set_config('request.jwt.claims',
  '{"sub":"fa120000-0000-4000-8000-000000000006","role":"authenticated"}',true);
select set_config('request.jwt.claim.sub','fa120000-0000-4000-8000-000000000006',true);
select is((select public.customer_transfer_notice(o) from public.online_orders o
  where id=current_setting('test.portal_order_id')::uuid),null::jsonb,'another buyer cannot project it');
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
select is((select public.customer_transfer_notice(o) from public.online_orders o
  where id=current_setting('test.portal_order_id')::uuid),null::jsonb,'without identity there is no portal copy');
select * from finish();
rollback;
