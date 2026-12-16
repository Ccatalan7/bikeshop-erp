-- La semana que terminó, en «Hoy» (20261217010000). Todo sintético: la semana
-- del 7 al 13 de diciembre de 2026, con el martes 8 feriado, mirada el
-- miércoles 16. El taller abre 47,5 horas; con el feriado, 39.
begin;
select no_plan();

insert into public.chile_public_holidays (holiday_date, name, source) values ('2026-12-08', 'Inmaculada Concepción', 'prueba')
on conflict (holiday_date) do nothing;
insert into public.tenants (id, shop_name, timezone) values
  ('5e3a0000-0000-4000-8000-000000000001', 'Taller Uno', 'America/Santiago'),
  ('5e3a0000-0000-4000-8000-000000000002', 'Taller Dos', 'America/Santiago');
insert into public.website_settings (tenant_id, key, value)
select '5e3a0000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', case d when 6 then '1530' else '1900' end)) order by d))::text
  from generate_series(1, 6) d;

set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select v.id::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v.mail, '', now(), now(), now(), '{}', '{}'
  from (values ('5e3a0000-0000-4000-8000-000000000091', 'duena-semana@example.invalid'), ('5e3a0000-0000-4000-8000-000000000092', 'mecanico-semana@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e3a0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e3a0000-0000-4000-8000-000000000091', '5e3a0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e3a0000-0000-4000-8000-000000000092', '5e3a0000-0000-4000-8000-000000000001', 'mechanic', '{}', true);
insert into public.company_settings (tenant_id, key, value) values ('5e3a0000-0000-4000-8000-000000000001', 'agent_today_owner', '5e3a0000-0000-4000-8000-000000000091');
insert into public.customers (id, tenant_id, name, is_active) values
  ('5e3a0000-0000-4000-8000-000000000011', '5e3a0000-0000-4000-8000-000000000001', 'Ana Semana', true),
  ('5e3a0000-0000-4000-8000-000000000012', '5e3a0000-0000-4000-8000-000000000001', 'Test Cliente', true);

create function pg_temp.lunes(p_n integer) returns timestamptz language sql immutable as $f$ select (date '2026-12-07' - 7 * p_n)::timestamp at time zone 'America/Santiago' $f$;
-- Ocho semanas normales: 475.000 (10.000 por hora) y diez trabajos que entran
-- y se entregan; la última, 312.000, siete que entran y tres que se entregan.
insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, amount, date, deleted_at)
select '5e3a0000-0000-4000-8000-000000000001'::uuid, gen_random_uuid(), gen_random_uuid(), case n when 0 then 312000 else 475000 end, pg_temp.lunes(n) + interval '3 days 12 hours', null
  from generate_series(0, 8) n
union all
-- Anulado, del vecino, del domingo 23:59 y del lunes siguiente a las 00:00.
select '5e3a0000-0000-4000-8000-000000000001'::uuid, gen_random_uuid(), gen_random_uuid(), 999000, pg_temp.lunes(0) + interval '2 days', now()
union all
select '5e3a0000-0000-4000-8000-000000000002'::uuid, gen_random_uuid(), gen_random_uuid(), 999000, pg_temp.lunes(0) + interval '2 days', null
union all
select '5e3a0000-0000-4000-8000-000000000001'::uuid, gen_random_uuid(), gen_random_uuid(), 1000, pg_temp.lunes(-1) - interval '1 minute', null
union all
select '5e3a0000-0000-4000-8000-000000000001'::uuid, gen_random_uuid(), gen_random_uuid(), 70000, pg_temp.lunes(-1), null;
insert into public.mechanic_jobs (tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, client_request, arrival_date, delivered_at)
select '5e3a0000-0000-4000-8000-000000000001'::uuid, '5e3a0000-0000-4000-8000-000000000011'::uuid, 'PG-S' || n || '-' || k, 'service', 'service', 'bike', 'Mantención',
       pg_temp.lunes(n) + interval '1 day 12 hours', case when n > 0 or k <= 3 then pg_temp.lunes(n) + interval '4 days 12 hours' end
  from generate_series(0, 8) n cross join generate_series(1, case n when 0 then 7 else 10 end) k
union all
select '5e3a0000-0000-4000-8000-000000000001'::uuid, '5e3a0000-0000-4000-8000-000000000012'::uuid, 'PG-SP', 'service', 'service', 'bike', 'Mantención', pg_temp.lunes(0) + interval '1 day 12 hours', null;
-- La web se mide hace seis semanas; el Instagram, desde la última.
insert into public.web_presence_traffic_daily (tenant_id, day, scope, channel, sessions)
select '5e3a0000-0000-4000-8000-000000000001'::uuid, date '2026-12-07' - 7 * n + d, s, 'Organic Search', case s when 'chile' then case n when 0 then 20 else 10 end else 500 end
  from generate_series(0, 5) n cross join generate_series(0, 6) d cross join (values ('chile'), ('sitio')) x(s);
insert into public.web_presence_events_daily (tenant_id, day, scope, event_name, event_count) values
  ('5e3a0000-0000-4000-8000-000000000001', '2026-12-09', 'chile', 'contact', 6), ('5e3a0000-0000-4000-8000-000000000001', '2026-12-09', 'chile', 'view_item', 80);
insert into public.web_presence_instagram_media (tenant_id, media_id, kind, published_at, removed_at) values
  ('5e3a0000-0000-4000-8000-000000000001', 'archive-2026-08-21-1', 'story', '2026-08-21 12:00-03', null),
  ('5e3a0000-0000-4000-8000-000000000001', '9001', 'story', '2026-12-08 12:00-03', null),
  ('5e3a0000-0000-4000-8000-000000000001', '9002', 'story', '2026-12-10 12:00-03', now()),
  ('5e3a0000-0000-4000-8000-000000000001', '9003', 'post', '2026-12-11 12:00-03', null),
  ('5e3a0000-0000-4000-8000-000000000001', '9004', 'post', '2026-11-11 12:00-03', null);
insert into public.web_presence_instagram_daily (tenant_id, day, followers, posts) values
  ('5e3a0000-0000-4000-8000-000000000001', '2026-12-05', 1200, 80), ('5e3a0000-0000-4000-8000-000000000001', '2026-12-12', 1208, 82), ('5e3a0000-0000-4000-8000-000000000001', '2026-12-11', 1207, 82);
set local session_replication_role = origin;

-- 1. Las semanas.
select is(public.refresh_week_review_internal('5e3a0000-0000-4000-8000-000000000001', 10, '2026-12-16 12:00-03'), 10, 'recalcula diez semanas');
select is(public.refresh_week_review_internal('5e3a0000-0000-4000-8000-000000000001', 10, '2026-12-16 12:05-03'), 10, 'dos veces da lo mismo');
select is((select string_agg(concat_ws(' ', to_char(r.week_start, 'DD-MM'), r.open_hours::numeric(6, 1), r.collected::integer, r.arrived, r.delivered,
                    coalesce(r.web_visits::text, '-'), coalesce(r.web_contacts::text, '-'), coalesce(r.instagram_published::text, '-'), coalesce(r.instagram_followers::text, '-')), ' | ' order by r.week_start desc)
             from public.week_reviews r where r.week_start in ('2026-12-14', '2026-12-07', '2026-11-30', '2026-10-26') and r.tenant_id = '5e3a0000-0000-4000-8000-000000000001'),
  '14-12 47.5 70000 0 0 0 0 0 - | 07-12 39.0 313000 7 3 140 6 2 1208 | 30-11 47.5 475000 10 10 70 0 - 1200 | 26-10 47.5 475000 10 10 - - - -',
  'sin lo anulado, lo del vecino ni las pruebas; lo que no se medía va sin cifra');

-- 2. La fila.
create function pg_temp.fila() returns jsonb language sql as $f$
  select data->'week' from public.agent_today_week_internal('5e3a0000-0000-4000-8000-000000000001', null, '2026-12-16 12:00-03')
$f$;
select is((select concat_ws(' ', w.item_key, w.kind, w.grp, w.audience) from public.agent_today_week_internal('5e3a0000-0000-4000-8000-000000000001', null, '2026-12-16 12:00-03') w),
  'week:2026-12-07 week_review calm owner', 'una fila, para quien manda');
select is(concat_ws(' ', pg_temp.fila()->>'from', pg_temp.fila()->>'to', pg_temp.fila()->>'holidays'), '2026-12-07 2026-12-13 1', 'de lunes a domingo, con su feriado');
select is((select string_agg(concat_ws(' ', l->>'key', l->>'now', 'de', coalesce(l->>'usual', '-'), l->>'change', jsonb_array_length(l->'weeks')), ' | ' order by n)
             from jsonb_array_elements(pg_temp.fila()->'lines') with ordinality x(l, n)),
  'collected 313000 de 390000 9 | arrived 7 de 8 9 | delivered 3 de 8 9 | web_visits 140 de 70 9 | web_contacts 6 de 0 9 | instagram_published 2 de - 9 | instagram_followers 1208 de - 8 9',
  'lo normal se cuenta por hora abierta; sin cuatro semanas no hay normal');
select is(public.agent_today_line_internal('week_review', jsonb_build_object('week', pg_temp.fila()), '2026-12-16 12:00-03', 'America/Santiago'),
  'La semana pasada · $313.000 cobrado (normal $390.000) · 7 trabajos entraron (normal 8) · 3 se entregaron (normal 8) · 140 visitas a la web (normal 70) · 6 escribieron desde la web (normal 0) · 2 publicado en Instagram · 1208 seguidores',
  'el asistente la lee entera');
select is((select count(*)::integer from public.agent_today_week_internal('5e3a0000-0000-4000-8000-000000000001', null, '2026-12-28 12:00-03')), 0, 'sin la semana calculada no hay fila');
select is((select count(*)::integer from public.agent_today_week_internal('5e3a0000-0000-4000-8000-000000000002', null, '2026-12-16 12:00-03')), 0, 'ni para un taller sin cifras');

-- 3. Quién la ve.
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_list_internal('5e3a0000-0000-4000-8000-000000000001', '5e3a0000-0000-4000-8000-000000000091', '2026-12-16 12:00-03')) n
            where n->>'kind' = 'week_review'), 1, 'entra a la lista del día');
create function pg_temp.entra(p_sub text) returns void language sql as $f$
  select set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p_sub, true);
$f$;
grant execute on function pg_temp.entra(text) to authenticated;
set local role authenticated;
select pg_temp.entra('5e3a0000-0000-4000-8000-000000000091');
select throws_ok($$select * from public.week_reviews$$, '42501', null, 'la tabla trae plata: nadie la lee directo');
select throws_ok($$select public.refresh_week_reviews_all_internal()$$, '42501', null, 'ni la recalcula');
select pg_temp.entra('5e3a0000-0000-4000-8000-000000000092');
select is((select count(*)::integer from jsonb_path_query(public.agent_today_v1(), '$.** ? (@.kind == "week_review")')), 0, 'quien repara no la ve');
reset role;

-- 4. La pasada de la mañana.
select cmp_ok(public.refresh_week_reviews_all_internal(), '>=', 1, 'recorre los talleres con alguien que manda');

select * from finish();
rollback;
