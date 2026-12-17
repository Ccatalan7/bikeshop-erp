-- Un asiento manual es una sola escritura (2026-12-18).
--
-- La app guardaba el asiento manual en dos viajes: primero el encabezado, con
-- un número que calculaba el propio equipo, y después las líneas. Un corte
-- entre los dos dejaba un asiento sin líneas, y dos equipos a la vez podían
-- darle el mismo número. Tampoco quedaba escrito por qué se hizo.
--
-- Aquí la base lo escribe entero: cuadrado, con su número, quién lo hizo y el
-- motivo. Repetir el envío no lo duplica, y se corrige con su reverso.

create unique index if not exists uq_journal_entries_manual_reference
  on public.journal_entries (tenant_id, source_reference)
  where source_module = 'Manual' and source_reference is not null;

create unique index if not exists uq_journal_entries_manual_reversal
  on public.journal_entries (tenant_id, reversal_of_id)
  where source_module = 'Manual' and reversal_of_id is not null;

-- Lo que un asiento dice, para comparar un envío repetido con lo guardado.
create or replace function public.manual_journal_content_internal(p_entry_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select jsonb_build_object(
    'date', entry.entry_date,
    'type', entry.type,
    'description', entry.description,
    'reason', entry.notes,
    'reverses', entry.reversal_of_id,
    'lines', (
      select jsonb_agg(line.said order by line.said::text)
        from (
          select jsonb_build_object(
                   'account', stored.account_id,
                   'description', stored.description,
                   'debit', stored.debit_amount::bigint,
                   'credit', stored.credit_amount::bigint
                 ) as said
            from public.journal_lines stored
           where stored.entry_id = entry.id
        ) line
    )
  )
  from public.journal_entries entry
 where entry.id = p_entry_id;
$$;

create or replace function public.post_manual_journal_v1(
  p_operation_key text,
  p_entry_date date,
  p_type text,
  p_description text,
  p_reason text,
  p_lines jsonb
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_user_id uuid := auth.uid();
  v_key text := nullif(btrim(p_operation_key), '');
  v_type text := coalesce(nullif(btrim(p_type), ''), 'manual');
  v_description text := nullif(btrim(p_description), '');
  v_reason text := nullif(btrim(p_reason), '');
  v_existing public.journal_entries%rowtype;
  v_entry_id uuid := gen_random_uuid();
  v_entry_number text;
  v_count integer;
  v_known integer;
  v_sound integer;
  v_debit numeric;
  v_credit numeric;
  v_lines jsonb;
  v_content jsonb;
begin
  if v_user_id is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  if v_key is null or length(v_key) > 180
     or v_type not in ('manual', 'adjustment', 'opening', 'closing')
     or v_description is null or length(v_description) > 500
     or length(coalesce(v_reason, '')) > 2000
     or p_entry_date is null
     or p_entry_date < date '2000-01-01'
     or p_entry_date > current_date + 31
     or coalesce(jsonb_typeof(p_lines), 'null') <> 'array'
     or jsonb_array_length(p_lines) not between 2 and 100 then
    raise exception using errcode = '22023', message = 'manual_journal_invalid';
  end if;

  select jsonb_agg(jsonb_build_object(
           'ordinal', item.ordinality,
           'account_id', account.id,
           'account_code', account.code,
           'account_name', account.name,
           'description', coalesce(nullif(btrim(item.value->>'description'), ''), v_description),
           'debit', coalesce(nullif(item.value->>'debit', '')::numeric, 0),
           'credit', coalesce(nullif(item.value->>'credit', '')::numeric, 0)
         ) order by item.ordinality)
    into v_lines
    from jsonb_array_elements(p_lines) with ordinality item(value, ordinality)
    left join public.accounts account
      on account.tenant_id = v_tenant_id
     and account.is_active is true
     and (
       account.id::text = item.value->>'account_id'
       or (item.value->>'account_id' is null and account.code = item.value->>'account_code')
     );

  select count(*), count(line.account_id),
         count(*) filter (
           where line.debit >= 0 and line.credit >= 0
             and (line.debit > 0) <> (line.credit > 0)
             and line.debit = trunc(line.debit) and line.credit = trunc(line.credit)
         ),
         sum(line.debit), sum(line.credit)
    into v_count, v_known, v_sound, v_debit, v_credit
    from jsonb_to_recordset(v_lines)
      as line(account_id uuid, debit numeric, credit numeric);
  if v_known <> v_count then
    raise exception using errcode = '22023', message = 'manual_journal_account_unknown';
  end if;
  if v_sound <> v_count then
    raise exception using errcode = '22023', message = 'manual_journal_amount_invalid';
  end if;
  if v_debit <> v_credit then
    raise exception using errcode = '22023', message = 'manual_journal_not_balanced';
  end if;

  v_content := jsonb_build_object(
    'date', p_entry_date, 'type', v_type, 'description', v_description,
    'reason', v_reason, 'reverses', null,
    'lines', (
      select jsonb_agg(line.said order by line.said::text)
        from (
          select jsonb_build_object(
                   'account', typed.account_id,
                   'description', typed.description,
                   'debit', typed.debit::bigint,
                   'credit', typed.credit::bigint
                 ) as said
            from jsonb_to_recordset(v_lines)
              as typed(account_id uuid, description text, debit numeric, credit numeric)
        ) line
    )
  );

  perform pg_advisory_xact_lock(hashtextextended(
    v_tenant_id::text || ':manual-journal:' || v_key, 0
  ));
  select * into v_existing
    from public.journal_entries entry
   where entry.tenant_id = v_tenant_id
     and entry.source_module = 'Manual'
     and entry.source_reference = v_key;
  if found then
    if public.manual_journal_content_internal(v_existing.id) is distinct from v_content then
      raise exception using errcode = '23505', message = 'manual_journal_key_reused';
    end if;
    return jsonb_build_object(
      'entry_id', v_existing.id, 'entry_number', v_existing.entry_number,
      'total', v_existing.total_debit::bigint, 'replayed', true
    );
  end if;

  v_entry_number := public.get_next_document_number(v_tenant_id, 'journal_entry');
  insert into public.journal_entries (
    id, tenant_id, entry_number, entry_date, description, type, notes,
    source_module, source_reference, status, total_debit, total_credit, created_by
  ) values (
    v_entry_id, v_tenant_id, v_entry_number, p_entry_date, v_description, v_type,
    v_reason, 'Manual', v_key, 'posted', v_debit, v_credit, v_user_id
  );
  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount
  )
  select v_tenant_id, v_entry_id, line.account_id, line.account_code,
         line.account_name, line.description, line.debit, line.credit
    from jsonb_to_recordset(v_lines)
      as line(
        ordinal bigint, account_id uuid, account_code text, account_name text,
        description text, debit numeric, credit numeric
      )
   order by line.ordinal;

  return jsonb_build_object(
    'entry_id', v_entry_id, 'entry_number', v_entry_number,
    'total', v_debit::bigint, 'replayed', false
  );
end;
$$;

-- Un asiento manual se deshace con otro que lo da vuelta; el primero se queda.
create or replace function public.reverse_manual_journal_v1(
  p_operation_key text,
  p_entry_id uuid,
  p_reason text,
  p_entry_date date default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_user_id uuid := auth.uid();
  v_key text := nullif(btrim(p_operation_key), '');
  v_reason text := nullif(btrim(p_reason), '');
  v_original public.journal_entries%rowtype;
  v_reversal public.journal_entries%rowtype;
  v_entry_id uuid := gen_random_uuid();
  v_entry_number text;
begin
  if v_user_id is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  if v_key is null or length(v_key) > 180
     or v_reason is null or length(v_reason) > 2000 then
    raise exception using errcode = '22023', message = 'manual_journal_invalid';
  end if;

  select * into v_original
    from public.journal_entries entry
   where entry.id = p_entry_id
     and entry.tenant_id = v_tenant_id
     and entry.source_module = 'Manual'
     and entry.reversal_of_id is null
     and entry.status = 'posted'
   for update;
  if not found then
    raise exception using errcode = 'P0002', message = 'manual_journal_not_found';
  end if;

  select * into v_reversal
    from public.journal_entries entry
   where entry.tenant_id = v_tenant_id
     and entry.source_module = 'Manual'
     and entry.reversal_of_id = v_original.id;
  if found then
    if v_reversal.source_reference is distinct from v_key then
      raise exception using errcode = '23505', message = 'manual_journal_already_reversed';
    end if;
    return jsonb_build_object(
      'entry_id', v_reversal.id, 'entry_number', v_reversal.entry_number,
      'reverses', v_original.id, 'replayed', true
    );
  end if;

  v_entry_number := public.get_next_document_number(v_tenant_id, 'journal_entry');
  insert into public.journal_entries (
    id, tenant_id, entry_number, entry_date, description, type, notes,
    source_module, source_reference, status, total_debit, total_credit,
    created_by, reversal_of_id
  ) values (
    v_entry_id, v_tenant_id, v_entry_number,
    coalesce(p_entry_date, v_original.entry_date),
    'Reverso de ' || coalesce(v_original.entry_number, 'un asiento manual')
      || ' · ' || coalesce(v_original.description, ''),
    v_original.type, v_reason, 'Manual', v_key, 'posted',
    v_original.total_credit, v_original.total_debit, v_user_id, v_original.id
  );
  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount
  )
  select v_tenant_id, v_entry_id, line.account_id, line.account_code,
         line.account_name, line.description, line.credit_amount, line.debit_amount
    from public.journal_lines line
   where line.entry_id = v_original.id
   order by line.created_at, line.id;

  return jsonb_build_object(
    'entry_id', v_entry_id, 'entry_number', v_entry_number,
    'reverses', v_original.id, 'replayed', false
  );
end;
$$;

revoke all on function public.manual_journal_content_internal(uuid) from public, anon, authenticated;
revoke all on function public.post_manual_journal_v1(text, date, text, text, text, jsonb) from public, anon;
revoke all on function public.reverse_manual_journal_v1(text, uuid, text, date) from public, anon;
grant execute on function public.post_manual_journal_v1(text, date, text, text, text, jsonb) to authenticated;
grant execute on function public.reverse_manual_journal_v1(text, uuid, text, date) to authenticated;

comment on function public.post_manual_journal_v1(text, date, text, text, text, jsonb) is
  'Escribe un asiento manual entero: cuadrado, numerado por la base, con su motivo y sin duplicarse si el envío se repite.';
comment on function public.reverse_manual_journal_v1(text, uuid, text, date) is
  'Da vuelta un asiento manual con otro asiento; el original queda en el libro.';

notify pgrst, 'reload schema';
