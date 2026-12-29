begin;
select no_plan();

-- Los puntos de «Hoy» corregidos con lo medido (20261231008000). Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.pesa(p_kind text, p_data jsonb, p_shown integer default 0, p_group text default 'first', p_rank numeric default 20)
returns jsonb language sql as $$
  select public.agent_today_points_internal('llave', p_kind, p_group, p_rank, p_data, '2026-12-16 18:00+00', jsonb_build_object(
    'actor', '5e820000-0000-4000-8000-000000000093', 'zone', 'America/Santiago', 'day', '2026-12-16', 'typical', 28000,
    'shown', jsonb_build_object(public.agent_today_streak_key_internal('llave', p_kind), p_shown))) $$;
create function pg_temp.punto(p_kind text, p_data jsonb, p_shown integer default 0, p_group text default 'first', p_rank numeric default 20)
returns integer language sql as $$ select (pg_temp.pesa(p_kind, p_data, p_shown, p_group, p_rank)->>'score')::integer $$;
create function pg_temp.razones(p_kind text, p_data jsonb) returns text language sql as $$
  select string_agg(r.value->>'c', ' ' order by r.value->>'c') from jsonb_array_elements(pg_temp.pesa(p_kind, p_data, 0, 'calm')->'why') r $$;

-- 1. Lo prometido se sigue debiendo a los cuatro días; una consulta suelta, no.
select ok(pg_temp.punto('chat_reply', '{"chat": {"at": "2026-12-12 15:00+00", "text": "¿cuánto sale una maza?", "promised": true}}') >= 60, 'se le prometió contestar: a los cuatro días pesa entera');
select is(pg_temp.punto('chat_reply', '{"chat": {"at": "2026-12-12 15:00+00", "text": "¿cuánto sale una maza?", "promised": true}}', 4),
          pg_temp.punto('chat_reply', '{"chat": {"at": "2026-12-12 15:00+00", "text": "¿cuánto sale una maza?", "promised": true}}'), 'y que nadie la haya tocado no la baja');
select ok(pg_temp.punto('job_reply', '{"job": {"since": "2026-12-11 15:00+00", "total": 30000}, "chat": {"at": "2026-12-12 15:00+00", "text": "¿cuándo está lista?"}}', 4) >= 60, 'tiene su bici aquí: lo mismo');
select ok(pg_temp.punto('chat_reply', '{"chat": {"at": "2026-12-12 15:00+00", "text": "¿cuánto sale una maza?"}}') < 30, 'preguntó de paso hace cuatro días: ya no está entre lo primero');
select ok(pg_temp.punto('job_reply', '{"job": {"since": "2026-12-11 15:00+00", "total": 30000}, "chat": {"at": "2026-12-12 15:00+00", "text": "es para una bici de niño"}}', 4) < 30,
  'un mensaje que quizás no pide nada sí se gasta, aunque tenga su bici aquí');

-- 2. La plata desempata y nada más.
select is(pg_temp.punto('job_quote', '{"job": {"since": "2026-12-15 18:00+00", "total": 900000}}') - pg_temp.punto('job_quote', '{"job": {"since": "2026-12-15 18:00+00", "total": 0}}'), 4, 'novecientos mil pesos suman cuatro puntos');
select ok(pg_temp.punto('job_workshop', '{"job": {"since": "2026-12-16 15:00+00", "total": 900000, "stage": "taller"}}')
        < pg_temp.punto('job_workshop', '{"job": {"since": "2026-12-14 15:00+00", "total": 15000, "stage": "taller"}}'), 'la chica que lleva dos días va antes que la cara de hoy');

-- 3. El IVA atrasado.
select is(array[pg_temp.punto('bill_due', '{"bill": {"on": "2026-12-16", "kind": "vat"}}'), pg_temp.punto('bill_due', '{"bill": {"on": "2026-12-12", "kind": "vat"}}'),
                pg_temp.punto('bill_due', '{"bill": {"on": "2026-12-20", "kind": "vat"}}')], array[45, 45, 18], 'atrasado pesa como el que vence hoy; el de la otra semana, no');

-- 4. Lo que alguien dejó.
select is(array[pg_temp.razones('price_review', '{"gain": 9000, "assignee": {"user_id": "5e820000-0000-4000-8000-000000000093"}}'),
                pg_temp.razones('price_review', '{"gain": 9000, "assignee": {"user_id": "5e820000-0000-4000-8000-000000000093", "always": true}}'),
                pg_temp.razones('price_review', '{"gain": 9000, "assignee": {"user_id": "5e820000-0000-4000-8000-000000000091"}}'),
                pg_temp.razones('price_review', '{"gain": 9000, "left": {"name": "Marta", "for_day": "2026-12-15"}}')],
  array['assigned gain', 'gain', 'gain', 'gain left'], 'suma lo que le dejaron hoy y lo que quedó de otro turno; no el responsable de siempre ni lo de otra persona');
select ok(pg_temp.punto('price_review', '{"gain": 9000, "assignee": {"user_id": "5e820000-0000-4000-8000-000000000093"}}', 0, 'calm')
        < pg_temp.punto('chat_reply', '{"chat": {"at": "2026-12-16 17:59+00", "text": "¿tienen cámaras?"}}'), 'dejársela no la pone sobre un cliente que recién preguntó');

-- 5. Quien manda desde lejos y quien manda en el mesón.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e820000-0000-4000-8000-000000000001', 'Taller Lejos', 'lejos@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e820000-0000-4000-8000-000000000093', 'beto-lejos@example.invalid'), ('5e820000-0000-4000-8000-000000000095', 'dora-lejos@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e820000-0000-4000-8000-00000000009%';
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  ('5e820000-0000-4000-8000-000000000083', '5e820000-0000-4000-8000-000000000001', 'Beto', 'Banco'),
  ('5e820000-0000-4000-8000-000000000085', '5e820000-0000-4000-8000-000000000001', 'Dora', 'Dueña');
set local session_replication_role = origin;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  ('5e820000-0000-4000-8000-000000000093', '5e820000-0000-4000-8000-000000000001', 'mechanic', '{}', true, '5e820000-0000-4000-8000-000000000083'),
  ('5e820000-0000-4000-8000-000000000095', '5e820000-0000-4000-8000-000000000001', 'admin', '{}', true, '5e820000-0000-4000-8000-000000000085');
insert into public.company_settings (tenant_id, key, value) values ('5e820000-0000-4000-8000-000000000001', 'agent_today_owner', '5e820000-0000-4000-8000-000000000095');
create function pg_temp.pesos(p_actor text) returns text language sql as $$
  select string_agg(r.value#>>'{weight,score}', ' ' order by r.value->>'key')
    from jsonb_array_elements(public.agent_today_weights_internal('5e820000-0000-4000-8000-000000000001', p_actor::uuid, '2026-12-16 18:00+00', '[
      {"item_key": "job:a:job_quote", "kind": "job_quote", "grp": "first", "audience": "shop", "rank": 30, "data": {"job": {"since": "2026-12-14 18:00+00", "total": 1000}}},
      {"item_key": "job:b:job_workshop", "kind": "job_workshop", "grp": "workshop", "audience": "shop", "rank": 20, "data": {"job": {"since": "2026-12-11 18:00+00", "total": 1000, "stage": "taller"}}}]')->'rows') r $$;
select is(pg_temp.pesos('5e820000-0000-4000-8000-000000000095'), '34 29', 'nadie marca su entrada: puede ser quien manda la que repara');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  ('5e820000-0000-4000-8000-000000000001', '5e820000-0000-4000-8000-000000000083', '2026-12-16 13:30+00', null, 'ongoing');
select is(pg_temp.pesos('5e820000-0000-4000-8000-000000000095'), '34 18', 'otro marca y ella no: reparar le pesa la mitad, mandar un presupuesto no');
select is(pg_temp.pesos('5e820000-0000-4000-8000-000000000093'), '42 36', 'a quien está en el taller, entero');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  ('5e820000-0000-4000-8000-000000000001', '5e820000-0000-4000-8000-000000000085', '2026-12-10 13:30+00', '2026-12-10 20:00+00', 'completed');
select is(pg_temp.pesos('5e820000-0000-4000-8000-000000000095'), '34 29', 'fue a trabajar esta semana: también repara');

select * from finish();
rollback;
