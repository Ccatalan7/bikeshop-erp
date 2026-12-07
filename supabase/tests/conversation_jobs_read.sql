-- B2.1 del plan del ciclo del trabajo (R-27): los trabajos de un chat en una
-- sola lectura (`conversation_jobs_v1`). Datos sintéticos, con rollback.
begin;
select plan(17);

select has_function('public', 'conversation_jobs_v1', array['uuid'],
  'la lectura de los trabajos de un chat existe');
select ok(not has_function_privilege('anon', 'public.conversation_jobs_v1(uuid)', 'EXECUTE'),
  'sin sesión no se lee');
select ok(has_function_privilege('authenticated', 'public.conversation_jobs_v1(uuid)', 'EXECUTE'),
  'el equipo la lee');
select is((select prosecdef from pg_proc where oid = 'public.conversation_jobs_v1(uuid)'::regprocedure),
  false, 'lee como quien llama: cada tabla responde con su RLS');

-- Dos talleres. En el primero, un coworker, dos clientes y sus trabajos.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b2100000-0000-4000-8000-000000000001', 'Chat con trabajos', 'chat@example.invalid', 'America/Santiago'),
  ('b2100000-0000-4000-8000-000000000002', 'Otro taller', 'otro@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b2100000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'chat@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b2100000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otro@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles
 where user_id in ('b2100000-0000-4000-8000-000000000011', 'b2100000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b2100000-0000-4000-8000-000000000011', 'b2100000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b2100000-0000-4000-8000-000000000012', 'b2100000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b2100000-0000-4000-8000-000000000101', 'b2100000-0000-4000-8000-000000000001', 'Cliente del chat', true),
  ('b2100000-0000-4000-8000-000000000102', 'b2100000-0000-4000-8000-000000000001', 'Otro cliente', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b2100000-0000-4000-8000-000000000301', 'b2100000-0000-4000-8000-000000000001',
   'b2100000-0000-4000-8000-000000000101', 'Scott', 'Aspect 960'),
  ('b2100000-0000-4000-8000-000000000302', 'b2100000-0000-4000-8000-000000000001',
   'b2100000-0000-4000-8000-000000000101', 'Trek', 'Marlin 5');

-- Los estados vienen con el taller y su etapa sale del código (B0.1).
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values
  -- 201: vinculado, en recepción, presupuesto de 43.000.
  ('b2100000-0000-4000-8000-000000000201', 'b2100000-0000-4000-8000-000000000001', 'PG-B21-1',
   'b2100000-0000-4000-8000-000000000101', 'b2100000-0000-4000-8000-000000000301',
   'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b2100000-0000-4000-8000-000000000001' and code = 'PENDIENTE'), 'NORMAL', 'Mantención', 43000, 'b2100000-0000-4000-8000-000000000011'),
  -- 202: vinculado y entregado.
  ('b2100000-0000-4000-8000-000000000202', 'b2100000-0000-4000-8000-000000000001', 'PG-B21-2',
   'b2100000-0000-4000-8000-000000000101', 'b2100000-0000-4000-8000-000000000302',
   'service', null, null,
   'ENTREGADO', (select id from public.job_statuses where tenant_id = 'b2100000-0000-4000-8000-000000000001' and code = 'ENTREGADO'), 'NORMAL', 'Frenos', 25000, 'b2100000-0000-4000-8000-000000000011'),
  -- 203: del mismo cliente, abierto y sin vincular.
  ('b2100000-0000-4000-8000-000000000203', 'b2100000-0000-4000-8000-000000000001', 'PG-B21-3',
   'b2100000-0000-4000-8000-000000000101', null,
   'service', null, null,
   'EN_CURSO', (select id from public.job_statuses where tenant_id = 'b2100000-0000-4000-8000-000000000001' and code = 'EN_CURSO'), 'NORMAL', 'Rueda suelta', 12000, 'b2100000-0000-4000-8000-000000000011'),
  -- 204: del mismo cliente, cerrado y sin vincular: no aparece.
  ('b2100000-0000-4000-8000-000000000204', 'b2100000-0000-4000-8000-000000000001', 'PG-B21-4',
   'b2100000-0000-4000-8000-000000000101', null,
   'service', null, null,
   'CANCELADO', (select id from public.job_statuses where tenant_id = 'b2100000-0000-4000-8000-000000000001' and code = 'CANCELADO'), 'NORMAL', 'Viejo', 0, 'b2100000-0000-4000-8000-000000000011'),
  -- 205: de otro cliente: no aparece en el chat del primero.
  ('b2100000-0000-4000-8000-000000000205', 'b2100000-0000-4000-8000-000000000001', 'PG-B21-5',
   'b2100000-0000-4000-8000-000000000102', null,
   'service', null, null,
   'EN_CURSO', (select id from public.job_statuses where tenant_id = 'b2100000-0000-4000-8000-000000000001' and code = 'EN_CURSO'), 'NORMAL', 'Ajeno', 9000, 'b2100000-0000-4000-8000-000000000011'),
  -- 206: vinculado pero borrado: no aparece (abajo).
  ('b2100000-0000-4000-8000-000000000206', 'b2100000-0000-4000-8000-000000000001', 'PG-B21-6',
   'b2100000-0000-4000-8000-000000000101', null,
   'service', null, null,
   'EN_CURSO', (select id from public.job_statuses where tenant_id = 'b2100000-0000-4000-8000-000000000001' and code = 'EN_CURSO'), 'NORMAL', 'Borrado', 5000, 'b2100000-0000-4000-8000-000000000011');
-- 206 se elimina por su comando, con su huella.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2100000-0000-4000-8000-000000000011', true);
select public.set_mechanic_job_archived(
  'b2100000-0000-4000-8000-000000000206', true, 'Duplicado', 'b21-eliminar');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
-- 202 se pagó entero sin factura enlazada.
update public.mechanic_jobs set is_paid = true
 where id = 'b2100000-0000-4000-8000-000000000202';
-- Un presupuesto se aprueba con al menos una línea.
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b2100000-0000-4000-8000-000000000001', 'b2100000-0000-4000-8000-000000000201',
  'Mantención', 'service', 1, 43000, 43000, 'none');

-- El chat de WhatsApp del cliente: el cliente es el vínculo principal y los
-- trabajos quedan como vínculos secundarios, como en producción.
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by)
values
  ('b2100000-0000-4000-8000-000000000401', 'b2100000-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Cliente del chat', 'active', null),
  ('b2100000-0000-4000-8000-000000000402', 'b2100000-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Otro cliente', 'active', null);
insert into public.conversation_contexts (conversation_id, context_type, context_id, is_primary, tenant_id, added_at)
values
  ('b2100000-0000-4000-8000-000000000401', 'customer', 'b2100000-0000-4000-8000-000000000101', true,
   'b2100000-0000-4000-8000-000000000001', now() - interval '3 days'),
  ('b2100000-0000-4000-8000-000000000401', 'job', 'b2100000-0000-4000-8000-000000000201', false,
   'b2100000-0000-4000-8000-000000000001', now() - interval '1 day'),
  ('b2100000-0000-4000-8000-000000000401', 'job', 'b2100000-0000-4000-8000-000000000202', false,
   'b2100000-0000-4000-8000-000000000001', now() - interval '20 days'),
  ('b2100000-0000-4000-8000-000000000401', 'job', 'b2100000-0000-4000-8000-000000000206', false,
   'b2100000-0000-4000-8000-000000000001', now() - interval '2 days'),
  -- El segundo chat quedó con un trabajo como principal («Vincular chat»).
  ('b2100000-0000-4000-8000-000000000402', 'job', 'b2100000-0000-4000-8000-000000000205', true,
   'b2100000-0000-4000-8000-000000000001', now() - interval '1 day');

-- El coworker registra el sí en el mesón.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2100000-0000-4000-8000-000000000011', true);
select public.register_mechanic_job_approval_v1(
  'b2100000-0000-4000-8000-000000000201', 'in_person', null, 'b21-meson');

-- Dos bicis en el mismo trabajo.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id, order_index) values
  ('b2100000-0000-4000-8000-000000000001', 'b2100000-0000-4000-8000-000000000201',
   'b2100000-0000-4000-8000-000000000301', 0),
  ('b2100000-0000-4000-8000-000000000001', 'b2100000-0000-4000-8000-000000000201',
   'b2100000-0000-4000-8000-000000000302', 1);
-- El abierto sin vincular ya tiene su factura en borrador.
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, subtotal, total, paid_amount, balance)
values ('b2100000-0000-4000-8000-000000000501', 'b2100000-0000-4000-8000-000000000001', 'FV-B21-1',
        'b2100000-0000-4000-8000-000000000101', 'draft', 12000, 12000, 5000, 7000);
update public.mechanic_jobs set invoice_id = 'b2100000-0000-4000-8000-000000000501'
 where id = 'b2100000-0000-4000-8000-000000000203';

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2100000-0000-4000-8000-000000000011', true);

create temp table jobs_del_chat as
select row_number() over () as position, rows.*
from public.conversation_jobs_v1('b2100000-0000-4000-8000-000000000401') rows;

select is((select string_agg(job_number, ',' order by job_number) from jobs_del_chat),
          'PG-B21-1,PG-B21-2,PG-B21-3',
          'trae los vinculados vivos y el abierto sin vincular; no el cerrado sin vincular, el ajeno ni el borrado');
select is((select string_agg(is_open::text, ',' order by position) from jobs_del_chat),
          'true,true,false', 'los abiertos van primero');
select is((select job_number from jobs_del_chat order by position desc limit 1),
          'PG-B21-2', 'el entregado va al final');
select is((select string_agg(job_number || ':' || linked::text, ',' order by job_number) from jobs_del_chat),
          'PG-B21-1:true,PG-B21-2:true,PG-B21-3:false',
          'dice cuál está vinculado y cuál sale del cliente');
select is((select concat_ws('|', status_code, stage, bike_label, bike_count, approval_channel,
                            approved_total::bigint, total::bigint, paid::bigint, balance::bigint)
             from jobs_del_chat where job_number = 'PG-B21-1'),
          'PENDIENTE|recepcion|Scott Aspect 960|2|in_person|43000|43000|0|43000',
          'el vinculado trae estado, etapa, bici, aprobación y saldo');
select is((select concat_ws('|', stage, total::bigint, paid::bigint, balance::bigint)
             from jobs_del_chat where job_number = 'PG-B21-2'),
          'cerrado|25000|25000|0',
          'pagado sin factura: saldo cero, como en la tabla');
select is((select concat_ws('|', total::bigint, paid::bigint, balance::bigint, invoice_number)
             from jobs_del_chat where job_number = 'PG-B21-3'),
          (select concat_ws('|', total::bigint, paid_amount::bigint,
                            greatest(total - paid_amount, 0)::bigint, invoice_number)
             from public.sales_invoices where id = 'b2100000-0000-4000-8000-000000000501'),
          'con factura, el total y lo pagado son los de la factura');
select is((select count(*)::int from jobs_del_chat where bike_label is null and job_number = 'PG-B21-3'),
          1, 'sin bici ni sujeto, la bici queda vacía y no se inventa');
select is((select string_agg(distinct customer_name, ',') from jobs_del_chat),
          'Cliente del chat', 'cada trabajo trae su cliente, para la cuenta y el QR');

-- El chat que quedó con un trabajo como principal lo trae primero.
select is((select string_agg(job_number || ':' || is_primary::text, ',')
             from public.conversation_jobs_v1('b2100000-0000-4000-8000-000000000402')),
          'PG-B21-5:true', 'el trabajo principal del chat, con su cliente');

-- Otro taller no lee el chat.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2100000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'b2100000-0000-4000-8000-000000000012', true);
select is((select count(*)::int from public.conversation_jobs_v1('b2100000-0000-4000-8000-000000000401')),
          0, 'otro taller no ve los trabajos del chat');

-- Sin sesión tampoco.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select count(*)::int from public.conversation_jobs_v1('b2100000-0000-4000-8000-000000000401')),
          0, 'sin taller activo no hay filas');

-- Un chat que no existe no falla.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2100000-0000-4000-8000-000000000011', true);
select is((select count(*)::int from public.conversation_jobs_v1('b2100000-0000-4000-8000-000000000499')),
          0, 'un chat que no existe devuelve nada, sin error');

select * from finish();
rollback;
