-- 20261219057000. La agenda y la tabla sobre los mismos trabajos sintéticos.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('e5700000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (pg_temp.id(1), 'Taller', 'agenda@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(2), 'authenticated', 'authenticated', 'equipo-agenda@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(2);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.id(2), pg_temp.id(1), 'admin', '{}', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.id(3), pg_temp.id(1), 'agenda-telefono', 'Taller', true);
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select pg_temp.id(1), v.code, v.code, v.phase, v.n, false, true
  from (values ('COMENZAR', 'in_progress', 9), ('ESPERANDO_APROBACION', 'in_progress', 10),
               ('RETIRO_SIN_SERVICIO', 'complete', 11)) v(code, phase, n)
on conflict (tenant_id, code) do nothing;

-- Mismo estado, distintos pasos según lo armado, lo enviado y la respuesta.
create temporary table cases (
  n integer primary key, status text, total numeric, quote text, step text, kind text, label text, caption text
) on commit drop;
insert into cases values
  (1, 'PENDIENTE', 0, 'pending', 'diagnose', 'job_diagnose', 'diagnosticar', 'Diagnosticar la de'),
  (2, 'DIAGNOSTICO', 0, 'pending', 'prepare_quote', 'job_quote', 'armar el presupuesto', 'Falta armar el presupuesto'),
  (3, 'PENDIENTE', 17, 'pending', 'approve', 'job_workshop', 'que el cliente apruebe', 'Falta que el cliente apruebe'),
  (4, 'PENDIENTE', 17, 'approved', 'start', 'job_workshop', 'comenzar', 'Empezar la de'),
  (5, 'PENDIENTE', 17, 'rejected', 'release', 'job_workshop', 'que la retiren', 'Falta que la retiren'),
  (6, 'DIAGNOSTICO', 17, 'pending', 'send_quote', 'job_quote', 'enviar el presupuesto', 'Enviar el presupuesto a'),
  (7, 'DIAGNOSTICO', 17, 'pending', 'resend_quote', 'job_quote', 'reenviar el presupuesto', 'Reenviar el presupuesto a'),
  (8, 'PENDIENTE', 11, 'approved', 'start', 'job_workshop', 'comenzar', 'Empezar la de'),
  (9, 'PENDIENTE', 11, 'pending', 'approve', 'job_no_answer', 'que el cliente apruebe', 'Persona no contesta'),
  (10, 'PENDIENTE', 0, 'pending', 'prepare_quote', 'job_quote', 'armar el presupuesto', 'Falta armar el presupuesto');

-- Sólo hechos de entrada. Ningún disparador de avisos, chat ni de facturación.
set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, phone, is_active)
select pg_temp.id(100+n), pg_temp.id(1), 'Persona ' || n, '+56 9 0000 000' || n, true from cases;
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select pg_temp.id(200+n), pg_temp.id(1), pg_temp.id(100+n), 'Marca', 'Modelo ' || n from cases;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind,
  intake_kind, quotation_status, quotation_valid_until, status, status_id, client_request, total_cost, status_updated_at, arrival_date)
select pg_temp.id(300+n), pg_temp.id(1), 'PG-AGENDA-' || n, pg_temp.id(100+n),
       case when n <> 10 then pg_temp.id(200+n) end,
       'quotation', 'quotation', case when n = 10 then 'unspecified' else 'bike' end, c.quote, now() + interval '2 days', c.status,
       (select id from public.job_statuses where tenant_id = pg_temp.id(1) and upper(code) = c.status limit 1),
       'Revisión', total, now(), case when n = 10 then now() - interval '15 days' else now() end from cases c;
insert into public.conversations (id, tenant_id, type, channel, counterparty_type)
values (pg_temp.id(4), pg_temp.id(1), 'support', 'whatsapp', 'customer');
insert into public.messages (id, tenant_id, conversation_id, content, metadata)
values (pg_temp.id(5), pg_temp.id(1), pg_temp.id(4), 'Presupuesto', '{"amount":11}');
insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, state, available_at, expires_at, sent_at, message_id)
select pg_temp.id(400+n), pg_temp.id(1), pg_temp.id(300+n), pg_temp.id(100+n), 'quote_ready', 'whatsapp',
       pg_temp.id(400+n), sent, 'sent', sent, sent + interval '1 day', sent, pg_temp.id(5)
  from (values (7, now()), (8, now() - interval '6 days'), (9, now() - interval '6 days')) v(n, sent);
insert into public.customer_visits (tenant_id, customer_id, job_id, purpose, expected_from, expected_to)
values (pg_temp.id(1), pg_temp.id(103), pg_temp.id(303), 'other', now(), now() + interval '1 hour');
set local session_replication_role = origin;

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(2))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(2)::text, true);
create temporary table agenda on commit drop as
select (a.data#>>'{job,id}')::uuid as job_id, a.kind, a.grp, a.rank, a.data#>>'{job,step}' as step,
       public.agent_today_line_internal(a.kind, a.data, now(), 'America/Santiago') as caption
  from public.agent_today_work_internal(pg_temp.id(1), pg_temp.id(2), now()) a;

select is((select count(*) from agenda), (select count(*) from cases), 'una sola tarea por trabajo, incluida la visita');
select is((select rank from agenda where job_id = pg_temp.id(303)), 3::numeric, 'la visita conserva su prioridad');
select is((select grp from agenda where job_id = pg_temp.id(310)), 'first',
          'la cotización sin bicicleta es alguien que espera un precio: no aguarda diez días en «Con calma» (20261231012000)');
select is((select count(*) from agenda where grp = 'first' and step in ('send_quote', 'resend_quote')), 2::bigint,
          'envío y reenvío conservan la prioridad');
select is(concat_ws('/', b.stage, b.next_step, b.needs_diagnosis, a.step, a.kind, starts_with(a.caption, c.caption)),
          concat_ws('/', 'recepcion', c.label, c.step = 'diagnose', c.step, c.kind, true),
          'tabla, clase y texto de Hoy coinciden para ' || c.step)
  from cases c
  left join public.workshop_board_v1() b on b.job_id = pg_temp.id(300+c.n)
  left join agenda a on a.job_id = pg_temp.id(300+c.n)
 order by c.n;

-- Códigos de otras configuraciones, pasos futuros y tarjetas de una versión anterior.
select is(split_part(public.agent_today_line_internal('job_diagnose',
            jsonb_build_object('job', jsonb_build_object('step', v.step, 'number', 'X')), now(), 'UTC'), ' · ', 1),
          v.caption, 'sin asumir que falta diagnosticar o terminar para ' || coalesce(v.step, 'un plan sin pasos'))
  from (values ('approve_phone', 'Falta que el cliente apruebe'), ('contacted', 'Falta contactar al cliente'),
               ('part_arrived', 'Falta que llegue el repuesto'), ('resume', 'Falta seguir: está en pausa'),
               ('approve_change', 'Falta que el cliente apruebe el cambio'), ('finish', 'Terminar la de X'),
               ('future_step', 'Falta revisar el trabajo'), (null, 'Falta revisar el trabajo')) v(step, caption);
select ok(public.agent_today_line_internal('job_workshop', '{"job":{"step":"approve","number":"X"},"said":{"step":"approve"}}',
          now(), 'UTC') like 'Registrar que X aprobó%', 'manda lo que ya se acordó en el chat');
select ok(public.agent_today_line_internal('job_quote', '{"job":{"step":"approve","number":"X"},"missing":{"sent":"2026-01-01"}}',
          now(), 'UTC') like 'Completar el presupuesto de X%', 'se conserva la alerta de un envío incompleto');
select ok(not has_function_privilege('authenticated', 'public.workshop_step_label_internal(text)', 'execute')
          and not has_function_privilege('anon', 'public.workshop_step_label_internal(text)', 'execute'),
          'el texto compartido sigue siendo interno');

-- Las tres entradas públicas deben poder armar el resultado sin darle
-- permiso directo al equipo sobre las funciones internas.
grant select on cases to authenticated;
set local role authenticated;
select is((select count(*) from public.workshop_board_v1() b
             join cases c on b.job_number = 'PG-AGENDA-' || c.n and b.next_step = c.label),
          (select count(*) from cases), 'la persona lee todos los pasos en la tabla');
select is((select count(*) from jsonb_array_elements(public.agent_today_v1()->'items') i
             join cases c on i#>>'{job,number}' = 'PG-AGENDA-' || c.n
                          and i#>>'{job,step}' = c.step and i->>'kind' = c.kind),
          (select count(*) from cases), 'la agenda entrega el paso y la tarjeta que abre la app');
select is((select count(*) from jsonb_array_elements(public.assistant_list_today_v1(20)->'items') i
             join cases c on starts_with(i->>'what', c.caption)
                          and strpos(i->>'what', 'PG-AGENDA-' || c.n) > 0),
          (select count(*) from cases), 'el asistente recibe la misma agenda con la acción correcta');
-- La tarjeta cambió, pero una postergación con la llave anterior sigue vigente.
select public.agent_today_mark_v1('job:' || pg_temp.id(303) || ':job_diagnose', 'job_diagnose',
                                  'later', now() + interval '3 hours');
select ok(not exists (select from jsonb_array_elements(public.agent_today_v1()->'items') i
                       where i#>>'{job,number}' = 'PG-AGENDA-3')
          and exists (select from public.workshop_board_v1() where job_number = 'PG-AGENDA-3'),
          'postergar oculta la prioridad de Hoy, nunca el trabajo de la tabla');
reset role;

select * from finish();
rollback;
