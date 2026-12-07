-- B1.3 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- aprobar deja de congelar (R-25).
--
-- Hasta aquí, quotation_status = 'approved' mezclaba el sí del cliente con el
-- candado de los precios: congelaba las líneas, las bicis y el contenido del
-- trabajo, y el taller dejaba el presupuesto pendiente hasta facturar. Desde
-- B1.2 el sí es un hecho propio (mechanic_job_approvals) con su foto, así que:
--   - los tres guardias congelan sólo un presupuesto rechazado o vencido, que
--     se reabre con motivo;
--   - facturar como venta deja de rechazar un presupuesto que cambió después
--     de aprobarse: pasa y el evento lo anota (changed_after_approval);
--   - registrar el sí desde el ERP o desde la revisión de Claude deja el
--     presupuesto aprobado, para facturarlo sin otro paso; deshacer la última
--     aprobación vigente lo devuelve a pendiente.
-- Queda el candado de la factura confirmada, que no es de aquí.
--
-- La app de hoy sigue mostrando de sólo lectura un presupuesto aprobado
-- hasta la versión de B1.4; esto sólo suelta lo que la base frenaba.
--
-- Volver atrás: la definición de producción de cada función que este archivo
-- cambia quedó, tal cual, en
-- supabase/manual_checks/recovery/rollback_20261207100000_approval_stops_freezing.sql.

-- 1. Abrir y cerrar la puerta de facturar al registrar o deshacer el sí.
create or replace function public.mechanic_job_approval_open_gate_internal(
  p_job_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
begin
  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if not found
     or v_job.workflow_kind <> 'quotation'
     or v_job.job_type <> 'quotation'
     or coalesce(v_job.quotation_status, 'pending') = 'approved' then
    return;
  end if;

  -- Este sí ya quedó anotado: la cotización no anota otro «En el ERP».
  perform set_config('app.mechanic_job_approval_by_caller', p_job_id::text, true);
  begin
    perform public.transition_mechanic_job_quotation(
      p_job_id, 'approved', p_reason, gen_random_uuid());
  exception
    when others then
      -- Un presupuesto sin líneas no se aprueba: el sí queda anotado igual.
      raise warning 'mechanic_job_approval_gate_not_opened job=% error=%', p_job_id, sqlerrm;
  end;
end;
$$;

revoke all on function public.mechanic_job_approval_open_gate_internal(uuid, text)
  from public, anon, authenticated;

create or replace function public.mechanic_job_approval_close_gate_internal(
  p_job_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
begin
  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if not found
     or v_job.workflow_kind <> 'quotation'
     or v_job.job_type <> 'quotation'
     or v_job.quotation_status is distinct from 'approved' then
    return;
  end if;

  begin
    perform public.transition_mechanic_job_quotation(
      p_job_id, 'pending',
      coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'Aprobación deshecha'),
      gen_random_uuid());
  exception
    when others then
      raise warning 'mechanic_job_approval_gate_not_closed job=% error=%', p_job_id, sqlerrm;
  end;
end;
$$;

revoke all on function public.mechanic_job_approval_close_gate_internal(uuid, text)
  from public, anon, authenticated;

-- 2. Los guardias y la factura de venta, desde su definición viva.

-- Las líneas de un presupuesto.
CREATE OR REPLACE FUNCTION public.guard_final_quotation_item_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_parent record;
  v_old_is_final boolean := false;
  v_new_is_final boolean := false;
begin
  if current_setting('app.mechanic_job_mode_rpc', true) = 'true' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  -- Serialize line changes with approval/reopen/conversion on the parent job.
  -- Without this lock, a concurrent line write could observe the old pending
  -- status and commit after the approval snapshot had already been captured.
  for v_parent in
    select job.id, job.workflow_kind, job.quotation_status
    from public.mechanic_jobs job
    where job.id in (
      case when tg_op = 'INSERT' then new.job_id else old.job_id end,
      case when tg_op = 'DELETE' then old.job_id else new.job_id end
    )
    order by job.id
    for update
  loop
    if tg_op <> 'INSERT' and v_parent.id = old.job_id then
      v_old_is_final := v_parent.workflow_kind = 'quotation'
        and coalesce(v_parent.quotation_status, 'pending') in ('rejected', 'expired');
    end if;
    if tg_op <> 'DELETE' and v_parent.id = new.job_id then
      v_new_is_final := v_parent.workflow_kind = 'quotation'
        and coalesce(v_parent.quotation_status, 'pending') in ('rejected', 'expired');
    end if;
  end loop;

  if not v_old_is_final and not v_new_is_final then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  -- Aprobar ya no congela (B1.3, R-25): la aprobación guarda su foto y la
  -- diferencia queda a la vista. Lo rechazado o vencido se reabre con motivo.
  raise exception 'Los ítems de una cotización rechazada o vencida no se editan; reábrela antes de cambiarlos.'
    using errcode = '23514';
end;
$function$;

-- Las bicis de un presupuesto.
CREATE OR REPLACE FUNCTION public.guard_final_service_budget_bike_graph()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_locked boolean := false;
begin
  -- The canonical conversion intentionally performs an idempotent
  -- ON CONFLICT update of updated_at on the already-received bicycle. Permit
  -- that no-op while rejecting any business-data change to the frozen graph.
  if tg_op = 'UPDATE'
     and (to_jsonb(new) - 'updated_at')
       is not distinct from (to_jsonb(old) - 'updated_at') then
    return new;
  end if;

  if tg_op = 'INSERT' and exists (
    select 1
    from public.mechanic_job_bikes existing
    where existing.job_id = new.job_id
      and existing.bike_id = new.bike_id
  ) then
    return new;
  end if;

  if tg_op = 'DELETE' then
    select exists (
      select 1
      from public.mechanic_jobs job
      where job.id = old.job_id
        and job.tenant_id = old.tenant_id
        and job.workflow_kind = 'quotation'
        and job.intake_kind = 'bike'
        and coalesce(job.quotation_status, 'pending') in ('rejected', 'expired')
    ) into v_locked;
  elsif tg_op = 'INSERT' then
    select exists (
      select 1
      from public.mechanic_jobs job
      where job.id = new.job_id
        and job.tenant_id = new.tenant_id
        and job.workflow_kind = 'quotation'
        and job.intake_kind = 'bike'
        and coalesce(job.quotation_status, 'pending') in ('rejected', 'expired')
    ) into v_locked;
  else
    select exists (
      select 1
      from public.mechanic_jobs job
      where (
          (job.id = old.job_id and job.tenant_id = old.tenant_id)
          or (job.id = new.job_id and job.tenant_id = new.tenant_id)
        )
        and job.workflow_kind = 'quotation'
        and job.intake_kind = 'bike'
        and coalesce(job.quotation_status, 'pending') in ('rejected', 'expired')
    ) into v_locked;
  end if;

  if v_locked then
    -- Aprobar ya no congela (B1.3, R-25).
    raise exception 'Las bicicletas y fichas de un presupuesto rechazado o vencido no se cambian; reábrelo mediante el comando auditado.'
      using errcode = '23514';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$function$;

-- El contenido comercial del trabajo.
CREATE OR REPLACE FUNCTION public.guard_canonical_mechanic_job_mode_transition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_parts_cost numeric(12,2) := 0;
  v_labor_cost numeric(12,2) := 0;
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2) := 0;
  v_approval_event public.mechanic_job_mode_events%rowtype;
  v_current_snapshot jsonb;
  v_subject_tenant_id uuid;
  v_subject_is_active boolean;
  v_now timestamptz := clock_timestamp();
begin
  if current_setting('app.mechanic_job_mode_rpc', true) = 'true' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.workflow_kind = 'quotation'
       and coalesce(new.quotation_status, 'pending') <> 'pending' then
      raise exception 'Una cotización nueva siempre comienza pendiente; registra su decisión después de guardarla.'
        using errcode = '23514';
    end if;
  else
    if old.workflow_kind = 'quotation'
       and new.workflow_kind = 'quotation'
       and old.quotation_status is distinct from new.quotation_status then
      if new.quotation_status is null
         or new.quotation_status not in ('pending', 'approved', 'rejected', 'expired') then
        raise exception 'Estado de cotización inválido: %', new.quotation_status
          using errcode = '23514';
      end if;

      -- The deployed legacy client issues a one-column status update. Do not
      -- let that compatibility path become an approval-plus-edit command.
      if (
        to_jsonb(new) - array[
          'quotation_status', 'approved_by_customer', 'approved_at',
          'updated_at'
        ]::text[]
      ) is distinct from (
        to_jsonb(old) - array[
          'quotation_status', 'approved_by_customer', 'approved_at',
          'updated_at'
        ]::text[]
      ) then
        raise exception 'La versión anterior solo puede cambiar el estado del presupuesto; edita su contenido desde la versión actual.'
          using errcode = '23514';
      end if;

      if new.quotation_status = 'approved'
         and old.quotation_status is distinct from 'approved'
         and old.quotation_valid_until is not null
         and old.quotation_valid_until < v_now then
        raise exception 'La cotización venció; apruébala desde la versión actual para registrar el motivo.'
          using errcode = '23514';
      end if;

      new.approved_by_customer := new.quotation_status = 'approved';
      new.approved_at := case
        when new.quotation_status = 'approved' then v_now
        else null
      end;
    end if;

    if old.workflow_kind is distinct from new.workflow_kind then
      if old.workflow_kind = 'quotation' and new.workflow_kind = 'service' then
        if old.quotation_status <> 'approved' then
          raise exception 'La versión anterior solo puede convertir un presupuesto previamente aprobado; actualiza la aplicación para completar este flujo.'
            using errcode = '23514';
        end if;

        if old.invoice_id is not null
           or new.invoice_id is not null
           or coalesce(old.is_invoiced, false)
           or coalesce(new.is_invoiced, false)
           or coalesce(old.is_paid, false)
           or coalesce(new.is_paid, false) then
          raise exception 'La conversión anterior no puede vincular facturas ni pagos; la factura se crea en la acción atómica posterior.'
            using errcode = '23514';
        end if;

        -- The old client only changed the compatibility mode fields listed
        -- below. Reject every other mutation, especially customer/commercial
        -- injection, instead of silently normalizing it.
        if (
          to_jsonb(new) - array[
            'job_type', 'workflow_kind', 'intake_kind',
            'quotation_status', 'quotation_valid_until',
            'is_warranty_job', 'converted_at',
            'approved_by_customer', 'approved_at',
            'mode_needs_review', 'mode_review_reason', 'updated_at'
          ]::text[]
        ) is distinct from (
          to_jsonb(old) - array[
            'job_type', 'workflow_kind', 'intake_kind',
            'quotation_status', 'quotation_valid_until',
            'is_warranty_job', 'converted_at',
            'approved_by_customer', 'approved_at',
            'mode_needs_review', 'mode_review_reason', 'updated_at'
          ]::text[]
        ) then
          raise exception 'La conversión desde la versión anterior contiene cambios no permitidos; usa la versión actual.'
            using errcode = '23514';
        end if;

        if new.intake_kind = 'unspecified' then
          raise exception 'Selecciona la bicicleta o componente recibido desde la versión actual antes de convertir el presupuesto.'
            using errcode = '23514';
        end if;

        if new.intake_kind = 'bike' then
          if new.bike_id is null
             or new.subject_id is not null
             or not exists (
               select 1
               from public.bikes bike
               where bike.id = new.bike_id
                 and bike.tenant_id = new.tenant_id
                 and bike.customer_id = new.customer_id
                 and bike.is_active
             ) then
            raise exception 'La bicicleta recibida debe estar activa y pertenecer al cliente y negocio del trabajo.'
              using errcode = '23514';
          end if;
        elsif new.intake_kind = 'component' then
          if new.bike_id is not null then
            raise exception 'Un servicio de componente no recibe la bicicleta completa.'
              using errcode = '23514';
          end if;

          if new.subject_id is not null then
            select subject.tenant_id, subject.is_active
            into v_subject_tenant_id, v_subject_is_active
            from public.job_subjects subject
            where subject.id = new.subject_id;

            if not found
               or v_subject_tenant_id is distinct from new.tenant_id
               or not coalesce(v_subject_is_active, false) then
              raise exception 'El componente recibido debe estar activo y pertenecer al negocio del trabajo.'
                using errcode = '23514';
            end if;
          elsif nullif(btrim(coalesce(new.subject_notes, '')), '') is null then
            raise exception 'Selecciona o describe el componente recibido antes de convertir la cotización.'
              using errcode = '23514';
          end if;
        else
          raise exception 'Selecciona la bicicleta o componente recibido desde la versión actual antes de convertir el presupuesto.'
            using errcode = '23514';
        end if;

        select * into v_approval_event
        from public.mechanic_job_mode_events event
        where event.tenant_id = old.tenant_id
          and event.job_id = old.id
          and event.event_type = 'quotation_status_changed'
          and event.to_quotation_status = 'approved'
          and event.metadata ? 'quotation_snapshot'
        order by event.occurred_at desc, event.id desc
        limit 1;

        v_current_snapshot :=
          public.mechanic_job_quotation_content_snapshot(old.id);
        if not found
           or v_current_snapshot is distinct from
                v_approval_event.metadata->'quotation_snapshot' then
          raise exception 'El presupuesto cambió o no tiene una aprobación verificable; reábrelo y apruébalo desde la versión actual.'
            using errcode = '23514';
        end if;

        if old.quotation_valid_until is not null
           and old.quotation_valid_until < v_now
           and not (
             v_approval_event.occurred_at <= old.quotation_valid_until
             or (
               coalesce(
                 (v_approval_event.metadata->>'approved_after_expiry')::boolean,
                 false
               )
               and nullif(btrim(coalesce(v_approval_event.reason, '')), '')
                 is not null
             )
           ) then
          raise exception 'La cotización vencida necesita una aprobación tardía auditada con motivo antes de convertirse.'
            using errcode = '23514';
        end if;

        -- Older clients clear this field during conversion even though it is
        -- part of the approved commercial snapshot. Preserve the evidence and
        -- normalize the resulting service axes without inventing an invoice.
        new.quotation_valid_until := old.quotation_valid_until;
        new.quotation_status := null;
        new.invoice_id := null;
        new.is_invoiced := false;
        new.is_paid := false;
        new.is_warranty_job := false;
        new.approved_by_customer := true;
        new.approved_at := coalesce(old.approved_at, v_now);
        new.converted_at := v_now;
        new.mode_needs_review := false;
        new.mode_review_reason := null;
      else
        raise exception 'El modo comercial del trabajo solo puede cambiar mediante la acción auditada correspondiente.'
          using errcode = '23514';
      end if;
    end if;

    -- Aprobar ya no congela (B1.3, R-25): sólo lo rechazado o vencido.
    if old.workflow_kind = 'quotation'
       and coalesce(old.quotation_status, 'pending') in ('rejected', 'expired')
       and (
         old.customer_id is distinct from new.customer_id
         or old.service_package_id is distinct from new.service_package_id
         or old.client_request is distinct from new.client_request
         or old.diagnosis is distinct from new.diagnosis
         or old.work_performed is distinct from new.work_performed
         or old.notes is distinct from new.notes
         or old.subject_notes is distinct from new.subject_notes
         or old.estimated_cost is distinct from new.estimated_cost
         or old.parts_cost is distinct from new.parts_cost
         or old.labor_cost is distinct from new.labor_cost
         or old.final_cost is distinct from new.final_cost
         or old.discount_amount is distinct from new.discount_amount
         or old.tax_amount is distinct from new.tax_amount
         or old.total_cost is distinct from new.total_cost
         or old.tax_treatment is distinct from new.tax_treatment
         or old.quotation_valid_until is distinct from new.quotation_valid_until
       ) then
      raise exception 'La cotización rechazada o vencida no se edita; reábrela antes de cambiarla.'
        using errcode = '23514';
    end if;
  end if;

  -- A pending quotation is a non-posting proposal. Treat its persisted lines
  -- as the only total source and discard financial mirrors sent by old/new
  -- clients. This keeps tax ownership in the future invoice/payment panel.
  if new.workflow_kind = 'quotation' then
    if new.invoice_id is not null
       or coalesce(new.is_invoiced, false)
       or coalesce(new.is_paid, false) then
      raise exception 'Una cotización no puede tener factura ni pago. Apruébala y conviértela primero.'
        using errcode = '23514';
    end if;

    new.quotation_status := coalesce(new.quotation_status, 'pending');
    new.requires_approval := true;
    new.is_invoiced := false;
    new.is_paid := false;
    new.approved_by_customer := new.quotation_status = 'approved';
    if new.quotation_status = 'approved' then
      new.approved_at := case
        when tg_op = 'UPDATE' then coalesce(old.approved_at, v_now)
        else v_now
      end;
    else
      new.approved_at := null;
    end if;

    select
      round(coalesce(sum(coalesce(
        item.total_price,
        item.quantity * item.unit_price,
        0
      )) filter (
        where coalesce(item.item_type, 'product') <> 'service'
      ), 0), 2),
      round(coalesce(sum(coalesce(
        item.total_price,
        item.quantity * item.unit_price,
        0
      )) filter (
        where coalesce(item.item_type, 'product') = 'service'
      ), 0), 2)
    into v_parts_cost, v_labor_cost
    from public.mechanic_job_items item
    where item.job_id = new.id
      and item.tenant_id = new.tenant_id;

    v_subtotal := round(v_parts_cost + v_labor_cost, 2);
    v_discount := round(coalesce(new.discount_amount, 0), 2);
    if v_discount < 0 then
      raise exception 'El descuento del presupuesto no puede ser negativo.'
        using errcode = '23514';
    end if;

    new.parts_cost := v_parts_cost;
    new.labor_cost := v_labor_cost;
    new.final_cost := round(v_subtotal - least(v_discount, v_subtotal), 2);
    new.tax_amount := 0;
    new.total_cost := new.final_cost;
    new.tax_treatment := 'no_tax';
  end if;

  return new;
end;
$function$;

-- Facturar como venta.
CREATE OR REPLACE FUNCTION public.convert_mechanic_job_to_billable(p_job_id uuid, p_target_job_type text, p_reason text DEFAULT NULL::text, p_create_invoice boolean DEFAULT true, p_bike_id uuid DEFAULT NULL::uuid, p_subject_id uuid DEFAULT NULL::uuid, p_operation_key uuid DEFAULT gen_random_uuid())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET lock_timeout TO '750ms'
AS $function$
declare
  v_target text := lower(btrim(coalesce(p_target_job_type, '')));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_operation_key text := coalesce(p_operation_key, gen_random_uuid())::text;
  v_request jsonb := jsonb_build_object(
    'target_job_type', v_target,
    'reason', v_reason,
    'create_invoice', coalesce(p_create_invoice, true),
    'bike_id', p_bike_id,
    'subject_id', p_subject_id
  );
  v_job public.mechanic_jobs%rowtype;
  v_event public.mechanic_job_mode_events%rowtype;
  v_approval_event public.mechanic_job_mode_events%rowtype;
  v_current_snapshot jsonb;
  v_invoice_id uuid;
begin
  if v_target in ('service', 'item_service') then
    return public.convert_mechanic_job_to_billable_service_internal(
      p_job_id,
      v_target,
      p_reason,
      p_create_invoice,
      p_bike_id,
      p_subject_id,
      p_operation_key
    );
  end if;

  if v_target <> 'sale' then
    raise exception 'El destino debe ser venta, servicio de bicicleta o servicio de componente.'
      using errcode = '23514';
  end if;
  if not coalesce(p_create_invoice, true) then
    raise exception 'Facturar como venta requiere crear su factura vinculada.'
      using errcode = '23514';
  end if;
  if p_bike_id is not null or p_subject_id is not null then
    raise exception 'Una venta de productos no recibe bicicleta ni componente.'
      using errcode = '23514';
  end if;

  select job.* into v_job
  from public.mechanic_jobs job
  where job.id = p_job_id
    and job.deleted_at is null
  for update;

  if not found then
    raise exception 'Cotización no encontrada.';
  end if;
  perform public.assert_workshop_rpc_tenant(v_job.tenant_id);

  select event.* into v_event
  from public.mechanic_job_mode_events event
  where event.tenant_id = v_job.tenant_id
    and event.operation_key = v_operation_key;
  if found then
    if v_event.job_id is distinct from v_job.id
       or v_event.event_type <> 'converted_to_billable'
       or v_event.metadata->'request' is distinct from v_request
       or v_event.to_job_type <> 'service'
       or v_event.to_workflow_kind <> 'sale'
       or v_event.to_intake_kind <> 'none'
       or v_event.invoice_id is null then
      raise exception 'La clave de operación ya pertenece a otra transición de trabajo.'
        using errcode = '23505';
    end if;
    return jsonb_build_object(
      'job_id', v_event.job_id,
      'job_type', v_event.to_job_type,
      'workflow_kind', v_event.to_workflow_kind,
      'intake_kind', v_event.to_intake_kind,
      'quotation_status', v_event.to_quotation_status,
      'invoice_id', v_event.invoice_id,
      'event_id', v_event.id
    );
  end if;

  -- A retry with a fresh key must still resolve to the exact committed sale
  -- rather than create a second invoice.
  if v_job.job_type = 'service'
     and v_job.workflow_kind = 'sale'
     and v_job.intake_kind = 'none'
     and v_job.converted_at is not null
     and v_job.invoice_id is not null then
    select event.* into v_event
    from public.mechanic_job_mode_events event
    where event.tenant_id = v_job.tenant_id
      and event.job_id = v_job.id
      and event.event_type = 'converted_to_billable'
      and event.to_workflow_kind = 'sale'
      and event.to_intake_kind = 'none'
      and event.metadata->'request'->>'target_job_type' = 'sale'
    order by event.occurred_at desc, event.id desc
    limit 1;
    if not found or v_event.invoice_id is distinct from v_job.invoice_id then
      raise exception 'La venta convertida no tiene un comprobante de conversión coherente.'
        using errcode = '23514';
    end if;
    return jsonb_build_object(
      'job_id', v_job.id,
      'job_type', v_job.job_type,
      'workflow_kind', v_job.workflow_kind,
      'intake_kind', v_job.intake_kind,
      'quotation_status', v_job.quotation_status,
      'invoice_id', v_job.invoice_id,
      'event_id', v_event.id
    );
  end if;

  if v_job.workflow_kind <> 'quotation' or v_job.job_type <> 'quotation' then
    raise exception 'Solo una cotización puede facturarse como venta.'
      using errcode = '23514';
  end if;
  if coalesce(v_job.quotation_status, 'pending') <> 'approved' then
    raise exception 'La cotización debe estar aprobada antes de facturarse.'
      using errcode = '23514';
  end if;
  if v_job.invoice_id is not null
     or coalesce(v_job.is_invoiced, false)
     or coalesce(v_job.is_paid, false) then
    raise exception 'La cotización ya tiene evidencia financiera incompatible.'
      using errcode = '23514';
  end if;
  if v_job.intake_kind not in ('none', 'unspecified')
     or v_job.bike_id is not null
     or v_job.subject_id is not null
     or v_job.service_package_id is not null
     or exists (
       select 1
       from public.mechanic_job_bikes job_bike
       where job_bike.tenant_id = v_job.tenant_id
         and job_bike.job_id = v_job.id
     ) then
    raise exception 'Facturar como venta solo aplica cuando no se recibió bicicleta ni componente.'
      using errcode = '23514';
  end if;

  perform item.id
  from public.mechanic_job_items item
  where item.tenant_id = v_job.tenant_id
    and item.job_id = v_job.id
  order by item.id
  for update;

  if not exists (
    select 1
    from public.mechanic_job_items item
    where item.tenant_id = v_job.tenant_id
      and item.job_id = v_job.id
  ) then
    raise exception 'La venta necesita al menos un producto de catálogo.'
      using errcode = '23514';
  end if;
  if exists (
    select 1
    from public.mechanic_job_items item
    where item.tenant_id = v_job.tenant_id
      and item.job_id = v_job.id
      and (
        item.item_type is distinct from 'product'
        or item.product_id is null
      )
  ) then
    raise exception 'Facturar como venta exige que todas las líneas sean productos de catálogo, sin servicios.'
      using errcode = '23514';
  end if;

  select event.* into v_approval_event
  from public.mechanic_job_mode_events event
  where event.tenant_id = v_job.tenant_id
    and event.job_id = v_job.id
    and event.event_type = 'quotation_status_changed'
    and event.to_quotation_status = 'approved'
    and event.metadata ? 'quotation_snapshot'
  order by event.occurred_at desc, event.id desc
  limit 1;

  if not found then
    raise exception 'La aprobación no contiene una ficha inmutable; reabre y vuelve a aprobar la cotización.'
      using errcode = '23514';
  end if;
  v_current_snapshot :=
    public.mechanic_job_quotation_content_snapshot(v_job.id);
  -- Un cambio después de aprobar ya no frena la factura (B1.3, R-25): pasa
  -- y queda anotado en el evento; lo aprobado y su diferencia se leen de
  -- mechanic_job_approvals.
  if v_job.quotation_valid_until is not null
     and v_job.quotation_valid_until < clock_timestamp()
     and not (
       v_approval_event.occurred_at <= v_job.quotation_valid_until
       or (
         coalesce(
           (v_approval_event.metadata->>'approved_after_expiry')::boolean,
           false
         )
         and nullif(btrim(coalesce(v_approval_event.reason, '')), '')
           is not null
       )
     ) then
    raise exception 'La cotización vencida necesita una aprobación tardía auditada con motivo antes de facturarse.'
      using errcode = '23514';
  end if;

  perform set_config('app.mechanic_job_mode_rpc', 'true', true);
  update public.mechanic_jobs job
  set job_type = 'service',
      workflow_kind = 'sale',
      intake_kind = 'none',
      bike_id = null,
      subject_id = null,
      service_package_id = null,
      quotation_status = null,
      is_warranty_job = false,
      warranty_outcome = null,
      converted_at = clock_timestamp(),
      approved_by_customer = true,
      approved_at = coalesce(job.approved_at, clock_timestamp()),
      requires_approval = false,
      mode_needs_review = false,
      mode_review_reason = null,
      updated_at = clock_timestamp()
  where job.id = v_job.id
    and job.tenant_id = v_job.tenant_id;

  v_invoice_id := public.create_billable_invoice_from_mechanic_job(v_job.id);
  if v_invoice_id is null then
    raise exception 'No se pudo crear la factura vinculada de la venta.';
  end if;

  insert into public.mechanic_job_mode_events (
    tenant_id,
    job_id,
    event_type,
    from_job_type,
    to_job_type,
    from_workflow_kind,
    to_workflow_kind,
    from_intake_kind,
    to_intake_kind,
    from_quotation_status,
    to_quotation_status,
    invoice_id,
    reason,
    actor_id,
    operation_key,
    metadata
  ) values (
    v_job.tenant_id,
    v_job.id,
    'converted_to_billable',
    v_job.job_type,
    'service',
    v_job.workflow_kind,
    'sale',
    v_job.intake_kind,
    'none',
    v_job.quotation_status,
    null,
    v_invoice_id,
    coalesce(v_reason, 'Cotización aprobada facturada como venta de productos.'),
    auth.uid(),
    v_operation_key,
    jsonb_build_object(
      'request', v_request,
      'invoice_created', true,
      'financial_owner', 'sales_invoice',
      'physical_intake_created', false,
      'changed_after_approval',
        v_current_snapshot is distinct from v_approval_event.metadata->'quotation_snapshot'
    )
  ) returning * into v_event;

  perform set_config('app.mechanic_job_mode_rpc', '', true);
  return jsonb_build_object(
    'job_id', v_job.id,
    'job_type', 'service',
    'workflow_kind', 'sale',
    'intake_kind', 'none',
    'quotation_status', null,
    'invoice_id', v_invoice_id,
    'event_id', v_event.id
  );
exception
  when others then
    perform set_config('app.mechanic_job_mode_rpc', '', true);
    raise;
end;
$function$;

-- Registrar desde el ERP.
CREATE OR REPLACE FUNCTION public.register_mechanic_job_approval_v1(p_job_id uuid, p_channel text, p_note text DEFAULT NULL::text, p_operation_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid;
  v_channel text := lower(btrim(coalesce(p_channel, '')));
  v_result jsonb;
begin
  if v_channel not in ('in_person', 'phone', 'whatsapp_text', 'workshop') then
    raise exception 'Desde el ERP la aprobación se registra en persona, por teléfono, por WhatsApp escrito o como autorización del taller.'
      using errcode = '22023';
  end if;
  select tenant_id into v_tenant
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if v_tenant is null then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);

  v_result := public.register_mechanic_job_approval_internal(
    p_job_id, v_channel, 'quote', null, '{}'::jsonb, p_note, auth.uid(),
    null, p_operation_key, true
  );
  -- Con el sí registrado, el presupuesto queda aprobado y se puede facturar
  -- (B1.3): aprobar ya no congela nada.
  if not coalesce((v_result->>'duplicate')::boolean, false) then
    perform public.mechanic_job_approval_open_gate_internal(
      p_job_id, 'Aprobación registrada · '
        || public.mechanic_job_approval_channel_label(v_channel));
  end if;
  return v_result;
end;
$function$;

-- Deshacer.
CREATE OR REPLACE FUNCTION public.undo_mechanic_job_approval_internal(p_approval_id uuid, p_reason text DEFAULT NULL::text, p_actor_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_row public.mechanic_job_approvals%rowtype;
begin
  select * into v_row
  from public.mechanic_job_approvals
  where id = p_approval_id
  for update;
  if not found then
    raise exception 'Aprobación no encontrada.' using errcode = 'P0002';
  end if;

  if v_row.undone_at is not null then
    return public.mechanic_job_approval_json_internal(v_row)
      || jsonb_build_object('duplicate', true);
  end if;

  update public.mechanic_job_approvals
  set undone_at = clock_timestamp(),
      undone_by = p_actor_id,
      undo_reason = nullif(btrim(coalesce(p_reason, '')), '')
  where id = v_row.id
  returning * into v_row;

  insert into public.mechanic_job_timeline (
    job_id, tenant_id, event_type, old_value, description, created_by, created_at
  ) values (
    v_row.job_id,
    v_row.tenant_id,
    'approval_undone',
    v_row.channel,
    left('Aprobación deshecha' || coalesce(' · ' || v_row.undo_reason, ''), 500),
    v_row.undone_by,
    v_row.undone_at
  );

  -- Sin otra aprobación vigente, el presupuesto vuelve a esperar el sí (B1.3).
  if not exists (
    select 1
    from public.mechanic_job_approvals other
    where other.tenant_id = v_row.tenant_id
      and other.job_id = v_row.job_id
      and other.undone_at is null
  ) then
    perform public.mechanic_job_approval_close_gate_internal(
      v_row.job_id,
      left('Aprobación deshecha' || coalesce(' · ' || v_row.undo_reason, ''), 300));
  end if;

  return public.mechanic_job_approval_json_internal(v_row)
    || jsonb_build_object('duplicate', false);
end;
$function$;

-- La revisión de Claude. Sólo donde existe (la base local no la tiene).
do $do$
begin
  if to_regclass('public.chat_review_actions') is null then
    return;
  end if;
  execute $ddl$
CREATE OR REPLACE FUNCTION public.chat_review_register_approval_internal(p_action_id uuid, p_actor uuid, p_scope text DEFAULT 'quote'::text, p_key_prefix text DEFAULT 'chat-review:'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_existing public.mechanic_job_approvals%rowtype;
  v_said timestamptz;
  v_amount numeric;
  v_scope text := case when p_scope = 'change' then 'change' else 'quote' end;
  v_result jsonb;
begin
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id;
  if not found or v_action.job_id is null then
    return null;
  end if;
  -- El comando de la cotización no anota otro «En el ERP» por este sí.
  perform set_config('app.mechanic_job_approval_by_caller', v_action.job_id::text, true);

  select * into v_job
    from public.mechanic_jobs job
   where job.id = v_action.job_id
     and job.tenant_id = v_action.tenant_id
     and job.deleted_at is null;
  if not found then
    return null;
  end if;

  -- La hora es la del mensaje del cliente, no la de la revisión.
  select max(message.created_at) into v_said
    from public.messages message
   where message.tenant_id = v_action.tenant_id
     and message.id = any(v_action.evidence_message_ids);

  if v_scope = 'quote' then
    -- El monto es el de la última tarjeta del trabajo antes de ese mensaje.
    select case
             when card.metadata->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
               then (card.metadata->>'amount')::numeric
           end
      into v_amount
      from public.messages card
     where card.tenant_id = v_action.tenant_id
       and card.conversation_id = v_action.conversation_id
       and card.type = 'action_request'
       and coalesce(nullif(card.metadata->>'target_id', ''),
                    nullif(card.metadata->>'jobId', '')) = v_action.job_id::text
       and card.created_at <= coalesce(v_said, v_action.created_at)
     order by card.created_at desc
     limit 1;
  else
    -- Un adicional aceptado es un cambio de lo aprobado: sin una aprobación
    -- vigente no aprueba el presupuesto entero (B1.3).
    if not exists (
      select 1
        from public.mechanic_job_approvals approval
       where approval.tenant_id = v_job.tenant_id
         and approval.job_id = v_job.id
         and approval.undone_at is null
    ) then
      return null;
    end if;
    -- Un cambio que ya cubre una aprobación vigente no se anota dos veces.
    select * into v_existing
      from public.mechanic_job_approvals approval
     where approval.tenant_id = v_job.tenant_id
       and approval.job_id = v_job.id
       and approval.undone_at is null
       and approval.approved_total is not distinct from v_job.total_cost
     order by approval.approved_at desc
     limit 1;
    if found then
      return public.mechanic_job_approval_json_internal(v_existing)
        || jsonb_build_object('duplicate', true);
    end if;
  end if;

  v_result := public.register_mechanic_job_approval_internal(
    v_job.id,
    'whatsapp_text',
    v_scope,
    v_amount,
    jsonb_strip_nulls(jsonb_build_object(
      'chat_review_action_id', v_action.id,
      'conversation_id', v_action.conversation_id,
      'evidence_message_ids', to_jsonb(v_action.evidence_message_ids)
    )),
    left('«' || v_action.quote || '»', 300),
    p_actor,
    coalesce(v_said, clock_timestamp()),
    p_key_prefix || v_action.id::text,
    true
  );
  -- Con el sí registrado, el presupuesto queda aprobado (B1.3), con las
  -- palabras del cliente en su historial.
  if not coalesce((v_result->>'duplicate')::boolean, false) then
    perform public.mechanic_job_approval_open_gate_internal(
      v_job.id,
      left(case when v_scope = 'change'
             then 'Adicional aceptado por escrito en WhatsApp: «'
             else 'Aprobado por escrito en WhatsApp: «'
           end || v_action.quote || '»', 500));
  end if;
  return v_result;
end;
$function$
$ddl$;
end
$do$;
