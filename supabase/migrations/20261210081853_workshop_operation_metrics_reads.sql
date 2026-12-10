-- Métricas de operación del taller: las lecturas que lee la app.
--
-- docs/architecture/metricas-de-operacion-del-taller.md, sección 5. Hasta hoy
-- los hitos en sombra (mechanic_job_milestones_internal_v1, R-47) y las horas
-- del taller abierto (R-48) no los leía nadie. Desde aquí:
-- - workshop_job_tramos_v1: el tramo en que va cada trabajo abierto y sus
--   horas de taller abierto, para la celda «Etapa» de la tabla y la tarjeta
--   del teléfono. Sin ids responde los trabajos abiertos del taller: el
--   tablero deja de pedir los tiempos de los 671 trabajos en cada carga
--   (R-04).
-- - workshop_job_stage_detail_v1: los hitos de un trabajo con su hora y su
--   fuente, y los tramos entre ellos, para el detalle al pasar el mouse.
-- - workshop_operation_metrics_v1: los agregados de la sección «Métricas del
--   taller», en una sola pasada y sin el detalle de cada trabajo.
--
-- Las tres leen el taller de quien llama (`user_tenant_id()`: un empleado
-- activo de un taller activo), la misma puerta que la tabla de trabajos y el
-- Inicio. La base no tiene un permiso de «reportes», y estas cifras no llevan
-- plata. Ninguna cuenta los trabajos de prueba en un agregado
-- (mechanic_job_is_test_fixture_internal).
--
-- Cada regla tiene un solo dueño:
-- - mechanic_job_tramos_internal_v1: los tramos de un trabajo, de la
--   recepción a la entrega, con las pausas aparte. Lo leen la celda y el
--   detalle: el tramo de la celda es el último del detalle.
-- - workshop_open_clock_internal y workshop_open_position_internal: las horas
--   de taller abierto entre dos momentos, con el calendario armado una vez.
-- - mechanic_job_status_pauses_internal: los estados que son una pausa, por su
--   código, como «Comenzar» en los hitos.
--
-- Nada se escribe, y la app publicada no las lee todavía.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. Las pausas
-- ---------------------------------------------------------------------------

create or replace function public.mechanic_job_status_pauses_internal(p_code text)
returns boolean
language sql
immutable
parallel safe
as $$
  -- «En pausa» y «Repuestos» (ESPERANDO_REPUESTOS): el trabajo está detenido
  -- en el taller. Como «Comenzar» en los hitos, va por el código de los
  -- estados de Viñabike; un estado propio de otro taller no es pausa. Va sin
  -- `set` para incrustarse en quien la llama.
  select upper(btrim(coalesce(p_code, ''))) in ('EN_PAUSA', 'ESPERANDO_REPUESTOS');
$$;

comment on function public.mechanic_job_status_pauses_internal(text) is
  'Métricas del taller (20261210081853): los estados que son una pausa en el taller, «En pausa» y «Repuestos», por su código. La leen los tramos de cada trabajo.';

-- ---------------------------------------------------------------------------
-- 2. El reloj del taller abierto
-- ---------------------------------------------------------------------------

create or replace function public.workshop_open_clock_internal(
  p_tenant_id uuid,
  p_from timestamptz,
  p_to timestamptz
)
returns table (opens_at timestamptz, closes_at timestamptz, before_seconds numeric)
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  -- Los turnos abiertos que cubren [p_from, p_to], cada uno con los segundos
  -- abiertos de los turnos anteriores: la posición de un momento en el reloj
  -- del taller abierto. Las horas entre dos momentos son la resta de sus
  -- posiciones (workshop_open_position_internal), con el calendario de R-48
  -- armado una sola vez.
  select period.opens_at, period.closes_at,
         coalesce(sum(extract(epoch from period.closes_at - period.opens_at))
                    over (order by period.opens_at
                          rows between unbounded preceding and 1 preceding), 0)
    from public.workshop_open_periods_internal(
           p_tenant_id,
           (p_from at time zone 'UTC')::date - 1,
           (p_to at time zone 'UTC')::date + 1) period
   where p_from is not null
     and p_to is not null
     and p_from <= p_to
   order by period.opens_at;
$$;

comment on function public.workshop_open_clock_internal(uuid, timestamptz, timestamptz) is
  'Métricas del taller (20261210081853): los turnos abiertos del calendario del taller (R-48) que cubren un tramo, con los segundos abiertos acumulados antes de cada uno. Las horas abiertas entre dos momentos salen de workshop_open_position_internal.';

create or replace function public.workshop_open_position_internal(
  p_opens timestamptz[],
  p_closes timestamptz[],
  p_before numeric[],
  p_at timestamptz
)
returns numeric
language plpgsql
immutable
parallel safe
set search_path = pg_catalog, pg_temp
as $$
declare
  v_low integer := 1;
  v_high integer := coalesce(array_length(p_opens, 1), 0);
  v_mid integer;
  v_found integer := 0;
begin
  -- Los segundos de taller abierto hasta [p_at]: los de los turnos que
  -- abrieron antes (búsqueda binaria en el reloj), más lo que lleva del
  -- último. Antes del primer turno es cero.
  if p_at is null then
    return null;
  end if;
  while v_low <= v_high loop
    v_mid := (v_low + v_high) / 2;
    if p_opens[v_mid] <= p_at then
      v_found := v_mid;
      v_low := v_mid + 1;
    else
      v_high := v_mid - 1;
    end if;
  end loop;
  if v_found = 0 then
    return 0;
  end if;
  return p_before[v_found]
       + least(greatest(extract(epoch from p_at - p_opens[v_found]), 0),
               extract(epoch from p_closes[v_found] - p_opens[v_found]));
end;
$$;

comment on function public.workshop_open_position_internal(timestamptz[], timestamptz[], numeric[], timestamptz) is
  'Métricas del taller (20261210081853): la posición de un momento en el reloj de workshop_open_clock_internal, en segundos de taller abierto. Las horas entre dos momentos son la resta de sus posiciones.';

-- ---------------------------------------------------------------------------
-- 3. Los tramos de cada trabajo
-- ---------------------------------------------------------------------------

create or replace function public.mechanic_job_tramos_internal_v1(
  p_tenant_id uuid,
  p_job_ids uuid[] default null,
  p_as_of timestamptz default null
)
returns table (
  job_id uuid,
  seq integer,
  kind text,
  owner text,
  starts_at timestamptz,
  ends_at timestamptz,
  ongoing boolean,
  source text
)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
#variable_conflict use_column
declare
  v_as_of timestamptz := coalesce(p_as_of, clock_timestamp());
  r record;
  v_seg jsonb;
  v_move_at timestamptz[];
  v_move_code text[];
  v_move_stage text[];
  v_moves integer;
  i integer;
  k integer;
  v_stage text;
  v_closed boolean;
  v_closed_at timestamptz;
  v_end timestamptz;
  v_received timestamptz;
  v_quote timestamptz;
  v_approved timestamptz;
  v_started timestamptz;
  v_start_source text;
  v_ready timestamptz;
  v_ready_source text;
  v_delivered timestamptz;
  v_needs boolean;
  v_work timestamptz;
  v_after timestamptz;
  v_work_from timestamptz;
  v_work_source text;
  v_reopen timestamptz;
  v_ready_again timestamptz;
  v_rework text;
  v_plan jsonb;
  v_cursor timestamptz;
  v_seg_kind text;
  v_seg_owner text;
  v_seg_from timestamptz;
  v_seg_to timestamptz;
  v_seg_source text;
  v_pause_from timestamptz[];
  v_pause_to timestamptz[];
  v_in_pause boolean;
  v_piece timestamptz;
  v_seq integer;
begin
  -- Los tramos de cada trabajo, de la recepción al cierre (o a [p_as_of]),
  -- sin huecos ni cruces. Salen de los hitos (R-47), no del estado que marcó
  -- el coworker; el estado sólo dice si la bici está lista o cerrada, y si
  -- está en pausa:
  --   respuesta      recibida → presupuesto enviado (taller)
  --   decision       presupuesto enviado → aprobado (cliente)
  --   con_cliente    presupuesto enviado y sin respuesta todavía (cliente)
  --   sin_repartir   recibida (o enviado) → aprobado, cuando no se sabe
  --                  cuándo salió el presupuesto o cuándo se decidió
  --   por_diagnosticar, por_enviar   esperando el diagnóstico o el
  --                  presupuesto (taller)
  --   cola           aprobado (o recibido, si no pide) → inicio (taller)
  --   en_curso       inicio → lista (taller); el inicio estimado lo hereda
  --   en_taller      aprobado → lista sin inicio conocido (taller)
  --   pausa          «En pausa» o «Repuestos» (taller)
  --   por_retirar    lista → entregada (cliente)
  -- Un tramo del taller se corta en sus pausas. Un trabajo cerrado no tiene
  -- tramo en curso.
  for r in
    select m.job_id as id, m.received_at as received, m.quote_sent_at as quote,
           m.approved_at as approved, m.started_at as started,
           m.started_source as start_source, m.ready_at as ready,
           m.delivered_at as delivered,
           job.workflow_kind as workflow, job.status_updated_at as status_at,
           upper(btrim(coalesce(status.code, job.status, ''))) as status_code,
           upper(btrim(coalesce(job.status, ''))) as legacy_status,
           status.stage as status_stage
      from public.mechanic_job_milestones_internal_v1(p_tenant_id, p_job_ids) m
      join public.mechanic_jobs job
        on job.id = m.job_id and job.tenant_id = p_tenant_id
      left join public.job_statuses status
        on status.id = job.status_id and status.tenant_id = job.tenant_id
     where m.received_at is not null
       and m.received_at <= v_as_of
  loop
    -- Los cambios de estado que cuentan, con la etapa de su estado.
    select coalesce(array_agg(t.occurred_at order by t.occurred_at, t.id), '{}'),
           coalesce(array_agg(upper(btrim(coalesce(st.code, t.to_status, '')))
                              order by t.occurred_at, t.id), '{}'),
           coalesce(array_agg(coalesce(st.stage, '') order by t.occurred_at, t.id), '{}')
      into v_move_at, v_move_code, v_move_stage
      from public.mechanic_job_status_transitions t
      left join public.job_statuses st
        on st.id = t.to_status_id and st.tenant_id = t.tenant_id
     where t.tenant_id = p_tenant_id
       and t.job_id = r.id
       and t.undoes_transition_id is null
       and t.occurred_at <= v_as_of
       and not exists (
         select 1
           from public.mechanic_job_status_transitions undo
          where undo.tenant_id = p_tenant_id
            and undo.undoes_transition_id = t.id);
    v_moves := coalesce(array_length(v_move_at, 1), 0);

    v_stage := r.status_stage;
    v_received := r.received;
    v_quote := case when r.quote >= r.received and r.quote <= v_as_of then r.quote end;
    v_approved := case when r.approved >= r.received and r.approved <= v_as_of then r.approved end;
    -- Un sí anterior al envío: el cliente decidió antes de que saliera el
    -- aviso, y el envío no parte la espera.
    if v_approved < v_quote then
      v_quote := null;
    end if;
    v_started := case when r.started >= r.received and r.started <= v_as_of then r.started end;
    v_start_source := case when r.start_source = 'comenzar_tarde' then 'inferido' else 'medido' end;
    v_ready := case when r.ready >= r.received and r.ready <= v_as_of then r.ready end;
    v_ready_source := 'medido';
    v_delivered := case when r.delivered >= r.received and r.delivered <= v_as_of then r.delivered end;

    -- Lista sin un estado que termina: la entrada a «Para retirar» (el retiro
    -- sin servicio). Sin cambios registrados, la hora del estado.
    if v_ready is null then
      for i in 1 .. v_moves loop
        if v_move_stage[i] = 'para_retirar' then
          v_ready := v_move_at[i];
          exit;
        end if;
      end loop;
    end if;
    if v_ready is null and v_stage = 'para_retirar' then
      v_ready := greatest(coalesce(r.status_at, v_received), v_received);
      v_ready_source := 'inferido';
    end if;
    if v_ready > v_delivered then
      v_ready := null;
    end if;

    -- Cerrado (entregado o cancelado): desde ahí no corre ningún tramo. Como
    -- isMechanicJobCurrentlyDelivered de la app, el estado en texto
    -- «Entregado» también cierra (trabajos de 2025 con el estado nuevo en
    -- «Terminado»).
    v_closed := coalesce(v_stage = 'cerrado', false)
             or r.legacy_status in ('ENTREGADO', 'CANCELADO')
             or (v_stage is null and v_delivered is not null);
    v_closed_at := null;
    if v_closed then
      for i in reverse v_moves .. 1 loop
        if v_move_stage[i] = 'cerrado' then
          v_closed_at := v_move_at[i];
          exit;
        end if;
      end loop;
      v_closed_at := coalesce(v_closed_at, v_delivered, r.status_at, v_received);
      v_end := greatest(least(v_closed_at, v_as_of), v_received);
    else
      v_end := v_as_of;
    end if;

    v_needs := r.workflow = 'quotation' or v_quote is not null or v_approved is not null;
    v_work := least(v_started, v_ready, v_delivered);
    v_plan := '[]'::jsonb;
    v_after := null;

    -- 1. Hasta la decisión del cliente.
    if v_needs then
      if v_quote is not null then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'respuesta', 'o', 'taller', 'f', v_received, 't', v_quote, 's', 'medido'));
        if v_approved is not null then
          v_plan := v_plan || jsonb_build_array(jsonb_build_object(
            'k', 'decision', 'o', 'cliente', 'f', v_quote, 't', v_approved, 's', 'medido'));
          v_after := v_approved;
        elsif v_work is not null and v_work >= v_quote then
          v_plan := v_plan || jsonb_build_array(jsonb_build_object(
            'k', 'sin_repartir', 'o', 'ambos', 'f', v_quote, 't', v_work, 's', 'medido'));
          v_after := v_work;
        else
          v_plan := v_plan || jsonb_build_array(jsonb_build_object(
            'k', 'con_cliente', 'o', 'cliente', 'f', v_quote, 't', v_end, 's', 'medido'));
        end if;
      elsif v_approved is not null then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'sin_repartir', 'o', 'ambos', 'f', v_received, 't', v_approved, 's', 'medido'));
        v_after := v_approved;
      elsif v_work is not null then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'sin_repartir', 'o', 'ambos', 'f', v_received, 't', v_work, 's', 'medido'));
        v_after := v_work;
      else
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', case when v_stage = 'recepcion' then 'por_diagnosticar' else 'por_enviar' end,
          'o', 'taller', 'f', v_received, 't', v_end, 's', 'medido'));
      end if;
    elsif v_work is null and not v_closed and coalesce(v_stage, '') = 'recepcion' then
      v_plan := v_plan || jsonb_build_array(jsonb_build_object(
        'k', 'por_diagnosticar', 'o', 'taller', 'f', v_received, 't', v_end, 's', 'medido'));
    else
      v_after := v_received;
    end if;

    -- 2. Del sí a «lista».
    if v_after is not null then
      v_work_from := null;
      v_work_source := 'medido';
      if v_started is not null and v_started >= v_after then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'cola', 'o', 'taller', 'f', v_after, 't', v_started, 's', 'medido'));
        v_work_from := v_started;
        v_work_source := v_start_source;
      elsif v_started is not null then
        -- Empezó antes del sí: el trabajo cuenta desde el sí.
        v_work_from := v_after;
      end if;
      if v_work_from is not null then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'en_curso', 'o', 'taller', 'f', v_work_from,
          't', coalesce(case when v_ready >= v_work_from then v_ready end,
                        case when v_delivered >= v_work_from then v_delivered end,
                        v_end),
          's', v_work_source));
      elsif v_ready is not null and v_ready >= v_after then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'en_taller', 'o', 'taller', 'f', v_after, 't', v_ready, 's', 'medido'));
      elsif v_delivered is not null or v_closed then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'en_taller', 'o', 'taller', 'f', v_after,
          't', coalesce(v_delivered, v_end), 's', 'medido'));
      else
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'cola', 'o', 'taller', 'f', v_after, 't', v_end, 's', 'medido'));
      end if;
    end if;

    -- 3. De «lista» a la entrega, con el retrabajo si se reabrió.
    if v_ready is not null then
      v_reopen := null;
      v_ready_again := null;
      for i in 1 .. v_moves loop
        if v_reopen is null then
          if v_move_at[i] > v_ready
             and v_move_stage[i] in ('recepcion', 'con_cliente', 'taller') then
            v_reopen := v_move_at[i];
          end if;
        elsif v_move_stage[i] = 'para_retirar' then
          v_ready_again := v_move_at[i];
          exit;
        end if;
      end loop;
      -- Abierto antes de «Para retirar» sin el cambio registrado: se reabrió
      -- cuando cambió su estado.
      if v_reopen is null and not v_closed
         and coalesce(v_stage, '') in ('recepcion', 'con_cliente', 'taller') then
        v_reopen := greatest(coalesce(r.status_at, v_ready), v_ready);
      end if;
      -- Lo que pasó después de entregada no se reparte aquí.
      if v_reopen > v_delivered then
        v_reopen := null;
        v_ready_again := null;
      end if;
      if v_reopen is null then
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'por_retirar', 'o', 'cliente', 'f', v_ready,
          't', coalesce(v_delivered, v_end), 's', v_ready_source));
      else
        v_plan := v_plan || jsonb_build_array(jsonb_build_object(
          'k', 'por_retirar', 'o', 'cliente', 'f', v_ready, 't', v_reopen, 's', v_ready_source));
        if v_ready_again is null then
          v_rework := case when v_stage = 'recepcion' then 'por_diagnosticar'
                           when v_stage = 'con_cliente' then 'con_cliente'
                           else 'en_curso' end;
          v_plan := v_plan || jsonb_build_array(jsonb_build_object(
            'k', v_rework, 'o', case when v_rework = 'con_cliente' then 'cliente' else 'taller' end,
            'f', v_reopen, 't', coalesce(v_delivered, v_end), 's', 'medido'));
        else
          v_plan := v_plan || jsonb_build_array(jsonb_build_object(
            'k', 'en_curso', 'o', 'taller', 'f', v_reopen, 't', v_ready_again, 's', 'medido'));
          v_plan := v_plan || jsonb_build_array(jsonb_build_object(
            'k', 'por_retirar', 'o', 'cliente', 'f', v_ready_again,
            't', coalesce(case when v_delivered >= v_ready_again then v_delivered end, v_end),
            's', 'medido'));
        end if;
      end if;
    end if;

    -- 4. Las pausas: de la entrada a «En pausa» o «Repuestos» a la salida.
    v_pause_from := '{}';
    v_pause_to := '{}';
    v_in_pause := false;
    for i in 1 .. v_moves loop
      if public.mechanic_job_status_pauses_internal(v_move_code[i]) then
        if not v_in_pause then
          v_pause_from := v_pause_from || v_move_at[i];
          v_in_pause := true;
        end if;
      elsif v_in_pause then
        v_pause_to := v_pause_to || v_move_at[i];
        v_in_pause := false;
      end if;
    end loop;
    if v_in_pause then
      v_pause_to := v_pause_to || v_end;
    end if;
    if v_moves = 0 and not v_closed
       and public.mechanic_job_status_pauses_internal(r.status_code) then
      v_pause_from := array[greatest(coalesce(r.status_at, v_received), v_received)];
      v_pause_to := array[v_end];
    end if;

    -- 5. En orden, sin cruces, con las pausas fuera de los tramos del taller.
    v_cursor := v_received;
    v_seq := 0;
    for v_seg in select value from jsonb_array_elements(v_plan)
    loop
      v_seg_kind := v_seg ->> 'k';
      v_seg_owner := v_seg ->> 'o';
      v_seg_from := greatest((v_seg ->> 'f')::timestamptz, v_cursor);
      v_seg_to := least((v_seg ->> 't')::timestamptz, v_end);
      v_seg_source := v_seg ->> 's';
      continue when v_seg_from is null or v_seg_to is null or v_seg_to <= v_seg_from;
      v_cursor := v_seg_to;

      if v_seg_kind in ('respuesta', 'por_diagnosticar', 'por_enviar', 'cola', 'en_curso', 'en_taller') then
        v_piece := v_seg_from;
        for k in 1 .. coalesce(array_length(v_pause_from, 1), 0) loop
          continue when v_pause_to[k] <= v_piece or v_pause_from[k] >= v_seg_to;
          if v_pause_from[k] > v_piece then
            v_seq := v_seq + 1;
            job_id := r.id; seq := v_seq; kind := v_seg_kind; owner := v_seg_owner;
            starts_at := v_piece; ends_at := v_pause_from[k];
            ongoing := false; source := v_seg_source;
            return next;
          end if;
          v_seq := v_seq + 1;
          job_id := r.id; seq := v_seq; kind := 'pausa'; owner := 'taller';
          starts_at := greatest(v_pause_from[k], v_piece);
          ends_at := least(v_pause_to[k], v_seg_to);
          ongoing := not v_closed and ends_at >= v_end;
          source := 'medido';
          return next;
          v_piece := least(v_pause_to[k], v_seg_to);
        end loop;
        if v_piece < v_seg_to then
          v_seq := v_seq + 1;
          job_id := r.id; seq := v_seq; kind := v_seg_kind; owner := v_seg_owner;
          starts_at := v_piece; ends_at := v_seg_to;
          ongoing := not v_closed and v_seg_to >= v_end;
          source := v_seg_source;
          return next;
        end if;
      else
        v_seq := v_seq + 1;
        job_id := r.id; seq := v_seq; kind := v_seg_kind; owner := v_seg_owner;
        starts_at := v_seg_from; ends_at := v_seg_to;
        ongoing := not v_closed and v_seg_to >= v_end;
        source := v_seg_source;
        return next;
      end if;
    end loop;
  end loop;
end;
$function$;

comment on function public.mechanic_job_tramos_internal_v1(uuid, uuid[], timestamptz) is
  'Métricas del taller (20261210081853): los tramos de cada trabajo, de la recepción al cierre o a [p_as_of], desde los hitos de mechanic_job_milestones_internal_v1 y con las pausas aparte: respuesta, decision, con_cliente, sin_repartir, por_diagnosticar, por_enviar, cola, en_curso, en_taller, pausa, por_retirar. El tramo en curso (ongoing) es el de la celda «Etapa»; todos, el detalle.';

-- ---------------------------------------------------------------------------
-- 4. El detalle de un trabajo
-- ---------------------------------------------------------------------------

create or replace function public.workshop_job_stage_detail_internal_v1(
  p_tenant_id uuid,
  p_job_id uuid,
  p_as_of timestamptz default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_as_of timestamptz := coalesce(p_as_of, clock_timestamp());
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_m record;
  v_job record;
  v_open_dows integer[];
  v_opens timestamptz[];
  v_closes timestamptz[];
  v_before numeric[];
  v_segments jsonb;
  v_events jsonb;
  v_last timestamptz;
  v_current jsonb;
  v_needs boolean;
begin
  select m.* into v_m
    from public.mechanic_job_milestones_internal_v1(p_tenant_id, array[p_job_id]) m;
  if not found then
    return null;
  end if;

  select job.job_number, job.workflow_kind,
         status.code as status_code, status.name as status_name, status.stage as status_stage
    into v_job
    from public.mechanic_jobs job
    left join public.job_statuses status
      on status.id = job.status_id and status.tenant_id = job.tenant_id
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id;

  select coalesce(array_agg(distinct week.dow), '{}') into v_open_dows
    from public.workshop_week_hours_internal(p_tenant_id) week;

  select coalesce(array_agg(clock.opens_at order by clock.opens_at), '{}'),
         coalesce(array_agg(clock.closes_at order by clock.opens_at), '{}'),
         coalesce(array_agg(clock.before_seconds order by clock.opens_at), '{}')
    into v_opens, v_closes, v_before
    from public.workshop_open_clock_internal(p_tenant_id, v_m.received_at, v_as_of) clock;

  -- Los tramos, con sus horas de taller abierto y los días que el taller
  -- cerró en medio (un feriado de lunes a sábado).
  select coalesce(jsonb_agg(jsonb_build_object(
           'kind', t.kind,
           'owner', t.owner,
           'starts_at', t.starts_at,
           'ends_at', t.ends_at,
           'ongoing', t.ongoing,
           'source', t.source,
           'open_hours', round((public.workshop_open_position_internal(v_opens, v_closes, v_before, t.ends_at)
                                - public.workshop_open_position_internal(v_opens, v_closes, v_before, t.starts_at))
                               / 3600.0, 2),
           'closed_days', coalesce((
             select jsonb_agg(jsonb_build_object('day', calendar.day, 'name', calendar.name)
                              order by calendar.day)
               from public.workshop_calendar_days calendar
              where calendar.tenant_id = p_tenant_id
                and calendar.closed
                and calendar.day >= (t.starts_at at time zone v_zone)::date
                and calendar.day <= (t.ends_at at time zone v_zone)::date
                and extract(dow from calendar.day)::integer = any (v_open_dows)), '[]'::jsonb))
         order by t.seq), '[]'::jsonb),
         max(t.ends_at)
    into v_segments, v_last
    from public.mechanic_job_tramos_internal_v1(p_tenant_id, array[p_job_id], v_as_of) t;

  select value into v_current
    from jsonb_array_elements(v_segments)
   where (value ->> 'ongoing')::boolean
   limit 1;

  v_needs := v_job.workflow_kind = 'quotation' or v_m.quote_sent_at is not null
             or v_m.approved_at is not null;

  -- Los hitos, en orden. «Comenzar» va como marca: no es el inicio.
  select coalesce(jsonb_agg(e.item order by e.at, e.ord), '[]'::jsonb)
    into v_events
    from (
      select v_m.received_at as at, 1 as ord,
             jsonb_build_object('kind', 'recibida', 'at', v_m.received_at, 'source', 'medido') as item
      union all
      select v_m.queued_at, 2,
             jsonb_build_object('kind', 'comenzar', 'at', v_m.queued_at, 'source', 'marca',
               'late', coalesce(v_m.queued_late, false),
               'before_decision', v_needs
                 and (v_m.approved_at is null or v_m.queued_at < v_m.approved_at)
                 and (v_m.quote_sent_at is null or v_m.queued_at < v_m.quote_sent_at))
       where v_m.queued_at is not null and v_m.queued_at <= v_as_of
      union all
      select v_m.quote_sent_at, 3,
             jsonb_build_object('kind', 'presupuesto_enviado', 'at', v_m.quote_sent_at,
               'source', 'medido', 'channel', v_m.quote_sent_channel)
       where v_m.quote_sent_at is not null and v_m.quote_sent_at <= v_as_of
      union all
      select v_m.approved_at, 4,
             jsonb_build_object('kind', 'aprobado', 'at', v_m.approved_at,
               'source', 'medido', 'origin', v_m.approved_source, 'channel', v_m.approved_channel)
       where v_m.approved_at is not null and v_m.approved_at <= v_as_of
      union all
      select (segment.value ->> 'starts_at')::timestamptz, 5,
             jsonb_build_object('kind', 'pausa', 'at', segment.value -> 'starts_at', 'source', 'medido')
        from jsonb_array_elements(v_segments) as segment(value)
       where segment.value ->> 'kind' = 'pausa'
      union all
      select v_m.started_at, 6,
             jsonb_build_object('kind', 'inicio', 'at', v_m.started_at,
               'source', case when v_m.started_source = 'comenzar_tarde' then 'inferido' else 'medido' end,
               'origin', v_m.started_source)
       where v_m.started_at is not null and v_m.started_at <= v_as_of
      union all
      select (segment.value ->> 'starts_at')::timestamptz, 7,
             jsonb_build_object('kind', 'lista', 'at', segment.value -> 'starts_at',
               'source', segment.value ->> 'source',
               'in_batch', coalesce(v_m.ready_in_batch, false)
                           and (segment.value ->> 'starts_at')::timestamptz = v_m.ready_at)
        from jsonb_array_elements(v_segments) as segment(value)
       where segment.value ->> 'kind' = 'por_retirar'
      union all
      select (segment.value ->> 'starts_at')::timestamptz, 8,
             jsonb_build_object('kind', 'reabierta', 'at', segment.value -> 'starts_at', 'source', 'medido')
        from jsonb_array_elements(v_segments) with ordinality as segment(value, n)
       where segment.value ->> 'kind' <> 'por_retirar'
         and segment.n > 1
         and (v_segments -> (segment.n::integer - 2)) ->> 'kind' = 'por_retirar'
      union all
      select v_m.delivered_at, 9,
             jsonb_build_object('kind', 'entregada', 'at', v_m.delivered_at, 'source', 'medido')
       where v_m.delivered_at is not null and v_m.delivered_at <= v_as_of
      union all
      select v_last, 10,
             jsonb_build_object('kind', 'cerrada', 'at', v_last, 'source', 'medido')
       where coalesce(v_job.status_stage, '') = 'cerrado'
         and v_m.delivered_at is null
         and v_last is not null
    ) e
   where e.at is not null;

  return jsonb_build_object(
    'job_id', p_job_id,
    'job_number', v_job.job_number,
    'as_of', v_as_of,
    'open_until', (select v_closes[i] from generate_subscripts(v_opens, 1) i
                    where v_opens[i] <= v_as_of and v_closes[i] > v_as_of limit 1),
    'status_code', v_job.status_code,
    'status_name', v_job.status_name,
    'stage', v_job.status_stage,
    'received_at', v_m.received_at,
    'calendar_days', round(extract(epoch from
                       coalesce(case when coalesce(v_job.status_stage, '') = 'cerrado'
                                     then coalesce(v_m.delivered_at, v_last) end, v_as_of)
                       - v_m.received_at) / 86400.0, 2),
    'in_batch', coalesce(v_m.ready_in_batch, false),
    'delivered_without_ready', coalesce(v_m.delivered_without_ready, false),
    'current', v_current,
    'events', v_events,
    'segments', v_segments,
    'totals', jsonb_build_object(
      'taller', coalesce((select round(sum((value ->> 'open_hours')::numeric), 2)
                            from jsonb_array_elements(v_segments) where value ->> 'owner' = 'taller'), 0),
      'cliente', coalesce((select round(sum((value ->> 'open_hours')::numeric), 2)
                             from jsonb_array_elements(v_segments) where value ->> 'owner' = 'cliente'), 0),
      'ambos', coalesce((select round(sum((value ->> 'open_hours')::numeric), 2)
                           from jsonb_array_elements(v_segments) where value ->> 'owner' = 'ambos'), 0)));
end;
$function$;

comment on function public.workshop_job_stage_detail_internal_v1(uuid, uuid, timestamptz) is
  'Métricas del taller (20261210081853): el detalle de «Etapa» de un trabajo: sus hitos con hora y fuente, sus tramos con las horas de taller abierto y los días cerrados en medio, el tramo en curso y las horas del taller y del cliente.';

-- ---------------------------------------------------------------------------
-- 5. Los agregados de la sección
-- ---------------------------------------------------------------------------

create or replace function public.workshop_operation_metrics_internal_v1(
  p_tenant_id uuid,
  p_from date default null,
  p_to date default null,
  p_as_of timestamptz default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_as_of timestamptz := coalesce(p_as_of, clock_timestamp());
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date;
  v_registry timestamptz;
  v_from date;
  v_to date;
  v_lo timestamptz;
  v_hi timestamptz;
  v_clock_from timestamptz;
  v_opens timestamptz[];
  v_closes timestamptz[];
  v_before numeric[];
  v_day_hours numeric;
  v_result jsonb;
begin
  -- Cada cifra cuenta los trabajos reales cuyo hito final cae en la ventana
  -- (fechas del taller, [p_from, p_to]): un tramo, cuando termina; una
  -- entrega, cuando se entrega; un presupuesto, cuando sale. Lo interno va en
  -- horas de taller abierto; lo que vive el cliente, en días calendario.
  v_today := (v_as_of at time zone v_zone)::date;
  select min(t.occurred_at) into v_registry
    from public.mechanic_job_status_transitions t
   where t.tenant_id = p_tenant_id;
  v_from := coalesce(p_from, (v_registry at time zone v_zone)::date, v_today - 55);
  v_to := least(coalesce(p_to, v_today), v_today);
  if v_from > v_to then
    v_from := v_to;
  end if;
  v_lo := v_from::timestamp at time zone v_zone;
  v_hi := least((v_to + 1)::timestamp at time zone v_zone, v_as_of);

  select least(v_lo, min(job.arrival_date)) into v_clock_from
    from public.mechanic_jobs job
   where job.tenant_id = p_tenant_id
     and job.deleted_at is null;
  select coalesce(array_agg(clock.opens_at order by clock.opens_at), '{}'),
         coalesce(array_agg(clock.closes_at order by clock.opens_at), '{}'),
         coalesce(array_agg(clock.before_seconds order by clock.opens_at), '{}')
    into v_opens, v_closes, v_before
    from public.workshop_open_clock_internal(p_tenant_id, coalesce(v_clock_from, v_lo), v_as_of) clock;

  -- Un día de taller: lo que abre un día de semana, lo más común (8,5 h).
  select mode() within group (order by round(extract(epoch from week.closes - week.opens) / 3600.0, 2))
    into v_day_hours
    from public.workshop_week_hours_internal(p_tenant_id) week
   where week.dow between 1 and 5;
  v_day_hours := coalesce(v_day_hours, 8);

  with m as materialized (
    select ms.*, job.workflow_kind, job.quotation_status, job.actual_labor_hours,
           status.stage as status_stage,
           (job.workflow_kind = 'quotation' or ms.quote_sent_at is not null
              or ms.approved_at is not null) as needs
      from public.mechanic_job_milestones_internal_v1(p_tenant_id) ms
      join public.mechanic_jobs job
        on job.id = ms.job_id and job.tenant_id = p_tenant_id
      left join public.job_statuses status
        on status.id = job.status_id and status.tenant_id = job.tenant_id
     where not ms.is_test_fixture
       and ms.received_at is not null
  ), h as materialized (
    select m.*,
           public.workshop_open_position_internal(v_opens, v_closes, v_before, m.received_at) as p_received,
           public.workshop_open_position_internal(v_opens, v_closes, v_before, m.quote_sent_at) as p_quote,
           public.workshop_open_position_internal(v_opens, v_closes, v_before, m.approved_at) as p_approved,
           public.workshop_open_position_internal(v_opens, v_closes, v_before, m.started_at) as p_started,
           public.workshop_open_position_internal(v_opens, v_closes, v_before, m.ready_at) as p_ready,
           public.workshop_open_position_internal(v_opens, v_closes, v_before, m.delivered_at) as p_delivered
      from m
  ), path as (
    -- El camino de una bici: cada tramo medido entre dos hitos, cuando
    -- termina en la ventana.
    select 'respuesta' as key, (h.p_quote - h.p_received) / 3600.0 as hours
      from h
     where h.quote_sent_at >= h.received_at
       and h.quote_sent_at >= v_lo and h.quote_sent_at < v_hi
    union all
    select 'decision', (h.p_approved - h.p_quote) / 3600.0
      from h
     where h.approved_at >= h.quote_sent_at
       and h.approved_at >= v_lo and h.approved_at < v_hi
    union all
    select 'cola', (h.p_started - case when h.needs then h.p_approved else h.p_received end) / 3600.0
      from h
     where h.started_source = 'en_curso'
       and h.started_at >= v_lo and h.started_at < v_hi
       and h.started_at >= case when h.needs then h.approved_at else h.received_at end
    union all
    select 'paso', (h.p_ready - h.p_started) / 3600.0
      from h
     where h.started_source = 'en_curso'
       and h.ready_at >= h.started_at
       and h.ready_at >= v_lo and h.ready_at < v_hi
    union all
    select 'retiro', (h.p_delivered - h.p_ready) / 3600.0
      from h
     where h.delivered_at >= h.ready_at
       and h.delivered_at >= v_lo and h.delivered_at < v_hi
    union all
    select 'lista', (h.p_ready - h.p_received) / 3600.0
      from h
     where h.ready_at >= h.received_at
       and h.ready_at >= v_lo and h.ready_at < v_hi
  ), weeks as (
    select week_start::date as week_start
      from generate_series(date_trunc('week', v_from::timestamp),
                           date_trunc('week', v_to::timestamp),
                           interval '7 days') as week_start
  ), quotes as (
    select date_trunc('week', (h.quote_sent_at at time zone v_zone))::date as week_start,
           h.received_at, h.quote_sent_at,
           (h.approved_at is not null or h.started_at is not null or h.ready_at is not null
              or h.delivered_at is not null
              or coalesce(h.quotation_status, '') = 'approved') as approved,
           (coalesce(h.status_stage, '') = 'cerrado'
              or coalesce(h.quotation_status, '') in ('rejected', 'expired')) as closed
      from h
     where h.quote_sent_at >= h.received_at
       and h.quote_sent_at >= v_lo and h.quote_sent_at < v_hi
  )
  select jsonb_build_object(
    'as_of', v_as_of,
    'zone', v_zone,
    'from', v_from,
    'to', v_to,
    'registry_since', (v_registry at time zone v_zone)::date,
    -- Desde cuándo el aviso guarda su envío: el primero que salió, de
    -- cualquier trabajo.
    'quotes_since', (select min((notice.sent_at at time zone v_zone)::date)
                       from public.workshop_customer_notices notice
                      where notice.tenant_id = p_tenant_id
                        and notice.kind = 'quote_ready'
                        and notice.state = 'sent'),
    'day_hours', v_day_hours,
    'week_hours', coalesce((
      select jsonb_agg(jsonb_build_object('dow', week.dow, 'opens', week.opens, 'closes', week.closes)
                       order by week.dow, week.opens)
        from public.workshop_week_hours_internal(p_tenant_id) week), '[]'::jsonb),
    'path', coalesce((
      select jsonb_object_agg(s.key, jsonb_build_object(
               'n', s.n, 'median', round(s.q[2]::numeric, 2),
               'p25', round(s.q[1]::numeric, 2), 'p75', round(s.q[3]::numeric, 2)))
        from (select path.key, count(*) as n,
                     percentile_cont(array[0.25, 0.5, 0.75]) within group (order by path.hours) as q
                from path group by path.key) s), '{}'::jsonb),
    'lead', (
      select jsonb_build_object(
               'n', count(*),
               'median_open_hours', round((percentile_cont(0.5) within group (
                 order by (h.p_ready - h.p_received) / 3600.0))::numeric, 2),
               'median_days', round((percentile_cont(0.5) within group (
                 order by extract(epoch from h.ready_at - h.received_at) / 86400.0))::numeric, 2))
        from h
       where h.ready_at >= h.received_at
         and h.ready_at >= v_lo and h.ready_at < v_hi),
    'deliveries', (
      select jsonb_build_object(
               'weeks', coalesce(jsonb_agg(jsonb_build_object(
                          'week', w.week_start, 'count', w.n, 'partial', w.partial)
                        order by w.week_start), '[]'::jsonb),
               'complete_weeks', count(*) filter (where not w.partial),
               'average', round(avg(w.n) filter (where not w.partial), 2))
        from (select weeks.week_start,
                     (select count(*) from h
                       where h.delivered_at >= v_lo and h.delivered_at < v_hi
                         and date_trunc('week', (h.delivered_at at time zone v_zone))::date = weeks.week_start) as n,
                     (weeks.week_start < v_from or weeks.week_start + 6 > v_to
                        or weeks.week_start + 7 > v_today) as partial
                from weeks) w),
    'stay', (
      select jsonb_build_object(
               'n', count(*),
               'median_days', round((percentile_cont(0.5) within group (order by s.days))::numeric, 2),
               'p90_days', round((percentile_cont(0.9) within group (order by s.days))::numeric, 2),
               'bins', jsonb_build_array(
                 jsonb_build_object('key', 'lt1', 'count', count(*) filter (where s.days < 1)),
                 jsonb_build_object('key', '1', 'count', count(*) filter (where s.days >= 1 and s.days < 2)),
                 jsonb_build_object('key', '2_3', 'count', count(*) filter (where s.days >= 2 and s.days < 4)),
                 jsonb_build_object('key', '4_7', 'count', count(*) filter (where s.days >= 4 and s.days < 8)),
                 jsonb_build_object('key', '8_14', 'count', count(*) filter (where s.days >= 8 and s.days < 15)),
                 jsonb_build_object('key', '15_30', 'count', count(*) filter (where s.days >= 15 and s.days < 31)),
                 jsonb_build_object('key', '31', 'count', count(*) filter (where s.days >= 31))))
        from (select extract(epoch from h.delivered_at - h.received_at) / 86400.0 as days
                from h
               where h.delivered_at >= h.received_at
                 and h.delivered_at >= v_lo and h.delivered_at < v_hi) s),
    'quotes', (
      select jsonb_build_object(
               'sent', (select count(*) from quotes),
               'approved', (select count(*) from quotes where quotes.approved),
               'rejected', (select count(*) from quotes where not quotes.approved and quotes.closed),
               'waiting', (select count(*) from quotes where not quotes.approved and not quotes.closed),
               'weeks', coalesce(jsonb_agg(jsonb_build_object(
                          'week', w.week_start, 'sent', w.sent, 'approved', w.approved,
                          'partial', w.partial)
                        order by w.week_start), '[]'::jsonb))
        from (select weeks.week_start,
                     (select count(*) from quotes where quotes.week_start = weeks.week_start) as sent,
                     (select count(*) from quotes where quotes.week_start = weeks.week_start
                                                    and quotes.approved) as approved,
                     (weeks.week_start < v_from or weeks.week_start + 6 > v_to
                        or weeks.week_start + 7 > v_today) as partial
                from weeks
               where weeks.week_start >= date_trunc('week',
                       (select min(h.quote_sent_at at time zone v_zone) from h))::date) w),
    'quote_response', (
      select jsonb_build_object(
               'n', count(*),
               'median', round((percentile_cont(0.5) within group (order by r.hours))::numeric, 2),
               'same_day', count(*) filter (where r.same_day),
               'bins', jsonb_build_array(
                 jsonb_build_object('key', 'le1h', 'count', count(*) filter (where r.hours <= 1)),
                 jsonb_build_object('key', 'le1d', 'count', count(*) filter (where r.hours > 1 and r.hours <= v_day_hours)),
                 jsonb_build_object('key', 'le3d', 'count', count(*) filter (where r.hours > v_day_hours and r.hours <= 3 * v_day_hours)),
                 jsonb_build_object('key', 'gt3d', 'count', count(*) filter (where r.hours > 3 * v_day_hours))))
        from (select (h.p_quote - h.p_received) / 3600.0 as hours,
                     (h.quote_sent_at at time zone v_zone)::date
                       = (h.received_at at time zone v_zone)::date as same_day
                from h
               where h.quote_sent_at >= h.received_at
                 and h.quote_sent_at >= v_lo and h.quote_sent_at < v_hi) r),
    'coverage', jsonb_build_object(
      'received', (select count(*) from h where h.received_at >= v_lo and h.received_at < v_hi),
      'quotes_sent', (select count(*) from h
                       where h.quote_sent_at >= h.received_at
                         and h.quote_sent_at >= v_lo and h.quote_sent_at < v_hi),
      'approvals', (
        select jsonb_build_object(
                 'total', count(*),
                 'known', count(*) filter (where h.approved_at is not null),
                 'with_channel', count(*) filter (where h.approved_source = 'aprobacion'),
                 'stamps', count(*) filter (where h.approved_at is null))
          from h
         where coalesce(h.approved_at, h.legacy_approved_at) >= v_lo
           and coalesce(h.approved_at, h.legacy_approved_at) < v_hi),
      'start', (
        select jsonb_build_object(
                 'ready', count(*),
                 'measured', count(*) filter (where h.started_source = 'en_curso'),
                 'estimated', count(*) filter (where h.started_source = 'comenzar_tarde'),
                 'invented', count(*) filter (where h.legacy_start_invented))
          from h
         where h.ready_at >= v_lo and h.ready_at < v_hi),
      'ready', (
        select jsonb_build_object(
                 'delivered', (select count(*) from h
                                where h.delivered_at >= v_lo and h.delivered_at < v_hi),
                 'delivered_with_ready', (select count(*) from h
                                           where h.delivered_at >= v_lo and h.delivered_at < v_hi
                                             and not coalesce(h.delivered_without_ready, false)),
                 'ready', count(*),
                 'in_batch', count(*) filter (where h.ready_in_batch))
          from h
         where h.ready_at >= v_lo and h.ready_at < v_hi),
      'labor_hours', (select count(*) from h
                       where h.delivered_at >= v_lo and h.delivered_at < v_hi
                         and coalesce(h.actual_labor_hours, 0) > 0))
  ) into v_result;

  return v_result;
end;
$function$;

comment on function public.workshop_operation_metrics_internal_v1(uuid, date, date, timestamptz) is
  'Métricas del taller (20261210081853): los agregados de la sección en una pasada, sin trabajos de prueba: el camino de una bici (mediana y mitad central de cada tramo en horas de taller abierto), entregas por semana, estadía, presupuestos por semana (de los enviados cada semana, cuántos se aprobaron), tiempo hasta enviar el presupuesto y de dónde sale cada hito. Cuenta cada cifra cuando su hito final cae en [p_from, p_to].';

-- ---------------------------------------------------------------------------
-- 6. Lo que llama la app
-- ---------------------------------------------------------------------------

create or replace function public.workshop_job_tramos_v1(p_job_ids uuid[] default null)
returns table (
  job_id uuid,
  kind text,
  owner text,
  since timestamptz,
  open_hours numeric,
  source text,
  as_of timestamptz,
  open_until timestamptz
)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
#variable_conflict use_column
declare
  v_tenant uuid := public.user_tenant_id();
  v_as_of timestamptz := clock_timestamp();
  v_ids uuid[];
  v_job uuid[];
  v_kind text[];
  v_owner text[];
  v_since timestamptz[];
  v_source text[];
  v_opens timestamptz[];
  v_closes timestamptz[];
  v_before numeric[];
  v_open_until timestamptz;
  v_now numeric;
begin
  -- El tramo en curso de cada trabajo abierto del taller de quien llama, para
  -- la celda «Etapa» y la tarjeta del teléfono. Sin [p_job_ids], todos los
  -- abiertos. Un cerrado no tiene tramo. [open_until] es el cierre del turno
  -- abierto en curso: hasta esa hora las horas crecen con el reloj.
  if auth.role() is distinct from 'authenticated' or v_tenant is null then
    raise exception 'Se requiere una sesión de empleado del taller'
      using errcode = '42501';
  end if;
  if coalesce(cardinality(p_job_ids), 0) > 500 then
    raise exception 'Se piden hasta 500 trabajos a la vez'
      using errcode = '22023';
  end if;

  select coalesce(array_agg(job.id), '{}')
    into v_ids
    from public.mechanic_jobs job
    left join public.job_statuses status
      on status.id = job.status_id and status.tenant_id = job.tenant_id
   where job.tenant_id = v_tenant
     and job.deleted_at is null
     and (p_job_ids is null or job.id = any (p_job_ids))
     and coalesce(status.stage, '') <> 'cerrado'
     and upper(btrim(coalesce(job.status, ''))) not in ('ENTREGADO', 'CANCELADO');
  if cardinality(v_ids) = 0 then
    return;
  end if;

  select coalesce(array_agg(t.job_id order by t.job_id), '{}'),
         coalesce(array_agg(t.kind order by t.job_id), '{}'),
         coalesce(array_agg(t.owner order by t.job_id), '{}'),
         coalesce(array_agg(t.starts_at order by t.job_id), '{}'),
         coalesce(array_agg(t.source order by t.job_id), '{}')
    into v_job, v_kind, v_owner, v_since, v_source
    from public.mechanic_job_tramos_internal_v1(v_tenant, v_ids, v_as_of) t
   where t.ongoing;
  if cardinality(v_job) = 0 then
    return;
  end if;

  select coalesce(array_agg(clock.opens_at order by clock.opens_at), '{}'),
         coalesce(array_agg(clock.closes_at order by clock.opens_at), '{}'),
         coalesce(array_agg(clock.before_seconds order by clock.opens_at), '{}')
    into v_opens, v_closes, v_before
    from public.workshop_open_clock_internal(
           v_tenant, (select min(x) from unnest(v_since) x), v_as_of) clock;

  select v_closes[i] into v_open_until
    from generate_subscripts(v_opens, 1) i
   where v_opens[i] <= v_as_of and v_closes[i] > v_as_of
   limit 1;
  v_now := public.workshop_open_position_internal(v_opens, v_closes, v_before, v_as_of);

  return query
  select u.job_id, u.kind, u.owner, u.since,
         round((v_now - public.workshop_open_position_internal(v_opens, v_closes, v_before, u.since))
               / 3600.0, 2),
         u.source, v_as_of, v_open_until
    from unnest(v_job, v_kind, v_owner, v_since, v_source) as u(job_id, kind, owner, since, source);
end;
$function$;

comment on function public.workshop_job_tramos_v1(uuid[]) is
  'Métricas del taller (20261210081853): el tramo en curso de cada trabajo abierto del taller de quien llama, con sus horas de taller abierto, para la celda «Etapa» y la tarjeta del teléfono. Sin ids, todos los abiertos (R-04: el tablero ya no pide los tiempos de todos los trabajos).';

create or replace function public.workshop_job_stage_detail_v1(p_job_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  -- El detalle de «Etapa» de un trabajo del taller de quien llama.
  if auth.role() is distinct from 'authenticated' or v_tenant is null then
    raise exception 'Se requiere una sesión de empleado del taller'
      using errcode = '42501';
  end if;
  return public.workshop_job_stage_detail_internal_v1(v_tenant, p_job_id, clock_timestamp());
end;
$function$;

comment on function public.workshop_job_stage_detail_v1(uuid) is
  'Métricas del taller (20261210081853): el detalle de «Etapa» de un trabajo del taller de quien llama: hitos con hora y fuente, tramos con horas de taller abierto, el tramo en curso y las horas del taller y del cliente.';

create or replace function public.workshop_operation_metrics_v1(
  p_from date default null,
  p_to date default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  -- La sección «Métricas del taller» del taller de quien llama. Sin
  -- [p_from], desde que el taller registra cada cambio de estado.
  if auth.role() is distinct from 'authenticated' or v_tenant is null then
    raise exception 'Se requiere una sesión de empleado del taller'
      using errcode = '42501';
  end if;
  return public.workshop_operation_metrics_internal_v1(v_tenant, p_from, p_to, clock_timestamp());
end;
$function$;

comment on function public.workshop_operation_metrics_v1(date, date) is
  'Métricas del taller (20261210081853): los agregados de la sección «Métricas del taller» del taller de quien llama, sin plata ni trabajos de prueba.';

-- ---------------------------------------------------------------------------
-- 7. Quién las llama
-- ---------------------------------------------------------------------------

revoke all on function public.mechanic_job_status_pauses_internal(text)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_open_clock_internal(uuid, timestamptz, timestamptz)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_open_position_internal(timestamptz[], timestamptz[], numeric[], timestamptz)
  from public, anon, authenticated, service_role;
revoke all on function public.mechanic_job_tramos_internal_v1(uuid, uuid[], timestamptz)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_job_stage_detail_internal_v1(uuid, uuid, timestamptz)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_operation_metrics_internal_v1(uuid, date, date, timestamptz)
  from public, anon, authenticated, service_role;

revoke all on function public.workshop_job_tramos_v1(uuid[])
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_job_stage_detail_v1(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_operation_metrics_v1(date, date)
  from public, anon, authenticated, service_role;
grant execute on function public.workshop_job_tramos_v1(uuid[]) to authenticated;
grant execute on function public.workshop_job_stage_detail_v1(uuid) to authenticated;
grant execute on function public.workshop_operation_metrics_v1(date, date) to authenticated;

commit;
