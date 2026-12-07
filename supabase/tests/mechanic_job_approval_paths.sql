-- B1.2 del plan del ciclo del trabajo: todos los caminos escriben la
-- aprobación por el mismo comando, y la línea «aprobado» del historial la
-- escribe sólo ese comando. La revisión de Claude se prueba en
-- chat_review_act.sql (necesita la forma de producción:
-- scripts/db/test_production_shape.sh). Datos sintéticos, con rollback.
begin;
select plan(19);

select ok(not has_function_privilege('authenticated',
            'public.mechanic_job_register_messaging_approval_internal(uuid,text,text,jsonb,text,timestamptz,uuid,text)', 'EXECUTE'),
          'el sí por mensajería sólo lo anotan los caminos de la base');
select ok(not has_function_privilege('authenticated',
            'public.mechanic_job_quotation_approval_fallback_internal(uuid,uuid,text)', 'EXECUTE'),
          'el «En el ERP» sólo lo anota el comando de la cotización');
select ok(not has_function_privilege('authenticated',
            'public.undo_mechanic_job_approval_internal(uuid,text,uuid)', 'EXECUTE'),
          'deshacer por dentro no se llama desde la app');

insert into public.tenants (id, shop_name, owner_email, timezone)
values ('b1200000-0000-4000-8000-000000000001', 'Caminos', 'caminos@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'b1200000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
  'caminos@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()
);
insert into public.customers (id, tenant_id, name, is_active)
values ('b1200000-0000-4000-8000-000000000101', 'b1200000-0000-4000-8000-000000000001', 'Cliente Caminos', true);
-- Los estados del sistema vienen con el taller; COMENZAR es del taller.
insert into public.job_statuses (tenant_id, name, code, phase, sort_order)
values ('b1200000-0000-4000-8000-000000000001', 'Comenzar', 'COMENZAR', 'in_progress', 4)
on conflict (tenant_id, code) do nothing;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, job_type, quotation_status,
  quotation_valid_until, status, priority, client_request, total_cost, created_by
) values
  ('b1200000-0000-4000-8000-000000000201', 'b1200000-0000-4000-8000-000000000001', 'PG-B12-1',
   'b1200000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', 'NORMAL', 'Mantención', 40000, 'b1200000-0000-4000-8000-000000000011'),
  ('b1200000-0000-4000-8000-000000000202', 'b1200000-0000-4000-8000-000000000001', 'PG-B12-2',
   'b1200000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', 'NORMAL', 'Frenos', 25000, 'b1200000-0000-4000-8000-000000000011');
-- Un presupuesto se aprueba con al menos una línea.
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values
  ('b1200000-0000-4000-8000-000000000001', 'b1200000-0000-4000-8000-000000000201',
   'Mantención', 'service', 1, 40000, 40000, 'none'),
  ('b1200000-0000-4000-8000-000000000001', 'b1200000-0000-4000-8000-000000000202',
   'Frenos', 'service', 1, 25000, 25000, 'none');

-- El «Aprobada» del ERP, sin canal.
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'approved', null,
  'b1200000-0000-4000-8000-0000000009a1');
select is((select string_agg(channel || ':' || scope || ':' || approved_total::bigint::text, ',')
             from public.mechanic_job_approvals
            where job_id = 'b1200000-0000-4000-8000-000000000201'),
          'erp:quote:40000', 'el «Aprobada» del ERP queda como «En el ERP» con el total');
select is((select string_agg(description, ' | ')
             from public.mechanic_job_timeline
            where job_id = 'b1200000-0000-4000-8000-000000000201'
              and event_type = 'approved'),
          'Aprobado · En el ERP · $40.000',
          'el historial lo dice una sola vez: el disparador ya no escribe la suya');

-- Reabrir y aprobar otra vez sin cambiar el total no anota otra.
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'pending', 'Se revisa',
  'b1200000-0000-4000-8000-0000000009a2');
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'approved', null,
  'b1200000-0000-4000-8000-0000000009a3');
select is((select count(*)::int from public.mechanic_job_approvals
            where job_id = 'b1200000-0000-4000-8000-000000000201'),
          1, 'el mismo total ya aprobado no se anota dos veces');

-- Con otro total, es un cambio aprobado.
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'pending', 'Se agrega un repuesto',
  'b1200000-0000-4000-8000-0000000009a4');
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b1200000-0000-4000-8000-000000000001', 'b1200000-0000-4000-8000-000000000201',
  'Repuesto', 'service', 1, 15000, 15000, 'none');
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'approved', null,
  'b1200000-0000-4000-8000-0000000009a5');
select is((select channel || ':' || scope || ':' || approved_total::bigint::text
             from public.mechanic_job_approvals
            where job_id = 'b1200000-0000-4000-8000-000000000201'
            order by created_at desc limit 1),
          'erp:change:55000', 'otro total es un cambio aprobado');
select ok(exists (select 1 from public.mechanic_job_timeline
                   where job_id = 'b1200000-0000-4000-8000-000000000201'
                     and event_type = 'approved'
                     and description = 'Cambio aprobado · En el ERP · $55.000'),
          'el historial dice que es un cambio');

-- El botón de WhatsApp anota su canal con el monto de la tarjeta, y el
-- comando de la cotización ya no anota «En el ERP».
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'pending', 'Se cambia la cubierta',
  'b1200000-0000-4000-8000-0000000009a6');
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b1200000-0000-4000-8000-000000000001', 'b1200000-0000-4000-8000-000000000201',
  'Cubierta', 'service', 1, 5000, 5000, 'none');
create temp table boton as
select public.mechanic_job_register_messaging_approval_internal(
  'b1200000-0000-4000-8000-000000000201', 'whatsapp_button', '58000',
  '{"card_message_id": "tarjeta"}'::jsonb, 'whatsapp-button:wamid.B12') as r;
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'approved', 'Cotización aprobada por cliente vía WhatsApp (wamid.B12)',
  'b1200000-0000-4000-8000-0000000009a7');
select is((select (r->>'channel') || ':' || (r->>'scope') || ':' || (r->>'approved_total')::numeric::bigint from boton),
          'whatsapp_button:change:58000', 'el botón anota el monto que vio el cliente');
select is((select count(*)::int from public.mechanic_job_approvals
            where job_id = 'b1200000-0000-4000-8000-000000000201'
              and channel = 'erp'),
          2, 'y la cotización no anota otro «En el ERP» por el mismo sí');
select is((select difference from public.mechanic_job_approval_states_v1(
             array['b1200000-0000-4000-8000-000000000201'::uuid])),
          2000::numeric, 'la lectura muestra lo que falta aprobar');

-- El mismo sí por otro camino no se anota dos veces.
select is((public.mechanic_job_register_messaging_approval_internal(
             'b1200000-0000-4000-8000-000000000201', 'customer_link', '58000',
             '{}'::jsonb, 'customer-link:B12'))->>'duplicate',
          'true', 'el mismo monto por otro camino es la misma aprobación');
select is((public.mechanic_job_register_messaging_approval_internal(
             'b1200000-0000-4000-8000-000000000201', 'whatsapp_button', 'no es plata',
             '{}'::jsonb, 'whatsapp-button:wamid.B12-2'))->>'approved_total',
          '60000.00', 'sin monto en la tarjeta, vale el total de hoy');

-- Un coworker que registra la aprobación queda como su autor, también en el
-- historial (la llave del autor apuntaba a customers).
delete from public.user_profiles where user_id = 'b1200000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values ('b1200000-0000-4000-8000-000000000011', 'b1200000-0000-4000-8000-000000000001',
        'admin', '{}', true);
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b1200000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b1200000-0000-4000-8000-000000000011', true);
create temp table meson as
select public.register_mechanic_job_approval_v1(
  'b1200000-0000-4000-8000-000000000202', 'in_person', 'Lo aprobó en el mesón', 'b12-meson') as r;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select line.created_by::text || ':' || line.description
             from public.mechanic_job_timeline line
            where line.job_id = 'b1200000-0000-4000-8000-000000000202'
              and line.event_type = 'approved'),
          'b1200000-0000-4000-8000-000000000011:Aprobado · En persona · $25.000 · Lo aprobó en el mesón',
          'la línea del historial lleva a quien la registró y su nota');
select is((public.undo_mechanic_job_approval_internal(
             (select id from public.mechanic_job_approvals where operation_key = 'b12-meson'),
             'Se registró en el trabajo equivocado',
             'b1200000-0000-4000-8000-000000000011'))->>'duplicate',
          'false', 'deshacer con autor también se anota');

-- Un rechazo no deshace lo aprobado antes.
select public.transition_mechanic_job_quotation(
  'b1200000-0000-4000-8000-000000000201', 'rejected', 'No quiso la cubierta',
  'b1200000-0000-4000-8000-0000000009a8');
select is((select count(*)::int from public.mechanic_job_approvals
            where job_id = 'b1200000-0000-4000-8000-000000000201'
              and undone_at is null),
          4, 'un rechazo no deshace lo que el cliente ya aprobó');

-- Deshacer desde el ERP sigue igual.
select is((public.undo_mechanic_job_approval_v1(
             (select id from public.mechanic_job_approvals where operation_key = 'whatsapp-button:wamid.B12-2'),
             'Era de prueba'))->>'duplicate',
          'false', 'deshacer desde el ERP pasa por el mismo camino');

-- La sombra: quién entró al taller sin una aprobación vigente.
select public.transition_mechanic_job_status(
  'b1200000-0000-4000-8000-000000000202',
  (select id from public.job_statuses
    where tenant_id = 'b1200000-0000-4000-8000-000000000001' and code = 'COMENZAR'),
  'b12-sombra-2');
select public.transition_mechanic_job_status(
  'b1200000-0000-4000-8000-000000000201',
  (select id from public.job_statuses
    where tenant_id = 'b1200000-0000-4000-8000-000000000001' and code = 'COMENZAR'),
  'b12-sombra-1');
select is((select entered_without_approval::text || ':' || was_quotation::text
             from public.mechanic_job_workshop_entries
            where job_id = 'b1200000-0000-4000-8000-000000000202'),
          'true:true', 'la sombra ve el trabajo que entró al taller sin aprobación');
select is((select entered_without_approval::text || ':' || approval_channel
             from public.mechanic_job_workshop_entries
            where job_id = 'b1200000-0000-4000-8000-000000000201'),
          'false:whatsapp_button', 'y el que entró con su aprobación, con el canal');

select * from finish();
rollback;
