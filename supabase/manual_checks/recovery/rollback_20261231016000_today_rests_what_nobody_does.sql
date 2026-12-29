-- Vuelta atrás de 20261231016000: «Hoy» vuelve a mostrar todas sus filas. No toca datos ni el interruptor (sin la función, no vale).
-- Para apagarla sin deshacerla: company_settings.agent_today_quiet_mode = 'off'.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.assistant_list_today_v1(integer)', jsonb_build_array(
  jsonb_build_array($b$  v_arranged jsonb;
  v_week jsonb;
begin
$b$, $a$  v_arranged jsonb;
begin
$a$),
  jsonb_build_array($b$  -- La semana que pasó sale en la lista un solo día y no está en otra pantalla: si quien manda pregunta otro día, está (20261231016000).
  if p_limit >= 5 and (v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))
     and not exists (select 1 from jsonb_array_elements(v_arranged) a where a.value->>'kind' = 'week_review') and v_arranged is not null then
    select jsonb_build_object('part', 'aparte, sólo si preguntan por la semana pasada',
                              'what', public.agent_today_line_internal('week_review', n.value->'data', v_now, v_zone))
      into v_week from jsonb_array_elements(v_rows) n where n.value->>'kind' = 'week_review' limit 1;
    if v_week is not null then
      v_items := case when jsonb_array_length(v_items) >= p_limit then v_items - (p_limit - 1) else v_items end || jsonb_build_array(v_week);
    end if;
  end if;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
$b$, $a$  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
$a$)));

select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($b$  v_far boolean;
  v_rows jsonb;
  v_quiet boolean := public.agent_today_quiet_mode_internal(p_tenant_id);
  v_resting text[];
  v_week_opens boolean;
$b$, $a$  v_far boolean;
  v_rows jsonb;
$a$),
  jsonb_build_array($b$  if v_quiet then
    v_resting := public.agent_today_resting_internal(p_tenant_id, v_day);
    v_week_opens := date_trunc('week', v_day)::date = v_day
      or not exists (select 1 from public.workshop_open_periods_internal(p_tenant_id, date_trunc('week', v_day)::date, v_day - 1));
  end if;

  with listed as (
    select n.*, coalesce((v_shown->>$b$, $a$  with listed as (
    select n.*, coalesce((v_shown->>$a$),
  jsonb_build_array($b$           weighed.stays and not case when v_quiet then public.agent_today_put_away_internal(weighed.kind, weighed.grp, weighed.data, v_resting, v_week_opens)
                                      else weighed.kind = 'stock_short' or (weighed.kind = 'week_review' and weighed.shown >= 2)
                                           or (weighed.kind = 'month_review' and weighed.shown >= 3) end as listed_now,
$b$, $a$           weighed.stays and not (weighed.kind = 'stock_short' or (weighed.kind = 'week_review' and weighed.shown >= 2)
                                  or (weighed.kind = 'month_review' and weighed.shown >= 3)) as listed_now,
$a$)));

drop function public.agent_today_put_away_internal(text, text, jsonb, text[], boolean);
drop function public.agent_today_resting_internal(uuid, date);
drop function public.agent_today_quiet_mode_internal(uuid);
drop index if exists public.agent_today_items_routines;

commit;
