begin;
select no_plan();

-- «Hoy» pesa lo que muestra (20261231000000): qué va antes que qué y por qué, qué se gasta con los días, y que en
-- sombra la lista no cambia de orden pero deja su foto. Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 1. Nadie de afuera llega a la foto ni a las funciones.
select is((select string_agg(r || ' ' || p, ', ')
     from unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
    where has_table_privilege(r, 'public.agent_today_photos', p)), null, 'la foto no se toca desde afuera');
select is((select string_agg(f || ': ' || r, ', ')
     from unnest(array['agent_today_weight_mode_internal(uuid)', 'agent_today_asks_internal(text)', 'agent_today_streak_key_internal(text, text)',
       'agent_today_shown_internal(uuid, date, timestamptz)', 'agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)',
       'agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', 'agent_today_photo_internal(uuid, uuid, timestamptz, jsonb)',
       'agent_today_exam_internal(uuid, date, date)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), null, 'son de la base');
select ok((select disposition is not null from public.workshop_backup_policy_internal() where table_name = 'agent_today_photos'),
  'la foto tiene su política de respaldo');

-- 2. Qué mensaje pide algo.
select is((select string_agg(t, ' | ' order by n) from unnest(array['¿Tienen cámaras 29?', 'Precio del neumático', 'Buenas tardes quisiera saber si la bicicleta está lista',
    'Hola, mañana habrén?', 'Para cuanto tendría el diagnóstico', 'Que las arregle', '¿A qué hora puedo ir a buscarla?', 'hasta que hora puedo pasar']) with ordinality x(t, n)
    where public.agent_today_asks_internal(t) <> 1), null, 'preguntar y pedir pesan enteros, también sin signo de pregunta');
select is((select string_agg(t || '=' || public.agent_today_asks_internal(t), ' | ' order by n) from unnest(array['Impeque', 'graciass', 'yaaa', 'Se notaba', 'Gracias nos vemos pronto',
    'Agradecido', '👍', 'quedó súper suave',
    'Hola! gracias por comunicarte con EMPRESA ¿Cómo te puedo ayudar? 🏋🏼']) with ordinality x(t, n)
    where public.agent_today_asks_internal(t) <> 0), null, 'un agradecimiento o el saludo automático de otra empresa no esperan a nadie');
select is((select string_agg(public.agent_today_asks_internal(t)::text, ' ' order by n) from unnest(array['Voy en camino', 'En un rato más voy a buscar las bici',
    'Hola', 'Audio recibido']) with ordinality x(t, n)), '0.2 0.2 0.6 0.6', 'avisar que viene pesa poco; un audio sin leer, a medias');

-- 3. Qué va antes que qué. Una visita típica vale 25.000.
create function pg_temp.pesa(p_kind text, p_group text, p_rank numeric, p_data jsonb, p_shown integer default 0)
returns jsonb language sql as $$
  select public.agent_today_points_internal('llave', p_kind, p_group, p_rank, p_data, '2026-12-16 18:00+00', jsonb_build_object(
    'day', '2026-12-16', 'zone', 'America/Santiago', 'typical', 25000, 'shown', jsonb_build_object('llave', p_shown, p_kind, p_shown)))
$$;
create function pg_temp.puntos(p_kind text, p_group text, p_rank numeric, p_data jsonb, p_shown integer default 0)
returns integer language sql as $$ select (pg_temp.pesa(p_kind, p_group, p_rank, p_data, p_shown)->>'score')::integer $$;
create function pg_temp.razones(p_kind text, p_group text, p_rank numeric, p_data jsonb, p_shown integer default 0)
returns text language sql as $$
  select string_agg(r.value->>'c', ' ' order by r.n) from jsonb_array_elements(pg_temp.pesa(p_kind, p_group, p_rank, p_data, p_shown)->'why') with ordinality r(value, n) $$;

-- Son las 15:00 en el taller. Una bici se entrega a las 16:30 y falta empezarla; un presupuesto grande espera desde ayer.
select ok(pg_temp.puntos('job_workshop', 'workshop', 2, '{"job": {"stage": "taller", "step": "start", "total": 40000, "since": "2026-12-15T18:00:00Z"},
      "visit": {"from": "2026-12-16T19:30:00Z", "purpose": "pickup"}}')
    > pg_temp.puntos('job_quote', 'first', 30, '{"job": {"stage": "recepcion", "step": "send_quote", "total": 1200000, "since": "2026-12-15T18:00:00Z"}}'),
  'lo prometido que se queda sin tiempo va antes que lo caro');
select is(pg_temp.razones('job_workshop', 'workshop', 2, '{"job": {"stage": "taller", "step": "start", "total": 40000, "since": "2026-12-15T18:00:00Z"},
      "visit": {"from": "2026-12-16T19:30:00Z", "purpose": "pickup"}}'), 'late inside money', 'y dice por qué: ya va tarde');
select is(pg_temp.razones('job_workshop', 'workshop', 2, '{"job": {"stage": "taller", "step": "finish", "total": 40000, "since": "2026-12-15T18:00:00Z"},
      "visit": {"from": "2026-12-16T21:30:00Z", "purpose": "pickup"}}'), 'clock inside started', 'con tiempo de sobra, su hora se ve igual');
select ok(pg_temp.puntos('job_pickup', 'pickup', 5, '{"job": {"stage": "para_retirar", "step": "deliver", "total": 90000, "balance": 90000},
      "visit": {"from": "2026-12-16T18:30:00Z", "purpose": "pickup"}}') < 25, 'si la bici está lista, que vengan a buscarla no apura a nadie');
select ok(pg_temp.puntos('job_diagnose', 'workshop', 3, '{"job": {"stage": "recepcion", "step": "diagnose", "since": "2026-12-16T15:00:00Z"},
      "visit": {"from": "2026-12-16T18:30:00Z", "purpose": "dropoff"}}') < 40, 'y venir a dejar otra no apura la que está');

-- La plata desempata, no manda.
select ok(pg_temp.puntos('bill_due', 'first', 3, '{"bill": {"kind": "monthly", "amount": 1000000, "on": "2026-12-16"}}')
    < pg_temp.puntos('job_reply', 'first', 20, '{"job": {"total": 6000}, "chat": {"at": "2026-12-16T16:00:00Z", "text": "¿Está lista mi bici?"}}'),
  'una cuenta grande que mañana cuesta lo mismo no va antes que alguien esperando');
select ok(pg_temp.puntos('part_buy', 'first', 13, '{"job": {}, "part": {"since": "2026-12-15T18:00:00Z"}}')
    > pg_temp.puntos('stock_buy', 'first', 2, '{"count": 7, "payable": 900000, "turn": {}}'), 'un repuesto barato que detiene una bici va antes que un pedido grande');
select ok(pg_temp.puntos('order_enter', 'first', 35, '{"order": {"arrived_at": "2026-12-16T15:00:00Z", "waiting": [{}, {}, {}]}}')
    > pg_temp.puntos('order_enter', 'first', 35, '{"order": {"arrived_at": "2026-12-16T15:00:00Z"}}') + 30, 'y la caja que destraba tres, más que la que no espera nadie');

-- Lo que nadie toca.
select is(pg_temp.puntos('bill_due', 'first', 3, '{"bill": {"kind": "wages", "amount": 200000, "on": "2026-12-06"}}', 2), 45, 'un sueldo vencido pesa');
select ok(pg_temp.puntos('bill_due', 'first', 3, '{"bill": {"kind": "wages", "amount": 200000, "on": "2026-12-06"}}', 9) >= 36,
  'y diez días después sigue pesando: puede estar hecho, no olvidado');
select is(pg_temp.puntos('ask', 'first', 9, '{"ask": {"at": "2026-12-06T18:00:00Z"}}', 9), 50, 'un reclamo no se gasta');
select ok(pg_temp.puntos('week_review', 'calm', 7, '{}', 9) < pg_temp.puntos('week_review', 'calm', 7, '{}', 0), 'mirar la semana, sí');
select ok(pg_temp.puntos('task', 'calm', 40, '{"task": {}}', 6) <= 5, 'una tarea sin apuro que nadie ha tocado en seis días queda al fondo');
select is(pg_temp.puntos('chat_reply', 'first', 25, '{"chat": {"at": "2026-12-15T18:00:00Z", "text": "¿Están abiertos hoy en la tarde?"}}'), 0,
  'ayer preguntó si abrían: ya no sirve contestarle');
select ok(pg_temp.puntos('chat_reply', 'first', 25, '{"chat": {"at": "2026-12-15T18:00:00Z", "text": "¿Hoy está lista mi bici?"}}') > 40, 'pero si preguntó por su bici, sí');
select is(pg_temp.puntos('chat_reply', 'first', 25, '{"chat": {"at": "2026-12-16T17:00:00Z", "text": "Hola! gracias por comunicarte con EMPRESA ¿Cómo te puedo ayudar?"}}'), 0,
  'un saludo automático no pesa');
select ok(jsonb_array_length(pg_temp.pesa('job_reply', 'first', 8, '{"job": {"total": 90000, "since": "2026-12-15T18:00:00Z"},
      "chat": {"at": "2026-12-15T18:00:00Z", "text": "¿Cuánto sale?", "promised": true}}', 5)->'why') = 3, 'a lo más tres razones');
select is(pg_temp.razones('job_reply', 'first', 8, '{"job": {"total": 90000, "since": "2026-12-15T18:00:00Z"},
      "chat": {"at": "2026-12-15T18:00:00Z", "text": "¿Cuánto sale?", "promised": true}}'), 'waits promised inside', 'las que más pesan, en orden');

-- 4. Un taller: sus tareas, quien manda y quien atiende.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7e0000-0000-4000-8000-000000000001', 'Taller Peso', 'peso@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e7e0000-0000-4000-8000-000000000091', 'equipo-peso@example.invalid'),
               ('5e7e0000-0000-4000-8000-000000000092', 'duena-peso@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e7e0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7e0000-0000-4000-8000-000000000091', '5e7e0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7e0000-0000-4000-8000-000000000092', '5e7e0000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values
  ('5e7e0000-0000-4000-8000-000000000001', 'agent_today_owner', '5e7e0000-0000-4000-8000-000000000092'),
  ('5e7e0000-0000-4000-8000-000000000001', 'stock_count_daily', 'off');
insert into public.website_settings (tenant_id, key, value)
select '5e7e0000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d on conflict do nothing;
delete from public.workshop_calendar_days where tenant_id = '5e7e0000-0000-4000-8000-000000000001';
-- La que vence hoy tiene prioridad normal: hoy va la última; por peso, antes que la urgente sin fecha de hace un mes.
insert into public.smart_tasks (id, tenant_id, title, status, priority, due_date, created_by, visibility, created_at) values
  ('5e7e0000-0000-4000-8000-000000000501', '5e7e0000-0000-4000-8000-000000000001', 'Ordenar el estante', 'pending', 'normal', null,
   '5e7e0000-0000-4000-8000-000000000091', 'team', now() - interval '6 days'),
  ('5e7e0000-0000-4000-8000-000000000502', '5e7e0000-0000-4000-8000-000000000001', 'Llamar al proveedor', 'pending', 'high', null,
   '5e7e0000-0000-4000-8000-000000000091', 'team', now() - interval '1 day');

select set_config('request.jwt.claims', '{"sub": "5e7e0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7e0000-0000-4000-8000-000000000091', true);
-- Lo mismo, con el peso apagado y en sombra.
insert into public.company_settings (tenant_id, key, value) values ('5e7e0000-0000-4000-8000-000000000001', 'agent_today_weight_mode', 'off');
create temp table antes on commit drop as select public.agent_today_v1() as j;
select is((select count(*)::integer from public.agent_today_photos where tenant_id = '5e7e0000-0000-4000-8000-000000000001'), 0, 'apagado no guarda nada');
select ok(not exists (select 1 from antes, jsonb_array_elements(antes.j->'items') i where i.value ? 'weight'), 'ni pesa');
delete from public.company_settings where tenant_id = '5e7e0000-0000-4000-8000-000000000001' and key = 'agent_today_weight_mode';
select is(public.agent_today_weight_mode_internal('5e7e0000-0000-4000-8000-000000000001'), 'shadow', 'sin ajuste, en sombra');
create temp table sombra on commit drop as select public.agent_today_v1() as j;
select is((select jsonb_agg(i.value - 'weight' order by i.n) from sombra, jsonb_array_elements(sombra.j->'items') with ordinality i(value, n)),
  (select antes.j->'items' from antes), 'en sombra la lista es la de siempre, en su orden');
select is((select string_agg(coalesce(i.value#>>'{weight,score}', 'sin peso'), ' ' order by i.n) from sombra, jsonb_array_elements(sombra.j->'items') with ordinality i(value, n)
            where i.value->>'kind' = 'task'), '28 14', 'cada fila con su peso');
select is((select photo.rows->0->>'n' || ' ' || (photo.rows->0->>'o') || ' ' || cardinality(photo.people)
             from public.agent_today_photos photo where photo.tenant_id = '5e7e0000-0000-4000-8000-000000000001'), '1 1 0', 'y queda la foto con los dos lugares');
do $$ begin perform public.agent_today_v1(); end $$;
select is((select count(*)::integer from public.agent_today_photos where tenant_id = '5e7e0000-0000-4000-8000-000000000001'), 1, 'una por persona y media hora');

-- 5. Días a la vista sin que nadie la toque: cuentan los días abiertos, y tocarla parte de nuevo.
insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, first_seen_at)
select '5e7e0000-0000-4000-8000-000000000001', public.tenant_business_date('5e7e0000-0000-4000-8000-000000000001') - d, k, kind, 'shop', now() - make_interval(days => d)
  from generate_series(1, 5) d cross join (values ('task:abc', 'task'), ('stock:short:' || 'W', 'stock_short'), ('job:x:job_quote', 'job_quote')) v(k, kind);
-- La llave de los insumos cambia cada semana y se cuenta igual.
update public.agent_today_items set item_key = 'stock:short:V' where tenant_id = '5e7e0000-0000-4000-8000-000000000001' and kind = 'stock_short'
   and day < public.tenant_business_date('5e7e0000-0000-4000-8000-000000000001') - 3;
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values
  ('5e7e0000-0000-4000-8000-000000000001', 'job:x:job_quote', 'job_quote', 'acted', '5e7e0000-0000-4000-8000-000000000091', now() - interval '3 days');
select is(public.agent_today_shown_internal('5e7e0000-0000-4000-8000-000000000001', public.tenant_business_date('5e7e0000-0000-4000-8000-000000000001'), now())
    - array['task:5e7e0000-0000-4000-8000-000000000501', 'task:5e7e0000-0000-4000-8000-000000000502'],
  '{"task:abc": 5, "stock_short": 5, "job:x:job_quote": 2}'::jsonb, 'cinco días, y dos desde que alguien la tomó');

-- 6. Quien manda: lo que sólo él decide va primero; los demás no lo ven. A mediodía: de noche, contar la caja también es de lo primero.
create function pg_temp.mediodia() returns timestamptz language sql as $$
  select (public.tenant_business_date('5e7e0000-0000-4000-8000-000000000001') + time '12:00') at time zone 'America/Santiago' $$;
insert into public.planned_bills (id, tenant_id, label, amount, first_on, created_by)
select '5e7e0000-0000-4000-8000-000000000601', '5e7e0000-0000-4000-8000-000000000001', 'Permiso municipal', 60000,
       public.tenant_business_date('5e7e0000-0000-4000-8000-000000000001'), '5e7e0000-0000-4000-8000-000000000092';
select ok(not exists (select 1 from jsonb_array_elements(public.agent_today_weights_internal('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000091', pg_temp.mediodia(),
      public.agent_today_rows_internal('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000091', pg_temp.mediodia()))->'rows') r
    where r.value->>'kind' in ('bill_due', 'bill_unclear')), 'el equipo no ve los pagos');
select set_config('request.jwt.claims', '{"sub": "5e7e0000-0000-4000-8000-000000000092", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7e0000-0000-4000-8000-000000000092', true);
select is((select r.value->>'kind' from jsonb_array_elements(public.agent_today_weights_internal('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000092', pg_temp.mediodia(),
      public.agent_today_rows_internal('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000092', pg_temp.mediodia()))->'rows') r
    where r.value->>'new' = '1'), 'bill_due', 'a quien manda le sale primero lo suyo');

-- 7. El examen: una se hizo estando primera con el orden nuevo y última con el de siempre.
insert into public.agent_today_photos (tenant_id, viewer, slot, taken_at, day, rows)
select '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000091', timestamptz '2026-12-10 14:00+00' + make_interval(mins => 30 * n),
       timestamptz '2026-12-10 14:00+00' + make_interval(mins => 30 * n), '2026-12-10',
       (select jsonb_agg(jsonb_build_object('k', 'fila' || i, 't', 'task', 'g', 'first', 'o', i, 'n', 11 - i, 'w', 10, 'y', case when i = 9 then '["waits"]'::jsonb else '["task"]' end))
          from generate_series(1, 10) i)
  from generate_series(0, 9) n;
insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, first_seen_at, gone_at, outcome) values
  ('5e7e0000-0000-4000-8000-000000000001', '2026-12-10', 'fila10', 'task', 'shop', '2026-12-10 13:00+00', '2026-12-10 22:00+00', 'done'),
  ('5e7e0000-0000-4000-8000-000000000001', '2026-12-10', 'fila1', 'task', 'shop', '2026-12-10 13:00+00', '2026-12-10 22:00+00', 'moved'),
  ('5e7e0000-0000-4000-8000-000000000001', '2026-12-10', 'fila2', 'task', 'shop', '2026-12-10 13:00+00', '2026-12-10 13:30+00', 'done');
select is((select row(e.photos, e.old_done, e.new_done, e.best_possible, e.long_waits, e.old_saw, e.new_saw)::text
             from public.agent_today_exam_internal('5e7e0000-0000-4000-8000-000000000001', '2026-12-10', '2026-12-10') e), '(10,0,20,20,1,0,1)',
  'una de cinco con el nuevo, ninguna con el de siempre; y quien esperó cuatro horas sólo estaba arriba con el nuevo');

select * from finish();
rollback;
