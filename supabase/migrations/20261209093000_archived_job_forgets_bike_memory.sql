-- Un trabajo borrado deja de hablar en la ficha de sus bicis (inspección
-- nocturna del 2026-12-09, área «bicicletas del trabajo»).
--
-- Lo medido esa madrugada: 13 trabajos borrados (archivados) seguían
-- escritos en la memoria de 9 bicis: 4 intervenciones, una parte «instalada»,
-- 48 observaciones de diagnóstico y 18 estados de sistema, en 21 sistemas.
-- La ficha de la bici (`bike_record_panel`) los muestra, mientras la lista de
-- visitas de la misma ficha ya saca los trabajos borrados. Dos casos lo
-- muestran:
--   - un presupuesto «solo informativo», borrado al día siguiente, dejó en
--     su bici cuatro intervenciones y un freno delantero «instalado» que
--     nunca se instaló;
--   - un trabajo borrado porque «la bicicleta no es la correcta» dejó 16
--     observaciones y 4 estados del diagnóstico de otra bici en esta.
--
-- La raíz: borrar un trabajo (`set_mechanic_job_archived_internal`) no
-- tocaba lo que el trabajo había derivado en la memoria. Lo que un guardado
-- reemplaza (`apply_job_bike_memory_v1`, 20261206093000) es justo eso: borra
-- lo derivado del trabajo, vuelve a instalar la parte que había reemplazado y
-- recalcula cada sistema que tocó. El comando de borrar ahora lo llama con un
-- plan sin bicis, antes de marcar el borrado, en su misma transacción: una
-- sola regla de «qué dejó este trabajo», no una segunda copia.
--
--   - No frena el borrado: si la memoria no se puede olvidar, queda como
--     estaba y sólo se avisa en el registro de la base.
--   - Lo que no es derivado se queda: el historial de la bici
--     (`bike_events`), la ficha técnica que una persona confirmó y lo «no
--     aceptó» de B6.4 (fuente `job_declined_item`; 0 en trabajos borrados).
--   - Restaurar un trabajo no rearma su memoria aquí, porque el plan lo arma
--     la app: vuelve con el próximo guardado del trabajo. Al 2026-12-09
--     nunca se ha restaurado un trabajo (0 de 13 borrados auditados).
--
-- Lo que ya estaba: la misma regla se aplica una vez a cada trabajo borrado
-- que todavía tiene memoria derivada, con los pasos 2 y 5 de
-- `apply_job_bike_memory_v1` copiados tal cual en una función temporal
-- (`apply_job_bike_memory_v1` no acepta un trabajo borrado y pide la sesión
-- de un trabajador). La función temporal muere con la sesión.
--
-- Volver atrás: el comando de borrar vuelve a su versión anterior con
-- supabase/manual_checks/recovery/rollback_20261209093000_archived_job_forgets_bike_memory.sql.
-- La memoria olvidada se vuelve a escribir sola si el trabajo se restaura y
-- se guarda: sale del trabajo, que no cambia.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Lo que se reescribe y lo que se llama tiene que ser lo que se revisó.
do $reviewed$
begin
  if md5(pg_get_functiondef(
       'public.set_mechanic_job_archived_internal(uuid,boolean,text,text)'::regprocedure))
     is distinct from '3458f4aca99bfcef3cd1cad3857046ee' then
    raise exception 'set_mechanic_job_archived_internal cambió desde que se revisó (2026-12-09)';
  end if;
  if md5(pg_get_functiondef(
       'public.apply_job_bike_memory_v1(uuid,jsonb,boolean)'::regprocedure))
     is distinct from '7c92ef066601e5b8975020b0e0aaf2de' then
    raise exception 'apply_job_bike_memory_v1 cambió desde que se revisó (2026-12-09)';
  end if;
end
$reviewed$;

CREATE OR REPLACE FUNCTION public.set_mechanic_job_archived_internal(p_job_id uuid, p_archived boolean, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_actor_id uuid := auth.uid();
  v_reason text := nullif(btrim(p_reason), '');
  v_idempotency_key text := nullif(btrim(p_idempotency_key), '');
  v_event_type text := case when p_archived then 'discarded' else 'restored' end;
  v_action text := case when p_archived then 'archive' else 'restore' end;
  v_operation_key text;
  v_operation_id uuid := gen_random_uuid();
  v_event_id uuid;
  v_job public.mechanic_jobs%rowtype;
  v_after public.mechanic_jobs%rowtype;
  v_existing public.mechanic_job_archive_events%rowtype;
  v_before_snapshot jsonb;
  v_after_snapshot jsonb;
  v_financial_before jsonb;
  v_financial_after jsonb;
  v_item_count_before integer := 0;
  v_item_count_after integer := 0;
  v_bike_count_before integer := 0;
  v_bike_count_after integer := 0;
begin
  if p_archived is null then
    raise exception 'Debes indicar si el trabajo se elimina o se restaura.'
      using errcode = '22023';
  end if;

  if v_actor_id is null or v_tenant_id is null then
    raise exception 'Se requiere una sesión de trabajador autenticada.'
      using errcode = '42501';
  end if;

  if not exists (
    select 1
    from public.user_profiles profile
    where profile.user_id = v_actor_id
      and profile.tenant_id = v_tenant_id
      and coalesce(profile.is_active, false)
  ) then
    raise exception 'El trabajador no tiene una membresía activa en este negocio.'
      using errcode = '42501';
  end if;

  if v_reason is null then
    raise exception 'Debes registrar el motivo de esta acción.'
      using errcode = '22023';
  end if;
  if v_idempotency_key is null then
    raise exception 'La acción requiere una clave de reintento.'
      using errcode = '22023';
  end if;

  v_operation_key := format(
    'mechanic_job_archive:%s:%s:%s',
    p_job_id,
    v_event_type,
    v_idempotency_key
  );

  select *
  into v_job
  from public.mechanic_jobs job
  where job.id = p_job_id
    and job.tenant_id = v_tenant_id
  for update;

  if not found then
    raise exception 'El trabajo no existe en este negocio.'
      using errcode = 'P0002';
  end if;

  select *
  into v_existing
  from public.mechanic_job_archive_events event
  where event.tenant_id = v_tenant_id
    and event.operation_key = v_operation_key;

  if found then
    if v_existing.job_id is distinct from p_job_id
       or v_existing.event_type is distinct from v_event_type then
      raise exception 'La clave de reintento pertenece a otra acción.'
        using errcode = '23514';
    end if;
    return jsonb_build_object(
      'job_id', v_existing.job_id,
      'job_number', v_existing.after_snapshot->>'job_number',
      'archived', v_existing.event_type = 'discarded',
      'operation_id', v_existing.operation_id,
      'event_id', v_existing.id,
      'invoice_id', v_existing.financial_snapshot->>'invoice_id',
      'financial_effects_preserved', true,
      'replayed', true
    );
  end if;

  if p_archived and v_job.deleted_at is not null then
    raise exception 'El trabajo ya está en Eliminados.'
      using errcode = '23514';
  end if;
  if not p_archived and v_job.deleted_at is null then
    raise exception 'El trabajo ya está activo.'
      using errcode = '23514';
  end if;

  -- Serialize against invoice/payment posting when a financial owner exists.
  if v_job.invoice_id is not null then
    perform 1
    from public.sales_invoices invoice
    where invoice.id = v_job.invoice_id
      and invoice.tenant_id = v_tenant_id
    for update;
    if not found then
      raise exception 'El vínculo factura-trabajo está incompleto. No se aplicó ningún cambio.'
        using errcode = '23514';
    end if;
  end if;

  select count(*)::integer
  into v_item_count_before
  from public.mechanic_job_items item
  where item.job_id = v_job.id;

  select count(*)::integer
  into v_bike_count_before
  from public.mechanic_job_bikes job_bike
  where job_bike.job_id = v_job.id;

  select jsonb_build_object(
    'invoice_id', v_job.invoice_id,
    'invoice_status', invoice.status,
    'invoice_total', invoice.total,
    'invoice_paid_amount', invoice.paid_amount,
    'invoice_balance', invoice.balance,
    'active_payment_count', (
      select count(*)
      from public.sales_payments payment
      where payment.invoice_id = v_job.invoice_id
        and payment.tenant_id = v_tenant_id
        and payment.deleted_at is null
    ),
    'active_payment_total', (
      select coalesce(sum(payment.amount), 0)
      from public.sales_payments payment
      where payment.invoice_id = v_job.invoice_id
        and payment.tenant_id = v_tenant_id
        and payment.deleted_at is null
    ),
    'invoice_stock_movement_count', (
      select count(*)
      from public.stock_movements movement
      where movement.tenant_id = v_tenant_id
        and movement.reference = 'sales_invoice:' || v_job.invoice_id::text
    ),
    'invoice_journal_count', (
      select count(*)
      from public.journal_entries entry
      where entry.tenant_id = v_tenant_id
        and (
          entry.source_document_type = 'sales_invoice'
          and entry.source_document_id = v_job.invoice_id
          or entry.source_module = 'sales_invoices'
          and entry.source_reference = invoice.invoice_number
        )
    ),
    'job_stock_movement_count', (
      select count(*)
      from public.stock_movements movement
      where movement.tenant_id = v_tenant_id
        and (
          movement.reference = 'mechanic_job:' || v_job.id::text
          or movement.source_document_type = 'mechanic_job'
          and movement.source_document_id = v_job.id
        )
    ),
    'job_journal_count', (
      select count(*)
      from public.journal_entries entry
      where entry.tenant_id = v_tenant_id
        and (
          entry.source_document_type = 'mechanic_job'
          and entry.source_document_id = v_job.id
          or entry.source_module = 'mechanic_jobs'
          and entry.source_reference in (v_job.id::text, v_job.job_number)
        )
    )
  )
  into v_financial_before
  from (select 1) seed
  left join public.sales_invoices invoice
    on invoice.id = v_job.invoice_id
   and invoice.tenant_id = v_tenant_id;

  v_before_snapshot := public.mechanic_job_archive_snapshot(to_jsonb(v_job));

  insert into public.inventory_accounting_operations (
    id,
    tenant_id,
    operation_key,
    source_channel,
    action,
    document_type,
    document_id,
    actor_id,
    executor,
    old_status,
    new_status,
    before_snapshot,
    context
  ) values (
    v_operation_id,
    v_tenant_id,
    v_operation_key,
    'workshop_job_archive',
    v_action,
    'mechanic_job',
    v_job.id,
    v_actor_id,
    'database_command',
    case when p_archived then v_job.status else 'deleted' end,
    case when p_archived then 'deleted' else v_job.status end,
    v_before_snapshot,
    jsonb_build_object(
      'reason', v_reason,
      'job_number', v_job.job_number,
      'event_type', v_event_type,
      'financial_owner', case
        when v_job.invoice_id is null then 'none'
        else 'sales_invoice'
      end,
      'financial_snapshot_before', v_financial_before,
      'item_count_before', v_item_count_before,
      'bike_count_before', v_bike_count_before
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'accepted',
    'started',
    'mechanic_job',
    v_job.id,
    jsonb_build_object(
      'action', v_action,
      'reason', v_reason,
      'old_state', case when p_archived then 'active' else 'deleted' end,
      'new_state', case when p_archived then 'deleted' else 'active' end
    )
  );

  -- Lo que este trabajo dejó en la memoria de sus bicis (el diagnóstico, las
  -- partes cambiadas y el estado de cada sistema) se va con él, con la misma
  -- regla con que un guardado reemplaza lo suyo: apply_job_bike_memory_v1 con
  -- un plan sin bicis borra lo derivado del trabajo, vuelve a instalar la
  -- parte que había reemplazado y recalcula cada sistema que tocó. Restaurar
  -- el trabajo no la reescribe aquí, porque el plan lo arma la app: vuelve
  -- con el próximo guardado del trabajo. No frena el archivo: si falla, la
  -- memoria queda como estaba y sólo se avisa en el registro de la base
  -- (inspección del 2026-12-09: 13 trabajos borrados seguían en la ficha).
  if p_archived then
    begin
      perform public.apply_job_bike_memory_v1(
        v_job.id,
        jsonb_build_object('job_number', v_job.job_number, 'bikes', '[]'::jsonb),
        false
      );
    exception when others then
      raise warning 'set_mechanic_job_archived: la memoria de las bicis de % quedó como estaba: %',
        v_job.job_number, sqlerrm;
    end;
  end if;

  if p_archived then
    update public.mechanic_jobs
    set deleted_at = clock_timestamp(),
        deleted_by = v_actor_id,
        archive_reason = v_reason,
        archive_operation_id = v_operation_id
    where id = v_job.id
      and tenant_id = v_tenant_id;
  else
    -- Listing customer_id in SET deliberately re-runs the complete workshop
    -- tenant/customer/bicycle/invoice graph guard before restoration.
    update public.mechanic_jobs
    set deleted_at = null,
        deleted_by = null,
        archive_reason = null,
        archive_operation_id = null,
        customer_id = v_job.customer_id
    where id = v_job.id
      and tenant_id = v_tenant_id;
  end if;

  select *
  into v_after
  from public.mechanic_jobs job
  where job.id = v_job.id
    and job.tenant_id = v_tenant_id;

  select count(*)::integer
  into v_item_count_after
  from public.mechanic_job_items item
  where item.job_id = v_job.id;

  select count(*)::integer
  into v_bike_count_after
  from public.mechanic_job_bikes job_bike
  where job_bike.job_id = v_job.id;

  select jsonb_build_object(
    'invoice_id', v_after.invoice_id,
    'invoice_status', invoice.status,
    'invoice_total', invoice.total,
    'invoice_paid_amount', invoice.paid_amount,
    'invoice_balance', invoice.balance,
    'active_payment_count', (
      select count(*)
      from public.sales_payments payment
      where payment.invoice_id = v_after.invoice_id
        and payment.tenant_id = v_tenant_id
        and payment.deleted_at is null
    ),
    'active_payment_total', (
      select coalesce(sum(payment.amount), 0)
      from public.sales_payments payment
      where payment.invoice_id = v_after.invoice_id
        and payment.tenant_id = v_tenant_id
        and payment.deleted_at is null
    ),
    'invoice_stock_movement_count', (
      select count(*)
      from public.stock_movements movement
      where movement.tenant_id = v_tenant_id
        and movement.reference = 'sales_invoice:' || v_after.invoice_id::text
    ),
    'invoice_journal_count', (
      select count(*)
      from public.journal_entries entry
      where entry.tenant_id = v_tenant_id
        and (
          entry.source_document_type = 'sales_invoice'
          and entry.source_document_id = v_after.invoice_id
          or entry.source_module = 'sales_invoices'
          and entry.source_reference = invoice.invoice_number
        )
    ),
    'job_stock_movement_count', (
      select count(*)
      from public.stock_movements movement
      where movement.tenant_id = v_tenant_id
        and (
          movement.reference = 'mechanic_job:' || v_after.id::text
          or movement.source_document_type = 'mechanic_job'
          and movement.source_document_id = v_after.id
        )
    ),
    'job_journal_count', (
      select count(*)
      from public.journal_entries entry
      where entry.tenant_id = v_tenant_id
        and (
          entry.source_document_type = 'mechanic_job'
          and entry.source_document_id = v_after.id
          or entry.source_module = 'mechanic_jobs'
          and entry.source_reference in (v_after.id::text, v_after.job_number)
        )
    )
  )
  into v_financial_after
  from (select 1) seed
  left join public.sales_invoices invoice
    on invoice.id = v_after.invoice_id
   and invoice.tenant_id = v_tenant_id;

  if (p_archived and v_after.deleted_at is null)
     or (not p_archived and v_after.deleted_at is not null)
     or v_item_count_before <> v_item_count_after
     or v_bike_count_before <> v_bike_count_after
     or v_financial_before is distinct from v_financial_after then
    raise exception 'La verificación final del trabajo falló. No se aplicó ningún cambio.'
      using errcode = '23514';
  end if;

  v_after_snapshot := public.mechanic_job_archive_snapshot(to_jsonb(v_after));

  insert into public.mechanic_job_archive_events (
    tenant_id,
    job_id,
    event_type,
    reason,
    actor_id,
    operation_key,
    operation_id,
    before_snapshot,
    after_snapshot,
    financial_snapshot
  ) values (
    v_tenant_id,
    v_job.id,
    v_event_type,
    v_reason,
    v_actor_id,
    v_operation_key,
    v_operation_id,
    v_before_snapshot,
    v_after_snapshot,
    v_financial_after
  )
  returning id into v_event_id;

  update public.inventory_accounting_operations
  set after_snapshot = v_after_snapshot,
      context = context || jsonb_build_object(
        'event_id', v_event_id,
        'financial_snapshot_after', v_financial_after,
        'item_count_after', v_item_count_after,
        'bike_count_after', v_bike_count_after
      )
  where id = v_operation_id
    and tenant_id = v_tenant_id;

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'source_snapshotted',
    'completed',
    'mechanic_job',
    v_job.id,
    jsonb_build_object(
      'before', v_before_snapshot,
      'after', v_after_snapshot,
      'archive_event_id', v_event_id
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'inventory_applied',
    'completed',
    'mechanic_job',
    v_job.id,
    jsonb_build_object(
      'changed', false,
      'job_stock_movement_count',
        v_financial_after->'job_stock_movement_count',
      'invoice_stock_movement_count',
        v_financial_after->'invoice_stock_movement_count'
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'accounting_planned',
    'completed',
    'mechanic_job',
    v_job.id,
    jsonb_build_object(
      'changed', false,
      'linked_invoice_preserved', v_after.invoice_id is not null,
      'active_payment_count', v_financial_after->'active_payment_count',
      'invoice_journal_count', v_financial_after->'invoice_journal_count',
      'job_journal_count', v_financial_after->'job_journal_count'
    )
  );

  perform public.complete_inventory_accounting_operation(
    v_operation_id,
    v_tenant_id,
    jsonb_build_object(
      'job_id', v_job.id,
      'job_number', v_job.job_number,
      'archived', p_archived,
      'archive_event_id', v_event_id,
      'financial_effects_preserved', true
    )
  );

  return jsonb_build_object(
    'job_id', v_job.id,
    'job_number', v_job.job_number,
    'archived', p_archived,
    'operation_id', v_operation_id,
    'event_id', v_event_id,
    'invoice_id', v_after.invoice_id,
    'financial_effects_preserved', true,
    'replayed', false
  );
end;
$function$
;

-- Una vez, para los trabajos ya borrados: los pasos 2 («lo que este trabajo
-- derivó se va») y 5 («cada sistema vaciado toma su estado de lo que la bici
-- tiene ahora») de apply_job_bike_memory_v1, sin cambios.
create function pg_temp.forget_archived_job_bike_memory(p_tenant uuid, p_job_id uuid)
returns integer
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $forget$
declare
  c_observation_sources constant text[] := array['job_diagnosis_sync'];
  c_item_sources constant text[] := array['job_item_sync', 'job_general_item_sync'];
  c_state_sources constant text[] := array[
    'diagnosis_sheet', 'job_diagnosis_sync', 'job_item_sync', 'job_general_item_sync'
  ];
  c_locations constant text[] := array['none', 'front', 'rear', 'left', 'right', 'center'];
  v_tenant uuid := p_tenant;
  v_targets text[] := array[]::text[];
  v_key text;
  v_previous uuid[] := array[]::uuid[];
  v_deleted uuid[] := array[]::uuid[];
  v_row record;
  v_bike_id uuid;
  v_system text;
  v_location text;
  v_observation record;
  v_intervention record;
  v_status text;
  v_has_observation boolean;
  v_has_intervention boolean;
begin
  -- 2. What this job derived before goes. Each system it touched is
  --    recomputed at the end.
  for v_row in
    delete from public.bike_observations o
     where o.tenant_id = v_tenant
       and o.job_id = p_job_id
       and o.source = any (c_observation_sources)
    returning o.bike_id, o.system_key, o.location_key
  loop
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  for v_row in
    delete from public.bike_system_states s
     where s.tenant_id = v_tenant
       and s.job_id = p_job_id
       and s.payload ->> 'source' = any (c_state_sources)
    returning s.bike_id, s.system_key, s.location_key
  loop
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  for v_row in
    delete from public.bike_interventions i
     where i.tenant_id = v_tenant
       and i.job_id = p_job_id
       and i.source = any (c_item_sources)
    returning i.bike_id, i.system_key, i.location_key, i.from_lifecycle_id, i.to_lifecycle_id
  loop
    if v_row.from_lifecycle_id is not null and not v_row.from_lifecycle_id = any (v_previous) then
      v_previous := v_previous || v_row.from_lifecycle_id;
    end if;
    if v_row.to_lifecycle_id is not null and not v_row.to_lifecycle_id = any (v_deleted) then
      v_deleted := v_deleted || v_row.to_lifecycle_id;
    end if;
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  for v_row in
    select l.id, l.bike_id, l.system_key, l.location_key
      from public.bike_component_lifecycles l
     where l.tenant_id = v_tenant
       and l.job_id = p_job_id
       and l.source = any (c_item_sources)
  loop
    if not v_row.id = any (v_deleted) then v_deleted := v_deleted || v_row.id; end if;
    if v_row.bike_id is not null and coalesce(v_row.system_key, '') <> '' then
      v_key := v_row.bike_id::text || '|' || v_row.system_key || '|'
        || case when v_row.location_key = any (c_locations) then v_row.location_key else 'none' end;
      if not v_key = any (v_targets) then v_targets := v_targets || v_key; end if;
    end if;
  end loop;

  delete from public.bike_component_lifecycles l
   where l.tenant_id = v_tenant
     and l.id = any (v_deleted);

  -- A part this job had replaced is installed again when nothing else is
  -- installed in its place.
  for v_row in
    select l.id, l.bike_id, l.component_slot_key, l.location_key
      from public.bike_component_lifecycles l
     where l.tenant_id = v_tenant
       and l.id = any (v_previous)
       and not l.id = any (v_deleted)
     order by l.installed_at desc, l.created_at desc
  loop
    continue when v_row.bike_id is null or coalesce(v_row.component_slot_key, '') = '';
    if not exists (
      select 1
        from public.bike_component_lifecycles other
       where other.tenant_id = v_tenant
         and other.bike_id = v_row.bike_id
         and other.component_slot_key = v_row.component_slot_key
         and other.location_key = coalesce(v_row.location_key, 'none')
         and other.status = 'installed'
         and other.id <> v_row.id
    ) then
      update public.bike_component_lifecycles
         set status = 'installed', removed_at = null, removal_reason = null
       where id = v_row.id
         and tenant_id = v_tenant;
    end if;
  end loop;


  -- 5. Every system step 2 emptied gets its state from what the bike has now.
  foreach v_key in array v_targets
  loop
    v_bike_id := split_part(v_key, '|', 1)::uuid;
    v_system := split_part(v_key, '|', 2);
    v_location := split_part(v_key, '|', 3);

    v_has_observation := false;
    v_status := null;
    for v_observation in
      select o.job_id, o.job_bike_id, o.status_value, o.severity, o.observation_kind,
             o.observation_key, o.summary, o.title, o.observed_at, o.source, o.payload
        from public.bike_observations o
       where o.tenant_id = v_tenant
         and o.bike_id = v_bike_id
         and o.system_key = v_system
         and o.location_key = v_location
       order by o.observed_at desc, o.created_at desc
       limit 12
    loop
      v_status := case
        when btrim(coalesce(v_observation.status_value, '')) in ('ok', 'attention', 'critical', 'unknown')
          then btrim(v_observation.status_value)
        when v_observation.severity = 'critical' then 'critical'
        when v_observation.severity = 'warning' then 'attention'
        when v_observation.severity = 'info' then 'ok'
        when v_observation.observation_kind = 'confirmation' then 'ok'
      end;
      if v_status is not null then
        v_has_observation := true;
        exit;
      end if;
    end loop;

    select i.job_id, i.job_bike_id, i.summary, i.title, i.performed_at, i.source,
           i.payload, i.intervention_type
      into v_intervention
      from public.bike_interventions i
     where i.tenant_id = v_tenant
       and i.bike_id = v_bike_id
       and i.system_key = v_system
       and i.location_key = v_location
     order by i.performed_at desc, i.created_at desc
     limit 1;
    v_has_intervention := found;

    if v_has_observation and v_has_intervention then
      v_has_observation := v_observation.observed_at is not null
        and (v_intervention.performed_at is null
             or v_observation.observed_at > v_intervention.performed_at);
      v_has_intervention := not v_has_observation;
    end if;

    if v_has_observation then
      insert into public.bike_system_states as s (
        tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
        overall_status, status_note, last_reviewed_at, payload, created_by
      ) values (
        v_tenant, v_bike_id, v_observation.job_id, v_observation.job_bike_id,
        v_system, v_location, v_status,
        (select case when char_length(note) <= 180 then note else left(note, 177) || '...' end
           from (select btrim(coalesce(nullif(btrim(v_observation.summary), ''), v_observation.title, '')) as note) n),
        v_observation.observed_at,
        jsonb_build_object(
          'source', v_observation.source,
          'job_number', v_observation.payload -> 'job_number',
          'derived_from', 'observation',
          'observation_key', v_observation.observation_key
        ),
        auth.uid()
      )
      on conflict (tenant_id, bike_id, system_key, location_key) do update
        set job_id = excluded.job_id,
            job_bike_id = excluded.job_bike_id,
            overall_status = excluded.overall_status,
            status_note = excluded.status_note,
            last_reviewed_at = excluded.last_reviewed_at,
            payload = excluded.payload;
    elsif v_has_intervention then
      insert into public.bike_system_states as s (
        tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
        overall_status, status_note, last_reviewed_at, payload, created_by
      ) values (
        v_tenant, v_bike_id, v_intervention.job_id, v_intervention.job_bike_id,
        v_system, v_location, 'ok',
        (select case when char_length(note) <= 180 then note else left(note, 177) || '...' end
           from (select btrim(coalesce(nullif(btrim(v_intervention.summary), ''), v_intervention.title, '')) as note) n),
        v_intervention.performed_at,
        jsonb_build_object(
          'source', v_intervention.source,
          'job_number', v_intervention.payload -> 'job_number',
          'derived_from', 'intervention',
          'intervention_type', v_intervention.intervention_type
        ),
        auth.uid()
      )
      on conflict (tenant_id, bike_id, system_key, location_key) do update
        set job_id = excluded.job_id,
            job_bike_id = excluded.job_bike_id,
            overall_status = excluded.overall_status,
            status_note = excluded.status_note,
            last_reviewed_at = excluded.last_reviewed_at,
            payload = excluded.payload;
    else
      delete from public.bike_system_states s
       where s.tenant_id = v_tenant
         and s.bike_id = v_bike_id
         and s.system_key = v_system
         and s.location_key = v_location;
    end if;
  end loop;


  return coalesce(array_length(v_targets, 1), 0);
end;
$forget$;

do $cleanup$
declare
  v_job record;
  v_jobs integer := 0;
  v_systems integer := 0;
begin
  for v_job in
    select job.id, job.tenant_id
      from public.mechanic_jobs job
     where job.deleted_at is not null
       and (exists (
              select 1 from public.bike_observations o
               where o.tenant_id = job.tenant_id and o.job_id = job.id
                 and o.source = 'job_diagnosis_sync')
         or exists (
              select 1 from public.bike_system_states s
               where s.tenant_id = job.tenant_id and s.job_id = job.id
                 and s.payload ->> 'source' in (
                   'diagnosis_sheet', 'job_diagnosis_sync', 'job_item_sync', 'job_general_item_sync'))
         or exists (
              select 1 from public.bike_interventions i
               where i.tenant_id = job.tenant_id and i.job_id = job.id
                 and i.source in ('job_item_sync', 'job_general_item_sync'))
         or exists (
              select 1 from public.bike_component_lifecycles l
               where l.tenant_id = job.tenant_id and l.job_id = job.id
                 and l.source in ('job_item_sync', 'job_general_item_sync')))
     order by job.deleted_at, job.id
  loop
    v_systems := v_systems
      + pg_temp.forget_archived_job_bike_memory(v_job.tenant_id, v_job.id);
    v_jobs := v_jobs + 1;
  end loop;
  raise notice 'memoria olvidada de % trabajos borrados; % sistemas recalculados',
    v_jobs, v_systems;
end
$cleanup$;

drop function pg_temp.forget_archived_job_bike_memory(uuid, uuid);

commit;
