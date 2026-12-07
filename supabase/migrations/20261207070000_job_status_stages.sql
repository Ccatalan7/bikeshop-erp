-- B0.1 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md).
--
-- Cada estado del taller pertenece a una de cinco etapas: recepción, con el
-- cliente, en el taller, para retirar y cerrado. Los estados son de los
-- coworkers y no cambian: sólo se les agrega la etapa. Nada lee la etapa para
-- decidir todavía. Un código desconocido queda sin etapa y nunca se frena por
-- eso («riguroso, nunca rígido», CLAUDE.md).
--
-- La vista mechanic_job_stage_moves clasifica cada fila del registro de
-- cambios de estado. Es la medida en sombra antes de mostrar cualquier regla.

alter table public.job_statuses
  add column if not exists stage text;

alter table public.job_statuses
  drop constraint if exists job_statuses_stage_check;
alter table public.job_statuses
  add constraint job_statuses_stage_check
  check (stage is null or stage in (
    'recepcion', 'con_cliente', 'taller', 'para_retirar', 'cerrado'
  ));

comment on column public.job_statuses.stage is
  'Etapa del ciclo del trabajo: recepcion, con_cliente, taller, para_retirar o cerrado. Null = sin etapa (nunca frena).';

create or replace function public.job_status_default_stage(p_code text)
returns text
language sql
immutable
set search_path = public
as $$
  select case upper(btrim(coalesce(p_code, '')))
    when 'PENDIENTE' then 'recepcion'
    when 'DIAGNOSTICO' then 'recepcion'
    when 'DESGLOSAR' then 'recepcion'
    when 'GARANTA' then 'recepcion'
    when 'PRESUPUESTO' then 'con_cliente'
    when 'CONTACTAR' then 'con_cliente'
    when 'ESPERANDO_APROBACION' then 'con_cliente'
    when 'COMENZAR' then 'taller'
    when 'EN_CURSO' then 'taller'
    when 'EN_PAUSA' then 'taller'
    when 'ESPERANDO_REPUESTOS' then 'taller'
    when 'PROBADO' then 'taller'
    when 'FINALIZADO' then 'para_retirar'
    when 'RETIRO_SIN_SERVICIO' then 'para_retirar'
    when 'ENTREGADO' then 'cerrado'
    when 'CANCELADO' then 'cerrado'
    else null
  end
$$;

create or replace function public.job_stage_rank(p_stage text)
returns integer
language sql
immutable
set search_path = public
as $$
  select case p_stage
    when 'recepcion' then 1
    when 'con_cliente' then 2
    when 'taller' then 3
    when 'para_retirar' then 4
    when 'cerrado' then 5
    else null
  end
$$;

-- Cómo se habría tratado un cambio de estado con las etapas:
-- cancelacion, reapertura (salir de cerrado), libre (misma etapa),
-- adelante, atras o sin_etapa (un lado sin etapa: nunca frena).
create or replace function public.job_stage_move_kind(
  p_from_stage text,
  p_to_stage text,
  p_to_code text
)
returns text
language sql
immutable
set search_path = public
as $$
  select case
    when upper(btrim(coalesce(p_to_code, ''))) = 'CANCELADO' then 'cancelacion'
    when public.job_stage_rank(p_from_stage) is null
      or public.job_stage_rank(p_to_stage) is null then 'sin_etapa'
    when p_from_stage = 'cerrado' and p_to_stage <> 'cerrado' then 'reapertura'
    when p_from_stage = p_to_stage then 'libre'
    when public.job_stage_rank(p_to_stage) > public.job_stage_rank(p_from_stage) then 'adelante'
    else 'atras'
  end
$$;

create or replace function public.job_statuses_default_stage()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.stage is null then
    new.stage := public.job_status_default_stage(new.code);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_job_statuses_default_stage on public.job_statuses;
create trigger trg_job_statuses_default_stage
  before insert or update of code, stage on public.job_statuses
  for each row execute function public.job_statuses_default_stage();

update public.job_statuses
set stage = public.job_status_default_stage(code)
where stage is null
  and public.job_status_default_stage(code) is not null;

-- Lee con los permisos de quien consulta: la política por taller de cada
-- tabla sigue mandando.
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
  fs.stage as from_stage,
  t.to_status_id,
  ts.code as to_code,
  ts.name as to_name,
  ts.stage as to_stage,
  case
    when t.from_status_id is null then 'inicio'
    else public.job_stage_move_kind(fs.stage, ts.stage, ts.code)
  end as move_kind
from public.mechanic_job_status_transitions t
left join public.job_statuses fs
  on fs.id = t.from_status_id and fs.tenant_id = t.tenant_id
left join public.job_statuses ts
  on ts.id = t.to_status_id and ts.tenant_id = t.tenant_id;

revoke all on public.mechanic_job_stage_moves from anon;
grant select on public.mechanic_job_stage_moves to authenticated;

comment on view public.mechanic_job_stage_moves is
  'Cada cambio de estado con su etapa de origen y destino y su clase (inicio, libre, adelante, atras, cancelacion, reapertura, sin_etapa). Medida en sombra del plan del ciclo del trabajo.';
