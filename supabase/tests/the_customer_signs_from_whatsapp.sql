-- El cliente firma con el dedo desde el WhatsApp de su recepción (20261224080000): el mensaje
-- con dos botones, el enlace que vale para esa versión, la firma con su prueba, la copia que
-- recibe y lo que pasa cuando el trabajo se cerró. Datos inventados; se deshace al final y el
-- despacho a Meta queda apagado.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
update public.whatsapp_outbox_runtime set enabled = false;

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('7ed00000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.be(n integer) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when n is null then '{}'
    else jsonb_build_object('sub', pg_temp.id(n), 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.id(n)::text, ''), true);
end $$;
create function pg_temp.shop_window() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role": "anon"}', true);
  perform set_config('request.jwt.claim.sub', '', true);
end $$;
create function pg_temp.notice(n integer, p_kind text default 'received') returns public.workshop_customer_notices language sql stable as $$
  select notice from public.workshop_customer_notices notice
   where notice.job_id = pg_temp.id(n) and notice.kind = p_kind and notice.channel = 'whatsapp' $$;
create function pg_temp.request(p_message uuid) returns jsonb language sql stable as $$
  select outbox.request from public.whatsapp_outbox outbox where outbox.message_id = p_message $$;
create function pg_temp.manual() returns text language sql stable as $$
  select entry.body from public.shop_manual_entries entry where entry.tenant_id = pg_temp.id(1) and entry.fact_key = 'condiciones_recepcion' $$;
-- El código del botón «Firmar con el dedo», como lo recibe el celular.
create function pg_temp.code(n integer) returns text language sql stable as $$
  select component #>> '{parameters,0,text}'
    from jsonb_array_elements(pg_temp.request((pg_temp.notice(n)).message_id)->'templateComponents') component
   where component->>'sub_type' = 'url' $$;
create function pg_temp.approve(variadic p_names text[]) returns void language sql as $$
  select public.record_whatsapp_template_reviews_v1(pg_temp.id(1), (
    select jsonb_agg(jsonb_build_object('name', name, 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'))
      from unnest(p_names) name)) $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller A', 'firma-a@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(91), 'authenticated', 'authenticated', 'firma-91@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(91);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(91), pg_temp.id(1), 'admin', '{}', true);
select pg_temp.be(null);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  (pg_temp.id(131), pg_temp.id(1), 'firma-test-a', 'Sintético', true);
insert into public.website_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'store_url', 'https://tienda-firma.example.invalid'), (pg_temp.id(1), 'store_name', 'Taller A');
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'workshop_notice_documents_enabled', 'true'),
  (pg_temp.id(1), 'workshop_reception_mode', 'on'),
  (pg_temp.id(1), 'workshop_reception_started_at', '2026-12-23T00:00:00Z'),
  (pg_temp.id(1), 'workshop_notices_started_at', '2026-12-01T00:00:00Z')
  on conflict (tenant_id, key) do update set value = excluded.value;
select pg_temp.approve('taller_recibida_v3', 'taller_recepcion_pdf_v1', 'taller_recepcion_firmada_v1');

insert into public.customers (id, tenant_id, name, phone, is_active)
select pg_temp.id(n), pg_temp.id(1), 'Camila Rojas', '+56 9 5555 0' || n, true from generate_series(121, 127) n;
set local session_replication_role = replica;
insert into public.bikes (id, tenant_id, customer_id, brand, model, color)
select pg_temp.id(n + 100), pg_temp.id(1), pg_temp.id(n + 100), 'Trek', '3700', 'Azul marino' from generate_series(21, 27) n;
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status,
    quotation_status, client_request, total_cost, created_by)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(n + 100), pg_temp.id(n + 100), 'PG-F' || n, 'quotation', 'quotation', 'bike', 'PENDIENTE',
       'pending', 'REGULACION DE FRENOS', 4000, pg_temp.id(91) from generate_series(21, 27) n;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, work_requested)
select pg_temp.id(n + 200), pg_temp.id(1), pg_temp.id(n), pg_temp.id(n + 100), 'REGULACION DE FRENOS' from generate_series(21, 27) n;
insert into public.mechanic_job_creations (tenant_id, operation_key, payload_hash, job_id, result_snapshot, created_by, completed_at)
select pg_temp.id(1), 'firma-' || n, repeat('a', 32), pg_temp.id(n), '{}', pg_temp.id(91), '2026-12-23 15:40:00-03'::timestamptz
  from generate_series(21, 27) n;
set local session_replication_role = origin;
create temporary table firma on commit drop as
  select jsonb_build_object('width', 350, 'height', 178, 'strokes', jsonb_build_array(
    '[20,120,30,80,45,60,60,110,75,130,90,70,110,60,130,120]'::jsonb, '[150,100,170,60,190,120,220,90]'::jsonb)) as s;
grant select on firma to anon;

-- Como la deja whatsapp-send después de mandarla.
create function pg_temp.sent_as_card(n integer) returns void language sql as $$
  update public.messages
     set type = 'action_request', external_message_id = 'wamid.firma.' || n, external_status = 'accepted',
         metadata = metadata || coalesce(pg_temp.request(id)->'metadata', '{}')
           || jsonb_build_object('target_id', pg_temp.id(n), 'jobId', pg_temp.id(n), 'status', 'pending', 'action_revision_ms', 1760000000001,
           'action_token', format('job:%s:accept_reception:1760000000001', pg_temp.id(n)), 'action_reject_token', null,
           'action_allowed_actions', '["accept_reception"]'::jsonb, 'workshop_notice_id', (pg_temp.notice(n)).id)
   where id = (pg_temp.notice(n)).message_id $$;
create function pg_temp.tap(n integer, p_wamid text) returns jsonb language plpgsql as $$
declare
  v_card public.messages%rowtype;
  v_payload jsonb;
begin
  select * into v_card from public.messages where id = (pg_temp.notice(n)).message_id;
  v_payload := jsonb_build_object('message', jsonb_build_object('id', p_wamid, 'from', '569555501' || n, 'timestamp', '1798051440',
    'context', jsonb_build_object('id', v_card.external_message_id),
    'button', jsonb_build_object('payload', format('job:%s:accept_reception:1760000000001', pg_temp.id(n)), 'text', 'Acepto las condiciones')));
  insert into public.whatsapp_webhook_events (tenant_id, channel_id, event_key, event_type, direction, payload)
  values (v_card.tenant_id, pg_temp.id(131), 'message:' || p_wamid, 'message', 'inbound', v_payload) on conflict do nothing;
  insert into public.messages (conversation_id, tenant_id, content, type, metadata, external_provider, external_message_id, message_direction)
  select v_card.conversation_id, v_card.tenant_id, 'Acepto las condiciones', 'text', jsonb_build_object('raw_payload', v_payload), 'whatsapp', p_wamid, 'inbound';
  return public.apply_whatsapp_job_action(pg_temp.id(n), 'accept_reception', p_wamid, '{}', v_card.external_message_id, 1760000000001);
end $$;

-- ---------------------------------------------------------------------------
-- El mensaje con sus dos botones
-- ---------------------------------------------------------------------------

select is(public.workshop_notice_enqueue_internal(pg_temp.id(1), pg_temp.id(n), 'received', pg_temp.id(n + 300),
    clock_timestamp(), pg_temp.id(91), false, true), 1, 'el aviso del trabajo ' || n)
  from generate_series(21, 27) n;
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(26)).id, clock_timestamp(), true), 'sent', 'sin la plantilla nueva también sale');
select is((select concat_ws('|', (pg_temp.notice(26)).template_name, coalesce(pg_temp.code(26), 'sin enlace'))), 'taller_recepcion_pdf_v1|sin enlace',
  'con la de un botón, y no deja enlaces sueltos');
select is((select count(*)::integer from public.mechanic_job_reception_links), 0, 'ninguno');
-- El manual que lee el asistente dice lo que el mensaje lleva de verdad.
insert into public.shop_manual_entries (tenant_id, area, title, body, source_kind) values
  (pg_temp.id(1), 'local', 'Abrir el local', 'Primero la cortina, después la alarma.', 'team');
select ok(public.refresh_shop_manual_terms_internal(pg_temp.id(1)) >= 1, 'el manual lleva las condiciones');
select matches(pg_temp.manual(), 'WhatsApp con el botón «Acepto las condiciones»\.', 'mientras tanto, con un botón');

select pg_temp.approve('taller_recibida_v3', 'taller_recepcion_pdf_v1', 'taller_recepcion_pdf_v2', 'taller_recepcion_firmada_v1');
select matches(pg_temp.manual(), 'con dos botones: «Acepto las condiciones», de un toque, y «Firmar con el dedo»', 'aprobado el mensaje, el manual cambia solo');
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(n)).id, clock_timestamp(), true), 'sent', 'sale el del trabajo ' || n)
  from unnest(array[21, 22, 23, 24, 25, 27]) n;
select is((pg_temp.notice(21)).template_name, 'taller_recepcion_pdf_v2', 'aprobada, va la de dos botones');
select is((select content from public.messages where id = (pg_temp.notice(21)).message_id),
  'Hola Camila, ya tenemos tu Trek 3700 en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Puedes aceptarlas con un toque o firmar con el dedo. Si tienes alguna duda, la vemos por aquí.',
  'con su texto');
select is((select string_agg(concat_ws(':', c->>'type', c->>'sub_type', c->>'index'), ' ')
             from jsonb_array_elements(pg_temp.request((pg_temp.notice(21)).message_id)->'templateComponents') c), 'body button:url:1',
  'el enlace es el segundo botón: el primero, que acepta, lo pone whatsapp-send');
select is(pg_temp.request((pg_temp.notice(21)).message_id)->>'actionType', 'accept_reception', 'y sigue aceptando con un toque');
select matches(pg_temp.code(21), '^[A-Za-z0-9_-]{43}$', 'con un código que no se adivina');
select is((select concat_ws('|', link.phone, link.message_id = (pg_temp.notice(21)).message_id,
                    link.document_id::text = (pg_temp.notice(21)).details->>'reception_document_id',
                    link.token_sha256 = encode(extensions.digest(pg_temp.code(21), 'sha256'), 'hex'), link.expires_at > now() + interval '119 days')
             from public.mechanic_job_reception_links link where link.job_id = pg_temp.id(21)),
  '56955550121|t|t|t|t', 'queda a qué celular salió, en qué mensaje, para qué versión y sólo su huella');
select ok(not exists (select 1 from public.messages message where message.metadata::text like '%' || pg_temp.code(21) || '%'
                         or message.content like '%' || pg_temp.code(21) || '%'), 'el código no queda en el chat');
select is((select concat_ws('|', d->>'accept_button', d->>'sign_button')
             from (select public.workshop_notice_document_v1(pg_temp.request((pg_temp.notice(21)).message_id)->>'templateDocumentToken')->'document' as d) x),
  'Acepto las condiciones|Firmar con el dedo', 'el PDF nombra los dos');
select pg_temp.sent_as_card(n) from generate_series(21, 27) n;

-- ---------------------------------------------------------------------------
-- Lo que ve quien lo abre
-- ---------------------------------------------------------------------------

create temporary table codigos on commit drop as select n, pg_temp.code(n) as c from unnest(array[21, 22, 23, 24, 25, 27]) n;
grant select on codigos to anon;
-- Como llama la tienda: sin sesión y con su rol dicho en la petición. Sin eso, la guardia de los
-- mensajes enviados creía que era el servidor, y el 2026-12-24 la firma falló sólo en producción.
select pg_temp.shop_window();
set local role anon;
select is(public.job_reception_by_link_v1(null), null::jsonb, 'sin código, nada');
select is(public.job_reception_by_link_v1(repeat('x', 43)), null::jsonb, 'uno inventado, tampoco');
create temporary table vista on commit drop as select public.job_reception_by_link_v1((select c from codigos where n = 21)) as r;
select is((select concat_ws('|', r->>'state', r #>> '{document,job_number}', r #>> '{document,customer,name}', r #>> '{document,steps,0,title}',
                    r->'document' ? 'acceptances') from vista), 'open|PG-F21|Camila Rojas|15 días sin costo|f', 'su recepción, por firmar');

-- ---------------------------------------------------------------------------
-- La firma
-- ---------------------------------------------------------------------------

select is(public.sign_job_reception_by_link_v1(repeat('x', 43), 'x', (select s from firma)), null::jsonb, 'sin enlace no se firma');
select is((select concat_ws('|', r->>'state', r->>'problem') from public.sign_job_reception_by_link_v1((select c from codigos where n = 21),
    (select r #>> '{document,content_hash}' from vista), '{"width": 350, "height": 178, "strokes": [[10, 10, 11, 10]]}') r),
  'open|signature_invalid', 'un toque suelto no es una firma');
select is((select concat_ws('|', r->>'state', r->>'problem') from public.sign_job_reception_by_link_v1((select c from codigos where n = 21),
    repeat('0', 64), (select s from firma)) r), 'open|changed', 'se firma lo que se mostró');
create temporary table firmada on commit drop as select public.sign_job_reception_by_link_v1((select c from codigos where n = 21),
  (select r #>> '{document,content_hash}' from vista), (select s from firma)) as r;
select is((select concat_ws('|', r->>'state', r #>> '{document,acceptances,0,method}', r #>> '{document,acceptances,0,phone}',
                    r #>> '{document,acceptances,0,signature,width}', r ? 'problem') from firmada),
  'signed|signature_link|56955550121|350|f', 'queda firmada, con su dibujo');
select is((select r #>> '{document,acceptances,0,code}' from public.sign_job_reception_by_link_v1((select c from codigos where n = 21),
    (select r #>> '{document,content_hash}' from vista), (select s from firma)) r),
  (select r #>> '{document,acceptances,0,code}' from firmada), 'dos toques son una sola firma');
reset role;
select is(auth.role(), 'anon', 'la firma se hizo con el rol de la tienda');
select pg_temp.be(null);

select is((select concat_ws('|', count(*), min(method), min(phone), min(external_message_id), bool_and(card_message_id = (pg_temp.notice(21)).message_id),
                    bool_and(taken_by is null), min(signer_name)) from public.mechanic_job_reception_acceptances where job_id = pg_temp.id(21)),
  '1|signature_link|56955550121|wamid.firma.21|t|t|Camila Rojas', 'con el celular y el mensaje que la prueban, y sin nadie del taller');
select is((select concat_ws('|', metadata->>'status', metadata->>'responded_via') from public.messages where id = (pg_temp.notice(21)).message_id),
  'accepted|signature_link', 'el mensaje ya no espera respuesta');
select is((select status from public.mechanic_jobs where id = pg_temp.id(21)), 'PENDIENTE', 'el trabajo no se mueve');
select is((select facts #>> '{reception,method}' from public.mechanic_job_phase_facts_internal(pg_temp.id(1), array[pg_temp.id(21)])), 'signature_link',
  'y sabe que está aceptada');
select is((pg_temp.notice(21, 'reception_copy')).state, 'pending', 'nace el aviso de su copia');
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(21, 'reception_copy')).id, clock_timestamp(), true), 'sent', 'que sale sola');
select is((pg_temp.notice(21, 'reception_copy')).template_name, 'taller_recepcion_firmada_v1', 'con la plantilla de la copia');
select is(pg_temp.tap(21, 'wamid.toque.21')->>'repeated_answer', 'true', 'tocar el botón después de firmar es el mismo sí');

-- Quien ya aceptó con el botón también puede firmar.
select is(pg_temp.tap(22, 'wamid.toque.22')->>'duplicate', 'false', 'aceptó con el botón');
select is((select concat_ws('|', r->>'state', jsonb_array_length(r #> '{document,acceptances}')) from public.job_reception_by_link_v1((select c from codigos where n = 22)) r),
  'open|1', 'y todavía puede firmar');
select pg_temp.shop_window();
select is((select concat_ws('|', r->>'state', jsonb_array_length(r #> '{document,acceptances}'))
             from public.sign_job_reception_by_link_v1((select c from codigos where n = 22),
               (select document.content_hash from public.mechanic_job_reception_documents document where document.job_id = pg_temp.id(22)), (select s from firma)) r),
  'signed|2', 'quedan las dos');

-- ---------------------------------------------------------------------------
-- La guardia de los mensajes que salieron, y una firma que nada puede botar
-- ---------------------------------------------------------------------------

-- Fuera de la firma, un mensaje que salió sigue siendo sólo del servidor.
select throws_ok(format($q$update public.messages set metadata = metadata || '{"status": "accepted", "responded_via": "signature_link"}' where id = %L$q$,
  (pg_temp.notice(26)).message_id), '42501', 'Accepted WhatsApp messages are server-owned', 'sin firma no se anota una respuesta');
select throws_ok(format($q$update public.messages set content = 'otra cosa' where id = %L$q$, (pg_temp.notice(21)).message_id),
  '42501', 'Accepted WhatsApp messages are server-owned', 'con la firma tampoco se cambia lo que decía');
select throws_ok(format($q$update public.messages set metadata = metadata || '{"extra": true}' where id = %L$q$, (pg_temp.notice(21)).message_id),
  '42501', 'Accepted WhatsApp messages are server-owned', 'ni se le agrega otra cosa');
select pg_temp.be(91);
select throws_ok(format($q$update public.messages set metadata = metadata || '{"status": "rejected"}' where id = %L$q$, (pg_temp.notice(21)).message_id),
  '42501', 'Accepted WhatsApp messages are server-owned', 'ni alguien del taller la da vuelta');
select pg_temp.be(null);

-- Si anotar el mensaje y pedir la copia fallan, la firma queda igual.
create function pg_temp.break_it() returns trigger language plpgsql as $$ begin raise exception 'falla de prueba'; end $$;
create trigger zz_break_message before update on public.messages for each row execute function pg_temp.break_it();
create trigger zz_break_copy before insert on public.workshop_customer_notices for each row execute function pg_temp.break_it();
select pg_temp.shop_window();
select is((select concat_ws('|', r->>'state', r #>> '{document,acceptances,0,method}')
             from public.sign_job_reception_by_link_v1((select c from codigos where n = 27),
               (select document.content_hash from public.mechanic_job_reception_documents document where document.job_id = pg_temp.id(27)), (select s from firma)) r),
  'signed|signature_link', 'la firma queda aunque falle lo que sigue');
select pg_temp.be(null);
drop trigger zz_break_message on public.messages;
drop trigger zz_break_copy on public.workshop_customer_notices;
select is((select concat_ws('|', (select count(*) from public.mechanic_job_reception_acceptances where job_id = pg_temp.id(27)),
                    lower(coalesce(message.metadata->>'status', 'pending')), (pg_temp.notice(27, 'reception_copy')).id is null)
             from public.messages message where message.id = (pg_temp.notice(27)).message_id), '1|pending|t', 'y lo que falló no se dio por hecho');

-- ---------------------------------------------------------------------------
-- Cuándo ya no se firma
-- ---------------------------------------------------------------------------

set local session_replication_role = replica;
update public.mechanic_jobs set status = 'CANCELADO' where id = pg_temp.id(23);
set local session_replication_role = origin;
select is((select r->>'state' from public.job_reception_by_link_v1((select c from codigos where n = 23)) r), 'closed', 'el trabajo se cerró');
select is((select r->>'state' from public.sign_job_reception_by_link_v1((select c from codigos where n = 23),
    (select document.content_hash from public.mechanic_job_reception_documents document where document.job_id = pg_temp.id(23)), (select s from firma)) r),
  'closed', 'y no se firma');

-- Se anotó algo y firmó en el taller la versión nueva: la del mensaje viejo ya no.
select pg_temp.be(91);
create temporary table nueva on commit drop as
  select public.note_job_arrival_v1(pg_temp.id(24), pg_temp.id(124), array['Rayón en el tubo superior'], null) as r;
select is((select r->>'state' from public.job_reception_by_link_v1((select c from codigos where n = 24)) r), 'open', 'mientras nadie firma, la suya sigue valiendo');
select is(public.sign_job_reception_v1((select (r #>> '{document,id}')::uuid from nueva), (select r #>> '{document,content_hash}' from nueva), (select s from firma))->>'accepted',
  'true', 'firmó en el taller');
select pg_temp.be(null);
select is((select r->>'state' from public.job_reception_by_link_v1((select c from codigos where n = 24)) r), 'closed', 'la del mensaje quedó atrás');
select is((select string_agg(method, ',') from public.mechanic_job_reception_acceptances where job_id in (pg_temp.id(23), pg_temp.id(24))), 'signature',
  'ninguna firma de más');

update public.mechanic_job_reception_links set reads = 300 where job_id = pg_temp.id(25);
select is(public.job_reception_by_link_v1((select c from codigos where n = 25)), null::jsonb, 'un enlace gastado no abre');
update public.mechanic_job_reception_links set reads = 0, expires_at = clock_timestamp() - interval '1 second' where job_id = pg_temp.id(25);
select is(public.job_reception_by_link_v1((select c from codigos where n = 25)), null::jsonb, 'uno vencido, tampoco');

-- ---------------------------------------------------------------------------
-- Quién puede qué
-- ---------------------------------------------------------------------------

select is((select string_agg(role || ' ' || f, ', ') from unnest(array['anon', 'authenticated', 'service_role']) role,
    unnest(array['public.job_reception_by_link_v1(text)', 'public.sign_job_reception_by_link_v1(text,text,jsonb)']) f
    where has_function_privilege(role, f, 'execute')),
  'anon public.job_reception_by_link_v1(text), anon public.sign_job_reception_by_link_v1(text,text,jsonb)', 'sólo la tienda, con el código');
select ok(not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) role
                       where has_table_privilege(role, 'public.mechanic_job_reception_links', 'select, insert, update, delete')),
  'el enlace no se lee desde ninguna parte');
select is((select count(*)::integer from public.workshop_backup_policy_issues_internal() i where i.table_name = 'mechanic_job_reception_links'), 0,
  'el respaldo sabe qué hacer con él');
select * from finish();
rollback;
