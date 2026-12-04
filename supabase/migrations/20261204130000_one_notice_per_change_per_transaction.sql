-- 20261204130000: a row that one transaction writes several times is
-- announced once.
--
-- 2026-12-04, measured on production the first afternoon the ERP listened to
-- the database's own notices (20261204090000). One save of a workshop job
-- (save_mechanic_job_lines_v1: one request, one transaction of 455 ms) sent
-- ten notices in 213 ms — six «this job changed» and four «this job bike
-- changed», for one job and one job bike. One incoming WhatsApp message sent
-- twelve, ten of them «this conversation changed». Each is a statement that
-- wrote the same row again, and every open ERP answers each one by reading
-- the row with its projections (three or four requests): in six hours the
-- nine jobs that changed were announced 99 times and the five invoices 43,
-- and a computer that was only watching read one job 42 times in twenty
-- seconds.
--
-- Realtime delivers what a transaction sent when it commits, all at once,
-- and the listener reads the row as it ended up. A second identical notice
-- about the same row in the same transaction says nothing the first did not.
-- This keeps, for the length of the transaction, the last notice sent about
-- each row, and does not send the same one twice in a row:
--   * update, update, update of one row -> one notice;
--   * insert, update                    -> both (a listener may hear only
--                                          updates);
--   * insert, delete, insert of one id  -> all three: what is kept is the
--                                          last notice, not a set, so a row
--                                          that comes back is said again.
-- The memory is a transaction-local setting (vinabike.notices_sent). It ends
-- with the transaction, and a savepoint that rolls back takes back the
-- notice and its memory together, so what is remembered is exactly what will
-- be delivered. It holds 200 rows; a transaction that touches more announces
-- the rest every time, as before.
--
-- Three of the four senders use it:
--   * table changes, by statement: the same rows of the same table with the
--     same operation (a statement over other rows is another notice);
--   * messaging, by row and payload: a delivery status that changes is a
--     different notice and still travels;
--   * financial projections, by row and operation.
-- ERP notifications carry the row itself and stay as they are.
--
-- It cannot break a write: the helper does only text operations that have no
-- failure case, and returns «not a repeat» for a null argument.
--
-- Recovery: apply again the bodies of broadcast_table_changes
-- (20261204090000), broadcast_messaging_change (20260916010000) and
-- broadcast_financial_projection_change (20260726164000).
-- Locks: CREATE OR REPLACE FUNCTION only; no table is touched.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.notice_repeats_in_transaction_internal(
  p_key text,
  p_signature text
)
returns boolean
language plpgsql
set search_path = pg_catalog, pg_temp
as $repeats$
declare
  -- '|' + md5 of the key (32) + first 8 of the md5 of the signature.
  v_memory text;
  v_token text;
  v_mark text;
  v_at integer;
begin
  if p_key is null or p_signature is null then
    return false;
  end if;
  v_memory := coalesce(pg_catalog.current_setting('vinabike.notices_sent', true), '');
  v_token := '|' || pg_catalog.md5(p_key);
  v_mark := pg_catalog.left(pg_catalog.md5(p_signature), 8);
  v_at := pg_catalog.strpos(v_memory, v_token);
  if v_at > 0 then
    if pg_catalog.substr(v_memory, v_at + 33, 8) = v_mark then
      return true;
    end if;
    perform pg_catalog.set_config(
      'vinabike.notices_sent',
      pg_catalog.left(v_memory, v_at + 32) || v_mark || pg_catalog.substr(v_memory, v_at + 41),
      true
    );
    return false;
  end if;
  -- 200 rows of 41 characters. Past that nothing more is remembered.
  if pg_catalog.length(v_memory) < 8200 then
    perform pg_catalog.set_config('vinabike.notices_sent', v_memory || v_token || v_mark, true);
  end if;
  return false;
end;
$repeats$;

revoke all on function public.notice_repeats_in_transaction_internal(text, text)
  from public, anon, authenticated, service_role;
comment on function public.notice_repeats_in_transaction_internal(text, text) is
  'Dice si el aviso p_signature es el mismo que el último que esta transacción mandó sobre p_key, y lo anota si no. La memoria es el ajuste local vinabike.notices_sent: termina con la transacción y un savepoint que se deshace la deshace con su aviso. Guarda 200 filas; pasado eso responde «no es repetido» (20261204130000).';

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
  v_rows jsonb;
  v_topic text;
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
           jsonb_agg(signalled.signal order by signalled.signal ->> 'id')
             filter (where signalled.signal is not null) as changed_rows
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
    v_rows := case when v_group.changed_count <= 50 then v_group.changed_rows end;
    v_topic := 'table-changes:' || v_group.tenant_id::text;
    -- The same rows, said with the same operation as the last time this
    -- transaction spoke of them: the listener already knows.
    continue when public.notice_repeats_in_transaction_internal(
      v_topic || '|' || tg_table_name || '|' || coalesce(v_rows::text, '*'),
      lower(tg_op)
    );
    perform realtime.send(
      jsonb_build_object(
        'table', tg_table_name,
        'operation', lower(tg_op),
        'count', v_group.changed_count,
        'rows', v_rows
      ),
      'changed',
      v_topic,
      true
    );
  end loop;

  if v_user_keys is not null then
    foreach v_user_key in array v_user_keys loop
      for v_group in
        select addressed.user_id,
               count(*) as changed_count,
               jsonb_agg(addressed.signal order by addressed.signal ->> 'id')
                 filter (where addressed.signal is not null) as changed_rows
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
        v_rows := case when v_group.changed_count <= 50 then v_group.changed_rows end;
        v_topic := 'my-table-changes:' || v_group.user_id;
        continue when public.notice_repeats_in_transaction_internal(
          v_topic || '|' || tg_table_name || '|' || coalesce(v_rows::text, '*'),
          lower(tg_op)
        );
        perform realtime.send(
          jsonb_build_object(
            'table', tg_table_name,
            'operation', lower(tg_op),
            'count', v_group.changed_count,
            'rows', v_rows
          ),
          'changed',
          v_topic,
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
  'Avisa por el tema privado table-changes:<tenant> qué filas cambió una sentencia: tabla, operación, cuántas y, hasta 50, su id y las columnas de ruta que nombra el disparador. Una columna escrita user:<columna> manda además el aviso al tema propio de esa persona, my-table-changes:<user_id>. Nunca contenido: quien escucha vuelve a leer la fila con su propia RLS (20261204090000). Dentro de una transacción no repite el mismo aviso sobre las mismas filas (20261204130000).';

create or replace function public.broadcast_messaging_change()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_record jsonb;
  v_tenant_id uuid;
  v_payload jsonb;
begin
  v_record := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_tenant_id := nullif(v_record ->> 'tenant_id', '')::uuid;
  if v_tenant_id is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  v_payload := jsonb_build_object(
    'table', tg_table_name,
    'operation', lower(tg_op)
  );
  if tg_table_name = 'messages' then
    v_payload := v_payload || jsonb_build_object(
      'message_id', v_record ->> 'id',
      'conversation_id', v_record ->> 'conversation_id',
      'external_status', v_record ->> 'external_status'
    );
  elsif tg_table_name = 'conversations' then
    v_payload := v_payload || jsonb_build_object(
      'conversation_id', v_record ->> 'id'
    );
  else
    v_payload := v_payload || jsonb_build_object(
      'conversation_id', v_record ->> 'conversation_id'
    );
  end if;
  -- The same thing about the same row as the last time this transaction
  -- spoke of it (a conversation written ten times by one incoming message)
  -- is not said again. A delivery status that changed is another payload.
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is not null
     and not public.notice_repeats_in_transaction_internal(
       'messaging:' || v_tenant_id::text || '|' || tg_table_name || '|'
         || coalesce(v_record ->> 'id', ''),
       v_payload::text
     )
  then
    perform realtime.send(
      v_payload || jsonb_build_object('event_id', gen_random_uuid()::text),
      'changed',
      'messaging:' || v_tenant_id::text,
      true
    );
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

revoke all on function public.broadcast_messaging_change()
  from public, anon, authenticated, service_role;
comment on function public.broadcast_messaging_change() is
  'Broadcasts a payload-minimal change signal (table, operation, ids, delivery status) to the tenant''s private messaging topic; content never travels through Realtime. Inside one transaction the same signal about the same row is sent once (20261204130000).';

create or replace function public.broadcast_financial_projection_change()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_record jsonb;
  v_tenant_id uuid;
  v_entity_id text;
  v_kind text;
begin
  v_record := case
    when tg_op = 'DELETE' then to_jsonb(old)
    else to_jsonb(new)
  end;
  v_tenant_id := nullif(v_record ->> 'tenant_id', '')::uuid;
  v_entity_id := nullif(v_record ->> 'id', '');
  v_kind := case tg_table_name
    when 'sales_invoices' then 'salesInvoice'
    when 'sales_payments' then 'salesPayment'
    when 'purchase_invoices' then 'purchaseInvoice'
    when 'purchase_payments' then 'purchasePayment'
    when 'expenses' then 'expense'
    when 'expense_lines' then 'expense'
    when 'expense_payments' then 'expensePayment'
    when 'payroll_vouchers' then 'payroll'
    when 'payroll_voucher_lines' then 'payroll'
    when 'employee_advances' then 'payroll'
    when 'employee_advance_allocations' then 'payroll'
    when 'journal_entries' then 'journalEntry'
    when 'journal_lines' then 'journalEntry'
    when 'accounts' then 'account'
    else null
  end;

  if v_tenant_id is null or v_kind is null then
    raise warning
      'Skipping financial projection broadcast for %.% without a tenant/kind',
      tg_table_schema,
      tg_table_name;
  elsif to_regprocedure(
    'realtime.send(jsonb,text,text,boolean)'
  ) is null then
    -- Public-only production validation clones omit Supabase-managed schemas.
    null;
  elsif public.notice_repeats_in_transaction_internal(
    'financial-projections:' || v_tenant_id::text || '|' || tg_table_name || '|'
      || coalesce(v_entity_id, ''),
    lower(tg_op)
  ) then
    -- The same row, written again by the same transaction (a journal entry
    -- updated after each of its lines): already said.
    null;
  else
    perform realtime.send(
      jsonb_build_object(
        'event_id', gen_random_uuid()::text,
        'kind', v_kind,
        'entity_id', v_entity_id,
        'operation', lower(tg_op)
      ),
      'changed',
      'financial-projections:' || v_tenant_id::text,
      true
    );
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

revoke all on function public.broadcast_financial_projection_change()
  from public, anon, authenticated, service_role;
comment on function public.broadcast_financial_projection_change() is
  'Broadcasts tenant-private, payload-minimal financial projection invalidations after durable source-row changes. Inside one transaction the same operation on the same row is sent once (20261204130000).';

commit;
