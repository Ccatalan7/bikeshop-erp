-- B4.1 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- el registro de cambios de estado congela la etapa de cada cambio, y las
-- reglas de las etapas parten en sombra, con interruptor.
--
-- Hasta hoy la etapa de un cambio salía de job_statuses al leer: si un
-- estado cambiaba de etapa, la historia cambiaba con él. Desde aquí cada fila
-- de mechanic_job_status_transitions guarda su etapa de origen y destino, su
-- clase (inicio, libre, adelante, atras, cancelacion, reapertura, sin_etapa),
-- si la regla pide un motivo (volver atrás entre etapas, cancelar o reabrir
-- algo cerrado, como en el lienzo: 43 en los 90 días al 2026-12-06) y el
-- modo de las reglas en ese momento.
--
-- El interruptor es company_settings.job_stage_rules_mode, por taller:
--   - off: no hay regla;
--   - shadow (sin fila, el de partida): nada se muestra; la fila anota lo que
--     la regla habría pedido y se lee cada semana (revisión semanal de
--     docs/development/AGENT_ROOT_FIX_PLAN.md);
--   - on (B4.2): la app pide el motivo en un toque después del cambio, sin
--     frenarlo nunca.
-- Se cambia con job_stage_rules_set_mode_v1, sin publicar la app.
--
-- Nunca frena: el disparador que congela la etapa no falla. Si algo sale
-- mal, la fila queda sin etapa y el cambio de estado pasa igual. Una fila
-- que ya trae su etapa (una restauración) la conserva.
--
-- Las filas anteriores se rellenan con la etapa de sus estados al
-- 2026-12-07 (la que ya les daba la vista) y sin modo: la regla no existía.

alter table public.mechanic_job_status_transitions
  add column if not exists from_stage text,
  add column if not exists to_stage text,
  add column if not exists move_kind text,
  add column if not exists stage_rules_mode text,
  add column if not exists needs_reason boolean not null default false;

comment on column public.mechanic_job_status_transitions.from_stage is
  'Etapa del estado de origen el día del cambio (recepcion, con_cliente, taller, para_retirar, cerrado). Null = sin etapa.';
comment on column public.mechanic_job_status_transitions.to_stage is
  'Etapa del estado de destino el día del cambio. Null = sin etapa.';
comment on column public.mechanic_job_status_transitions.move_kind is
  'Clase del cambio el día que pasó: inicio, libre, adelante, atras, cancelacion, reapertura o sin_etapa.';
comment on column public.mechanic_job_status_transitions.stage_rules_mode is
  'Modo de las reglas de las etapas cuando pasó: off, shadow u on. Null = antes de B4.1.';
comment on column public.mechanic_job_status_transitions.needs_reason is
  'La regla de las etapas pide un motivo: volver atrás entre etapas, cancelar o reabrir algo cerrado. En sombra sólo se anota.';

-- El modo de las reglas de un taller. Sin fila o con un valor raro: sombra.
create or replace function public.job_stage_rules_mode(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case
    when setting.value in ('off', 'shadow', 'on') then setting.value
    else 'shadow'
  end
  from (select 1) as one
  left join public.company_settings setting
    on setting.tenant_id = p_tenant_id
   and setting.key = 'job_stage_rules_mode'
  limit 1
$$;

comment on function public.job_stage_rules_mode(uuid) is
  'Interruptor de las reglas de las etapas (B4.1): off, shadow u on, desde company_settings.job_stage_rules_mode. Sin fila: shadow.';

revoke all on function public.job_stage_rules_mode(uuid)
  from public, anon, authenticated;

-- Lo que lee la app: el modo del taller de la sesión.
create or replace function public.job_stage_rules_mode_v1()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.job_stage_rules_mode(public.user_tenant_id())
  where public.user_tenant_id() is not null
$$;

revoke all on function public.job_stage_rules_mode_v1() from public, anon;
grant execute on function public.job_stage_rules_mode_v1() to authenticated;

-- El interruptor, para quien puede cambiar la configuración del taller.
create or replace function public.job_stage_rules_set_mode_v1(p_mode text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'job_stage_rules_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'shadow', 'on') then
    raise exception 'job_stage_rules_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (v_tenant_id, 'job_stage_rules_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value,
         updated_at = excluded.updated_at;
  return p_mode;
end;
$$;

revoke all on function public.job_stage_rules_set_mode_v1(text) from public, anon;
grant execute on function public.job_stage_rules_set_mode_v1(text) to authenticated;

-- Congela la etapa en cada fila nueva del registro. Nunca falla.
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

    new.needs_reason := coalesce(new.needs_reason, false)
      or coalesce(new.move_kind in ('atras', 'cancelacion', 'reapertura'), false);
  exception when others then
    -- Un cambio de estado nunca se frena por esto: la fila queda como esté.
    new.needs_reason := coalesce(new.needs_reason, false);
  end;
  return new;
end;
$$;

revoke all on function public.mechanic_job_status_transitions_freeze_stage()
  from public, anon, authenticated;

drop trigger if exists trg_mechanic_job_status_transitions_freeze_stage
  on public.mechanic_job_status_transitions;
create trigger trg_mechanic_job_status_transitions_freeze_stage
  before insert on public.mechanic_job_status_transitions
  for each row execute function public.mechanic_job_status_transitions_freeze_stage();

-- Las filas de antes, con la etapa que ya les daba la vista.
update public.mechanic_job_status_transitions t
set from_stage = fs.stage,
    to_stage = ts.stage,
    move_kind = case
      when t.from_status_id is null then 'inicio'
      else public.job_stage_move_kind(fs.stage, ts.stage, ts.code)
    end,
    needs_reason = t.from_status_id is not null
      and coalesce(public.job_stage_move_kind(fs.stage, ts.stage, ts.code)
                   in ('atras', 'cancelacion', 'reapertura'), false)
from public.mechanic_job_status_transitions base
left join public.job_statuses fs
  on fs.id = base.from_status_id and fs.tenant_id = base.tenant_id
left join public.job_statuses ts
  on ts.id = base.to_status_id and ts.tenant_id = base.tenant_id
where base.id = t.id
  and t.move_kind is null;

-- La vista lee lo congelado; una fila sin etapa congelada cae a la de hoy.
-- Mismas columnas y en el mismo orden (mechanic_job_workshop_entries lee de
-- ella), más needs_reason y stage_rules_mode al final.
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
  t.stage_rules_mode
from public.mechanic_job_status_transitions t
left join public.job_statuses fs
  on fs.id = t.from_status_id and fs.tenant_id = t.tenant_id
left join public.job_statuses ts
  on ts.id = t.to_status_id and ts.tenant_id = t.tenant_id;

revoke all on public.mechanic_job_stage_moves from anon;
grant select on public.mechanic_job_stage_moves to authenticated;

comment on view public.mechanic_job_stage_moves is
  'Cada cambio de estado con la etapa de origen y destino que tenía ese día, su clase (inicio, libre, adelante, atras, cancelacion, reapertura, sin_etapa), si la regla de las etapas pide motivo y el modo de la regla. Medida en sombra del plan del ciclo del trabajo (B0.1, B4.1).';
