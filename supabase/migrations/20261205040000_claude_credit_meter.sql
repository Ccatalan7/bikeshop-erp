-- 20261205040000: el medidor de créditos de Claude y el modelo de cada
-- respuesta del asistente.
--
-- El plan del dueño trae un crédito mensual para la API de Claude. Vence al
-- final de cada ciclo, no se acumula, y cuando se acaba la API rechaza las
-- llamadas hasta el crédito siguiente; ninguna API entrega el saldo
-- (platform.claude.com/docs/en/about-claude/api-credits-for-subscribers,
-- leído el 2026-12-04). El ERP lo calcula sumando lo que él mismo gasta,
-- llamada por llamada, al precio publicado (`_shared/claude_pricing.ts`).
--
-- 1. ai_usage_events: las llamadas a Claude del traductor gemini-proxy
--    (borradores de correo, documentos, fichas de proveedor, cartola), que no
--    quedaban en ninguna parte. Las anota la función con ai_usage_record_v1,
--    que sólo puede llamar service_role.
-- 2. ai_credit_settings: por taller, el crédito mensual, el día en que llega
--    y, si el dueño lo anota, el saldo que mostraba la Consola en un momento.
-- 3. ai_credit_status_v1: lo gastado por fuente (asistente, Claude en los
--    chats, correos y documentos) y lo que queda, con su base:
--      anchor   el saldo anotado de la Consola menos lo gastado desde entonces;
--      monthly  el crédito del mes menos lo gastado en el ciclo, cuando el
--               medidor existía al empezar el ciclo;
--      unknown  el medidor partió a mitad de ciclo: se cuenta desde que partió
--               y el saldo queda exacto con el crédito siguiente o al anotar
--               el de la Consola.
--    Sólo quien administra el taller.
-- 4. ai_credit_settings_set_v1 y ai_credit_anchor_set_v1: el plan y el saldo
--    de la Consola. Sólo quien administra.
-- 5. assistant_run_meta_v1: qué modelo contestó cada respuesta de quien
--    pregunta y, para quien administra, cuánto costó; el costo sólo desde que
--    partió el medidor, porque antes el asistente cobraba todo como entrada
--    nueva y la cifra salía inflada cerca del doble.
-- 6. Índice (tenant_id, created_at) en assistant_provider_attempts, para
--    sumar un ciclo sin leer la tabla entera.
--
-- Locks: tablas y funciones nuevas; el índice toma un SHARE lock breve sobre
-- assistant_provider_attempts (1.757 filas el 2026-12-04). Recuperación: drop
-- de las seis funciones públicas, las dos privadas, las dos tablas y el
-- índice; nada existente cambia de forma.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table if not exists public.ai_usage_events (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  actor_user_id uuid,
  source text not null check (source in ('erp_tasks')),
  model text not null check (model ~ '^claude-[a-z0-9-]{1,60}$'),
  input_tokens integer not null check (input_tokens between 0 and 100000000),
  cache_read_tokens integer not null check (cache_read_tokens between 0 and 100000000),
  cache_write_5m_tokens integer not null check (cache_write_5m_tokens between 0 and 100000000),
  cache_write_1h_tokens integer not null check (cache_write_1h_tokens between 0 and 100000000),
  output_tokens integer not null check (output_tokens between 0 and 100000000),
  cost_microusd bigint not null check (cost_microusd between 0 and 100000000000),
  created_at timestamptz not null default clock_timestamp()
);

create index if not exists ai_usage_events_tenant_created_idx
  on public.ai_usage_events (tenant_id, created_at);

alter table public.ai_usage_events enable row level security;
revoke all on public.ai_usage_events from public, anon, authenticated;
grant select, insert on public.ai_usage_events to service_role;

comment on table public.ai_usage_events is
  'Cada llamada a Claude del traductor gemini-proxy con sus tokens por tarifa y su costo exacto en microdólares. La anota la función (service_role); la lee el medidor de créditos.';

create table if not exists public.ai_credit_settings (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  monthly_credit_microusd bigint not null
    check (monthly_credit_microusd between 0 and 100000000000),
  credit_day smallint not null check (credit_day between 1 and 31),
  anchor_balance_microusd bigint
    check (anchor_balance_microusd between 0 and 100000000000),
  anchor_at timestamptz,
  configured_at timestamptz not null default clock_timestamp(),
  updated_by uuid,
  updated_at timestamptz not null default clock_timestamp(),
  check ((anchor_balance_microusd is null) = (anchor_at is null))
);

alter table public.ai_credit_settings enable row level security;
revoke all on public.ai_credit_settings from public, anon, authenticated;
grant all on public.ai_credit_settings to service_role;

comment on table public.ai_credit_settings is
  'El crédito mensual de Claude del taller, el día en que llega y el último saldo anotado de la Consola. configured_at marca desde cuándo el medidor cuenta todo.';

create index if not exists assistant_provider_attempts_tenant_created_idx
  on public.assistant_provider_attempts (tenant_id, created_at);

-- El día del crédito dentro de un mes: el 31 cae el último día de un mes más
-- corto. p_month es el primero del mes.
create or replace function private.ai_credit_day_in_month(p_month date, p_day integer)
returns date
language sql
immutable
set search_path = pg_catalog
as $$
  select p_month + (least(
    p_day,
    extract(day from date_trunc('month', p_month::timestamp) + interval '1 month - 1 day')::integer
  ) - 1)
$$;

-- El ciclo que corre en p_now: desde la medianoche local del último día de
-- crédito hasta la del siguiente.
create or replace function private.ai_credit_cycle(
  p_credit_day integer,
  p_now timestamptz,
  p_timezone text,
  out cycle_start timestamptz,
  out next_credit_at timestamptz
)
language plpgsql
stable
set search_path = pg_catalog
as $$
declare
  v_today date := (p_now at time zone p_timezone)::date;
  v_month date := date_trunc('month', v_today::timestamp)::date;
  v_this date := private.ai_credit_day_in_month(v_month, p_credit_day);
  v_start date;
  v_next date;
begin
  if v_this <= v_today then
    v_start := v_this;
    v_next := private.ai_credit_day_in_month((v_month + interval '1 month')::date, p_credit_day);
  else
    v_start := private.ai_credit_day_in_month((v_month - interval '1 month')::date, p_credit_day);
    v_next := v_this;
  end if;
  cycle_start := v_start::timestamp at time zone p_timezone;
  next_credit_at := v_next::timestamp at time zone p_timezone;
end;
$$;

revoke all on function private.ai_credit_day_in_month(date, integer) from public;
revoke all on function private.ai_credit_cycle(integer, timestamptz, text) from public;

create or replace function public.ai_usage_record_v1(
  p_user_id uuid,
  p_source text,
  p_model text,
  p_input_tokens integer,
  p_cache_read_tokens integer,
  p_cache_write_5m_tokens integer,
  p_cache_write_1h_tokens integer,
  p_output_tokens integer,
  p_cost_microusd bigint
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid;
begin
  -- El mismo taller que daría user_tenant_id() a esa persona.
  select case when count(*) = 1 then (array_agg(profile.tenant_id))[1] end
    into v_tenant_id
    from public.user_profiles profile
    join public.tenants tenant
      on tenant.id = profile.tenant_id
     and tenant.is_active is true
   where profile.user_id = p_user_id
     and profile.is_active is true;
  if v_tenant_id is null then
    return false;
  end if;
  insert into public.ai_usage_events (
    tenant_id, actor_user_id, source, model, input_tokens, cache_read_tokens,
    cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd
  ) values (
    v_tenant_id, p_user_id, p_source, p_model, p_input_tokens, p_cache_read_tokens,
    p_cache_write_5m_tokens, p_cache_write_1h_tokens, p_output_tokens, p_cost_microusd
  );
  return true;
end;
$$;

revoke all on function public.ai_usage_record_v1(uuid, text, text, integer, integer, integer, integer, integer, bigint)
  from public, anon, authenticated, service_role;
grant execute on function public.ai_usage_record_v1(uuid, text, text, integer, integer, integer, integer, integer, bigint)
  to service_role;

create or replace function public.ai_credit_status_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_now timestamptz := statement_timestamp();
  v_settings public.ai_credit_settings%rowtype;
  v_timezone text;
  v_cycle_start timestamptz;
  v_next_credit_at timestamptz;
  v_basis text;
  v_since timestamptz;
  v_credit bigint;
  v_assistant bigint;
  v_chats bigint;
  v_tasks bigint;
  v_total bigint;
begin
  if v_tenant_id is null or auth.uid() is null
     or not public.can_manage_tenant_users(v_tenant_id) then
    raise exception 'Only the shop administrator can see the Claude credit' using errcode = '42501';
  end if;

  select * into v_settings
    from public.ai_credit_settings settings
   where settings.tenant_id = v_tenant_id;
  if not found then
    return jsonb_build_object('configured', false);
  end if;

  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
    into v_timezone
    from public.tenants tenant
   where tenant.id = v_tenant_id;
  begin
    select cycle.cycle_start, cycle.next_credit_at
      into v_cycle_start, v_next_credit_at
      from private.ai_credit_cycle(v_settings.credit_day, v_now, v_timezone) cycle;
  exception
    when invalid_parameter_value then
      v_timezone := 'America/Santiago';
      select cycle.cycle_start, cycle.next_credit_at
        into v_cycle_start, v_next_credit_at
        from private.ai_credit_cycle(v_settings.credit_day, v_now, v_timezone) cycle;
  end;

  if v_settings.anchor_at is not null and v_settings.anchor_at >= v_cycle_start then
    v_basis := 'anchor';
    v_since := v_settings.anchor_at;
    v_credit := v_settings.anchor_balance_microusd;
  elsif v_settings.configured_at <= v_cycle_start then
    v_basis := 'monthly';
    v_since := v_cycle_start;
    v_credit := v_settings.monthly_credit_microusd;
  else
    v_basis := 'unknown';
    v_since := v_settings.configured_at;
    v_credit := null;
  end if;

  select coalesce(sum(attempt.estimated_cost_microusd), 0)::bigint
    into v_assistant
    from public.assistant_provider_attempts attempt
   where attempt.tenant_id = v_tenant_id
     and attempt.provider = 'anthropic'
     and attempt.created_at >= v_since;
  select coalesce(sum(round(review.cost_usd * 1000000)), 0)::bigint
    into v_chats
    from public.chat_reviews review
   where review.tenant_id = v_tenant_id
     and review.dispatched_at >= v_since
     and review.cost_usd is not null;
  select coalesce(sum(event.cost_microusd), 0)::bigint
    into v_tasks
    from public.ai_usage_events event
   where event.tenant_id = v_tenant_id
     and event.created_at >= v_since;
  v_total := v_assistant + v_chats + v_tasks;

  return jsonb_build_object(
    'configured', true,
    'basis', v_basis,
    'countedSince', v_since,
    'cycleStart', v_cycle_start,
    'nextCreditAt', v_next_credit_at,
    'creditDay', v_settings.credit_day,
    'monthlyCreditMicrousd', v_settings.monthly_credit_microusd,
    'anchorBalanceMicrousd', v_settings.anchor_balance_microusd,
    'anchorAt', v_settings.anchor_at,
    'meterSince', v_settings.configured_at,
    'spentMicrousd', jsonb_build_object(
      'assistant', v_assistant,
      'chats', v_chats,
      'erpTasks', v_tasks,
      'total', v_total
    ),
    'remainingMicrousd', case when v_credit is null then null else v_credit - v_total end
  );
end;
$$;

revoke all on function public.ai_credit_status_v1() from public, anon, authenticated, service_role;
grant execute on function public.ai_credit_status_v1() to authenticated;

create or replace function public.ai_credit_settings_set_v1(
  p_monthly_credit_usd numeric,
  p_credit_day integer
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or auth.uid() is null
     or not public.can_manage_tenant_users(v_tenant_id) then
    raise exception 'Only the shop administrator can set the Claude credit' using errcode = '42501';
  end if;
  if p_monthly_credit_usd is null or p_monthly_credit_usd < 0 or p_monthly_credit_usd > 100000
     or p_credit_day is null or p_credit_day < 1 or p_credit_day > 31 then
    raise exception 'Invalid Claude credit settings' using errcode = '22023';
  end if;
  insert into public.ai_credit_settings (
    tenant_id, monthly_credit_microusd, credit_day, updated_by
  ) values (
    v_tenant_id, round(p_monthly_credit_usd * 1000000)::bigint, p_credit_day, auth.uid()
  )
  on conflict (tenant_id) do update set
    monthly_credit_microusd = excluded.monthly_credit_microusd,
    credit_day = excluded.credit_day,
    updated_by = excluded.updated_by,
    updated_at = clock_timestamp();
  return public.ai_credit_status_v1();
end;
$$;

revoke all on function public.ai_credit_settings_set_v1(numeric, integer) from public, anon, authenticated, service_role;
grant execute on function public.ai_credit_settings_set_v1(numeric, integer) to authenticated;

-- El saldo que muestra la Consola (Billing › Promotional credits) en este
-- momento; null lo borra.
create or replace function public.ai_credit_anchor_set_v1(p_balance_usd numeric)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or auth.uid() is null
     or not public.can_manage_tenant_users(v_tenant_id) then
    raise exception 'Only the shop administrator can set the Claude credit' using errcode = '42501';
  end if;
  if p_balance_usd is not null and (p_balance_usd < 0 or p_balance_usd > 100000) then
    raise exception 'Invalid Claude credit balance' using errcode = '22023';
  end if;
  update public.ai_credit_settings set
    anchor_balance_microusd = case when p_balance_usd is null then null
                                   else round(p_balance_usd * 1000000)::bigint end,
    anchor_at = case when p_balance_usd is null then null else statement_timestamp() end,
    updated_by = auth.uid(),
    updated_at = clock_timestamp()
  where tenant_id = v_tenant_id;
  if not found then
    raise exception 'Set the monthly Claude credit first' using errcode = '22023';
  end if;
  return public.ai_credit_status_v1();
end;
$$;

revoke all on function public.ai_credit_anchor_set_v1(numeric) from public, anon, authenticated, service_role;
grant execute on function public.ai_credit_anchor_set_v1(numeric) to authenticated;

create or replace function public.assistant_run_meta_v1(p_run_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_user_id uuid := auth.uid();
  v_cost_since timestamptz;
begin
  if v_tenant_id is null or v_user_id is null then
    raise exception 'Assistant answers are unavailable' using errcode = '42501';
  end if;
  if p_run_ids is null or cardinality(p_run_ids) = 0 then
    return '[]'::jsonb;
  end if;
  if cardinality(p_run_ids) > 100 then
    raise exception 'Too many assistant answers' using errcode = '22023';
  end if;
  if public.can_manage_tenant_users(v_tenant_id) then
    select settings.configured_at
      into v_cost_since
      from public.ai_credit_settings settings
     where settings.tenant_id = v_tenant_id;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'runId', run.id,
             'modelRole', run.model_role,
             'model', answered.model,
             'costMicrousd', case when v_cost_since is not null
                                   and run.created_at >= v_cost_since
                                  then spent.total end
           ) order by run.created_at)
      from public.assistant_runs run
      left join lateral (
        select attempt.model
          from public.assistant_provider_attempts attempt
         where attempt.run_id = run.id
           and attempt.tenant_id = v_tenant_id
         order by (attempt.status = 'succeeded') desc, attempt.attempt_no desc
         limit 1
      ) answered on true
      left join lateral (
        select sum(attempt.estimated_cost_microusd)::bigint as total
          from public.assistant_provider_attempts attempt
         where attempt.run_id = run.id
           and attempt.tenant_id = v_tenant_id
      ) spent on true
     where run.id = any (p_run_ids)
       and run.tenant_id = v_tenant_id
       and run.actor_user_id = v_user_id
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.assistant_run_meta_v1(uuid[]) from public, anon, authenticated, service_role;
grant execute on function public.assistant_run_meta_v1(uuid[]) to authenticated;

commit;
