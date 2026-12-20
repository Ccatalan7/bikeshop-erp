-- Vuelta atrás de 20261220092417: los cuerpos que había en producción el 2026-12-20.
--
-- OJO: con ellos, «Crear respaldo» vuelve a pedir más memoria que la máquina (R-146). La tabla
-- `database_backup_parts` se queda con sus respaldos: el motor de antes no los sabe leer y se
-- niega; al volver a aplicar la migración, abren de nuevo.
begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.capture_workshop_backup_internal(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_sql text;
  v_data jsonb;
begin
  if p_tenant_id is null then
    raise exception 'Backup tenant is required' using errcode = '22023';
  end if;
  select string_agg(format(
    'select %L::text as table_name, jsonb_agg(to_jsonb(row)) as rows from public.%I row where %s',
    s.table_name, s.table_name, replace(s.predicate, 'p_tenant_id', '$1')),
    ' union all ' order by s.ord)
    into v_sql from public.workshop_backup_scope_internal() s;
  execute 'select jsonb_object_agg(table_name, rows) from (' || v_sql || ') captured'
    into v_data using p_tenant_id;
  return v_data;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_backup_internal(p_tenant_id uuid, p_backup_name text, p_backup_type text DEFAULT 'manual'::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_backup_id uuid;
  v_data jsonb;
  v_summary jsonb;
  v_size bigint;
begin
  -- Public create_backup rechecks admin authority; the scheduler uses this
  -- private function directly. No new public capture bypass is introduced.
  v_data := public.capture_workshop_backup_internal(p_tenant_id);
  select jsonb_object_agg(k, case when jsonb_typeof(v) = 'array' then jsonb_array_length(v) else 0 end)
    into v_summary from jsonb_each(v_data) captured(k, v);
  v_summary := v_summary || jsonb_build_object(
    'captured_at', statement_timestamp(),
    'capture_contract', 'workshop_graph_v1',
    'chat_attachments', (select count(*) from jsonb_array_elements(
      case when jsonb_typeof(v_data -> 'messages') = 'array' then v_data -> 'messages'
           else '[]'::jsonb end) m
      where m ->> 'type' in ('image', 'file') or (m -> 'metadata') ?| array[
        'url','media_url','documentUrl','document_url']));
  v_size := octet_length(v_data::text);
  insert into public.database_backups(
    tenant_id, backup_name, backup_type, status, backup_data, summary,
    backup_size_bytes, notes, created_by
  ) values (
    p_tenant_id, p_backup_name, p_backup_type, 'completed', v_data, v_summary,
    v_size, p_notes, auth.uid()
  ) returning id into v_backup_id;
  -- Preserve the supplier-secret redaction contract and its measured size.
  if not public.redact_supplier_passwords_from_backup_row(v_backup_id) then
    raise exception 'Created backup could not be sanitized' using errcode = 'P0001';
  end if;
  -- The legacy redactor measures characters. Measure the sanitized UTF-8
  -- payload in bytes here, including non-ASCII customer/description text.
  update public.database_backups b
    set backup_size_bytes = octet_length(b.backup_data::text)
    where b.id = v_backup_id and b.tenant_id = p_tenant_id
    returning b.backup_size_bytes into v_size;
  if v_size is null then
    raise exception 'Sanitized backup size could not be verified' using errcode = 'P0001';
  end if;
  return jsonb_build_object('success', true, 'backup_id', v_backup_id,
    'summary', v_summary, 'size_mb', round((v_size / 1024.0 / 1024.0)::numeric, 2));
exception when others then
  -- The exception block rolls back capture/insertion/redaction together.
  insert into public.database_backups(
    tenant_id, backup_name, backup_type, status, backup_data, error_message, created_by
  ) values (
    p_tenant_id, p_backup_name, p_backup_type, 'failed', '{}'::jsonb, SQLERRM, auth.uid()
  );
  return jsonb_build_object('success', false,
    'error', 'No se pudo completar el respaldo. No se guardó una copia parcial.');
end;
$function$;

CREATE OR REPLACE FUNCTION public.restore_backup_merge(p_backup_id uuid, p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
 SET lock_timeout TO '3s'
AS $function$
declare
  v_data jsonb;
  v_report jsonb;
  v_lock_tables text;
  v_message text;
  v_detail text;
  v_refusal jsonb;
begin
  if not public.can_manage_tenant_backups(p_tenant_id) then
    raise exception 'Backup access denied' using errcode = '42501';
  end if;
  select b.backup_data into v_data from public.database_backups b
   where b.id = p_backup_id and b.tenant_id = p_tenant_id and b.status = 'completed' for update;
  if v_data is null then raise exception 'Backup access denied' using errcode = '42501'; end if;
  -- Writers of the workshop scope wait (or this refuses as busy) until the
  -- recovery commits. OID order; readers are not blocked.
  select string_agg(format('public.%I', t.table_name), ', ' order by to_regclass(format('public.%I', t.table_name))::oid)
    into v_lock_tables from public.workshop_restore_tables_internal() t
   where t.policy in ('standalone', 'root', 'member');
  execute 'lock table ' || v_lock_tables || ' in share row exclusive mode';
  -- The authority is decided again once the locks are held: a role removed
  -- while this waited must not reach the writer.
  if not public.can_manage_tenant_backups(p_tenant_id) then
    raise exception 'Backup access denied' using errcode = '42501';
  end if;
  v_report := public.workshop_restore_run_internal(v_data, p_tenant_id);
  update public.database_backups set restored_at = clock_timestamp(), restored_by = auth.uid(),
    restore_report = jsonb_build_object('restored_at', clock_timestamp(),
      'recovery_mode', 'restore_missing_keep_live', 'contract', 'workshop_graph_v1',
      'changed_rows', jsonb_build_object('inserted', (v_report ->> 'changed_rows')::bigint, 'updated', 0),
      'restored', v_report -> 'restored', 'not_restored', v_report -> 'not_restored',
      'links_dropped', v_report -> 'links_dropped', 'preserved', v_report -> 'preserved',
      'omitted_attachments', v_report -> 'omitted_attachments')
   where id = p_backup_id and tenant_id = p_tenant_id;
  return v_report - 'tables' || jsonb_build_object('success', true, 'backup_id', p_backup_id,
    'recovery_mode', 'restore_missing_keep_live', 'contract', 'workshop_graph_v1',
    'message', case when (v_report ->> 'changed_rows')::bigint = 0
      then 'No faltaba nada: el taller ya tenía todo lo que guarda el respaldo. No se cambió ningún registro.'
      else 'Volvió lo que faltaba. Lo que existía hoy quedó como estaba.' end);
exception
  when sqlstate 'VBRJ1' then
    get stacked diagnostics v_message = message_text, v_detail = pg_exception_detail;
    v_refusal := public.workshop_restore_refusal_internal(v_message, v_detail);
    return jsonb_build_object('success', false, 'backup_id', p_backup_id,
      'error_code', 'restore_merge_not_safe', 'recovery_mode', 'restore_missing_keep_live',
      'refusal', v_refusal, 'message', v_message);
  when check_violation or unique_violation or foreign_key_violation or not_null_violation
       or data_exception then
    return jsonb_build_object('success', false, 'backup_id', p_backup_id,
      'error_code', 'restore_merge_constraint_conflict', 'recovery_mode', 'restore_missing_keep_live',
      'message', 'La recuperación se revirtió completa porque hay datos incompatibles. No se cambió ningún registro.');
  when lock_not_available or deadlock_detected or serialization_failure then
    return jsonb_build_object('success', false, 'backup_id', p_backup_id,
      'error_code', 'restore_merge_busy', 'recovery_mode', 'restore_missing_keep_live',
      'message', 'Hay registros en uso. No se cambió nada; vuelve a intentar cuando termine la operación en curso.');
  when query_canceled then
    return jsonb_build_object('success', false, 'backup_id', p_backup_id,
      'error_code', 'restore_merge_timeout', 'recovery_mode', 'restore_missing_keep_live',
      'message', 'La recuperación tardó demasiado y se revirtió completa. No se cambió ningún registro.');
end;
$function$;

CREATE OR REPLACE FUNCTION public.restore_backup_merge_preflight(p_backup_id uuid, p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_data jsonb;
  v_report jsonb;
  v_refusal jsonb;
  v_message text;
  v_detail text;
begin
  if not public.can_manage_tenant_backups(p_tenant_id) then
    raise exception 'Backup access denied' using errcode = '42501';
  end if;
  select b.backup_data into v_data from public.database_backups b
   where b.id = p_backup_id and b.tenant_id = p_tenant_id and b.status = 'completed';
  if v_data is null then raise exception 'Backup access denied' using errcode = '42501'; end if;
  -- The real engine, then an unconditional rollback of its subtransaction.
  begin
    v_report := public.workshop_restore_run_internal(v_data, p_tenant_id);
    raise exception using errcode = 'VBDRY', message = 'preflight rollback';
  exception
    when sqlstate 'VBDRY' then null;
    when sqlstate 'VBRJ1' then
      get stacked diagnostics v_message = message_text, v_detail = pg_exception_detail;
      v_refusal := public.workshop_restore_refusal_internal(v_message, v_detail);
    when lock_not_available or deadlock_detected or serialization_failure then
      v_refusal := jsonb_build_object('code', 'busy', 'message',
        'Hay registros en uso. No se tocó nada; vuelve a revisar en un momento.');
  end;
  if v_refusal is not null then
    return jsonb_build_object('can_restore', false, 'recovery_mode', 'restore_missing_keep_live',
      'contract', 'workshop_graph_v1', 'refusal', v_refusal, 'message', v_refusal ->> 'message');
  end if;
  return v_report - 'tables' || jsonb_build_object('can_restore', true,
    'recovery_mode', 'restore_missing_keep_live', 'contract', 'workshop_graph_v1',
    'message', case when (v_report ->> 'changed_rows')::bigint = 0
      then 'No falta nada de lo que guarda el respaldo: todo existe hoy y se conserva como está.'
      else 'Vuelve lo que falta; lo que existe hoy se conserva como está.' end);
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_run_internal(p_data jsonb, p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET "TimeZone" TO 'UTC'
AS $function$
declare
  v_invocation uuid;
  v_table record;
  v_rows jsonb;
  v_step jsonb;
  v_restored jsonb := '{}'::jsonb;
  v_tables jsonb := '[]'::jsonb;
  v_preserved jsonb := '[]'::jsonb;
  v_unknown text;
  v_state text;
  v_message text;
begin
  if pg_trigger_depth() <> 0 then
    raise exception 'Recovery cannot be nested in a business trigger' using errcode = '22023';
  end if;
  if p_tenant_id is null or jsonb_typeof(p_data) is distinct from 'object' then
    perform public.workshop_restore_reject_internal('invalid_data', null,
      'El respaldo está dañado. No se tocó nada.');
  end if;
  select string_agg(k, ', ' order by k) into v_unknown from jsonb_object_keys(p_data) k
   where not exists (select 1 from public.workshop_restore_tables_internal() t where t.table_name = k);
  if v_unknown is not null then
    perform public.workshop_restore_reject_internal('unknown_table', null,
      format('El respaldo trae datos que esta versión no sabe recuperar (%s). No se tocó nada.', v_unknown));
  end if;
  v_invocation := public.workshop_restore_open_internal(p_tenant_id);
  for v_table in select * from public.workshop_restore_tables_internal() order by ord loop
    v_rows := p_data -> v_table.table_name;
    if v_rows is null or v_rows = 'null'::jsonb or v_table.policy = 'transient' then
      continue;
    end if;
    if jsonb_typeof(v_rows) is distinct from 'array' then
      perform public.workshop_restore_reject_internal('invalid_data', v_table.table_name,
        format('«%s» del respaldo está dañado. No se tocó nada.',
          public.workshop_restore_table_label(v_table.table_name)));
    end if;
    if jsonb_array_length(v_rows) = 0 then continue; end if;
    if v_table.policy = 'preserve' then
      v_preserved := v_preserved || jsonb_build_array(
        public.workshop_restore_preserved_internal(v_table.table_name, v_rows));
      continue;
    end if;
    begin
      v_step := public.workshop_restore_table_internal(v_invocation, p_tenant_id,
        v_table.table_name, v_table.policy, v_table.root_table, v_table.root_column,
        v_rows, v_restored);
    exception
      when sqlstate 'VBRJ1' then raise;
      when lock_not_available or deadlock_detected or serialization_failure then raise;
      when others then
        get stacked diagnostics v_state = returned_sqlstate, v_message = message_text;
        raise exception using errcode = 'VBRJ1',
          message = format('La base no aceptó «%s» del respaldo: %s. No se tocó nada.',
            public.workshop_restore_table_label(v_table.table_name), v_message),
          detail = jsonb_build_object('code', 'write_refused', 'table', v_table.table_name,
            'sqlstate', v_state)::text;
    end;
    v_restored := jsonb_set(v_restored, array[v_table.table_name], v_step -> 'restored_rows');
    v_tables := v_tables || jsonb_build_array(v_step -> 'report');
  end loop;
  if not public.workshop_restore_close_internal(v_invocation) then
    raise exception 'Recovery invocation did not close' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'changed_rows', coalesce((select sum((t ->> 'restored')::bigint) from jsonb_array_elements(v_tables) t), 0),
    'existing_rows', coalesce((select sum((t ->> 'existing')::bigint) from jsonb_array_elements(v_tables) t), 0),
    'restored', coalesce((select jsonb_agg(jsonb_build_object('table', t ->> 'table', 'label', t ->> 'label',
        'rows', (t ->> 'restored')::bigint, 'examples', t -> 'examples'))
      from jsonb_array_elements(v_tables) t where (t ->> 'restored')::bigint > 0), '[]'::jsonb),
    'not_restored', coalesce((select jsonb_agg(n || jsonb_build_object('table', t ->> 'table', 'label', t ->> 'label'))
      from jsonb_array_elements(v_tables) t cross join lateral jsonb_array_elements(t -> 'not_restored') n), '[]'::jsonb),
    'links_dropped', coalesce((select jsonb_agg(d || jsonb_build_object('table', t ->> 'table', 'label', t ->> 'label'))
      from jsonb_array_elements(v_tables) t cross join lateral jsonb_array_elements(t -> 'links_dropped') d), '[]'::jsonb),
    'omitted_attachments', coalesce((select jsonb_agg(o)
      from jsonb_array_elements(v_tables) t cross join lateral jsonb_array_elements(t -> 'omitted_attachments') o), '[]'::jsonb),
    'preserved', v_preserved,
    'tables', v_tables);
end;
$function$;

drop function if exists public.workshop_restore_run_internal(uuid, uuid);
drop function if exists public.database_backup_rows_internal(uuid, text);
drop function if exists public.database_backup_tables_internal(uuid);
drop function if exists public.workshop_backup_rows_internal(uuid, text);
revoke all on function public.capture_workshop_backup_internal(uuid),
  public.workshop_restore_run_internal(jsonb, uuid)
  from public, anon, authenticated, service_role;
commit;
