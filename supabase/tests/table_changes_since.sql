begin;
select no_plan();

-- What changed while nobody was listening (20261204110000). Everything is
-- synthetic and undone at the end.

-- The copy of the production shape has no Realtime schema
-- (scripts/db/test_production_shape.sh): the table of what was sent is put
-- there with the columns the function reads.
do $$
begin
  if to_regclass('realtime.messages') is null then
    create schema if not exists realtime;
    create table realtime.messages (
      topic text not null,
      extension text not null,
      payload jsonb,
      event text,
      private boolean default false,
      inserted_at timestamp without time zone not null default timezone('utc', clock_timestamp()),
      id uuid not null default gen_random_uuid()
    );
  elsif exists (select 1 from pg_partitioned_table
                 where partrelid = 'realtime.messages'::regclass) then
    -- Since 2026-12-07 the copy brings production's messages, partitioned by
    -- day: the suite opens the days it writes, as table_changes_broadcast
    -- does (minutes ago can fall on the previous UTC day). R-34.
    begin
      execute format(
        'create table realtime.%I partition of realtime.messages for values from (%L) to (%L)',
        'messages_table_changes_since_' || pg_backend_pid()::text,
        date_trunc('day', timezone('utc', clock_timestamp())) - interval '1 day',
        date_trunc('day', timezone('utc', clock_timestamp())) + interval '1 day');
    exception
      when duplicate_table or invalid_object_definition then null;
    end;
  end if;
end;
$$;

select ok(
  not has_function_privilege('anon', 'public.table_changes_since_v1(timestamptz)', 'execute')
  and has_function_privilege('authenticated', 'public.table_changes_since_v1(timestamptz)', 'execute'),
  'whoever is signed in may ask; the public key may not');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c4a90000-0000-4000-8000-000000000001', 'Cambios A', 'cambios-a@example.invalid', 'America/Santiago', true),
  ('c4a90000-0000-4000-8000-000000000002', 'Cambios B', 'cambios-b@example.invalid', 'America/Santiago', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c4a90000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-a@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('c4a90000-0000-4000-8000-000000000092', 'authenticated', 'authenticated',
   'equipo-b@example.invalid', '', now(), '{}', '{}', now(), now()),
  -- Someone of the worker portal: signed in, without a shop profile.
  ('c4a90000-0000-4000-8000-000000000093', 'authenticated', 'authenticated',
   'portal@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in (
  'c4a90000-0000-4000-8000-000000000091', 'c4a90000-0000-4000-8000-000000000092',
  'c4a90000-0000-4000-8000-000000000093');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c4a90000-0000-4000-8000-000000000091', 'c4a90000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('c4a90000-0000-4000-8000-000000000092', 'c4a90000-0000-4000-8000-000000000002', 'admin', '{}', true);

create function pg_temp.sent(p_topic text, p_table text, p_minutes_ago numeric,
  p_event text default 'changed', p_extension text default 'broadcast', p_private boolean default true)
returns void
language sql
as $$
  insert into realtime.messages (topic, extension, payload, event, private, inserted_at)
  values (
    p_topic, p_extension,
    jsonb_build_object(
      'table', p_table, 'operation', 'update', 'count', 1,
      'rows', jsonb_build_array(jsonb_build_object('id', gen_random_uuid())),
      'id', gen_random_uuid()),
    p_event, p_private,
    timezone('utc', clock_timestamp() - make_interval(secs => (p_minutes_ago * 60)::double precision)));
$$;

-- Creating the two shops broadcasts their seeded statuses (job_statuses) now
-- that the copy brings Realtime; what this suite counts is only what it
-- sends. R-34, 2026-12-08.
delete from realtime.messages where topic like '%table-changes:c4a90000-%';

select pg_temp.sent('table-changes:c4a90000-0000-4000-8000-000000000001', 'purchase_invoices', 10);
select pg_temp.sent('table-changes:c4a90000-0000-4000-8000-000000000001', 'sales_invoices', 1);
select pg_temp.sent('my-table-changes:c4a90000-0000-4000-8000-000000000091', 'smart_tasks', 0.5);
-- Of another shop and of another person.
select pg_temp.sent('table-changes:c4a90000-0000-4000-8000-000000000002', 'customers', 1);
select pg_temp.sent('my-table-changes:c4a90000-0000-4000-8000-000000000092', 'email_push_subscriptions', 1);
select pg_temp.sent('my-table-changes:c4a90000-0000-4000-8000-000000000093', 'smart_tasks', 1);
-- On the shop's topic, but not a change of a table.
select pg_temp.sent('table-changes:c4a90000-0000-4000-8000-000000000001', 'stock_movements', 1, 'other');
select pg_temp.sent('table-changes:c4a90000-0000-4000-8000-000000000001', 'stock_movements', 1, 'changed', 'presence');
select pg_temp.sent('table-changes:c4a90000-0000-4000-8000-000000000001', 'stock_movements', 1, 'changed', 'broadcast', false);

create function pg_temp.as_user(p_user uuid)
returns void
language sql
as $$
  select set_config('request.jwt.claims',
    case when p_user is null then '' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true);
  select set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

create function pg_temp.tables_since(p_minutes_ago numeric)
returns text
language sql
as $$
  select coalesce(string_agg(change ->> 'table', ',' order by position), '')
    from jsonb_array_elements(
           public.table_changes_since_v1(clock_timestamp() - make_interval(secs => (p_minutes_ago * 60)::double precision))
             -> 'changes') with ordinality as sent(change, position);
$$;

-- Nobody signed in.
select pg_temp.as_user(null);
select throws_ok(
  $$select public.table_changes_since_v1(clock_timestamp() - interval '5 minutes')$$,
  '42501', null, 'without a session nothing is told');

-- Someone of shop A.
select pg_temp.as_user('c4a90000-0000-4000-8000-000000000091');
select is(
  public.table_changes_since_v1(null) - 'as_of',
  '{"complete": true, "changes": []}'::jsonb,
  'without a moment to count from, only the clock is told');
select ok(
  (public.table_changes_since_v1(null) ->> 'as_of')::timestamptz
    between clock_timestamp() - interval '5 seconds' and clock_timestamp(),
  'and the clock is the database''s, now');

select is(pg_temp.tables_since(5), 'sales_invoices,smart_tasks',
  'since five minutes ago: what was sent to the shop and to the person, in order; nothing of another shop or person, nothing that is not a table change');
select is(pg_temp.tables_since(0.1), 'sales_invoices,smart_tasks',
  'two minutes back are read again: a write still open at that moment is not lost');
select is(pg_temp.tables_since(9), 'purchase_invoices,sales_invoices,smart_tasks',
  'since nine minutes ago, the one of ten minutes ago is inside those two minutes');
select is(pg_temp.tables_since(7), 'sales_invoices,smart_tasks',
  'since seven, it is not');

select is(
  (select bool_and(not (change ? 'id') and jsonb_typeof(change -> 'rows') = 'array'
                   and (change -> 'rows' -> 0) ? 'id' and change ->> 'operation' = 'update')
     from jsonb_array_elements(
            public.table_changes_since_v1(clock_timestamp() - interval '5 minutes') -> 'changes') as sent(change)),
  true, 'each change says the table, the operation and the ids of its rows, without the envelope of Realtime');

select is(
  public.table_changes_since_v1(clock_timestamp() - interval '25 hours') - 'as_of',
  '{"complete": false, "changes": []}'::jsonb,
  'beyond a day it is not promised: the listener reads everything again');

-- Someone of shop B and someone without a shop.
select pg_temp.as_user('c4a90000-0000-4000-8000-000000000092');
select is(pg_temp.tables_since(5), 'customers,email_push_subscriptions',
  'shop B is told only its own');
select pg_temp.as_user('c4a90000-0000-4000-8000-000000000093');
select is(pg_temp.tables_since(5), 'smart_tasks',
  'who has no shop profile is told only what was sent to them');

-- More than can be said one by one.
select pg_temp.as_user('c4a90000-0000-4000-8000-000000000091');
insert into realtime.messages (topic, extension, payload, event, private, inserted_at)
select 'table-changes:c4a90000-0000-4000-8000-000000000001', 'broadcast',
       jsonb_build_object('table', 'products', 'operation', 'update', 'count', 1, 'rows', '[]'::jsonb),
       'changed', true, timezone('utc', clock_timestamp() - interval '20 seconds')
  from generate_series(1, 498);
select is(
  jsonb_array_length(public.table_changes_since_v1(clock_timestamp() - interval '5 minutes') -> 'changes'),
  500, 'five hundred changes are still told one by one');
select pg_temp.sent('table-changes:c4a90000-0000-4000-8000-000000000001', 'products', 0.2);
select is(
  public.table_changes_since_v1(clock_timestamp() - interval '5 minutes') - 'as_of',
  '{"complete": false, "changes": []}'::jsonb,
  'one more and it says so: everything is read again');

select * from finish();
rollback;
