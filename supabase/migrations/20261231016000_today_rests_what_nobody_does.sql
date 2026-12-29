-- «Hoy» muestra lo que alguien va a hacer; lo demás se guarda o descansa.
--
-- Del 16 al 28 de diciembre, siete filas de «Con calma» salieron todos los días y casi nunca se hicieron. Las que son un aviso o
-- un resumen y ya tienen su pantalla no salen más: las tareas antiguas (Tareas), el mes que cerró (Resultado del mes) y lo que se
-- acaba (Compras; las trae «Toca pedirle a…»). Las que sí son algo que hacer salen cuando sirven:
--
--   · la caja, desde 45 minutos antes de cerrar si ya toca; antes, sólo si en el último conteo faltó o sobró plata sin explicación;
--   · mirar el estante y aprobar precios, tres días sí y siete no mientras nadie las toque. Tocarlas o hacerlas parte de nuevo;
--   · la semana que pasó, el primer día que se abre: su resumen no está en otra pantalla. Otro día, quien manda se lo pregunta al
--     asistente, que la contesta igual.
--
-- Lo que alguien le dejó a otra persona no se esconde. Nada se borra ni se marca: la fila existe igual, y el cierre del día la usa.
--
-- Interruptor: `company_settings.agent_today_quiet_mode` = `on`. Sin él, todo como antes. Vale para quien ve la lista por lo que
-- pesa (`agent_today_weight_mode`).
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md. Prueba: supabase/tests/today_rests_what_nobody_does.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231016000_today_rests_what_nobody_does.sql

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

create function public.agent_today_quiet_mode_internal(p_tenant_id uuid)
returns boolean
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select exists (select 1 from public.company_settings s
                  where s.tenant_id = p_tenant_id and s.key = 'agent_today_quiet_mode' and lower(btrim(s.value)) = 'on')
$$;

create index if not exists agent_today_items_routines on public.agent_today_items (tenant_id, kind, day)
  where kind in ('stock_check', 'price_review', 'cash_count');

create function public.agent_today_resting_internal(p_tenant_id uuid, p_day date)
returns text[]
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  -- La cuenta parte el primer día que salió después de la última vez que alguien la hizo o la tocó.
  with seen as (
    select i.kind, i.day, i.outcome from public.agent_today_items i
     where i.tenant_id = p_tenant_id and i.kind in ('stock_check', 'price_review', 'cash_count') and i.day < p_day
  ), touched as (
    select t.kind, max(t.day) as day
      from (select m.kind, public.tenant_business_date(p_tenant_id, m.created_at) as day from public.agent_today_marks m
             where m.tenant_id = p_tenant_id and m.kind in ('stock_check', 'price_review', 'cash_count') and m.decision in ('acted', 'opened', 'later', 'back')
            union all
            select seen.kind, seen.day from seen where seen.outcome in ('done', 'dismissed')) t
     group by t.kind
  ), since as (
    select seen.kind, min(seen.day) as day
      from seen left join touched on touched.kind = seen.kind
     where touched.day is null or seen.day > touched.day
     group by seen.kind
  )
  select coalesce(array_agg(since.kind), '{}') from since where (p_day - since.day) % 10 >= 3
$$;

create function public.agent_today_put_away_internal(p_kind text, p_group text, p_data jsonb, p_resting text[], p_week_opens boolean)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when p_data ? 'assignee' and p_data#>'{assignee,always}' is null then false
    when p_kind in ('tasks_old', 'month_review', 'stock_short') then true
    when p_kind = 'week_review' then not p_week_opens
    -- Menos de mil pesos son monedas, no un descuadre.
    when p_kind = 'cash_count' then p_group <> 'first' and (abs(coalesce((p_data#>>'{cash,last_difference}')::numeric, 0)) < 1000 or p_kind = any (p_resting))
    when p_kind in ('stock_check', 'price_review') then p_kind = any (p_resting)
    else false end
$$;

revoke all on function public.agent_today_quiet_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_resting_internal(uuid, date) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_put_away_internal(text, text, jsonb, text[], boolean) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  v_far boolean;
  v_rows jsonb;
$a$,
$b$  v_far boolean;
  v_rows jsonb;
  v_quiet boolean := public.agent_today_quiet_mode_internal(p_tenant_id);
  v_resting text[];
  v_week_opens boolean;
$b$),
  jsonb_build_array($a$  with listed as (
    select n.*, coalesce((v_shown->>$a$,
$b$  if v_quiet then
    v_resting := public.agent_today_resting_internal(p_tenant_id, v_day);
    v_week_opens := date_trunc('week', v_day)::date = v_day
      or not exists (select 1 from public.workshop_open_periods_internal(p_tenant_id, date_trunc('week', v_day)::date, v_day - 1));
  end if;

  with listed as (
    select n.*, coalesce((v_shown->>$b$),
  jsonb_build_array($a$           weighed.stays and not (weighed.kind = 'stock_short' or (weighed.kind = 'week_review' and weighed.shown >= 2)
                                  or (weighed.kind = 'month_review' and weighed.shown >= 3)) as listed_now,
$a$,
$b$           weighed.stays and not case when v_quiet then public.agent_today_put_away_internal(weighed.kind, weighed.grp, weighed.data, v_resting, v_week_opens)
                                      else weighed.kind = 'stock_short' or (weighed.kind = 'week_review' and weighed.shown >= 2)
                                           or (weighed.kind = 'month_review' and weighed.shown >= 3) end as listed_now,
$b$)));

select pg_temp.patch_function('public.assistant_list_today_v1(integer)', jsonb_build_array(
  jsonb_build_array($a$  v_arranged jsonb;
begin
$a$,
$b$  v_arranged jsonb;
  v_week jsonb;
begin
$b$),
  jsonb_build_array($a$  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
$a$,
$b$  -- La semana que pasó sale en la lista un solo día y no está en otra pantalla: si quien manda pregunta otro día, está (20261231016000).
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
$b$)));

commit;
