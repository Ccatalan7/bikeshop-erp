-- 20261204090000: the tables the ERP shows live say «this row changed» on a
-- tenant-private Broadcast topic, so the app can stop asking Realtime to
-- watch the write-ahead log for it.
--
-- 2026-12-04, measured on production since the restart: realtime.list_changes
-- was 35.5 % of all the time the database worked (54,620 calls, 96 a minute,
-- 11 ms and 3,004 blocks each), through the night, with the shop closed and
-- not one row written to 20 of the 21 published tables. The cost is the
-- asking, not the changes: while a single postgres_changes subscription
-- exists Realtime polls the replication slot and reads pg_publication_tables
-- (21 tables, 580 columns) on every poll. Three devices left open kept 30
-- subscriptions on 12 tables.
--
-- 20260916010000 already moved the inbox and the notifications to Broadcast
-- for the same reason (then 66 %); this does it for every other table the app
-- listens to, with one mechanism instead of one trigger function per table:
--   * broadcast_table_changes(), statement-level with transition tables: one
--     message per statement and tenant to 'table-changes:<tenant_id>', with
--     the table, the operation, how many rows and, for up to 50 of them,
--     their id and the routing columns named in the trigger's arguments
--     (a conversation, a product, a user). A statement that touches more rows
--     says only how many: the listener reloads what it shows.
--   * A routing column written as 'user:<column>' also addresses the same
--     message to that user's own topic, 'my-table-changes:<user_id>': the
--     worker portal signs in without a tenant profile (user_tenant_id() is
--     null for it), so it cannot join the tenant's topic, and a mailbox's
--     push flag concerns one person.
--   * No content travels. The client reads each row again through PostgREST,
--     under its own RLS, before showing anything: joining the topic proves
--     tenant membership, not the right to see every row.
--   * A tenant member can join only the topic of their tenant, and anyone
--     only their own user topic (realtime.messages policies, checked once at
--     join time and never per change).
--
-- The function cannot break a write: it names only columns every one of
-- these tables has (id, tenant_id), reads a routing column by name from the
-- row as JSON (a column dropped later reads as null), and realtime.send
-- swallows its own errors. The tables stay in the supabase_realtime
-- publication: app versions that still subscribe to postgres_changes keep
-- working until every device is updated; emptying the publication is a
-- later, separate step.
--
-- Recovery: drop the triggers named table_changes_broadcast_* and the policy.
-- Locks: CREATE TRIGGER takes SHARE ROW EXCLUSIVE on each table for an
-- instant.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

create or replace function public.broadcast_table_changes()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $broadcast$
declare
  v_keys text[];
  v_user_keys text[];
  v_user_key text;
  v_group record;
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then
    return null;
  end if;

  for i in 0 .. tg_nargs - 1 loop
    if tg_argv[i] like 'user:%' then
      v_keys := v_keys || substr(tg_argv[i], 6);
      v_user_keys := v_user_keys || substr(tg_argv[i], 6);
    else
      v_keys := v_keys || tg_argv[i];
    end if;
  end loop;

  for v_group in
    select signalled.tenant_id,
           count(*) as changed_count,
           jsonb_agg(signalled.signal) filter (where signalled.signal is not null) as changed_rows
      from (
        select changed.tenant_id,
               case when row_number() over (partition by changed.tenant_id) <= 50 then
                 case when v_keys is null then
                   jsonb_build_object('id', changed.id)
                 else
                   jsonb_build_object('id', changed.id) || (
                     select coalesce(jsonb_object_agg(routing.name, to_jsonb(changed) -> routing.name), '{}'::jsonb)
                       from unnest(v_keys) as routing(name)
                   )
                 end
               end as signal
          from changed_rows changed
         where changed.tenant_id is not null
      ) signalled
     group by signalled.tenant_id
  loop
    perform realtime.send(
      jsonb_build_object(
        'table', tg_table_name,
        'operation', lower(tg_op),
        'count', v_group.changed_count,
        'rows', case when v_group.changed_count <= 50 then v_group.changed_rows end
      ),
      'changed',
      'table-changes:' || v_group.tenant_id::text,
      true
    );
  end loop;

  if v_user_keys is not null then
    foreach v_user_key in array v_user_keys loop
      for v_group in
        select addressed.user_id,
               count(*) as changed_count,
               jsonb_agg(addressed.signal) filter (where addressed.signal is not null) as changed_rows
          from (
            select doc.value ->> v_user_key as user_id,
                   case when row_number() over (partition by doc.value ->> v_user_key) <= 50 then
                     jsonb_build_object('id', doc.value -> 'id') || (
                       select coalesce(jsonb_object_agg(routing.name, doc.value -> routing.name), '{}'::jsonb)
                         from unnest(v_keys) as routing(name)
                     )
                   end as signal
              from (select to_jsonb(changed) as value from changed_rows changed) doc
             where doc.value ->> v_user_key is not null
          ) addressed
         group by addressed.user_id
      loop
        perform realtime.send(
          jsonb_build_object(
            'table', tg_table_name,
            'operation', lower(tg_op),
            'count', v_group.changed_count,
            'rows', case when v_group.changed_count <= 50 then v_group.changed_rows end
          ),
          'changed',
          'my-table-changes:' || v_group.user_id,
          true
        );
      end loop;
    end loop;
  end if;
  return null;
end;
$broadcast$;

revoke all on function public.broadcast_table_changes()
  from public, anon, authenticated, service_role;
comment on function public.broadcast_table_changes() is
  'Avisa por el tema privado table-changes:<tenant> qué filas cambió una sentencia: tabla, operación, cuántas y, hasta 50, su id y las columnas de ruta que nombra el disparador. Una columna escrita user:<columna> manda además el aviso al tema propio de esa persona, my-table-changes:<user_id>. Nunca contenido: quien escucha vuelve a leer la fila con su propia RLS (20261204090000).';

-- The tables the app listens to, and the routing columns a listener filters
-- by before reading the row. Every table must have id and tenant_id, and
-- every routing column must exist: checked here, not at the first write.
do $install$
declare
  v_table text;
  v_keys text[];
  v_key text;
  v_args text;
  v_spec record;
begin
  for v_spec in
    select * from (values
      ('mechanic_jobs', array[]::text[]),
      ('mechanic_job_bikes', array['job_id']),
      ('mechanic_job_tasks', array['job_id']),
      ('job_statuses', array[]::text[]),
      ('sales_invoices', array[]::text[]),
      ('sales_payments', array['invoice_id']),
      ('customers', array[]::text[]),
      ('stock_movements', array['product_id']),
      ('stock_adjustments', array['product_id']),
      ('email_push_subscriptions', array['user:user_id']),
      ('purchase_invoices', array[]::text[]),
      ('purchase_payments', array['invoice_id']),
      ('purchase_receipts', array[]::text[]),
      ('purchase_receipt_resolution_allocations', array[]::text[]),
      ('purchase_credit_notes', array[]::text[]),
      ('products', array['parent_set_id']),
      ('smart_purchase_list', array['product_id']),
      ('smart_tasks', array['user:assigned_to']),
      ('online_orders', array[]::text[]),
      ('message_reactions', array['conversation_id', 'message_id'])
    ) as spec(table_name, routing)
  loop
    v_table := v_spec.table_name;
    v_keys := v_spec.routing;
    if to_regclass('public.' || quote_ident(v_table)) is null then
      raise exception 'table_changes_broadcast: public.% does not exist', v_table;
    end if;
    foreach v_key in array array['id', 'tenant_id'] || v_keys loop
      v_key := regexp_replace(v_key, '^user:', '');
      if not exists (
        select 1 from pg_attribute a
         where a.attrelid = to_regclass('public.' || quote_ident(v_table))
           and a.attname = v_key and a.attnum > 0 and not a.attisdropped
      ) then
        raise exception 'table_changes_broadcast: public.%.% does not exist', v_table, v_key;
      end if;
    end loop;
    select coalesce(string_agg(quote_literal(k), ', '), '') into v_args from unnest(v_keys) k;

    execute format('drop trigger if exists table_changes_broadcast_insert on public.%I', v_table);
    execute format('drop trigger if exists table_changes_broadcast_update on public.%I', v_table);
    execute format('drop trigger if exists table_changes_broadcast_delete on public.%I', v_table);
    execute format(
      'create trigger table_changes_broadcast_insert after insert on public.%I '
      'referencing new table as changed_rows for each statement '
      'execute function public.broadcast_table_changes(%s)', v_table, v_args);
    execute format(
      'create trigger table_changes_broadcast_update after update on public.%I '
      'referencing new table as changed_rows for each statement '
      'execute function public.broadcast_table_changes(%s)', v_table, v_args);
    execute format(
      'create trigger table_changes_broadcast_delete after delete on public.%I '
      'referencing old table as changed_rows for each statement '
      'execute function public.broadcast_table_changes(%s)', v_table, v_args);
  end loop;
end
$install$;

do $policy$
begin
  -- Realtime authorizes a private channel by inserting and reading a
  -- synthetic realtime.messages row inside a rolled-back transaction, so the
  -- policy must not filter on the durable `private` column (20260726170500).
  if to_regclass('realtime.messages') is not null then
    execute 'drop policy if exists "Tenant members receive table change broadcasts" on realtime.messages';
    execute $sql$
      create policy "Tenant members receive table change broadcasts"
        on realtime.messages
        for select
        to authenticated
        using (
          extension = 'broadcast'
          and (select realtime.topic()) =
            'table-changes:' || (select public.user_tenant_id())::text
        )
    $sql$;
    execute 'drop policy if exists "Users receive their own table change broadcasts" on realtime.messages';
    execute $sql$
      create policy "Users receive their own table change broadcasts"
        on realtime.messages
        for select
        to authenticated
        using (
          extension = 'broadcast'
          and (select realtime.topic()) =
            'my-table-changes:' || (select auth.uid())::text
        )
    $sql$;
  end if;
end
$policy$;

commit;
