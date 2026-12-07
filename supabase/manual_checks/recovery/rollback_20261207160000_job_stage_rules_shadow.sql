-- Vuelta atrás de 20261207160000 (B4.1). Antes: sacar de la app lo que lee
-- job_stage_rules_mode_v1 o llama job_stage_rules_set_mode_v1 (B4.2), o
-- dejarlo leyendo null: la app trata un modo desconocido como sombra.
--
-- Quita el disparador que congela la etapa y el interruptor, y devuelve la
-- vista a calcular la etapa desde job_statuses, como estaba en producción el
-- 2026-12-07 (pg_get_viewdef). Las columnas nuevas del registro se quedan
-- con lo que ya congelaron: borrarlas pierde historia, y la vista no puede
-- soltar sus dos columnas del final sin borrarse junto con
-- mechanic_job_workshop_entries, así que las sigue leyendo.
-- La fila company_settings.job_stage_rules_mode, si alguien la puso, queda
-- sin efecto.

drop trigger if exists trg_mechanic_job_status_transitions_freeze_stage
  on public.mechanic_job_status_transitions;
drop function if exists public.mechanic_job_status_transitions_freeze_stage();
drop function if exists public.job_stage_rules_set_mode_v1(text);
drop function if exists public.job_stage_rules_mode_v1();
drop function if exists public.job_stage_rules_mode(uuid);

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
  end as move_kind,
  t.needs_reason,
  t.stage_rules_mode
from public.mechanic_job_status_transitions t
left join public.job_statuses fs
  on fs.id = t.from_status_id and fs.tenant_id = t.tenant_id
left join public.job_statuses ts
  on ts.id = t.to_status_id and ts.tenant_id = t.tenant_id;

revoke all on public.mechanic_job_stage_moves from anon;
grant select on public.mechanic_job_stage_moves to authenticated;
