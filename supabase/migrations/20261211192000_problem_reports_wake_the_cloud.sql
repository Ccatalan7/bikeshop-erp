-- Los reportes del taller despiertan a Claude en la nube (2026-12-11).
--
-- El dueño, 2026-12-11: que cualquier reporte de un coworker «sea resuelto en
-- una sesión de cloud», sin depender de que su Mac esté prendido. Una tarea en
-- la nube de Claude Code («Reportes del taller») tiene un disparador por API:
-- un POST con su llave abre una sesión que toma el reporte
-- (`report.mjs claim`) y lo atiende igual que la del vigilante del Mac
-- (docs/development/PROBLEM_REPORTS.md, «En la nube»).
--
-- Quién sabe que hay trabajo es la escritura que lo crea: un reporte que
-- queda `agreed` anota un aviso en `work_wakeups` y la pasada de cada minuto
-- (20261204100000) llama al trabajador `problem_reports_cloud`, que hace el
-- POST por pg_net con la llave guardada en Vault. Su reloj es la vuelta: si a
-- los 20 minutos nadie tomó el reporte, llama otra vez; si una sesión lo tomó
-- y murió sin responder, llama cuando vence su plazo (el reclamo de siempre lo
-- vuelve a entregar). Tres llamadas seguidas sin que nadie lo tome lo cierran
-- como `needs_owner`, con el aviso de siempre al dueño: la nube no está
-- partiendo, y esperar en silencio sería peor.
--
-- A qué tarea llama cada taller vive en `private.problem_report_cloud_targets`:
-- la URL de su disparador y el nombre del secreto de Vault con su llave. El
-- repositorio es público: ni el taller ni la URL van aquí; la fila se escribe
-- aparte. Sin fila, o con `enabled = false`, nadie llama a la nube y los
-- reportes esperan al vigilante del Mac como antes. El aviso por Realtime al
-- vigilante del Mac no cambia.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- 1. A qué tarea llama cada taller, y qué se le pidió a cada reporte
-- ---------------------------------------------------------------------------

create table if not exists private.problem_report_cloud_targets (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  fire_url text not null
    check (fire_url ~ '^https://api\.anthropic\.com/v1/claude_code/routines/trig_[A-Za-z0-9]{8,64}/fire$'),
  token_secret text not null default 'claude_reports_fire_token'
    check (token_secret ~ '^[a-z0-9_]{3,64}$'),
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);

alter table private.problem_report_cloud_targets enable row level security;
revoke all on table private.problem_report_cloud_targets from public, anon, authenticated, service_role;

comment on table private.problem_report_cloud_targets is
  'La tarea en la nube de Claude Code que atiende los reportes de cada taller: la URL de su disparador por API y el nombre del secreto de Vault con su llave (20261211192000). La fila no va en el repositorio.';

-- Una fila por reporte: la vuelta en que se llamó (estado, toma e intentos
-- del reporte), cuántas veces en esa vuelta y qué contestó la última.
create table if not exists private.problem_report_cloud_fires (
  report_id uuid primary key references public.problem_reports(id) on delete cascade,
  round_key text not null,
  fires integer not null default 0 check (fires between 0 and 50),
  fired_at timestamptz,
  request_id bigint,
  last_status integer,
  last_error text check (last_error is null or char_length(last_error) <= 400)
);

alter table private.problem_report_cloud_fires enable row level security;
revoke all on table private.problem_report_cloud_fires from public, anon, authenticated, service_role;

comment on column private.problem_report_cloud_fires.round_key is
  'estado|tomado_en|intentos|hora del último paso del reporte cuando se llamó. Si el reporte cambió de vuelta (lo tomaron, lo soltaron, se reabrió, el dueño lo devolvió, venció su plazo), las llamadas cuentan de cero.';
comment on column private.problem_report_cloud_fires.last_status is
  'HTTP de la última llamada, cuando pg_net ya la tiene (lo anota la pasada siguiente). Diagnóstico: 401 = la llave de Vault no sirve.';

-- ---------------------------------------------------------------------------
-- 2. Lo pendiente: un solo lugar lo calcula para el reloj y para la pasada
-- ---------------------------------------------------------------------------

create or replace function private.problem_report_cloud_pending(p_now timestamptz)
returns table (
  report_id uuid,
  tenant_id uuid,
  report_no integer,
  status text,
  round_key text,
  claimable boolean,
  fires_in_round integer,
  due_at timestamptz,
  fire_url text,
  token_secret text
)
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  with open_reports as (
    select report.id, report.tenant_id, report.report_no, report.status, report.lease_expires_at,
           -- El último paso cambia con cada vuelta, también cuando el dueño
           -- lo devuelve a Claude y los intentos vuelven a cero.
           concat_ws('|', report.status,
             coalesce(to_char(report.claimed_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US'), '-'),
             report.attempts::text,
             coalesce(report.timeline -> -1 ->> 'at', '-')) as round_key,
           (report.status = 'agreed'
            or (report.status = 'in_review' and report.lease_expires_at < p_now)) as claimable,
           target.fire_url, target.token_secret
      from public.problem_reports report
      join private.problem_report_cloud_targets target
        on target.tenant_id = report.tenant_id and target.enabled
     where report.status in ('agreed', 'in_review')
  )
  select open_reports.id, open_reports.tenant_id, open_reports.report_no, open_reports.status,
         open_reports.round_key, open_reports.claimable,
         case when fire.round_key = open_reports.round_key then fire.fires else 0 end,
         case
           -- En revisión con plazo vigente: lo atiende una sesión; se mira
           -- cuando vence (cada paso lo estira y el reloj se recalcula).
           when not open_reports.claimable then open_reports.lease_expires_at
           when fire.round_key is distinct from open_reports.round_key or fire.fired_at is null then p_now
           else fire.fired_at + interval '20 minutes'
         end,
         open_reports.fire_url, open_reports.token_secret
    from open_reports
    left join private.problem_report_cloud_fires fire on fire.report_id = open_reports.id;
$$;

revoke all on function private.problem_report_cloud_pending(timestamptz) from public, anon, authenticated, service_role;

create or replace function public.problem_reports_cloud_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select min(pending.due_at) from private.problem_report_cloud_pending(p_now) pending;
$$;

-- ---------------------------------------------------------------------------
-- 3. La pasada: llamar a la nube, o rendirse y avisar
-- ---------------------------------------------------------------------------

create or replace function public.problem_reports_cloud_run_v1()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private, vault, net, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_report record;
  v_token text;
  v_request bigint;
  v_fired integer := 0;
  v_gave_up integer := 0;
  v_without_token integer := 0;
begin
  -- Lo que contestó la nube a las llamadas anteriores, para el diagnóstico.
  update private.problem_report_cloud_fires fire set
    last_status = response.status_code,
    last_error = left(coalesce(response.error_msg,
      case when response.status_code >= 300 then response.content end), 400)
    from net._http_response response
   where response.id = fire.request_id
     and fire.last_status is null
     and fire.request_id is not null;

  for v_report in
    select pending.*
      from private.problem_report_cloud_pending(v_now) pending
     where pending.claimable and pending.due_at <= v_now
     order by pending.due_at, pending.report_no
     -- Una tarea acepta 30 llamadas por hora: cinco por minuto basta y sobra.
     limit 5
  loop
    if v_report.fires_in_round >= 3 then
      update public.problem_reports set
        status = 'needs_owner',
        reply = 'No alcancé a empezar a revisarlo: la sesión de Claude en la nube no partió. Ya le llegó el aviso al dueño.',
        resolved_version = null,
        closed_at = v_now, claimed_by = null, claimed_at = null, lease_expires_at = null,
        feedback = null, feedback_note = null, feedback_at = null,
        timeline = private.problem_report_timeline_add(
          timeline, 'needs_owner', 'La nube no tomó el reporte en tres llamadas', v_now)
      where id = v_report.report_id
        and (status = 'agreed' or (status = 'in_review' and lease_expires_at < v_now));
      if found then
        perform private.problem_report_notify(v_report.report_id, 'needs_owner');
        v_gave_up := v_gave_up + 1;
      end if;
      continue;
    end if;

    v_token := null;
    begin
      select secret.decrypted_secret
        into v_token
        from vault.decrypted_secrets secret
       where secret.name = v_report.token_secret
         and nullif(secret.decrypted_secret, '') is not null
       order by secret.created_at desc
       limit 1;
    exception
      when others then
        v_token := null;
    end;

    v_request := null;
    if v_token is not null then
      v_request := net.http_post(
        url := v_report.fire_url,
        headers := jsonb_build_object(
          'Content-Type', 'application/json',
          'Authorization', 'Bearer ' || v_token,
          'anthropic-version', '2023-06-01',
          'anthropic-beta', 'experimental-cc-routine-2026-04-01'
        ),
        -- Sólo el número y el id: lo demás lo lee la sesión con la
        -- credencial de la base, como el vigilante.
        body := jsonb_build_object(
          'text', 'Reporte N°' || v_report.report_no || ' ('
            || case when v_report.status = 'agreed' then 'acordado' else 'plazo vencido' end
            || '): ' || v_report.report_id::text
        ),
        timeout_milliseconds := 15000
      );
      v_fired := v_fired + 1;
    else
      -- Sin llave no hay llamada, pero la vuelta cuenta igual: a la tercera
      -- el dueño se entera de que falta.
      v_without_token := v_without_token + 1;
    end if;

    insert into private.problem_report_cloud_fires as fire
      (report_id, round_key, fires, fired_at, request_id, last_status, last_error)
    values (v_report.report_id, v_report.round_key, 1, v_now, v_request, null,
            case when v_request is null then 'Falta el secreto ' || v_report.token_secret || ' en Vault' end)
    on conflict (report_id) do update set
      round_key = excluded.round_key,
      fires = case when fire.round_key = excluded.round_key then fire.fires + 1 else 1 end,
      fired_at = excluded.fired_at,
      request_id = excluded.request_id,
      last_status = null,
      last_error = excluded.last_error;
  end loop;

  return jsonb_build_object('fired', v_fired, 'gave_up', v_gave_up, 'without_token', v_without_token);
end;
$$;

comment on function public.problem_reports_cloud_run_v1() is
  'El trabajador problem_reports_cloud (20261211192000): llama a la tarea en la nube de cada reporte que espera, vuelve a llamar a los 20 minutos si nadie lo tomó, y a la cuarta lo cierra como needs_owner con aviso.';

-- ---------------------------------------------------------------------------
-- 4. Se suma a la pasada de cada minuto: su nombre, su rama y su reloj. El
--    resto de las tres funciones queda como en 20261209234100.
-- ---------------------------------------------------------------------------

create or replace function public.work_workers_internal()
returns text[]
language sql
immutable
set search_path = pg_catalog
as $$
  select array[
    'catalog_search',
    'mail_states',
    'mercadopago',
    'problem_reports_cloud',
    'storefront_publication',
    'supplier_orders',
    'transactional_email',
    'whatsapp_outbox',
    'workshop_notices'
  ];
$$;

create or replace function public.work_run_internal(p_worker text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return jsonb_build_object('rebuilt', public.catalog_search_documents_refresh_v1());
    when 'mail_states' then
      return public.mail_states_settle_v1();
    when 'mercadopago' then
      return jsonb_build_object('request_id', public.invoke_mercadopago_preference_worker());
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_run_v1();
    when 'storefront_publication' then
      return jsonb_build_object('request_id', private.invoke_storefront_publication_dispatcher());
    when 'supplier_orders' then
      return public.process_supplier_order_dispatches_v1();
    when 'transactional_email' then
      return jsonb_build_object('request_id', public.invoke_transactional_email_worker());
    when 'whatsapp_outbox' then
      -- Recovery first, as in the job this replaces: what it puts back in
      -- the queue leaves in the same call.
      perform public.recover_whatsapp_outbox_v1();
      return jsonb_build_object('dispatched', public.dispatch_whatsapp_outbox_v1());
    when 'workshop_notices' then
      return public.process_workshop_customer_notices_v1();
    else
      return jsonb_build_object('unknown_worker', p_worker);
  end case;
end;
$$;

create or replace function public.work_next_due_internal(p_worker text, p_now timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return public.catalog_search_next_due_internal(p_now);
    when 'mail_states' then
      return public.mail_states_next_due_internal(p_now);
    when 'mercadopago' then
      return public.mercadopago_next_due_internal(p_now);
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_next_due_internal(p_now);
    when 'storefront_publication' then
      return public.storefront_publication_next_due_internal(p_now);
    when 'supplier_orders' then
      return public.supplier_orders_next_due_internal(p_now);
    when 'transactional_email' then
      return public.transactional_email_next_due_internal(p_now);
    when 'whatsapp_outbox' then
      return public.whatsapp_outbox_next_due_internal(p_now);
    when 'workshop_notices' then
      return public.workshop_notices_next_due_internal(p_now);
    else
      return null;
  end case;
end;
$$;

do $$
declare
  v_function text;
begin
  foreach v_function in array array[
    'public.problem_reports_cloud_next_due_internal(timestamptz)',
    'public.problem_reports_cloud_run_v1()',
    'public.work_workers_internal()',
    'public.work_run_internal(text)',
    'public.work_next_due_internal(text, timestamptz)'
  ]
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', v_function);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Quién avisa: el reporte que queda acordado (nuevo, soltado, reabierto o
--    devuelto por el dueño) y el taller que enciende su tarea.
-- ---------------------------------------------------------------------------

drop trigger if exists work_wake_insert on public.problem_reports;
create trigger work_wake_insert after insert on public.problem_reports
  for each row when (new.status = 'agreed')
  execute function public.work_wake_from_row('problem_reports_cloud');

drop trigger if exists work_wake_update on public.problem_reports;
create trigger work_wake_update after update of status on public.problem_reports
  for each row when (old.status is distinct from new.status and new.status = 'agreed')
  execute function public.work_wake_from_row('problem_reports_cloud');

drop trigger if exists work_wake_change on private.problem_report_cloud_targets;
create trigger work_wake_change after insert or update on private.problem_report_cloud_targets
  for each row when (new.enabled)
  execute function public.work_wake_from_row('problem_reports_cloud');

-- Lo que ya espera cuando esto entra.
insert into public.work_wakeups (worker, source) values ('problem_reports_cloud', 'install');

commit;
