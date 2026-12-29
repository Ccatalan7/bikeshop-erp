begin;
select no_plan();

-- «Hoy» en el orden de lo que pesa (20261231002000): qué va arriba, qué se junta, qué se pregunta, a quién le cambia
-- y que apagado todo siga igual. Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(f || ': ' || r, ', ')
     from unnest(array['agent_today_weight_rules_internal(uuid, uuid)', 'agent_today_join_repeated_internal(jsonb)', 'agent_today_paid_internal(uuid, jsonb)',
       'agent_today_arranged_internal(jsonb, jsonb)', 'agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), null, 'son de la base');

-- 1. Un taller con quien manda, quien atiende y un mecánico.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7f0000-0000-4000-8000-000000000001', 'Taller Cinco', 'cinco@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e7f0000-0000-4000-8000-000000000091', 'meson-cinco@example.invalid'),
               ('5e7f0000-0000-4000-8000-000000000092', 'duena-cinco@example.invalid'),
               ('5e7f0000-0000-4000-8000-000000000093', 'banco-cinco@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e7f0000-0000-4000-8000-00000000009%';
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  ('5e7f0000-0000-4000-8000-000000000081', '5e7f0000-0000-4000-8000-000000000001', 'Marta', 'Mesón'),
  ('5e7f0000-0000-4000-8000-000000000083', '5e7f0000-0000-4000-8000-000000000001', 'Beto', 'Banco');
set local session_replication_role = origin;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  ('5e7f0000-0000-4000-8000-000000000091', '5e7f0000-0000-4000-8000-000000000001', 'admin', '{}', true, '5e7f0000-0000-4000-8000-000000000081'),
  ('5e7f0000-0000-4000-8000-000000000092', '5e7f0000-0000-4000-8000-000000000001', 'admin', '{}', true, null),
  ('5e7f0000-0000-4000-8000-000000000093', '5e7f0000-0000-4000-8000-000000000001', 'mechanic', '{"access_pos": true}', true, '5e7f0000-0000-4000-8000-000000000083');
insert into public.company_settings (tenant_id, key, value) values
  ('5e7f0000-0000-4000-8000-000000000001', 'agent_today_owner', '5e7f0000-0000-4000-8000-000000000092'),
  ('5e7f0000-0000-4000-8000-000000000001', 'stock_count_daily', 'off');
insert into public.website_settings (tenant_id, key, value)
select '5e7f0000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d on conflict do nothing;
delete from public.workshop_calendar_days where tenant_id = '5e7f0000-0000-4000-8000-000000000001';

-- 2. Las filas de un día, como las entrega la base. Son las 15:00.
create function pg_temp.fila(p_key text, p_kind text, p_group text, p_rank numeric, p_sort timestamptz, p_data jsonb, p_audience text default 'shop')
returns jsonb language sql as $$
  select jsonb_build_object('item_key', p_key, 'kind', p_kind, 'grp', p_group, 'audience', p_audience, 'rank', p_rank, 'sort_at', p_sort, 'data', p_data, 'later_until', null) $$;
create temp table dia (rows jsonb) on commit drop;
insert into dia select jsonb_build_array(
  pg_temp.fila('order:x:pay', 'order_pay', 'first', 1, '2026-12-16 16:00+00', '{"order": {"supplier": "Proveedor", "total": 60000}, "chat": {"at": "2026-12-16T16:00:00Z"}}', 'owner'),
  pg_temp.fila('stock:buy:00000000-0000-4000-8000-00000000000a:W', 'stock_buy', 'first', 2, null, '{"count": 7, "payable": 900000, "turn": {"gone": 1}}'),
  pg_temp.fila('bill:wages:2026-12-01', 'bill_due', 'first', 3, '2026-12-07', '{"bill": {"key": "wages:2026-12-01", "kind": "wages", "title": "Sueldos de la semana", "amount": 100000, "on": "2026-12-08"}}', 'owner'),
  pg_temp.fila('bill:wages:2026-12-08', 'bill_due', 'first', 3, '2026-12-14', '{"bill": {"key": "wages:2026-12-08", "kind": "wages", "title": "Sueldos de la semana", "amount": 50000, "on": "2026-12-15"}}', 'owner'),
  pg_temp.fila('web:w1:web_transfer', 'web_transfer', 'first', 10, '2026-12-11 16:00+00', '{"web": {"id": "w1", "total": 5000, "since": "2026-12-11T16:00:00Z"}}'),
  pg_temp.fila('quote:a1', 'web_quote', 'first', 14, '2026-12-16 01:00+00', '{"customer": {"name": "Ana"}, "web": {"id": "a1", "number": "COT-1", "paid_at": "2026-12-16T01:00:00Z"}}'),
  pg_temp.fila('quote:a2', 'web_quote', 'first', 14, '2026-12-16 01:05+00', '{"customer": {"name": " ana "}, "web": {"id": "a2", "number": "COT-2", "paid_at": "2026-12-16T01:05:00Z"}}'),
  pg_temp.fila('chat:b:0', 'chat_reply', 'first', 25, '2026-12-16 17:30+00', '{"customer": {"name": "Beto"}, "chat": {"at": "2026-12-16T17:30:00Z", "text": "Hola! gracias por comunicarte con EMPRESA ¿Cómo te puedo ayudar?"}}'),
  pg_temp.fila('job:1:job_quote', 'job_quote', 'first', 30, '2026-12-14 15:00+00', '{"customer": {"id": "c1"}, "job": {"id": "00000000-0000-4000-8000-000000000001", "stage": "recepcion", "step": "send_quote", "total": 120000, "since": "2026-12-14T15:00:00Z"}}'),
  pg_temp.fila('job:2:job_quote', 'job_quote', 'first', 30, '2026-12-15 15:00+00', '{"customer": {"id": "c1"}, "job": {"id": "00000000-0000-4000-8000-000000000002", "stage": "recepcion", "step": "send_quote", "total": 30000, "since": "2026-12-15T15:00:00Z"}}'),
  pg_temp.fila('job:3:job_pickup', 'job_pickup', 'pickup', 5, '2026-12-16 21:00+00', '{"job": {"id": "00000000-0000-4000-8000-000000000003", "stage": "para_retirar", "total": 40000, "balance": 40000}, "visit": {"from": "2026-12-16T21:00:00Z", "purpose": "pickup"}}'),
  pg_temp.fila('job:4:job_pickup', 'job_pickup', 'pickup', 5, '2026-12-16 18:30+00', '{"job": {"id": "00000000-0000-4000-8000-000000000004", "stage": "para_retirar", "total": 90000, "balance": 90000}, "visit": {"from": "2026-12-16T18:30:00Z", "purpose": "pickup"}}'),
  pg_temp.fila('job:5:job_workshop', 'job_workshop', 'workshop', 2, '2026-12-16 19:30+00', '{"job": {"id": "00000000-0000-4000-8000-000000000005", "stage": "taller", "step": "start", "total": 9000, "since": "2026-12-16T15:00:00Z"}, "visit": {"from": "2026-12-16T19:30:00Z", "purpose": "pickup"}}'),
  pg_temp.fila('job:6:job_workshop', 'job_workshop', 'workshop', 20, '2026-12-16 15:00+00', '{"job": {"id": "00000000-0000-4000-8000-000000000006", "stage": "taller", "step": "start", "total": 18000, "since": "2026-12-16T15:00:00Z"}}'),
  pg_temp.fila('job:7:job_diagnose', 'job_diagnose', 'workshop', 60, '2026-12-15 15:00+00', '{"job": {"id": "00000000-0000-4000-8000-000000000007", "stage": "recepcion", "step": "diagnose", "since": "2026-12-15T15:00:00Z"}}'),
  pg_temp.fila('stock:short:W', 'stock_short', 'calm', 44, null, '{"count": 9}'),
  pg_temp.fila('week:W', 'week_review', 'calm', 7, null, '{}', 'owner'),
  pg_temp.fila('tasks:old:M', 'tasks_old', 'calm', 80, null, '{"count": 40}'),
  pg_temp.fila('order:y:coming', 'order_coming', 'coming', 10, null, '{"order": {}}'));

create function pg_temp.orden(p_actor uuid) returns table (n bigint, item jsonb) language sql as $$
  select a.n, a.value from dia, jsonb_array_elements(public.agent_today_arranged_internal(dia.rows,
    public.agent_today_weights_internal('5e7f0000-0000-4000-8000-000000000001', p_actor, '2026-12-16 18:00+00', dia.rows))) with ordinality a(value, n) $$;

select set_config('request.jwt.claims', '{"sub": "5e7f0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7f0000-0000-4000-8000-000000000091', true);
create temp table meson on commit drop as select * from pg_temp.orden('5e7f0000-0000-4000-8000-000000000091');
select is((select string_agg(item->>'key', ' ' order by n) from meson where (item->>'top')::boolean),
  'job:5:job_workshop job:1:job_quote job:2:job_quote quote:a1 job:7:job_diagnose',
  'primero la bici que vienen a buscar a las 16:30 y no está, después lo que lleva más y vale más');
select is((select string_agg((item->>'key') || '=' || (item->>'group'), ' ' order by n) from meson where item->>'top' is null and item->>'kind' <> 'web_transfer'),
  'job:4:job_pickup=pickup job:3:job_pickup=pickup job:6:job_workshop=workshop stock:buy:00000000-0000-4000-8000-00000000000a:W=calm tasks:old:M=calm chat:b:0=calm order:y:coming=coming',
  'quienes vienen, por su hora; un saludo automático y un pedido que puede esperar, con calma');
select is((select item->>'group' from meson where item->>'kind' = 'web_transfer'), 'calm', 'la transferencia que le toca al cliente no va arriba');
select ok(not exists (select 1 from meson where item->>'kind' in ('stock_short', 'order_pay', 'bill_due', 'week_review')),
  'lo que se acababa ya lo dice el pedido, y los pagos no son de quien atiende');
select is((select item->'same' from meson where item->>'key' = 'quote:a1'), '[{"id": "a2", "key": "quote:a2", "number": "COT-2"}]'::jsonb,
  'dos cotizaciones de la misma persona son una, y nombra a la otra');
select is((select count(*)::integer from meson where item->>'kind' = 'job_quote'), 2, 'dos bicis de la misma persona siguen siendo dos');
select ok((select bool_and(item ? 'weight') from meson), 'todas dicen cuánto pesan');

-- 3. Quien manda ve primero lo que sólo él decide; las dos semanas de sueldo, juntas.
select set_config('request.jwt.claims', '{"sub": "5e7f0000-0000-4000-8000-000000000092", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7f0000-0000-4000-8000-000000000092', true);
create temp table manda on commit drop as select * from pg_temp.orden('5e7f0000-0000-4000-8000-000000000092');
select is((select string_agg(item->>'key', ' ' order by n) from manda where n <= 3), 'job:5:job_workshop order:x:pay bill:wages:2026-12-01',
  'lo que va tarde en el taller también le llega; después, lo suyo');
select is((select jsonb_build_object('title', item#>'{bill,title}', 'amount', item#>'{bill,amount}', 'key', item#>'{bill,key}', 'otra', item#>'{same,0,on}') from manda where item->>'kind' = 'bill_due'),
  '{"title": "Sueldos de 2 semanas", "amount": 150000, "key": "wages:2026-12-01", "otra": "2026-12-15"}'::jsonb, 'una fila con la suma, que abre la más antigua');
select ok(exists (select 1 from manda where item->>'kind' = 'week_review' and item->>'group' = 'calm'), 'la semana que cerró se ve al principio');

-- 4. Lo que lleva días a la vista: un pago vencido pregunta si ya se hizo, y la semana se va.
insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, first_seen_at)
select '5e7f0000-0000-4000-8000-000000000001', date '2026-12-16' - d, v.k, v.kind, 'owner', timestamptz '2026-12-16 15:00+00' - make_interval(days => d)
  from generate_series(1, 4) d cross join (values ('bill:wages:2026-12-01', 'bill_due'), ('week:W', 'week_review')) v(k, kind);
create temp table despues on commit drop as select * from pg_temp.orden('5e7f0000-0000-4000-8000-000000000092');
select is((select item->'doubt' from despues where item->>'kind' = 'bill_due'), '{"what": "paid", "days": 4}'::jsonb, 'cuatro días sin que nadie la toque: pregunta si ya se pagó');
select ok(not exists (select 1 from despues where item->>'kind' = 'week_review'), 'la semana sale: queda en su reporte');

-- 5. Terminada y pagada hace rato: pregunta si se la llevaron.
set local session_replication_role = replica;
insert into public.sales_invoices (id, tenant_id, invoice_number, date, status) values
  ('5e7f0000-0000-4000-8000-000000000701', '5e7f0000-0000-4000-8000-000000000001', 'F-CINCO', '2026-12-16', 'paid');
insert into public.sales_payments (id, tenant_id, invoice_id, payment_method_id, amount, date, created_at) values
  ('5e7f0000-0000-4000-8000-000000000702', '5e7f0000-0000-4000-8000-000000000001', '5e7f0000-0000-4000-8000-000000000701', gen_random_uuid(), 6000, '2026-12-16', '2026-12-16 14:48+00');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, status, total_cost, invoice_id, client_request) values
  ('5e7f0000-0000-4000-8000-000000000201', '5e7f0000-0000-4000-8000-000000000001', 'PG-CINCO', gen_random_uuid(), 'FINALIZADO', 6000, '5e7f0000-0000-4000-8000-000000000701', 'x');
set local session_replication_role = origin;
create temp table pagada on commit drop as
  select pg_temp.fila('job:p:job_pickup', 'job_pickup', 'pickup', 10, null,
           '{"job": {"id": "5e7f0000-0000-4000-8000-000000000201", "stage": "para_retirar", "total": 6000, "balance": 0}}') as r;
select is((select w#>>'{rows,0,data,doubt,what}' || ' ' || (w#>>'{rows,0,put}') || ' ' || (w#>>'{rows,0,weight,why,0,c}')
             from pagada, lateral public.agent_today_weights_internal('5e7f0000-0000-4000-8000-000000000001', '5e7f0000-0000-4000-8000-000000000091', '2026-12-16 18:00+00', jsonb_build_array(r)) w),
  'delivered first maybe_done', 'pagó hace tres horas y sigue en Terminado');
select is((select w#>'{rows,0,data}' from pagada, lateral public.agent_today_weights_internal('5e7f0000-0000-4000-8000-000000000001', '5e7f0000-0000-4000-8000-000000000091', '2026-12-16 15:30+00', jsonb_build_array(r)) w),
  null, 'recién pagada no pregunta nada: la persona está ahí');

-- 6. Dos oficios marcados a la vez: a cada uno lo suyo primero. Una persona sola: todo.
insert into public.attendances (tenant_id, employee_id, check_in, status) values
  ('5e7f0000-0000-4000-8000-000000000001', '5e7f0000-0000-4000-8000-000000000083', '2026-12-16 14:00+00', 'ongoing');
select set_config('request.jwt.claims', '{"sub": "5e7f0000-0000-4000-8000-000000000093", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7f0000-0000-4000-8000-000000000093', true);
select is((select string_agg(item->>'key', ' ' order by n) from pg_temp.orden('5e7f0000-0000-4000-8000-000000000093') where (item->>'top')::boolean),
  (select string_agg(item->>'key', ' ' order by n) from meson where (item->>'top')::boolean), 'solo en el taller, al mecánico le sale lo mismo que a quien atiende');
insert into public.attendances (tenant_id, employee_id, check_in, status) values
  ('5e7f0000-0000-4000-8000-000000000001', '5e7f0000-0000-4000-8000-000000000081', '2026-12-16 14:00+00', 'ongoing');
select is((select string_agg(item->>'key', ' ' order by n) from pg_temp.orden('5e7f0000-0000-4000-8000-000000000093') where (item->>'top')::boolean),
  'job:5:job_workshop job:1:job_quote job:7:job_diagnose job:2:job_quote', 'con alguien en el mesón, las bicis le suben: el diagnóstico pasa del quinto al tercero, y cotizar por la web le toca a la otra persona');

-- 7. A quién le cambia: a nadie en sombra, a quien manda con `owner`, a todos con `on`. El asistente sigue el mismo orden.
insert into public.smart_tasks (id, tenant_id, title, status, priority, due_date, created_by, visibility, created_at) values
  ('5e7f0000-0000-4000-8000-000000000501', '5e7f0000-0000-4000-8000-000000000001', 'Ordenar el estante', 'pending', 'normal', now() - interval '1 day', '5e7f0000-0000-4000-8000-000000000091', 'team', now() - interval '9 days'),
  ('5e7f0000-0000-4000-8000-000000000502', '5e7f0000-0000-4000-8000-000000000001', 'Llamar al proveedor', 'pending', 'high', null, '5e7f0000-0000-4000-8000-000000000091', 'team', now() - interval '1 day');
create function pg_temp.lista(p_actor text) returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', format('{"sub": "%s", "role": "authenticated"}', p_actor), true);
  perform set_config('request.jwt.claim.sub', p_actor, true);
  return (select string_agg((i.value->>'group') || ':' || (i.value#>>'{task,title}'), ' · ' order by i.n)
            from jsonb_array_elements(public.agent_today_v1()->'items') with ordinality i(value, n) where i.value->>'kind' = 'task');
end $$;
select is(pg_temp.lista('5e7f0000-0000-4000-8000-000000000091'), 'first:Ordenar el estante · calm:Llamar al proveedor', 'en sombra, el orden de siempre');
insert into public.company_settings (tenant_id, key, value) values ('5e7f0000-0000-4000-8000-000000000001', 'agent_today_weight_mode', 'owner');
select is(pg_temp.lista('5e7f0000-0000-4000-8000-000000000091'), 'first:Ordenar el estante · calm:Llamar al proveedor', 'encendido para quien manda, al equipo no le cambia');
select is(pg_temp.lista('5e7f0000-0000-4000-8000-000000000092'), 'calm:Llamar al proveedor · calm:Ordenar el estante', 'a quien manda, sí');
update public.company_settings set value = 'on' where tenant_id = '5e7f0000-0000-4000-8000-000000000001' and key = 'agent_today_weight_mode';
select is(pg_temp.lista('5e7f0000-0000-4000-8000-000000000091'), 'calm:Llamar al proveedor · calm:Ordenar el estante', 'encendido, a todos');
select is((select string_agg((x.value->>'part') || ':' || (x.value->>'what'), ' · ' order by x.n) from jsonb_array_elements(public.assistant_list_today_v1(20)->'items') with ordinality x(value, n)
            where x.value->>'what' ~ 'estante|proveedor'), 'con calma:Tarea: Llamar al proveedor · con calma:Tarea: Ordenar el estante', 'y el asistente contesta en ese orden');
select ok((select count(*) from public.agent_today_items where tenant_id = '5e7f0000-0000-4000-8000-000000000001' and outcome = 'done') = 0,
  'juntar y ordenar no da nada por hecho');

select * from finish();
rollback;
