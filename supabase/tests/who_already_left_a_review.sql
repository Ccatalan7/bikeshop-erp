begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Quién ya dejó su reseña en Google. Todo es inventado y se deshace al final.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants(id, shop_name) values
  ('9e1e0000-0000-4000-8000-000000000001', 'Reviewed Shop A'),
  ('9e1e0000-0000-4000-8000-000000000002', 'Reviewed Shop B');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('9e1e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'reviewed-a@example.invalid', '', now(), '{}',
   '{"tenant_id":"9e1e0000-0000-4000-8000-000000000001"}', now(), now()),
  ('9e1e0000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'reviewed-b@example.invalid', '', now(), '{}',
   '{"tenant_id":"9e1e0000-0000-4000-8000-000000000002"}', now(), now());
delete from public.user_profiles where user_id in (
  '9e1e0000-0000-4000-8000-000000000091', '9e1e0000-0000-4000-8000-000000000092');
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active) values
  ('9e1e0000-0000-4000-8000-000000000091', '9e1e0000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('9e1e0000-0000-4000-8000-000000000092', '9e1e0000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.whatsapp_channels(id, tenant_id, phone_number_id, display_name, is_active) values
  ('9e1e0000-0000-4000-8000-000000000131', '9e1e0000-0000-4000-8000-000000000001', 'reviewed-test-a', 'Synthetic A', true);
insert into public.company_settings(tenant_id, key, value) values
  ('9e1e0000-0000-4000-8000-000000000001', 'whatsapp_review_request_enabled', 'true');
insert into public.website_settings(tenant_id, key, value) values
  ('9e1e0000-0000-4000-8000-000000000001', 'google_maps_place_id', 'ChIJSyntheticPlaceA02');

insert into public.customers(id, tenant_id, name, phone) values
  ('9e1e0000-0000-4000-8000-000000000011', '9e1e0000-0000-4000-8000-000000000001', 'Tomás Quiroga', '+56 9 1000 0011'),
  ('9e1e0000-0000-4000-8000-000000000012', '9e1e0000-0000-4000-8000-000000000001', 'Bruno Orqueza', '+56 9 1000 0012'),
  ('9e1e0000-0000-4000-8000-000000000013', '9e1e0000-0000-4000-8000-000000000001', 'Olga Inés Serna', '+56 9 1000 0013'),
  ('9e1e0000-0000-4000-8000-000000000014', '9e1e0000-0000-4000-8000-000000000001', 'Pedro Rivas', '+56 9 1000 0014'),
  ('9e1e0000-0000-4000-8000-000000000015', '9e1e0000-0000-4000-8000-000000000001', 'Pedro Rivas Soto', '+56 9 1000 0015'),
  ('9e1e0000-0000-4000-8000-000000000016', '9e1e0000-0000-4000-8000-000000000001', 'Test Reseñas', '+56 9 1000 0016'),
  ('9e1e0000-0000-4000-8000-000000000017', '9e1e0000-0000-4000-8000-000000000001', 'Tomas Quiroga Vera', '9 1000 0011'),
  ('9e1e0000-0000-4000-8000-000000000018', '9e1e0000-0000-4000-8000-000000000001', 'Elena Duarte', '+56 9 1000 0018'),
  ('9e1e0000-0000-4000-8000-000000000021', '9e1e0000-0000-4000-8000-000000000002', 'Rosa Mena', '+56 9 1000 0021');

-- Lo que se compara de un nombre.
select is(public.google_review_name_words_internal('Mª Ofelia de la Serna'), array['maria','ofelia','serna'],
  'a name is compared without accents, particles or abbreviations');
select is(array[
    public.google_review_name_fit_internal('{tomas,quiroga}', '{tomas,quiroga,vera}'),
    public.google_review_name_fit_internal('{bruno,orquezza,lindor}', '{bruno,orqueza}'),
    public.google_review_name_fit_internal('{olga,ines,marte}', '{olga,ines,serna}'),
    public.google_review_name_fit_internal('{ofelia}', '{ofelia,lindor}'),
    public.google_review_name_fit_internal('{olga,paz}', '{olga,ines,serna}'),
    public.google_review_name_fit_internal('{cirilo,marte}', '{cirilo,lindor}'),
    public.google_review_name_fit_internal('{}', '{cirilo}')],
  array[3, 2, 1, 1, 0, 0, 0],
  'the whole name, one letter off, only the first name, or nothing');

-- A quién se le pidió, y cuándo.
insert into public.whatsapp_review_requests(tenant_id, job_id, delivery_event_id, customer_id, phone, status, created_at) values
  ('9e1e0000-0000-4000-8000-000000000001', gen_random_uuid(), gen_random_uuid(), '9e1e0000-0000-4000-8000-000000000012', '56910000012', 'sent', '2026-12-12 19:10-03'),
  ('9e1e0000-0000-4000-8000-000000000001', gen_random_uuid(), gen_random_uuid(), '9e1e0000-0000-4000-8000-000000000013', '56910000013', 'sent', '2026-12-05 15:30-03');

-- Lo que llega de Google.
select is(public.note_google_reviews_v1('9e1e0000-0000-4000-8000-000000000001', $$[
    {"author_name":"tomas quiroga","author_key":"1001","author_url":"https://www.google.com/maps/contrib/1001/reviews","stars":5,"comment":"Quedó impecable.","reviewed_at":"2026-12-17T19:52:00-03:00"},
    {"author_name":"Bruno Orquezza Lindor","author_key":"1002","stars":5,"comment":"","reviewed_at":"2026-12-14T09:16:00-03:00"},
    {"author_name":"Olga ines Marte","author_key":"1003","stars":5,"reviewed_at":"2026-12-05T18:17:00-03:00"},
    {"author_name":"Pedro Rivas","author_key":"1004","stars":4,"reviewed_at":"2026-12-01T12:00:00-03:00"},
    {"author_name":"Súper P","author_key":"1005","stars":5,"reviewed_at":"2026-12-02T12:00:00-03:00"},
    {"author_name":"Test Reseñas","author_key":"1006","stars":5,"reviewed_at":"2026-12-02T12:00:00-03:00"},
    {"author_name":"","author_key":"1007","stars":5,"reviewed_at":"2026-12-02T12:00:00-03:00"}
  ]$$::jsonb), '{"new": 6, "matched": 3}'::jsonb,
  'six reviews are kept and three are recognised');
select results_eq($$select author_name, right(customer_id::text, 2), match_basis from public.google_reviews
    where tenant_id = '9e1e0000-0000-4000-8000-000000000001' order by author_key$$,
  $$values ('tomas quiroga', '11', 'name'), ('Bruno Orquezza Lindor', '12', 'asked'), ('Olga ines Marte', '13', 'asked'),
           ('Pedro Rivas', null, null), ('Súper P', null, null), ('Test Reseñas', null, null)$$,
  'two records with one phone are one person; two people, nobody; a test customer never');

-- La misma reseña leída con la cuenta del local: otro id, la misma fila, y ahora su respuesta.
select is(public.note_google_reviews_v1('9e1e0000-0000-4000-8000-000000000001', $$[
    {"author_name":"Tomas Quiroga","review_key":"r-1","stars":5,"comment":"Quedó impecable, volveré.","reviewed_at":"2026-12-18T10:00:00-03:00","reply":"Gracias, Tomás.","replied_at":"2026-12-18T11:00:00-03:00"}
  ]$$::jsonb), '{"new": 0, "matched": 0}'::jsonb, 'the same review read from the account is not a new one');
select results_eq($$select author_key, review_key, comment, reply, right(customer_id::text, 2) from public.google_reviews
    where tenant_id = '9e1e0000-0000-4000-8000-000000000001' and author_key = '1001'$$,
  $$values ('1001', 'r-1', 'Quedó impecable, volveré.', 'Gracias, Tomás.', '11')$$,
  'it keeps both ids, the newest words and its customer');

-- Con la lista completa, la que ya no aparece queda anotada. El texto que Google no muestra hace 30 días se borra.
update public.google_reviews set read_at = now() - interval '31 days', comment = 'Muy buen taller.'
  where tenant_id = '9e1e0000-0000-4000-8000-000000000001' and author_key = '1004';
select public.note_google_reviews_v1('9e1e0000-0000-4000-8000-000000000001', '[{"author_name":"Tomas Quiroga","review_key":"r-1","stars":5,"comment":"Quedó impecable, volveré.","reviewed_at":"2026-12-18T10:00:00-03:00"}]'::jsonb, true);
select results_eq($$select gone_at is not null, comment, stars::integer from public.google_reviews
    where tenant_id = '9e1e0000-0000-4000-8000-000000000001' and author_key = '1004'$$,
  $$values (true, null::text, 4)$$, 'what Google no longer shows loses its words, not its stars');
update public.google_reviews set gone_at = null where tenant_id = '9e1e0000-0000-4000-8000-000000000001';

-- Pedida es el mensaje que salió: también el que manda una persona desde el chat, y no el que WhatsApp rechazó.
insert into public.conversations(id, tenant_id, type, channel, status)
select ('9e1e0000-0000-4000-8000-0000000004' || n)::uuid, '9e1e0000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'active'
  from unnest(array['14', '15', '18']) n;
insert into public.whatsapp_conversation_bindings(tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number)
select '9e1e0000-0000-4000-8000-000000000001', ('9e1e0000-0000-4000-8000-0000000004' || n)::uuid, '9e1e0000-0000-4000-8000-000000000131',
       ('9e1e0000-0000-4000-8000-0000000000' || n)::uuid, '569100000' || n, '569100000' || n
  from unnest(array['14', '15', '18']) n;
insert into public.messages(id, conversation_id, tenant_id, content, type, message_direction, external_provider, external_status, metadata, created_at) values
  ('9e1e0000-0000-4000-8000-000000000514', '9e1e0000-0000-4000-8000-000000000414', '9e1e0000-0000-4000-8000-000000000001',
   'Nos ayuda mucho una reseña: https://g.page/r/Synthetic01/review', 'text', 'outbound', 'whatsapp', 'read',
   '{"whatsapp_status":"read","whatsapp_status_updated_at":"2026-12-10T16:00:00Z"}', '2026-12-10 12:00-03'),
  ('9e1e0000-0000-4000-8000-000000000515', '9e1e0000-0000-4000-8000-000000000415', '9e1e0000-0000-4000-8000-000000000001',
   'Nos ayuda mucho una reseña: https://g.page/r/Synthetic01/review', 'text', 'outbound', 'whatsapp', 'failed',
   '{"whatsapp_status":"failed"}', '2026-12-10 12:00-03'),
  ('9e1e0000-0000-4000-8000-000000000518', '9e1e0000-0000-4000-8000-000000000418', '9e1e0000-0000-4000-8000-000000000001',
   'Hola Elena, una reseña nos ayuda mucho.', 'text', 'outbound', 'whatsapp', 'failed',
   '{"template_name":"resena_google_v3","whatsapp_status":"failed"}', '2026-12-15 12:00-03');
insert into public.whatsapp_review_requests(tenant_id, job_id, delivery_event_id, customer_id, phone, status, message_id, created_at) values
  ('9e1e0000-0000-4000-8000-000000000001', gen_random_uuid(), gen_random_uuid(), '9e1e0000-0000-4000-8000-000000000018', '56910000018', 'sent',
   '9e1e0000-0000-4000-8000-000000000518', '2026-12-15 12:00-03');
select results_eq($$select right(c.id::text, 2), count(ask.asked_at)::integer
     from public.customers c left join lateral public.google_review_asks_internal(c.tenant_id, c.id) ask on true
    where c.id in ('9e1e0000-0000-4000-8000-000000000014', '9e1e0000-0000-4000-8000-000000000015', '9e1e0000-0000-4000-8000-000000000018')
    group by c.id order by c.id$$,
  $$values ('14', 1), ('15', 0), ('18', 0)$$, 'a message WhatsApp refused is not a request');

-- A quien ya la dejó no se le pide: ni a la otra ficha con su celular.
insert into public.mechanic_jobs(id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, status, arrival_date) values
  ('9e1e0000-0000-4000-8000-000000000041', '9e1e0000-0000-4000-8000-000000000001', '9e1e0000-0000-4000-8000-000000000011', 'PG-REVIEWED-1', 'item_service', 'service', 'component', 'ENTREGADO', '2026-12-20 09:00-03'),
  ('9e1e0000-0000-4000-8000-000000000042', '9e1e0000-0000-4000-8000-000000000001', '9e1e0000-0000-4000-8000-000000000017', 'PG-REVIEWED-2', 'item_service', 'service', 'component', 'ENTREGADO', '2026-12-20 09:00-03'),
  ('9e1e0000-0000-4000-8000-000000000043', '9e1e0000-0000-4000-8000-000000000001', '9e1e0000-0000-4000-8000-000000000018', 'PG-REVIEWED-3', 'item_service', 'service', 'component', 'ENTREGADO', '2026-12-20 09:00-03'),
  ('9e1e0000-0000-4000-8000-000000000044', '9e1e0000-0000-4000-8000-000000000001', '9e1e0000-0000-4000-8000-000000000014', 'PG-REVIEWED-4', 'item_service', 'service', 'component', 'ENTREGADO', '2026-12-20 09:00-03'),
  ('9e1e0000-0000-4000-8000-000000000045', '9e1e0000-0000-4000-8000-000000000001', '9e1e0000-0000-4000-8000-000000000015', 'PG-REVIEWED-5', 'item_service', 'service', 'component', 'ENTREGADO', '2026-12-20 09:00-03');
insert into public.mechanic_job_delivery_events(tenant_id, job_id, event_kind, occurred_at, recorded_at, actor_id, source, operation_key)
select '9e1e0000-0000-4000-8000-000000000001', job.id, 'delivered', '2026-12-22 08:00-03', '2026-12-22 08:00-03',
       '9e1e0000-0000-4000-8000-000000000091', 'status_transition', 'reviewed-' || job.job_number
  from public.mechanic_jobs job where job.tenant_id = '9e1e0000-0000-4000-8000-000000000001';
select public.process_whatsapp_review_requests_v1('2026-12-22 12:00-03');
select results_eq($$select job.job_number, request.status, request.reason from public.whatsapp_review_requests request
     join public.mechanic_jobs job on job.id = request.job_id
    where request.tenant_id = '9e1e0000-0000-4000-8000-000000000001' order by 1 limit 2$$,
  $$values ('PG-REVIEWED-1', 'skipped', 'already_reviewed'), ('PG-REVIEWED-2', 'skipped', 'already_reviewed')$$,
  'who left a review is not asked again, whichever record it is');
select results_eq($$select job.job_number, coalesce(request.reason, '') in ('already_reviewed', 'asked_this_year')
     from public.whatsapp_review_requests request join public.mechanic_jobs job on job.id = request.job_id
    where request.tenant_id = '9e1e0000-0000-4000-8000-000000000001' and job.job_number > 'PG-REVIEWED-2' order by 1$$,
  $$values ('PG-REVIEWED-3', false), ('PG-REVIEWED-4', true), ('PG-REVIEWED-5', false)$$,
  'asked by hand counts for the year; what WhatsApp refused never does, by hand or not');

-- Lo que ve el mecánico, con su cuenta.
select set_config('request.jwt.claims', '{"sub":"9e1e0000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9e1e0000-0000-4000-8000-000000000091', true);
set local role authenticated;
select is((public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000017') -> 'review') - 'id',
  '{"source":"google","author_name":"Tomas Quiroga","author_url":"https://www.google.com/maps/contrib/1001/reviews","stars":5,"comment":"Quedó impecable, volveré.","reviewed_at":"2026-12-18T13:00:00+00:00","reviewed_precision":"time","basis":"name"}'::jsonb,
  'the customer page shows the review, also in the twin record');
select is(public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000018') ->> 'review', null, 'no review, nothing shown');
select ok((public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000013') ->> 'asked_at') is not null, 'and when it was asked');
select is(public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000021'), null, 'another shop''s customer is not there');
select is((select jsonb_agg(row ->> 'author_name') from jsonb_array_elements(
    public.google_reviews_without_customer_v1('9e1e0000-0000-4000-8000-000000000014')) row),
  '["Pedro Rivas","Súper P","Test Reseñas"]'::jsonb, 'the most alike review comes first');
select throws_ok($$insert into public.google_reviews(tenant_id, author_name, stars) values ('9e1e0000-0000-4000-8000-000000000001','X',1)$$,
  '42501', null, 'nobody writes reviews by hand');

-- La persona dice de quién es, y manda.
select lives_ok($$select public.set_google_review_customer_v1((select id from public.google_reviews where author_key = '1005'),
  '9e1e0000-0000-4000-8000-000000000018')$$, 'a person says whose review it is');
select is(public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000018') #>> '{review,basis}', 'person', 'and it shows');
select public.set_google_review_customer_v1((select id from public.google_reviews where author_key = '1001'), null);
select is(public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000011') ->> 'review', null, 'not theirs: it leaves the page');
select lives_ok($$select public.mark_google_review_left_v1('9e1e0000-0000-4000-8000-000000000014', true);
  select public.mark_google_review_left_v1('9e1e0000-0000-4000-8000-000000000014', true)$$, 'they left one that is not listed');
select is(public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000014') #>> '{review,source}', 'person', 'it counts as left');
select is((public.customer_directory_page_v1('{"view":"reviewed","page":1}') -> 'reviewed_count')::integer, 4,
  'the customer list counts who left a review');
select is((select jsonb_agg(row #>> '{customer,name}') from jsonb_array_elements(
    public.customer_directory_page_v1('{"view":"reviewed","page":1}') -> 'rows') row),
  '["Bruno Orqueza","Olga Inés Serna","Elena Duarte","Pedro Rivas"]'::jsonb, 'the newest review first');
select is(public.customer_directory_page_v1('{"view":"reviewed","page":1}') -> 'google_reviews',
  '{"total": 6, "without_customer": 3, "average": 4.8}'::jsonb, 'with the totals of the shop');
select is(jsonb_array_length(public.customer_directory_page_v1('{"view":"all","page":1}') -> 'rows'), 8, 'every other view stays the same');
select is(public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000014') - 'review',
  '{"asked_at": "2026-12-10T15:00:00+00:00", "asked_read": true}'::jsonb, 'asked by hand shows when, and that they read it');
select public.mark_google_review_left_v1('9e1e0000-0000-4000-8000-000000000014', false);
select is(public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000014') ->> 'review', null, 'and it can be undone');
reset role;

-- Otro taller no ve ni toca nada.
select set_config('request.jwt.claims', '{"sub":"9e1e0000-0000-4000-8000-000000000092","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9e1e0000-0000-4000-8000-000000000092', true);
set local role authenticated;
select is((select count(*)::integer from public.google_reviews), 0, 'another shop sees none');
select throws_ok(format('select public.set_google_review_customer_v1(%L, null)', gen_random_uuid()), 'P0002', null, 'nor touches one');
reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local role authenticated;
select throws_ok($$select public.customer_google_review_v1('9e1e0000-0000-4000-8000-000000000011')$$, '42501', null,
  'without a session there is nothing to read');
reset role;

-- Lo que alguien descartó no vuelve solo, y el resto sigue como estaba.
select is(public.match_google_reviews_internal('9e1e0000-0000-4000-8000-000000000001'), 1,
  'a discarded review goes to the twin record, never back to the same one');
select is((select right(customer_id::text, 2) from public.google_reviews where author_key = '1001'), '17', 'the twin record');

-- Cuándo toca leer.
select ok(public.google_reviews_due_v1('9e1e0000-0000-4000-8000-000000000001'), 'never read: it is due');
insert into public.website_settings(tenant_id, key, value) values
  ('9e1e0000-0000-4000-8000-000000000001', 'google_reviews_last_synced_at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
select ok(not public.google_reviews_due_v1('9e1e0000-0000-4000-8000-000000000001'), 'just read: it waits');
update public.website_settings set value = to_char((now() - interval '24 hours') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  where tenant_id = '9e1e0000-0000-4000-8000-000000000001' and key = 'google_reviews_last_synced_at';
select ok(public.google_reviews_due_v1('9e1e0000-0000-4000-8000-000000000001'), 'a day later it is due again');
select ok(not public.google_reviews_due_v1('9e1e0000-0000-4000-8000-000000000002'), 'a shop without its place on Google never is');

select * from finish();
rollback;
