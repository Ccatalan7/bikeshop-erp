-- Una entrega marcada por error y deshecha seguía siendo la primera: la de
-- verdad quedaba como reentrega, sin aviso al cliente, y el comprobante y la
-- garantía salían de la equivocada. La regla es la misma de los movimientos en
-- pie (20261222040000): si el movimiento no pasó, su entrega tampoco.
begin;
set local lock_timeout = '5s';

-- La entrega y su movimiento nacen en el mismo cambio, la entrega primero: su
-- movimiento es el primero que anota el registro desde ella. Las anteriores al
-- registro (2026-08-05) no tienen uno y siguen en pie.
create view public.mechanic_job_standing_deliveries with (security_invoker = true) as
select e.*
  from public.mechanic_job_delivery_events e
  left join lateral (
    select t.id
      from public.mechanic_job_status_transitions t
     where e.source = 'status_transition'
       and t.tenant_id = e.tenant_id
       and t.job_id = e.job_id
       and t.occurred_at >= e.occurred_at
       and t.occurred_at < e.occurred_at + interval '1 minute'
     order by t.occurred_at, t.created_at
     limit 1
  ) move on true
 where move.id is null
    or exists (select 1 from public.mechanic_job_standing_moves standing where standing.id = move.id);
comment on view public.mechanic_job_standing_deliveries is
  'Las entregas que siguen en pie: sin las deshechas ni la que anota Deshacer al devolver un trabajo a entregado.';

create view public.mechanic_job_standing_delivery_documents with (security_invoker = true) as
select d.*
  from public.mechanic_job_delivery_documents d
 where exists (select 1 from public.mechanic_job_standing_deliveries e where e.id = d.delivery_event_id);
comment on view public.mechanic_job_standing_delivery_documents is
  'Los comprobantes cuya entrega sigue en pie.';

-- La vista de garantía la lee la app con la sesión de la persona. Cada una de
-- estas vistas respeta las políticas de sus tablas, así que cada taller ve lo suyo.
revoke all on public.mechanic_job_standing_deliveries, public.mechanic_job_standing_delivery_documents
  from public, anon, authenticated, service_role;
grant select on public.mechanic_job_standing_moves, public.mechanic_job_standing_deliveries to authenticated;

do $patch$
declare
  c record;
  body text;
  seen int;
begin
  for c in select * from (values
    -- Quién pregunta si ya se entregó.
    ('public.agent_open_evidence_internal(uuid,text)', 'c9b2411aa9320c5044fc441b34748922', 1,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    ('public.bike_maintenance_reminder_v1(uuid)', '58a5dcc05c2d59364d99d3c1eeeea41d', 1,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    ('public.set_bike_maintenance_reminder_v1(uuid,boolean)', 'a1d76b4aec44afc85f638d34478beef1', 1,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    ('public.maintenance_last_time_internal(public.mechanic_jobs)', '5f65ef7f1940bc3e5926da4748fc2772', 1,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    ('public.chat_review_other_task_done_internal(public.chat_review_actions)', '6c5f01ffcbfd31c08c0a0188f683a954', 2,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    ('public.smart_task_settle_moot_internal(uuid,uuid)', '86dd668c45cab13cdf0389adb614f92d', 1,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    ('public.get_mechanic_job_time_metrics(uuid[])', 'a9ffe7fa6347645f01ec74b4f5bd5a61', 2,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    ('public.process_whatsapp_review_requests_v1(timestamptz)', '0def46636b368238742d9a917b753922', 1,
     'public.mechanic_job_delivery_events e', 'public.mechanic_job_standing_deliveries e'),
    -- La garantía corre desde la última entrega en pie.
    ('public.extend_mechanic_job_service_warranty_mode_ledger(uuid,timestamptz,text,text)', '3bf72e4e4fd3a87658039729f6473b2d', 1,
     E'select * into v_window\n  from public.mechanic_job_delivery_events', E'select * into v_window\n  from public.mechanic_job_standing_deliveries'),
    ('public.register_mechanic_job_warranty_claim_mode_070(uuid,uuid,text)', '743bea511a42ab5f71cbdf8d21c7c0f3', 1,
     E'select * into v_delivery\n  from public.mechanic_job_delivery_events', E'select * into v_delivery\n  from public.mechanic_job_standing_deliveries'),
    -- Al entregar: la primera es la primera que sigue en pie.
    ('public.capture_mechanic_job_delivery_event()', 'de01d8a7957f7b681514bee7dad68730', 1,
     'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event'),
    -- El comprobante de una entrega deshecha no vale, y el de verdad lo reemplaza.
    ('public.create_job_delivery_document_internal(uuid)', 'a495a7224416ef06a4c07ce8e8f5f089', 1,
     '  on conflict (tenant_id, job_id) do nothing',
     $new$  on conflict (tenant_id, job_id) do update set
    delivery_event_id = excluded.delivery_event_id,
    job_number = excluded.job_number,
    delivered_at = excluded.delivered_at,
    service_warranty_days = excluded.service_warranty_days,
    service_warranty_expires_at = excluded.service_warranty_expires_at,
    parts_warranty_months = excluded.parts_warranty_months,
    parts_warranty_expires_at = excluded.parts_warranty_expires_at,
    snapshot = excluded.snapshot,
    created_by = excluded.created_by
  where not exists (
    select 1 from public.mechanic_job_standing_deliveries standing
     where standing.id = mechanic_job_delivery_documents.delivery_event_id)$new$),
    ('public.list_my_job_delivery_documents_v1(uuid)', '3e2f375205ca3df16e3360cd3bcad670', 1,
     'public.mechanic_job_delivery_documents document', 'public.mechanic_job_standing_delivery_documents document'),
    ('public.workshop_notice_document_v1(text)', '048727f2f9e3d42ae2797c5c236718d8', 1,
     'public.mechanic_job_delivery_documents document', 'public.mechanic_job_standing_delivery_documents document'),
    -- «Lista para retirar» que no salió porque ya figuraba entregada se vuelve a
    -- armar si el trabajo vuelve a estar listo. Sigue saliendo una vez por trabajo.
    ('public.workshop_notice_rearms_internal(text,text,text,timestamptz,timestamptz)', '03577d3d92b55661f76c9f4b939142c1', 1,
     $old$and p_reason = 'job_moved_on'$old$,
     $new$and (p_reason = 'job_moved_on' or (p_reason = 'already_delivered' and p_kind in ('ready', 'released')))$new$)
  ) v(firma, huella, veces, antes, despues) loop
    select pg_get_functiondef(p.oid) into body from pg_proc p
     where p.oid = to_regprocedure(c.firma) and md5(p.prosrc) = c.huella;
    seen := (length(body) - length(replace(body, c.antes, ''))) / length(c.antes);
    if seen is distinct from c.veces then raise exception 'Revisar la versión instalada de %', c.firma; end if;
    execute replace(body, c.antes, c.despues);
  end loop;

  -- Los avisos: la entrega en pie, y Deshacer puede rearmar un aviso que calló,
  -- nunca crear uno. Un trabajo terminado antes de que existieran los avisos no
  -- los tiene: entregarlo por error y deshacer le escribía al cliente.
  select pg_get_functiondef(p.oid) into body from pg_proc p
   where p.oid = 'public.process_workshop_customer_notices_v1(timestamptz)'::regprocedure and md5(p.prosrc) = '99f3ce9d7811992f7e0596a1f92e7e40';
  if body is null or strpos(body, 'and transition.from_status is distinct from transition.to_status') = 0 then
    raise exception 'Revisar la versión instalada de process_workshop_customer_notices_v1';
  end if;
  execute replace(replace(body,
    'public.mechanic_job_delivery_events delivery', 'public.mechanic_job_standing_deliveries delivery'),
    'and transition.from_status is distinct from transition.to_status',
    $new$and transition.from_status is distinct from transition.to_status
         and (transition.undoes_transition_id is null or exists (
           select 1 from public.workshop_customer_notices silenced
            where silenced.tenant_id = transition.tenant_id
              and silenced.job_id = transition.job_id
              and silenced.state = 'skipped'))$new$);

  -- Dos que leen a la vez la entrega y su comprobante.
  select pg_get_functiondef(p.oid) into body from pg_proc p
   where p.oid = 'public.ensure_job_delivery_document_v1(uuid)'::regprocedure and md5(p.prosrc) = '23a2abd45a53f592b7c19fe6344763f4';
  if body is null then raise exception 'Revisar la versión instalada de ensure_job_delivery_document_v1'; end if;
  execute replace(replace(body,
    'public.mechanic_job_delivery_documents document', 'public.mechanic_job_standing_delivery_documents document'),
    'public.mechanic_job_delivery_events event', 'public.mechanic_job_standing_deliveries event');
  select pg_get_functiondef(p.oid) into body from pg_proc p
   where p.oid = 'public.job_move_plans_internal_v1(uuid,uuid[])'::regprocedure and md5(p.prosrc) = '8a3befae97b87de190cb91cf74521f6c';
  if body is null then raise exception 'Revisar la versión instalada de job_move_plans_internal_v1'; end if;
  execute replace(replace(body,
    'public.mechanic_job_delivery_documents doc', 'public.mechanic_job_standing_delivery_documents doc'),
    'public.mechanic_job_delivery_events e', 'public.mechanic_job_standing_deliveries e');

  body := pg_get_viewdef('public.mechanic_job_service_warranty_view'::regclass);
  seen := (length(body) - length(replace(body, 'mechanic_job_delivery_events event', ''))) / length('mechanic_job_delivery_events event');
  if seen <> 2 then raise exception 'Revisar la versión instalada de mechanic_job_service_warranty_view'; end if;
  execute 'create or replace view public.mechanic_job_service_warranty_view with (security_invoker = true) as '
    || replace(body, 'mechanic_job_delivery_events event', 'mechanic_job_standing_deliveries event');
end
$patch$;

-- Antes de que existiera Deshacer, dos entregas con comprobante se marcaron por
-- error y se devolvieron a mano a los segundos. Su comprobante y su garantía
-- quedaron con esa hora: pasan a la entrega real. El libro de entregas no se
-- edita, así que la corrección queda ahí con lo que decía antes.
with mistaken as (
  select document.id as document_id, document.tenant_id, document.job_id,
         document.delivered_at, document.service_warranty_days, document.service_warranty_expires_at,
         document.parts_warranty_months, document.parts_warranty_expires_at,
         wrong.id as wrong_id, delivered.id as real_id, delivered.occurred_at as real_at
    from public.mechanic_job_delivery_documents document
    join public.mechanic_job_delivery_events wrong
      on wrong.id = document.delivery_event_id and wrong.source = 'status_transition'
    join lateral (
      select t.occurred_at from public.mechanic_job_status_transitions t
       where t.tenant_id = document.tenant_id and t.job_id = document.job_id
         and t.occurred_at > wrong.occurred_at and not t.to_triggers_delivery
       order by t.occurred_at limit 1) back on back.occurred_at < wrong.occurred_at + interval '10 minutes'
    join lateral (
      select e.id, e.occurred_at from public.mechanic_job_delivery_events e
       where e.tenant_id = document.tenant_id and e.job_id = document.job_id
         and e.event_kind = 'redelivered' and e.occurred_at > back.occurred_at
       order by e.occurred_at limit 1) delivered on true
), traced as (
  insert into public.mechanic_job_delivery_events (
    tenant_id, job_id, event_kind, occurred_at, starts_warranty_window,
    warranty_days_snapshot, warranty_started_at, warranty_expires_at,
    parts_warranty_months_snapshot, parts_warranty_expires_at, reason, source, operation_key, metadata)
  select tenant_id, job_id, 'warranty_extended', clock_timestamp(), true,
         service_warranty_days, real_at, real_at + make_interval(days => service_warranty_days),
         parts_warranty_months, real_at + make_interval(months => parts_warranty_months),
         'La entrega se marcó por error y se devolvió al momento. La garantía corre desde la entrega real.',
         'manual_extension', 'entrega-por-error:20261222080000:' || job_id,
         jsonb_build_object('entrega_por_error', wrong_id, 'entrega_real', real_id, 'antes', jsonb_build_object(
           'delivered_at', delivered_at, 'service_warranty_expires_at', service_warranty_expires_at,
           'parts_warranty_expires_at', parts_warranty_expires_at))
    from mistaken
  returning job_id
)
update public.mechanic_job_delivery_documents document set
  delivery_event_id = mistaken.real_id,
  delivered_at = mistaken.real_at,
  service_warranty_expires_at = mistaken.real_at + make_interval(days => mistaken.service_warranty_days),
  parts_warranty_expires_at = mistaken.real_at + make_interval(months => mistaken.parts_warranty_months)
  from mistaken
 where document.id = mistaken.document_id;
commit;
