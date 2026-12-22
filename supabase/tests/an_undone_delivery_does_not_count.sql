-- Una entrega marcada por error y deshecha no es la primera (20261222080000).
-- La de verdad abre la garantía, rehace el comprobante y avisa al cliente.
-- Datos sintéticos, con rollback. Ningún aviso sale: la cola queda apagada.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(28);
update public.whatsapp_outbox_runtime set enabled = false;

create function pg_temp.id(n int) returns uuid language sql immutable strict as $$
  select ('de5ec1a0-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.estado(codigo text) returns uuid language sql stable strict as $$
  select id from public.job_statuses where tenant_id = pg_temp.id(1) and upper(code) = codigo and is_active
$$;
create function pg_temp.sesion(n int) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(n))::text, true);
  perform set_config('request.jwt.claim.sub', pg_temp.id(n)::text, true);
end
$$;

insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.id(1), 'Taller que entrega', 'entrega@example.invalid', 'America/Santiago'),
  (pg_temp.id(2), 'Otro taller', 'entrega-otro@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'entrega-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from generate_series(11, 13) n;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12), pg_temp.id(13));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, phone, auth_user_id, is_active)
values (pg_temp.id(31), pg_temp.id(1), 'Cliente de prueba', '+56 9 1111 2222', pg_temp.id(13), true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(41), pg_temp.id(1), pg_temp.id(31), 'Serie', 'Uno');
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.id(21), pg_temp.id(1), 'canal-entrega', 'Canal de prueba', true);
insert into public.company_settings (tenant_id, key, value)
select pg_temp.id(1), k, v from (values ('job_next_step_mode', 'on'), ('job_accounting_gates_mode', 'on'), ('job_move_mode', 'on'),
  ('workshop_notices_started_at', (now() - interval '1 day')::text), ('whatsapp_review_request_enabled', 'true')) s(k, v)
on conflict (tenant_id, key) do update set value = excluded.value;

insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  status, status_id, priority, client_request, created_by, arrival_date)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(31), pg_temp.id(41), 'EN-' || n, 'service',
       estado, pg_temp.estado(estado), 'NORMAL', 'Ajuste', pg_temp.id(11), now() - interval '6 days'
  from (values (201, 'FINALIZADO'), (202, 'FINALIZADO'), (203, 'EN_CURSO')) v(n, estado);
-- El 202 se terminó antes de que el taller prendiera los avisos.
update public.mechanic_job_status_transitions set occurred_at = occurred_at - interval '3 days', created_at = created_at - interval '3 days'
 where job_id = pg_temp.id(202);
insert into public.smart_tasks (id, tenant_id, title, linked_job_id, created_at)
values (pg_temp.id(61), pg_temp.id(1), 'Revisar el freno de la bici', pg_temp.id(201), now() - interval '1 hour');

select pg_temp.sesion(11);
create function pg_temp.mover(n int, destino text, respuestas jsonb default '{}', deshace uuid default null)
returns uuid language sql as $$
  select (public.transition_mechanic_job_status_v3(
    p_job_id => pg_temp.id(n), p_status_id => pg_temp.estado(destino), p_operation_key => gen_random_uuid()::text,
    p_reason_code => respuestas->>'reason', p_undoes_transition_id => deshace,
    p_seen_status_id => (select status_id from public.mechanic_jobs where id = pg_temp.id(n)),
    p_answers => respuestas) ->> 'transition_id')::uuid
$$;
create function pg_temp.foto(n int) returns jsonb language sql stable as $$
  select (to_jsonb(j) - 'updated_at') || jsonb_build_object('plan',
           (select p.plan from public.mechanic_job_step_plans_internal(j.tenant_id, array[j.id]) p))
    from public.mechanic_jobs j where j.id = pg_temp.id(n)
$$;
create function pg_temp.garantia(n int) returns text language sql stable as $$
  select warranty_state || ':' || delivery_count from public.mechanic_job_service_warranty_view where job_id = pg_temp.id(n)
$$;
create function pg_temp.entregas(n int) returns text language sql stable as $$
  select string_agg(event_kind || ':' || starts_warranty_window, ' ' order by occurred_at)
    from public.mechanic_job_delivery_events where job_id = pg_temp.id(n)
$$;
create function pg_temp.aviso(n int, que text) returns text language sql stable as $$
  select state || ':' || coalesce(reason, '-') from public.workshop_customer_notices
   where job_id = pg_temp.id(n) and kind = que and channel = 'whatsapp'
$$;

-- ── Se marca por error y se deshace ──────────────────────────────────────────
create temp table antes on commit drop as select pg_temp.foto(201) as foto;
create temp table mov on commit drop as select 'error'::text as clave, pg_temp.mover(201, 'ENTREGADO', '{"amount":"no_charge"}') as id;
create temp table papel on commit drop as select id, delivery_event_id, delivered_at from public.mechanic_job_delivery_documents where job_id = pg_temp.id(201);
select is(pg_temp.garantia(201), 'active:1', 'entregar abre la garantía');
select is((select count(*)::int from papel), 1, 'y deja su comprobante');
do $$ begin perform pg_temp.mover(201, 'FINALIZADO', '{}', (select id from mov where clave = 'error')); end $$;
select is((select status from public.mechanic_jobs where id = pg_temp.id(201)), 'FINALIZADO', 'se deshace');
select is((select coalesce(string_agg(k, ', ' order by k), '') from antes, lateral jsonb_object_keys(foto || pg_temp.foto(201)) k
            where foto -> k is distinct from pg_temp.foto(201) -> k), '',
  'el trabajo y su plan quedan como estaban: sin comprobante ni primera entrega');
select is(pg_temp.garantia(201), 'not_started:0', 'la garantía no ha empezado');
select throws_ok($$select public.ensure_job_delivery_document_v1(pg_temp.id(201))$$, 'P0001', 'job_not_delivered',
  'el taller no puede abrir el comprobante de algo que no entregó');
select pg_temp.sesion(13);
select is(public.list_my_job_delivery_documents_v1(pg_temp.id(1)), '[]'::jsonb, 'ni el cliente lo ve en su cuenta');
select pg_temp.sesion(11);
select is(public.smart_task_settle_moot_internal(pg_temp.id(1), pg_temp.id(201)), 0, 'la tarea pendiente de esa bici sigue pendiente');
do $$ begin perform public.process_workshop_customer_notices_v1(clock_timestamp() + interval '3 minutes'); end $$;
select ok(coalesce(pg_temp.aviso(201, 'delivered'), 'nada') in ('nada', 'skipped:job_moved_on'), 'al cliente no se le avisa');

-- ── La entrega de verdad ─────────────────────────────────────────────────────
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.id(701), pg_temp.id(1), pg_temp.id(201), 'Ajuste que faltaba', 'service', 1, 0, 0, 'none');
insert into mov select 'verdad', pg_temp.mover(201, 'ENTREGADO', '{"amount":"no_charge"}');
select is(pg_temp.entregas(201), 'delivered:true delivered:true', 'es la primera, no una reentrega');
select is(pg_temp.garantia(201), 'active:1', 'cuenta una sola entrega');
select is((select warranty_started_at from public.mechanic_job_service_warranty_view where job_id = pg_temp.id(201)),
  (select max(occurred_at) from public.mechanic_job_delivery_events where job_id = pg_temp.id(201)), 'la garantía corre desde ella');
select ok((select d.id = p.id and d.delivery_event_id <> p.delivery_event_id and d.delivered_at > p.delivered_at
             from public.mechanic_job_delivery_documents d, papel p where d.job_id = pg_temp.id(201)),
  'el mismo comprobante pasa a ser el de la entrega de verdad');
select is((select snapshot #>> '{lines,0,name}' from public.mechanic_job_delivery_documents where job_id = pg_temp.id(201)),
  'Ajuste que faltaba', 'con lo que se hizo después de deshacer');
select is((public.ensure_job_delivery_document_v1(pg_temp.id(201)) ->> 'id'), (select id::text from papel), 'el taller ya puede abrirlo');
do $$ begin perform public.process_workshop_customer_notices_v1(clock_timestamp() + interval '1 minute'); end $$;
select is((select source_id from public.workshop_customer_notices where job_id = pg_temp.id(201) and kind = 'delivered' and channel = 'whatsapp' and state <> 'skipped'),
  (select id from public.mechanic_job_delivery_events where job_id = pg_temp.id(201) order by occurred_at desc limit 1),
  'y el aviso sale por la de verdad');
-- La reseña se pide una vez, al otro día al mediodía.
do $$ begin perform public.process_whatsapp_review_requests_v1(
  (date_trunc('day', now() at time zone 'America/Santiago') + interval '1 day 12 hours') at time zone 'America/Santiago'); end $$;
select is((select array_agg(delivery_event_id) from public.whatsapp_review_requests where job_id = pg_temp.id(201)),
  (select array[id] from public.mechanic_job_delivery_events where job_id = pg_temp.id(201) order by occurred_at desc limit 1),
  'la reseña se pide por la de verdad');
select is(public.smart_task_settle_moot_internal(pg_temp.id(1), pg_temp.id(201)), 1, 'ahora sí la tarea de esa bici ya no hace falta');

-- ── Una bici que vuelve de verdad sigue siendo una reentrega ─────────────────
do $$ begin perform pg_temp.mover(201, 'EN_CURSO', '{"reason":"reclamo"}'); end $$;
create temp table vuelve on commit drop as select pg_temp.foto(201) as foto, pg_temp.garantia(201) as garantia;
create temp table reentrega on commit drop as select pg_temp.mover(201, 'ENTREGADO', '{"amount":"no_charge"}') as id;
select is(pg_temp.entregas(201), 'delivered:true delivered:true redelivered:false', 'volvió y se entregó otra vez: no abre otra garantía');
select ok((select d.delivery_event_id = (select id from public.mechanic_job_delivery_events where job_id = pg_temp.id(201) and event_kind = 'delivered' order by occurred_at desc limit 1)
             from public.mechanic_job_delivery_documents d where d.job_id = pg_temp.id(201)), 'ni cambia el comprobante');

-- Deshacer una reapertura devuelve el trabajo a entregado sin sumar una entrega.
insert into mov select 'reabrir', pg_temp.mover(201, 'EN_CURSO', '{"reason":"error"}');
create temp table cuenta on commit drop as select pg_temp.garantia(201) as garantia;
do $$ begin perform pg_temp.mover(201, 'ENTREGADO', '{}', (select id from mov where clave = 'reabrir')); end $$;
select is(pg_temp.garantia(201), (select garantia from cuenta), 'deshacer una reapertura no suma una entrega');

-- ── «Lista para retirar» que calló por una entrega que no fue ────────────────
do $$ begin perform pg_temp.mover(203, 'FINALIZADO', '{"amount":"no_charge"}'); end $$;
insert into mov select 'error-203', pg_temp.mover(203, 'ENTREGADO');
do $$ begin perform public.process_workshop_customer_notices_v1(clock_timestamp() + interval '11 minutes'); end $$;
select is(pg_temp.aviso(203, 'ready'), 'skipped:already_delivered', 'entregada, ya no hace falta avisar que está lista');
do $$ begin perform pg_temp.mover(203, 'FINALIZADO', '{}', (select id from mov where clave = 'error-203')); end $$;
do $$ begin perform public.process_workshop_customer_notices_v1(clock_timestamp() + interval '1 second'); end $$;
select is(pg_temp.aviso(203, 'ready'), 'pending:-', 'si la entrega no fue, el aviso se vuelve a armar');

-- Un trabajo terminado antes de que hubiera avisos: Deshacer no le escribe.
insert into mov select 'error-202', pg_temp.mover(202, 'ENTREGADO', '{"amount":"no_charge"}');
do $$ begin perform pg_temp.mover(202, 'FINALIZADO', '{}', (select id from mov where clave = 'error-202')); end $$;
do $$ begin perform public.process_workshop_customer_notices_v1(clock_timestamp() + interval '11 minutes'); end $$;
select is(pg_temp.aviso(202, 'ready'), null, 'deshacer no inventa un «lista para retirar»');

-- ── Las vistas y quién las lee ───────────────────────────────────────────────
set local role authenticated;
select ok(exists (select from public.mechanic_job_standing_deliveries) and exists (select from public.mechanic_job_standing_moves), 'el taller ve lo suyo');
select pg_temp.sesion(12);
select ok(not exists (select from public.mechanic_job_standing_deliveries) and not exists (select from public.mechanic_job_standing_moves), 'y otro taller no');
reset role;
select ok(not has_table_privilege('anon', 'public.mechanic_job_standing_deliveries', 'SELECT')
  and not has_table_privilege('authenticated', 'public.mechanic_job_standing_deliveries', 'INSERT, UPDATE, DELETE')
  and not has_table_privilege('authenticated', 'public.mechanic_job_standing_delivery_documents', 'SELECT'), 'nadie escribe por ellas');
select is(
  (select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prosrc ~ 'mechanic_job_delivery_(events|documents)\M'
      and p.proname !~ '(backup|restore)'),
  array[
    'capture_mechanic_job_delivery_event',             -- escribe la entrega
    'create_job_delivery_document_internal',           -- escribe el comprobante
    'extend_mechanic_job_service_warranty_mode_ledger',-- escribe la extensión
    'job_delivery_document_projection_internal',       -- por id, ya elegido
    'job_move_stamp_internal_v1',                      -- sólo si cambió algo desde el movimiento
    'register_mechanic_job_warranty_claim_mode_070',   -- sólo el tipo de la fila
    'workshop_notice_dispatch_whatsapp_internal',      -- con el trabajo entregado
    'workshop_notice_document_ready_internal',         -- ídem
    'workshop_notice_email_payload_internal'           -- ídem
  ],
  'nadie más lee una entrega o un comprobante sin saber si sigue en pie');
select * from finish();
rollback;
