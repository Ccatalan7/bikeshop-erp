-- 20261205060000: Claude se detiene por plata y el ERP lo dice con su nombre;
-- el tope del espacio de la Consola vive en un solo lugar y cuenta todo el ERP.
--
-- 1. El tope mensual del espacio de trabajo en la Consola de Claude vivía en
--    `chat_review_runtime.monthly_cap_usd`, global, y la página de los chats
--    lo comparaba sólo con lo que gastan los chats. Desde el 2026-12-04 el
--    mismo espacio paga también el asistente y las tareas del ERP (correos,
--    documentos, fichas): el tope es del ERP entero, y comparar sólo los
--    chats lo mostraba más holgado de lo que estaba. Pasa a
--    `ai_credit_settings.workspace_cap_microusd`, junto al crédito y editable
--    por quien administra; el medidor del asistente lo muestra y la página de
--    los chats compara contra él lo que gasta todo el ERP en el mes. El mes es
--    el de la Consola: el tope se reinicia el día 1 a las 00:00 UTC
--    (platform.claude.com/docs/en/api/rate-limits, «Spend limits»).
-- 2. Un tope alcanzado queda como 'tope_mensual' en las revisiones de los
--    chats y se dice a la primera; antes caía en 'peticion_invalida' o
--    'limite', se reintentaba cada media hora y nadie sabía por qué.
-- 3. Sin crédito o con el tope alcanzado, el dueño recibe un aviso, también
--    en el teléfono, una vez al día por motivo, venga del asistente
--    (disparador sobre sus intentos), de los chats o de una tarea del ERP
--    (`ai_claude_stopped_v1`).
--
-- Locks: ai_credit_settings (columna nueva; pocas filas),
-- assistant_provider_attempts (disparador nuevo), chat_review_runtime (se
-- quita una columna; una fila). Recuperación: volver a crear
-- `chat_review_runtime.monthly_cap_usd numeric(8,2) not null default 60`, las
-- funciones de 20261205040000 y 20261203030000, y quitar el disparador.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. El tope del espacio, junto al crédito
-- ---------------------------------------------------------------------------

alter table public.ai_credit_settings
  add column if not exists workspace_cap_microusd bigint
    check (workspace_cap_microusd is null or workspace_cap_microusd > 0);

comment on column public.ai_credit_settings.workspace_cap_microusd is
  'El tope de gasto mensual del espacio de trabajo de la Consola de Claude que usa el ERP, en millonésimos de dólar. Se reinicia el día 1 a las 00:00 UTC. Null: no se anotó.';

update public.ai_credit_settings settings
   set workspace_cap_microusd = round(runtime.monthly_cap_usd * 1000000)::bigint
  from public.chat_review_runtime runtime
 where runtime.singleton
   and settings.workspace_cap_microusd is null;

-- Lo que gastó el ERP de un taller en Claude desde un momento, por fuente. Lo
-- usan el medidor (desde el ciclo del crédito y desde el inicio del mes) y la
-- página de los chats.
create or replace function private.ai_claude_spend(p_tenant_id uuid, p_since timestamptz)
returns table (assistant bigint, chats bigint, erp_tasks bigint)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select
    (select coalesce(sum(attempt.estimated_cost_microusd), 0)::bigint
       from public.assistant_provider_attempts attempt
      where attempt.tenant_id = p_tenant_id
        and attempt.provider = 'anthropic'
        and attempt.created_at >= p_since),
    (select coalesce(sum(round(review.cost_usd * 1000000)), 0)::bigint
       from public.chat_reviews review
      where review.tenant_id = p_tenant_id
        and review.dispatched_at >= p_since
        and review.cost_usd is not null),
    (select coalesce(sum(event.cost_microusd), 0)::bigint
       from public.ai_usage_events event
      where event.tenant_id = p_tenant_id
        and event.created_at >= p_since)
$$;

revoke all on function private.ai_claude_spend(uuid, timestamptz) from public;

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
  v_month_start timestamptz := date_trunc('month', statement_timestamp() at time zone 'UTC')
    at time zone 'UTC';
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
  v_month_total bigint;
  v_cap jsonb;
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

  select spend.assistant, spend.chats, spend.erp_tasks
    into v_assistant, v_chats, v_tasks
    from private.ai_claude_spend(v_tenant_id, v_since) spend;
  v_total := v_assistant + v_chats + v_tasks;

  -- El tope del espacio cuenta el mes de la Consola entero, no desde que
  -- partió el medidor: lo que el ERP gastó antes también lo acercó al tope.
  if v_settings.workspace_cap_microusd is not null then
    select spend.assistant + spend.chats + spend.erp_tasks
      into v_month_total
      from private.ai_claude_spend(v_tenant_id, v_month_start) spend;
    v_cap := jsonb_build_object(
      'capMicrousd', v_settings.workspace_cap_microusd,
      'monthStart', v_month_start,
      'resetsAt', v_month_start + interval '1 month',
      'spentMicrousd', v_month_total,
      'remainingMicrousd', v_settings.workspace_cap_microusd - v_month_total
    );
  end if;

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
    'remainingMicrousd', case when v_credit is null then null else v_credit - v_total end,
    'workspaceCap', v_cap
  );
end;
$$;

revoke all on function public.ai_credit_status_v1() from public, anon, authenticated, service_role;
grant execute on function public.ai_credit_status_v1() to authenticated;

-- El tope que muestra la Consola para el espacio del ERP; null lo borra.
create or replace function public.ai_credit_cap_set_v1(p_cap_usd numeric)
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
    raise exception 'Only the shop administrator can set the Claude cap' using errcode = '42501';
  end if;
  if p_cap_usd is not null and (p_cap_usd <= 0 or p_cap_usd > 100000) then
    raise exception 'Invalid Claude cap' using errcode = '22023';
  end if;
  update public.ai_credit_settings settings
     set workspace_cap_microusd = case
           when p_cap_usd is null then null
           else round(p_cap_usd * 1000000)::bigint
         end,
         updated_by = auth.uid(),
         updated_at = clock_timestamp()
   where settings.tenant_id = v_tenant_id;
  if not found then
    raise exception 'The Claude cap needs the plan first' using errcode = '22023';
  end if;
  return public.ai_credit_status_v1();
end;
$$;

revoke all on function public.ai_credit_cap_set_v1(numeric) from public, anon, authenticated, service_role;
grant execute on function public.ai_credit_cap_set_v1(numeric) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. «Claude se detuvo»: un aviso al dueño, una vez al día por motivo
-- ---------------------------------------------------------------------------

create or replace function private.claude_stop_notify(p_tenant_id uuid, p_stop text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_months constant text[] := array[
    'ene', 'feb', 'mar', 'abr', 'may', 'jun',
    'jul', 'ago', 'sept', 'oct', 'nov', 'dic'
  ];
  v_timezone text;
  v_day text;
  v_credit_day integer;
  v_back timestamptz;
  v_local timestamp;
  v_when text;
  v_title text;
  v_body text;
  v_owner uuid;
  v_notice_id uuid;
  v_secret text;
begin
  if p_tenant_id is null
     or p_stop is null
     or p_stop not in ('credit_exhausted', 'spend_limit_reached') then
    return false;
  end if;
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
    into v_timezone
    from public.tenants tenant
   where tenant.id = p_tenant_id;
  if not found then
    return false;
  end if;
  begin
    v_day := to_char(v_now at time zone v_timezone, 'YYYY-MM-DD');
  exception
    when invalid_parameter_value then
      v_timezone := 'America/Santiago';
      v_day := to_char(v_now at time zone v_timezone, 'YYYY-MM-DD');
  end;

  if p_stop = 'credit_exhausted' then
    select settings.credit_day into v_credit_day
      from public.ai_credit_settings settings
     where settings.tenant_id = p_tenant_id;
    if v_credit_day is not null then
      select cycle.next_credit_at into v_back
        from private.ai_credit_cycle(v_credit_day, v_now, v_timezone) cycle;
    end if;
  else
    v_back := (date_trunc('month', v_now at time zone 'UTC') + interval '1 month')
      at time zone 'UTC';
  end if;

  if v_back is not null then
    v_local := v_back at time zone v_timezone;
    v_when := extract(day from v_local)::integer::text || ' '
      || v_months[extract(month from v_local)::integer]
      || case when v_local::time = time '00:00' then ''
              else ' a las ' || to_char(v_local, 'HH24:MI') end;
  end if;

  if p_stop = 'credit_exhausted' then
    v_title := 'Claude se detuvo: se acabó el crédito';
    v_body := 'El asistente, la revisión de los chats y las tareas con IA del ERP no '
      || 'contestan hasta '
      || coalesce('el ' || v_when || ', cuando llega el crédito nuevo',
                  'que llegue el crédito nuevo')
      || ', o hasta que se compren créditos en la Consola de Claude (Billing). '
      || 'Los chats siguen guardados y se revisan cuando vuelva.';
  else
    v_title := 'Claude se detuvo: el ERP llegó a su tope del mes';
    v_body := 'El asistente, la revisión de los chats y las tareas con IA del ERP no '
      || 'contestan hasta el ' || v_when || ', cuando se reinicia el tope, o hasta '
      || 'que se suba el tope del espacio en la Consola de Claude. Los chats siguen '
      || 'guardados y se revisan cuando vuelva.';
  end if;

  -- Lo arregla quien paga: el dueño del taller. Sin dueño en el ERP, el aviso
  -- queda para todo el personal y no suena en ningún teléfono.
  select auth_user.id
    into v_owner
    from public.tenants tenant
    join auth.users auth_user
      on lower(auth_user.email) = lower(tenant.owner_email)
    join public.user_profiles profile
      on profile.user_id = auth_user.id
     and profile.tenant_id = tenant.id
     and coalesce(profile.is_active, true)
   where tenant.id = p_tenant_id
   limit 1;

  insert into public.erp_notifications (
    tenant_id, type, title, body, route, entity_type, entity_id, severity,
    data, recipient_user_id, occurred_at
  ) values (
    p_tenant_id,
    'claude_stopped',
    v_title,
    v_body,
    '/taller/claude',
    'claude_stop',
    md5(p_tenant_id::text || ':' || p_stop || ':' || v_day)::uuid,
    'warning',
    jsonb_build_object('stop', p_stop, 'backAt', v_back),
    v_owner,
    v_now
  )
  on conflict (tenant_id, type, entity_type, entity_id) do nothing
  returning id into v_notice_id;
  if v_notice_id is null then
    return false;
  end if;

  if v_owner is not null then
    begin
      select secret.decrypted_secret
        into v_secret
        from vault.decrypted_secrets secret
       where secret.name = 'push_notification_webhook_secret'
         and nullif(secret.decrypted_secret, '') is not null
       order by secret.created_at desc
       limit 1;
    exception
      when others then
        v_secret := null;
    end;
    if nullif(v_secret, '') is not null then
      begin
        perform net.http_post(
          url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/push-notification',
          headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'x-push-webhook-secret', v_secret
          ),
          body := jsonb_build_object(
            'type', 'ERP_NOTICE',
            'table', 'erp_notifications',
            'schema', 'public',
            'record', jsonb_build_object('id', v_notice_id, 'tenant_id', p_tenant_id)
          ),
          timeout_milliseconds := 5000
        );
      exception
        when others then
          raise warning 'Claude stop push could not be queued';
      end;
    end if;
  end if;
  return true;
end;
$$;

revoke all on function private.claude_stop_notify(uuid, text) from public;

-- Una tarea del ERP (correo, documento, ficha) chocó con el crédito o el tope:
-- la llama `gemini-proxy` con la llave de servicio.
create or replace function public.ai_claude_stopped_v1(p_user_id uuid, p_stop text)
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
  return private.claude_stop_notify(v_tenant_id, p_stop);
end;
$$;

revoke all on function public.ai_claude_stopped_v1(uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.ai_claude_stopped_v1(uuid, text) to service_role;

-- El asistente: cada intento que el proveedor rechazó por plata queda en el
-- ledger con su motivo (`provider_rejected_400_credit_balance_too_low`,
-- `…_spend_limit_reached`). Avisar nunca rompe la escritura del ledger, que
-- es obligatoria para el gateway.
create or replace function private.assistant_attempt_claude_stop()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  begin
    perform private.claude_stop_notify(
      new.tenant_id,
      case when new.error_code ~ '_credit_balance_too_low$'
           then 'credit_exhausted'
           else 'spend_limit_reached' end
    );
  exception
    when others then
      raise warning 'Claude stop notice could not be written';
  end;
  return null;
end;
$$;

revoke all on function private.assistant_attempt_claude_stop() from public;

drop trigger if exists trg_assistant_attempt_claude_stop on public.assistant_provider_attempts;
create trigger trg_assistant_attempt_claude_stop
  after insert or update of status, error_code on public.assistant_provider_attempts
  for each row
  when (new.status = 'failed'
        and new.error_code ~ '_(credit_balance_too_low|spend_limit_reached)$')
  execute function private.assistant_attempt_claude_stop();

-- Los chats: sin saldo y el tope alcanzado avisan como Claude detenido en
-- todo el ERP; lo demás sigue como estaba.
create or replace function public.chat_review_notify_failure_internal(
  p_tenant_id uuid,
  p_error_code text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_body text;
  v_day text := to_char(clock_timestamp() at time zone 'America/Santiago',
                        'YYYY-MM-DD');
begin
  if p_error_code in ('sin_saldo', 'tope_mensual') then
    perform private.claude_stop_notify(
      p_tenant_id,
      case p_error_code when 'sin_saldo' then 'credit_exhausted'
                        else 'spend_limit_reached' end
    );
    return;
  end if;
  v_body := case p_error_code
    when 'clave_invalida' then
      'La clave de Claude dejó de servir. Hay que crear una nueva en la Consola y guardarla en Supabase.'
    when 'sin_permiso' then
      'La clave de Claude no tiene permiso para este modelo o este espacio de trabajo.'
    when 'sin_configuracion' then
      'Falta guardar la clave de Claude en Supabase.'
    when 'modelo_no_disponible' then
      'El modelo de Claude configurado ya no está disponible.'
  end;
  if v_body is null then
    return;
  end if;
  insert into public.erp_notifications (
    tenant_id, type, title, body, route, entity_type, entity_id, severity, data
  ) values (
    p_tenant_id,
    'chat_review_stopped',
    'Claude dejó de revisar los chats',
    v_body,
    '/taller/claude',
    'chat_review_failure',
    md5(p_tenant_id::text || ':' || p_error_code || ':' || v_day)::uuid,
    'warning',
    jsonb_build_object('code', p_error_code)
  )
  on conflict (tenant_id, type, entity_type, entity_id) do nothing;
end;
$$;

revoke all on function public.chat_review_notify_failure_internal(uuid, text)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. La página de los chats: el gasto del mes es el de todo el ERP
-- ---------------------------------------------------------------------------

create or replace function public.chat_review_overview_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_runtime public.chat_review_runtime%rowtype;
  -- El mes de la Consola de Claude: el tope se reinicia el 1 a las 00:00 UTC.
  v_month_start timestamptz := date_trunc('month', clock_timestamp() at time zone 'UTC')
    at time zone 'UTC';
  v_last_done timestamptz;
  v_failure jsonb;
  v_spend record;
  v_cap bigint;
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;

  perform public.chat_review_settle_internal(p_tenant_id);

  select * into v_runtime
    from public.chat_review_runtime runtime
   where runtime.singleton;

  select max(review.finished_at) into v_last_done
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id
     and review.state = 'done';

  -- Dejó de revisar: desde la última revisión buena sólo hay fallas. Una
  -- falla que arregla una persona (o que vuelve sola el día 1: el tope) se
  -- dice a la primera; una pasajera (proveedor caído, límite por minuto),
  -- recién a la tercera seguida.
  select case
           when count(*) = 0 then null
           when bool_or(review.error_code in (
                  'sin_saldo', 'tope_mensual', 'clave_invalida', 'sin_permiso',
                  'sin_configuracion', 'modelo_no_disponible'))
                or count(*) >= 3
           then jsonb_build_object(
                  'code', (array_agg(review.error_code
                                     order by review.finished_at desc))[1],
                  'since', min(review.finished_at),
                  'count', count(*))
         end
    into v_failure
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id
     and review.state = 'failed'
     and review.finished_at > coalesce(v_last_done, '-infinity'::timestamptz)
     and review.finished_at > clock_timestamp() - interval '7 days';

  select spend.assistant, spend.chats, spend.erp_tasks
    into v_spend
    from private.ai_claude_spend(p_tenant_id, v_month_start) spend;
  select settings.workspace_cap_microusd into v_cap
    from public.ai_credit_settings settings
   where settings.tenant_id = p_tenant_id;

  return jsonb_strip_nulls(jsonb_build_object(
    'mode', public.chat_review_tenant_mode_internal(p_tenant_id),
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'enabled', coalesce(v_runtime.enabled, false),
    'quiet_minutes', coalesce(v_runtime.quiet_minutes, 10),
    'last_review_at', v_last_done,
    -- Lo que gastó en Claude todo el ERP este mes (asistente, chats y tareas):
    -- es lo que se compara con el tope del espacio.
    'month_cost_usd', round(
      (v_spend.assistant + v_spend.chats + v_spend.erp_tasks)::numeric / 1000000, 2),
    'month_chats_cost_usd', round(v_spend.chats::numeric / 1000000, 2),
    'month_cap_usd', round(v_cap::numeric / 1000000, 2),
    'failure', v_failure,
    'items', coalesce((
      select jsonb_agg(
               public.chat_review_action_json_internal(recent.action)
               order by (recent.action).created_at desc, (recent.action).id)
        from (
          select action
            from public.chat_review_actions action
           where action.tenant_id = p_tenant_id
             and action.created_at > clock_timestamp() - interval '60 days'
           order by action.created_at desc
           limit 200
        ) recent
    ), '[]'::jsonb)
  ));
end;
$$;

-- El tope ya no vive aquí: un solo lugar, `ai_credit_settings`.
alter table public.chat_review_runtime drop column if exists monthly_cap_usd;

commit;
