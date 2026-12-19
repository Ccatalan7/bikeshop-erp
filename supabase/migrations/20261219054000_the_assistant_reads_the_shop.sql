-- R-137 · El asistente mira la base por su cuenta (2026-12-19).
--
-- «¿Cuál es el consumible de taller que más hemos comprado?», «¿cuántos diagnósticos faltan?» y
-- «¿cuántos presupuestos faltan?» no tuvieron respuesta. La base sabe las tres: el consumible está
-- marcado en cada línea de compra, y lo que le falta a cada trabajo lo calcula la función de la que
-- sale la tabla. Pero el asistente sólo podía hacer las preguntas que alguien armó antes como
-- herramienta. El dueño: «este debería poder pensar por sí mismo, revisar la base y con eso sacar
-- conclusiones… No que le estemos configurando cosas manualmente».
--
-- Aquí van dos lecturas generales: mirar qué hay guardado (tablas y cálculos del ERP) y consultarlo
-- con un `select` que escribe el modelo. Nada se lista a mano: sale del catálogo.
--
-- Cómo queda cerrado:
--   1. La consulta corre como la persona que pregunta, con su sesión. PostgreSQL le aplica las mismas
--      reglas por fila que en la app: no hay copia de permisos que se pueda desfasar.
--   2. Antes de correrla, la transacción pasa a sólo lectura, y PostgreSQL no deja volver atrás.
--   3. Cada tabla se ofrece sin sus columnas de claves, y los ajustes sin las filas que guardan una.
--      Los chats y el correo no se ofrecen: es texto escrito por otros y tiene su propia herramienta.
--   4. Sólo entra firmada por el servidor del asistente, que antes la leyó con el analizador de
--      PostgreSQL (`data_query.ts`), y sólo para quien tiene las cuatro lecturas.
--   5. Antes de correrla se mira su plan, que dice qué va a leer de verdad: sólo tablas que se
--      ofrecen, y no más trabajo del que cabe. Tope de 8 segundos, 200 filas y 24 KB.
--
-- Interruptor: `company_settings.assistant_data_reads` = 'on'. Sin fila está apagado.
-- Prueba: supabase/tests/the_assistant_reads_the_shop.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219054000_the_assistant_reads_the_shop.sql

begin;

set local lock_timeout = '5s';

-- 1. Qué se ofrece ---------------------------------------------------------------------------
-- Cómo se llama lo que guarda una clave: una columna, un ajuste o lo que lee una función.
create or replace function assistant_runtime.data_secret_pattern_internal_v1() returns text
language sql immutable parallel safe
set search_path to 'pg_catalog'
as $$
  select '(password|passwd|secret|token|credential|cookie|signature|attestation|authorization_code|api_?key|private_?key|access_?key|encryption|account_number|_hash$|(^|_)(lease|pin|otp|nonce)(_|$))'
$$;

-- Lo que no se ofrece aunque la persona pueda leerlo: conexiones y respaldos, lo del propio
-- asistente, y lo que escribió alguien de afuera.
create or replace function assistant_runtime.data_hidden_pattern_internal_v1() returns text
language sql immutable parallel safe
set search_path to 'pg_catalog'
as $$
  select '(token|oauth|secret|credential|password|backup|attestation|_outbox|_internal)|^(assistant_|ai_|agent_|chat_|messages?$|message_|messaging_|mail_|conversation|whatsapp_|meta_|rls_)|(^|_)my_'
$$;

-- Una tabla como la ve el asistente: sus columnas y qué filas.
-- Nada si no se ofrece: tiene que tener reglas por fila, o ser una vista que usa las de sus tablas.
create or replace function assistant_runtime.data_table_internal_v1(p_name text)
returns table (relation oid, columns text[], only_rows text)
language sql stable
set search_path to 'pg_catalog'
as $$
  select c.oid, array_agg(a.attname::text order by a.attnum),
         nullif(concat_ws(' and ',
           -- Lo publicado en la tienda lo puede leer cualquiera, también de otro taller: aquí, lo de
           -- éste y lo que es de todos.
           case when c.relname = 'tenants' then 'id = (select public.user_tenant_id())'
                when bool_or(a.attname = 'tenant_id')
                  then '(tenant_id is null or tenant_id = (select public.user_tenant_id()))' end,
           case when bool_or(a.attname = 'key') and bool_or(a.attname = 'value')
             then format('key !~* %L', assistant_runtime.data_secret_pattern_internal_v1()) end), '')
    from pg_class c
    join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
    join pg_type t on t.oid = a.atttypid
   where c.relnamespace = 'public'::regnamespace and c.relname = p_name
     and c.relname !~ assistant_runtime.data_hidden_pattern_internal_v1()
     and case c.relkind
           when 'v' then coalesce(c.reloptions, '{}') && array['security_invoker=true', 'security_invoker=on']
           else c.relkind in ('r', 'p') and c.relrowsecurity end
     -- Una vista que usa una función que la persona no puede llamar, tampoco la puede leer.
     and not exists (
       select 1 from pg_rewrite r
         join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = r.oid
          and d.refclassid = 'pg_proc'::regclass
        where r.ev_class = c.oid and not has_function_privilege('authenticated', d.refobjid, 'execute'))
     and has_column_privilege('authenticated', c.oid, a.attnum, 'select')
     and a.attname !~* assistant_runtime.data_secret_pattern_internal_v1()
     and t.typname not in ('bytea', 'tsvector', 'vector', 'halfvec')
   group by c.oid, c.relname
$$;

-- Los cálculos que ya hace el ERP y que la persona puede pedir: de ahí salen la tabla de trabajos,
-- los reportes y las listas. Sólo lectura, sólo con sesión y la última versión de cada uno.
create or replace function assistant_runtime.data_calculations_internal_v1()
returns table (name text, arguments text, returns text, what text, body text)
language sql stable
set search_path to 'pg_catalog'
as $$
  select distinct on (regexp_replace(p.proname, '_v[0-9]+$', ''))
         p.proname::text, pg_get_function_arguments(p.oid), pg_get_function_result(p.oid),
         obj_description(p.oid, 'pg_proc'), p.prosrc
    from pg_proc p
    join pg_type t on t.oid = p.prorettype
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.provolatile in ('s', 'i')
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')
     and t.typname not in ('void', 'bool', 'trigger')
     -- Una fila entera de una tabla traería también sus columnas de claves.
     and not exists (select 1 from pg_class c where c.oid = t.typrelid and c.relkind <> 'c')
     and p.proname !~ assistant_runtime.data_hidden_pattern_internal_v1()
     and p.prosrc !~* '(credential|password|secret|access_token|api_?key)'
     -- El texto de un chat no se ofrece por aquí tampoco.
     and not (p.prosrc ~ '\mpublic\.messages\M' and p.prosrc ~ '\.content\M')
     -- Con el mismo nombre PostgreSQL elige por los tipos: ninguna de las que se llaman así escribe.
     and not exists (
       select 1 from pg_proc same
        where same.pronamespace = p.pronamespace and same.proname = p.proname and same.provolatile = 'v'
          and has_function_privilege('authenticated', same.oid, 'execute'))
   order by regexp_replace(p.proname, '_v[0-9]+$', ''),
            coalesce(substring(p.proname from '_v([0-9]+)$')::integer, 0) desc, p.oid
$$;

revoke all on function assistant_runtime.data_secret_pattern_internal_v1() from public, anon, authenticated;
revoke all on function assistant_runtime.data_hidden_pattern_internal_v1() from public, anon, authenticated;
revoke all on function assistant_runtime.data_table_internal_v1(text) from public, anon, authenticated;
revoke all on function assistant_runtime.data_calculations_internal_v1() from public, anon, authenticated;

-- 2. Quién puede -----------------------------------------------------------------------------
-- Una capacidad más, para quien ya tiene las cuatro lecturas: la regla de varias tablas de ventas,
-- compras y gastos es por taller y no por persona. El gateway sólo ofrece estas herramientas a quien
-- la trae, así que el interruptor es uno.
do $capability$
declare
  v_definition text := pg_get_functiondef('public.assistant_current_authority_internal_v1()'::regprocedure);
  v_next constant text := '  authority_fingerprint := encode(extensions.digest(';
begin
  if position('ai.read.data' in v_definition) = 0 then
    if (length(v_definition) - length(replace(v_definition, v_next, ''))) <> length(v_next) then
      raise exception 'The assistant authority changed, review before patching';
    end if;
    execute replace(v_definition, v_next, $patch$  if capabilities ?& array[
       'ai.read.operational', 'ai.read.sales', 'ai.read.purchases', 'ai.read.accounting']
     and exists (
       select 1 from public.company_settings setting
        where setting.tenant_id = v_tenant_id
          and setting.key = 'assistant_data_reads' and setting.value = 'on') then
    capabilities := capabilities || '["ai.read.data"]'::jsonb;
  end if;
$patch$ || v_next);
  end if;
end;
$capability$;

create or replace function assistant_runtime.require_data_reads_internal_v1()
returns table (tenant_id uuid, actor_user_id uuid)
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
#variable_conflict use_column
declare
  v_authority record;
begin
  select * into strict v_authority from public.assistant_current_authority_internal_v1();
  if not v_authority.capabilities ? 'ai.read.data' then
    raise exception 'AI tool is not available' using errcode = '42501';
  end if;
  return query select v_authority.tenant_id, v_authority.actor_user_id;
end;
$$;
revoke all on function assistant_runtime.require_data_reads_internal_v1() from public, anon, authenticated;

-- 3. Mirar qué hay ---------------------------------------------------------------------------
-- Busca palabras en los nombres, las explicaciones, los valores permitidos y el cuerpo de los
-- cálculos. De lo que calza cuenta cada columna con su tipo, sus valores posibles y a qué apunta.
create or replace function public.assistant_explore_data_v1(p_words text[], p_names text[])
returns jsonb
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '5000ms'
as $$
declare
  v_authority record;
  v_words text[];
  v_names text[];
  v_result jsonb;
begin
  select * into strict v_authority from assistant_runtime.require_data_reads_internal_v1();
  select array_agg(distinct w.word) into v_words
    from (select case when length(word) > 4 then regexp_replace(word, '(es|s)$', '') else word end as word
            from (select lower(public.unaccent(btrim(asked))) as word from unnest(coalesce(p_words, '{}')) asked) plain) w
   where length(w.word) between 2 and 40;
  select array_agg(distinct lower(btrim(name))) into v_names
    from unnest(coalesce(p_names, '{}')) name where length(btrim(name)) between 1 and 63;
  if coalesce(cardinality(v_words), 0) > 12 or coalesce(cardinality(v_names), 0) > 8
     or (v_words is null and v_names is null) then
    raise exception 'Write up to twelve words or up to eight names' using errcode = '22023';
  end if;

  with offered as materialized (
    select c.relname::text as name, shown.relation, shown.columns, c.reltuples > 0 as has_rows,
           obj_description(c.oid, 'pg_class') as what
      from pg_class c
     cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) shown
     where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v')
  ), accepted as materialized (
    -- Los valores de `check (estado in ('a', 'b'))`, cuando la regla es de una sola columna.
    select c.conrelid as relation, c.conkey[1] as attnum, array_agg(distinct v.value[1]) as list
      from pg_constraint c
     cross join lateral regexp_matches(pg_get_constraintdef(c.oid), '''([^'']{1,60})''::text', 'g') v(value)
     where c.contype = 'c' and cardinality(c.conkey) = 1 and c.connamespace = 'public'::regnamespace
       and pg_get_constraintdef(c.oid) ~ '= ANY \(+ARRAY\[|= ''[^'']+''::text'
     group by 1, 2
  ), points as materialized (
    select distinct on (c.conrelid, key.attnum) c.conrelid as relation, key.attnum,
           target.relname || '.' || target_column.attname as refers
      from pg_constraint c
     cross join lateral unnest(c.conkey, c.confkey) key(attnum, target_attnum)
      join pg_attribute own on own.attrelid = c.conrelid and own.attnum = key.attnum and own.attname <> 'tenant_id'
      join pg_class target on target.oid = c.confrelid and target.relnamespace = 'public'::regnamespace
      join pg_attribute target_column on target_column.attrelid = c.confrelid and target_column.attnum = key.target_attnum
     where c.contype = 'f'
     order by c.conrelid, key.attnum, cardinality(c.conkey)
  ), described as materialized (
    select offered.name, offered.has_rows, offered.what,
           string_agg(
             a.attname || ' ' || format_type(a.atttypid, null)
               || coalesce(' → ' || points.refers, '')
               || coalesce(' (' || array_to_string((coalesce(accepted.list, labels.list))[1:24], ' | ') || ')', '')
               || coalesce(' -- ' || left(col_description(a.attrelid, a.attnum), 160), ''),
             E'\n' order by a.attnum) as columns
      from offered
      join pg_attribute a on a.attrelid = offered.relation and a.attname = any (offered.columns)
      left join accepted on accepted.relation = a.attrelid and accepted.attnum = a.attnum
      left join points on points.relation = a.attrelid and points.attnum = a.attnum
      left join lateral (
        select array_agg(e.enumlabel::text order by e.enumsortorder) as list
          from pg_enum e where e.enumtypid = a.atttypid) labels on true
     group by offered.name, offered.has_rows, offered.what
  ), table_text as materialized (
    select described.*, lower(public.unaccent(described.columns)) as column_text,
           lower(public.unaccent(coalesce(described.what, ''))) as what_text
      from described
  ), table_words as materialized (
    -- «purchase» está en cien tablas y «consumable» en pocas: la rara dice más de lo que se busca.
    select word, ln((count(*) + 1.0) / (1 + count(*) filter (
             where position(word in t.name || ' ' || t.column_text || ' ' || t.what_text) > 0))) as weight
      from unnest(v_words) word cross join table_text t
     group by word
  ), scored_tables as (
    select described.*,
           case when described.name = any (coalesce(v_names, '{}')) then 1000 else 0 end
           + coalesce((
             select sum(w.weight * (case when position(w.word in described.name) > 0 then 6 else 0 end
                      + case when position(w.word in described.column_text) > 0 then 3 else 0 end
                      + case when position(w.word in described.what_text) > 0 then 3 else 0 end))
               from table_words w), 0) as score
      from table_text described
  ), tables as (
    select scored_tables.*, row_number() over (order by score desc, has_rows desc, length(columns), name) as place
      from scored_tables where score > 0
  ), calculation_text as materialized (
    select offered_calculation.*, lower(public.unaccent(coalesce(offered_calculation.what, ''))) as what_text,
           lower(public.unaccent(offered_calculation.body)) as body_text
      from assistant_runtime.data_calculations_internal_v1() offered_calculation
  ), calculation_words as materialized (
    select word, ln((count(*) + 1.0) / (1 + count(*) filter (
             where position(word in c.name || ' ' || c.what_text || ' ' || c.body_text) > 0))) as weight
      from unnest(v_words) word cross join calculation_text c
     group by word
  ), scored_calculations as (
    select calculation.name, calculation.arguments, calculation.returns, calculation.what,
           case when calculation.name = any (coalesce(v_names, '{}')) then 1000 else 0 end
           + coalesce((
             select sum(w.weight * (case when position(w.word in calculation.name) > 0 then 6 else 0 end
                      + case when position(w.word in calculation.what_text) > 0 then 4 else 0 end
                      + case when position(w.word in calculation.body_text) > 0 then 1 else 0 end))
               from calculation_words w), 0) as score
      from calculation_text calculation
  ), calculations as (
    select scored_calculations.*, row_number() over (order by score desc, name) as place
      from scored_calculations where score > 0
  )
  select jsonb_build_object(
    'tables', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'name', name, 'what', left(what, 320), 'columns', columns)) order by place)
        from tables where score >= 1000 or (v_names is null and place <= 5)), '[]'::jsonb),
    'calculations', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'name', name, 'arguments', arguments, 'returns', left(returns, 900), 'what', left(what, 600)))
               order by place)
        from calculations where score >= 1000 or (v_names is null and place <= 6)), '[]'::jsonb),
    'otherTables', coalesce((
      select jsonb_agg(name order by place) from tables where v_names is null and place between 6 and 35), '[]'::jsonb),
    'otherCalculations', coalesce((
      select jsonb_agg(name order by place) from calculations where v_names is null and place between 7 and 30), '[]'::jsonb),
    'unknown', coalesce((
      select jsonb_agg(asked) from unnest(v_names) asked
       where not exists (select 1 from tables where name = asked)
         and not exists (select 1 from calculations where name = asked)), '[]'::jsonb))
    into v_result;

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id,
    'asOf', to_char(statement_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')) || v_result;
end;
$$;
revoke all on function public.assistant_explore_data_v1(text[], text[]) from public, anon;
grant execute on function public.assistant_explore_data_v1(text[], text[]) to authenticated;
comment on function public.assistant_explore_data_v1(text[], text[]) is
  'Para el asistente: qué tablas y qué cálculos del ERP hay sobre un tema, con sus columnas, sus valores permitidos y sus llaves (R-137).';

-- 4. Consultar -------------------------------------------------------------------------------
-- Qué preguntó cada quien, para revisar cómo averigua. Treinta días.
create table if not exists assistant_runtime.data_queries (
  id bigint generated always as identity primary key,
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  actor_user_id uuid not null,
  run_id uuid not null,
  query text not null,
  created_at timestamptz not null default now()
);
create index if not exists data_queries_created_at_idx on assistant_runtime.data_queries (created_at);
alter table assistant_runtime.data_queries enable row level security;
revoke all on assistant_runtime.data_queries from public, anon, authenticated;
comment on table assistant_runtime.data_queries is
  'Las consultas que escribió el asistente, para revisar cómo averigua las cosas. Se borran a los 30 días (R-137).';

-- La firma del servidor también vale para esta operación.
do $attestation$
declare
  v_definition text := pg_get_functiondef(
    'assistant_runtime.assistant_verify_attestation_internal_v1(text,text,text,text)'::regprocedure);
  v_last constant text := '''assistant_complete_run_v2''';
begin
  if position('''assistant_query_data_v2''' in v_definition) = 0 then
    if (length(v_definition) - length(replace(v_definition, v_last, ''))) <> length(v_last) then
      raise exception 'The attestation list changed, review before patching';
    end if;
    execute replace(v_definition, v_last, v_last || ', ''assistant_query_data_v2''');
  end if;
end;
$attestation$;

-- Abre una consulta: comprueba la firma y a la persona, y arma las tablas que nombra.
create or replace function assistant_runtime.assistant_open_data_query_v2(p_envelope text, p_body text, p_mac_hex text)
returns jsonb
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_authority record;
  v_body jsonb;
  v_query text;
  v_limit integer;
  v_tables text[];
  v_calculations text[];
  v_windows text;
  v_unknown text[];
begin
  perform assistant_runtime.assistant_verify_attestation_internal_v1(
    'assistant_query_data_v2', p_envelope, p_body, p_mac_hex);
  select * into strict v_authority from assistant_runtime.require_data_reads_internal_v1();

  v_body := p_body::jsonb;
  v_query := v_body ->> 'p_query';
  v_limit := (v_body ->> 'p_limit')::integer;
  select coalesce(array_agg(distinct name), '{}') into v_tables
    from jsonb_array_elements_text(v_body -> 'p_tables') name;
  select coalesce(array_agg(distinct name), '{}') into v_calculations
    from jsonb_array_elements_text(v_body -> 'p_calculations') name;
  -- La misma reja sobre el texto que pone el servidor después de leerlo con el analizador.
  if v_query is null or octet_length(v_query) not between 8 and 8000
     or v_limit is null or v_limit not between 1 and 200
     or cardinality(v_tables) > 24 or cardinality(v_calculations) > 8
     or v_query ~* '(\mset_config\M|\mcurrent_setting\M|\mpg_|\mdblink|\mlo_[a-z_]+\s*\(|_to_xml|U&|--|/\*|;)' then
    raise exception 'Invalid data query' using errcode = '22023';
  end if;

  select coalesce(array_agg(asked.name order by asked.name) filter (where shown.relation is null), '{}'),
         string_agg(format('%I as not materialized (select %s from public.%I%s)', asked.name,
             (select string_agg(format('%I', c), ', ' order by place) from unnest(shown.columns) with ordinality u(c, place)),
             asked.name, coalesce(' where ' || shown.only_rows, '')), ', ' order by asked.name)
           filter (where shown.relation is not null)
    into v_unknown, v_windows
    from unnest(v_tables) asked(name)
    left join lateral assistant_runtime.data_table_internal_v1(asked.name) shown on true;
  v_unknown := v_unknown || array(
    select asked from unnest(v_calculations) asked
     where not exists (select 1 from assistant_runtime.data_calculations_internal_v1() c where c.name = asked)
     order by asked);
  if cardinality(v_unknown) > 0 then
    return jsonb_build_object('status', 'unknown_name', 'names', v_unknown);
  end if;

  delete from assistant_runtime.data_queries where created_at < now() - interval '30 days';
  insert into assistant_runtime.data_queries (tenant_id, actor_user_id, run_id, query)
  values (v_authority.tenant_id, v_authority.actor_user_id, (v_body ->> 'p_run_id')::uuid, v_query);
  return jsonb_build_object('status', 'ready', 'query', v_query, 'limit', v_limit,
    'windows', coalesce('with ' || v_windows, ''),
    'hidden', assistant_runtime.data_hidden_pattern_internal_v1());
end;
$$;
revoke all on function assistant_runtime.assistant_open_data_query_v2(text, text, text) from public, anon;
grant execute on function assistant_runtime.assistant_open_data_query_v2(text, text, text) to authenticated;

-- Corre como quien pregunta: no es `security definer` a propósito.
create or replace function assistant_runtime.assistant_query_data_v2(p_envelope text, p_body text, p_mac_hex text)
returns json
language plpgsql volatile security invoker
set search_path to 'public'
set timezone to 'America/Santiago'
set statement_timeout to '8000ms'
set max_parallel_workers_per_gather to '0'
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_started timestamptz := clock_timestamp();
  v_open jsonb;
  v_query text;
  v_plan jsonb;
  v_rows json;
  v_kept integer;
  v_seen integer;
  v_message text;
  v_hint text;
  v_state text;
begin
  v_open := assistant_runtime.assistant_open_data_query_v2(p_envelope, p_body, p_mac_hex);
  if v_open ->> 'status' <> 'ready' then return v_open::json; end if;

  -- Desde aquí no se puede cambiar ningún dato guardado, y dentro de la transacción no hay vuelta.
  perform set_config('transaction_read_only', 'on', true);

  v_query := format(
    '%1$s
     select coalesce(json_agg(kept.line order by kept.place) filter (where kept.place <= %3$s and kept.bytes <= 24000), ''[]''::json),
            count(*) filter (where kept.place <= %3$s and kept.bytes <= 24000)::integer, count(*)::integer
       from (select line, place, sum(octet_length(line::text)) over (order by place) as bytes
               from (select row_to_json(answer) as line, row_number() over () as place
                       from (
%2$s
) as answer limit %4$s) numbered) kept',
    v_open ->> 'windows', v_open ->> 'query', v_open ->> 'limit', (v_open ->> 'limit')::integer + 1);

  begin
    execute 'explain (verbose, format json) ' || v_query into v_plan;
    -- El plan nombra lo que de verdad se va a leer, diga lo que diga el texto.
    if v_plan::text ~ '\mset_config\M' or exists (
      select 1 from jsonb_path_query(v_plan, '$.** ? (exists (@."Relation Name"))') reads
       where reads ->> 'Schema' <> 'public' or reads ->> 'Relation Name' ~ (v_open ->> 'hidden')) then
      raise exception 'Invalid data query' using errcode = '42501';
    end if;
    if (v_plan #>> '{0,Plan,Total Cost}')::numeric > 3000000 then
      return json_build_object('status', 'too_big');
    end if;
    execute v_query into v_rows, v_kept, v_seen;
  exception
    when query_canceled then
      return json_build_object('status', 'too_slow');
    when others then
      get stacked diagnostics v_message = message_text, v_hint = pg_exception_hint, v_state = returned_sqlstate;
      return json_build_object('status', 'sql_error', 'code', v_state, 'message', left(v_message, 400),
        'hint', nullif(left(v_hint, 300), ''));
  end;
  -- Una fila que no cabe no es «no hay nada».
  if v_kept = 0 and v_seen > 0 then return json_build_object('status', 'too_wide'); end if;
  -- Nada de lo que corrió pudo cambiar quién pregunta. Si cambió, no se entrega.
  if current_setting('request.jwt.claims', true) is distinct from v_claims then
    raise exception 'Invalid data query' using errcode = '42501';
  end if;
  return json_build_object('status', 'ok', 'rows', v_rows, 'rowCount', v_kept, 'more', v_seen > v_kept,
    'ms', round(extract(epoch from clock_timestamp() - v_started) * 1000));
end;
$$;
revoke all on function assistant_runtime.assistant_query_data_v2(text, text, text) from public, anon;
grant execute on function assistant_runtime.assistant_query_data_v2(text, text, text) to authenticated;
comment on function assistant_runtime.assistant_query_data_v2(text, text, text) is
  'Corre un select del asistente como la persona que pregunta, en sólo lectura. Sólo entra firmado por el gateway (R-137).';

-- 5. Los recibos -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('list_today', 'read', 'allowed', 20),
    ('list_stock_needs', 'read', 'allowed', 20),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_business_result', 'read', 'allowed', 6),
    ('cut_business', 'read', 'allowed', 62),
    ('check_available_funds', 'read', 'allowed', 1),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('explore_data', 'read', 'allowed', 20),
    ('query_data', 'read', 'allowed', 200),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

-- 6. Lo que calcula la tabla de trabajos, dicho para quien lo lea ------------------------------
comment on function public.mechanic_job_next_steps_v1(uuid[]) is
  'Qué le falta a cada trabajo, lo mismo que muestra la tabla: presupuesto, diagnóstico, aprobación, repuesto, cobro, entrega. Sin ids (null), todos los abiertos. jobs[].steps[0].code es el paso que sigue y los demás son alternativas: diagnose = falta el diagnóstico; send_quote o resend_quote = falta enviar o reenviar el presupuesto; approve = falta que el cliente apruebe; start, finish, collect, deliver. total es lo presupuestado; quote_total, lo último que se le envió al cliente. Con mode distinto de «on» la lista viene vacía y no significa cero.';

commit;
