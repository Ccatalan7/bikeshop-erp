begin;
select no_plan();

-- El manual se contesta con los registros (20261217233000): las cifras se calculan solas y
-- se ponen al día, lo que nadie ha dicho se pregunta de a uno y sólo cuando está quien
-- sabe, y lo contestado entra al manual. El tope de tres por día es de cada persona
-- (20261217234000). Todo inventado, hasta el 16-12-2026.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.a() returns uuid language sql immutable as $$ select '5e7d0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.ahora() returns timestamptz language sql immutable as $$ select '2026-12-16 20:00:00-03'::timestamptz $$;

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['shop_manual_facts_internal(uuid, timestamptz)', 'refresh_shop_manual_facts_internal(uuid, timestamptz)',
       'refresh_shop_manual_facts_all_internal()', 'shop_manual_teacher_in_internal(uuid, uuid, timestamptz)',
       'shop_manual_pending_internal(uuid, date, text)', 'shop_manual_next_internal(uuid, uuid, timestamptz)',
       'skip_shop_manual_v1(uuid)', 'reopen_shop_manual_question_v1(uuid)', 'shop_manual_entry_json_internal(public.shop_manual_entries)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'reopen_shop_manual_question_v1(uuid): authenticated, skip_shop_manual_v1(uuid): authenticated', 'sólo se agregan dos comandos, y para el equipo');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.a(), 'Taller que Sabe', 'sabe@example.invalid', 'America/Santiago', true),
  ('5e7d0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-sabe@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.website_settings (tenant_id, key, value)
select pg_temp.a(), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(
         jsonb_build_object('open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', case d when 6 then '1530' else '1900' end)) order by d))::text
  from generate_series(1, 6) d;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5e7d0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-sabe@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('5e7d0000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'duena-sabe@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in ('5e7d0000-0000-4000-8000-000000000091', '5e7d0000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7d0000-0000-4000-8000-000000000091', pg_temp.a(), 'admin', '{}', true),
  ('5e7d0000-0000-4000-8000-000000000092', pg_temp.a(), 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), 'agent_today_owner', '5e7d0000-0000-4000-8000-000000000092');
insert into public.customers (id, tenant_id, name, is_active) values ('5e7d0000-0000-4000-8000-000000000011', pg_temp.a(), 'Ana Dato', true);

-- 80 trabajos, uno por día abierto: de 1, 2, 4 y 7 cosas, que salen el mismo día, a los 2, 3 y 6
-- días abiertos, y se retiran al otro día.
set local session_replication_role = replica;
create temporary table abre on commit drop as
select day.open_day, row_number() over (order by day.open_day) as n
  from (select distinct open_day from public.workshop_open_periods_internal(pg_temp.a(), '2026-08-20', '2026-12-14')) day;
create temporary table hecho on commit drop as
select i, gen_random_uuid() as id, case i % 4 when 0 then 1 when 1 then 2 when 2 then 4 else 7 end as cosas,
       a.open_day + time '11:00' as llega, b.open_day + time '17:00' as lista
  from generate_series(1, 80) i
  join abre a on a.n = i
  join abre b on b.n = i + case i % 4 when 0 then 0 when 1 then 2 when 2 then 3 else 6 end;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, status, client_request,
  total_cost, arrival_date, completed_at, delivered_at, created_by)
select id, pg_temp.a(), '5e7d0000-0000-4000-8000-000000000011', 'PG-S-' || i, 'service', 'service', 'bike', 'ENTREGADO', 'Mantención', cosas * 10000,
       llega at time zone 'America/Santiago', lista at time zone 'America/Santiago', (lista + interval '1 day') at time zone 'America/Santiago',
       '5e7d0000-0000-4000-8000-000000000091' from hecho;
insert into public.mechanic_job_status_transitions (tenant_id, job_id, occurred_at, from_status, to_status, from_phase, to_phase,
  to_triggers_start, to_triggers_completion, to_triggers_delivery)
select pg_temp.a(), id, lista at time zone 'America/Santiago', 'EN_CURSO', 'FINALIZADO', 'in_progress', 'complete', false, true, false from hecho
union all
select pg_temp.a(), id, (lista + interval '1 day') at time zone 'America/Santiago', 'FINALIZADO', 'ENTREGADO', 'complete', 'complete', false, false, true from hecho;
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, quantity, unit_price, total_price, item_type)
select gen_random_uuid(), pg_temp.a(), h.id, case when h.cosas = 1 then 'Regulación de frenos' when h.cosas = 7 then 'Mantención de maza (c/u)' else 'Centrado de rueda (c/u)' end,
       1, 10000, 10000, 'service'
  from hecho h cross join generate_series(1, h.cosas);
insert into public.mechanic_job_declined_items (id, tenant_id, job_id, item_id, operation_key, product_name, item_type, quantity, unit_price, total_price, item, declined_at, origin)
select gen_random_uuid(), pg_temp.a(), h.id, gen_random_uuid(), 'prueba-' || h.i, case when h.i <= 12 then 'Mantención de maza (c/u)' else 'Centrado de rueda (c/u)' end,
       'service', 1, 10000, 10000, '{}', pg_temp.ahora() - interval '20 days', 'history' from hecho h where h.i <= 21;
set local session_replication_role = origin;

create temporary table cifra on commit drop as select * from public.shop_manual_facts_internal(pg_temp.a(), pg_temp.ahora());
select is((select string_agg(fact_key, ' ' order by fact_key) from cifra), 'a_la_vez cuanto_sale hoy_mismo plazo queda_fuera retiro',
  'salen las que tienen historia; sin compras ni stock, ésas no dicen nada');
select is((select body from cifra where fact_key = 'plazo'),
  E'En días con el taller abierto, desde que llega hasta que está lista:\n1 cosa: el mismo día.\n2 o 3 cosas: 2 días.\n4 a 6: 3 días.\n7 o más: 6 días.',
  'los plazos cuentan días abiertos, no domingos');
select ok((select keywords @> array['mantención', 'cuánto se demora'] from cifra where fact_key = 'plazo'),
  'y se encuentran como se pregunta: «cuánto se demora una mantención» (20261217235000)');
select is((select body from cifra where fact_key = 'hoy_mismo'),
  E'Con una sola cosa y antes de las 16:00, sale el mismo día 20 de 20 veces. Con 2 o 3 cosas, 0 de 20.\nLo que más sale en el día: regulación de frenos.\nLo que no ha salido el mismo día: centrado de rueda, mantención de maza.',
  'qué sale en el día y qué no');
select is((select body from cifra where fact_key = 'retiro'),
  E'0 de 80 vinieron el mismo día en que quedó lista y 8 de cada 10, a más tardar al otro día.\nMás de una semana: 0.', 'cuánto demoran en retirar');
select is((select body from cifra where fact_key = 'queda_fuera'), 'Lo que más queda fuera: mantención de maza (12), centrado de rueda (9).', 'qué se saca primero');
select is((select body from cifra where fact_key = 'cuanto_sale'),
  E'1 o 2 cosas: entre $10.000 y $20.000.\n3 o 4: cerca de $40.000.\n5 o más: cerca de $70.000.\nEl precio sale del diagnóstico, que no se cobra.', 'en cuánto termina');
select matches((select body from cifra where fact_key = 'a_la_vez'), '^Lo normal son [0-9]+; el día más lleno de los últimos cuatro meses hubo [0-9]+\.\nSalen [0-9]+ a [0-9]+ por semana\.$', 'cuántas a la vez');
select is((select count(*)::integer from public.shop_manual_facts_internal('5e7d0000-0000-4000-8000-000000000002', pg_temp.ahora())), 0, 'un taller sin historia no dice nada');

-- Se guardan una vez y se ponen al día en su lugar.
select is(public.refresh_shop_manual_facts_internal(pg_temp.a(), pg_temp.ahora()), 6, 'entran al manual');
select is((select source_kind || ' ' || source_note || ' ' || said_on from public.shop_manual_entries where tenant_id = pg_temp.a() and fact_key = 'plazo'),
  'records 80 trabajos terminados en los últimos seis meses 2026-12-16', 'con su evidencia y su fecha');
update public.shop_manual_entries set body = 'texto de la semana pasada' where tenant_id = pg_temp.a() and fact_key = 'plazo';
select is(public.refresh_shop_manual_facts_internal(pg_temp.a(), pg_temp.ahora()), 6, 'otra pasada');
select is((select count(*) || ' ' || bool_and(body like 'En días con%') from public.shop_manual_entries where tenant_id = pg_temp.a() and fact_key = 'plazo'), '1 true', 'actualiza la misma');

select set_config('request.jwt.claims', '{"sub": "5e7d0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7d0000-0000-4000-8000-000000000091', true);
set local role authenticated;
select lives_ok(format($$select public.save_shop_manual_entry_v1('{"body": "Siempre una semana."}', %L)$$,
  (select id from public.shop_manual_entries where fact_key = 'plazo')), 'una persona la corrige');
select lives_ok(format($$select public.review_shop_manual_entry_v1(%L, 'retire')$$,
  (select id from public.shop_manual_entries where fact_key = 'a_la_vez')), 'y otra la retira');
reset role;
select is(public.refresh_shop_manual_facts_internal(pg_temp.a(), pg_temp.ahora()), 4, 'lo que dijo una persona manda');
select is((select string_agg(body, ' / ') from public.shop_manual_entries where tenant_id = pg_temp.a() and retired_at is null and title = 'Para cuándo prometer una bici'),
  'Siempre una semana.', 'y la cifra no vuelve a taparla');

-- Se pregunta sólo lo que nadie ha dicho, de a una y hasta tres por día. Lo que sale de los
-- registros ya vale, y se confirma o se corrige en el manual (20261230080000).
insert into public.shop_manual_entries (id, tenant_id, area, title, body, source_kind, source_note, priority) values
  ('5e7d0000-0000-4000-8000-000000000021', pg_temp.a(), 'diagnostico', 'Cadena y piñón', 'El piñón va si salta.', 'records', '59 de 126 cambios', 90),
  ('5e7d0000-0000-4000-8000-000000000022', pg_temp.a(), 'precios', 'Cuándo se rebaja', 'Se baja el repuesto, no la mano de obra.', 'records', null, 80),
  ('5e7d0000-0000-4000-8000-000000000023', pg_temp.a(), 'taller', 'Dicho por el equipo', 'Esto ya lo dijo alguien.', 'team', null, 99),
  ('5e7d0000-0000-4000-8000-000000000024', pg_temp.a(), 'taller', 'De un manual de afuera', 'Los rayos van cruzados.', 'research', null, 40);
create function pg_temp.toca() returns text language sql volatile as $$
  select coalesce((select (n.ask->>'kind') || ' ' || (n.ask->>'title') || ' ' || n.left_today || ' de ' || (n.ask->>'total') || ', van ' || (n.ask->>'done')
     from public.shop_manual_next_internal(pg_temp.a(), '5e7d0000-0000-4000-8000-000000000091', clock_timestamp()) n), 'nada') $$;
select is(pg_temp.toca(), 'nada', 'una regla de los registros no se pregunta');
insert into public.shop_manual_questions (id, tenant_id, area, question, context, title, priority) values
  ('5e7d0000-0000-4000-8000-000000000031', pg_temp.a(), 'local', '¿Qué se hace al abrir?', 'Paso por paso.', 'Abrir el local', 85),
  ('5e7d0000-0000-4000-8000-000000000034', pg_temp.a(), 'local', '¿Y al cerrar?', null, 'Cerrar el local', 80),
  ('5e7d0000-0000-4000-8000-000000000035', pg_temp.a(), 'bodega', '¿Dónde va cada cosa?', null, 'Dónde va cada cosa', 70),
  ('5e7d0000-0000-4000-8000-000000000032', pg_temp.a(), 'caja', '¿Qué se vendió en esa factura?', null, null, 10);

select is(pg_temp.toca(), 'question ¿Qué se hace al abrir? 3 de 4, van 0', 'primero la que más importa');
select is((select n.ask - 'id' from public.shop_manual_next_internal(pg_temp.a(), '5e7d0000-0000-4000-8000-000000000091', clock_timestamp()) n),
  '{"kind": "question", "area": "local", "short": "Abrir el local", "title": "¿Qué se hace al abrir?", "body": "Paso por paso.", "done": 0, "total": 4}'::jsonb,
  'con lo que ayuda a contestarla');
select is((select (r.data->>'count') || ' ' || (r.data#>>'{ask,title}') from public.agent_today_tasks_internal(pg_temp.a(), '5e7d0000-0000-4000-8000-000000000091', clock_timestamp()) r where r.kind = 'questions'),
  '3 ¿Qué se hace al abrir?', '«Hoy» la lleva entera');

set local role authenticated;
select lives_ok($$select public.skip_shop_manual_v1('5e7d0000-0000-4000-8000-000000000031')$$, '«otra»');
reset role;
select is(pg_temp.toca(), 'question ¿Y al cerrar? 3 de 4, van 0', 'pasa a la siguiente y no gasta el día');
set local role authenticated;
select is(public.answer_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000031', ' Primero la cortina, después la alarma. ') ?& array['entry_id', 'answered'], true, 'se contesta');
reset role;
select is((select e.title || ' | ' || e.body || ' | ' || e.source_kind || ' | ' || (e.reviewed_by = '5e7d0000-0000-4000-8000-000000000091')
     from public.shop_manual_questions q join public.shop_manual_entries e on e.id = q.entry_id where q.id = '5e7d0000-0000-4000-8000-000000000031'),
  'Abrir el local | Primero la cortina, después la alarma. | team | true', 'y entra al manual, revisada por quien la dijo');
select is(pg_temp.toca(), 'question ¿Y al cerrar? 2 de 3, van 1', 'queda una menos hoy');
set local role authenticated;
select lives_ok($$select public.answer_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000034', 'Se guarda la caja.')$$, 'otra más');
reset role;
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 1 de 2, van 2', 'y queda una');
set local role authenticated;
select lives_ok($$select public.answer_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000035', null)$$, 'descartar también cuenta');
reset role;
select is(pg_temp.toca(), 'nada', 'van tres: hasta mañana');
select is((select count(*)::integer from public.agent_today_tasks_internal(pg_temp.a(), '5e7d0000-0000-4000-8000-000000000091', clock_timestamp()) r where r.kind = 'questions'), 0, 'y «Hoy» no la muestra');
create function pg_temp.pasa_un_dia() returns void language sql as $$
  update public.shop_manual_entries set reviewed_at = reviewed_at - interval '1 day' where tenant_id = pg_temp.a() and reviewed_at is not null;
  update public.shop_manual_entries set retired_at = retired_at - interval '1 day' where tenant_id = pg_temp.a() and retired_at is not null;
  update public.shop_manual_questions set answered_at = answered_at - interval '1 day' where tenant_id = pg_temp.a() and answered_at is not null;
  update public.shop_manual_questions set dropped_at = dropped_at - interval '1 day' where tenant_id = pg_temp.a() and dropped_at is not null;
  update public.shop_manual_questions set asked_on = asked_on - 1 where tenant_id = pg_temp.a() and asked_on is not null;
$$;
select pg_temp.pasa_un_dia();
set local role authenticated;
select lives_ok($$select public.reopen_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000035')$$, 'la descartada se puede volver a abrir');
select lives_ok($$select public.skip_shop_manual_v1('5e7d0000-0000-4000-8000-000000000035')$$, 'y dejarla para después');
reset role;
select pg_temp.pasa_un_dia();
select is(pg_temp.toca(), 'question ¿Qué se vendió en esa factura? 2 de 2, van 0', 'al otro día, la que se dejó sigue detrás de las demás');
update public.shop_manual_questions set asked_on = asked_on - 6 where tenant_id = pg_temp.a() and asked_on is not null;
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 2 de 2, van 0', 'a la semana vuelve a su lugar');

-- En el manual, la de los registros se confirma o se corrige, y eso cuenta en el día de quien lo hizo.
set local role authenticated;
select lives_ok($$select public.review_shop_manual_entry_v1('5e7d0000-0000-4000-8000-000000000022', 'confirm')$$, '«así es»');
select lives_ok($$select public.save_shop_manual_entry_v1('{"body": "Cruzados de a tres."}', '5e7d0000-0000-4000-8000-000000000024')$$, 'corregir');
reset role;
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 1 de 2, van 2', 'gastan dos');
select pg_temp.pasa_un_dia();

-- El tope es de cada persona, y lo que cierran los registros no gasta el de nadie.
insert into public.shop_manual_questions (tenant_id, area, question, answer, answered_at)
select pg_temp.a(), 'taller', 'Cerrada por los registros ' || g, 'La cifra la mantiene el ERP.', clock_timestamp() from generate_series(1, 3) g;
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 2 de 2, van 0', 'cerrar tres desde los registros no gasta el día');
insert into public.shop_manual_entries (tenant_id, area, title, body, source_kind, reviewed_at, reviewed_by)
select pg_temp.a(), 'web', 'Confirmada por la dueña ' || g, 'Así es.', 'records', clock_timestamp(), '5e7d0000-0000-4000-8000-000000000092' from generate_series(1, 3) g;
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 2 de 2, van 0', 'lo que confirma otra persona, tampoco');
select is((select count(*)::integer from public.shop_manual_next_internal(pg_temp.a(), '5e7d0000-0000-4000-8000-000000000092', clock_timestamp())), 0, 'y ella ya hizo las suyas');
update public.shop_manual_entries set reviewed_at = reviewed_at - interval '1 day' where tenant_id = pg_temp.a() and title like 'Confirmada por la dueña%';

-- Descartar una pregunta guarda quién y se deshace.
insert into public.shop_manual_questions (id, tenant_id, area, question, priority) values
  ('5e7d0000-0000-4000-8000-000000000033', pg_temp.a(), 'local', '¿De qué color es la puerta?', 5);
set local role authenticated;
select is(public.answer_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000033', null) - 'id', '{"answered": false}'::jsonb, 'se descarta');
reset role;
select is((select dropped_by from public.shop_manual_questions where id = '5e7d0000-0000-4000-8000-000000000033'), '5e7d0000-0000-4000-8000-000000000091'::uuid, 'queda quién la descartó');
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 2 de 2, van 1', 'y cuenta en su día');
set local role authenticated;
select lives_ok($$select public.reopen_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000033')$$, '«deshacer»');
reset role;
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 3 de 3, van 0', 'vuelve a estar abierta');
delete from public.shop_manual_questions where id = '5e7d0000-0000-4000-8000-000000000033';

-- Una pregunta sin título (la de una factura) no entra al manual.
set local role authenticated;
select is(public.answer_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000032', 'Una cámara') - 'id', '{"answered": true}'::jsonb, 'la respuesta queda en la pregunta');
select is(public.answer_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000032', 'Una cámara') - 'id', '{"answered": true}'::jsonb, 'mandada otra vez, es la misma');
select throws_ok($$select public.answer_shop_manual_question_v1('5e7d0000-0000-4000-8000-000000000032', 'Otra cosa')$$, 'P0002', null, 'otra respuesta, no: ya está contestada');

-- Un guardado repetido con su llave deja una sola regla.
select is(
  public.save_shop_manual_entry_v1('{"area": "local", "title": "El candado", "body": "Va en el cajón."}', null, 'llave-1')->>'id',
  public.save_shop_manual_entry_v1('{"area": "local", "title": "El candado", "body": "Va en el cajón."}', null, 'llave-1')->>'id', 'la red se cortó: la misma entrada');
select isnt(
  public.save_shop_manual_entry_v1('{"area": "local", "title": "El candado de atrás", "body": "Va en la puerta."}', null, 'llave-2')->>'id',
  public.save_shop_manual_entry_v1('{"area": "local", "title": "El candado de atrás", "body": "Va en la puerta."}', null, 'llave-3')->>'id', 'otra llave es otra regla');

-- Sólo cuando está quien sabe.
reset role;
insert into public.employees (id, tenant_id, first_name, last_name, status) values ('5e7d0000-0000-4000-8000-000000000041', pg_temp.a(), 'Quien', 'Sabe', 'active');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), 'shop_manual_teacher', '5e7d0000-0000-4000-8000-000000000041');
select is(pg_temp.toca(), 'nada', 'sin quien sabe en el local, no se ofrece');
select isnt((select n.ask from public.shop_manual_next_internal(pg_temp.a(), '5e7d0000-0000-4000-8000-000000000092', clock_timestamp()) n), null, 'a la dueña, siempre');
insert into public.attendances (id, tenant_id, employee_id, check_in, status) values
  ('5e7d0000-0000-4000-8000-000000000051', pg_temp.a(), '5e7d0000-0000-4000-8000-000000000041', clock_timestamp() - interval '2 hours', 'ongoing');
select is(pg_temp.toca(), 'question ¿Dónde va cada cosa? 1 de 1, van 1', 'marcó la entrada: se ofrece');
set local role authenticated;
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_v1()->'items') i where i->>'kind' = 'questions'), 1, '«Hoy» la lleva');
reset role;
update public.attendances set check_out = clock_timestamp() where id = '5e7d0000-0000-4000-8000-000000000051';
select is(pg_temp.toca(), 'nada', 'se fue: no');
-- Que se vaya no es que alguien lo hizo (20261217235000).
set local role authenticated;
select is((select jsonb_build_array(hoy->'done', (select count(*) from jsonb_array_elements(hoy->'items') i where i->>'kind' = 'questions'))
             from public.agent_today_v1() hoy), '[[], 0]'::jsonb, 'y no queda en «Hecho hoy»');
reset role;

-- La pantalla del manual.
set local role authenticated;
select is((select string_agg((i->>'title') || coalesce(' live ' || (i->>'live'), '') || coalesce(' pending ' || (i->>'pending'), ''), ', ' order by i->>'title')
     from jsonb_array_elements(public.shop_manual_v1()->'entries') i where i->>'area' in ('diagnostico', 'precios', 'taller')),
  'Cadena y piñón pending true, Cuándo se rebaja, De un manual de afuera, Dicho por el equipo, En cuánto terminan los trabajos live true',
  'dice qué se mantiene solo y qué espera confirmación');
select is((select string_agg(q->>'question', ', ') from jsonb_array_elements(public.shop_manual_v1()->'questions') q), '¿Dónde va cada cosa?', 'y qué falta por contestar');
select is(public.assistant_search_shop_manual_v1('en cuánto terminan los trabajos', 3)#>>'{items,0,confirmed}', 'true', 'para el asistente, una cifra al día vale como confirmada');
reset role;

select * from finish();
rollback;
