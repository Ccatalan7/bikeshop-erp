-- The site collage keeps the shop's Instagram photos (2026-12-01): the sweep
-- reads the account every quarter of an hour, uploads what is new and stores
-- it in the site's settings, where the store and the editor read it. A story
-- stays after Instagram lets it expire; what is deleted on Instagram leaves.
begin;

select no_plan();

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

update public.meta_channels set is_active = false;
delete from public.meta_channel_sweep_tickets;
delete from net.http_request_queue;
-- The runtime row is data its migration seeds (20261110100000); a
-- structure-only copy has none, and then nothing is ever dispatched. It is
-- seeded as the migration does when it is missing (R-34, 2026-12-07).
insert into public.meta_channel_sweep_runtime (singleton, endpoint)
values (
  true,
  'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/meta-channel-sweep'
)
on conflict (singleton) do nothing;
update public.meta_channel_sweep_runtime set enabled = true;

insert into public.tenants (id, shop_name) values
  ('1a57a6e0-0000-4000-8000-000000000001', 'Instagram Collage Tenant');

insert into public.meta_channels (
  id, tenant_id, provider, external_account_id, display_name, is_active
) values
  ('1a57a6e0-0001-4000-8000-000000000001',
   '1a57a6e0-0000-4000-8000-000000000001',
   'instagram', 'ig-collage-account', 'Instagram Collage', true),
  ('1a57a6e0-0001-4000-8000-000000000002',
   '1a57a6e0-0000-4000-8000-000000000001',
   'facebook_messenger', 'fb-collage-page', 'Messenger Collage', true);

create or replace function pg_temp.photo(p_id text, p_kind text, p_age interval, p_origin text default 'api')
returns jsonb
language sql
as $$
  select jsonb_build_object(
    'id', p_id,
    'kind', p_kind,
    'type', 'IMAGE',
    'image', 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/website/instagram/1a57a6e0-0000-4000-8000-000000000001/' || replace(p_id, ':', '-') || '.jpg',
    'permalink', case when p_kind = 'post' then 'https://www.instagram.com/p/' || p_id || '/' end,
    'taken_at', to_char((now() - p_age) at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'origin', p_origin
  );
$$;

create or replace function pg_temp.stored_ids()
returns text[]
language sql
as $$
  select coalesce(array_agg(item->>'id' order by ordinality), '{}'::text[])
  from public.website_settings setting,
       jsonb_array_elements(setting.value::jsonb->'items') with ordinality as t(item, ordinality)
  where setting.tenant_id = '1a57a6e0-0000-4000-8000-000000000001'
    and setting.key = 'instagram_media_v1';
$$;

-- 1. Only the service reads and writes it.
select ok(
  not has_function_privilege('anon', 'public.record_website_instagram_media_v1(uuid,jsonb,text[],text[],text)', 'execute')
  and not has_function_privilege('authenticated', 'public.record_website_instagram_media_v1(uuid,jsonb,text[],text[],text)', 'execute')
  and not has_function_privilege('anon', 'public.website_instagram_media_state_v1(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.website_instagram_media_state_v1(uuid)', 'execute'),
  'neither the store nor a signed-in user can call the collage functions'
);
select ok(
  not has_table_privilege('authenticated', 'public.meta_instagram_media_checks', 'select')
  and not has_table_privilege('anon', 'public.meta_instagram_media_checks', 'select'),
  'nor read when the account was checked'
);

-- 2. A channel that is not Instagram has no collage.
select is(
  public.website_instagram_media_state_v1('1a57a6e0-0001-4000-8000-000000000002'),
  null,
  'a Messenger channel has no Instagram photos'
);

-- 3. Nothing kept yet: the tenant and no ids.
select is(
  public.website_instagram_media_state_v1('1a57a6e0-0001-4000-8000-000000000001'),
  jsonb_build_object('tenant_id', '1a57a6e0-0000-4000-8000-000000000001', 'ids', '[]'::jsonb),
  'a new account keeps nothing'
);

-- 4. The first read keeps the photos, newest first.
select is(
  public.record_website_instagram_media_v1(
    '1a57a6e0-0001-4000-8000-000000000001',
    jsonb_build_array(
      pg_temp.photo('post-old', 'post', interval '30 days'),
      pg_temp.photo('story-new', 'story', interval '2 hours'),
      pg_temp.photo('post-mid', 'post', interval '5 days'),
      pg_temp.photo('archive:2026-08-21-1', 'story', interval '100 days', 'archive')
    ),
    array['story-new'],
    array['post-mid', 'post-old']
  )->>'stored',
  '4',
  'the first read keeps the four photos'
);
select is(
  pg_temp.stored_ids(),
  array['story-new', 'post-mid', 'post-old', 'archive:2026-08-21-1'],
  'newest first'
);
select is(
  (select setting.value::jsonb->'items'->0->>'image'
     from public.website_settings setting
    where setting.tenant_id = '1a57a6e0-0000-4000-8000-000000000001'
      and setting.key = 'instagram_media_v1'),
  'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/website/instagram/1a57a6e0-0000-4000-8000-000000000001/story-new.jpg',
  'with the uploaded photo'
);
select is(
  public.website_instagram_media_state_v1('1a57a6e0-0001-4000-8000-000000000001')->'ids',
  '["story-new", "post-mid", "post-old", "archive:2026-08-21-1"]'::jsonb,
  'the sweep is told what it already has'
);

-- 5. A read that brings nothing new does not write the setting again.
update public.website_settings
   set updated_at = '2020-01-01T00:00:00Z'
 where tenant_id = '1a57a6e0-0000-4000-8000-000000000001'
   and key = 'instagram_media_v1';
select is(
  public.record_website_instagram_media_v1(
    '1a57a6e0-0001-4000-8000-000000000001', '[]'::jsonb,
    array['story-new'], array['post-mid', 'post-old']
  )->>'changed',
  'false',
  'nothing new changes nothing'
);
select is(
  (select updated_at from public.website_settings
    where tenant_id = '1a57a6e0-0000-4000-8000-000000000001'
      and key = 'instagram_media_v1'),
  '2020-01-01T00:00:00Z'::timestamptz,
  'and the setting is not written'
);

-- 6. A story that expired stays; one deleted before its 24 hours leaves; an
--    archived story stays whatever /stories says.
select is(
  public.record_website_instagram_media_v1(
    '1a57a6e0-0001-4000-8000-000000000001',
    jsonb_build_array(pg_temp.photo('story-gone', 'story', interval '1 hour')),
    array['story-gone', 'story-new'], array['post-mid', 'post-old']
  )->>'added',
  '1',
  'a new story is kept'
);
select is(
  public.record_website_instagram_media_v1(
    '1a57a6e0-0001-4000-8000-000000000001', '[]'::jsonb,
    '{}'::text[], array['post-mid', 'post-old']
  )->>'removed',
  '2',
  'two live stories missing from /stories were deleted'
);
select is(
  pg_temp.stored_ids(),
  array['post-mid', 'post-old', 'archive:2026-08-21-1'],
  'the archived story stays'
);

-- 7. An expired story is never taken for deleted.
select public.record_website_instagram_media_v1(
  '1a57a6e0-0001-4000-8000-000000000001',
  jsonb_build_array(pg_temp.photo('story-yesterday', 'story', interval '30 hours')),
  '{}'::text[], array['post-mid', 'post-old']
);
select ok(
  'story-yesterday' = any(pg_temp.stored_ids()),
  'a story older than a day stays though /stories no longer lists it'
);

-- 8. A post deleted on Instagram leaves; an older one the page does not reach
--    stays.
select public.record_website_instagram_media_v1(
  '1a57a6e0-0001-4000-8000-000000000001',
  jsonb_build_array(pg_temp.photo('post-new', 'post', interval '1 day')),
  null, array['post-new', 'post-mid', 'post-old']
);
select is(
  public.record_website_instagram_media_v1(
    '1a57a6e0-0001-4000-8000-000000000001', '[]'::jsonb,
    null, array['post-new', 'post-old']
  )->>'removed',
  '1',
  'the post missing between two listed ones was deleted'
);
select ok(
  not ('post-mid' = any(pg_temp.stored_ids()))
  and 'post-old' = any(pg_temp.stored_ids()),
  'it is the middle one that leaves'
);
select is(
  public.record_website_instagram_media_v1(
    '1a57a6e0-0001-4000-8000-000000000001', '[]'::jsonb,
    null, array['post-new']
  )->>'removed',
  '0',
  'an older post past the listed page stays'
);

-- 9. A photo from elsewhere is refused.
select throws_ok(
  $$select public.record_website_instagram_media_v1(
      '1a57a6e0-0001-4000-8000-000000000001',
      jsonb_build_array(jsonb_set(pg_temp.photo('post-x', 'post', interval '1 day'),
        '{image}', '"https://evil.example.com/storage/v1/object/public/vinabike-assets/website/instagram/1a57a6e0-0000-4000-8000-000000000001/x.jpg"')),
      null, null)$$,
  '22023',
  'Instagram media item is not valid',
  'a photo outside the storage host is refused'
);
select throws_ok(
  $$select public.record_website_instagram_media_v1(
      '1a57a6e0-0001-4000-8000-000000000001',
      jsonb_build_array(jsonb_set(pg_temp.photo('post-y', 'post', interval '1 day'),
        '{image}', '"https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/website/instagram/00000000-0000-4000-8000-000000000000/y.jpg"')),
      null, null)$$,
  '22023',
  'Instagram media item is not valid',
  'so is one in another tenant''s folder'
);

-- 10. At most 60, the newest.
select public.record_website_instagram_media_v1(
  '1a57a6e0-0001-4000-8000-000000000001',
  (select jsonb_agg(pg_temp.photo('bulk-' || n, 'post', make_interval(mins => n)))
     from generate_series(1, 70) n),
  null, null
);
select is(
  cardinality(pg_temp.stored_ids()),
  60,
  'the site keeps the sixty newest'
);
select is(
  (pg_temp.stored_ids())[1],
  'bulk-1',
  'beginning with the newest'
);

-- 11. The read is recorded, and the account is due again a quarter of an
--     hour later (an hour after an error).
select is(
  (select items_stored from public.meta_instagram_media_checks
    where channel_id = '1a57a6e0-0001-4000-8000-000000000001'),
  60,
  'the check says how many photos the site keeps'
);
delete from public.meta_channel_sweep_tickets;
delete from net.http_request_queue;
select is(
  public.dispatch_meta_channel_sweeps(),
  0,
  'an account read a moment ago is not swept'
);
update public.meta_instagram_media_checks
   set checked_at = clock_timestamp() - interval '15 minutes'
 where channel_id = '1a57a6e0-0001-4000-8000-000000000001';
select is(
  public.dispatch_meta_channel_sweeps(),
  1,
  'a quarter of an hour later the Instagram account is swept'
);
select is(
  (select request.body::jsonb->>'channel_id'
     from net.http_request_queue request),
  '1a57a6e0-0001-4000-8000-000000000001',
  'the Instagram channel, not the Messenger one'
);
delete from public.meta_channel_sweep_tickets;
delete from net.http_request_queue;
select public.record_website_instagram_media_v1(
  '1a57a6e0-0001-4000-8000-000000000001', '[]'::jsonb, null, null, 'media_403'
);
update public.meta_instagram_media_checks
   set checked_at = clock_timestamp() - interval '30 minutes'
 where channel_id = '1a57a6e0-0001-4000-8000-000000000001';
select is(
  public.dispatch_meta_channel_sweeps(),
  0,
  'after a failed read the account waits an hour'
);
select is(
  (pg_temp.stored_ids())[1],
  'bulk-1',
  'and a failed read keeps the photos'
);

select * from finish();
rollback;
