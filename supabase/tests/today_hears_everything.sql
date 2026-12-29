begin;
select no_plan();

-- «Hoy» se entera de todo lo que la cambia y dice quién tiene abierta cada cosa (20261231004000 y 20261231010000).
-- Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 1. Lo que mueve la lista, avisa: un disparador por sentencia, con el id y nada más.
select is((select string_agg(e.tabla || ' ' || e.evento, ', ' order by e.tabla, e.evento)
     from (values ('agent_today_marks', 'insert'), ('chat_review_actions', 'insert'), ('chat_review_actions', 'update'), ('customer_visits', 'insert'),
                  ('customer_visits', 'update'), ('supplier_orders', 'insert'), ('supplier_orders', 'update'), ('supply_needs', 'insert'), ('supply_needs', 'update'),
                  ('supply_need_links', 'insert'), ('supply_need_links', 'update'), ('customer_quotes', 'insert'), ('customer_quotes', 'update'), ('stock_counts', 'insert')) e(tabla, evento)
    where not exists (select 1 from pg_trigger t
                       where t.tgrelid = ('public.' || e.tabla)::regclass and t.tgname = 'table_changes_broadcast_' || e.evento and t.tgenabled = 'O'
                         and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure and t.tgtype & 1 = 0 and t.tgnargs = 0 and t.tgnewtable = 'changed_rows')),
  null, 'las ocho que faltaban avisan');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
             from unnest(array['agent_today_person_internal(uuid, uuid, timestamptz)', 'agent_today_doing_internal(uuid, uuid, timestamptz)', 'agent_today_marks_v1(timestamptz)']) f
            cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'agent_today_marks_v1(timestamptz): authenticated', 'de afuera, el equipo pregunta sólo quién tiene qué');

-- 2. Un taller con dos personas que marcan y una cuenta que comparten.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e800000-0000-4000-8000-000000000001', 'Taller Al Día', 'aldia@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e800000-0000-4000-8000-000000000091', 'marta-aldia@example.invalid'), ('5e800000-0000-4000-8000-000000000093', 'beto-aldia@example.invalid'),
               ('5e800000-0000-4000-8000-000000000094', 'meson-aldia@example.invalid'), ('5e800000-0000-4000-8000-000000000095', 'duena-aldia@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e800000-0000-4000-8000-00000000009%';
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  ('5e800000-0000-4000-8000-000000000081', '5e800000-0000-4000-8000-000000000001', 'Marta Inés', 'Mesón'),
  ('5e800000-0000-4000-8000-000000000083', '5e800000-0000-4000-8000-000000000001', 'Beto', 'Banco'),
  ('5e800000-0000-4000-8000-000000000085', '5e800000-0000-4000-8000-000000000001', 'Dora', 'Dueña');
set local session_replication_role = origin;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  ('5e800000-0000-4000-8000-000000000091', '5e800000-0000-4000-8000-000000000001', 'admin', '{}', true, '5e800000-0000-4000-8000-000000000081'),
  ('5e800000-0000-4000-8000-000000000093', '5e800000-0000-4000-8000-000000000001', 'mechanic', '{}', true, '5e800000-0000-4000-8000-000000000083'),
  ('5e800000-0000-4000-8000-000000000094', '5e800000-0000-4000-8000-000000000001', 'admin', '{}', true, null),
  ('5e800000-0000-4000-8000-000000000095', '5e800000-0000-4000-8000-000000000001', 'admin', '{}', true, '5e800000-0000-4000-8000-000000000085');
insert into public.company_settings (tenant_id, key, value) values ('5e800000-0000-4000-8000-000000000001', 'stock_count_daily', 'off');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  ('5e800000-0000-4000-8000-000000000001', '5e800000-0000-4000-8000-000000000081', now() - interval '5 hours', now() - interval '1 hour', 'completed'),
  ('5e800000-0000-4000-8000-000000000001', '5e800000-0000-4000-8000-000000000083', now() - interval '4 hours', null, 'ongoing');
select is((select string_agg(coalesce(public.agent_today_person_internal('5e800000-0000-4000-8000-000000000001', v.id::uuid, now()), 'nadie'), ' ' order by v.n)
             from (values (1, '5e800000-0000-4000-8000-000000000093'), (2, '5e800000-0000-4000-8000-000000000091'), (3, '5e800000-0000-4000-8000-000000000094'),
                          (4, '5e800000-0000-4000-8000-000000000095')) v(n, id)),
  'Beto Beto nadie Dora', 'Marta ya se fue: con su cuenta abierta está Beto; quien nunca marca es quien dice su cuenta; una cuenta sin persona no dice un nombre');

insert into public.smart_tasks (id, tenant_id, title, status, priority, due_date, created_by, visibility, created_at) values
  ('5e800000-0000-4000-8000-000000000501', '5e800000-0000-4000-8000-000000000001', 'Llamar al proveedor', 'pending', 'high', null, '5e800000-0000-4000-8000-000000000091', 'team', now() - interval '1 day');
create function pg_temp.soy(p_actor text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub": "%s", "role": "authenticated"}', p_actor), true), set_config('request.jwt.claim.sub', p_actor, true) $$;
create function pg_temp.veo(p_actor text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(p_actor);
  return (select i.value->'doing' from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value->>'kind' = 'task');
end $$;
select is(pg_temp.veo('5e800000-0000-4000-8000-000000000095'), null, 'nadie la ha tocado');
select pg_temp.soy('5e800000-0000-4000-8000-000000000093');
select is(public.agent_today_mark_v1('task:5e800000-0000-4000-8000-000000000501', 'task', 'opened')->>'decision', 'opened', 'abrirla se anota');
-- La pregunta corta dice lo mismo que la lista, sin leerla.
create function pg_temp.tienen(p_actor text, p_since timestamptz) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(p_actor);
  return public.agent_today_marks_v1(p_since) - 'now';
end $$;
select is(pg_temp.tienen('5e800000-0000-4000-8000-000000000095', now() - interval '1 minute') #- '{doing,task:5e800000-0000-4000-8000-000000000501,since}',
  '{"decided": false, "doing": {"task:5e800000-0000-4000-8000-000000000501": {"name": "Beto", "user_id": "5e800000-0000-4000-8000-000000000093"}}}'::jsonb,
  'abrirla no es decidir: se sabe quién la tiene y la lista no se relee');
select is(pg_temp.tienen('5e800000-0000-4000-8000-000000000093', now() - interval '1 minute'), '{"decided": false, "doing": {}}'::jsonb, 'la propia no se dice');
select is(pg_temp.veo('5e800000-0000-4000-8000-000000000095') - 'since', '{"name": "Beto", "user_id": "5e800000-0000-4000-8000-000000000093"}'::jsonb, 'la otra persona ve quién la abrió');
select is(pg_temp.veo('5e800000-0000-4000-8000-000000000093'), null, 'a quien la abrió no se le dice');
select ok(exists (select 1 from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value->>'kind' = 'task'), 'y sigue en su lista');

-- Desde cuándo: el primer toque de la tanda; a los quince minutos se va sola.
update public.agent_today_marks set created_at = now() - interval '9 minutes' where tenant_id = '5e800000-0000-4000-8000-000000000001';
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values
  ('5e800000-0000-4000-8000-000000000001', 'task:5e800000-0000-4000-8000-000000000501', 'task', 'acted', '5e800000-0000-4000-8000-000000000093', now() - interval '2 minutes');
select is((pg_temp.veo('5e800000-0000-4000-8000-000000000095')->>'since')::timestamptz, now() - interval '9 minutes', 'cuenta desde que la abrió, no desde el último toque');
select is(public.agent_today_rows_internal('5e800000-0000-4000-8000-000000000001', '5e800000-0000-4000-8000-000000000095', now() + interval '20 minutes') #> '{0,data,doing}', null,
  'pasados quince minutos ya no lo dice');

-- Si la deja para después, no la tiene nadie. Y abrirla no es una decisión: no la trae de vuelta.
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, until, actor, created_at) values
  ('5e800000-0000-4000-8000-000000000001', 'task:5e800000-0000-4000-8000-000000000501', 'task', 'later', now() + interval '1 day', '5e800000-0000-4000-8000-000000000093', now() - interval '1 minute');
select is((select row(r.value#>'{data,doing}', r.value->>'later_until' is not null)::text
             from jsonb_array_elements(public.agent_today_rows_internal('5e800000-0000-4000-8000-000000000001', '5e800000-0000-4000-8000-000000000095', now())) r where r.value->>'kind' = 'task'),
  '(,t)', 'la dejó para después');
select is(array[pg_temp.tienen('5e800000-0000-4000-8000-000000000095', now() - interval '3 minutes'), pg_temp.tienen('5e800000-0000-4000-8000-000000000095', now()),
                pg_temp.tienen('5e800000-0000-4000-8000-000000000095', null)],
  array['{"decided": true, "doing": {}}', '{"decided": false, "doing": {}}', '{"decided": false, "doing": {}}']::jsonb[],
  'alguien decidió desde la última lectura: se relee; si la lectura fue después, no');
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values
  ('5e800000-0000-4000-8000-000000000001', 'task:5e800000-0000-4000-8000-000000000501', 'task', 'opened', '5e800000-0000-4000-8000-000000000095', now());
select ok((select r.value->>'later_until' is not null
             from jsonb_array_elements(public.agent_today_rows_internal('5e800000-0000-4000-8000-000000000001', '5e800000-0000-4000-8000-000000000095', now())) r where r.value->>'kind' = 'task'),
  'mirarla no deshace el «Después» de otro');

-- Lo de un taller no se ve desde otro, y sin cuenta de un taller no se pregunta.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e800000-0000-4000-8000-000000000002', 'Taller Vecino Al Día', 'vecino-aldia@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5e800000-0000-4000-8000-000000000099', 'authenticated', 'authenticated', 'nora-aldia@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '5e800000-0000-4000-8000-000000000099';
select pg_temp.soy('5e800000-0000-4000-8000-000000000099');
select throws_ok('select public.agent_today_marks_v1(now())', '42501', 'agent_today_forbidden', 'una cuenta sin taller no pregunta');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e800000-0000-4000-8000-000000000099', '5e800000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values
  ('5e800000-0000-4000-8000-000000000001', 'task:5e800000-0000-4000-8000-000000000501', 'task', 'opened', '5e800000-0000-4000-8000-000000000093', now());
select is(pg_temp.tienen('5e800000-0000-4000-8000-000000000099', now() - interval '1 hour'), '{"decided": false, "doing": {}}'::jsonb, 'en el taller de al lado no hay nada');
select pg_temp.soy('5e800000-0000-4000-8000-000000000093');

-- Abrirla todos los días sin hacerla no cuenta como tocada.
insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, first_seen_at)
select '5e800000-0000-4000-8000-000000000001', public.tenant_business_date('5e800000-0000-4000-8000-000000000001') - d, 'job:x:job_quote', 'job_quote', 'shop', now() - make_interval(days => d)
  from generate_series(1, 4) d;
insert into public.website_settings (tenant_id, key, value)
select '5e800000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text from generate_series(0, 6) d on conflict do nothing;
delete from public.workshop_calendar_days where tenant_id = '5e800000-0000-4000-8000-000000000001';
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values
  ('5e800000-0000-4000-8000-000000000001', 'job:x:job_quote', 'job_quote', 'opened', '5e800000-0000-4000-8000-000000000093', now() - interval '1 day');
select is(public.agent_today_shown_internal('5e800000-0000-4000-8000-000000000001', public.tenant_business_date('5e800000-0000-4000-8000-000000000001'), now())->>'job:x:job_quote', '4',
  'cuatro días a la vista, abierta ayer y sin hacer');

select * from finish();
rollback;
