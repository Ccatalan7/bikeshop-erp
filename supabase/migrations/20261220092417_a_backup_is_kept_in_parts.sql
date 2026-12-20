-- R-146. Un respaldo se guarda por partes: una fila por tabla.
--
-- `create_backup` armaba el taller entero en un solo jsonb. Con el tamaño de diciembre de 2026
-- (67 MB en JSON) pedía 953 MB y la máquina tiene 904: el botón «Crear respaldo» reiniciaba la
-- base. Además la lista de respaldos traía el contenido de todos para dibujarse.
--
-- * Cada tabla va en su fila de `database_backup_parts`. Se arman, se guardan y se sueltan de a
--   una, dentro de una sola sentencia: todas salen de la misma foto de la base.
-- * La consulta previa y la recuperación leen de a una tabla.
-- * `backup_data` queda con una marca. Una versión anterior del motor no la conoce y se niega,
--   en vez de contestar que no faltaba nada.
-- * Un respaldo de antes se lee como siempre, desde `backup_data`.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261220092417_a_backup_is_kept_in_parts.sql

begin;

set local lock_timeout = '5s';

-- Se parte de los cuerpos revisados, o de los que dejó esta misma migración.
do $guard$
declare
  v_other text;
begin
  select string_agg(p.proname, ', ') into v_other
    from pg_proc p
    join (values
      ('create_backup_internal', '349a0499c5d3f8df81665a3edeec603f'),
      ('restore_backup_merge', '44729ec7df7cf9e9c61dd04291f0635c'),
      ('restore_backup_merge_preflight', '021523db73704f7a91b977a0c05bacaa'),
      ('workshop_restore_run_internal', '465609700ba49fc2aba104abe784a80f')) as known(name, digest)
      on known.name = p.proname
   where p.pronamespace = 'public'::regnamespace
     and md5(p.prosrc) <> known.digest
     and p.prosrc !~ 'database_backup_parts|database_backup_rows_internal|p_backup_id, p_tenant_id\)';
  if v_other is not null then
    raise exception 'Cambió el cuerpo de %: revisar antes de reemplazarlo', v_other;
  end if;
end;
$guard$;

do $key$
begin
  if not exists (select from pg_constraint where conname = 'database_backups_id_tenant_key') then
    alter table public.database_backups add constraint database_backups_id_tenant_key unique (id, tenant_id);
  end if;
end;
$key$;

create table if not exists public.database_backup_parts (
  backup_id uuid not null,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  table_name text not null,
  content jsonb not null check (jsonb_typeof(content) = 'array'),
  primary key (backup_id, table_name),
  -- Una parte es siempre del taller de su respaldo, y se borra con él.
  foreign key (backup_id, tenant_id) references public.database_backups(id, tenant_id) on delete cascade
);
comment on table public.database_backup_parts is
  'El contenido de un respaldo, una fila por tabla (R-146). Se lee de a una.';
create index if not exists database_backup_parts_tenant_idx on public.database_backup_parts (tenant_id);

alter table public.database_backup_parts enable row level security;
revoke all on public.database_backup_parts from public, anon, authenticated;
grant select on public.database_backup_parts to authenticated, service_role;
drop policy if exists backup_parts_select on public.database_backup_parts;
create policy backup_parts_select on public.database_backup_parts
  for select to authenticated using (public.can_manage_tenant_backups(tenant_id));

-- Las filas de una tabla del taller. STABLE: usa la foto de la sentencia que la llama.
create or replace function public.workshop_backup_rows_internal(p_tenant_id uuid, p_table text)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
as $rows$
declare
  v_predicate text;
  v_rows jsonb;
begin
  if p_tenant_id is null then
    raise exception 'Backup tenant is required' using errcode = '22023';
  end if;
  select s.predicate into strict v_predicate
    from public.workshop_backup_scope_internal() s where s.table_name = p_table;
  execute format('select jsonb_agg(%s) from public.%I row where %s',
      -- Las claves del portal de un proveedor no entran a ningún respaldo.
      case when p_table = 'suppliers' then 'to_jsonb(row) - array[''portal_username'', ''portal_password'']'
           else 'to_jsonb(row)' end,
      p_table, replace(v_predicate, 'p_tenant_id', '$1'))
    into v_rows using p_tenant_id;
  return coalesce(v_rows, '[]'::jsonb);
end;
$rows$;

create or replace function public.create_backup_internal(p_tenant_id uuid, p_backup_name text, p_backup_type text default 'manual', p_notes text default null)
returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public, extensions, pg_temp
as $function$
declare
  v_backup_id uuid;
  v_summary jsonb;
  v_size bigint;
begin
  -- Public create_backup rechecks admin authority; the scheduler uses this
  -- private function directly. No new public capture bypass is introduced.
  insert into public.database_backups(
    tenant_id, backup_name, backup_type, status, backup_data, notes, created_by
  ) values (
    p_tenant_id, p_backup_name, p_backup_type, 'completed',
    jsonb_build_object('por_partes', 'database_backup_parts'), p_notes, auth.uid()
  ) returning id into v_backup_id;

  with saved as (
    insert into public.database_backup_parts as part (backup_id, tenant_id, table_name, content)
    select v_backup_id, p_tenant_id, s.table_name, public.workshop_backup_rows_internal(p_tenant_id, s.table_name)
      from public.workshop_backup_scope_internal() s
    returning part.table_name, jsonb_array_length(part.content) as filas, octet_length(part.content::text) as bytes
  )
  select jsonb_object_agg(saved.table_name, saved.filas), sum(saved.bytes) into v_summary, v_size from saved;

  v_summary := v_summary || jsonb_build_object(
    'captured_at', statement_timestamp(),
    'capture_contract', 'workshop_graph_v1',
    'chat_attachments', (
      select count(*) from public.database_backup_parts part
        cross join lateral jsonb_array_elements(part.content) m
       where part.backup_id = v_backup_id and part.table_name = 'messages'
         and (m ->> 'type' in ('image', 'file') or (m -> 'metadata') ?| array[
           'url','media_url','documentUrl','document_url'])));
  update public.database_backups b set summary = v_summary, backup_size_bytes = v_size where b.id = v_backup_id;
  return jsonb_build_object('success', true, 'backup_id', v_backup_id,
    'summary', v_summary, 'size_mb', round((v_size / 1024.0 / 1024.0)::numeric, 2));
exception when others then
  -- The exception block rolls back the backup and all of its parts together.
  insert into public.database_backups(
    tenant_id, backup_name, backup_type, status, backup_data, error_message, created_by
  ) values (
    p_tenant_id, p_backup_name, p_backup_type, 'failed', '{}'::jsonb, SQLERRM, auth.uid()
  );
  return jsonb_build_object('success', false,
    'error', 'No se pudo completar el respaldo. No se guardó una copia parcial.');
end;
$function$;

-- Qué tablas trae un respaldo, y las filas de una: por partes o como se guardaba antes.
create or replace function public.database_backup_tables_internal(p_backup_id uuid)
returns setof text
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $tables$
  select part.table_name from public.database_backup_parts part where part.backup_id = p_backup_id
  union all
  select k.name
    from public.database_backups b
    cross join lateral jsonb_object_keys(case when jsonb_typeof(b.backup_data) = 'object' then b.backup_data else '{}'::jsonb end) k(name)
   where b.id = p_backup_id
     and not exists (select from public.database_backup_parts part where part.backup_id = b.id)
$tables$;

create or replace function public.database_backup_rows_internal(p_backup_id uuid, p_table text)
returns jsonb
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $rows$
  select case when exists (select from public.database_backup_parts part where part.backup_id = b.id)
              then (select part.content from public.database_backup_parts part
                     where part.backup_id = b.id and part.table_name = p_table)
              else b.backup_data -> p_table end
    from public.database_backups b where b.id = p_backup_id
$rows$;

-- El motor recibe el respaldo y no su contenido.
do $engine$
declare
  v_def text;
  v_change record;
  v_fn text;
begin
  if to_regprocedure('public.workshop_restore_run_internal(jsonb,uuid)') is not null then
    v_def := pg_get_functiondef('public.workshop_restore_run_internal(jsonb,uuid)'::regprocedure);
    for v_change in select * from (values
      ('(p_data jsonb, p_tenant_id uuid)', '(p_backup_id uuid, p_tenant_id uuid)'),
      ('jsonb_typeof(p_data) is distinct from ''object''',
       '(select jsonb_typeof(b.backup_data) from public.database_backups b where b.id = p_backup_id) is distinct from ''object'''),
      ('from jsonb_object_keys(p_data) k', 'from public.database_backup_tables_internal(p_backup_id) k'),
      ('v_rows := p_data -> v_table.table_name;',
       'v_rows := public.database_backup_rows_internal(p_backup_id, v_table.table_name);')) as change(was, becomes)
    loop
      if position(v_change.was in v_def) = 0 then
        raise exception 'El motor de recuperación no tiene el texto esperado: %', v_change.was;
      end if;
      v_def := replace(v_def, v_change.was, v_change.becomes);
    end loop;
    if v_def ~ '\mp_data\M' then raise exception 'El motor todavía recibe el contenido'; end if;
    execute v_def;
    drop function public.workshop_restore_run_internal(jsonb, uuid);
  end if;

  -- Todos los cambios de una función juntos: a medias, su cuerpo no compila.
  foreach v_fn in array array['public.restore_backup_merge(uuid,uuid)', 'public.restore_backup_merge_preflight(uuid,uuid)'] loop
    v_def := pg_get_functiondef(v_fn::regprocedure);
    continue when position('workshop_restore_run_internal(p_backup_id, p_tenant_id)' in v_def) > 0;
    for v_change in select * from (values
      ('  v_data jsonb;', '  v_found uuid;'),
      ('select b.backup_data into v_data from', 'select b.id into v_found from'),
      ('if v_data is null then', 'if v_found is null then'),
      ('workshop_restore_run_internal(v_data, p_tenant_id)', 'workshop_restore_run_internal(p_backup_id, p_tenant_id)')) as change(was, becomes)
    loop
      if position(v_change.was in v_def) = 0 then
        raise exception '% no tiene el texto esperado: %', v_fn, v_change.was;
      end if;
      v_def := replace(v_def, v_change.was, v_change.becomes);
    end loop;
    execute v_def;
  end loop;

  -- El contenido de un respaldo no se respalda a sí mismo.
  v_def := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  if position('''database_backup_parts''' in v_def) = 0 then
    if position('''database_backups'', ''reset_configurations''' in v_def) = 0 then
      raise exception 'workshop_backup_policy_internal() no tiene el texto esperado';
    end if;
    execute replace(v_def, '''database_backups'', ''reset_configurations''',
      '''database_backups'', ''database_backup_parts'', ''reset_configurations''');
  end if;
end;
$engine$;

-- Armaba el taller entero en memoria. Nadie más la llama.
drop function if exists public.capture_workshop_backup_internal(uuid);

revoke all on function
  public.workshop_backup_rows_internal(uuid, text),
  public.create_backup_internal(uuid, text, text, text),
  public.database_backup_tables_internal(uuid),
  public.database_backup_rows_internal(uuid, text),
  public.workshop_restore_run_internal(uuid, uuid)
  from public, anon, authenticated, service_role;

do $check$
declare
  v_issues text;
begin
  select string_agg(i.table_name || ' (' || i.issue || ')', ', ') into v_issues from public.workshop_backup_policy_issues_internal() i;
  if v_issues is not null then
    raise exception 'Tabla sin decisión de respaldo: %', v_issues;
  end if;
end;
$check$;

commit;
