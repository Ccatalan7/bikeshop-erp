-- B1.1 del plan del ciclo del trabajo: la aprobación del cliente en un solo lugar.
begin;
select plan(22);

select has_table('public', 'mechanic_job_approvals', 'la aprobación es un hecho propio');
select ok((select relrowsecurity from pg_class where oid = 'public.mechanic_job_approvals'::regclass),
          'la aprobación se lee por taller');
select ok(not has_table_privilege('anon', 'public.mechanic_job_approvals', 'SELECT'),
          'nadie sin sesión la lee');
select ok(not has_table_privilege('authenticated', 'public.mechanic_job_approvals', 'INSERT'),
          'sólo se escribe por su comando');
select ok(has_function_privilege('authenticated',
            'public.register_mechanic_job_approval_v1(uuid,text,text,text)', 'EXECUTE'),
          'el ERP registra la aprobación por su comando');
select ok(not has_function_privilege('authenticated',
            'public.register_mechanic_job_approval_internal(uuid,text,text,numeric,jsonb,text,uuid,timestamptz,text,boolean)', 'EXECUTE'),
          'el comando interno sólo lo llaman los caminos de la base');

insert into public.tenants (id, shop_name, owner_email, timezone)
values ('a9900000-0000-4000-8000-000000000001', 'Aprobaciones', 'aprob@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'a9900000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
  'aprob-mesón@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()
);
insert into public.customers (id, tenant_id, name, is_active)
values ('a9900000-0000-4000-8000-000000000101', 'a9900000-0000-4000-8000-000000000001', 'Cliente Prueba', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, arrival_date, deadline,
  status, status_id, priority, client_request, total_cost, created_by
) values (
  'a9900000-0000-4000-8000-000000000201', 'a9900000-0000-4000-8000-000000000001', 'PG-APROB-1',
  'a9900000-0000-4000-8000-000000000101', null, now(), now() + interval '2 days',
  'PENDIENTE', null, 'NORMAL', 'Mantención', 40000, 'a9900000-0000-4000-8000-000000000011'
);

create temp table antes as
select status, quotation_status, approved_by_customer, total_cost
from public.mechanic_jobs where id = 'a9900000-0000-4000-8000-000000000201';

create temp table r1 as
select public.register_mechanic_job_approval_v1(
  'a9900000-0000-4000-8000-000000000201', 'in_person', 'Lo vio en el mesón', 'op-1') as r;

select is((select r->>'duplicate' from r1), 'false', 'registra la aprobación');
select is((select count(*)::int from public.mechanic_job_approvals
           where job_id = 'a9900000-0000-4000-8000-000000000201'), 1, 'queda un solo hecho');
select is((select approved_total from public.mechanic_job_approvals where operation_key = 'op-1'),
          (select total_cost from antes), 'el monto aprobado es el total del trabajo');
select ok((select snapshot ? 'items' from public.mechanic_job_approvals where operation_key = 'op-1'),
          'guarda la foto del trabajo');
select ok(exists (select 1 from public.mechanic_job_timeline
                  where job_id = 'a9900000-0000-4000-8000-000000000201'
                    and event_type = 'approved'
                    and description like 'Aprobado · En persona%'),
          'el historial lo dice una vez, con el canal');
select is((select (status, quotation_status, approved_by_customer)::text
           from public.mechanic_jobs where id = 'a9900000-0000-4000-8000-000000000201'),
          (select (status, quotation_status, approved_by_customer)::text from antes),
          'aprobar no mueve el estado ni congela el presupuesto');

select is((public.register_mechanic_job_approval_v1(
            'a9900000-0000-4000-8000-000000000201', 'in_person', null, 'op-1'))->>'duplicate',
          'true', 'la misma operación no se registra dos veces');
select throws_ok(
  $$select public.register_mechanic_job_approval_v1('a9900000-0000-4000-8000-000000000201', 'paloma', null, null)$$,
  '22023', null, 'un canal desconocido se rechaza');
select throws_ok(
  $$select public.register_mechanic_job_approval_v1('a9900000-0000-4000-8000-000000000201', 'whatsapp_button', null, null)$$,
  '22023', null, 'el botón de WhatsApp sólo entra por su camino');

select is((select difference from public.mechanic_job_approval_states_v1(
             array['a9900000-0000-4000-8000-000000000201'::uuid])), 0::numeric,
          'sin cambios, la diferencia es cero');

select public.register_mechanic_job_approval_internal(
  'a9900000-0000-4000-8000-000000000201', 'whatsapp_button', 'quote',
  (select total_cost - 12000 from antes), '{}'::jsonb, null, null,
  now() + interval '1 minute', 'op-2', true);
select is((select difference from public.mechanic_job_approval_states_v1(
             array['a9900000-0000-4000-8000-000000000201'::uuid])), 12000::numeric,
          'la lectura compara lo aprobado con el total de hoy');

select throws_ok(
  $$update public.mechanic_job_approvals set approved_total = 1 where operation_key = 'op-1'$$,
  '23514', null, 'una aprobación no se edita');

create temp table r2 as
select public.undo_mechanic_job_approval_v1(
  (select id from public.mechanic_job_approvals where operation_key = 'op-2'), 'Se marcó por error') as r;
select ok((select r->>'undone_at' from r2) is not null, 'se deshace');
select is((select channel from public.mechanic_job_approval_states_v1(
             array['a9900000-0000-4000-8000-000000000201'::uuid])), 'in_person',
          'deshecha, vuelve a mandar la aprobación anterior');
select is((public.undo_mechanic_job_approval_v1(
            (select id from public.mechanic_job_approvals where operation_key = 'op-2'), null))->>'duplicate',
          'true', 'deshacer dos veces no hace nada');
select ok(exists (select 1 from public.mechanic_job_timeline
                  where job_id = 'a9900000-0000-4000-8000-000000000201'
                    and event_type = 'approval_undone'),
          'el historial anota que se deshizo');

select * from finish();
rollback;
