-- A Mercado Pago order works like in any serious online store (2026-12-01):
-- the customer hears from us once the payment is approved, and an order
-- nobody paid closes by itself once its payment window is over and Mercado
-- Pago has no payment for it.
begin;

select no_plan();

insert into public.tenants (id, shop_name, currency, timezone)
values ('5e710000-0000-4000-8000-000000000001', 'Settlement Test Shop', 'CLP', 'America/Santiago');

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  '5e710000-0000-4000-8000-000000000099', 'authenticated', 'authenticated',
  'settlement-admin@example.invalid', '', now(), '{}'::jsonb,
  jsonb_build_object('tenant_id', '5e710000-0000-4000-8000-000000000001'),
  now(), now()
);
delete from public.user_profiles where user_id = '5e710000-0000-4000-8000-000000000099';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values ('5e710000-0000-4000-8000-000000000099', '5e710000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb, true);

select set_config('request.jwt.claim.sub', '5e710000-0000-4000-8000-000000000099', true);
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', '5e710000-0000-4000-8000-000000000099', 'role', 'authenticated')::text, true);
select set_config('app.public_order_rpc_in_progress', 'true', true);

-- A: Mercado Pago, two hours old, never paid.          (closes)
-- B: Mercado Pago, ten minutes old.                    (still in its window)
-- C: Mercado Pago, two hours old, its link being made. (not yet)
-- D: transfer, two hours old.                          (never by this rule)
-- E: Mercado Pago, three hours old.                    (payment in review)
-- F: Mercado Pago, two hours old, approved observed.   (a payment wins)
-- G: Mercado Pago, two hours old, cancelled by staff.  (no email either)
insert into public.online_orders (
  id, tenant_id, order_number, customer_email, customer_name,
  subtotal, total, status, payment_status, payment_method, delivery_type, created_at
) values
  ('5e710000-0000-4000-8000-0000000000a1', '5e710000-0000-4000-8000-000000000001', 'WEB-SETTLE-A',
   'a@example.invalid', 'Cliente A', 25490, 25490, 'pending', 'pending', 'mercadopago', 'pickup', now() - interval '2 hours'),
  ('5e710000-0000-4000-8000-0000000000b1', '5e710000-0000-4000-8000-000000000001', 'WEB-SETTLE-B',
   'b@example.invalid', 'Cliente B', 10000, 10000, 'pending', 'pending', 'mercadopago', 'pickup', now() - interval '10 minutes'),
  ('5e710000-0000-4000-8000-0000000000c1', '5e710000-0000-4000-8000-000000000001', 'WEB-SETTLE-C',
   'c@example.invalid', 'Cliente C', 10000, 10000, 'pending', 'pending', 'mercadopago', 'pickup', now() - interval '2 hours'),
  ('5e710000-0000-4000-8000-0000000000d1', '5e710000-0000-4000-8000-000000000001', 'WEB-SETTLE-D',
   'd@example.invalid', 'Cliente D', 10000, 10000, 'pending', 'pending', 'transfer', 'pickup', now() - interval '2 hours'),
  ('5e710000-0000-4000-8000-0000000000e1', '5e710000-0000-4000-8000-000000000001', 'WEB-SETTLE-E',
   'e@example.invalid', 'Cliente E', 10000, 10000, 'pending', 'pending', 'mercadopago', 'pickup', now() - interval '3 hours'),
  ('5e710000-0000-4000-8000-0000000000f1', '5e710000-0000-4000-8000-000000000001', 'WEB-SETTLE-F',
   'f@example.invalid', 'Cliente F', 10000, 10000, 'pending', 'pending', 'mercadopago', 'pickup', now() - interval '2 hours'),
  ('5e710000-0000-4000-8000-0000000000a7', '5e710000-0000-4000-8000-000000000001', 'WEB-SETTLE-G',
   'g@example.invalid', 'Cliente G', 10000, 10000, 'pending', 'pending', 'mercadopago', 'pickup', now() - interval '20 minutes');

select set_config('app.public_order_rpc_in_progress', '', true);

-- The checkout writes «order_created» for each one.
insert into public.online_order_events (
  tenant_id, order_id, event_type, from_status, to_status,
  from_payment_status, to_payment_status, changed, expected_version,
  result_version, operation_key, request_snapshot, response_snapshot
)
select o.tenant_id, o.id, 'order_created', null, 'pending', null, 'pending', true, null, 0,
       'settlement-test:created:' || o.order_number, '{"source":"pgtap"}'::jsonb,
       '{"changed":true,"status":"pending","payment_status":"pending"}'::jsonb
  from public.online_orders o
 where o.tenant_id = '5e710000-0000-4000-8000-000000000001';

-- 1. Before paying, the customer receives nothing; a transfer order still
--    says «recibimos tu pedido».
select is(
  (select array_agg(o.order_number order by o.order_number)
     from public.transactional_email_outbox outbox
     join public.online_orders o on o.id = outbox.order_id
    where outbox.tenant_id = '5e710000-0000-4000-8000-000000000001'
      and outbox.message_kind = 'order_received'),
  array['WEB-SETTLE-D'],
  'only the transfer order sends «recibimos tu pedido» before payment'
);

-- 2. Nor does the ERP announce a sale that is not one yet.
select is(
  (select array_agg(n.data->>'order_number' order by n.data->>'order_number')
     from public.erp_notifications n
    where n.tenant_id = '5e710000-0000-4000-8000-000000000001'
      and n.type = 'online_order_created'),
  array['WEB-SETTLE-D'],
  'an unpaid Mercado Pago order is not a «Nueva venta online»'
);

-- 3. The payment email is the purchase confirmation.
select is(
  public.transactional_email_subject('payment_confirmed', 'WEB-SETTLE-A'),
  'Confirmamos tu compra WEB-SETTLE-A',
  'the paid order email confirms the purchase'
);

-- 4. Only the payment worker settles.
select ok(
  not has_function_privilege('authenticated', 'public.claim_mercadopago_order_settlements_v1(text,integer,integer)', 'execute')
  and not has_function_privilege('anon', 'public.claim_mercadopago_order_settlements_v1(text,integer,integer)', 'execute')
  and not has_function_privilege('authenticated', 'public.complete_mercadopago_order_settlement_v1(uuid,uuid,text,jsonb,text)', 'execute')
  and not has_function_privilege('service_role', 'private.close_unpaid_mercadopago_order_v1(uuid,uuid,jsonb)', 'execute')
  and not has_table_privilege('authenticated', 'public.online_order_payment_settlements', 'select'),
  'neither staff nor the store can claim, close or read settlements'
);
select throws_ok(
  $$select public.claim_mercadopago_order_settlements_v1('pgtap', 5, 120)$$,
  '42501',
  'Only the payment worker settles orders',
  'a signed-in user is refused'
);

-- C is having its link made right now.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select public.begin_mercadopago_preference_creation(
  '5e710000-0000-4000-8000-0000000000c1', repeat('c', 64),
  '5e710000-0000-4000-8000-0000000000c2', 'pgtap-settlement', 30
);

-- G is cancelled by staff before anything else: an unpaid online payment
-- sends no cancellation email.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', '5e710000-0000-4000-8000-000000000099', 'role', 'authenticated')::text, true);
select public.cancel_online_order('5e710000-0000-4000-8000-0000000000a7', 'El cliente no siguió');
select is(
  (select count(*)::integer from public.transactional_email_outbox
    where order_id = '5e710000-0000-4000-8000-0000000000a7'),
  0,
  'staff cancelling an unpaid Mercado Pago order emails nobody'
);

-- 5. The worker claims the orders whose window is over.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
create temp table settlement_claims on commit drop as
select item
  from jsonb_array_elements(public.claim_mercadopago_order_settlements_v1('pgtap-worker', 10, 120)) item;

select is(
  (select array_agg(o.order_number order by o.order_number)
     from settlement_claims c
     join public.online_orders o on o.id = (c.item->>'order_id')::uuid),
  array['WEB-SETTLE-A', 'WEB-SETTLE-E', 'WEB-SETTLE-F'],
  'the unpaid Mercado Pago orders past their window, and nothing else'
);
select is(
  (select c.item->'external_references'
     from settlement_claims c
    where c.item->>'order_id' = '5e710000-0000-4000-8000-0000000000a1'),
  '["5e710000-0000-4000-8000-0000000000a1"]'::jsonb,
  'an order without a link is looked up by its own id'
);
select is(
  jsonb_array_length(public.claim_mercadopago_order_settlements_v1('pgtap-worker-2', 10, 120)),
  0,
  'a claimed order is not claimed twice'
);

-- 6. A stranger's lease changes nothing.
select is(
  public.complete_mercadopago_order_settlement_v1(
    '5e710000-0000-4000-8000-0000000000a1', gen_random_uuid(), 'none', '[]'::jsonb, null
  )->>'accepted',
  'false',
  'a lost lease is refused'
);

-- 7. Mercado Pago has nothing for A: it closes, without an email.
select is(
  public.complete_mercadopago_order_settlement_v1(
    '5e710000-0000-4000-8000-0000000000a1',
    (select (c.item->>'lease_token')::uuid from settlement_claims c
      where c.item->>'order_id' = '5e710000-0000-4000-8000-0000000000a1'),
    'none',
    '[{"id":"111","status":"rejected"}]'::jsonb,
    null
  )->>'state',
  'closed',
  'no payment at Mercado Pago closes the order'
);
select is(
  (select status || ':' || payment_status || ':' || (cancelled_by is null)::text
     from public.online_orders where id = '5e710000-0000-4000-8000-0000000000a1'),
  'cancelled:pending:true',
  'the order is cancelled by the system and stays unpaid'
);
select ok(
  (select cancelled_reason like 'Sin pago:%'
     from public.online_orders where id = '5e710000-0000-4000-8000-0000000000a1'),
  'its reason says nobody paid'
);
select is(
  (select operation_key || ' ' || (request_snapshot->>'source')
     from public.online_order_events
    where order_id = '5e710000-0000-4000-8000-0000000000a1'
      and event_type = 'status_transition'
      and to_status = 'cancelled'),
  'mercadopago_unpaid_close:5e710000-0000-4000-8000-0000000000a1 mercadopago_settlement',
  'the closing is recorded with what Mercado Pago said'
);
select is(
  (select count(*)::integer from public.transactional_email_outbox
    where order_id = '5e710000-0000-4000-8000-0000000000a1'),
  0,
  'and the customer gets no email about an order never paid'
);
select is(
  (select provider_payments from public.online_order_payment_settlements
    where order_id = '5e710000-0000-4000-8000-0000000000a1'),
  '[{"id": "111", "status": "rejected"}]'::jsonb,
  'the settlement keeps what Mercado Pago had'
);

-- 8. A payment in review waits half an hour.
select is(
  public.complete_mercadopago_order_settlement_v1(
    '5e710000-0000-4000-8000-0000000000e1',
    (select (c.item->>'lease_token')::uuid from settlement_claims c
      where c.item->>'order_id' = '5e710000-0000-4000-8000-0000000000e1'),
    'in_review',
    '[{"id":"222","status":"in_process"}]'::jsonb,
    null
  )->>'state',
  'in_review',
  'a payment in review keeps the order open'
);
select ok(
  (select next_attempt_at between clock_timestamp() + interval '29 minutes'
                              and clock_timestamp() + interval '31 minutes'
     from public.online_order_payment_settlements
    where order_id = '5e710000-0000-4000-8000-0000000000e1'),
  'and asks again in half an hour'
);
select is(
  (select status from public.online_orders where id = '5e710000-0000-4000-8000-0000000000e1'),
  'pending',
  'the order in review is untouched'
);

-- 9. An approved payment already observed always wins over a «none».
select public.record_mercadopago_payment_observation(
  '5e710000-0000-4000-8000-0000000000f1', '5e710000-0000-4000-8000-000000000001',
  'pay-f-1', 'approved', 10000, 'CLP', now() - interval '1 hour', '{}'::jsonb
);
select is(
  public.complete_mercadopago_order_settlement_v1(
    '5e710000-0000-4000-8000-0000000000f1',
    (select (c.item->>'lease_token')::uuid from settlement_claims c
      where c.item->>'order_id' = '5e710000-0000-4000-8000-0000000000f1'),
    'none', '[]'::jsonb, null
  )->>'closed',
  'false',
  'an order with an approved payment is never closed'
);
select is(
  (select state || ':' || last_error from public.online_order_payment_settlements
    where order_id = '5e710000-0000-4000-8000-0000000000f1'),
  'retry:busy',
  'it is looked at again'
);
select is(
  (select status from public.online_orders where id = '5e710000-0000-4000-8000-0000000000f1'),
  'pending',
  'and stays as it was'
);

-- 10. When Mercado Pago cannot be asked, nothing closes and it backs off.
update public.online_order_payment_settlements
   set next_attempt_at = clock_timestamp() - interval '1 minute'
 where order_id = '5e710000-0000-4000-8000-0000000000e1';
create temp table settlement_claims_2 on commit drop as
select item
  from jsonb_array_elements(public.claim_mercadopago_order_settlements_v1('pgtap-worker-3', 10, 120)) item;
select is(
  (select array_agg(o.order_number order by o.order_number)
     from settlement_claims_2 c
     join public.online_orders o on o.id = (c.item->>'order_id')::uuid),
  array['WEB-SETTLE-E'],
  'the order in review is claimed again when its time comes'
);
select is(
  public.complete_mercadopago_order_settlement_v1(
    '5e710000-0000-4000-8000-0000000000e1',
    (select (c.item->>'lease_token')::uuid from settlement_claims_2 c),
    'retry', '[]'::jsonb, 'search_http_500'
  )->>'state',
  'retry',
  'a failed search is a retry'
);
select is(
  (select status || ':' || s.last_error || ':' || s.attempt_count
     from public.online_orders o
     join public.online_order_payment_settlements s on s.order_id = o.id
    where o.id = '5e710000-0000-4000-8000-0000000000e1'),
  'pending:search_http_500:2',
  'the order stays open and the error is kept'
);
select ok(
  (select next_attempt_at between clock_timestamp() + interval '9 minutes'
                              and clock_timestamp() + interval '11 minutes'
     from public.online_order_payment_settlements
    where order_id = '5e710000-0000-4000-8000-0000000000e1'),
  'the second failure waits ten minutes'
);

select * from finish();
rollback;
