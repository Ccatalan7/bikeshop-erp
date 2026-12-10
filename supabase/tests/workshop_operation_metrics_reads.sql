begin;
select plan(62);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Métricas de operación del taller (20261210081853): los tramos de cada
-- trabajo, el detalle de «Etapa» y los agregados de la sección. Todo es
-- sintético, en diciembre de 2026 (Chile, -03 en verano). El taller abre de
-- lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30; el
-- viernes 25 es Navidad y cierra. Los tramos se miden el martes 15 a las
-- 12:00, salvo donde se dice.

insert into public.chile_public_holidays (holiday_date, name, source) values
  ('2026-12-25', 'Navidad', 'prueba')
on conflict (holiday_date) do nothing;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b4910000-0000-4000-8000-000000000001', 'Tramos', 'tramos@example.invalid', 'America/Santiago', true),
  ('b4910000-0000-4000-8000-000000000002', 'Otro taller', 'otro-tramos@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.website_settings (tenant_id, key, value)
select tenant.id, 'business_hours_json', jsonb_build_object('periods',
    jsonb_build_array(
      jsonb_build_object('open', jsonb_build_object('day', 1, 'time', '1030'), 'close', jsonb_build_object('day', 1, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 2, 'time', '1030'), 'close', jsonb_build_object('day', 2, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 3, 'time', '1030'), 'close', jsonb_build_object('day', 3, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 4, 'time', '1030'), 'close', jsonb_build_object('day', 4, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 5, 'time', '1030'), 'close', jsonb_build_object('day', 5, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 6, 'time', '1030'), 'close', jsonb_build_object('day', 6, 'time', '1530')))
  )::text
  from (values ('b4910000-0000-4000-8000-000000000001'::uuid), ('b4910000-0000-4000-8000-000000000002'::uuid)) as tenant(id);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b4910000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'tramos-a@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b4910000-0000-4000-8000-000000000092', 'authenticated', 'authenticated',
   'tramos-b@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('b4910000-0000-4000-8000-000000000091', 'b4910000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb),
  ('b4910000-0000-4000-8000-000000000092', 'b4910000-0000-4000-8000-000000000002', 'mechanic', '{}'::jsonb);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b4910000-0000-4000-8000-000000000011', 'b4910000-0000-4000-8000-000000000001', 'Ana Tramo', true),
  ('b4910000-0000-4000-8000-000000000012', 'b4910000-0000-4000-8000-000000000001', 'Test Cliente', true),
  ('b4910000-0000-4000-8000-000000000013', 'b4910000-0000-4000-8000-000000000002', 'Otra Clienta', true);

-- Los estados con su etapa y lo que hacen, como los de Viñabike.
set local session_replication_role = replica;
insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active)
select gen_random_uuid(), tenant.id, v.code, v.code, v.phase, v.sort_order, false, true
  from (values ('b4910000-0000-4000-8000-000000000001'::uuid), ('b4910000-0000-4000-8000-000000000002'::uuid)) as tenant(id)
 cross join (values
    ('PENDIENTE', 'todo', 0),
    ('ESPERANDO_APROBACION', 'in_progress', 1),
    ('COMENZAR', 'in_progress', 2),
    ('EN_CURSO', 'in_progress', 3),
    ('EN_PAUSA', 'in_progress', 4),
    ('FINALIZADO', 'complete', 5),
    ('ENTREGADO', 'complete', 6),
    ('CANCELADO', 'complete', 7)
  ) as v(code, phase, sort_order)
 where not exists (
   select 1 from public.job_statuses existing
    where existing.tenant_id = tenant.id and existing.code = v.code);
update public.job_statuses status
   set stage = case status.code
                 when 'PENDIENTE' then 'recepcion'
                 when 'ESPERANDO_APROBACION' then 'con_cliente'
                 when 'FINALIZADO' then 'para_retirar'
                 when 'ENTREGADO' then 'cerrado'
                 when 'CANCELADO' then 'cerrado'
                 else 'taller' end,
       triggers_start = status.code = 'EN_CURSO',
       triggers_completion = status.code = 'FINALIZADO',
       triggers_delivery = status.code = 'ENTREGADO'
 where status.tenant_id in ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000002')
   and status.code in ('PENDIENTE', 'ESPERANDO_APROBACION', 'COMENZAR', 'EN_CURSO', 'EN_PAUSA',
                       'FINALIZADO', 'ENTREGADO', 'CANCELADO');
create temporary table st on commit drop as
select tenant_id, code, id, stage from public.job_statuses
 where tenant_id in ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000002');

-- Los trabajos, sembrados sin sus comandos ni sus disparadores.
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type,
  workflow_kind, intake_kind, status, status_id, approved_by_customer, quotation_status,
  client_request, total_cost, arrival_date, created_by)
select v.id::uuid, v.tenant::uuid, v.customer::uuid, v.number, 'service',
       v.workflow, 'bike', v.code,
       (select st.id from st where st.tenant_id = v.tenant::uuid and st.code = v.code),
       false, case when v.workflow = 'quotation' then 'pending' end, 'Mantención', 20000,
       v.arrival::timestamptz, 'b4910000-0000-4000-8000-000000000091'
  from (values
    -- T1: presupuesto enviado al mediodía, aprobado con el botón a las 15:00.
    ('b4910000-0000-4000-8000-000000000201', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T1', 'quotation', 'COMENZAR', '2026-12-14 10:00:00-03'),
    -- T2: presupuesto enviado a las 11:00, sin respuesta.
    ('b4910000-0000-4000-8000-000000000202', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T2', 'quotation', 'ESPERANDO_APROBACION', '2026-12-14 10:00:00-03'),
    -- T3: recién recibida.
    ('b4910000-0000-4000-8000-000000000203', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T3', 'quotation', 'PENDIENTE', '2026-12-14 10:00:00-03'),
    -- T4: «Comenzar» antes de enviar su presupuesto (PG-00744 antes del 9-dic).
    ('b4910000-0000-4000-8000-000000000204', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T4', 'quotation', 'COMENZAR', '2026-12-14 10:00:00-03'),
    -- T5: en pausa desde las 16:00.
    ('b4910000-0000-4000-8000-000000000205', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T5', 'service', 'EN_PAUSA', '2026-12-14 10:00:00-03'),
    -- T6: «Comenzar» a las 18:10: empieza en la apertura siguiente.
    ('b4910000-0000-4000-8000-000000000206', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T6', 'service', 'COMENZAR', '2026-12-14 10:00:00-03'),
    -- T7: «En curso» a las 11:00, lista a las 17:00.
    ('b4910000-0000-4000-8000-000000000207', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T7', 'service', 'FINALIZADO', '2026-12-14 10:00:00-03'),
    -- T8: lista a las 13:00 y entregada el martes a las 11:00.
    ('b4910000-0000-4000-8000-000000000208', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T8', 'service', 'ENTREGADO', '2026-12-14 10:00:00-03'),
    -- T9: del otro taller.
    ('b4910000-0000-4000-8000-000000000209', 'b4910000-0000-4000-8000-000000000002', 'b4910000-0000-4000-8000-000000000013', 'PG-T9', 'service', 'COMENZAR', '2026-12-14 10:00:00-03'),
    -- T10: de prueba.
    ('b4910000-0000-4000-8000-000000000210', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000012', 'PG-T10', 'service', 'EN_CURSO', '2026-12-14 10:00:00-03'),
    -- T11: lista a las 12:00 y reabierta a las 14:00.
    ('b4910000-0000-4000-8000-000000000211', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T11', 'service', 'EN_CURSO', '2026-12-14 10:00:00-03'),
    -- T12: recibida antes de Navidad; el presupuesto sale el sábado.
    ('b4910000-0000-4000-8000-000000000212', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T12', 'quotation', 'COMENZAR', '2026-12-24 12:00:00-03'),
    -- T13 y T14: de noviembre, para leer con la hora de verdad.
    ('b4910000-0000-4000-8000-000000000213', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000011', 'PG-T13', 'service', 'COMENZAR', '2026-11-02 10:00:00-03'),
    ('b4910000-0000-4000-8000-000000000214', 'b4910000-0000-4000-8000-000000000002', 'b4910000-0000-4000-8000-000000000013', 'PG-T14', 'service', 'COMENZAR', '2026-11-02 10:00:00-03')
  ) as v(id, tenant, customer, number, workflow, code, arrival);

insert into public.mechanic_job_status_transitions (id, tenant_id, job_id, occurred_at,
  to_status, to_status_id, to_phase, to_triggers_start, to_triggers_completion,
  to_triggers_delivery, actor_user_id)
select gen_random_uuid(), v.tenant::uuid, v.job::uuid, v.at::timestamptz, v.code,
       (select st.id from st where st.tenant_id = v.tenant::uuid and st.code = v.code),
       case v.code when 'PENDIENTE' then 'todo'
                   when 'FINALIZADO' then 'complete' when 'ENTREGADO' then 'complete'
                   else 'in_progress' end,
       v.code = 'EN_CURSO', v.code = 'FINALIZADO', v.code = 'ENTREGADO',
       'b4910000-0000-4000-8000-000000000091'
  from (values
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000201', '2026-12-14 15:05:00-03', 'COMENZAR'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000202', '2026-12-14 11:00:00-03', 'ESPERANDO_APROBACION'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000204', '2026-12-14 11:00:00-03', 'COMENZAR'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000205', '2026-12-14 16:00:00-03', 'EN_PAUSA'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000206', '2026-12-14 18:10:00-03', 'COMENZAR'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000207', '2026-12-14 11:00:00-03', 'EN_CURSO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000207', '2026-12-14 17:00:00-03', 'FINALIZADO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000208', '2026-12-14 11:00:00-03', 'EN_CURSO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000208', '2026-12-14 13:00:00-03', 'FINALIZADO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000208', '2026-12-15 11:00:00-03', 'ENTREGADO'),
    ('b4910000-0000-4000-8000-000000000002', 'b4910000-0000-4000-8000-000000000209', '2026-12-14 11:00:00-03', 'COMENZAR'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000210', '2026-12-14 11:00:00-03', 'EN_CURSO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000211', '2026-12-14 10:45:00-03', 'EN_CURSO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000211', '2026-12-14 12:00:00-03', 'FINALIZADO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000211', '2026-12-14 14:00:00-03', 'EN_CURSO'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000212', '2026-12-24 13:00:00-03', 'ESPERANDO_APROBACION'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000212', '2026-12-26 12:30:00-03', 'COMENZAR'),
    ('b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000213', '2026-11-02 11:00:00-03', 'COMENZAR'),
    ('b4910000-0000-4000-8000-000000000002', 'b4910000-0000-4000-8000-000000000214', '2026-11-02 11:00:00-03', 'COMENZAR')
  ) as v(tenant, job, at, code);

insert into public.mechanic_job_approvals (id, tenant_id, job_id, scope, channel, actor_id,
  approved_at, operation_key) values
  ('b4910000-0000-4000-8000-000000000401', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000201',
   'quote', 'whatsapp_button', null, '2026-12-14 15:00:00-03', 'tramos-t1'),
  ('b4910000-0000-4000-8000-000000000402', 'b4910000-0000-4000-8000-000000000001', 'b4910000-0000-4000-8000-000000000212',
   'quote', 'whatsapp_button', null, '2026-12-26 12:00:00-03', 'tramos-t12');

insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, state, available_at, expires_at, sent_at)
select gen_random_uuid(), 'b4910000-0000-4000-8000-000000000001', v.job::uuid,
       'b4910000-0000-4000-8000-000000000011', 'quote_ready', 'whatsapp', gen_random_uuid(),
       v.at::timestamptz, 'sent', v.at::timestamptz, v.at::timestamptz + interval '1 day', v.at::timestamptz
  from (values
    ('b4910000-0000-4000-8000-000000000201', '2026-12-14 12:00:00-03'),
    ('b4910000-0000-4000-8000-000000000202', '2026-12-14 11:00:00-03'),
    ('b4910000-0000-4000-8000-000000000212', '2026-12-26 11:00:00-03')
  ) as v(job, at);
set local session_replication_role = origin;

create temporary table tramo on commit drop as
select j.job_number, t.*
  from public.mechanic_job_tramos_internal_v1('b4910000-0000-4000-8000-000000000001', null,
         '2026-12-15 12:00:00-03') t
  join public.mechanic_jobs j on j.id = t.job_id;
create temporary table en_curso on commit drop as
select tramo.job_number, tramo.kind, tramo.owner, tramo.starts_at, tramo.source
  from tramo where tramo.ongoing;

-- ---------------------------------------------------------------------------
-- El tramo en curso de cada trabajo (la celda «Etapa»)
-- ---------------------------------------------------------------------------

select is((select string_agg(distinct job_number collate "C", ',' order by job_number collate "C") from tramo),
  'PG-T1,PG-T10,PG-T11,PG-T13,PG-T2,PG-T3,PG-T4,PG-T5,PG-T6,PG-T7,PG-T8',
  'los trabajos del taller recibidos hasta esa hora, sin los del otro taller');
select is((select kind || ' ' || owner || ' ' || starts_at::text from en_curso where job_number = 'PG-T1'),
  'cola taller ' || '2026-12-14 15:00:00-03'::timestamptz::text,
  'aprobado y sin empezar: en cola desde el sí');
select is((select kind || ' ' || owner || ' ' || starts_at::text from en_curso where job_number = 'PG-T2'),
  'con_cliente cliente ' || '2026-12-14 11:00:00-03'::timestamptz::text,
  'presupuesto enviado sin respuesta: con el cliente desde el envío');
select is((select kind || ' ' || owner from en_curso where job_number = 'PG-T3'),
  'por_diagnosticar taller', 'recién recibida: por diagnosticar');
select is((select kind || ' ' || starts_at::text from en_curso where job_number = 'PG-T4'),
  'por_enviar ' || '2026-12-14 10:00:00-03'::timestamptz::text,
  '«Comenzar» antes del presupuesto no es la cola: el presupuesto sigue por enviar');
select is((select kind || ' ' || starts_at::text from en_curso where job_number = 'PG-T5'),
  'pausa ' || '2026-12-14 16:00:00-03'::timestamptz::text, 'en pausa desde que se marcó');
select is((select kind || ' ' || starts_at::text || ' ' || source from en_curso where job_number = 'PG-T6'),
  'en_curso ' || '2026-12-15 10:30:00-03'::timestamptz::text || ' inferido',
  '«Comenzar» a las 18:10: en curso desde la apertura siguiente, inferido');
select is((select kind || ' ' || owner || ' ' || starts_at::text from en_curso where job_number = 'PG-T7'),
  'por_retirar cliente ' || '2026-12-14 17:00:00-03'::timestamptz::text, 'lista: por retirar, del cliente');
select is((select count(*)::integer from en_curso where job_number = 'PG-T8'), 0,
  'entregada: ningún tramo en curso');
select is((select kind || ' ' || starts_at::text from en_curso where job_number = 'PG-T11'),
  'en_curso ' || '2026-12-14 14:00:00-03'::timestamptz::text, 'reabierta: el retrabajo desde que volvió al taller');
select is((select kind from en_curso where job_number = 'PG-T10'), 'en_curso',
  'un trabajo de prueba también tiene su tramo: lo que se excluye es el agregado');
select is((select count(*)::integer from tramo t
            where t.ongoing
            group by t.job_id order by count(*) desc limit 1), 1,
  'a lo más un tramo en curso por trabajo');

-- ---------------------------------------------------------------------------
-- Los tramos de cada trabajo, sin huecos ni cruces
-- ---------------------------------------------------------------------------

select is((select string_agg(kind || ':' || owner, ' ' order by seq) from tramo where job_number = 'PG-T1'),
  'respuesta:taller decision:cliente cola:taller', 'T1: respuesta, decisión y cola');
select is((select string_agg(kind, ' ' order by seq) from tramo where job_number = 'PG-T5'),
  'cola pausa', 'T5: la pausa sale de la cola');
select is((select string_agg(kind, ' ' order by seq) from tramo where job_number = 'PG-T6'),
  'cola en_curso', 'T6: cola hasta el inicio estimado');
select is((select string_agg(kind, ' ' order by seq) from tramo where job_number = 'PG-T8'),
  'cola en_curso por_retirar', 'T8: cola, en curso y por retirar hasta la entrega');
select is((select max(ends_at) from tramo where job_number = 'PG-T8'), '2026-12-15 11:00:00-03'::timestamptz,
  'el último tramo de un cerrado termina en la entrega');
select is((select string_agg(kind, ' ' order by seq) from tramo where job_number = 'PG-T11'),
  'cola en_curso por_retirar en_curso', 'T11: lista, reabierta y otra vez en curso');
select is((select count(*)::integer from tramo a join tramo b
             on a.job_id = b.job_id and a.seq + 1 = b.seq
            where a.ends_at <> b.starts_at), 0,
  'cada tramo empieza donde termina el anterior');
select is((select count(*)::integer from tramo where ends_at <= starts_at), 0, 'ningún tramo vacío');

-- ---------------------------------------------------------------------------
-- Las horas de taller abierto
-- ---------------------------------------------------------------------------

create temporary table reloj on commit drop as
select array_agg(c.opens_at order by c.opens_at) as o,
       array_agg(c.closes_at order by c.opens_at) as c,
       array_agg(c.before_seconds order by c.opens_at) as b
  from public.workshop_open_clock_internal('b4910000-0000-4000-8000-000000000001',
         '2026-12-14 00:00:00-03', '2026-12-28 23:00:00-03') c;
select is((select round((public.workshop_open_position_internal(o, c, b, '2026-12-15 12:00:00-03')
                        - public.workshop_open_position_internal(o, c, b, '2026-12-14 15:00:00-03')) / 3600.0, 2)
             from reloj), 5.50::numeric, 'del lunes 15:00 al martes 12:00: 4 h + 1,5 h abiertas');
select is((select round((public.workshop_open_position_internal(o, c, b, '2026-12-26 11:00:00-03')
                        - public.workshop_open_position_internal(o, c, b, '2026-12-24 12:00:00-03')) / 3600.0, 2)
             from reloj), 7.50::numeric, 'Navidad cierra: del jueves 12:00 al sábado 11:00 son 7,5 h');
select is((select round((public.workshop_open_position_internal(o, c, b, '2026-12-14 09:00:00-03')
                        - public.workshop_open_position_internal(o, c, b, '2026-12-13 20:00:00-03')) / 3600.0, 2)
             from reloj), 0.00::numeric, 'con el taller cerrado no corre');
select is((select round((public.workshop_open_position_internal(o, c, b, '2026-12-28 12:00:00-03')
                         - public.workshop_open_position_internal(o, c, b, '2026-12-14 10:00:00-03')) / 3600.0, 2)
             from reloj),
  (select public.workshop_open_hours_internal('b4910000-0000-4000-8000-000000000001',
            '2026-12-14 10:00:00-03', '2026-12-28 12:00:00-03')),
  'el reloj da lo mismo que workshop_open_hours_internal');

-- ---------------------------------------------------------------------------
-- El detalle de un trabajo
-- ---------------------------------------------------------------------------

create temporary table detalle on commit drop as
select public.workshop_job_stage_detail_internal_v1('b4910000-0000-4000-8000-000000000001',
         'b4910000-0000-4000-8000-000000000201', '2026-12-15 12:00:00-03') as t1,
       public.workshop_job_stage_detail_internal_v1('b4910000-0000-4000-8000-000000000001',
         'b4910000-0000-4000-8000-000000000212', '2026-12-28 12:00:00-03') as t12,
       public.workshop_job_stage_detail_internal_v1('b4910000-0000-4000-8000-000000000001',
         'b4910000-0000-4000-8000-000000000208', '2026-12-15 12:00:00-03') as t8,
       public.workshop_job_stage_detail_internal_v1('b4910000-0000-4000-8000-000000000001',
         'b4910000-0000-4000-8000-000000000204', '2026-12-15 12:00:00-03') as t4,
       public.workshop_job_stage_detail_internal_v1('b4910000-0000-4000-8000-000000000001',
         'b4910000-0000-4000-8000-000000000211', '2026-12-15 12:00:00-03') as t11,
       public.workshop_job_stage_detail_internal_v1('b4910000-0000-4000-8000-000000000002',
         'b4910000-0000-4000-8000-000000000201', '2026-12-15 12:00:00-03') as ajeno;

select is((select string_agg(e ->> 'kind', ' ' order by n) from detalle,
             jsonb_array_elements(t1 -> 'events') with ordinality as x(e, n)),
  'recibida presupuesto_enviado aprobado comenzar', 'T1: los hitos en orden, «Comenzar» como marca');
select is((select (t1 -> 'events' -> 2 ->> 'channel') || ' ' || (t1 -> 'events' -> 2 ->> 'origin') from detalle),
  'whatsapp_button aprobacion', 'la aprobación dice su canal y que viene del registro');
select is((select string_agg((s ->> 'kind') || '=' || (s ->> 'open_hours'), ' ' order by n) from detalle,
             jsonb_array_elements(t1 -> 'segments') with ordinality as x(s, n)),
  'respuesta=1.50 decision=3.00 cola=5.50', 'T1: cada tramo con sus horas de taller abierto');
select is((select (t1 -> 'current' ->> 'kind') || ' ' || (t1 -> 'current' ->> 'open_hours') from detalle),
  'cola 5.50', 'el tramo en curso del detalle es el de la celda');
select is((select (t1 -> 'totals' ->> 'taller') || ' ' || (t1 -> 'totals' ->> 'cliente') from detalle),
  '7.00 3.00', 'las horas del taller y del cliente');
select is((select (t1 ->> 'calendar_days')::numeric from detalle), 1.08::numeric, '1,08 días calendario desde la recepción');
select is((select (t12 -> 'segments' -> 0 -> 'closed_days' -> 0 ->> 'day')
                 || ' ' || jsonb_array_length(t12 -> 'segments' -> 0 -> 'closed_days') from detalle),
  '2026-12-25 1', 'la respuesta del presupuesto cruzó Navidad, y sólo Navidad');
select is((select (t12 -> 'segments' -> 0 ->> 'open_hours') from detalle), '7.50',
  'y Navidad no suma horas');
select is((select string_agg((s ->> 'kind') || '=' || (s ->> 'open_hours'), ' ' order by n) from detalle,
             jsonb_array_elements(t12 -> 'segments') with ordinality as x(s, n)),
  'respuesta=7.50 decision=1.00 cola=5.00', 'T12: el domingo tampoco suma');
select is((select t8 -> 'current' from detalle), 'null'::jsonb, 'un cerrado no tiene tramo en curso');
select is((select string_agg(e ->> 'kind', ' ' order by n) from detalle,
             jsonb_array_elements(t8 -> 'events') with ordinality as x(e, n)),
  'recibida inicio lista entregada', 'T8: inicio, lista y entrega');
select is((select (t4 -> 'events' -> 1 ->> 'kind') || ' ' || (t4 -> 'events' -> 1 ->> 'before_decision') from detalle),
  'comenzar true', 'T4: el «Comenzar» antes del presupuesto se nombra así');
select is((select string_agg(e ->> 'kind', ' ' order by n) from detalle,
             jsonb_array_elements(t11 -> 'events') with ordinality as x(e, n)),
  'recibida inicio lista reabierta', 'T11: la reapertura es un hito');
select is((select ajeno from detalle), null::jsonb, 'un trabajo de otro taller no tiene detalle');

-- ---------------------------------------------------------------------------
-- Los agregados de la sección
-- ---------------------------------------------------------------------------

create temporary table metricas on commit drop as
select public.workshop_operation_metrics_internal_v1('b4910000-0000-4000-8000-000000000001',
         '2026-12-14', '2026-12-27', '2026-12-28 12:00:00-03') as m;

select is((select m -> 'path' -> 'respuesta' from metricas),
  jsonb_build_object('n', 3, 'median', 1.50, 'p25', 1.00, 'p75', 4.50),
  'respuesta del presupuesto: T1, T2 y T12, en horas de taller abierto');
select is((select m -> 'path' -> 'decision' ->> 'n' from metricas), '2', 'decisión del cliente: T1 y T12');
select is((select (m -> 'path' -> 'cola' ->> 'n') || ' ' || (m -> 'path' -> 'cola' ->> 'median') from metricas),
  '3 0.50', 'cola: los tres con «En curso», sin el de prueba');
select is((select (m -> 'path' -> 'paso' ->> 'n') || ' ' || (m -> 'path' -> 'paso' ->> 'median') from metricas),
  '3 2.00', 'paso en taller: del «En curso» a lista');
select is((select (m -> 'path' -> 'retiro' ->> 'n') || ' ' || (m -> 'path' -> 'retiro' ->> 'median') from metricas),
  '1 6.50', 'espera de retiro: T8');
select is((select (m -> 'lead' ->> 'n') || ' ' || (m -> 'lead' ->> 'median_open_hours') from metricas),
  '3 2.50', 'recibida → lista');
select is((select m -> 'deliveries' -> 'weeks' from metricas),
  jsonb_build_array(
    jsonb_build_object('week', '2026-12-14', 'count', 1, 'partial', false),
    jsonb_build_object('week', '2026-12-21', 'count', 0, 'partial', false)),
  'entregas por semana, con las semanas vacías');
select is((select m -> 'stay' -> 'bins' -> 1 ->> 'count' from metricas), '1', 'T8 se quedó un día');
select is((select (m -> 'quotes') - 'weeks' from metricas),
  jsonb_build_object('sent', 3, 'approved', 2, 'rejected', 0, 'waiting', 1),
  'presupuestos: dos aprobados y uno esperando');
select is((select m -> 'quotes' -> 'weeks' from metricas),
  jsonb_build_array(
    jsonb_build_object('week', '2026-12-14', 'sent', 2, 'approved', 1, 'partial', false),
    jsonb_build_object('week', '2026-12-21', 'sent', 1, 'approved', 1, 'partial', false)),
  'por semana: los enviados y cuántos de esos se aprobaron');
select is((select (m -> 'quote_response' ->> 'same_day') || ' ' || (m -> 'quote_response' -> 'bins')::text from metricas),
  '2 ' || jsonb_build_array(
    jsonb_build_object('key', 'le1h', 'count', 1), jsonb_build_object('key', 'le1d', 'count', 2),
    jsonb_build_object('key', 'le3d', 'count', 0), jsonb_build_object('key', 'gt3d', 'count', 0))::text,
  'hasta enviar el presupuesto: dos el mismo día');
select is((select m -> 'coverage' -> 'start' from metricas),
  jsonb_build_object('ready', 3, 'measured', 3, 'estimated', 0, 'invented', 0),
  'de dónde sale el inicio');
select is((select (m -> 'coverage' ->> 'received')::integer from metricas), 10,
  'recibidos: los del taller sin el de prueba ni los de noviembre');
select is((select (m ->> 'day_hours')::numeric from metricas), 8.50::numeric, 'un día de taller son 8,5 h');
select is((select m ->> 'quotes_since' from metricas), '2026-12-14', 'el primer presupuesto enviado');

-- ---------------------------------------------------------------------------
-- Lo que llama la app: sólo un empleado, y sólo de su taller
-- ---------------------------------------------------------------------------

select throws_ok($$select * from public.workshop_job_tramos_v1()$$, '42501', null,
  'sin sesión no responde');
select throws_ok($$select public.workshop_operation_metrics_v1()$$, '42501', null,
  'las métricas tampoco');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'b4910000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'b4910000-0000-4000-8000-000000000091', true);
set local role authenticated;
select is((select kind || ' ' || owner from public.workshop_job_tramos_v1()
            where job_id = 'b4910000-0000-4000-8000-000000000213'),
  'cola taller', 'un empleado lee el tramo de un trabajo de su taller');
select is((select count(*)::integer from public.workshop_job_tramos_v1(
            array['b4910000-0000-4000-8000-000000000214'::uuid])), 0,
  'y nunca el de otro taller');
select ok((select open_hours > 0 and as_of is not null from public.workshop_job_tramos_v1(
            array['b4910000-0000-4000-8000-000000000213'::uuid])),
  'con sus horas de taller abierto a la hora de la lectura');
select is((public.workshop_job_stage_detail_v1('b4910000-0000-4000-8000-000000000214')), null::jsonb,
  'el detalle de otro taller no responde');
select ok((public.workshop_operation_metrics_v1() ? 'path'), 'las métricas responden a un empleado');
reset role;

select ok(not has_function_privilege('anon', 'public.workshop_job_tramos_v1(uuid[])', 'execute')
      and not has_function_privilege('anon', 'public.workshop_job_stage_detail_v1(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.workshop_operation_metrics_v1(date, date)', 'execute')
      and has_function_privilege('authenticated', 'public.workshop_job_tramos_v1(uuid[])', 'execute')
      and has_function_privilege('authenticated', 'public.workshop_job_stage_detail_v1(uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.workshop_operation_metrics_v1(date, date)', 'execute'),
  'las tres lecturas son de un empleado con sesión, nunca de anon');
select ok(not has_function_privilege('authenticated', 'public.mechanic_job_tramos_internal_v1(uuid, uuid[], timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.workshop_job_stage_detail_internal_v1(uuid, uuid, timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.workshop_operation_metrics_internal_v1(uuid, date, date, timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.workshop_open_clock_internal(uuid, timestamptz, timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.workshop_open_position_internal(timestamptz[], timestamptz[], numeric[], timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.mechanic_job_status_pauses_internal(text)', 'execute'),
  'las reglas son internas');

select * from finish();
rollback;
