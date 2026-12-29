begin;
select no_plan();

-- Lo que nadie hace sale de «Hoy» o descansa, y nada se pierde (20261231016000). Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('5e840000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.a_las(p_day text, p_time text default '12:00') returns timestamptz language sql immutable as $$
  select (p_day || ' ' || p_time)::timestamp at time zone 'America/Santiago' $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Calmo', 'calmo@example.invalid', 'America/Santiago', true), (pg_temp.id(2), 'Taller Ajeno', 'ajeno@example.invalid', 'America/Santiago', true);
delete from public.workshop_calendar_days where tenant_id in (pg_temp.id(1), pg_temp.id(2));
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(v.n), 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values (91, 'marta-calma@example.invalid'), (92, 'dora-calma@example.invalid')) v(n, mail);
delete from public.user_profiles where user_id in (pg_temp.id(91), pg_temp.id(92));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(91), pg_temp.id(1), 'cashier', '{"accounting": true}', true), (pg_temp.id(92), pg_temp.id(1), 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'agent_today_weight_mode', 'on'), (pg_temp.id(1), 'agent_today_owner', pg_temp.id(92)::text), (pg_temp.id(1), 'agent_today_quiet_mode', 'on');
-- De lunes a sábado, de 10:30 a 19:00.
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text from generate_series(1, 6) d on conflict do nothing;

create function pg_temp.filas(p_caja text default 'calm', p_descuadre integer default 0) returns jsonb language sql immutable as $$
  select jsonb_agg(jsonb_build_object('item_key', v.k, 'kind', v.kind, 'grp', v.grp, 'audience', v.audience, 'rank', v.rank, 'data', v.data::jsonb))
    from (values ('chat:1', 'chat_reply', 'first', 'shop', 1, '{"chat": {"text": "¿Está lista mi bici?", "at": "2026-12-16T14:00:00Z"}}'),
                 ('tasks:old:2026-12', 'tasks_old', 'calm', 'shop', 80, '{"count": 4}'),
                 ('stock:short:2026-W51', 'stock_short', 'calm', 'shop', 44, '{"count": 9}'),
                 ('stock:check:2026-W51', 'stock_check', 'calm', 'shop', 42, '{"count": 5}'),
                 ('count:1', 'stock_count', 'calm', 'shop', 43, '{"count": 3}'),
                 ('cash:2026-12-16', 'cash_count', p_caja, 'shop', 50, jsonb_build_object('cash', jsonb_build_object('days', 9, 'last_difference', p_descuadre))::text),
                 ('prices:1', 'price_review', 'calm', 'owner', 6, '{"count": 2, "gain": 1000}'),
                 ('week:2026-12-07', 'week_review', 'calm', 'owner', 7, '{"week": {"from": "2026-12-07", "to": "2026-12-13", "lines": [{"key": "arrived", "now": 6, "usual": 5}]}}'),
                 ('month:2026-11', 'month_review', 'calm', 'owner', 6, '{"month": {"month": "2026-11", "title": "Noviembre", "result": 1}}')) v(k, kind, grp, audience, rank, data) $$;
-- Lo que queda a la vista, por persona y momento. Qué le llega a cada quien se decide con su sesión.
create function pg_temp.ve(p_who integer, p_at timestamptz, p_rows jsonb default pg_temp.filas()) returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(p_who))::text, true), set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  select string_agg(r.value->>'kind', ' ' order by r.value->>'kind') into v
    from jsonb_array_elements(public.agent_today_arranged_internal(p_rows, public.agent_today_weights_internal(pg_temp.id(1), pg_temp.id(p_who), p_at, p_rows))) r
   where r.value->>'kind' <> 'chat_reply';
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  return v;
end $$;
create function pg_temp.vista(p_kind text, p_desde text, p_hasta text, p_taller integer default 1) returns void language sql as $$
  insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot, first_seen_at)
  select pg_temp.id(p_taller), d::date, p_kind || ':x', p_kind, 'shop', '{}', d from generate_series(p_desde::timestamptz, p_hasta::timestamptz, '1 day') d $$;

-- 1. Miércoles 16, nada visto antes. Sale lo que es algo que hacer; el aviso y el resumen, no.
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16')), 'stock_check stock_count', 'en el taller: ni tareas antiguas, ni lo que se acaba, ni la caja al mediodía');
select is(pg_temp.ve(92, pg_temp.a_las('2026-12-16')), 'price_review stock_check stock_count', 'a quien manda, además los precios; no el mes ni la semana');

-- 2. La caja: al cerrar siempre; antes, sólo si quedó descuadrada.
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16', '18:20'), pg_temp.filas('first')), 'cash_count stock_check stock_count', 'al cerrar sale');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16'), pg_temp.filas('calm', -9000)), 'cash_count stock_check stock_count', 'faltó plata y nadie dijo por qué: sale antes');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16'), pg_temp.filas('calm', 9000)), 'cash_count stock_check stock_count', 'sobró: también');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16'), pg_temp.filas('calm', -500)), 'stock_check stock_count', 'unas monedas no son un descuadre');

-- 3. Tres días sí y siete no, mientras nadie la toque.
select pg_temp.vista('stock_check', '2026-12-14', '2026-12-15');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16')), 'stock_check stock_count', 'tercer día: todavía sale');
select pg_temp.vista('stock_check', '2026-12-16', '2026-12-16');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-17')), 'stock_count', 'al cuarto descansa; contar la bodega no, que sí se hace');
select is(array[pg_temp.ve(91, pg_temp.a_las('2026-12-23')), pg_temp.ve(91, pg_temp.a_las('2026-12-24')), pg_temp.ve(91, pg_temp.a_las('2026-12-26')), pg_temp.ve(91, pg_temp.a_las('2026-12-28'))],
  array['stock_count', 'stock_check stock_count', 'stock_check stock_count', 'stock_count'], 'vuelve a los diez días, otros tres');
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values (pg_temp.id(1), 'stock:check:2026-W51', 'stock_check', 'opened', pg_temp.id(91), pg_temp.a_las('2026-12-16', '15:00'));
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-17')), 'stock_check stock_count', 'alguien la abrió: la cuenta parte de nuevo');
delete from public.agent_today_marks where tenant_id = pg_temp.id(1);
update public.agent_today_items set outcome = 'done', gone_at = pg_temp.a_las('2026-12-16', '16:00') where tenant_id = pg_temp.id(1) and day = '2026-12-16';
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-17')), 'stock_check stock_count', 'o la hizo');
delete from public.agent_today_items where tenant_id = pg_temp.id(1);
select pg_temp.vista('stock_check', '2026-12-10', '2026-12-16', 2);
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-17')), 'stock_check stock_count', 'lo que pasó en otro taller no cuenta');
select pg_temp.vista('cash_count', '2026-12-11', '2026-12-15');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16'), pg_temp.filas('calm', -9000)), 'stock_check stock_count', 'el descuadre que nadie mira también descansa');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16', '18:20'), pg_temp.filas('first', -9000)), 'cash_count stock_check stock_count', 'pero al cerrar sale igual');
delete from public.agent_today_items where tenant_id = pg_temp.id(1);

-- 4. La semana que pasó, el primer día que se abre.
select is(pg_temp.ve(92, pg_temp.a_las('2026-12-14')), 'price_review stock_check stock_count week_review', 'el lunes, a quien manda');
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-14')), 'stock_check stock_count', 'a nadie más');
select is(pg_temp.ve(92, pg_temp.a_las('2026-12-15')), 'price_review stock_check stock_count', 'el martes ya no');
insert into public.workshop_calendar_days (tenant_id, day, closed, name, origin) values (pg_temp.id(1), '2026-12-14', true, 'Feriado de prueba', 'workshop');
select is(pg_temp.ve(92, pg_temp.a_las('2026-12-15')), 'price_review stock_check stock_count week_review', 'si el lunes fue feriado, el martes');

-- 5. Lo que alguien le dejó a otra persona no se esconde.
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16'), (select jsonb_agg(case when f.value->>'kind' = 'tasks_old'
      then jsonb_set(f.value, '{data,assignee}', jsonb_build_object('user_id', pg_temp.id(91), 'name', 'Marta')) else f.value end) from jsonb_array_elements(pg_temp.filas()) f)),
  'stock_check stock_count tasks_old', 'se la pasaron: la ve');

-- 6. Apagado, lo de antes.
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'agent_today_quiet_mode';
select is(pg_temp.ve(91, pg_temp.a_las('2026-12-16')), 'cash_count stock_check stock_count tasks_old', 'sin el interruptor sale todo lo de antes');
select is(pg_temp.ve(92, pg_temp.a_las('2026-12-16')), 'cash_count month_review price_review stock_check stock_count tasks_old week_review', 'también a quien manda');
delete from public.company_settings where tenant_id = pg_temp.id(1) and key = 'agent_today_quiet_mode';
select ok(not public.agent_today_quiet_mode_internal(pg_temp.id(1)), 'y sin fila está apagado');

-- 7. El asistente contesta la semana aunque no esté en la lista.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'agent_today_quiet_mode', 'on');
create or replace function public.agent_today_rows_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz) returns jsonb language sql stable as $$
  select jsonb_agg(jsonb_build_object('item_key', v.k, 'kind', v.kind, 'grp', 'calm', 'audience', v.audience, 'rank', v.rank, 'data', v.data::jsonb))
    from (values ('count:1', 'stock_count', 'shop', 43, '{"count": 3, "shelf": {"label": "Cámaras"}}'),
                 ('week:x', 'week_review', 'owner', 7, '{"week": {"lines": [{"key": "arrived", "now": 6, "usual": 5}]}}')) v(k, kind, audience, rank, data) $$;
create or replace function public.workshop_open_periods_internal(p_tenant_id uuid, p_from date, p_to date)
returns table (open_day date, opens_at timestamptz, closes_at timestamptz) language sql stable as $$
  select d::date, d + interval '10 hours', d + interval '19 hours' from generate_series(p_from::timestamp, p_to::timestamp, '1 day') d $$;
create function pg_temp.asistente(p_who integer, p_limit integer default 20) returns text language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(p_who))::text, true), set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  v := public.assistant_list_today_v1(p_limit);
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  return (select string_agg((i.value->>'part') || ': ' || (i.value->>'what'), ' | ') from jsonb_array_elements(v->'items') i);
end $$;
select case when extract(isodow from now() at time zone 'America/Santiago') = 1
  then pass('es lunes: la semana está en la lista')
  else matches(pg_temp.asistente(92), 'con calma: Contar en la bodega: cámaras \(3 productos\) \| aparte, sólo si preguntan por la semana pasada: La semana pasada · 6 trabajos entraron \(normal 5\)$') end;
select unalike(pg_temp.asistente(91), '%semana%', 'a quien no manda, no');
select ok(pg_temp.asistente(92, 1) !~ 'aparte', 'si pide una sola cosa, es la primera de la lista');

-- 8. Nadie la llama desde afuera.
select ok(not exists (select 1 from unnest(array['public.agent_today_quiet_mode_internal(uuid)', 'public.agent_today_resting_internal(uuid, date)',
    'public.agent_today_put_away_internal(text, text, jsonb, text[], boolean)']) f(name), unnest(array['anon', 'authenticated', 'service_role']) r(role)
  where has_function_privilege(r.role, f.name, 'execute')), 'son por dentro');
select * from finish();
rollback;
