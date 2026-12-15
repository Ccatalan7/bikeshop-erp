-- Las versiones del presupuesto (flujo del trabajo, bloque 2,
-- 20261215040000): cada envío que sale guarda lo que vio el cliente, un
-- reenvío sin cambios suma el envío a la misma versión, el sí queda atado a
-- la versión vigente y la ficha lee qué cambió. Necesita la forma de
-- producción (`workshop_customer_notices`, `messages`):
-- scripts/db/test_production_shape.sh. Datos sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(25);

-- 1. Quién puede qué.
select has_table('public', 'mechanic_job_quote_versions', 'las versiones del presupuesto tienen su tabla');
select ok((select relrowsecurity from pg_class where oid = 'public.mechanic_job_quote_versions'::regclass),
  'con seguridad por fila');
select ok(not has_table_privilege('anon', 'public.mechanic_job_quote_versions', 'SELECT')
  and not has_table_privilege('authenticated', 'public.mechanic_job_quote_versions', 'INSERT')
  and not has_table_privilege('authenticated', 'public.mechanic_job_quote_versions', 'UPDATE'),
  'nadie escribe una versión a mano');
select ok(has_function_privilege('authenticated', 'public.mechanic_job_quote_versions_v1(uuid[])', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mechanic_job_quote_versions_v1(uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_record_quote_version_internal(uuid,uuid,uuid,uuid,uuid,timestamptz)', 'EXECUTE'),
  'el taller lee las versiones; anotarlas es de la base');
select ok((select bool_and(ord_versions < ord_approvals)
             from (select max(ord) filter (where table_name = 'mechanic_job_quote_versions') as ord_versions,
                          max(ord) filter (where table_name = 'mechanic_job_approvals') as ord_approvals
                     from public.workshop_restore_tables_internal()) t)
  and exists (select 1 from public.workshop_backup_scope_internal()
               where table_name = 'mechanic_job_quote_versions'),
  'el respaldo las guarda y la restauración las trae antes del sí que apunta a ellas');

-- 2. Un taller con un presupuesto.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b2500000-0000-4000-8000-000000000001', 'Versiones', 'versiones@example.invalid', 'America/Santiago'),
  ('b2500000-0000-4000-8000-000000000002', 'Otro taller', 'otro-versiones@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b2500000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-versiones@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b2500000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otro-versiones@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
delete from public.user_profiles
 where user_id in ('b2500000-0000-4000-8000-000000000011', 'b2500000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b2500000-0000-4000-8000-000000000011', 'b2500000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b2500000-0000-4000-8000-000000000012', 'b2500000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('b2500000-0000-4000-8000-000000000101', 'b2500000-0000-4000-8000-000000000001',
   'Cliente con celular', '+56 9 1234 5678', true);
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, job_type, quotation_status, quotation_valid_until,
  status, priority, client_request, created_by
) values (
  'b2500000-0000-4000-8000-000000000201', 'b2500000-0000-4000-8000-000000000001', 'PG-B25-1',
  'b2500000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '10 days',
  'DIAGNOSTICO', 'NORMAL', 'Mantención', 'b2500000-0000-4000-8000-000000000011');
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key) values
  ('b2500000-0000-4000-8000-000000000501', 'b2500000-0000-4000-8000-000000000001',
   'b2500000-0000-4000-8000-000000000201', 'Mantención completa', 'service', 1, 40000, 40000, 'none'),
  ('b2500000-0000-4000-8000-000000000502', 'b2500000-0000-4000-8000-000000000001',
   'b2500000-0000-4000-8000-000000000201', 'Cadena', 'product', 1, 15000, 15000, 'none');

insert into public.conversations (id, tenant_id, type, channel, counterparty_type) values
  ('b2500000-0000-4000-8000-000000000601', 'b2500000-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'customer');
insert into public.messages (id, tenant_id, conversation_id, content) values
  ('b2500000-0000-4000-8000-000000000701', 'b2500000-0000-4000-8000-000000000001',
   'b2500000-0000-4000-8000-000000000601', 'Presupuesto'),
  ('b2500000-0000-4000-8000-000000000702', 'b2500000-0000-4000-8000-000000000001',
   'b2500000-0000-4000-8000-000000000601', 'Presupuesto'),
  ('b2500000-0000-4000-8000-000000000703', 'b2500000-0000-4000-8000-000000000001',
   'b2500000-0000-4000-8000-000000000601', 'Presupuesto');
insert into public.workshop_customer_notices (
  id, tenant_id, job_id, customer_id, kind, channel, source_id, source_at, state,
  available_at, expires_at
) values (
  'b2500000-0000-4000-8000-000000000801', 'b2500000-0000-4000-8000-000000000001',
  'b2500000-0000-4000-8000-000000000201', 'b2500000-0000-4000-8000-000000000101',
  'quote_ready', 'whatsapp', gen_random_uuid(), now(), 'pending', now(), now() + interval '2 days');

create temp view v as
select * from public.mechanic_job_quote_versions
 where job_id = 'b2500000-0000-4000-8000-000000000201';

-- 3. El primer envío guarda la versión 1 con lo que vio el cliente.
update public.workshop_customer_notices
   set state = 'sent', sent_at = now(), message_id = 'b2500000-0000-4000-8000-000000000701'
 where id = 'b2500000-0000-4000-8000-000000000801';
select is((select string_agg(version || ':' || total::bigint || ':' || sends || ':' || source, ' ') from v),
  '1:55000:1:envio', 'el envío que sale guarda la versión 1 con su total');
select ok((select document -> 'lines' @> '[{"name": "Cadena"}]'::jsonb and content_hash is not null
             and first_message_id = 'b2500000-0000-4000-8000-000000000701' from v),
  'la versión guarda las líneas que ve el cliente y su mensaje');

-- 4. Un reenvío sin cambios suma el envío.
update public.workshop_customer_notices set state = 'pending', sent_at = null, message_id = null
 where id = 'b2500000-0000-4000-8000-000000000801';
update public.workshop_customer_notices
   set state = 'sent', sent_at = now(), message_id = 'b2500000-0000-4000-8000-000000000702'
 where id = 'b2500000-0000-4000-8000-000000000801';
select is((select string_agg(version || ':' || sends, ' ') from v), '1:2',
  'reenviar lo mismo no crea otra versión: suma el envío');
select is((select last_message_id from v), 'b2500000-0000-4000-8000-000000000702'::uuid,
  'y recuerda el último mensaje');
update public.workshop_customer_notices set attempt_count = attempt_count + 1
 where id = 'b2500000-0000-4000-8000-000000000801';
select is((select sends from v), 2, 'tocar el aviso sin otro mensaje no cuenta otro envío');

-- 5. Lo que cambió después del envío se ve antes de reenviar.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2500000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2500000-0000-4000-8000-000000000011', true);
select is((select pending from public.mechanic_job_quote_versions_v1(
             array['b2500000-0000-4000-8000-000000000201'::uuid])),
  null::jsonb, 'sin cambios desde el envío: nada pendiente');
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key) values
  ('b2500000-0000-4000-8000-000000000001', 'b2500000-0000-4000-8000-000000000201',
   'Pastillas de freno', 'product', 1, 14000, 14000, 'none');
select is((select pending ->> 'total' from public.mechanic_job_quote_versions_v1(
             array['b2500000-0000-4000-8000-000000000201'::uuid])),
  '69000', 'lo de hoy ya no es lo que vio el cliente');
select is((select pending -> 'changes' -> 'lines' from public.mechanic_job_quote_versions_v1(
             array['b2500000-0000-4000-8000-000000000201'::uuid])),
  '[{"kind": "added", "name": "Pastillas de freno", "amount": 14000, "after_quantity": 1, "before_quantity": null}]'::jsonb,
  'dice qué cambió: + Pastillas de freno, $14.000');

-- 6. El reenvío con el cambio es la versión 2.
update public.workshop_customer_notices set state = 'pending', sent_at = null, message_id = null
 where id = 'b2500000-0000-4000-8000-000000000801';
update public.workshop_customer_notices
   set state = 'sent', sent_at = now(), message_id = 'b2500000-0000-4000-8000-000000000703'
 where id = 'b2500000-0000-4000-8000-000000000801';
select is((select string_agg(version || ':' || total::bigint || ':' || sends, ' ' order by version) from v),
  '1:55000:2 2:69000:1', 'la versión 1 sigue guardada y la 2 es lo nuevo');
select is((select versions -> 0 -> 'changes' ->> 'amount' from public.mechanic_job_quote_versions_v1(
             array['b2500000-0000-4000-8000-000000000201'::uuid])),
  '14000', 'la versión 2 dice cuánto cambió frente a la 1');
select is((select pending from public.mechanic_job_quote_versions_v1(
             array['b2500000-0000-4000-8000-000000000201'::uuid])),
  null::jsonb, 'reenviado: nada pendiente');

-- 7. El sí queda atado a la versión vigente.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_job_approvals (tenant_id, job_id, scope, channel, approved_total, operation_key)
values ('b2500000-0000-4000-8000-000000000001', 'b2500000-0000-4000-8000-000000000201',
        'quote', 'whatsapp_button', 69000, 'b25:si');
select is((select quote_version_id from public.mechanic_job_approvals where operation_key = 'b25:si'),
  (select id from v where version = 2), 'el sí apunta a la versión 2');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2500000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2500000-0000-4000-8000-000000000011', true);
select is((select versions -> 0 ->> 'approved' from public.mechanic_job_quote_versions_v1(
             array['b2500000-0000-4000-8000-000000000201'::uuid])),
  'true', 'la ficha sabe qué versión aprobó el cliente');

-- 8. Lo que vio el cliente no se edita.
select throws_ok(
  $$update public.mechanic_job_quote_versions set total = 1
     where job_id = 'b2500000-0000-4000-8000-000000000201' and version = 1$$,
  '55000', 'Una versión del presupuesto no se edita: se envía otra',
  'el total de una versión no se cambia');
select lives_ok(
  $$update public.mechanic_job_quote_versions set sends = sends
     where job_id = 'b2500000-0000-4000-8000-000000000201' and version = 1$$,
  'contar envíos sí se puede');

-- 9. Cada taller lee lo suyo.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2500000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'b2500000-0000-4000-8000-000000000012', true);
select is((select count(*)::integer from public.mechanic_job_quote_versions_v1(
             array['b2500000-0000-4000-8000-000000000201'::uuid])),
  0, 'otro taller no lee las versiones de este');

-- 10. Qué cambió, de a uno.
select is(public.mechanic_job_quote_diff_internal(
    '{"lines": [{"name": "Cadena", "quantity": 1, "total": 15000}, {"name": "Cable", "quantity": 1, "total": 5000}], "discount": 0, "total": 20000}'::jsonb,
    '{"lines": [{"name": "Cadena", "quantity": 2, "total": 30000}], "discount": 2000, "total": 28000}'::jsonb),
  '{"lines": [{"kind": "changed", "name": "Cadena", "amount": 15000, "after_quantity": 2, "before_quantity": 1},
              {"kind": "removed", "name": "Cable", "amount": -5000, "after_quantity": null, "before_quantity": 1}],
    "discount": 2000, "amount": 8000}'::jsonb,
  'una línea que cambió, una que salió y el descuento');
select is(public.mechanic_job_quote_content_hash_internal(
    '{"lines": [{"name": "Cadena", "quantity": 1, "unit_price": 15000, "total": 15000}], "discount": 0, "total": 15000}'::jsonb),
  public.mechanic_job_quote_content_hash_internal(
    '{"lines": [{"name": " Cadena ", "quantity": "1.00", "unit_price": "15000.00", "total": 15000}], "discount": "0", "total": "15000.00"}'::jsonb),
  'la huella no cambia por cómo se escribe un número');
select isnt(public.mechanic_job_quote_content_hash_internal(
    '{"lines": [{"name": "Cadena", "quantity": 1, "unit_price": 15000, "total": 15000}], "discount": 0, "total": 15000}'::jsonb),
  public.mechanic_job_quote_content_hash_internal(
    '{"lines": [{"name": "Cadena KMC", "quantity": 1, "unit_price": 15000, "total": 15000}], "discount": 0, "total": 15000}'::jsonb),
  'pero sí por otro nombre con el mismo total');

-- 11. Si anotar la versión falla, el aviso sale igual. La falla se simula
-- reemplazando la función dentro de esta transacción.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create or replace function public.mechanic_job_record_quote_version_internal(
  p_tenant_id uuid, p_job_id uuid, p_notice_id uuid, p_message_id uuid, p_actor uuid, p_at timestamptz)
returns public.mechanic_job_quote_versions
language plpgsql
as $fn$ begin raise exception 'falla de prueba'; end $fn$;
update public.workshop_customer_notices set state = 'pending', sent_at = null, message_id = null
 where id = 'b2500000-0000-4000-8000-000000000801';
select lives_ok(
  $$update public.workshop_customer_notices
       set state = 'sent', sent_at = now(), message_id = 'b2500000-0000-4000-8000-000000000701'
     where id = 'b2500000-0000-4000-8000-000000000801'$$,
  'anotar la versión nunca frena el aviso');

select * from finish();
rollback;
