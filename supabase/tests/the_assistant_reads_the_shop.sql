-- R-137 · El asistente mira la base por su cuenta, y no ve nada que la persona no pueda ver.
-- Las consultas van firmadas como las manda el gateway. Varias son las que el portero del gateway
-- nunca dejaría pasar: aquí se prueba que la base aguanta sola.
-- Migración: 20261219054000_the_assistant_reads_the_shop.sql.

begin;
select no_plan();

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Dos talleres; en el primero, quien lo lleva y un mecánico.
insert into public.tenants (id, shop_name) values
  ('99b82000-0000-4000-8000-000000000001', 'Lee A'),
  ('99b82000-0000-4000-8000-000000000002', 'Lee B');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data,
                        raw_user_meta_data, created_at, updated_at)
select id::uuid, 'authenticated', 'authenticated', email, '', now(), '{}',
       jsonb_build_object('account_type', 'public_store_customer', 'customer_tenant_id', tenant), now(), now()
  from (values
    ('99b82000-0000-4000-8000-000000000091', 'lee-a@example.invalid', '99b82000-0000-4000-8000-000000000001'),
    ('99b82000-0000-4000-8000-000000000092', 'lee-b@example.invalid', '99b82000-0000-4000-8000-000000000002'),
    ('99b82000-0000-4000-8000-000000000093', 'lee-mecanico@example.invalid', '99b82000-0000-4000-8000-000000000001')
  ) person(id, email, tenant);
delete from public.user_profiles where user_id::text like '99b82000-%';
insert into public.user_profiles (user_id, tenant_id, role) values
  ('99b82000-0000-4000-8000-000000000091', '99b82000-0000-4000-8000-000000000001', 'admin'),
  ('99b82000-0000-4000-8000-000000000092', '99b82000-0000-4000-8000-000000000002', 'admin'),
  ('99b82000-0000-4000-8000-000000000093', '99b82000-0000-4000-8000-000000000001', 'mechanic');
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, is_published, show_on_website) values
  ('99b82000-0000-4000-8000-000000000020', '99b82000-0000-4000-8000-000000000001', 'Cadena A', 'LEE-A', 100, 50, true, false, false),
  ('99b82000-0000-4000-8000-000000000021', '99b82000-0000-4000-8000-000000000001', 'Cadena reservada', 'LEE-R', 100, 50, true, false, false),
  ('99b82000-0000-4000-8000-000000000022', '99b82000-0000-4000-8000-000000000002', 'Cadena B', 'LEE-B', 100, 50, true, true, true);
insert into public.company_settings (tenant_id, key, value) values
  ('99b82000-0000-4000-8000-000000000001', 'lee_relay_token', 'señuelo'),
  ('99b82000-0000-4000-8000-000000000001', 'lee_horario', '10:30');

create temp table lee_key as
  select vault.create_secret(repeat('22', 32), 'assistant_data_reads_test', 'Transaction-local attestation key') as secret_id;
insert into assistant_runtime.attestation_keys (key_id, vault_secret_id, audience, not_before, expires_at)
select 'data-reads-test', secret_id, 'supabase:projectref:assistant-runtime',
       now() - interval '1 minute', now() + interval '1 hour'
  from lee_key;

create function pg_temp.be(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
$$;

-- Lo que firma el servidor del asistente.
create function pg_temp.signed(
  p_query text, p_tables text[], p_calculations text[], p_limit integer,
  out envelope text, out body text, out mac text)
language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_authority record;
  v_now bigint := floor(extract(epoch from statement_timestamp()))::bigint;
begin
  select * into strict v_authority from public.assistant_current_authority_internal_v1();
  body := assistant_runtime.assistant_canonical_json_internal_v1(jsonb_build_object(
    'p_tenant_id', v_authority.tenant_id, 'p_actor_user_id', v_authority.actor_user_id,
    'p_authority_fingerprint', v_authority.authority_fingerprint,
    'p_run_id', '99b82000-0000-4000-8000-0000000000a1', 'p_lease_token', '99b82000-0000-4000-8000-0000000000a2',
    'p_fence_token', 1, 'p_query', p_query, 'p_tables', to_jsonb(p_tables),
    'p_calculations', to_jsonb(p_calculations), 'p_limit', p_limit));
  envelope := concat_ws(E'\n',
    'VINABIKE-AI-ATTESTATION-V1', 'kid=data-reads-test', 'aud=supabase:projectref:assistant-runtime',
    'iss=ai-agent-gateway', 'op=assistant_query_data_v2', 'nonce=' || gen_random_uuid(),
    'iat=' || v_now, 'exp=' || (v_now + 60),
    'sub=' || v_authority.actor_user_id, 'tenant=' || v_authority.tenant_id,
    'authority=' || v_authority.authority_fingerprint,
    'run=99b82000-0000-4000-8000-0000000000a1', 'lease=99b82000-0000-4000-8000-0000000000a2', 'fence=1',
    'body-bytes=' || octet_length(body));
  mac := encode(extensions.hmac(
    convert_to(envelope, 'UTF8') || decode('00', 'hex') || convert_to(body, 'UTF8'),
    decode(repeat('22', 32), 'hex'), 'sha256'), 'hex');
end;
$$;

-- Pregunta con la sesión de la persona. La consulta deja la transacción en sólo lectura, así que cada
-- pregunta se deshace; la respuesta queda.
create function pg_temp.ask(
  p_query text, p_tables text[] default '{}', p_calculations text[] default '{}', p_limit integer default 50)
returns jsonb language plpgsql
as $$
declare
  v_signed record;
  v_answer jsonb;
begin
  select * into v_signed from pg_temp.signed(p_query, p_tables, p_calculations, p_limit);
  begin
    perform set_config('role', 'authenticated', true);
    v_answer := assistant_runtime.assistant_query_data_v2(v_signed.envelope, v_signed.body, v_signed.mac)::jsonb;
    raise exception using errcode = 'ZZ001', message = 'undo';
  exception when sqlstate 'ZZ001' then null;
  end;
  return v_answer;
end;
$$;

-- 1. Apagado hasta que alguien lo prende, y sólo para quien tiene las cuatro lecturas.
select pg_temp.be('99b82000-0000-4000-8000-000000000091');
select throws_ok($$select pg_temp.ask('select 1 as uno')$$, '42501', 'AI tool is not available', 'sin el interruptor no consulta');
select throws_ok($$select public.assistant_explore_data_v1(array['cadena'], null)$$, '42501', 'AI tool is not available', 'ni mira qué hay');
create temp table lee_before as select authority_fingerprint from public.assistant_current_authority_internal_v1();
insert into public.company_settings (tenant_id, key, value)
values ('99b82000-0000-4000-8000-000000000001', 'assistant_data_reads', 'on');
select is((select authority_fingerprint from public.assistant_current_authority_internal_v1()),
  (select authority_fingerprint from lee_before), 'prenderlo no cambia la huella de permisos: la conversación abierta sigue sirviendo');
select is(pg_temp.ask('select 1 as uno') -> 'rows', '[{"uno": 1}]'::jsonb, 'prendido, consulta');
select ok((select capabilities ? 'ai.read.data' from public.assistant_current_authority_internal_v1()), 'y el gateway se entera por la capacidad');
select pg_temp.be('99b82000-0000-4000-8000-000000000093');
select throws_ok($$select pg_temp.ask('select 1 as uno')$$, '42501', 'AI tool is not available', 'quien no ve ventas ni contabilidad no consulta libremente');
select pg_temp.be('99b82000-0000-4000-8000-000000000092');
select throws_ok($$select pg_temp.ask('select 1 as uno')$$, '42501', 'AI tool is not available', 'el interruptor es de cada taller');

-- 2. Las reglas por fila son las de la persona.
select pg_temp.be('99b82000-0000-4000-8000-000000000091');
select is(
  pg_temp.ask('select name from products order by name', '{products}') -> 'rows',
  '[{"name": "Cadena A"}, {"name": "Cadena reservada"}]'::jsonb,
  'lee lo de su taller, y lo publicado por otro no se mezcla');
create policy lee_reservada on public.products as restrictive for select to authenticated
  using (name <> 'Cadena reservada');
select is(
  pg_temp.ask('select name from products order by name', '{products}') -> 'rows',
  '[{"name": "Cadena A"}]'::jsonb,
  'una regla agregada después vale al tiro, sin rehacer nada');

-- 3. Las claves no se ven.
select is(pg_temp.ask('select portal_password from suppliers', '{suppliers}') ->> 'code', '42703', 'una columna de claves no existe para el asistente');
select is(
  pg_temp.ask('select key from company_settings where key like ''lee%'' order by key', '{company_settings}') -> 'rows',
  '[{"key": "lee_horario"}]'::jsonb,
  'ni el ajuste que guarda una');
select is(
  (select string_agg(c.relname || '.' || shown, ', ')
     from pg_class c
    cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
    cross join lateral unnest(offered.columns) shown
    where c.relnamespace = 'public'::regnamespace
      and shown ~* '(password|secret|token|credential|api_key|private_key|authorization_code)'),
  null, 'ninguna columna que se ofrece tiene nombre de clave');

-- 4. Lo que no se ofrece, no se ofrece aunque lo nombre.
select is(
  pg_temp.ask('select 1 as uno', '{messages,conversations,assistant_runs,user_fcm_tokens,no_existe,products}'),
  '{"status": "unknown_name", "names": ["assistant_runs", "conversations", "messages", "no_existe", "user_fcm_tokens"]}'::jsonb,
  'chats, lo del asistente, las conexiones y lo que no existe');
select is(
  pg_temp.ask('select 1 as uno', '{}', '{save_product_with_specs_v1,get_product_spec_editor_context_v1,user_tenant_id,pg_backup}'),
  '{"status": "unknown_name", "names": ["get_product_spec_editor_context_v1", "pg_backup", "save_product_with_specs_v1", "user_tenant_id"]}'::jsonb,
  'un comando que guarda, una versión vieja o algo que no es un cálculo del ERP');

create function public.lee_doble_test(p_n integer) returns integer language sql stable security definer as 'select 1';
create function public.lee_doble_test(p_n text) returns integer language sql volatile security definer as 'select 1';
create function public.lee_sola_test(p_n integer) returns integer language sql stable security definer as 'select 1';
revoke all on function public.lee_doble_test(integer), public.lee_doble_test(text), public.lee_sola_test(integer) from public, anon;
grant execute on function public.lee_doble_test(integer), public.lee_doble_test(text), public.lee_sola_test(integer) to authenticated;
select is(
  (select string_agg(name, ', ' order by name) from assistant_runtime.data_calculations_internal_v1()
    where name in ('lee_doble_test', 'lee_sola_test', 'job_quote_adjust_v1', 'inbox_latest_messages_v1')),
  'lee_sola_test', 'ni un nombre que comparte con una que escribe, ni el que entrega lo que escribió un cliente');

-- 5. Los cálculos del ERP responden lo mismo que en la app.
select is(
  pg_temp.ask('select f ->> ''mode'' as modo, f -> ''jobs'' as trabajos from mechanic_job_next_steps_v1(null) f', '{}', '{mechanic_job_next_steps_v1}') ->> 'status',
  'ok', 'lo que le falta a cada trabajo se puede preguntar');
select is(
  pg_temp.ask('select f ->> ''mode'' as modo from mechanic_job_next_steps_v1(null) f', '{}', '{mechanic_job_next_steps_v1}') -> 'rows' -> 0 ->> 'modo',
  public.mechanic_job_next_steps_v1(null) ->> 'mode', 'y es la misma respuesta');

-- 6. Si el portero del gateway fallara, la base no escribe ni cambia quién pregunta.
create function public.lee_escribe_test() returns integer language plpgsql volatile security definer as $$
begin
  insert into public.company_settings (tenant_id, key, value)
  values ('99b82000-0000-4000-8000-000000000001', 'lee_escrito', 'x');
  return 1;
end;
$$;
select is(pg_temp.ask('select lee_escribe_test() as n') ->> 'code', '25006', 'una función que escribe choca con la transacción de sólo lectura');
select is((select count(*)::integer from public.company_settings where key = 'lee_escrito'), 0, 'y no quedó nada escrito');
select throws_ok(
  $$select pg_temp.ask('select set_config(''request.jwt.claims'', ''{}'', true) as c')$$,
  '22023', 'Invalid data query', 'set_config no pasa en el texto');
create function public.lee_cambia_sql_test() returns text language sql volatile as
  $$ select set_config('request.jwt.claims', '{}', true) $$;
select is(pg_temp.ask('select lee_cambia_sql_test() as c') ->> 'message', 'Invalid data query', 'ni escondido dentro de otra función: se ve en el plan');
create function public.lee_cambia_test() returns text language plpgsql volatile as $$
begin
  return set_config('request.jwt.claims', '{"sub":"99b82000-0000-4000-8000-000000000092","role":"authenticated"}', true);
end;
$$;
select throws_ok(
  $$select pg_temp.ask('select lee_cambia_test() as c')$$,
  '42501', 'Invalid data query', 'y si llegara a cambiar quién pregunta, no se entrega nada');
select isnt(pg_temp.ask('select table_name from information_schema.tables') ->> 'status', 'ok', 'el catálogo de la base no se lee');
select is(pg_temp.ask('select content from messages') ->> 'message', 'Invalid data query', 'ni un chat que la consulta nombre sin declararlo: lo dice el plan');

-- 7. Los topes.
select is(pg_temp.ask('select count(*) as n from generate_series(1, 2000000000) g') ->> 'status', 'too_big', 'lo que pide demasiado trabajo no corre');
select is(
  pg_temp.ask('select g from generate_series(1, 5) g', '{}', '{}', 2) - 'ms',
  '{"status": "ok", "rows": [{"g": 1}, {"g": 2}], "rowCount": 2, "more": true}'::jsonb, 'dice cuando quedaron filas afuera');
select is(
  (pg_temp.ask('select repeat(''a'', 5000) as t from generate_series(1, 50) g') ->> 'rowCount')::integer, 4,
  'y no entrega más de 24 KB');
select is(pg_temp.ask('select repeat(''a'', 30000) as t') ->> 'status', 'too_wide', 'una fila que no cabe no se dice como «nada»');
select is(pg_temp.ask('select nombre from products', '{products}') ->> 'status', 'sql_error', 'un error de la consulta vuelve como dato');
select matches(pg_temp.ask('select nombre from products', '{products}') ->> 'message', 'nombre', 'con lo que hay que corregir');

-- 8. Sólo entra firmada, y sólo de quien la firmó.
create temp table lee_signed as select * from pg_temp.signed('select 1 as uno', '{}', '{}', 5);
grant select on lee_signed to authenticated;
set local role authenticated;
select throws_ok(
  $$select assistant_runtime.assistant_query_data_v2(envelope, body, repeat('0', 64)) from lee_signed$$,
  '42501', 'Runtime attestation signature is invalid', 'sin la firma no entra');
select throws_ok(
  $$select assistant_runtime.assistant_query_data_v2(envelope, replace(body, 'uno', 'dos'), mac) from lee_signed$$,
  '42501', 'Runtime attestation signature is invalid', 'ni con otro texto que el firmado');
reset role;
select pg_temp.be('99b82000-0000-4000-8000-000000000092');
set local role authenticated;
select throws_ok(
  $$select assistant_runtime.assistant_query_data_v2(envelope, body, mac) from lee_signed$$,
  '42501', 'Runtime attestation caller mismatch', 'ni usada por otra persona');
reset role;
select ok(
  not has_function_privilege('anon', 'assistant_runtime.assistant_query_data_v2(text,text,text)', 'execute')
  and not has_function_privilege('anon', 'public.assistant_explore_data_v1(text[],text[])', 'execute')
  and not (select prosecdef from pg_proc where oid = 'assistant_runtime.assistant_query_data_v2(text,text,text)'::regprocedure),
  'la consulta corre como la persona, y sin sesión no hay consulta');

-- 9. Mirar qué hay encuentra por el tema y no por el nombre exacto.
select pg_temp.be('99b82000-0000-4000-8000-000000000091');
create temp table lee_found as
  select public.assistant_explore_data_v1(array['consumibles', 'consumable', 'compras', 'purchase'], null) as consumibles,
         public.assistant_explore_data_v1(array['diagnóstico', 'presupuesto', 'trabajo'], null) as pendientes,
         public.assistant_explore_data_v1(null, array['suppliers', 'messages', 'purchase_invoice_lines']) as nombradas;
select diag('encuentra: ' || (select string_agg(v #>> '{}', ', ') from lee_found, jsonb_path_query(consumibles, '$.tables[*].name') v)
  || ' · cálculos: ' || (select string_agg(v #>> '{}', ', ') from lee_found, jsonb_path_query(consumibles, '$.calculations[*].name') v)
  || ' · bytes: ' || (select octet_length(consumibles::text) || ' y ' || octet_length(pendientes::text) from lee_found));
select ok((select jsonb_path_exists(consumibles, '$.tables[*] ? (@.name == "purchase_invoice_lines")') from lee_found),
  'para los consumibles comprados aparecen las líneas de compra');
select ok((select jsonb_path_exists(pendientes, '$.calculations[*] ? (@.name == "workshop_board_v1")') from lee_found),
  'para lo que falta en los trabajos aparece la tabla como dato');
select matches((select jsonb_path_query_first(nombradas, '$.tables[*] ? (@.name == "purchase_invoice_lines").columns') #>> '{}' from lee_found),
  'line_nature .*workshop_consumable', 'cada columna dice sus valores');
select matches((select jsonb_path_query_first(nombradas, '$.tables[*] ? (@.name == "purchase_invoice_lines").columns') #>> '{}' from lee_found),
  'product_id uuid → products\.id', 'y a qué apunta');
select ok((select (nombradas::text !~ 'portal_password') and nombradas -> 'unknown' = '["messages"]'::jsonb from lee_found),
  'sin las claves, y dice lo que no conoce');

-- 10. Todo lo que se ofrece se puede leer.
select is(
  (select string_agg(tried.name || ': ' || coalesce(tried.answer ->> 'message', tried.answer ->> 'status'), E'\n')
     from (
       select c.relname::text as name,
              pg_temp.ask(format('select count(*) as n from %I', c.relname), array[c.relname::text]) as answer
         from pg_class c
        cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
        where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v')) tried
    where tried.answer ->> 'status' <> 'ok'),
  null, 'cada tabla y cada vista que se ofrece responde');
select cmp_ok(
  (select count(*)::integer from pg_class c
    cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v')), '>', 200, 'y son casi todas las del negocio');

-- Lo que lee fuera de `public` se rechaza al consultar, así que tampoco se ofrece: ni directo ni por
-- medio de otra vista.
create view public.lee_archivos with (security_invoker = true) as select o.name from storage.objects o;
create view public.lee_archivos_de_paso with (security_invoker = true) as select name from public.lee_archivos;
create view public.lee_lo_propio with (security_invoker = true) as select id, tenant_id from public.products;
grant select on public.lee_archivos, public.lee_archivos_de_paso, public.lee_lo_propio to authenticated;
select is(
  (select string_agg(v.name || ' ' || (select count(*) from assistant_runtime.data_table_internal_v1(v.name)), ', ' order by v.name)
     from unnest(array['lee_archivos', 'lee_archivos_de_paso', 'lee_lo_propio', 'bike_model_reference_images']) v(name)),
  'bike_model_reference_images 0, lee_archivos 0, lee_archivos_de_paso 0, lee_lo_propio 1',
  'una vista de los archivos no se ofrece, y una de lo propio sí');
drop view public.lee_archivos_de_paso, public.lee_archivos, public.lee_lo_propio;

-- Una tabla que no dice qué es obliga a adivinar. El número sólo puede bajar (R-138).
select cmp_ok(
  (select count(*)::integer from pg_class c
    cross join lateral assistant_runtime.data_table_internal_v1(c.relname::text) offered
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v')
      and obj_description(c.oid, 'pg_class') is null), '<=', 215, 'ninguna tabla nueva llega sin explicación');

-- 11. El gateway puede anotar el recibo, y queda escrito qué se preguntó. Al final: deja la
-- transacción en sólo lectura.
select is(
  (select string_agg(c.risk || ' ' || c.policy_decision || ' ' || c.max_result_count, ', ')
     from unnest(array['explore_data', 'query_data']) tool(name)
    cross join lateral assistant_runtime.assistant_tool_receipt_contract_internal_v1(tool.name) c),
  'read allowed 20, read allowed 200', 'las dos herramientas tienen su recibo');
create temp table lee_last as select * from pg_temp.signed('select 7 as siete', '{}', '{}', 5);
create temp table lee_answer as
  select assistant_runtime.assistant_query_data_v2(envelope, body, mac)::jsonb as answer from lee_last;
select is((select answer -> 'rows' from lee_answer), '[{"siete": 7}]'::jsonb, 'la última pregunta');
select is((select count(*)::integer from assistant_runtime.data_queries where query = 'select 7 as siete'), 1, 'queda anotada');
select is(current_setting('transaction_read_only'), 'on', 'y la transacción ya no puede escribir');

select * from finish();
rollback;
