-- La recepción que el cliente acepta (20261224020000): qué dice, cuándo nace otra versión, el
-- botón de WhatsApp, la firma en el taller, la copia que recibe, el presupuesto como segunda
-- oportunidad y el bodegaje que nadie cobra solo. Datos inventados; se deshace al final y el
-- despacho a Meta queda apagado.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
update public.whatsapp_outbox_runtime set enabled = false;

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('7ec00000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.be(n integer) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when n is null then '{}'
    else jsonb_build_object('sub', pg_temp.id(n), 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.id(n)::text, ''), true);
end $$;
create function pg_temp.job(n integer) returns public.mechanic_jobs language sql stable as $$
  select job from public.mechanic_jobs job where job.id = pg_temp.id(n) $$;
create function pg_temp.notice(n integer, p_kind text) returns public.workshop_customer_notices language sql stable as $$
  select notice from public.workshop_customer_notices notice
   where notice.job_id = pg_temp.id(n) and notice.kind = p_kind and notice.channel = 'whatsapp' $$;
create function pg_temp.said(n integer, p_kind text) returns text language sql stable as $$
  select message.content from public.messages message where message.id = (pg_temp.notice(n, p_kind)).message_id $$;
create function pg_temp.request(n integer, p_kind text) returns jsonb language sql stable as $$
  select outbox.request from public.whatsapp_outbox outbox where outbox.message_id = (pg_temp.notice(n, p_kind)).message_id $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller A', 'recepcion-a@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller B', 'recepcion-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'recepcion-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[91, 92, 93]) n;
delete from public.user_profiles where user_id in (pg_temp.id(91), pg_temp.id(92), pg_temp.id(93));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(91), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(92), pg_temp.id(2), 'admin', '{}', true);
select pg_temp.be(null);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  (pg_temp.id(131), pg_temp.id(1), 'recepcion-test-a', 'Sintético', true);
insert into public.website_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'store_url', 'https://tienda-recepcion.example.invalid'),
  (pg_temp.id(1), 'store_name', 'Taller A'),
  (pg_temp.id(1), 'seo_address_city', 'Viña del Mar'),
  (pg_temp.id(1), 'seo_geo_latitude', '-33.02'), (pg_temp.id(1), 'seo_geo_longitude', '-71.55'),
  (pg_temp.id(1), 'contact_address', 'Calle Uno 100, Viña del Mar');
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'workshop_notice_documents_enabled', 'true');
select public.record_whatsapp_template_reviews_v1(pg_temp.id(1), (
  select jsonb_agg(jsonb_build_object('name', name, 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'))
    from unnest(array['taller_recibida_v3', 'taller_recepcion_pdf_v1', 'taller_recepcion_firmada_v1', 'taller_lista_v4',
                      'taller_lista_v5', 'taller_bodegaje_aviso_v2', 'taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v4']) name));

insert into public.customers (id, tenant_id, name, phone, auth_user_id, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'Camila Rojas', '+56 9 5555 0101', pg_temp.id(93), true),
  (pg_temp.id(12), pg_temp.id(1), 'Pedro Soto', '+56 9 5555 0102', null, true);
set local session_replication_role = replica;
insert into public.bikes (id, tenant_id, customer_id, brand, model, color, frame_size, serial_number) values
  (pg_temp.id(141), pg_temp.id(1), pg_temp.id(11), 'Trek', '3700', 'Azul marino', 'M', 'WTU221C0412'),
  (pg_temp.id(142), pg_temp.id(1), pg_temp.id(12), 'Oxford', 'Merak', 'Rojo', null, null);
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status,
    quotation_status, client_request, total_cost, created_by)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(case when n in (23, 24) then 12 else 11 end),
       case when n <> 25 then pg_temp.id(case when n in (23, 24) then 142 else 141 end) end, 'PG-R' || n, 'quotation', 'quotation',
       case when n = 25 then 'component' else 'bike' end, 'PENDIENTE', 'pending',
       'CAMBIO DE CAMARA TRASERA + REGULACION DE FRENOS [CONSEGUIR ADAPTADOR]', 20000, pg_temp.id(91)
  from generate_series(21, 26) n;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, work_requested)
select pg_temp.id(n + 100), pg_temp.id(1), pg_temp.id(n), pg_temp.id(case when n in (23, 24) then 142 else 141 end),
       'CAMBIO DE CAMARA TRASERA + REGULACION DE FRENOS [CONSEGUIR ADAPTADOR]'
  from unnest(array[21, 22, 23, 24, 26]) n;
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, quantity, unit_price, total_price, item_type)
select pg_temp.id(n + 200), pg_temp.id(1), pg_temp.id(n), 'Cambio de cámara', 1, 20000, 20000, 'service' from generate_series(21, 26) n;
insert into public.mechanic_job_creations (tenant_id, operation_key, payload_hash, job_id, result_snapshot, created_by, completed_at)
select pg_temp.id(1), 'recepcion-' || n, repeat('a', 32), pg_temp.id(n), '{}', pg_temp.id(91),
       case when n = 24 then '2026-12-20 12:00:00-03'::timestamptz else '2026-12-23 15:40:00-03'::timestamptz end
  from generate_series(21, 26) n;
set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- El interruptor y los plazos
-- ---------------------------------------------------------------------------

select is(public.workshop_reception_terms_internal(pg_temp.id(1)),
  '{"free_days": 15, "daily_amount": 1000, "cap_amount": 30000, "service_warranty_days": 45, "parts_warranty_months": 6}'::jsonb,
  'parte en 15 días, $1.000 con tope de $30.000, 45 días y 6 meses');
select ok(not public.job_reception_applies_internal(pg_temp.job(21)), 'apagada, ningún trabajo la lleva');

select pg_temp.be(91);
select is(public.update_workshop_customer_notice_settings_v1(pg_temp.id(1), '{"reception_mode": "on"}') #> '{reception,on}',
  'true'::jsonb, 'se enciende en los ajustes');
select is((select btrim(value) ~ '^\d{4}-\d{2}-\d{2}T' from public.company_settings
            where tenant_id = pg_temp.id(1) and key = 'workshop_reception_started_at'), true, 'y anota desde cuándo');
select throws_ok(format($$select public.update_workshop_customer_notice_settings_v1(%L, '{"storage_daily_amount": 20001}')$$, pg_temp.id(1)),
  '22023', 'workshop_notices_invalid', 'un monto fuera de rango no entra');
select pg_temp.be(null);
-- Los trabajos de la prueba son del 23 de diciembre; el 24, de antes de encenderla.
update public.company_settings set value = '2026-12-23T00:00:00Z' where tenant_id = pg_temp.id(1) and key = 'workshop_reception_started_at';
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'workshop_notices_started_at', '2026-12-01T00:00:00Z')
  on conflict (tenant_id, key) do update set value = excluded.value;
select ok(public.job_reception_applies_internal(pg_temp.job(21)), 'lo que entra desde ahí la lleva');
select ok(not public.job_reception_applies_internal(pg_temp.job(24)), 'la bici que ya estaba en el taller, no');

-- ---------------------------------------------------------------------------
-- Lo que dice
-- ---------------------------------------------------------------------------

select is(public.job_asked_for_customer_internal('CAMBIO DE CAMARA TRASERA + REGULACION DE FRENOS [CONSEGUIR ADAPTADOR]')::text,
  '{"Cambio de cámara trasera","Regulación de frenos"}', 'lo pedido se dice como en el catálogo, sin las notas del taller');
select is(public.job_asked_for_customer_internal('cambio de eje trasero')::text, '{"Cambio de eje trasero"}',
  'lo que el lector agrega solo no lo pidió el cliente');
select is(public.job_asked_for_customer_internal('CAMBIO DE PATA DE CAMBIO y cambio de patines')::text,
  '{"Reemplazo de cambio trasero","Cambio de patines"}', 'con las palabras del taller');
select is(public.job_asked_for_customer_internal('presupuesto del cliente $40.000')::text, '{}', 'una nota no es un pedido');

create temporary table dice on commit drop as select public.job_reception_content_internal(pg_temp.job(21)) as d;
select is((select d->'steps' from dice), jsonb_build_array(
    jsonb_build_object('kind', 'free', 'title', '15 días sin costo', 'body', 'Desde el aviso de que está lista.'),
    jsonb_build_object('kind', 'storage', 'title', '$1.000 por día', 'body', 'Desde el día 16, con tope de $30.000.'),
    jsonb_build_object('kind', 'unclaimed', 'title', '23 dic 2027',
      'body', 'Al año sin retiro se entiende abandonada (art. 42, Ley 19.496). Con aviso previo.')), 'los tres plazos, con sus palabras');
select is((select d #>> '{conditions,1,body}' from dice),
  'Trabajo, 45 días. Repuestos nuevos, 6 meses. Sin perjuicio de la garantía legal.', 'la garantía');
select is((select d #>> '{customer,phone}' from dice), '56955550101', 'el celular, entero');
select is((select concat_ws('|', d->>'item', d #>> '{bikes,0,color}', d #>> '{bikes,0,frame_size}', d #>> '{bikes,0,serial_number}') from dice),
  'Trek 3700|Azul marino|M|WTU221C0412', 'la bici');
select is(public.job_reception_content_internal(pg_temp.job(25)) #>> '{steps,2,body}',
  'Al año sin retiro se entiende abandonado (art. 42, Ley 19.496). Con aviso previo.', 'un componente concuerda');

-- ---------------------------------------------------------------------------
-- Las versiones
-- ---------------------------------------------------------------------------

select pg_temp.be(91);
create temporary table abierta on commit drop as select public.open_job_reception_v1(pg_temp.id(21)) as r;
select is((select concat_ws('|', r->>'applies', r->>'accepted', r #>> '{document,version}') from abierta), 'true|false|1', 'la primera versión');
select is((public.open_job_reception_v1(pg_temp.id(21))) #>> '{document,version}', '1', 'abrirla de nuevo no hace otra');
select is((public.note_job_arrival_v1(pg_temp.id(21), pg_temp.id(141), array[' Rayón en  el tubo superior ', '', 'Rayón en el tubo superior'],
    array['Luces', 'caramayola']) #> '{document,bikes,0}') - array['color', 'frame_size', 'serial_number', 'name'],
  '{"state": ["Rayón en el tubo superior"], "stays": ["Luces", "caramayola"]}'::jsonb, 'cómo llegó y qué queda con ella');
select is((public.job_reception_v1(pg_temp.id(21))) #>> '{document,version}', '2', 'cambió lo que dice: otra versión');
select is((select count(*)::integer from public.mechanic_job_reception_documents where job_id = pg_temp.id(21)), 2, 'la primera queda');
select throws_ok($$update public.mechanic_job_reception_documents set version = 9$$, '55000',
  'El registro de la recepción no se cambia: nace otra versión', 'una versión no se edita');
select pg_temp.be(92);
select throws_ok(format('select public.job_reception_v1(%L)', pg_temp.id(21)), 'P0002', 'job_reception_not_found', 'otro taller no la ve');
select pg_temp.be(null);

select is((select facts->'reception' from public.mechanic_job_phase_facts_internal(pg_temp.id(1), array[pg_temp.id(22)])), '{}'::jsonb,
  'un ingreso sin documento todavía también está por aceptar');
select is((select (facts->'reception') - 'id' - 'at' from public.mechanic_job_phase_facts_internal(pg_temp.id(1), array[pg_temp.id(21)])), '{"version": 2}'::jsonb,
  'con documento y sin el sí, igual');

-- ---------------------------------------------------------------------------
-- El aviso con su botón
-- ---------------------------------------------------------------------------

select is(public.workshop_notice_enqueue_internal(pg_temp.id(1), pg_temp.id(n), 'received', pg_temp.id(n + 300),
    clock_timestamp(), pg_temp.id(91), false, true), 1, 'el aviso del trabajo ' || n)
  from unnest(array[21, 22, 23, 24, 25]) n;

-- Alguien la tiene abierta para firmar: el mensaje espera unos minutos.
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(21, 'received')).id, clock_timestamp(), true), 'pending',
  'mientras se firma, el aviso espera');
select ok((pg_temp.notice(21, 'received')).available_at > clock_timestamp() + interval '8 minutes', 'y vuelve en unos minutos');
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(21, 'received')).id,
    clock_timestamp() + interval '11 minutes', true), 'sent', 'pasado el rato, sale con su botón');
select is((pg_temp.notice(21, 'received')).template_name, 'taller_recepcion_pdf_v1', 'con la plantilla que se acepta');
select is(pg_temp.said(21, 'received'),
  'Hola Camila, ya tenemos tu Trek 3700 en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Revísalo con calma y, si tienes alguna duda, la vemos por aquí.',
  'con el texto aprobado');
select is((select concat_ws('|', r->>'actionType', r->>'actionKind', r->>'actionTargetId') from pg_temp.request(21, 'received') r),
  'accept_reception|job|' || pg_temp.id(21), 'pide la clave que acepta');
select is(((pg_temp.notice(21, 'received')).details->>'reception_document_id')::uuid,
  (select id from public.mechanic_job_reception_documents where job_id = pg_temp.id(21) and version = 2), 'y recuerda qué versión llevaba');
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(24, 'received')).id, clock_timestamp(), true), 'sent', 'la que ya estaba');
select is((pg_temp.notice(24, 'received')).template_name, 'taller_recibida_v3', 'sale con el aviso de siempre');

-- El PDF se dibuja con esa versión y nombra el botón.
select is(public.workshop_notice_document_v1(pg_temp.request(21, 'received')->>'templateDocumentToken') - 'document', '{"kind": "reception"}'::jsonb,
  'el código dibuja la recepción');
select is((select concat_ws('|', d->>'version', d->>'accept_button', d->>'city', d #>> '{storefront,displayName}', d ? 'acceptances')
             from (select public.workshop_notice_document_v1(pg_temp.request(21, 'received')->>'templateDocumentToken')->'document' as d) x),
  '2|Acepto las condiciones|Viña del Mar|Taller A|f', 'su versión, su botón y la tienda');

-- ---------------------------------------------------------------------------
-- «Acepto las condiciones»
-- ---------------------------------------------------------------------------

-- Como la deja whatsapp-send después de mandarla.
create function pg_temp.sent_as_card(p_message uuid, p_job uuid, p_wamid text, p_action text, p_notice uuid, p_more jsonb default '{}') returns void language sql as $$
  update public.messages
     set type = 'action_request', external_message_id = p_wamid, external_status = 'accepted',
         metadata = metadata || coalesce((select o.request->'metadata' from public.whatsapp_outbox o where o.message_id = p_message), '{}')
           || jsonb_build_object('target_id', p_job, 'jobId', p_job, 'status', 'pending', 'action_revision_ms', 1760000000001,
           'action_token', format('job:%s:%s:1760000000001', p_job, p_action), 'action_reject_token', null,
           'action_allowed_actions', jsonb_build_array(p_action), 'workshop_notice_id', p_notice) || p_more
   where id = p_message $$;
create function pg_temp.tap(p_card uuid, p_wamid text, p_job uuid, p_action text, p_text text, p_key text default null) returns jsonb language plpgsql as $$
declare
  v_card public.messages%rowtype;
  v_payload jsonb;
begin
  select * into v_card from public.messages where id = p_card;
  v_payload := jsonb_build_object('message', jsonb_build_object('id', p_wamid, 'from', '56955550101', 'timestamp', '1798051440',
    'context', jsonb_build_object('id', v_card.external_message_id),
    'button', jsonb_build_object('payload', coalesce(p_key, format('job:%s:%s:1760000000001', p_job, p_action)), 'text', p_text)));
  insert into public.whatsapp_webhook_events (tenant_id, channel_id, event_key, event_type, direction, payload)
  values (v_card.tenant_id, pg_temp.id(131), 'message:' || p_wamid, 'message', 'inbound', v_payload) on conflict do nothing;
  insert into public.messages (conversation_id, tenant_id, content, type, metadata, external_provider, external_message_id, message_direction)
  select v_card.conversation_id, v_card.tenant_id, p_text, 'text', jsonb_build_object('raw_payload', v_payload), 'whatsapp', p_wamid, 'inbound'
   where not exists (select 1 from public.messages where external_message_id = p_wamid);
  return public.apply_whatsapp_job_action(p_job, p_action, p_wamid, '{}', v_card.external_message_id, 1760000000001);
end $$;

select pg_temp.sent_as_card((pg_temp.notice(21, 'received')).message_id, pg_temp.id(21), 'wamid.recepcion.21', 'accept_reception', (pg_temp.notice(21, 'received')).id);
create temporary table toque on commit drop as
  select pg_temp.tap((pg_temp.notice(21, 'received')).message_id, 'wamid.toque.21', pg_temp.id(21), 'accept_reception', 'Acepto las condiciones') as r;
select is((select r->>'reception_document_id' from toque), (pg_temp.notice(21, 'received')).details->>'reception_document_id', 'acepta la versión de ese mensaje');
select is((select concat_ws('|', method, phone, button_text, external_message_id, to_char(accepted_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI'), signer_name, content_hash = (
              select content_hash from public.mechanic_job_reception_documents d where d.id = a.document_id))
             from public.mechanic_job_reception_acceptances a where a.job_id = pg_temp.id(21)),
  'whatsapp_button|56955550101|Acepto las condiciones|wamid.toque.21|2026-12-23 18:44|Camila Rojas|t',
  'queda con qué, desde dónde, a qué hora lo tocó y la huella de lo que vio');
select ok((select code ~ '^[0-9A-F]{4}-[0-9A-F]{4}$' and code = upper(left(evidence_hash, 4) || '-' || substr(evidence_hash, 5, 4))
             from public.mechanic_job_reception_acceptances where job_id = pg_temp.id(21)), 'con su código');
select is((select status from public.mechanic_jobs where id = pg_temp.id(21)), 'PENDIENTE', 'el trabajo no se mueve');
select throws_ok($$delete from public.mechanic_job_reception_acceptances$$, '55000', 'El registro de la recepción no se cambia: nace otra versión', 'una aceptación no se borra');

select is((select concat_ws('|', o.request->>'type', o.request->>'caption', o.request->>'documentFilename')
             from public.whatsapp_outbox o where o.client_message_id = 'card-reply:wamid.toque.21'),
  'document|Gracias, Camila. Te dejamos tu copia con la aceptación.|Recepción PG-R21, aceptada.pdf', 'recibe su copia al tiro');
select is((select m.type || '|' || (m.metadata->>'filename') from public.whatsapp_outbox o join public.messages m on m.id = o.message_id
            where o.client_message_id = 'card-reply:wamid.toque.21'), 'file|Recepción PG-R21, aceptada.pdf', 'el chat la muestra como documento');
select is((select concat_ws('|', d ? 'accept_button', d #>> '{acceptances,0,method}', d #>> '{acceptances,0,button_text}') from (
             select public.workshop_notice_document_v1((select o.request->>'templateDocumentToken' from public.whatsapp_outbox o
                      where o.client_message_id = 'card-reply:wamid.toque.21'))->'document' as d) x),
  'f|whatsapp_button|Acepto las condiciones', 'la copia trae la aceptación puesta');

select is(pg_temp.tap((pg_temp.notice(21, 'received')).message_id, 'wamid.toque.21b', pg_temp.id(21), 'accept_reception', 'Acepto las condiciones')->>'duplicate',
  'true', 'tocarlo otra vez es el mismo sí');
select is((select count(*)::integer from public.mechanic_job_reception_acceptances where job_id = pg_temp.id(21)), 1, 'una sola aceptación');
select throws_ok(format($$select pg_temp.tap(%L, 'wamid.toque.21c', %L, 'accept_reception', 'x', 'job:otra:accept_reception:1')$$,
    (pg_temp.notice(21, 'received')).message_id, pg_temp.id(21)), '42501', null, 'una clave que no es la de ese mensaje no acepta');

select pg_temp.be(91);
select throws_ok(format('select public.note_job_arrival_v1(%L, %L, null, null)', pg_temp.id(21), pg_temp.id(141)), '55000', 'job_reception_already_accepted',
  'lo aceptado no se cambia después');
update public.bikes set color = 'Negro' where id = pg_temp.id(141);
select is((public.open_job_reception_v1(pg_temp.id(21))) #>> '{document,bikes,0,color}', 'Azul marino', 'lo aceptado queda como era');
select is((public.job_reception_v1(pg_temp.id(21)))->>'accepted', 'true', 'y el trabajo lo sabe');

-- ---------------------------------------------------------------------------
-- La firma en el taller
-- ---------------------------------------------------------------------------

create temporary table firma on commit drop as
  select jsonb_build_object('width', 330, 'height', 200, 'strokes', jsonb_build_array(
    '[20,120,30,80,45,60,60,110,75,130,90,70,110,60,130,120]'::jsonb, '[150,100,170,60,190,120,220,90]'::jsonb)) as s;
create temporary table para_firmar on commit drop as select public.open_job_reception_v1(pg_temp.id(22)) as r;
select throws_ok(format($$select public.sign_job_reception_v1(%L, %L, '{"width": 330, "height": 200, "strokes": [[10, 10]]}')$$,
    (select r #>> '{document,id}' from para_firmar), (select r #>> '{document,content_hash}' from para_firmar)),
  '22023', 'job_reception_signature_invalid', 'un toque suelto no es una firma');
select throws_ok(format($$select public.sign_job_reception_v1(%L, repeat('0', 64), (select s from firma))$$, (select r #>> '{document,id}' from para_firmar)),
  '55000', 'job_reception_changed', 'se firma lo que se mostró');
select is(public.sign_job_reception_v1((select (r #>> '{document,id}')::uuid from para_firmar), (select r #>> '{document,content_hash}' from para_firmar),
    (select s from firma)) #>> '{document,acceptances,0,signature,width}', '330', 'la firma queda en el documento');
select is((select concat_ws('|', method, taken_by = pg_temp.id(91), signer_name) from public.mechanic_job_reception_acceptances where job_id = pg_temp.id(22)),
  'signature|t|Camila Rojas', 'con quién tenía el teléfono');
select ok((pg_temp.notice(22, 'received')).available_at <= clock_timestamp(), 'su mensaje se adelanta');
select pg_temp.be(null);
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(22, 'received')).id, clock_timestamp(), true), 'sent', 'y sale');
select is((select concat_ws('|', (pg_temp.notice(22, 'received')).template_name, pg_temp.request(22, 'received') ? 'actionType')),
  'taller_recepcion_firmada_v1|f', 'con su copia firmada, sin nada que aceptar');

-- Si el mensaje ya había salido, la firma manda la copia en uno propio.
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(23, 'received')).id, clock_timestamp(), true), 'sent', 'el de Pedro salió con el botón');
select pg_temp.be(91);
create temporary table pedro on commit drop as select public.open_job_reception_v1(pg_temp.id(23)) as r;
select public.sign_job_reception_v1((select (r #>> '{document,id}')::uuid from pedro), (select r #>> '{document,content_hash}' from pedro), (select s from firma));
select pg_temp.be(null);
select is((pg_temp.notice(23, 'reception_copy')).state, 'pending', 'nace el aviso de la copia');
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(23, 'reception_copy')).id, clock_timestamp(), true), 'sent', 'que sale solo');
select is((pg_temp.notice(23, 'reception_copy')).template_name, 'taller_recepcion_firmada_v1', 'con la plantilla de la copia');

-- «Enviar por WhatsApp», sin esperar.
select pg_temp.be(91);
select is((select concat_ws('|', r->>'sent', r->>'reason') from public.send_job_reception_v1(pg_temp.id(25)) r), 'true', 'se manda desde el paso de la firma');
select is((select concat_ws('|', r->>'sent', r->>'reason') from public.send_job_reception_v1(pg_temp.id(24)) r), 'false|not_applicable',
  'a la que ya estaba en el taller no se le pide');
select pg_temp.be(null);

-- Dos mensajes con dos versiones: el botón de cada uno acepta la suya.
create temporary table dos (vez integer, message_id uuid, document_id text) on commit drop;
select is(public.workshop_notice_enqueue_internal(pg_temp.id(1), pg_temp.id(26), 'received', pg_temp.id(326), clock_timestamp(), pg_temp.id(91), false, true), 1, 'otro ingreso');
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(26, 'received')).id, clock_timestamp(), true), 'sent', 'sale');
insert into dos select 1, notice.message_id, notice.details->>'reception_document_id' from public.workshop_customer_notices notice where notice.job_id = pg_temp.id(26);
select pg_temp.sent_as_card((select message_id from dos where vez = 1), pg_temp.id(26), 'wamid.recepcion.26a', 'accept_reception', (pg_temp.notice(26, 'received')).id);
update public.workshop_customer_notices set sent_at = sent_at - interval '10 minutes', attempt_count = 1 where job_id = pg_temp.id(26);
select pg_temp.be(91);
select public.note_job_arrival_v1(pg_temp.id(26), pg_temp.id(141), array['Llanta trasera golpeada'], '{}');
select is((select r->>'sent' from public.send_job_reception_v1(pg_temp.id(26)) r), 'true', 'se manda de nuevo, con lo que se anotó');
select pg_temp.be(null);
insert into dos select 2, notice.message_id, notice.details->>'reception_document_id' from public.workshop_customer_notices notice where notice.job_id = pg_temp.id(26);
select is((select count(distinct document_id)::integer from dos), 2, 'es otra versión');
select is(pg_temp.tap((select message_id from dos where vez = 1), 'wamid.toque.26', pg_temp.id(26), 'accept_reception', 'Acepto las condiciones')->>'reception_document_id',
  (select document_id from dos where vez = 1), 'el botón del primer mensaje acepta la del primero');

-- ---------------------------------------------------------------------------
-- El presupuesto es la segunda oportunidad
-- ---------------------------------------------------------------------------

select is((public.job_reception_waiting_internal(pg_temp.job(21))).id, null::uuid, 'a quien ya aceptó no se le repite');
select isnt((public.job_reception_waiting_internal(pg_temp.job(25))).id, null::uuid, 'a quien falta, sí');
select ok(position('Al aprobar aceptas también las condiciones de retiro, bodegaje y garantía que van en el PDF.'
    in public.workshop_quote_review_summary_internal(pg_temp.job(25), 'Camila')) > 0, 'el resumen se lo dice');
select ok(position('Al aprobar aceptas' in public.workshop_quote_review_summary_internal(pg_temp.job(21), 'Camila')) = 0, 'y a los demás no');
select is(public.workshop_notice_enqueue_internal(pg_temp.id(1), pg_temp.id(25), 'quote_ready', pg_temp.id(325), clock_timestamp(), pg_temp.id(91), false, true), 1,
  'el presupuesto');
update public.mechanic_jobs set status = 'ESPERANDO_APROBACION' where id = pg_temp.id(25);
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(25, 'quote_ready')).id, clock_timestamp(), true), 'sent', 'sale');
select is(jsonb_array_length(public.workshop_notice_document_v1(pg_temp.request(25, 'quote_ready')->>'templateDocumentToken') #> '{document,reception,steps}'), 3,
  'con las condiciones en su PDF');
create temporary table resumen on commit drop as
  select public.whatsapp_quote_confirmation_internal(pg_temp.id(1), m.conversation_id, pg_temp.id(11), '56955550101', pg_temp.id(25), m.id, 'quote-review:prueba') as id
    from public.messages m where m.id = (pg_temp.notice(25, 'quote_ready')).message_id;
select is((select o.request #>> '{metadata,reception_document_id}' from public.whatsapp_outbox o, resumen where o.message_id = resumen.id),
  (public.job_reception_waiting_internal(pg_temp.job(25))).id::text, 'el resumen lleva qué versión acepta');
select pg_temp.sent_as_card((select id from resumen), pg_temp.id(25), 'wamid.resumen.25', 'approve_quote', null,
  jsonb_build_object('amount', 20000));
select is(pg_temp.tap((select id from resumen), 'wamid.toque.25', pg_temp.id(25), 'approve_quote', 'Sí, apruebo')->>'quotation_status', 'approved', 'aprueba');
select is((select concat_ws('|', method, button_text) from public.mechanic_job_reception_acceptances where job_id = pg_temp.id(25)), 'quote_button|Sí, apruebo',
  'y acepta las condiciones en el mismo toque');
select is((select o.request->>'caption' from public.whatsapp_outbox o where o.client_message_id = 'card-reply:wamid.toque.25:recepcion'),
  'Y aquí va tu copia de la recepción, con las condiciones aceptadas.', 'con su copia');

-- ---------------------------------------------------------------------------
-- El retiro sin costo y el bodegaje
-- ---------------------------------------------------------------------------

select is(public.job_storage_internal(pg_temp.job(21), clock_timestamp()), null::jsonb, 'sin el aviso de que está lista, no corre');
insert into public.workshop_customer_notices (tenant_id, job_id, customer_id, kind, channel, source_id, source_at, recipient, state, sent_at, available_at, expires_at)
select pg_temp.id(1), pg_temp.id(n), pg_temp.id(11), 'ready', 'whatsapp', pg_temp.id(n + 400), '2026-12-28 12:00-03', '56955550101', 'sent',
       '2026-12-28 12:00-03', '2026-12-28 12:00-03', '2026-12-29 12:00-03' from unnest(array[21, 24]) n;
select is(public.job_storage_internal(pg_temp.job(24), '2027-02-01 12:00-03'), null::jsonb, 'a quien no aceptó tampoco');
select is((select concat_ws('|', s->>'free_until', s->>'starts_on', s->>'days', s->>'amount') from public.job_storage_internal(pg_temp.job(21), '2027-01-12 18:00-03') s),
  '2027-01-12|2027-01-13|0|0', 'quince días sin costo desde el aviso');
select is((select concat_ws('|', s->>'days', s->>'amount', s->>'capped') from public.job_storage_internal(pg_temp.job(21), '2027-01-16 10:00-03') s), '4|4000|false', '$1.000 por día');
select is((select concat_ws('|', s->>'days', s->>'amount', s->>'capped') from public.job_storage_internal(pg_temp.job(21), '2027-06-01 10:00-04') s), '140|30000|true', 'con su tope');

-- El aviso, tres días antes; el recordatorio de los 10 días dice lo mismo y no sale.
set local session_replication_role = replica;
update public.mechanic_jobs set status = 'FINALIZADO' where id in (pg_temp.id(21), pg_temp.id(24));
set local session_replication_role = origin;
select is((select string_agg(kind || ' ' || occurrence || ' ' || to_char(due_at at time zone 'America/Santiago', 'DD-MM'), ' | ' order by due_at)
             from public.workshop_notice_reminders_due_internal(pg_temp.id(1), '2026-12-28 12:00-03', '2027-02-28 12:00-03') where job_id = pg_temp.id(21)),
  'pickup_reminder 1 31-12 | storage_notice 1 09-01 | pickup_reminder 3 27-01', 'a quien aceptó, el aviso del bodegaje toma el lugar del de los 10 días');
select is((select string_agg(kind || ' ' || occurrence, ' | ' order by due_at)
             from public.workshop_notice_reminders_due_internal(pg_temp.id(1), '2026-12-28 12:00-03', '2027-02-28 12:00-03') where job_id = pg_temp.id(24)),
  'pickup_reminder 1 | pickup_reminder 2 | pickup_reminder 3', 'al resto, los recordatorios de siempre');
insert into public.workshop_customer_notices (tenant_id, job_id, customer_id, kind, channel, source_id, source_at, recipient, state, available_at, expires_at, actor_id)
values (pg_temp.id(1), pg_temp.id(21), pg_temp.id(11), 'storage_notice', 'whatsapp', (pg_temp.notice(21, 'ready')).id, '2027-01-09 12:00-03', '56955550101', 'pending',
        '2027-01-09 12:00-03', '2027-01-10 12:00-03', pg_temp.id(91));
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(21, 'storage_notice')).id, '2027-01-09 12:00-03', true), 'sent', 'el aviso sale');
select is(pg_temp.said(21, 'storage_notice'),
  'Hola Camila, tu Trek 3700 (trabajo ' || (select job_number from public.mechanic_jobs where id = pg_temp.id(21)) || ') sigue lista para el retiro. Según las condiciones que aceptaste, el retiro es sin costo hasta el 12 de enero y desde el 13 se aplica el bodegaje, $1.000 por día. Si necesitas más tiempo, cuéntanos y lo conversamos.',
  'nombra el trabajo y lo que aceptó (20261224050000)');

-- «Lista» dice hasta cuándo es sin costo sólo a quien aceptó.
delete from public.workshop_customer_notices where kind = 'ready' and tenant_id = pg_temp.id(1);
select is(public.workshop_notice_enqueue_internal(pg_temp.id(1), pg_temp.id(n), 'ready', pg_temp.id(n + 500), clock_timestamp(), pg_temp.id(91), false, true), 1, 'lista ' || n)
  from unnest(array[21, 24]) n;
select is(public.workshop_notice_dispatch_whatsapp_internal((pg_temp.notice(n, 'ready')).id, clock_timestamp() + interval '1 minute', true), 'sent', 'sale ' || n)
  from unnest(array[21, 24]) n;
select is((select string_agg((pg_temp.notice(n, 'ready')).template_name, '|' order by n) from unnest(array[21, 24]) n), 'taller_lista_v5|taller_lista_v4',
  'con la fecha a quien aceptó; como siempre al resto');
select ok(pg_temp.said(21, 'ready') like '%El retiro es sin costo hasta el % de %. Si necesitas coordinarlo, avísanos por aquí.', 'con su fecha');

-- ---------------------------------------------------------------------------
-- La garantía aceptada, la cuenta y los permisos
-- ---------------------------------------------------------------------------

update public.company_settings set value = '30' where tenant_id = pg_temp.id(1) and key = 'workshop_service_warranty_days';
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'workshop_service_warranty_days', '30') on conflict (tenant_id, key) do nothing;
update public.mechanic_jobs set status = 'ENTREGADO' where id in (pg_temp.id(21), pg_temp.id(24));
select is((select string_agg(e.warranty_days_snapshot::text, '|' order by j.job_number) from public.mechanic_job_delivery_events e
             join public.mechanic_jobs j on j.id = e.job_id where j.id in (pg_temp.id(21), pg_temp.id(24)) and e.event_kind = 'delivered'), '45|30',
  'vale la garantía que aceptó; el ajuste nuevo es para los demás');

select pg_temp.be(93);
select is((select jsonb_agg(d->>'job_number' order by d->>'job_number') from jsonb_array_elements(public.list_my_job_reception_documents_v1(pg_temp.id(1))) d),
  '["PG-R21", "PG-R22", "PG-R25", "PG-R26"]'::jsonb, 'Camila ve las suyas en su cuenta, y sólo las suyas');
select pg_temp.be(null);
select is(public.list_my_job_reception_documents_v1(pg_temp.id(1)), '[]'::jsonb, 'sin sesión, ninguna');

select is((select string_agg(f, ', ') from unnest(array['public.job_reception_v1(uuid)', 'public.sign_job_reception_v1(uuid,text,jsonb)',
    'public.list_my_job_reception_documents_v1(uuid)', 'public.send_job_reception_v1(uuid)']) f
  where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute')), null, 'lo que piden las pantallas, sólo con sesión');
select ok(not has_function_privilege('authenticated', 'public.job_reception_file_kept_v1(uuid,uuid,boolean,text,text,integer)', 'execute')
  and not has_any_column_privilege('authenticated', 'public.mechanic_job_reception_acceptances', 'insert, update')
  and not has_any_column_privilege('anon', 'public.mechanic_job_reception_acceptances', 'select')
  and not has_column_privilege('authenticated', 'public.mechanic_job_reception_acceptances', 'signature', 'select'),
  'nadie escribe el registro suelto, y los trazos de la firma van sólo en el documento');
-- El equipo lee lo suyo directo: así lo encuentra el asistente.
select pg_temp.be(91);
set local role authenticated;
select is((select count(distinct job_id)::integer from public.mechanic_job_reception_acceptances), 5, 'el equipo ve quién aceptó');
reset role;
select pg_temp.be(92);
set local role authenticated;
select is((select count(*)::integer from public.mechanic_job_reception_acceptances) + (select count(*)::integer from public.mechanic_job_reception_documents)
  + (select count(*)::integer from public.mechanic_job_arrivals), 0, 'otro taller no ve nada');
reset role;
select pg_temp.be(93);
set local role authenticated;
select is((select count(*)::integer from public.mechanic_job_reception_documents), 0, 'ni un cliente');
reset role;
select pg_temp.be(null);

-- Los hechos de cada fase, que son los que muestra el trabajo.
create function pg_temp.fact(n integer, p_key text) returns jsonb language sql stable as $$
  select facts->p_key from public.mechanic_job_phase_facts_internal(pg_temp.id(1), array[pg_temp.id(n)]) $$;
select is((select concat_ws('|', f->>'method', f->>'version', f ? 'accepted_at') from pg_temp.fact(22, 'reception') f), 'signature|1|t', 'aceptada, con qué');
select is(pg_temp.fact(24, 'reception'), null::jsonb, 'la que ya estaba en el taller no se marca');
select is((select count(*)::integer from public.workshop_backup_policy_issues_internal() i where i.table_name like 'mechanic_job_reception%' or i.table_name = 'mechanic_job_arrivals'), 0,
  'el respaldo sabe qué hacer con cada tabla nueva');
select ok(public.job_reception_file_kept_v1(pg_temp.id(1), (select (r #>> '{document,id}')::uuid from para_firmar), true,
    pg_temp.id(1) || '/recepcion/x/abc-aceptada.pdf', repeat('b', 64), 1200), 'whatsapp-send anota el PDF que salió');
select ok(not public.job_reception_file_kept_v1(pg_temp.id(2), (select (r #>> '{document,id}')::uuid from para_firmar), true,
    pg_temp.id(2) || '/recepcion/x/abc-aceptada.pdf', repeat('b', 64), 1200), 'nunca en la carpeta de otro taller');

select * from finish();
rollback;
