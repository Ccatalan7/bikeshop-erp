-- Vuelta atrás de 20261220094105: el motor que había en producción el 2026-12-20.
-- OJO: con él, consultar un respaldo de hoy tarda 15 segundos y la app corta a los 8 (R-146).
begin;
set local lock_timeout = '5s';
CREATE OR REPLACE FUNCTION public.workshop_restore_table_internal(p_invocation_id uuid, p_tenant_id uuid, p_table text, p_policy text, p_root_table text, p_root_column text, p_rows jsonb, p_restored jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET "TimeZone" TO 'UTC'
AS $function$
declare
  v_rel regclass := to_regclass(format('public.%I', p_table));
  v_rel_text text := format('public.%I', p_table);
  v_label text := public.workshop_restore_table_label(p_table);
  v_pk text[];
  v_pk_key text;
  v_pk_match text;
  v_columns text[];
  v_generated text[];
  v_items jsonb;
  v_count bigint;
  v_text text;
  v_fk record;
  v_child_cols text[];
  v_parent_cols text[];
  v_null_cols text[];
  v_live_match text;
  v_foreign_match text;
  v_child_key text;
  v_parent_key text;
  v_parent_available jsonb;
  v_parent_write boolean;
  v_parent_tenant boolean;
  v_nullable boolean;
  v_self_changed boolean;
  v_pass integer;
  v_link record;
  v_keys text[];
  v_group jsonb;
  v_returned jsonb := '[]'::jsonb;
  v_batch jsonb;
  v_candidates jsonb;
  v_attachments jsonb;
  v_omitted jsonb := '[]'::jsonb;
  v_dropped jsonb := '[]'::jsonb;
  v_missing_parents jsonb := '{}'::jsonb;
  v_derived text[] := case when p_table = 'mechanic_job_items'
    then array['total_price'] else '{}'::text[] end;
  v_opened integer;
  v_released integer;
  v_reason text;
  v_not_restored jsonb;
  v_task jsonb;
  v_part record;
begin
  if v_rel is null then
    perform public.workshop_restore_reject_internal('unknown_table', p_table,
      format('El respaldo trae «%s», que ya no existe. No se tocó nada.', v_label));
  end if;
  select array_agg(a.attname::text order by k.ord) into v_pk
    from pg_constraint c cross join lateral unnest(c.conkey) with ordinality k(n, ord)
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.n
   where c.conrelid = v_rel and c.contype = 'p';
  select coalesce(array_agg(a.attname::text order by a.attnum) filter (where a.attgenerated = ''), '{}'),
         coalesce(array_agg(a.attname::text) filter (where a.attgenerated <> ''), '{}')
    into v_columns, v_generated
    from pg_attribute a where a.attrelid = v_rel and a.attnum > 0 and not a.attisdropped;
  if v_pk is null or not ('tenant_id' = any(v_columns)) then
    perform public.workshop_restore_reject_internal('unsupported_table', p_table,
      format('«%s» no tiene la identidad que la recuperación necesita. No se tocó nada.', v_label));
  end if;
  -- JSON key of a row by its primary key; typed values have one spelling.
  v_pk_key := (select string_agg(format('coalesce(%%1$s->>%L, '''')', k), ' || ''|'' || ') from unnest(v_pk) k);

  -- Shape: objects, known columns, identity and this tenant.
  if exists (select 1 from jsonb_array_elements(p_rows) r(value)
              where jsonb_typeof(r.value) is distinct from 'object') then
    perform public.workshop_restore_reject_internal('invalid_data', p_table,
      format('Una fila de «%s» del respaldo está dañada. No se tocó nada.', v_label));
  end if;
  select string_agg(distinct k, ', ') into v_text
    from jsonb_array_elements(p_rows) r(value) cross join lateral jsonb_object_keys(r.value) k
   where not (k = any(v_columns)) and not (k = any(v_generated));
  if v_text is not null then
    perform public.workshop_restore_reject_internal('unknown_column', p_table,
      format('«%s» del respaldo trae campos que ya no existen (%s). No se tocó nada.', v_label, v_text));
  end if;
  execute format($sql$
    select coalesce(jsonb_agg(jsonb_build_object('o', r.ord, 's', 'candidate', 'row',
        (select jsonb_object_agg(k, t.typed -> k) from jsonb_object_keys(r.value - $2) k))
      order by r.ord), '[]'::jsonb)
      from jsonb_array_elements($1) with ordinality r(value, ord)
      cross join lateral (select to_jsonb(jsonb_populate_record(null::%s, r.value - $2)) as typed) t
  $sql$, v_rel_text) into v_items using p_rows, v_generated;
  if exists (select 1 from jsonb_array_elements(v_items) i(value)
              cross join unnest(v_pk || array['tenant_id']) k
              where coalesce(i.value -> 'row' -> k, 'null'::jsonb) = 'null'::jsonb) then
    perform public.workshop_restore_reject_internal('invalid_data', p_table,
      format('Una fila de «%s» del respaldo no trae su identidad. No se tocó nada.', v_label));
  end if;
  if exists (select 1 from jsonb_array_elements(v_items) i(value)
              where (i.value -> 'row' ->> 'tenant_id')::uuid is distinct from p_tenant_id) then
    perform public.workshop_restore_reject_internal('other_tenant_row', p_table,
      format('«%s» del respaldo trae filas de otro taller. No se tocó nada.', v_label));
  end if;
  execute format('select count(*) from (select 1 from jsonb_array_elements($1) i(value)
      group by %s having count(*) > 1) d', format(v_pk_key, 'i.value->''row'''))
    into v_count using v_items;
  if v_count > 0 then
    perform public.workshop_restore_reject_internal('duplicate_identity', p_table,
      format('«%s» del respaldo repite registros. No se tocó nada.', v_label));
  end if;

  -- Identity: what exists today is kept; another tenant's identity refuses.
  select string_agg(format('l.%I = (i.value->''row''->>%L)::%s', a.attname, a.attname,
           format_type(a.atttypid, a.atttypmod)), ' and ')
    into v_pk_match
    from unnest(v_pk) k join pg_attribute a on a.attrelid = v_rel and a.attname = k;
  execute format($sql$
    select count(*) from jsonb_array_elements($1) i(value)
     where exists (select 1 from %s l where %s and l.tenant_id is distinct from $2)
  $sql$, v_rel_text, v_pk_match) into v_count using v_items, p_tenant_id;
  if v_count > 0 then
    perform public.workshop_restore_reject_internal('other_tenant_identity', p_table,
      format('«%s» del respaldo usa registros de otro taller. No se tocó nada.', v_label));
  end if;
  execute format($sql$
    select coalesce(jsonb_agg(case when exists (select 1 from %s l where %s)
        then jsonb_set(i.value, '{s}', '"existing"') else i.value end
      order by (i.value ->> 'o')::bigint), '[]'::jsonb)
      from jsonb_array_elements($1) i(value)
  $sql$, v_rel_text, v_pk_match) into v_items using v_items;

  -- Aggregates: a member comes back only with its root.
  if p_policy = 'member' then
    select coalesce(jsonb_object_agg(r.value ->> 'id', true), '{}'::jsonb) into v_parent_available
      from jsonb_array_elements(coalesce(p_restored -> p_root_table, '[]'::jsonb)) r(value);
    execute format($sql$
      select coalesce(jsonb_agg(case
          when i.value ->> 's' <> 'candidate'
            or coalesce(i.value -> 'row' ->> %1$L, '') = '' then i.value
          when $2 ? (i.value -> 'row' ->> %1$L) then i.value
          when exists (select 1 from public.%2$I root
                        where root.id = (i.value -> 'row' ->> %1$L)::uuid
                          and root.tenant_id = $3)
            then jsonb_set(i.value, '{s}', '"root_live"')
          else jsonb_set(i.value, '{s}', '"root_not_restored"') end
        order by (i.value ->> 'o')::bigint), '[]'::jsonb)
        from jsonb_array_elements($1) i(value)
    $sql$, p_root_column, p_root_table) into v_items using v_items, v_parent_available, p_tenant_id;
  end if;

  -- A portal account is current authorization, not history: a contact that
  -- comes back never gets its old portal link back (the live one, if any, is
  -- never touched because existing rows are never written).
  if p_table = 'customers' then
    select count(*) into v_count from jsonb_array_elements(v_items) i(value)
     where i.value ->> 's' = 'candidate' and coalesce(i.value -> 'row' ->> 'auth_user_id', '') <> '';
    if v_count > 0 then
      select coalesce(jsonb_agg(case when i.value ->> 's' = 'candidate'
          and coalesce(i.value -> 'row' ->> 'auth_user_id', '') <> ''
          then jsonb_set(i.value, '{row,auth_user_id}', 'null'::jsonb) else i.value end
        order by (i.value ->> 'o')::bigint), '[]'::jsonb)
        into v_items from jsonb_array_elements(v_items) i(value);
      v_dropped := v_dropped || jsonb_build_array(jsonb_build_object('column', 'auth_user_id',
        'parent_table', 'portal_access', 'parent_label', 'acceso al portal', 'rows', v_count));
    end if;
  end if;

  -- Parents. Live (this tenant) or restored in this invocation are available.
  -- Otherwise a nullable link is dropped and a required one keeps the row out.
  -- Another tenant's live parent refuses the recovery. Self references repeat
  -- until stable.
  for v_pass in 1..5 loop
    v_self_changed := false;
    for v_fk in
      select c.oid, c.conname, c.conkey, c.confkey, c.confrelid, c.confmatchtype,
        p.relname as parent_table,
        n.nspname as parent_schema
        from pg_constraint c join pg_class p on p.oid = c.confrelid
        join pg_namespace n on n.oid = p.relnamespace
       where c.conrelid = v_rel and c.contype = 'f'
         and not (n.nspname = 'public' and p.relname = 'tenants')
       order by c.conname
    loop
      select array_agg(ca.attname::text order by k.ord), array_agg(pa.attname::text order by k.ord),
        array_agg(ca.attname::text order by k.ord) filter (where ca.attname <> 'tenant_id'),
        string_agg(format('p.%I = (i.value->''row''->>%L)::%s', pa.attname, ca.attname,
          format_type(ca.atttypid, ca.atttypmod)), ' and ' order by k.ord),
        bool_and(not ca.attnotnull) filter (where ca.attname <> 'tenant_id')
        into v_child_cols, v_parent_cols, v_null_cols, v_live_match, v_nullable
        from unnest(v_fk.conkey, v_fk.confkey) with ordinality k(child_num, parent_num, ord)
        join pg_attribute ca on ca.attrelid = v_rel and ca.attnum = k.child_num
        join pg_attribute pa on pa.attrelid = v_fk.confrelid and pa.attnum = k.parent_num;
      v_nullable := coalesce(v_nullable, false) and cardinality(v_null_cols) > 0;
      v_parent_tenant := exists (select 1 from pg_attribute a where a.attrelid = v_fk.confrelid
        and a.attname = 'tenant_id' and a.atttypid = 'uuid'::regtype and not a.attisdropped);
      v_parent_write := v_fk.parent_schema = 'public' and exists (
        select 1 from public.workshop_restore_tables_internal() t
         where t.table_name = v_fk.parent_table and t.policy in ('standalone', 'root', 'member'));
      v_child_key := (select string_agg(format('coalesce(i.value->''row''->>%L, '''')', c), ' || ''|'' || ')
                        from unnest(v_child_cols) c);
      v_parent_key := (select string_agg(format('coalesce(r.value->>%L, '''')', c), ' || ''|'' || ')
                         from unnest(v_parent_cols) c);
      -- Available parents restored earlier, or candidates of this same table.
      execute format($sql$
        select coalesce(jsonb_object_agg(%s, true), '{}'::jsonb) from (
          select r.value from jsonb_array_elements($1) r(value) where $3
          union all
          select i.value -> 'row' from jsonb_array_elements($2) i(value)
           where $4 and i.value ->> 's' = 'candidate') r(value)
      $sql$, v_parent_key) into v_parent_available
        using coalesce(p_restored -> v_fk.parent_table, '[]'::jsonb), v_items,
          v_parent_write, v_fk.confrelid = v_rel;
      v_foreign_match := case when v_parent_tenant
        then format('exists (select 1 from %I.%I p where %s and p.tenant_id is distinct from $2)',
          v_fk.parent_schema, v_fk.parent_table, v_live_match) else 'false' end;
      execute format($sql$
        select count(*) from jsonb_array_elements($1) i(value)
         where i.value ->> 's' = 'candidate'
           and not exists (select 1 from unnest($3::text[]) c
                            where coalesce(i.value -> 'row' -> c, 'null'::jsonb) = 'null'::jsonb)
           and %s
      $sql$, v_foreign_match) into v_count using v_items, p_tenant_id, v_child_cols;
      if v_count > 0 then
        perform public.workshop_restore_reject_internal('other_tenant_parent', p_table,
          format('«%s» del respaldo apunta a %s de otro taller. No se tocó nada.', v_label,
            public.workshop_restore_table_label(v_fk.parent_table)));
      end if;
      execute format($sql$
        with judged as (
          select i.value, (i.value ->> 'o')::bigint as o,
            i.value ->> 's' = 'candidate'
              and not exists (select 1 from unnest($3::text[]) c
                               where coalesce(i.value -> 'row' -> c, 'null'::jsonb) = 'null'::jsonb)
              and not ($4 ? (%s))
              and not exists (select 1 from %I.%I p where %s %s) as missing
            from jsonb_array_elements($1) i(value)
        )
        select coalesce(jsonb_agg(case
            when not missing then value
            when $5 then jsonb_set(value, '{row}', (value -> 'row') ||
              coalesce((select jsonb_object_agg(c, null) from unnest($6::text[]) c), '{}'::jsonb))
            else jsonb_set(value, '{s}', '"parent_missing"') end order by o), '[]'::jsonb),
          count(*) filter (where missing)
          from judged
      $sql$, v_child_key, v_fk.parent_schema, v_fk.parent_table, v_live_match,
        case when v_parent_tenant then 'and p.tenant_id = $2' else '' end)
        into v_items, v_count
        using v_items, p_tenant_id, v_child_cols, v_parent_available,
          v_nullable, v_null_cols;
      if v_count > 0 then
        if v_nullable then
          v_dropped := v_dropped || jsonb_build_array(jsonb_build_object(
            'column', array_to_string(v_null_cols, ', '), 'parent_table', v_fk.parent_table,
            'parent_label', public.workshop_restore_table_label(v_fk.parent_table), 'rows', v_count));
        else
          v_missing_parents := jsonb_set(v_missing_parents, array[v_fk.parent_table],
            to_jsonb(coalesce((v_missing_parents ->> v_fk.parent_table)::bigint, 0) + v_count));
        end if;
        if v_fk.confrelid = v_rel then
          v_self_changed := true;
        end if;
      end if;
    end loop;
    exit when not v_self_changed;
  end loop;

  -- Soft links: history may point anywhere in this tenant, never elsewhere.
  for v_link in select s.column_name, s.parent_table from public.workshop_restore_soft_links_internal() s
                 where s.table_name = p_table and s.column_name = any(v_columns) loop
    execute format($sql$
      select count(*) from jsonb_array_elements($1) i(value)
       where i.value ->> 's' = 'candidate'
         and coalesce(i.value -> 'row' ->> %1$L, '') <> ''
         and exists (select 1 from public.%2$I p
                      where p.id = (i.value -> 'row' ->> %1$L)::uuid
                        and p.tenant_id is distinct from $2)
    $sql$, v_link.column_name, v_link.parent_table) into v_count using v_items, p_tenant_id;
    if v_count > 0 then
      perform public.workshop_restore_reject_internal('other_tenant_link', p_table,
        format('«%s» del respaldo apunta a %s de otro taller. No se tocó nada.', v_label,
          public.workshop_restore_table_label(v_link.parent_table)));
    end if;
  end loop;

  -- Tasks keep the relations their suppressed guards verified.
  if p_table in ('smart_tasks', 'smart_task_job_items', 'smart_task_job_item_notes') then
    v_task := public.workshop_restore_task_graph_internal(p_table, p_tenant_id, v_items);
    v_items := v_task -> 'items';
    for v_part in select m.key, m.value from jsonb_each_text(v_task -> 'missing_parents') m loop
      v_missing_parents := jsonb_set(v_missing_parents, array[v_part.key],
        to_jsonb(coalesce((v_missing_parents ->> v_part.key)::bigint, 0) + v_part.value::bigint));
    end loop;
  end if;

  -- Photos and attachments whose file is gone come back without that URL.
  if p_table in ('bikes', 'mechanic_jobs') then
    select coalesce(jsonb_agg(i.value -> 'row' order by (i.value ->> 'o')::bigint), '[]'::jsonb)
      into v_candidates from jsonb_array_elements(v_items) i(value)
     where i.value ->> 's' = 'candidate';
    if jsonb_array_length(v_candidates) > 0 then
      v_attachments := public.backup_rows_without_missing_images(v_candidates, p_table,
        case p_table when 'bikes' then 'bike-images' else 'job-images' end, p_tenant_id);
      v_omitted := coalesce(v_attachments -> 'omitted', '[]'::jsonb);
      select coalesce(jsonb_agg(case when i.value ->> 's' = 'candidate'
          then jsonb_set(i.value, '{row}', coalesce((select a.value from jsonb_array_elements(v_attachments -> 'rows') a(value)
            where a.value ->> 'id' = i.value -> 'row' ->> 'id'), i.value -> 'row'))
          else i.value end order by (i.value ->> 'o')::bigint), '[]'::jsonb)
        into v_items from jsonb_array_elements(v_items) i(value);
    end if;
  end if;

  if exists (select 1 from jsonb_array_elements(v_items) i(value) where i.value ->> 's' = 'candidate') then
    -- Omitted columns take their real default only when it is reviewed safe.
    for v_keys in
      select distinct array(select k from jsonb_object_keys(i.value -> 'row') k order by k)
        from jsonb_array_elements(v_items) i(value) where i.value ->> 's' = 'candidate'
    loop
      select string_agg(a.attname, ', ') into v_text from pg_attribute a
       where a.attrelid = v_rel and a.attnum > 0 and not a.attisdropped and a.attgenerated = ''
         and not (a.attname::text = any(v_keys)) and a.attnotnull and not a.atthasdef;
      if v_text is not null then
        perform public.workshop_restore_reject_internal('missing_required_column', p_table,
          format('«%s» del respaldo no trae %s, que hoy es obligatorio. No se tocó nada.', v_label, v_text));
      end if;
      if exists (select 1 from pg_attrdef d join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
                  where d.adrelid = v_rel and a.attgenerated = '' and not (a.attname::text = any(v_keys))
                    and not public.backup_merge_expression_safe_internal(d.adbin, true)) then
        perform public.workshop_restore_reject_internal('unreviewed_default', p_table,
          format('«%s» necesita un valor por defecto que la recuperación no revisó. No se tocó nada.', v_label));
      end if;
    end loop;
    v_reason := public.workshop_restore_effects_review_internal(v_rel);
    if v_reason is not null then
      perform public.workshop_restore_reject_internal('unreviewed_effect', p_table,
        format('«%s» tiene un efecto que la recuperación no revisó (%s). No se tocó nada.', v_label, v_reason));
    end if;

    -- One statement per column set, effects suppressed for exactly it.
    for v_keys in
      select distinct array(select k from jsonb_object_keys(i.value -> 'row') k order by k)
        from jsonb_array_elements(v_items) i(value) where i.value ->> 's' = 'candidate'
    loop
      select jsonb_agg(i.value -> 'row' order by (i.value ->> 'o')::bigint) into v_group
        from jsonb_array_elements(v_items) i(value)
       where i.value ->> 's' = 'candidate'
         and array(select k from jsonb_object_keys(i.value -> 'row') k order by k) = v_keys;
      v_opened := public.workshop_restore_suppress_internal(p_invocation_id, v_rel);
      execute format($sql$
        with inserted as (
          insert into %1$s as t (%2$s)
          select %2$s from jsonb_populate_recordset(null::%1$s, $1)
          on conflict do nothing
          returning to_jsonb(t) as value)
        select coalesce(jsonb_agg(value), '[]'::jsonb) from inserted
      $sql$, v_rel_text, (select string_agg(format('%I', k), ', ') from unnest(v_keys) k))
        into v_batch using v_group;
      v_released := public.workshop_restore_release_internal(p_invocation_id);
      if v_released <> v_opened then
        raise exception 'Recovery packets changed during the write' using errcode = '22023';
      end if;
      v_returned := v_returned || v_batch;
    end loop;

    -- A candidate the database skipped conflicts with a row of today.
    execute format($sql$
      select coalesce(jsonb_agg(case when i.value ->> 's' = 'candidate'
          and not exists (select 1 from jsonb_array_elements($2) r(value) where %s = %s)
          then jsonb_set(i.value, '{s}', '"conflict"') else i.value end
        order by (i.value ->> 'o')::bigint), '[]'::jsonb)
        from jsonb_array_elements($1) i(value)
    $sql$, format(v_pk_key, 'r.value'), format(v_pk_key, 'i.value->''row'''))
      into v_items using v_items, v_returned;

    -- The stored row must be the backed row, field by field.
    execute format($sql$
      select count(*) from jsonb_array_elements($1) i(value)
        join jsonb_array_elements($2) r(value) on %s = %s
       where i.value ->> 's' = 'candidate'
         and exists (select 1 from jsonb_object_keys(i.value -> 'row') k
                      where not (k = any($3))
                        and i.value -> 'row' -> k is distinct from r.value -> k)
    $sql$, format(v_pk_key, 'r.value'), format(v_pk_key, 'i.value->''row'''))
      into v_count using v_items, v_returned, v_derived;
    if v_count > 0 then
      perform public.workshop_restore_reject_internal('recovery_mismatch', p_table,
        format('«%s» se guardaría distinto a como está en el respaldo. No se tocó nada.', v_label));
    end if;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('reason', s.status, 'rows', s.n,
      'root_label', case p_root_table when 'mechanic_jobs' then 'trabajo'
        when 'bikes' then 'bici' when 'smart_tasks' then 'tarea' end,
      'parents', case when s.status = 'parent_missing' then (
        select jsonb_agg(jsonb_build_object('table', m.key,
          'label', public.workshop_restore_table_label(m.key), 'rows', m.value::bigint))
          from jsonb_each_text(v_missing_parents) m) end,
      'examples', s.examples) order by s.status), '[]'::jsonb)
    into v_not_restored
    from (select i.value ->> 's' as status, count(*) as n,
            (array_agg(public.workshop_restore_record_label(p_table, i.value -> 'row')
               order by (i.value ->> 'o')::bigint)
               filter (where public.workshop_restore_record_label(p_table, i.value -> 'row') is not null))[1:5]
              as examples
            from jsonb_array_elements(v_items) i(value)
           where i.value ->> 's' in ('root_live', 'root_not_restored', 'parent_missing', 'conflict')
           group by i.value ->> 's') s;

  return jsonb_build_object('restored_rows', v_returned, 'report', jsonb_build_object(
    'table', p_table, 'label', v_label,
    'restored', jsonb_array_length(v_returned),
    'existing', (select count(*) from jsonb_array_elements(v_items) i(value) where i.value ->> 's' = 'existing'),
    'examples', (select to_jsonb((array_agg(public.workshop_restore_record_label(p_table, r.value))
                   filter (where public.workshop_restore_record_label(p_table, r.value) is not null))[1:5])
                   from jsonb_array_elements(v_returned) r(value)),
    'not_restored', v_not_restored, 'links_dropped', v_dropped, 'omitted_attachments', v_omitted));
end;
$function$;
commit;
