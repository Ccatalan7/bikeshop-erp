-- What changed while nobody was listening (2026-12-04).
--
-- Broadcast does not repeat what it sent while a topic was away, so a
-- listener that comes back after a cut does not know what it missed. The
-- blunt answer is to read everything again on every return. Sockets here do
-- get cut: one that dropped every 51 seconds read the whole task tray on each
-- join (2026-10-31), and an app left in the background loses its socket every
-- hour, when its token runs out. With twenty tables listened to
-- (20261204090000), reading everything on every return would be a new waste
-- of exactly the kind this work removes.
--
-- Realtime keeps what the database asked it to send, for three days, in
-- `realtime.messages`. So the listener asks: «what did you send me since the
-- last moment I know I was listening?». Nothing: it reads nothing. Something:
-- it reads again only the lists of the tables that are named.
--
-- The answer never carries content: the messages only ever held the table,
-- the operation and the ids and routing columns of the rows
-- (broadcast_table_changes). And the topics are derived from who asks, never
-- from an argument: the shop's and the person's own.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

create or replace function public.table_changes_since_v1(p_since timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  c_limit constant integer := 500;
  v_user uuid := (select auth.uid());
  v_tenant uuid;
  v_as_of timestamptz := clock_timestamp();
  v_topics text[];
  v_count integer;
  v_changes jsonb;
begin
  if v_user is null then
    raise exception 'Sign in to ask what changed' using errcode = '42501';
  end if;

  -- Without a moment to count from, the answer is only the clock of the
  -- database: the listener counts from it the next time.
  if p_since is null then
    return jsonb_build_object('as_of', v_as_of, 'complete', true, 'changes', '[]'::jsonb);
  end if;

  -- Realtime drops what it sent after three days. Beyond one, it is not
  -- promised here: the listener reads everything again.
  if p_since < v_as_of - interval '24 hours' then
    return jsonb_build_object('as_of', v_as_of, 'complete', false, 'changes', '[]'::jsonb);
  end if;

  v_tenant := public.user_tenant_id();
  v_topics := array_remove(array[
    'my-table-changes:' || v_user::text,
    case when v_tenant is not null then 'table-changes:' || v_tenant::text end
  ], null);

  -- A message is stamped when it is written and seen when its transaction
  -- commits: two minutes back cover a write that was still open at `p_since`.
  -- A message read twice costs a list read again, never a wrong answer.
  select count(*),
         coalesce(jsonb_agg(sent.payload - 'id' order by sent.inserted_at), '[]'::jsonb)
    into v_count, v_changes
    from (
      select message.payload, message.inserted_at
        from realtime.messages message
       where message.extension = 'broadcast'
         and message.private = true
         and message.event = 'changed'
         and message.topic = any (v_topics)
         and message.inserted_at > ((p_since - interval '2 minutes') at time zone 'UTC')
       order by message.inserted_at
       limit c_limit + 1
    ) sent;

  -- More than can be said one by one: everything is read again.
  if v_count > c_limit then
    return jsonb_build_object('as_of', v_as_of, 'complete', false, 'changes', '[]'::jsonb);
  end if;

  return jsonb_build_object('as_of', v_as_of, 'complete', true, 'changes', v_changes);
end;
$$;

revoke all on function public.table_changes_since_v1(timestamptz) from public, anon;
grant execute on function public.table_changes_since_v1(timestamptz) to authenticated;

comment on function public.table_changes_since_v1(timestamptz) is
  'What the database sent to the caller''s own table-change topics since a '
  'moment: tables, operations and ids, never content. Asked by a listener '
  'that comes back after a cut, so it reads again only what changed.';

commit;
