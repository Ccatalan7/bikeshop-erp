-- Una cartola sin movimientos también es una cartola (2026-12-18).
--
-- 1. El banco manda la mensual aunque el mes cierre como abrió. El ERP no la
--    podía guardar, y al traer varias juntas esa sola frenaba a las demás.
-- 2. Una conciliación aceptaba hasta 24 cartolas, pensadas una por mes; por
--    correo llega una cada treinta movimientos.

CREATE OR REPLACE FUNCTION public.save_bank_statement_import_v1(p_operation_key text, p_file_sha256 text, p_account_fingerprint text, p_erp_account_id uuid, p_source_metadata jsonb, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_user_id uuid := auth.uid();
  v_payload_hash text;
  v_existing record;
  v_import record;
  v_row jsonb;
  v_row_id uuid;
  v_rows_receipt jsonb := '[]'::jsonb;
  v_receipt jsonb;
begin
  if v_user_id is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  if p_operation_key is null or length(trim(p_operation_key)) not between 1 and 200
     or p_file_sha256 !~ '^[0-9a-f]{64}$'
     or (p_account_fingerprint is not null and p_account_fingerprint !~ '^[0-9a-f]{64}$')
     or jsonb_typeof(coalesce(p_source_metadata, '{}'::jsonb)) <> 'object'
     or coalesce(jsonb_typeof(p_rows), 'null') <> 'array'
     or jsonb_array_length(p_rows) > 5000
     -- Sin movimientos sólo si la cartola misma lo dice: cierra como abrió.
     or (jsonb_array_length(p_rows) = 0
         and (p_source_metadata->>'opening_balance' is null
              or p_source_metadata->>'opening_balance'
                   is distinct from p_source_metadata->>'closing_balance')) then
    raise exception using errcode = '22023', message = 'bank_statement_import_payload_invalid';
  end if;
  if not exists (
    select 1 from public.accounts account
     where account.tenant_id = v_tenant_id
       and account.id = p_erp_account_id
       and account.type = 'asset'
       and account.is_active
  ) then
    raise exception using errcode = '42501', message = 'bank_account_not_accessible';
  end if;

  v_payload_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'file_sha256', p_file_sha256,
    'account_fingerprint', p_account_fingerprint,
    'erp_account_id', p_erp_account_id,
    'source_metadata', coalesce(p_source_metadata, '{}'::jsonb),
    'rows', p_rows
  )::text, 'utf8'), 'sha256'), 'hex');

  perform pg_advisory_xact_lock(hashtextextended(
    v_tenant_id::text || ':bank-reconciliation', 0
  ));
  select operation.action, operation.payload_hash, operation.receipt
    into v_existing
    from public.bank_reconciliation_operations operation
   where operation.tenant_id = v_tenant_id
     and operation.operation_key = trim(p_operation_key);
  if found then
    if v_existing.action <> 'create_import'
       or v_existing.payload_hash <> v_payload_hash then
      raise exception using errcode = 'P0001', message = 'bank_reconciliation_idempotency_conflict';
    end if;
    return v_existing.receipt || jsonb_build_object('replayed', true);
  end if;

  insert into public.bank_statement_imports (
    tenant_id, erp_account_id, file_sha256, account_fingerprint,
    source_metadata, created_by
  ) values (
    v_tenant_id, p_erp_account_id, p_file_sha256, p_account_fingerprint,
    coalesce(p_source_metadata, '{}'::jsonb), v_user_id
  )
  on conflict (tenant_id, erp_account_id, file_sha256) do update
    set source_metadata = public.bank_statement_imports.source_metadata
  returning id, revision, status into v_import;

  -- A better reading of the same file replaces the one kept while nobody has
  -- decided anything on it. Until 2026-12-18 the file could not be opened
  -- again once its reader learned to read it.
  if exists (
       select 1 from public.bank_statement_rows row
        where row.tenant_id = v_tenant_id and row.import_id = v_import.id
     )
     and not exists (
       select 1 from public.bank_reconciliation_row_decisions decision
        where decision.tenant_id = v_tenant_id
          and decision.import_id = v_import.id
          and decision.disposition <> 'pending'
     )
     and exists (
       (select row.source_row_id, row.ordinal, row.fingerprint
          from public.bank_statement_rows row
         where row.tenant_id = v_tenant_id and row.import_id = v_import.id
        except
        select payload.value->>'source_row_id',
               (payload.value->>'ordinal')::integer,
               payload.value->>'fingerprint'
          from jsonb_array_elements(p_rows) payload)
       union all
       (select payload.value->>'source_row_id',
               (payload.value->>'ordinal')::integer,
               payload.value->>'fingerprint'
          from jsonb_array_elements(p_rows) payload
        except
        select row.source_row_id, row.ordinal, row.fingerprint
          from public.bank_statement_rows row
         where row.tenant_id = v_tenant_id and row.import_id = v_import.id)
     ) then
    -- Its pending decisions go with the rows.
    delete from public.bank_statement_rows row
     where row.tenant_id = v_tenant_id and row.import_id = v_import.id;
    update public.bank_statement_imports imported
       set source_metadata = coalesce(p_source_metadata, '{}'::jsonb),
           account_fingerprint = coalesce(p_account_fingerprint, imported.account_fingerprint),
           revision = imported.revision + 1,
           updated_at = now()
     where imported.tenant_id = v_tenant_id and imported.id = v_import.id
     returning imported.id, imported.revision, imported.status into v_import;
  end if;

  if not exists (
    select 1 from public.bank_statement_rows row
     where row.import_id = v_import.id
  ) then
    for v_row in select value from jsonb_array_elements(p_rows)
    loop
      if jsonb_typeof(v_row) <> 'object'
         or coalesce(v_row->>'source_row_id', '') = ''
         or coalesce(v_row->>'description', '') = ''
         or coalesce(v_row->>'normalized_description', '') = ''
         or coalesce(v_row->>'fingerprint', '') !~ '^[0-9a-f]{64}$'
         or coalesce(v_row->>'direction', '') not in ('debit', 'credit', 'unknown')
         or coalesce((v_row->>'ordinal')::integer, 0) not between 1 and 5000
         or coalesce((v_row->>'source_page')::integer, 0) <= 0
         or coalesce((v_row->>'source_line_start')::integer, 0) <= 0
         or coalesce((v_row->>'source_line_end')::integer, 0) <= 0
         or coalesce(nullif(v_row->>'source_page_end', '')::integer,
                     (v_row->>'source_page')::integer)
              < (v_row->>'source_page')::integer
         or (coalesce(nullif(v_row->>'source_page_end', '')::integer,
                      (v_row->>'source_page')::integer)
               = (v_row->>'source_page')::integer
             and (v_row->>'source_line_end')::integer
               < (v_row->>'source_line_start')::integer) then
        raise exception using errcode = '22023', message = 'bank_statement_row_invalid';
      end if;
      insert into public.bank_statement_rows (
        tenant_id, import_id, source_row_id, ordinal, booking_date,
        operation_date, direction, amount, description,
        normalized_description, counterparty_observed, document_number,
        balance, warning_codes, source_page, source_page_end,
        source_line_start, source_line_end, fingerprint
      ) values (
        v_tenant_id,
        v_import.id,
        v_row->>'source_row_id',
        (v_row->>'ordinal')::integer,
        nullif(v_row->>'booking_date', '')::date,
        nullif(v_row->>'operation_date', '')::date,
        v_row->>'direction',
        nullif(v_row->>'amount', '')::numeric,
        v_row->>'description',
        v_row->>'normalized_description',
        nullif(v_row->>'counterparty_observed', ''),
        nullif(v_row->>'document_number', ''),
        nullif(v_row->>'balance', '')::numeric,
        coalesce(array(
          select jsonb_array_elements_text(coalesce(v_row->'warning_codes', '[]'::jsonb))
        ), '{}'::text[]),
        (v_row->>'source_page')::integer,
        nullif(nullif(v_row->>'source_page_end', '')::integer,
               (v_row->>'source_page')::integer),
        (v_row->>'source_line_start')::integer,
        (v_row->>'source_line_end')::integer,
        v_row->>'fingerprint'
      ) returning id into v_row_id;
      v_rows_receipt := v_rows_receipt || jsonb_build_array(jsonb_build_object(
        'source_row_id', v_row->>'source_row_id', 'row_id', v_row_id
      ));
    end loop;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
      'source_row_id', row.source_row_id, 'row_id', row.id
    ) order by row.ordinal), '[]'::jsonb)
      into v_rows_receipt
      from public.bank_statement_rows row
     where row.import_id = v_import.id;
    if jsonb_array_length(v_rows_receipt) <> jsonb_array_length(p_rows)
       or exists (
         select 1
         from jsonb_array_elements(p_rows) payload(row_payload)
         where not exists (
           select 1
           from public.bank_statement_rows stored
           where stored.import_id = v_import.id
             and stored.source_row_id = payload.row_payload->>'source_row_id'
             and stored.ordinal = (payload.row_payload->>'ordinal')::integer
             and stored.fingerprint = payload.row_payload->>'fingerprint'
         )
       ) then
      raise exception using errcode = '55000', message = 'bank_statement_import_shape_conflict';
    end if;
  end if;

  -- Una cartola sin movimientos no deja nada por decidir; si una lectura mejor
  -- encontró alguno, vuelve a estar por revisar.
  update public.bank_statement_imports imported
     set status = case when jsonb_array_length(p_rows) = 0
                       then 'reconciled' else 'review' end,
         updated_at = now()
   where imported.tenant_id = v_tenant_id
     and imported.id = v_import.id
     and imported.status = case when jsonb_array_length(p_rows) = 0
                                then 'review' else 'reconciled' end
     and not exists (
       select 1 from public.bank_reconciliation_row_decisions decision
        where decision.tenant_id = v_tenant_id
          and decision.import_id = v_import.id
     );
  select imported.status into v_import.status
    from public.bank_statement_imports imported
   where imported.tenant_id = v_tenant_id
     and imported.id = v_import.id;

  v_receipt := jsonb_build_object(
    'operation', 'create_import',
    'operation_key', trim(p_operation_key),
    'payload_hash', v_payload_hash,
    'replayed', false,
    'import_id', v_import.id,
    'revision', v_import.revision,
    'status', v_import.status,
    'rows', v_rows_receipt
  );
  insert into public.bank_reconciliation_operations (
    tenant_id, import_id, operation_key, action, payload_hash, receipt, created_by
  ) values (
    v_tenant_id, v_import.id, trim(p_operation_key), 'create_import',
    v_payload_hash, v_receipt, v_user_id
  );
  return v_receipt;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.open_bank_reconciliation_session_v1(p_erp_account_id uuid, p_import_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_user_id uuid := auth.uid();
  v_session public.bank_reconciliation_sessions%rowtype;
  v_created boolean := false;
begin
  if v_user_id is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  if p_erp_account_id is null
     or coalesce(cardinality(p_import_ids), 0) not between 1 and 200 then
    raise exception using errcode = '22023', message = 'bank_reconciliation_session_payload_invalid';
  end if;
  if (
    select count(*)
      from public.bank_statement_imports statement_import
     where statement_import.tenant_id = v_tenant_id
       and statement_import.erp_account_id = p_erp_account_id
       and statement_import.id = any(p_import_ids)
  ) <> cardinality(array(select distinct unnest(p_import_ids))) then
    raise exception using errcode = '42501', message = 'bank_statement_import_not_accessible';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(
    v_tenant_id::text || ':bank-reconciliation', 0
  ));

  select session.*
    into v_session
    from public.bank_reconciliation_sessions session
   where session.tenant_id = v_tenant_id
     and session.id in (
       select statement_import.session_id
         from public.bank_statement_imports statement_import
        where statement_import.tenant_id = v_tenant_id
          and statement_import.id = any(p_import_ids)
          and statement_import.session_id is not null
     )
   order by session.updated_at desc, session.id
   limit 1;

  if v_session.id is null then
    insert into public.bank_reconciliation_sessions (
      tenant_id, erp_account_id, created_by, updated_by
    ) values (
      v_tenant_id, p_erp_account_id, v_user_id, v_user_id
    )
    returning * into v_session;
    v_created := true;
  end if;

  update public.bank_statement_imports statement_import
     set session_id = v_session.id
   where statement_import.tenant_id = v_tenant_id
     and statement_import.id = any(p_import_ids)
     and statement_import.session_id is null;

  return jsonb_build_object(
    'session_id', v_session.id,
    'revision', v_session.revision,
    'draft', v_session.draft,
    'created', v_created,
    'import_ids', (
      select coalesce(jsonb_agg(statement_import.id order by statement_import.created_at), '[]'::jsonb)
        from public.bank_statement_imports statement_import
       where statement_import.tenant_id = v_tenant_id
         and statement_import.session_id = v_session.id
    )
  );
end;
$function$
;
