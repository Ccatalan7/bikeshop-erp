-- Pantallazos en el asistente (20261213010000).
begin;

select no_plan();

select has_table('public', 'assistant_message_images', 'the image ledger exists');
select ok((select class.relrowsecurity and class.relforcerowsecurity
  from pg_class class
  join pg_namespace namespace on namespace.oid = class.relnamespace
  where namespace.nspname = 'public' and class.relname = 'assistant_message_images'),
  'images force RLS like the rest of the ledger');
select ok(not exists (
  select 1 from unnest(array['anon', 'authenticated', 'service_role']) role_name
  cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) privilege
  where has_table_privilege(role_name, 'public.assistant_message_images', privilege)),
  'nobody reads or writes the images directly');
select ok(has_function_privilege('authenticated',
  'public.assistant_attach_message_images_v1(uuid,jsonb)', 'EXECUTE')
  and has_function_privilege('authenticated',
  'public.assistant_thread_images_v1(uuid)', 'EXECUTE'),
  'the caller attaches and reads images of its own thread');
select ok(not has_function_privilege('anon',
  'public.assistant_attach_message_images_v1(uuid,jsonb)', 'EXECUTE')
  and not has_function_privilege('anon',
  'public.assistant_thread_images_v1(uuid)', 'EXECUTE'),
  'the public key reaches no image');
select ok(not has_function_privilege('authenticated',
  'private.problem_report_image_v1(uuid,uuid,integer)', 'EXECUTE')
  and not has_function_privilege('service_role',
  'private.problem_report_image_v1(uuid,uuid,integer)', 'EXECUTE'),
  'report images stay with the report session');

insert into public.tenants(id, shop_name, owner_email) values
('a1900000-0000-4000-8000-000000000001', 'Screens A', 'owner-a@example.invalid'),
('a1900000-0000-4000-8000-000000000002', 'Screens B', 'owner-b@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
('a1900000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
 'staff-a@example.invalid', '', now(), '{}', '{}', now(), now()),
('a1900000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
 'staff-b@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions) values
('a1900000-0000-4000-8000-000000000011', 'a1900000-0000-4000-8000-000000000001',
 'cashier', '{}'),
('a1900000-0000-4000-8000-000000000012', 'a1900000-0000-4000-8000-000000000002',
 'admin', '{}');

-- A real 1×1 PNG and a JPEG header with padding: the database checks the
-- magic bytes, not the pixels.
create temp table screen_fixture as select
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII='::text as png,
  replace(encode('\xffd8ffe0'::bytea || decode(repeat('00', 120), 'hex'), 'base64'), E'\n', '') as jpeg;
grant select on screen_fixture to authenticated;

select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a1900000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1900000-0000-4000-8000-000000000011', true);
set local role authenticated;

create temp table screen_run as select public.assistant_begin_run_v1(
  'a1900000-0000-4000-8000-000000000101', repeat('b', 64),
  'estaba tratando de crear el juego y no me deja', 'fast', null, 5, 8, 2048,
  'ai-agent-gateway-v1', 110
) payload;

select throws_ok(format($$select public.assistant_attach_message_images_v1(%L, %L::jsonb)$$,
  (select payload ->> 'runId' from screen_run),
  (select jsonb_build_array(
     jsonb_build_object('mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1),
     jsonb_build_object('mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1),
     jsonb_build_object('mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1),
     jsonb_build_object('mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1),
     jsonb_build_object('mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1))
   from screen_fixture)),
  '22023', 'Invalid assistant images', 'five images in one message are refused');
select throws_ok(format($$select public.assistant_attach_message_images_v1(%L, %L::jsonb)$$,
  (select payload ->> 'runId' from screen_run),
  (select jsonb_build_array(jsonb_build_object(
     'mediaType', 'image/jpeg', 'data', png, 'width', 1, 'height', 1))
   from screen_fixture)),
  '22023', 'Invalid assistant images', 'a PNG declared as JPEG is refused');
select throws_ok(format($$select public.assistant_attach_message_images_v1(%L, %L::jsonb)$$,
  (select payload ->> 'runId' from screen_run),
  '[{"mediaType":"image/png","data":"%%%","width":1,"height":1}]'),
  '22023', 'Invalid assistant images', 'data that is not base64 is refused');
select throws_ok(format($$select public.assistant_attach_message_images_v1(%L, %L::jsonb)$$,
  (select payload ->> 'runId' from screen_run),
  (select jsonb_build_array(jsonb_build_object(
     'mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1, 'name', 'x.png'))
   from screen_fixture)),
  '22023', 'Invalid assistant images', 'an image carries exactly its four keys');

create temp table screen_attach as select public.assistant_attach_message_images_v1(
  (select (payload ->> 'runId')::uuid from screen_run),
  (select jsonb_build_array(
     jsonb_build_object('mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1),
     jsonb_build_object('mediaType', 'image/jpeg', 'data', jpeg, 'width', 1600, 'height', 900))
   from screen_fixture)
) payload;
select is((select jsonb_array_length(payload -> 'images') from screen_attach), 2,
  'two images hang from the message that opened the run');
select is((select payload #>> '{images,1,mediaType}' from screen_attach), 'image/jpeg',
  'images keep their order and type');

select lives_ok(format($$select public.assistant_attach_message_images_v1(%L, %L::jsonb)$$,
  (select payload ->> 'runId' from screen_run),
  (select jsonb_build_array(
     jsonb_build_object('mediaType', 'image/png', 'data', png, 'width', 1, 'height', 1),
     jsonb_build_object('mediaType', 'image/jpeg', 'data', jpeg, 'width', 1600, 'height', 900))
   from screen_fixture)),
  'repeating the same images is a no-op');
select throws_ok(format($$select public.assistant_attach_message_images_v1(%L, %L::jsonb)$$,
  (select payload ->> 'runId' from screen_run),
  (select jsonb_build_array(
     jsonb_build_object('mediaType', 'image/jpeg', 'data', jpeg, 'width', 1600, 'height', 900))
   from screen_fixture)),
  '22023', 'Assistant images were already attached',
  'other images cannot replace the ones already attached');

create temp table screen_thread as select public.assistant_thread_images_v1(
  (select (payload ->> 'threadId')::uuid from screen_run)) payload;
select is((select jsonb_array_length(payload) from screen_thread), 2,
  'the thread returns its images');
select is((select payload #>> '{0,data}' from screen_thread),
  (select png from screen_fixture), 'the model receives the exact bytes, in one line');
select ok((select position(E'\n' in payload #>> '{1,data}') = 0 from screen_thread),
  'base64 without line breaks');
reset role;

select is((select count(*) from public.assistant_message_images image
  where image.thread_id = (select (payload ->> 'threadId')::uuid from screen_run)),
  2::bigint, 'the repeat did not duplicate rows');
select is((public.assistant_run_snapshot_internal_v1(
    (select (payload ->> 'runId')::uuid from screen_run), false, null, null, null)
  #>> '{canonicalMessages,0,imageCount}'), '2',
  'the snapshot says how many images each message carries');

-- Another tenant reaches neither the run nor the thread.
select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a1900000-0000-4000-8000-000000000012', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1900000-0000-4000-8000-000000000012', true);
set local role authenticated;
select throws_ok(format($$select public.assistant_thread_images_v1(%L)$$,
  (select payload ->> 'threadId' from screen_run)),
  '42501', 'Assistant thread is unavailable', 'another shop cannot read the screenshots');
reset role;

-- The report made from that conversation lists them and hands them over.
insert into public.problem_reports (
  tenant_id, report_no, reported_by, reporter_name, kind, title, statement,
  thread_id, status
) values (
  'a1900000-0000-4000-8000-000000000001', 1,
  'a1900000-0000-4000-8000-000000000011', 'Staff A', 'broken',
  'No se puede crear el juego', 'La ficha con stock no se convierte en juego desde la edición.',
  (select (payload ->> 'threadId')::uuid from screen_run), 'agreed'
);
create temp table screen_report as select private.problem_report_get_v1(
  'a1900000-0000-4000-8000-000000000001',
  (select report.id from public.problem_reports report
    where report.tenant_id = 'a1900000-0000-4000-8000-000000000001' and report.report_no = 1)
) payload;
select is((select jsonb_array_length(payload -> 'images') from screen_report), 2,
  'the report lists its screenshots');
select is((select payload #> '{conversation,0,images}' from screen_report), '[1, 2]'::jsonb,
  'the message says which screenshots it brought');
select is((select payload #>> '{images,1,mediaType}' from screen_report), 'image/jpeg',
  'each screenshot keeps its type');
select is((private.problem_report_image_v1(
    'a1900000-0000-4000-8000-000000000001',
    (select report.id from public.problem_reports report
      where report.tenant_id = 'a1900000-0000-4000-8000-000000000001' and report.report_no = 1),
    1) ->> 'data'), (select png from screen_fixture),
  'the report session gets the exact bytes of screenshot 1');
select is(private.problem_report_image_v1(
    'a1900000-0000-4000-8000-000000000002',
    (select report.id from public.problem_reports report
      where report.tenant_id = 'a1900000-0000-4000-8000-000000000001' and report.report_no = 1),
    1), null, 'a report is read only with its own shop');

select * from finish();
rollback;
