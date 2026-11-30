-- La compatibilidad no frena ni avisa en el taller (dueño, 2026-11-30).
--
-- «no más chequeo de compatibilidad por ahora», después de que un trabajo
-- de trece líneas no se pudo cerrar por compatibilidad y terminó cancelado.
-- En 45 días el freno del cierre rechazó 31 cierres de 4 trabajos, y
-- «Configurar» detuvo dos guardados porque la ficha de la bici había
-- cambiado.
--
-- Un interruptor, apagado: `workshop_compatibility_checks_enabled()` lee
-- `app.workshop_compatibility_checks` y sólo con 'on' vuelve lo de antes. Las
-- pruebas del motor lo encienden en su transacción; producción no lo fija.
-- Con el interruptor apagado:
--   1. `transition_mechanic_job_status` cierra aunque una pieza no calce: la
--      ficha toma lo que calza limpio y lo demás queda como aviso en la
--      historia de la bici (lo anota `apply_job_installed_bike_facts_internal`,
--      que no cambia) y en la respuesta, en `bike_facts_not_applied`.
--      `installed_bike_facts.problems` va vacío: la app instalada ya no
--      muestra el diálogo del cierre ni los avisos de compatibilidad.
--   2. `sync_job_installed_bike_facts_v1` igual, al guardar un trabajo
--      terminado.
--   3. `job_line_gate_check_internal` no rechaza la línea de un trabajo
--      terminado.
--   4. `save_mechanic_job_lines_v1` guarda las líneas aunque la ficha no
--      tome lo de «Configurar» (cambió o no acepta el dato): esa bici queda
--      fuera de `bike_facts` y el recibo la nombra en `bike_facts_skipped`.
--      Un error pasajero sigue deshaciendo el guardado para que la bandeja
--      lo reintente.
-- Los cuerpos son los de producción del 2026-11-30 con sólo esos bloques
-- cambiados.

create or replace function public.workshop_compatibility_checks_enabled()
returns boolean
language sql
stable
set search_path to 'public'
as $$
  select coalesce(current_setting('app.workshop_compatibility_checks', true), '')
    = 'on'
$$;

comment on function public.workshop_compatibility_checks_enabled() is
  'Interruptor de la compatibilidad del taller: apagado por el dueño el 2026-11-30. Sólo app.workshop_compatibility_checks = on (las pruebas del motor) vuelve a frenar cierres, líneas y «Configurar».';

revoke all on function public.workshop_compatibility_checks_enabled()
  from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.transition_mechanic_job_status(p_job_id uuid, p_status_id uuid, p_operation_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET lock_timeout TO '750ms'
AS $function$
declare
  v_preflight_tenant_id uuid;
  v_preflight_invoice_id uuid;
  v_job public.mechanic_jobs%rowtype;
  v_updated_job public.mechanic_jobs%rowtype;
  v_status public.job_statuses%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_event public.mechanic_job_status_transition_events%rowtype;
  v_operation_key text := btrim(coalesce(p_operation_key, ''));
  v_target_legacy_status text;
  v_request jsonb;
  v_response jsonb;
  v_changed boolean;
  v_now timestamptz;
  v_is_start boolean;
  v_is_complete boolean;
  v_is_delivered boolean;
  v_has_payment_evidence boolean := false;
  v_installed jsonb;
  v_blocking jsonb;
  v_first_problem jsonb;
  v_transient_problem boolean;
  v_not_applied jsonb;
begin
  if p_job_id is null or p_status_id is null then
    raise exception 'El trabajo y el estado son obligatorios.'
      using errcode = '22004';
  end if;
  if v_operation_key = '' then
    raise exception 'El cambio de estado requiere una clave de operación.'
      using errcode = '22023';
  end if;

  v_request := jsonb_build_object(
    'job_id', p_job_id,
    'status_id', p_status_id
  );

  -- Authorize from current job ownership before reading a receipt. A replay
  -- remains available after soft deletion because its committed result is
  -- immutable evidence, but a new command below rejects deleted work.
  select job.tenant_id, job.invoice_id
    into v_preflight_tenant_id, v_preflight_invoice_id
  from public.mechanic_jobs job
  where job.id = p_job_id;
  if not found then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_preflight_tenant_id);

  select event.* into v_event
  from public.mechanic_job_status_transition_events event
  where event.tenant_id = v_preflight_tenant_id
    and event.operation_key = v_operation_key;
  if found then
    if v_event.job_id is distinct from p_job_id
       or v_event.to_status_id is distinct from p_status_id
       or v_event.request_snapshot is distinct from v_request then
      raise exception 'La clave de operación ya pertenece a otro cambio de estado.'
        using errcode = '23505';
    end if;
    return to_jsonb(v_event)
      || v_event.response_snapshot
      || jsonb_build_object('replay', true);
  end if;

  -- Payment posting locks invoice before job. Follow that global order, then
  -- revalidate the preflight relationship so a concurrent link/unlink cannot
  -- redirect this transition to an invoice that was never serialized here.
  if v_preflight_invoice_id is not null then
    select invoice.* into v_invoice
    from public.sales_invoices invoice
    where invoice.id = v_preflight_invoice_id
      and invoice.tenant_id = v_preflight_tenant_id
    for update;
    if not found then
      raise exception 'La factura vinculada al trabajo no existe.'
        using errcode = '55000';
    end if;
  end if;

  select job.* into v_job
  from public.mechanic_jobs job
  where job.id = p_job_id
    and job.tenant_id = v_preflight_tenant_id
    and job.deleted_at is null
  for update;
  if not found then
    raise exception 'Trabajo no encontrado o eliminado.' using errcode = 'P0002';
  end if;
  if v_job.invoice_id is distinct from v_preflight_invoice_id then
    -- PT409 y no 40001: PostgREST 14 reintenta un 40001 sin fin y el
    -- cliente recibe un 504 (20260928052000).
    raise exception 'El vínculo financiero del trabajo cambió durante la transición; vuelve a intentarlo.'
      using errcode = 'PT409';
  end if;

  -- Another request with the same key may have committed while this call was
  -- waiting for the job. Re-read the exact receipt under the serialized lock.
  select event.* into v_event
  from public.mechanic_job_status_transition_events event
  where event.tenant_id = v_job.tenant_id
    and event.operation_key = v_operation_key;
  if found then
    if v_event.job_id is distinct from p_job_id
       or v_event.to_status_id is distinct from p_status_id
       or v_event.request_snapshot is distinct from v_request then
      raise exception 'La clave de operación ya pertenece a otro cambio de estado.'
        using errcode = '23505';
    end if;
    return to_jsonb(v_event)
      || v_event.response_snapshot
      || jsonb_build_object('replay', true);
  end if;

  select status.* into v_status
  from public.job_statuses status
  where status.id = p_status_id
    and status.tenant_id = v_job.tenant_id
    and status.is_active
  for share;
  if not found then
    raise exception 'El estado no existe, está inactivo o pertenece a otro negocio.'
      using errcode = '23514';
  end if;

  v_target_legacy_status := upper(btrim(v_status.code));
  if v_target_legacy_status = '' then
    raise exception 'El estado seleccionado no tiene un código operativo válido.'
      using errcode = '23514';
  end if;

  v_changed := v_job.status_id is distinct from v_status.id
    or v_job.status is distinct from v_target_legacy_status;

  -- An exact same-state command is a durable no-op receipt. It deliberately
  -- does not include status/status_id in an UPDATE, so no lifecycle,
  -- inventory or accounting trigger can run.
  if not v_changed then
    v_updated_job := v_job;
  else
    -- Covered warranty status changes can post or reverse their internal
    -- invoice. Fail closed on any settlement evidence while holding the
    -- invoice lock; no trigger is allowed to run before this guard succeeds.
    if (v_job.workflow_kind = 'warranty' or v_job.job_type = 'warranty')
       and v_job.warranty_outcome = 'covered' then
      if v_job.invoice_id is null or v_invoice.id is null then
        raise exception 'La garantía cubierta no tiene un respaldo financiero verificable; no se cambió su estado.'
          using errcode = '55000';
      end if;

      select
        lower(coalesce(v_invoice.status, '')) in ('paid', 'pagado', 'pagada')
        or coalesce(v_invoice.paid_amount, 0) > 0
        or exists (
          select 1
          from public.sales_payments payment
          where payment.tenant_id = v_job.tenant_id
            and payment.invoice_id = v_job.invoice_id
            and payment.deleted_at is null
            and coalesce(payment.amount, 0) > 0
        )
      into v_has_payment_evidence;

      if v_has_payment_evidence then
        raise exception 'La garantía cubierta tiene evidencia de pago. Corrige primero la factura desde el flujo financiero auditado.'
          using errcode = '55000';
      end if;
    end if;

    v_now := clock_timestamp();
    v_is_start := coalesce(v_status.triggers_start, false)
      or v_target_legacy_status = 'EN_CURSO';
    v_is_complete := coalesce(v_status.triggers_completion, false)
      or coalesce(v_status.triggers_delivery, false)
      or v_target_legacy_status in ('FINALIZADO', 'ENTREGADO');
    v_is_delivered := coalesce(v_status.triggers_delivery, false)
      or v_target_legacy_status = 'ENTREGADO';

    perform set_config('app.mechanic_job_status_rpc', 'true', true);
    update public.mechanic_jobs job
    set status_id = v_status.id,
        status = v_target_legacy_status,
        started_at = case
          when v_is_start then coalesce(job.started_at, v_now)
          else job.started_at
        end,
        completed_at = case
          when v_is_complete then coalesce(job.completed_at, v_now)
          else job.completed_at
        end,
        delivered_at = case
          when v_is_delivered then coalesce(job.delivered_at, v_now)
          else null
        end,
        updated_at = v_now
    where job.id = v_job.id
      and job.tenant_id = v_job.tenant_id
    returning job.* into v_updated_job;
    perform set_config('app.mechanic_job_status_rpc', '', true);
  end if;

  -- La línea y la ficha quedan en la misma transacción. Si una pieza marcada
  -- no calza o no tiene destino inequívoco, se deshacen el estado, las
  -- aplicaciones parciales, los eventos y el recibo; el trabajador corrige la
  -- línea y vuelve a cerrar. Un aviso histórico o un calce todavía pendiente
  -- se devuelve como aviso, sin presentarlo como un hecho confirmado.
  if v_updated_job.status in ('FINALIZADO', 'ENTREGADO') then
    v_installed := public.apply_job_installed_bike_facts_internal(
      v_updated_job.tenant_id,
      v_updated_job.id
    );

    -- La compatibilidad no frena el cierre ni vuelve al taller como error o
    -- aviso (dueño, 2026-11-30: «no más chequeo de compatibilidad por
    -- ahora»). La ficha toma lo que calza limpio; lo demás no se escribe y
    -- queda en la historia de la bici, donde ya lo anota
    -- `apply_job_installed_bike_facts_internal`, y en la respuesta aparte
    -- (`bike_facts_not_applied`). Tampoco espera a una ficha ocupada: lo que
    -- no entró se reintenta al guardar el trabajo. Sin problemas que mirar,
    -- el freno de abajo (20260929060000) no corre; vuelve con
    -- `workshop_compatibility_checks_enabled()`.
    if not public.workshop_compatibility_checks_enabled() then
      v_not_applied := coalesce(v_installed->'problems', '[]'::jsonb);
      v_installed := jsonb_build_object(
        'applied', coalesce(v_installed->'applied', '[]'::jsonb),
        'problems', '[]'::jsonb
      );
    end if;

    select coalesce(jsonb_agg(problem order by ord), '[]'::jsonb)
      into v_blocking
      from jsonb_array_elements(coalesce(v_installed->'problems', '[]'::jsonb))
           with ordinality as problems(problem, ord)
     where problem->>'reason' in (
       'rejected', 'out_of_range', 'no_wheel', 'invalid_value',
       'line_without_bike', 'incompatible', 'stale_change', 'mixed_change',
       'conflicting_build'
     );
    if jsonb_array_length(v_blocking) > 0 then
      -- Un error de transporte, recursos o bloqueo no pide corregir una
      -- pieza. Conserva la llave del outbox para reintentar el mismo comando.
      -- Nunca se reexpone 40001: PostgREST 14 lo reintenta hasta agotar 504.
      select problem,
             problem->>'reason' = 'rejected'
               and (left(coalesce(problem->>'code', ''), 2) in ('08', '53', '57')
                    or problem->>'code' in ('40P01', '55P03', '40001'))
        into v_first_problem, v_transient_problem
        from jsonb_array_elements(v_blocking) with ordinality as problems(problem, ord)
       order by case
                  when problem->>'reason' <> 'rejected' then 0
                  when left(coalesce(problem->>'code', ''), 2) in ('08', '53', '57')
                    or problem->>'code' in ('40P01', '55P03', '40001') then 2
                  else 1
                end,
                ord
       limit 1;
      if v_transient_problem then
        raise exception 'La ficha de la bici no respondió al cierre; el cambio sigue pendiente y se reintentará.'
          using errcode = '55P03', hint = 'job_completion_retry';
      end if;
      raise exception 'No se cerró el trabajo: «%» necesita corrección en la ficha o en su línea.',
          coalesce(nullif(btrim(v_first_problem->>'item_name'), ''), 'Una línea')
        using errcode = '23514',
              hint = 'job_completion_blocked',
              detail = jsonb_build_object('problems', v_blocking)::text;
    end if;
  end if;

  v_response := jsonb_build_object(
    'job_id', v_updated_job.id,
    'status_id', v_updated_job.status_id,
    'status', v_updated_job.status,
    'changed', v_changed,
    'status_updated_at', v_updated_job.status_updated_at,
    'job', to_jsonb(v_updated_job),
    'installed_bike_facts', v_installed
  ) || case
    when v_not_applied is null then '{}'::jsonb
    else jsonb_build_object('bike_facts_not_applied', v_not_applied)
  end;

  insert into public.mechanic_job_status_transition_events (
    tenant_id,
    job_id,
    from_status_id,
    to_status_id,
    from_legacy_status,
    to_legacy_status,
    changed,
    actor_id,
    operation_key,
    request_snapshot,
    response_snapshot,
    occurred_at
  ) values (
    v_job.tenant_id,
    v_job.id,
    v_job.status_id,
    v_status.id,
    v_job.status,
    v_target_legacy_status,
    v_changed,
    auth.uid(),
    v_operation_key,
    v_request,
    v_response,
    clock_timestamp()
  ) returning * into v_event;

  perform set_config('app.mechanic_job_status_rpc', '', true);
  return to_jsonb(v_event)
    || v_response
    || jsonb_build_object('replay', false);
exception
  when others then
    perform set_config('app.mechanic_job_status_rpc', '', true);
    raise;
end;
$function$;

CREATE OR REPLACE FUNCTION public.sync_job_installed_bike_facts_v1(p_job_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET lock_timeout TO '750ms'
AS $function$
declare
  v_tenant_id uuid;
  v_job public.mechanic_jobs%rowtype;
  v_installed jsonb;
begin
  if p_job_id is null then
    raise exception 'El trabajo es obligatorio.' using errcode = '22004';
  end if;

  select job.tenant_id
    into v_tenant_id
    from public.mechanic_jobs job
   where job.id = p_job_id;
  if not found then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant_id);

  -- El trabajo antes que la bici, como en la transición y en el parche, y
  -- `for update`: dos sincronizaciones a la vez calculan la misma llave, y la
  -- segunda, con la ficha ya cambiada, chocaría con el recibo de la primera.
  select job.*
    into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = v_tenant_id
     and job.deleted_at is null
   for update;
  if not found then
    raise exception 'Trabajo no encontrado o eliminado.' using errcode = 'P0002';
  end if;

  if v_job.status not in ('FINALIZADO', 'ENTREGADO') then
    return jsonb_build_object(
      'job_id', v_job.id,
      'finished', false,
      'applied', '[]'::jsonb,
      'problems', '[]'::jsonb
    );
  end if;

  v_installed := public.apply_job_installed_bike_facts_internal(
    v_tenant_id, v_job.id);
  -- Lo que la ficha no tomó no vuelve al taller como aviso mientras la
  -- compatibilidad esté apagada (dueño, 2026-11-30): queda en la historia de
  -- la bici y aquí aparte, en `bike_facts_not_applied`.
  if not public.workshop_compatibility_checks_enabled() then
    return jsonb_build_object(
      'job_id', v_job.id,
      'finished', true,
      'applied', coalesce(v_installed->'applied', '[]'::jsonb),
      'problems', '[]'::jsonb,
      'bike_facts_not_applied', coalesce(v_installed->'problems', '[]'::jsonb)
    );
  end if;
  return jsonb_build_object('job_id', v_job.id, 'finished', true)
    || v_installed;
end;
$function$;

CREATE OR REPLACE FUNCTION public.job_line_gate_check_internal(p_line mechanic_job_items, p_evidence_only boolean, p_result jsonb)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare
  v_problem jsonb;
  v_line_name text;
  v_fact text;
  v_kind text;
  v_wheel text;
  v_bike_id uuid;
  v_sibling jsonb;
begin
  -- Apagada con la compatibilidad (dueño, 2026-11-30: «no más chequeo de
  -- compatibilidad por ahora»): una línea de un trabajo terminado se guarda
  -- aunque la ficha no tome lo que instala, y lo que no entra queda como
  -- aviso en la historia de la bici. Vuelve con
  -- `workshop_compatibility_checks_enabled()`.
  if not public.workshop_compatibility_checks_enabled() then
    return;
  end if;
  if not p_evidence_only then
    -- Lo que esta línea instala tiene que quedar en la ficha con ella. Una
    -- llanta que no calza lo informa en sus dos datos: se nombra el dato que
    -- no calza (el BSD con el neumático o el aro; las perforaciones con la
    -- maza o la rueda); si no, el primero, como siempre.
    select problem
      into v_problem
      from jsonb_array_elements(coalesce(p_result->'problems', '[]'::jsonb))
           with ordinality as problems(problem, ord)
     where problem->>'item_id' = p_line.id::text
       and problem->>'reason' in (
         'rejected', 'out_of_range', 'no_wheel', 'invalid_value',
         'line_without_bike', 'incompatible', 'stale_change', 'mixed_change',
         'conflicting_build'
       )
     order by case
                when problem->>'key' like '%WheelBsdMm'
                     and (problem->>'requires_key' like '%BsdMm'
                          or problem->>'requires_key' = 'bikes.wheel_size') then 0
                when problem->>'key' like '%SpokeHoles'
                     and problem->>'requires_key' like '%SpokeHoles' then 0
                else 1
              end,
              ord
     limit 1;
  end if;
  if v_problem is null then
    -- Una maza, una llanta, un neumático o un Enrayado que cambia en un
    -- trabajo terminado tampoco puede dejar mal otra línea del mismo trabajo
    -- y de la misma rueda que se mide con ella (20260928130000,
    -- 20260928140000): el cassette con el driver de la maza, el rotor con su
    -- anclaje, la maza y la llanta con los rayos de la rueda, el neumático y
    -- la llanta con su BSD. Esa otra línea ya tiene su recibo y no se vuelve
    -- a mirar sola.
    v_kind := case
      when p_line.service_configuration_data ? 'hole_count' then 'job_build'
      when p_line.product_id is not null then
        case public.product_bike_fact_spec_internal(
               p_line.tenant_id, p_line.product_id, '_family')->>'template_key'
          when 'hub' then 'job_hub'
          when 'rim' then 'job_rim'
          when 'tire' then 'job_tire'
        end
    end;
    if v_kind is null then
      return;
    end if;
    v_wheel := case
      when v_kind = 'job_build' then coalesce(
        nullif(p_line.location_key, 'none'),
        p_line.service_configuration_data->>'which_wheel')
      when p_line.location_key in ('front', 'rear') then p_line.location_key
      when v_kind = 'job_hub' then
        case public.product_bike_fact_spec_internal(
               p_line.tenant_id, p_line.product_id, 'hub_package_position')->>'value'
          when 'Delantera' then 'front'
          when 'Trasera' then 'rear'
          when 'Juego (delantera y trasera)' then 'both'
        end
    end;
    v_bike_id := public.job_line_bike_internal(p_line.tenant_id, p_line.id);
    if v_wheel is null or v_bike_id is null then
      return;
    end if;
    select jsonb_build_object(
             'item_name', s.product_name,
             'requires_key', conflict.c->>'requires_key',
             'requires_value', conflict.c->>'requires_value')
      into v_sibling
      from public.mechanic_job_items s
      cross join lateral jsonb_array_elements(
        public.job_line_part_change_marks_internal(
          s.service_configuration_data->'part_change')) m
      cross join lateral (
        select public.job_line_part_change_internal(
                 s.tenant_id, s.id, m->>'key') as part
      ) marked
      left join public.bike_profiles bp
        on bp.bike_id = v_bike_id
       and bp.tenant_id = s.tenant_id
      left join public.bikes b
        on b.id = v_bike_id
       and b.tenant_id = s.tenant_id
      cross join lateral (
        select public.bike_fact_part_conflict_internal(
                 s.tenant_id, s.id, v_bike_id, m->>'key', marked.part->'value',
                 coalesce(bp.technical_profile->'values', '{}'::jsonb),
                 coalesce(bp.technical_profile->'sources', '{}'::jsonb),
                 b.wheel_size) as c
      ) conflict
     where s.job_id = p_line.job_id
       and s.tenant_id = p_line.tenant_id
       and s.id <> p_line.id
       and marked.part is not null
       and v_wheel in (marked.part->>'position', 'both')
       and public.job_line_bike_internal(s.tenant_id, s.id) = v_bike_id
       and conflict.c->>'reason' = 'incompatible'
       and conflict.c->>'source' = v_kind
     order by s.created_at, s.id, m->>'key'
     limit 1;
    if v_sibling is null then
      return;
    end if;
    raise exception '%', format(
        '«%s» no se guardó: «%s», del mismo trabajo, no calza con %s (%s). '
        'En un trabajo terminado las líneas y la ficha se guardan juntas: '
        'corrige una de las dos líneas.',
        coalesce(nullif(btrim(p_line.product_name), ''), 'La línea'),
        coalesce(nullif(btrim(v_sibling->>'item_name'), ''), 'otra línea'),
        case v_kind
          when 'job_hub' then 'esta maza'
          when 'job_rim' then 'esta llanta'
          when 'job_tire' then 'este neumático'
          else 'la rueda que arma esta línea'
        end,
        public.bike_fact_requirement_text(
          v_sibling->>'requires_key', v_sibling->>'requires_value'))
      using errcode = '23514',
            detail = (v_sibling || jsonb_build_object(
              'reason', 'sibling_incompatible', 'source', v_kind))::text;
  end if;

  v_line_name := coalesce(nullif(btrim(p_line.product_name), ''), 'La línea');
  v_fact := case
    when v_problem ? 'key' and v_problem->>'key' is not null
      then public.installed_bike_fact_label(v_problem->>'key', v_problem->'value')
    else coalesce(v_problem->>'value', '?') || ' perforaciones'
  end;
  raise exception '%', case v_problem->>'reason'
      when 'rejected' then format(
        '«%s» no se guardó: la ficha de la bici no tomó %s (%s). En un '
        'trabajo terminado la línea y la ficha se guardan juntas; vuelve a '
        'intentarlo.', v_line_name, v_fact, v_problem->>'message')
      when 'out_of_range' then case
        when v_problem->>'key' in ('frontSpokeHoles', 'rearSpokeHoles')
          then format(
            '«%s» no se guardó: %s está fuera de 12 a 48 perforaciones.',
            v_line_name, v_fact)
        else format(
          '«%s» no se guardó: %s está fuera de lo que acepta la ficha. '
          'Revisa la ficha técnica del repuesto.', v_line_name, v_fact)
      end
      when 'no_wheel' then format(
        '«%s» no se guardó: tiene perforaciones pero no dice qué rueda armó.',
        v_line_name)
      when 'invalid_value' then format(
        '«%s» no se guardó: %s no es un número de perforaciones.',
        v_line_name, coalesce(v_problem->>'value', '?'))
      when 'incompatible' then format(
        '«%s» no se guardó: %s no calza con %s (%s). En un trabajo terminado '
        'la línea y la ficha se guardan juntas: corrige la ficha o la línea.',
        v_line_name, v_fact,
        -- Con qué no calza: la ficha, o lo que instala el mismo trabajo.
        case v_problem->>'requires_source'
          when 'job_hub' then 'la maza que instala el trabajo'
          when 'job_build' then 'la rueda que arma el trabajo'
          when 'job_rim' then 'la llanta que instala el trabajo'
          when 'job_tire' then 'el neumático que instala el trabajo'
          else 'la ficha de la bici'
        end,
        public.bike_fact_requirement_text(
          v_problem->>'requires_key', v_problem->>'requires_value'))
      when 'conflicting_build' then format(
        '«%s» no se guardó: otro Enrayado del mismo trabajo arma la rueda %s '
        'a %s rayos. Una rueda se arma una vez: deja una sola línea con la '
        'cantidad real.',
        v_line_name,
        case v_problem->>'key' when 'frontSpokeHoles' then 'delantera' else 'trasera' end,
        v_problem->>'requires_value')
      when 'mixed_change' then format(
        '«%s» no se guardó: dice perforaciones y un cambio de repuesto a la '
        'vez, y una línea instala una sola cosa.', v_line_name)
      when 'stale_change' then format(
        '«%s» no se guardó: el cambio de ficha que dice (%s) ya no calza con '
        'su repuesto o con la rueda elegida. Vuelve a elegir la rueda y '
        'guarda.', v_line_name, v_fact)
      else format(
        '«%s» no se guardó: no dice de qué bici del trabajo es. Asígnala a '
        'su bici («Asignar a…» en el menú de la línea) y guarda.', v_line_name)
    end
    using errcode = '23514',
          detail = v_problem::text;
end;
$function$;

CREATE OR REPLACE FUNCTION public.save_mechanic_job_lines_v1(p_operation_key text, p_job_id uuid, p_seen_lines jsonb, p_lines jsonb, p_bike_facts jsonb, p_header jsonb DEFAULT NULL::jsonb, p_job_bikes jsonb DEFAULT NULL::jsonb, p_invoice boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor_id uuid := auth.uid();
  v_active_profile_count integer;
  v_tenant_id uuid;
  v_operation_key text := nullif(btrim(p_operation_key), '');
  v_operation_id uuid := gen_random_uuid();
  v_payload_hash text;
  v_receipt public.mechanic_job_line_saves%rowtype;
  v_invoice_id uuid;
  v_job public.mechanic_jobs%rowtype;
  v_entry jsonb;
  v_line jsonb;
  v_row public.mechanic_job_items%rowtype;
  v_current record;
  v_seen jsonb := '{}'::jsonb;
  v_seen_id text;
  v_conflicts jsonb := '[]'::jsonb;
  v_client_keys text[] := array[]::text[];
  v_line_keys jsonb := '{}'::jsonb;
  v_current_ids uuid[] := array[]::uuid[];
  v_kept_ids uuid[] := array[]::uuid[];
  v_line_id uuid;
  v_inserted integer := 0;
  v_tasks_created integer := 0;
  v_updated integer := 0;
  v_deleted integer := 0;
  v_count integer;
  v_bike_ids uuid[] := array[]::uuid[];
  v_bike_id uuid;
  v_fact_result jsonb;
  v_fact_results jsonb := '[]'::jsonb;
  v_state text;
  v_message text;
  v_detail text;
  v_facts_skipped jsonb := '[]'::jsonb;
  v_fact_skipped boolean;
  v_lines_result jsonb;
  v_result jsonb;
  -- Lo que el formulario edita de la cabecera.
  v_header_columns constant text[] := array[
    'customer_id', 'bike_id', 'job_type', 'workflow_kind', 'intake_kind',
    'mode_needs_review', 'mode_review_reason', 'subject_id', 'subject_notes',
    'warranty_outcome', 'quotation_status', 'quotation_valid_until',
    'priority', 'arrival_date', 'deadline', 'client_request', 'diagnosis',
    'work_performed', 'notes', 'estimated_duration_hours',
    'actual_labor_hours', 'is_warranty_job', 'requires_approval',
    'image_urls', 'discount_amount'
  ];
  -- Los que quedan fijos con la factura pagada: los mismos que el formulario
  -- deja fuera (`mechanicJobPaymentProtectedUpdatePayload`).
  v_paid_protected_columns constant text[] := array[
    'customer_id', 'bike_id', 'job_type', 'workflow_kind', 'intake_kind',
    'mode_needs_review', 'mode_review_reason', 'subject_id', 'subject_notes',
    'warranty_outcome', 'quotation_status', 'quotation_valid_until',
    'is_warranty_job', 'requires_approval', 'discount_amount'
  ];
  v_paid_fields jsonb;
  -- Lo que el formulario escribe de cada bici del trabajo. El estado, las
  -- fotos, la aprobación con fecha y los costos tienen su propio dueño.
  v_job_bike_columns constant text[] := array[
    'bike_id', 'order_index', 'diagnosis', 'work_requested', 'work_performed',
    'technician_notes', 'diagnosis_sheet_key', 'diagnosis_sheet_data',
    'diagnosis_sheet_updated_at', 'is_warranty_work', 'requires_approval',
    'approved_by_customer'
  ];
  -- Lo que se manda de una bici además de sus columnas.
  v_job_bike_meta constant text[] := array[
    'client_key', 'id', 'bike_id', 'remove', 'expected'
  ];
  -- Lo que no cambia en una bici de un trabajo con la factura pagada.
  v_job_bike_paid_columns constant text[] := array[
    'order_index', 'is_warranty_work', 'requires_approval',
    'approved_by_customer'
  ];
  v_job_bike jsonb;
  v_job_bike_keys jsonb := '{}'::jsonb;
  v_job_bike_client_keys text[] := array[]::text[];
  v_job_bike_line_keys text[] := array[]::text[];
  v_job_bike_sent_ids uuid[] := array[]::uuid[];
  v_removed_job_bike_ids uuid[] := array[]::uuid[];
  v_current_job_bike_ids uuid[] := array[]::uuid[];
  v_job_bike_conflicts jsonb := '[]'::jsonb;
  v_job_bike_paid jsonb := '[]'::jsonb;
  v_job_bike_old public.mechanic_job_bikes%rowtype;
  v_job_bike_expected public.mechanic_job_bikes%rowtype;
  v_job_bike_new public.mechanic_job_bikes%rowtype;
  v_invoice_lock text;
  v_invoice_paid boolean := false;
  v_invoice_posted boolean := false;
  v_invoice_number text;
  v_posted_changes jsonb := '[]'::jsonb;
  v_invoice_result jsonb;
  v_job_bike_set text;
  v_job_bike_id uuid;
  v_job_bikes_result jsonb;
  v_job_bikes_inserted integer := 0;
  v_job_bikes_updated integer := 0;
  v_job_bikes_deleted integer := 0;
  v_header jsonb := coalesce(p_header, '{}'::jsonb);
  v_header_expected public.mechanic_jobs%rowtype;
  v_header_new public.mechanic_jobs%rowtype;
  v_header_conflicts jsonb := '[]'::jsonb;
  v_header_set text;
  v_header_result jsonb;
  v_column text;
begin
  select count(*)::integer
    into v_active_profile_count
    from public.user_profiles
   where user_id = v_actor_id
     and is_active is true;

  if v_actor_id is null or v_active_profile_count <> 1 then
    raise exception 'Exactly one active employee tenant is required'
      using errcode = 'insufficient_privilege';
  end if;

  select tenant_id
    into v_tenant_id
    from public.user_profiles
   where user_id = v_actor_id
     and is_active is true;

  if not public.is_active_tenant_member(v_tenant_id) then
    raise exception 'Exactly one active employee tenant is required'
      using errcode = 'insufficient_privilege';
  end if;

  -- La llave de la ficha se deriva de ésta y no puede pasar de 128.
  if v_operation_key is null or length(v_operation_key) > 80 then
    raise exception 'A valid job line save operation key is required'
      using errcode = '22023';
  end if;

  if p_job_id is null then
    raise exception 'Job id is required' using errcode = '22023';
  end if;

  if (p_lines is null) <> (p_seen_lines is null) then
    raise exception 'Lines travel with the lines the form loaded'
      using errcode = '22023';
  end if;

  if p_bike_facts is null
     or jsonb_typeof(p_bike_facts) <> 'array'
     or jsonb_array_length(p_bike_facts) > 16 then
    raise exception 'Bike facts must be an array of at most 16 bicycles'
      using errcode = '22023';
  end if;

  if jsonb_typeof(v_header) <> 'object' then
    raise exception 'The job header must be an object of changed fields'
      using errcode = '22023';
  end if;
  for v_column, v_entry in select key, value from jsonb_each(v_header)
  loop
    if not (v_column = any (v_header_columns))
       or jsonb_typeof(v_entry) <> 'object'
       or not (v_entry ? 'value' and v_entry ? 'expected')
       or exists (
         select 1 from jsonb_object_keys(v_entry) as entry_key
          where entry_key not in ('value', 'expected')
       ) then
      raise exception 'Header field % is not one the form edits, or lacks value and expected', v_column
        using errcode = '22023';
    end if;
  end loop;

  if p_lines is null
     and jsonb_array_length(p_bike_facts) = 0
     and v_header = '{}'::jsonb
     and coalesce(p_job_bikes, '[]'::jsonb) = '[]'::jsonb then
    raise exception 'Nothing to save' using errcode = '22023';
  end if;

  -- Las bicis del trabajo, sólo las que cambian: una nueva con todo lo suyo;
  -- de una que estaba, cada campo cambiado con el valor que se vio al cargar
  -- (`expected`), como la cabecera; y la que sale, con `remove`. Una bici que
  -- no viene no se toca: otra persona pudo agregarla mientras tanto (segunda
  -- revisión de Codex, 2026-09-28). La línea de una bici nueva la nombra por
  -- la llave de la bici (`job_bike_key`).
  if p_job_bikes is not null then
    if jsonb_typeof(p_job_bikes) <> 'array'
       or jsonb_array_length(p_job_bikes) > 16 then
      raise exception 'Job bikes must be an array of at most 16 bicycles'
        using errcode = '22023';
    end if;
    for v_job_bike in select value from jsonb_array_elements(p_job_bikes)
    loop
      if jsonb_typeof(v_job_bike) <> 'object'
         or not (v_job_bike ? 'client_key' and v_job_bike ? 'bike_id')
         or exists (
           select 1 from jsonb_object_keys(v_job_bike) as bike_key
            where bike_key <> all (v_job_bike_meta || v_job_bike_columns)
         ) then
        raise exception 'Each job bike needs client_key and bike_id, and only job bike fields'
          using errcode = '22023';
      end if;
      if nullif(btrim(v_job_bike->>'client_key'), '') is null
         or length(v_job_bike->>'client_key') > 80
         or (v_job_bike->>'client_key') = any (v_job_bike_client_keys) then
        raise exception 'Each job bike needs its own client_key'
          using errcode = '22023';
      end if;
      v_job_bike_client_keys :=
        v_job_bike_client_keys || (v_job_bike->>'client_key');
      perform (v_job_bike->>'bike_id')::uuid;
      v_job_bike_id := nullif(v_job_bike->>'id', '')::uuid;
      if v_job_bike_id is not null then
        if v_job_bike_id = any (v_job_bike_sent_ids || v_removed_job_bike_ids) then
          raise exception 'Job bike % appears twice', v_job_bike_id
            using errcode = '22023';
        end if;
      end if;
      if v_job_bike ? 'remove' then
        -- Sale con lo que se vio de ella: si otro la cambió, no se borra.
        if v_job_bike->'remove' <> 'true'::jsonb
           or v_job_bike_id is null
           or jsonb_typeof(v_job_bike->'expected') is distinct from 'object'
           or exists (
             select 1 from jsonb_object_keys(v_job_bike) as bike_key
              where bike_key not in ('client_key', 'id', 'bike_id', 'remove', 'expected')
           )
           or exists (
             select 1 from jsonb_object_keys(v_job_bike->'expected') as seen_key
              where seen_key <> all (v_job_bike_columns)
           ) then
          raise exception 'A job bike that leaves carries its id, remove = true and what was seen of it'
            using errcode = '22023';
        end if;
        if p_lines is null then
          raise exception 'A job whose lines stay as they are keeps its bicycles'
            using errcode = '22023';
        end if;
        v_removed_job_bike_ids := v_removed_job_bike_ids || v_job_bike_id;
      elsif v_job_bike_id is not null then
        -- Cada campo que manda, con lo que vio; nada visto sin su campo.
        if jsonb_typeof(v_job_bike->'expected') is distinct from 'object'
           or exists (
             select 1 from jsonb_object_keys(v_job_bike) as bike_key
              where bike_key <> all (v_job_bike_meta)
                and not ((v_job_bike->'expected') ? bike_key)
           )
           or exists (
             select 1 from jsonb_object_keys(v_job_bike->'expected') as seen_key
              where not (v_job_bike ? seen_key)
                 or seen_key = any (v_job_bike_meta)
           ) then
          raise exception 'A job bike already in the job sends each changed field with the value it saw'
            using errcode = '22023';
        end if;
        v_job_bike_sent_ids := v_job_bike_sent_ids || v_job_bike_id;
        v_job_bike_line_keys :=
          v_job_bike_line_keys || (v_job_bike->>'client_key');
      else
        if p_lines is null then
          raise exception 'A job whose lines stay as they are keeps its bicycles'
            using errcode = '22023';
        end if;
        if v_job_bike ? 'expected' then
          raise exception 'A new job bike has nothing it saw'
            using errcode = '22023';
        end if;
        v_job_bike_line_keys :=
          v_job_bike_line_keys || (v_job_bike->>'client_key');
      end if;
    end loop;
  end if;

  -- Forma de todo, antes de tocar nada.
  if p_seen_lines is not null then
    if jsonb_typeof(p_seen_lines) <> 'array'
       or jsonb_array_length(p_seen_lines) > 500 then
      raise exception 'Seen lines must be an array of at most 500 lines'
        using errcode = '22023';
    end if;
    for v_entry in select value from jsonb_array_elements(p_seen_lines)
    loop
      if jsonb_typeof(v_entry) <> 'object'
         or not (v_entry ? 'id' and v_entry ? 'updated_at')
         or exists (
           select 1 from jsonb_object_keys(v_entry) as entry_key
            where entry_key not in ('id', 'updated_at')
         ) then
        raise exception 'Each seen line needs id and updated_at, and nothing else'
          using errcode = '22023';
      end if;
      v_seen_id := ((v_entry->>'id')::uuid)::text;
      perform (v_entry->>'updated_at')::timestamptz;
      if v_seen ? v_seen_id then
        raise exception 'Seen line % appears twice', v_seen_id
          using errcode = '22023';
      end if;
      v_seen := v_seen || jsonb_build_object(v_seen_id, v_entry->>'updated_at');
    end loop;
  end if;

  if p_lines is not null then
    if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) > 500 then
      raise exception 'Lines must be an array of at most 500 lines'
        using errcode = '22023';
    end if;
    for v_line in select value from jsonb_array_elements(p_lines)
    loop
      -- Lo que el formulario escribe de una línea. El total lo calcula la base
      -- y la fecha de creación, el id de las nuevas y el taller los pone ella.
      if jsonb_typeof(v_line) <> 'object'
         or not (v_line ? 'client_key' and v_line ? 'product_name')
         or exists (
           select 1 from jsonb_object_keys(v_line) as line_key
            where line_key <> all (array[
              'client_key', 'id', 'job_bike_id', 'product_id',
              'service_product_id', 'product_name', 'product_sku', 'quantity',
              'unit_price', 'notes', 'service_configuration_data', 'item_type',
              'system_key', 'component_slot_key', 'location_key',
              'intervention_type', 'creates_lifecycle', 'job_bike_key'
            ]::text[])
         ) then
        raise exception 'Each line needs client_key and product_name, and only line fields'
          using errcode = '22023';
      end if;
      if nullif(btrim(v_line->>'client_key'), '') is null
         or length(v_line->>'client_key') > 80
         or (v_line->>'client_key') = any (v_client_keys) then
        raise exception 'Each line needs its own client_key'
          using errcode = '22023';
      end if;
      v_client_keys := v_client_keys || (v_line->>'client_key');
      if coalesce(jsonb_typeof(v_line->'service_configuration_data'), 'null')
         not in ('object', 'null') then
        raise exception 'A line configuration must be an object'
          using errcode = '22023';
      end if;
      if v_line ? 'job_bike_key'
         and (coalesce(v_line->'job_bike_id', 'null'::jsonb) <> 'null'::jsonb
              or not ((v_line->>'job_bike_key') = any (v_job_bike_line_keys))) then
        raise exception 'A line names its bicycle by job_bike_id or by the key of a job bike in this save'
          using errcode = '22023';
      end if;
      if coalesce(v_line->'id', 'null'::jsonb) <> 'null'::jsonb then
        v_line_id := (v_line->>'id')::uuid;
        -- Sólo se reescribe una línea que el formulario cargó: una de otro
        -- trabajo, o una que nunca vio, no se toca por id.
        if not (v_seen ? v_line_id::text) then
          raise exception 'Line % is not among the lines the form loaded', v_line_id
            using errcode = '22023';
        end if;
        if v_line_id = any (v_kept_ids) then
          raise exception 'Line % appears twice', v_line_id
            using errcode = '22023';
        end if;
        v_kept_ids := v_kept_ids || v_line_id;
      end if;
    end loop;
  end if;

  for v_entry in select value from jsonb_array_elements(p_bike_facts)
  loop
    if jsonb_typeof(v_entry) <> 'object'
       or not (v_entry ? 'bike_id' and v_entry ? 'facts')
       or exists (
         select 1 from jsonb_object_keys(v_entry) as entry_key
          where entry_key not in ('bike_id', 'facts')
       ) then
      raise exception 'Each bike fact entry needs bike_id and facts, and nothing else'
        using errcode = '22023';
    end if;
    v_bike_id := (v_entry->>'bike_id')::uuid;
    if v_bike_id = any (v_bike_ids) then
      raise exception 'Bicycle % appears twice', v_bike_id
        using errcode = '22023';
    end if;
    v_bike_ids := v_bike_ids || v_bike_id;
  end loop;

  v_payload_hash := encode(extensions.digest(jsonb_build_object(
    'job_id', p_job_id,
    'seen_lines', p_seen_lines,
    'lines', p_lines,
    'bike_facts', p_bike_facts,
    'header', v_header,
    'job_bikes', p_job_bikes,
    'invoice', coalesce(p_invoice, false)
  )::text, 'sha256'), 'hex');

  perform pg_advisory_xact_lock(
    hashtextextended(v_tenant_id::text || ':job_line_save:' || v_operation_key, 0)
  );

  select *
    into v_receipt
    from public.mechanic_job_line_saves
   where tenant_id = v_tenant_id
     and operation_key = v_operation_key;

  if found then
    if v_receipt.payload_hash is distinct from v_payload_hash then
      raise exception 'Job line save key was already used with different content'
        using errcode = 'integrity_constraint_violation';
    end if;
    -- Lo guardado ya está; una factura que quedó en `failed` se intenta otra
    -- vez (revisión del 2026-09-28: la repetición devolvía el fallo y, sin
    -- otro Guardar, la factura quedaba pendiente para siempre).
    if coalesce(p_invoice, false)
       and v_receipt.result_snapshot->'invoice'->>'action' = 'failed' then
      v_invoice_result := public.mechanic_job_invoice_step_internal(
        v_tenant_id, p_job_id);
      update public.mechanic_job_line_saves
         set result_snapshot = jsonb_set(
               result_snapshot, '{invoice}', v_invoice_result)
       where id = v_receipt.id
       returning * into v_receipt;
    end if;
    return v_receipt.result_snapshot || jsonb_build_object('replayed', true);
  end if;

  -- El pago asienta factura antes que trabajo: el mismo orden que la
  -- transición, y se revalida el vínculo ya con los dos tomados.
  select j.invoice_id
    into v_invoice_id
    from public.mechanic_jobs j
   where j.id = p_job_id
     and j.tenant_id = v_tenant_id
     and j.deleted_at is null;

  if not found then
    raise exception 'Trabajo no encontrado o eliminado.' using errcode = 'P0002';
  end if;

  if v_invoice_id is not null then
    perform 1
      from public.sales_invoices invoice
     where invoice.id = v_invoice_id
       and invoice.tenant_id = v_tenant_id
     for update;
  end if;

  -- Las líneas antes que el trabajo (ver el encabezado).
  if p_lines is not null then
    for v_current in
      select i.id, i.updated_at
        from public.mechanic_job_items i
       where i.tenant_id = v_tenant_id
         and i.job_id = p_job_id
       order by i.id
       for update
    loop
      v_current_ids := v_current_ids || v_current.id;
      if not (v_seen ? v_current.id::text) then
        v_conflicts := v_conflicts || jsonb_build_array(jsonb_build_object(
          'line_id', v_current.id, 'reason', 'added'));
      elsif (v_seen->>v_current.id::text)::timestamptz
            is distinct from v_current.updated_at then
        v_conflicts := v_conflicts || jsonb_build_array(jsonb_build_object(
          'line_id', v_current.id, 'reason', 'changed'));
      end if;
    end loop;
  end if;

  select *
    into v_job
    from public.mechanic_jobs j
   where j.id = p_job_id
     and j.tenant_id = v_tenant_id
     and j.deleted_at is null
   for update;

  if not found then
    raise exception 'Trabajo no encontrado o eliminado.' using errcode = 'P0002';
  end if;

  if v_job.invoice_id is distinct from v_invoice_id then
    raise exception 'El vínculo financiero del trabajo cambió mientras se guardaba; vuelve a intentarlo.'
      using errcode = 'PT409', hint = 'retry';
  end if;

  -- Las bicis del trabajo después del trabajo: una línea escrita por su
  -- cuenta toma el trabajo en su guardia de pago y su bici después, en el
  -- disparador de costos (línea → trabajo → bici). Tomarlas antes que el
  -- trabajo cruzaba con eso (revisiones de Codex, 2026-09-28). Una que el
  -- formulario manda por id y ya no está, la quitó otro.
  if p_job_bikes is not null then
    for v_current in
      select jb.id
        from public.mechanic_job_bikes jb
       where jb.tenant_id = v_tenant_id
         and jb.job_id = p_job_id
       order by jb.id
       for update
    loop
      v_current_job_bike_ids := v_current_job_bike_ids || v_current.id;
    end loop;
    select jsonb_agg(jsonb_build_object(
             'job_bike_id', sent.id, 'reason', 'removed') order by sent.id)
      into v_job_bike_conflicts
      from unnest(v_job_bike_sent_ids) as sent(id)
     where not (sent.id = any (v_current_job_bike_ids));
    if v_job_bike_conflicts is not null then
      raise exception 'Otra persona quitó una bici de este trabajo mientras lo editabas; recárgalo antes de guardar.'
        using errcode = 'PT409',
              detail = v_job_bike_conflicts::text,
              hint = 'job_bikes_changed';
    end if;
    v_job_bike_conflicts := '[]'::jsonb;
  end if;

  -- La factura con pagos: el mismo predicado que las guardias de pago.
  v_invoice_lock := public.mechanic_job_invoice_lock_internal(
    v_tenant_id, v_invoice_id);
  v_invoice_paid := coalesce(v_invoice_lock = 'paid', false);

  -- La factura confirmada y sin pagos ya descontó stock y tiene su asiento, y
  -- desde el trabajo sólo se podría sincronizar saltando ese recálculo
  -- (`mechanic_job_invoice_step_internal`). Lo que cambiaría lo que se cobra
  -- se rechaza aquí, antes de escribir nada, igual que con pagos: las líneas
  -- (nuevas, cambiadas o quitadas), el descuento y lo protegido de la
  -- cabecera y de cada bici. El diagnóstico sigue. Se corrige desde la
  -- factura, que rehace stock y asiento y lo proyecta al trabajo. Antes el
  -- comando escribía las líneas y después dejaba la factura como estaba: el
  -- trabajo y su factura quedaban distintos (revisión del 2026-09-28).
  -- Una nota de crédito contabilizada también: la guardia de la factura
  -- (`prevent_sales_invoice_edit_with_credit`) rechazaría la sincronización
  -- y el trabajo quedaría cambiado con la factura de antes (cuarta revisión
  -- de Codex). Puede existir sobre una factura emitida, que el inventario
  -- aún no trata como confirmada.
  v_invoice_posted := coalesce(v_invoice_lock = 'posted', false);
  select invoice.invoice_number
    into v_invoice_number
    from public.sales_invoices invoice
   where invoice.id = v_invoice_id
     and invoice.tenant_id = v_tenant_id;

  if v_invoice_posted then
    select coalesce(jsonb_agg(key order by key), '[]'::jsonb)
      into v_posted_changes
      from jsonb_object_keys(v_header) as key
     where key = any (v_paid_protected_columns);

    if p_lines is not null then
      for v_line in select value from jsonb_array_elements(p_lines)
      loop
        v_row := jsonb_populate_record(
          null::public.mechanic_job_items,
          v_line - 'client_key' - 'job_bike_key'
        );
        -- Lo mismo que la escritura de abajo, para comparar lo mismo.
        v_row.product_name := btrim(v_row.product_name);
        v_row.quantity := coalesce(v_row.quantity, 1);
        v_row.unit_price := coalesce(v_row.unit_price, 0);
        v_row.item_type := coalesce(v_row.item_type, 'product');
        v_row.location_key := coalesce(v_row.location_key, 'none');
        v_row.creates_lifecycle := coalesce(v_row.creates_lifecycle, false);
        if v_row.id is null
           or v_line ? 'job_bike_key'
           or exists (
             select 1
               from public.mechanic_job_items i
              where i.id = v_row.id
                and i.tenant_id = v_tenant_id
                and i.job_id = p_job_id
                and (
                  i.job_bike_id, i.product_id, i.service_product_id,
                  i.product_name, i.product_sku, i.quantity, i.unit_price,
                  i.notes, i.service_configuration_data, i.item_type,
                  i.system_key, i.component_slot_key, i.location_key,
                  i.intervention_type, i.creates_lifecycle
                ) is distinct from (
                  v_row.job_bike_id, v_row.product_id, v_row.service_product_id,
                  v_row.product_name, v_row.product_sku, v_row.quantity,
                  v_row.unit_price, v_row.notes, v_row.service_configuration_data,
                  v_row.item_type, v_row.system_key, v_row.component_slot_key,
                  v_row.location_key, v_row.intervention_type,
                  v_row.creates_lifecycle
                )
           ) then
          v_posted_changes := v_posted_changes
            || jsonb_build_array('línea: ' || v_row.product_name);
        end if;
      end loop;
      select v_posted_changes || coalesce(jsonb_agg(
               'quitar: ' || i.product_name order by i.product_name), '[]'::jsonb)
        into v_posted_changes
        from public.mechanic_job_items i
       where i.tenant_id = v_tenant_id
         and i.job_id = p_job_id
         and i.id = any (v_current_ids)
         and not (i.id = any (v_kept_ids));
    end if;

    if p_job_bikes is not null then
      for v_job_bike in select value from jsonb_array_elements(p_job_bikes)
      loop
        if nullif(v_job_bike->>'id', '') is null then
          -- Una bici nueva cambia lo que se cobra sólo con sus líneas, que ya
          -- se cuentan arriba.
          continue;
        end if;
        select *
          into v_job_bike_old
          from public.mechanic_job_bikes jb
         where jb.id = (v_job_bike->>'id')::uuid
           and jb.tenant_id = v_tenant_id
           and jb.job_id = p_job_id;
        continue when not found or v_job_bike ? 'remove';
        v_job_bike_new := jsonb_populate_record(
          v_job_bike_old, v_job_bike - v_job_bike_meta);
        select v_posted_changes || coalesce(jsonb_agg(
                 'bici: ' || column_name order by column_name), '[]'::jsonb)
          into v_posted_changes
          from unnest(v_job_bike_paid_columns) as column_name
         where (to_jsonb(v_job_bike_new)->column_name)
               is distinct from (to_jsonb(v_job_bike_old)->column_name);
      end loop;
    end if;

    if jsonb_array_length(v_posted_changes) > 0 then
      raise exception 'La factura % de este trabajo ya está confirmada o tiene notas de crédito. Lo que se cobra (productos, precios, descuento, cliente, modalidad) se corrige desde la factura, que rehace stock y contabilidad; el diagnóstico sí puede seguir editándose.',
          coalesce(v_invoice_number, 'vinculada')
        using errcode = '55000',
              detail = v_posted_changes::text,
              hint = 'invoice_posted';
    end if;
  end if;

  -- Con la factura pagada, la cabecera acepta lo mismo que el formulario
  -- manda en ese caso: diagnóstico, notas, fechas, prioridad, horas y fotos.
  -- La guardia de pago de `mechanic_jobs` cubre cliente, modalidad y
  -- descuento, pero no la garantía, la aprobación ni la cotización; el
  -- formulario las quitaba y el comando las habría aceptado (revisión de
  -- Codex, 2026-09-28).
  select jsonb_agg(key order by key)
    into v_paid_fields
    from jsonb_object_keys(v_header) as key
   where key = any (v_paid_protected_columns);
  if v_paid_fields is not null and v_invoice_paid then
    raise exception 'La factura del trabajo ya tiene pagos. Cliente, modalidad, garantía, aprobación y descuento quedan protegidos; el diagnóstico sí puede seguir editándose.'
      using errcode = '55000',
            detail = v_paid_fields::text;
  end if;

  -- Lo que sigue se guarda como un solo cambio: en un trabajo terminado la
  -- puerta mira lo que quedó, no cada paso (20260928140000). La espera es de
  -- esta transacción y la cierra este mismo comando.
  insert into public.mechanic_job_line_gate_deferrals (txid, tenant_id, job_id)
  values (txid_current(), v_tenant_id, p_job_id)
  on conflict (txid, tenant_id, job_id) do update set lines = '';

  -- La cabecera: cada campo cambiado debe seguir como lo vio el formulario.
  -- Se compara ya con el tipo de la columna (una fecha o un número pueden
  -- llegar escritos distinto y ser lo mismo).
  if v_header <> '{}'::jsonb then
    v_header_expected := jsonb_populate_record(v_job, (
      select jsonb_object_agg(key, value->'expected') from jsonb_each(v_header)
    ));
    v_header_new := jsonb_populate_record(v_job, (
      select jsonb_object_agg(key, value->'value') from jsonb_each(v_header)
    ));
    for v_column in select jsonb_object_keys(v_header) order by 1
    loop
      if (to_jsonb(v_job)->v_column)
         is distinct from (to_jsonb(v_header_expected)->v_column) then
        v_header_conflicts := v_header_conflicts || jsonb_build_array(v_column);
      end if;
    end loop;
    if jsonb_array_length(v_header_conflicts) > 0 then
      raise exception 'Otra persona cambió la cabecera del trabajo mientras lo editabas; recárgalo antes de guardar.'
        using errcode = 'PT409',
              detail = v_header_conflicts::text,
              hint = 'job_header_changed';
    end if;

    -- Sólo las columnas cambiadas: los disparadores `UPDATE OF` de las demás
    -- no corren. El descuento va al final.
    select string_agg(format('%I = ($1).%I', key, key), ', ' order by key)
      into v_header_set
      from jsonb_object_keys(v_header) as key
     where key <> 'discount_amount';
    if v_header_set is not null then
      execute format(
        'update public.mechanic_jobs set %s where id = $2 and tenant_id = $3',
        v_header_set
      ) using v_header_new, p_job_id, v_tenant_id;
    end if;
  end if;

  -- Las bicis del trabajo, antes que las líneas que las nombran. Antes el
  -- formulario las escribía por su cuenta, antes de este comando, y un
  -- guardado rechazado dejaba el diagnóstico de la bici sin las líneas ni la
  -- cabecera (revisión de Codex, 2026-09-28). Primero se revisa todo: cada
  -- campo como se vio (si otro lo cambió, nada se guarda) y, con la factura
  -- pagada, que no cambien las marcas ni el orden, que la guardia de pago de
  -- la bici no compara.
  if p_job_bikes is not null then
    for v_job_bike in select value from jsonb_array_elements(p_job_bikes)
    loop
      continue when nullif(v_job_bike->>'id', '') is null;
      select *
        into v_job_bike_old
        from public.mechanic_job_bikes jb
       where jb.id = (v_job_bike->>'id')::uuid
         and jb.tenant_id = v_tenant_id
         and jb.job_id = p_job_id;
      -- La que sale y ya no está, la quitó otro: ya se fue.
      continue when not found;
      v_job_bike_expected := jsonb_populate_record(
        v_job_bike_old, v_job_bike->'expected');
      if v_job_bike ? 'remove' then
        for v_column in
          select key from jsonb_object_keys(v_job_bike->'expected') as key
           order by key
        loop
          if (to_jsonb(v_job_bike_old)->v_column)
             is distinct from (to_jsonb(v_job_bike_expected)->v_column) then
            v_job_bike_conflicts := v_job_bike_conflicts || jsonb_build_array(
              jsonb_build_object('job_bike_id', v_job_bike_old.id,
                                 'field', v_column));
          end if;
        end loop;
        continue;
      end if;
      v_job_bike_new := jsonb_populate_record(
        v_job_bike_old, v_job_bike - v_job_bike_meta);
      if (v_job_bike->>'bike_id')::uuid is distinct from v_job_bike_old.bike_id then
        raise exception 'Job bike % is another bicycle', v_job_bike_old.id
          using errcode = '22023';
      end if;
      for v_column in
        select key from jsonb_object_keys(v_job_bike - v_job_bike_meta) as key
         order by key
      loop
        if (to_jsonb(v_job_bike_old)->v_column)
           is distinct from (to_jsonb(v_job_bike_expected)->v_column) then
          v_job_bike_conflicts := v_job_bike_conflicts || jsonb_build_array(
            jsonb_build_object('job_bike_id', v_job_bike_old.id,
                               'field', v_column));
        end if;
        if v_invoice_paid
           and v_column = any (v_job_bike_paid_columns)
           and (to_jsonb(v_job_bike_new)->v_column)
               is distinct from (to_jsonb(v_job_bike_old)->v_column) then
          v_job_bike_paid := v_job_bike_paid || jsonb_build_array(v_column);
        end if;
      end loop;
    end loop;
    if jsonb_array_length(v_job_bike_conflicts) > 0 then
      raise exception 'Otra persona cambió una bici de este trabajo mientras lo editabas; recárgalo antes de guardar.'
        using errcode = 'PT409',
              detail = v_job_bike_conflicts::text,
              hint = 'job_bikes_changed';
    end if;
    if jsonb_array_length(v_job_bike_paid) > 0 then
      raise exception 'La factura del trabajo ya tiene pagos. El orden y las marcas de garantía y aprobación de cada bici quedan protegidos; el diagnóstico sí puede seguir editándose.'
        using errcode = '55000',
              detail = v_job_bike_paid::text;
    end if;

    for v_job_bike in select value from jsonb_array_elements(p_job_bikes)
    loop
      continue when v_job_bike ? 'remove';
      if nullif(v_job_bike->>'id', '') is not null then
        select *
          into v_job_bike_old
          from public.mechanic_job_bikes jb
         where jb.id = (v_job_bike->>'id')::uuid
           and jb.tenant_id = v_tenant_id
           and jb.job_id = p_job_id;
        v_job_bike_new := jsonb_populate_record(
          v_job_bike_old, v_job_bike - v_job_bike_meta);
        select string_agg(format('%I = ($1).%I', key, key), ', ' order by key)
          into v_job_bike_set
          from jsonb_object_keys(v_job_bike - v_job_bike_meta) as key
         where (to_jsonb(v_job_bike_new)->key)
               is distinct from (to_jsonb(v_job_bike_old)->key);
        if v_job_bike_set is not null then
          execute format(
            'update public.mechanic_job_bikes set %s, updated_at = clock_timestamp() '
            'where id = $2 and tenant_id = $3',
            v_job_bike_set
          ) using v_job_bike_new, v_job_bike_old.id, v_tenant_id;
          v_job_bikes_updated := v_job_bikes_updated + 1;
        end if;
        v_job_bike_id := v_job_bike_old.id;
      else
        v_job_bike_new := jsonb_populate_record(
          null::public.mechanic_job_bikes, v_job_bike - v_job_bike_meta);
        v_job_bike_new.bike_id := (v_job_bike->>'bike_id')::uuid;
        begin
          insert into public.mechanic_job_bikes (
            tenant_id, job_id, bike_id, order_index, diagnosis,
            work_requested, work_performed, technician_notes,
            diagnosis_sheet_key, diagnosis_sheet_data,
            diagnosis_sheet_updated_at, is_warranty_work, requires_approval,
            approved_by_customer
          ) values (
            v_tenant_id, p_job_id, v_job_bike_new.bike_id,
            coalesce(v_job_bike_new.order_index, 0), v_job_bike_new.diagnosis,
            v_job_bike_new.work_requested, v_job_bike_new.work_performed,
            v_job_bike_new.technician_notes, v_job_bike_new.diagnosis_sheet_key,
            coalesce(v_job_bike_new.diagnosis_sheet_data, '{}'::jsonb),
            v_job_bike_new.diagnosis_sheet_updated_at,
            coalesce(v_job_bike_new.is_warranty_work, false),
            coalesce(v_job_bike_new.requires_approval, false),
            coalesce(v_job_bike_new.approved_by_customer, false)
          )
          returning id into v_job_bike_id;
        exception when unique_violation then
          raise exception 'Otra persona agregó esa bici a este trabajo mientras lo editabas; recárgalo antes de guardar.'
            using errcode = 'PT409',
                  detail = jsonb_build_array(jsonb_build_object(
                    'bike_id', v_job_bike_new.bike_id,
                    'reason', 'added'))::text,
                  hint = 'job_bikes_changed';
        end;
        v_job_bikes_inserted := v_job_bikes_inserted + 1;
      end if;
      v_job_bike_keys := v_job_bike_keys || jsonb_build_object(
        v_job_bike->>'client_key', v_job_bike_id);
    end loop;
  end if;

  if p_lines is not null then
    -- Una línea que otro agregó mientras se tomaban las demás: su disparador
    -- de costos ya no puede tomar el trabajo, así que la que no esté aquí
    -- llega después de este guardado.
    for v_current in
      select i.id
        from public.mechanic_job_items i
       where i.tenant_id = v_tenant_id
         and i.job_id = p_job_id
         and not (i.id = any (v_current_ids))
    loop
      v_conflicts := v_conflicts || jsonb_build_array(jsonb_build_object(
        'line_id', v_current.id, 'reason', 'added'));
    end loop;

    for v_seen_id in select jsonb_object_keys(v_seen)
    loop
      if not (v_seen_id::uuid = any (v_current_ids)) then
        v_conflicts := v_conflicts || jsonb_build_array(jsonb_build_object(
          'line_id', v_seen_id::uuid, 'reason', 'removed'));
      end if;
    end loop;

    if jsonb_array_length(v_conflicts) > 0 then
      raise exception 'Las líneas del trabajo cambiaron mientras lo editabas; recárgalo antes de guardar.'
        using errcode = 'PT409',
              detail = v_conflicts::text,
              hint = 'job_lines_changed';
    end if;

    -- Cambiadas y nuevas primero, borradas al final.
    for v_line in select value from jsonb_array_elements(p_lines)
    loop
      if v_line ? 'job_bike_key' then
        v_line := (v_line - 'job_bike_key') || jsonb_build_object(
          'job_bike_id', v_job_bike_keys->(v_line->>'job_bike_key'));
      end if;
      v_row := jsonb_populate_record(
        null::public.mechanic_job_items,
        v_line - 'client_key'
      );
      v_row.product_name := btrim(v_row.product_name);
      v_row.quantity := coalesce(v_row.quantity, 1);
      v_row.unit_price := coalesce(v_row.unit_price, 0);
      v_row.item_type := coalesce(v_row.item_type, 'product');
      v_row.location_key := coalesce(v_row.location_key, 'none');
      v_row.creates_lifecycle := coalesce(v_row.creates_lifecycle, false);

      if v_row.job_bike_id is not null and not exists (
        select 1
          from public.mechanic_job_bikes jb
         where jb.id = v_row.job_bike_id
           and jb.job_id = p_job_id
           and jb.tenant_id = v_tenant_id
      ) then
        raise exception 'La línea «%» es de una bici que no está en este trabajo.', v_row.product_name
          using errcode = '23503';
      end if;
      -- Una bici que sale del trabajo se lleva sus líneas en cascada: una
      -- línea que la nombra no puede quedar.
      if v_row.job_bike_id = any (v_removed_job_bike_ids) then
        raise exception 'La línea «%» es de una bici que sale de este trabajo.', v_row.product_name
          using errcode = '22023';
      end if;

      if v_row.id is not null then
        update public.mechanic_job_items i
           set job_bike_id = v_row.job_bike_id,
               product_id = v_row.product_id,
               service_product_id = v_row.service_product_id,
               product_name = v_row.product_name,
               product_sku = v_row.product_sku,
               quantity = v_row.quantity,
               unit_price = v_row.unit_price,
               notes = v_row.notes,
               service_configuration_data = v_row.service_configuration_data,
               item_type = v_row.item_type,
               system_key = v_row.system_key,
               component_slot_key = v_row.component_slot_key,
               location_key = v_row.location_key,
               intervention_type = v_row.intervention_type,
               creates_lifecycle = v_row.creates_lifecycle
         where i.id = v_row.id
           and i.tenant_id = v_tenant_id
           and i.job_id = p_job_id
           and (
             i.job_bike_id, i.product_id, i.service_product_id, i.product_name,
             i.product_sku, i.quantity, i.unit_price, i.notes,
             i.service_configuration_data, i.item_type, i.system_key,
             i.component_slot_key, i.location_key, i.intervention_type,
             i.creates_lifecycle
           ) is distinct from (
             v_row.job_bike_id, v_row.product_id, v_row.service_product_id,
             v_row.product_name, v_row.product_sku, v_row.quantity,
             v_row.unit_price, v_row.notes, v_row.service_configuration_data,
             v_row.item_type, v_row.system_key, v_row.component_slot_key,
             v_row.location_key, v_row.intervention_type, v_row.creates_lifecycle
           );
        get diagnostics v_count = row_count;
        v_updated := v_updated + v_count;
        v_line_id := v_row.id;
      else
        insert into public.mechanic_job_items (
          tenant_id, job_id, job_bike_id, product_id, service_product_id,
          product_name, product_sku, quantity, unit_price, notes,
          service_configuration_data, item_type, system_key,
          component_slot_key, location_key, intervention_type,
          creates_lifecycle
        ) values (
          v_tenant_id, p_job_id, v_row.job_bike_id, v_row.product_id,
          v_row.service_product_id, v_row.product_name, v_row.product_sku,
          v_row.quantity, v_row.unit_price, v_row.notes,
          v_row.service_configuration_data, v_row.item_type, v_row.system_key,
          v_row.component_slot_key, v_row.location_key, v_row.intervention_type,
          v_row.creates_lifecycle
        )
        returning id into v_line_id;
        v_inserted := v_inserted + 1;

        -- Las tareas las acaba de crear su disparador; el recibo las cuenta.
        v_tasks_created := v_tasks_created + (
          select count(*)::integer
            from public.mechanic_job_tasks task
           where task.tenant_id = v_tenant_id
             and task.parent_item_id = v_line_id);
      end if;
      v_line_keys := v_line_keys || jsonb_build_object(
        v_line_id::text, v_line->>'client_key');
    end loop;

    delete from public.mechanic_job_items i
     where i.tenant_id = v_tenant_id
       and i.job_id = p_job_id
       and i.id = any (v_current_ids)
       and not (i.id = any (v_kept_ids));
    get diagnostics v_deleted = row_count;

    -- Las bicis que el formulario quitó, al final como antes. Una que ya no
    -- estaba, la quitó otro: ya se fue.
    if cardinality(v_removed_job_bike_ids) > 0 then
      delete from public.mechanic_job_bikes jb
       where jb.tenant_id = v_tenant_id
         and jb.job_id = p_job_id
         and jb.id = any (v_removed_job_bike_ids);
      get diagnostics v_job_bikes_deleted = row_count;
    end if;

    select coalesce(jsonb_agg(jsonb_build_object(
             'id', i.id,
             'client_key', v_line_keys->>(i.id::text),
             'updated_at', i.updated_at
           ) order by i.created_at, i.id), '[]'::jsonb)
      into v_lines_result
      from public.mechanic_job_items i
     where i.tenant_id = v_tenant_id
       and i.job_id = p_job_id;
  end if;

  -- El descuento, con el subtotal de las líneas ya nuevas, y el total que lo
  -- descuenta: el recálculo sólo corre cuando cambia una línea, y antes el
  -- descuento llegaba en la fila completa, antes que ellas.
  if v_header ? 'discount_amount' then
    update public.mechanic_jobs
       set discount_amount = v_header_new.discount_amount
     where id = p_job_id
       and tenant_id = v_tenant_id;
    perform public.recalculate_mechanic_job_costs(p_job_id);
  end if;

  -- Lo que confirmó «Configurar», en la misma transacción que sus líneas.
  for v_entry in select value from jsonb_array_elements(p_bike_facts)
  loop
    v_bike_id := (v_entry->>'bike_id')::uuid;
    v_fact_skipped := false;
    begin
      v_fact_result := public.patch_bike_technical_facts_v1(
        v_operation_key || ':ficha:' || v_bike_id::text,
        v_bike_id,
        p_job_id,
        'service_wizard',
        v_entry->'facts'
      );
    exception when others then
      get stacked diagnostics
        v_state = returned_sqlstate,
        v_message = message_text,
        v_detail = pg_exception_detail;
      -- Sólo lo que dice la ficha lleva la pista: que cambió (PT409) o que no
      -- acepta el dato (clases 22, 23, 42 y P0). Un error pasajero (un
      -- deadlock, un corte) sale igual que llegó y no descarta lo pendiente
      -- (revisión de Codex, 2026-09-28).
      if v_state = 'PT409' or left(v_state, 2) in ('22', '23', '42', 'P0') then
        -- Con la compatibilidad apagada (dueño, 2026-11-30) una ficha que
        -- cambió o que no acepta el dato no detiene el guardado: las líneas
        -- se guardan, esa ficha queda como estaba y el recibo lo dice en
        -- `bike_facts_skipped`. Sin resultado para esa bici, la app no
        -- espera nada de ella.
        if not public.workshop_compatibility_checks_enabled() then
          v_fact_skipped := true;
          v_facts_skipped := v_facts_skipped || jsonb_build_array(
            jsonb_build_object(
              'bike_id', v_bike_id,
              'code', v_state,
              'message', v_message
            ));
        else
          raise exception using
            errcode = v_state,
            message = v_message,
            detail = coalesce(v_detail, ''),
            hint = 'bike_facts:' || v_bike_id::text;
        end if;
      else
        raise;
      end if;
    end;
    continue when v_fact_skipped;
    v_fact_results := v_fact_results || jsonb_build_array(jsonb_build_object(
      'bike_id', v_bike_id,
      'result', v_fact_result
    ));
  end loop;

  -- La puerta del trabajo terminado, una vez, sobre lo que quedó.
  declare
    v_gate_lines text;
  begin
    delete from public.mechanic_job_line_gate_deferrals d
     where d.txid = txid_current()
       and d.tenant_id = v_tenant_id
       and d.job_id = p_job_id
    returning d.lines into v_gate_lines;
    perform public.mechanic_job_line_gate_internal(
      v_tenant_id, p_job_id, v_gate_lines);
  end;

  -- La factura del trabajo al día, en la misma transacción que el recibo
  -- (`p_invoice`): lo que el botón Guardar hacía después, con su propia
  -- llamada, no estaba en la bandeja, y un comando confirmado tras cerrar la
  -- app o perder la respuesta dejaba el trabajo sin factura, o con la
  -- factura de las líneas y el descuento de antes (revisiones de Codex,
  -- 2026-09-28). La decisión vive en `mechanic_job_invoice_step_internal`:
  -- un error pasajero deshace el guardado entero (`55P03`, la bandeja lo
  -- reintenta), uno del dato lo deja guardado con `failed` en el recibo.
  if coalesce(p_invoice, false) then
    v_invoice_result := public.mechanic_job_invoice_step_internal(
      v_tenant_id, p_job_id);
  end if;

  -- La cabecera como quedó, con lo que hayan ajustado sus disparadores.
  select jsonb_object_agg(field.key, field.value)
    into v_header_result
    from public.mechanic_jobs j,
         jsonb_each(to_jsonb(j)) as field
   where j.id = p_job_id
     and j.tenant_id = v_tenant_id
     and field.key = any (v_header_columns);

  if p_job_bikes is not null then
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', jb.id,
             'client_key', keys.key,
             'bike_id', jb.bike_id,
             'row', (select jsonb_object_agg(field.key, field.value)
                       from jsonb_each(to_jsonb(jb)) as field
                      where field.key = any (v_job_bike_columns))
           ) order by jb.order_index, jb.id), '[]'::jsonb)
      into v_job_bikes_result
      from public.mechanic_job_bikes jb
      left join jsonb_each_text(v_job_bike_keys) as keys
        on keys.value = jb.id::text
     where jb.tenant_id = v_tenant_id
       and jb.job_id = p_job_id;
  end if;

  v_result := jsonb_build_object(
    'operation_id', v_operation_id,
    'job_id', p_job_id,
    'header', v_header_result,
    'job_bikes', v_job_bikes_result,
    'invoice', v_invoice_result,
    'job_bikes_inserted', v_job_bikes_inserted,
    'job_bikes_updated', v_job_bikes_updated,
    'job_bikes_deleted', v_job_bikes_deleted,
    'lines', v_lines_result,
    'inserted', v_inserted,
    'tasks_created', v_tasks_created,
    'updated', v_updated,
    'deleted', v_deleted,
    'bike_facts', v_fact_results,
    'replayed', false
  );
  if jsonb_array_length(v_facts_skipped) > 0 then
    v_result := v_result
      || jsonb_build_object('bike_facts_skipped', v_facts_skipped);
  end if;

  insert into public.mechanic_job_line_saves (
    id, tenant_id, operation_key, payload_hash, job_id, result_snapshot,
    created_by
  ) values (
    v_operation_id, v_tenant_id, v_operation_key, v_payload_hash, p_job_id,
    v_result, v_actor_id
  );

  return v_result;
end;
$function$;

