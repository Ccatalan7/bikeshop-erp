begin;

select no_plan();

-- Reportes del sitio (20261205143700): el paso a paso hasta la compra, las
-- páginas de entrada y lo que se lee en las consolas, por tienda y sólo de
-- lectura para la app.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, subdomain, owner_email, timezone, is_active)
values ('e7c00000-0000-4000-8000-000000000001', 'Tienda con reportes', 'reportes-uno',
  'reportes@example.invalid', 'America/Santiago', true),
       ('e7c00000-0000-4000-8000-000000000002', 'Otra tienda', 'reportes-dos',
  'otra-reportes@example.invalid', 'America/Santiago', true);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('e7c00000-0000-4000-8000-000000000090', 'authenticated', 'authenticated',
   'reportes-admin@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', 'e7c00000-0000-4000-8000-000000000001'), now(), now());

insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('e7c00000-0000-4000-8000-000000000090', 'e7c00000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb, true);

insert into public.web_presence_funnel
  (tenant_id, scope, period_days, window_kind, event_name, from_day, to_day, users, events)
values
  ('e7c00000-0000-4000-8000-000000000001', 'chile', 28, 'actual', 'add_to_cart',
   date '2026-11-07', date '2026-12-04', 14, 18),
  ('e7c00000-0000-4000-8000-000000000002', 'chile', 28, 'actual', 'add_to_cart',
   date '2026-11-07', date '2026-12-04', 99, 99);

insert into public.web_presence_landing_daily
  (tenant_id, day, scope, channel, landing_page, sessions)
values
  ('e7c00000-0000-4000-8000-000000000001', date '2026-12-01', 'chile', 'AI Assistant', '/guias/frenos', 3),
  ('e7c00000-0000-4000-8000-000000000002', date '2026-12-01', 'chile', 'AI Assistant', '/ajeno', 9);

set local session_replication_role = origin;

-- La revisión guarda lo que leyó; repetirla el mismo día reemplaza, no suma.
select is(
  public.web_presence_record_readings_v1('reportes-uno', date '2026-12-05', $json$[
    {"source":"merchant","key":"estado","label":"Cuenta suspendida","detail":"Sin más revisiones","tone":"danger"},
    {"source":"merchant","key":"productos","label":"Productos enviados","figure":"44"},
    {"source":"search_console","key":"velocidad","label":"Velocidad en celular","detail":"120 rápidas · 0 lentas","tone":"ok"}
  ]$json$::jsonb),
  3, 'la revisión guarda sus tres lecturas');

select is(
  public.web_presence_record_readings_v1('reportes-uno', date '2026-12-05', $json$[
    {"source":"merchant","key":"productos","label":"Productos enviados","figure":"45","change_pct":2.3}
  ]$json$::jsonb),
  1, 'una lectura repetida del mismo día se guarda de nuevo');

select results_eq($$
  select source, key, figure, change_pct
    from public.web_presence_readings
   where tenant_id = 'e7c00000-0000-4000-8000-000000000001'
   order by source, key
$$, $$ values ('merchant'::text, 'productos'::text, '45'::text, 2.3::numeric),
              ('search_console'::text, 'velocidad'::text, null::text, null::numeric) $$,
  'repetir Merchant borra lo que ya no dijo y deja intacta la consola');

select throws_ok($$
  select public.web_presence_record_readings_v1('reportes-uno', date '2026-12-05',
    '[{"source":"merchant","key":"x","label":"X","tone":"rojo"}]'::jsonb)
$$, '23514', null, 'un tono fuera de la lista se rechaza');

select throws_ok($$
  select public.web_presence_record_readings_v1('no-existe', date '2026-12-05',
    '[{"source":"merchant","key":"x","label":"X"}]'::jsonb)
$$, 'P0002', 'web_presence_readings_unknown_tenant', 'una tienda que no existe se rechaza');

select throws_ok($$
  select public.web_presence_record_readings_v1('reportes-uno', date '2026-12-05', '[]'::jsonb)
$$, '22023', 'web_presence_readings_invalid', 'una lectura vacía se rechaza');

select public.web_presence_record_readings_v1('reportes-dos', date '2026-12-05', $json$[
  {"source":"merchant","key":"productos","label":"Productos enviados","figure":"999"}
]$json$::jsonb);

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'e7c00000-0000-4000-8000-000000000090', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'e7c00000-0000-4000-8000-000000000090', true);
set local role authenticated;

select results_eq($$ select users from public.web_presence_funnel $$,
  $$ values (14) $$, 'cada tienda ve sólo su paso a paso');
select results_eq($$ select landing_page from public.web_presence_landing_daily $$,
  $$ values ('/guias/frenos'::text) $$, 'cada tienda ve sólo sus páginas de entrada');
select results_eq($$ select figure from public.web_presence_readings where key = 'productos' $$,
  $$ values ('45'::text) $$, 'cada tienda ve sólo sus lecturas');

select throws_ok($$
  insert into public.web_presence_readings (tenant_id, day, source, key, label)
  values ('e7c00000-0000-4000-8000-000000000001', date '2026-12-06', 'merchant', 'x', 'X')
$$, '42501', null, 'la app no escribe lecturas');

select throws_ok($$
  select public.web_presence_record_readings_v1('reportes-uno', date '2026-12-06',
    '[{"source":"merchant","key":"x","label":"X"}]'::jsonb)
$$, '42501', null, 'la app no llama a la función de las lecturas');

reset role;

select * from finish();
rollback;
