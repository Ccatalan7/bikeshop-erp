-- B4.2, segunda parte, del plan del ciclo del trabajo
-- (docs/architecture/ciclo-del-trabajo-por-etapas.md): el motivo en un toque
-- al volver, «Deshacer» por unos minutos y el aviso al reabrir.
--
-- Cada cambio de estado puede llevar su motivo (volver atrás entre etapas,
-- cancelar o reabrir lo piden, B4.1) y una vuelta puede deshacer el cambio
-- recién hecho. Los dos quedan en la misma fila del registro
-- (mechanic_job_status_transitions), sin tocar el comando de siempre:
-- transition_mechanic_job_status_v2 los deja en la sesión de la transacción
-- (vinabike.job_status_*) y llama a transition_mechanic_job_status; el
-- disparador que congela la etapa los copia a la fila que escribe el registro.
-- Una app vieja sigue llamando a la primera versión, sin motivo.
--
-- Nunca frena:
--   - el motivo no es obligatorio en la base: la app lo pide en un toque sólo
--     con la regla encendida (company_settings.job_stage_rules_mode = on), y
--     un cambio sin motivo pasa igual y queda con needs_reason para revisar;
--   - deshacer es volver al estado anterior por el mismo comando, sin
--     motivo y sin contar como vuelta atrás; si ya pasó otro cambio o más de
--     diez minutos, se dice que ya no se puede y se cambia el estado como
--     siempre.
--
-- Con la regla encendida, reabrir algo cerrado deja un aviso en
-- erp_notifications (uno por cambio) para que el dueño lo vea.

alter table public.mechanic_job_status_transitions
  add column if not exists reason_code text,
  add column if not exists reason_note text,
  add column if not exists undoes_transition_id uuid;

comment on column public.mechanic_job_status_transitions.reason_code is
  'Motivo del cambio: trabajo_pendiente, pedido_cliente, reclamo, no_aprobo, duplicado, error u otro. Null = sin motivo.';
comment on column public.mechanic_job_status_transitions.reason_note is
  'Nota del motivo, hasta 500 caracteres.';
comment on column public.mechanic_job_status_transitions.undoes_transition_id is
  'Este cambio deshace aquel (minutos después, sin motivo). No cuenta como vuelta atrás.';

-- El disparador de B4.1, ahora también con el motivo y el deshacer.
create or replace function public.mechanic_job_status_transitions_freeze_stage()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_from_stage text;
  v_to_code text;
  v_to_stage text;
  v_undo_of text;
begin
  begin
    if new.from_stage is null and new.from_status_id is not null then
      select status.stage
        into v_from_stage
        from public.job_statuses status
       where status.id = new.from_status_id
         and status.tenant_id = new.tenant_id;
      new.from_stage := v_from_stage;
    end if;

    if new.to_status_id is not null then
      select status.code, status.stage
        into v_to_code, v_to_stage
        from public.job_statuses status
       where status.id = new.to_status_id
         and status.tenant_id = new.tenant_id;
      if new.to_stage is null then
        new.to_stage := v_to_stage;
      end if;
    end if;

    if new.move_kind is null then
      new.move_kind := case
        when new.from_status_id is null then 'inicio'
        else public.job_stage_move_kind(new.from_stage, new.to_stage, v_to_code)
      end;
    end if;

    if new.stage_rules_mode is null then
      new.stage_rules_mode := public.job_stage_rules_mode(new.tenant_id);
    end if;

    if new.reason_code is null then
      new.reason_code := nullif(current_setting('vinabike.job_status_reason_code', true), '');
    end if;
    if new.reason_note is null then
      new.reason_note := nullif(current_setting('vinabike.job_status_reason_note', true), '');
    end if;
    if new.undoes_transition_id is null then
      v_undo_of := nullif(current_setting('vinabike.job_status_undo_of', true), '');
      if v_undo_of is not null then
        new.undoes_transition_id := v_undo_of::uuid;
      end if;
    end if;

    new.needs_reason := (
      coalesce(new.needs_reason, false)
      or coalesce(new.move_kind in ('atras', 'cancelacion', 'reapertura'), false)
    ) and new.undoes_transition_id is null;
  exception when others then
    -- Un cambio de estado nunca se frena por esto: la fila queda como esté.
    new.needs_reason := coalesce(new.needs_reason, false);
  end;
  return new;
end;
$$;

revoke all on function public.mechanic_job_status_transitions_freeze_stage()
  from public, anon, authenticated;

-- El aviso al reabrir, con la regla encendida. Nunca falla.
create or replace function public.mechanic_job_status_transitions_notify_reopen()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job_number text;
  v_from_name text;
  v_to_name text;
begin
  if new.move_kind is distinct from 'reapertura'
     or new.stage_rules_mode is distinct from 'on' then
    return null;
  end if;
  begin
    select job.job_number into v_job_number
      from public.mechanic_jobs job
     where job.id = new.job_id
       and job.tenant_id = new.tenant_id;
    select status.name into v_from_name
      from public.job_statuses status
     where status.id = new.from_status_id
       and status.tenant_id = new.tenant_id;
    select status.name into v_to_name
      from public.job_statuses status
     where status.id = new.to_status_id
       and status.tenant_id = new.tenant_id;

    insert into public.erp_notifications (
      tenant_id, type, title, body, route, entity_type, entity_id,
      severity, data, occurred_at
    ) values (
      new.tenant_id,
      'mechanic_job_reopened',
      'Trabajo reabierto',
      coalesce(nullif(v_job_number, ''), 'Trabajo')
        || ' · ' || coalesce(v_from_name, new.from_status, '—')
        || ' → ' || coalesce(v_to_name, new.to_status, '—'),
      '/taller/pegas?job=' || new.job_id::text,
      'mechanic_job_status_transition',
      new.id,
      'warning',
      jsonb_strip_nulls(jsonb_build_object(
        'job_id', new.job_id,
        'job_number', v_job_number,
        'reason_code', new.reason_code,
        'reason_note', new.reason_note,
        'actor_name', public.erp_actor_display_name(new.actor_user_id, new.tenant_id)
      )),
      new.occurred_at
    )
    on conflict (tenant_id, type, entity_type, entity_id) do nothing;
  exception when others then
    null;
  end;
  return null;
end;
$$;

revoke all on function public.mechanic_job_status_transitions_notify_reopen()
  from public, anon, authenticated;

drop trigger if exists trg_mechanic_job_status_transitions_notify_reopen
  on public.mechanic_job_status_transitions;
create trigger trg_mechanic_job_status_transitions_notify_reopen
  after insert on public.mechanic_job_status_transitions
  for each row execute function public.mechanic_job_status_transitions_notify_reopen();

-- El mismo comando, con motivo o deshaciendo el cambio recién hecho.
create or replace function public.transition_mechanic_job_status_v2(
  p_job_id uuid,
  p_status_id uuid,
  p_operation_key text,
  p_reason_code text default null,
  p_reason_note text default null,
  p_undoes_transition_id uuid default null
)
returns jsonb
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_reason_code text := nullif(btrim(coalesce(p_reason_code, '')), '');
  v_reason_note text := nullif(left(btrim(coalesce(p_reason_note, '')), 500), '');
  v_undo public.mechanic_job_status_transitions%rowtype;
  v_latest_id uuid;
  v_response jsonb;
  v_transition_id uuid;
begin
  if v_reason_code is not null and v_reason_code not in (
    'trabajo_pendiente', 'pedido_cliente', 'reclamo', 'no_aprobo',
    'duplicado', 'error', 'otro'
  ) then
    raise exception 'job_status_reason_invalid' using errcode = '22023';
  end if;

  if p_undoes_transition_id is not null then
    select t.* into v_undo
      from public.mechanic_job_status_transitions t
     where t.id = p_undoes_transition_id
       and t.tenant_id = v_tenant_id
       and t.job_id = p_job_id;
    select t.id into v_latest_id
      from public.mechanic_job_status_transitions t
     where t.tenant_id = v_tenant_id
       and t.job_id = p_job_id
     order by t.occurred_at desc, t.created_at desc
     limit 1;
    if v_undo.id is null
       or v_undo.id is distinct from v_latest_id
       or v_undo.from_status_id is distinct from p_status_id
       or v_undo.occurred_at < clock_timestamp() - interval '10 minutes' then
      raise exception 'job_status_undo_expired'
        using errcode = 'P0001',
              hint = 'Ya pasó otro cambio o más de diez minutos.';
    end if;
  end if;

  perform set_config('vinabike.job_status_reason_code', coalesce(v_reason_code, ''), true);
  perform set_config('vinabike.job_status_reason_note', coalesce(v_reason_note, ''), true);
  perform set_config('vinabike.job_status_undo_of', coalesce(p_undoes_transition_id::text, ''), true);
  begin
    v_response := public.transition_mechanic_job_status(p_job_id, p_status_id, p_operation_key);
  exception when others then
    perform set_config('vinabike.job_status_reason_code', '', true);
    perform set_config('vinabike.job_status_reason_note', '', true);
    perform set_config('vinabike.job_status_undo_of', '', true);
    raise;
  end;
  perform set_config('vinabike.job_status_reason_code', '', true);
  perform set_config('vinabike.job_status_reason_note', '', true);
  perform set_config('vinabike.job_status_undo_of', '', true);

  -- La fila del registro de este cambio, para poder deshacerlo: la última
  -- del trabajo hacia ese estado, de los últimos diez minutos (también si
  -- la respuesta es la repetición de una llave ya aplicada).
  select t.id into v_transition_id
    from public.mechanic_job_status_transitions t
   where t.tenant_id = v_tenant_id
     and t.job_id = p_job_id
     and t.to_status_id = p_status_id
     and t.occurred_at > clock_timestamp() - interval '10 minutes'
   order by t.occurred_at desc, t.created_at desc
   limit 1;

  return v_response || jsonb_build_object('transition_id', v_transition_id);
end;
$$;

revoke all on function public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid)
  from public, anon;
grant execute on function public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid)
  to authenticated;

-- La vista suma el motivo y el deshacer al final (mismas columnas antes).
create or replace view public.mechanic_job_stage_moves
with (security_invoker = true)
as
select
  t.id,
  t.tenant_id,
  t.job_id,
  t.occurred_at,
  t.actor_user_id,
  t.from_status_id,
  fs.code as from_code,
  fs.name as from_name,
  coalesce(t.from_stage, fs.stage) as from_stage,
  t.to_status_id,
  ts.code as to_code,
  ts.name as to_name,
  coalesce(t.to_stage, ts.stage) as to_stage,
  coalesce(
    t.move_kind,
    case
      when t.from_status_id is null then 'inicio'
      else public.job_stage_move_kind(fs.stage, ts.stage, ts.code)
    end
  ) as move_kind,
  t.needs_reason,
  t.stage_rules_mode,
  t.reason_code,
  t.reason_note,
  t.undoes_transition_id
from public.mechanic_job_status_transitions t
left join public.job_statuses fs
  on fs.id = t.from_status_id and fs.tenant_id = t.tenant_id
left join public.job_statuses ts
  on ts.id = t.to_status_id and ts.tenant_id = t.tenant_id;

revoke all on public.mechanic_job_stage_moves from anon;
grant select on public.mechanic_job_stage_moves to authenticated;
