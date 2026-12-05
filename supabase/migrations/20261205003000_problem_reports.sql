-- 20261205003000: reportes de problemas que el asistente afina con quien los
-- vio y que Claude Code atiende solo en el Mac del taller.
--
-- El dueño, 2026-12-04: por la diferencia de horario muchas veces duerme
-- cuando su coworker encuentra un problema. Pidió que el asistente del ERP
-- «ponga un poco en duda ese problema, haga algunas preguntas, lo refine»
-- con datos reales hasta llegar a un punto común, y que recién ahí una sesión
-- de Claude en su Mac lo arregle y conteste por el ERP. Los arreglos a lo que
-- reporta el coworker se publican solos (AGENT_ROOT_FIX_PLAN.md §3).
--
-- Lo que había: `bug_reports`, un formulario del módulo «Debug» donde se
-- elegía el módulo de una lista escrita a mano. Tiene 4 filas (febrero a
-- abril de 2026) y ninguna se resolvió: un reporte que no le llega a nadie
-- que actúe se queda ahí. Esta migración no lo toca; el formulario se retira
-- con la versión de la app que trae el reporte por el asistente.
--
-- Cómo queda:
--   1. El asistente, en modo reporte, conversa y lee datos (sólo lectura).
--      Cuando los dos están de acuerdo llama `prepare_problem_report`: eso
--      deja una aprobación `create_problem_report` (10 minutos), como las de
--      tarea o diagnóstico, con la tarjeta «El problema, como lo entendimos».
--   2. «Sí, ese es el problema» aprueba: `assistant_apply_approval_v2` delega
--      en `assistant_apply_problem_report_approval_v1`, que crea el reporte
--      en estado `agreed` con su número correlativo por taller.
--   3. Un reporte que queda `agreed` manda un aviso SIN contenido al tema
--      público `agent-wake:problem-reports`. El vigilante del Mac (sin IA)
--      escucha ese tema y, al oírlo, toma el reporte con
--      `private.problem_report_claim_v1`, que es la única forma de leer su
--      contenido fuera del ERP. Nada viaja por el tema público: sólo «hay
--      uno».
--   4. La sesión de Claude Code anota avances (`progress`) y termina con una
--      respuesta (`finish`): arreglado, respondido, espera al dueño o falló.
--      Al terminar quedan un aviso del ERP y un push para quien reportó y
--      para el dueño (`tenants.owner_email`).
--   5. Quien reportó dice «Sí, quedó bien» o «Todavía falla»; lo segundo lo
--      reabre (hasta tres intentos; después espera al dueño).
--
-- La app lee `problem_reports` con su propia RLS: quien reportó ve los
-- suyos; quien administra el taller, todos. Nadie escribe la tabla directo:
-- sólo las funciones de abajo.
--
-- Locks: tablas nuevas; CREATE OR REPLACE de cuatro funciones del asistente
-- y un ALTER de la restricción de acciones de `assistant_approvals`
-- (ACCESS EXCLUSIVE breve sobre una tabla de 0 filas pendientes en minutos).
-- Recuperación: drop de las tablas y funciones nuevas, y volver a aplicar
-- los cuerpos vivos de assistant_apply_approval_v2, assistant_cards_valid_v1
-- y assistant_tool_receipt_contract_internal_v1 (guardados en el plan de la
-- migración, 20261205003000) y la restricción de acciones sin
-- 'create_problem_report'.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. La tabla
-- ---------------------------------------------------------------------------

create table public.problem_reports (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  report_no integer not null check (report_no > 0),
  reported_by uuid not null references auth.users(id),
  reporter_name text not null check (octet_length(reporter_name) between 1 and 160),
  kind text not null check (kind in ('broken', 'data_mismatch', 'missing', 'idea')),
  title text not null check (octet_length(title) between 3 and 160),
  statement text not null check (octet_length(statement) between 10 and 500),
  evidence jsonb not null default '[]'::jsonb
    check (jsonb_typeof(evidence) = 'array' and jsonb_array_length(evidence) <= 4),
  context jsonb not null default '{}'::jsonb check (jsonb_typeof(context) = 'object'),
  thread_id uuid references public.assistant_threads(id) on delete set null,
  approval_id uuid unique references public.assistant_approvals(id) on delete set null,
  status text not null default 'agreed'
    check (status in ('agreed', 'in_review', 'resolved', 'answered', 'needs_owner', 'failed')),
  claimed_by text check (claimed_by is null or octet_length(claimed_by) between 1 and 80),
  claimed_at timestamptz,
  lease_expires_at timestamptz,
  attempts integer not null default 0 check (attempts between 0 and 20),
  reply text check (reply is null or octet_length(reply) between 1 and 2000),
  resolved_version text check (resolved_version is null or resolved_version ~ '^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,4}$'),
  closed_at timestamptz,
  feedback text check (feedback is null or feedback in ('ok', 'still_failing')),
  feedback_note text check (feedback_note is null or octet_length(feedback_note) between 1 and 1000),
  feedback_at timestamptz,
  timeline jsonb not null default '[]'::jsonb
    check (jsonb_typeof(timeline) = 'array' and jsonb_array_length(timeline) <= 60),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (tenant_id, report_no),
  -- Un reporte en revisión tiene dueño y plazo; fuera de revisión, ninguno.
  check ((status = 'in_review') = (claimed_by is not null and lease_expires_at is not null)),
  -- Un reporte cerrado dice qué pasó y cuándo.
  check ((status in ('resolved', 'answered', 'needs_owner', 'failed')) = (closed_at is not null)),
  check (status not in ('resolved', 'answered', 'needs_owner') or reply is not null),
  check ((feedback is null) = (feedback_at is null))
);

comment on table public.problem_reports is
  'Problemas que alguien del taller reportó por el asistente y acordó con él («Sí, ese es el problema»). Los atiende Claude Code en el Mac del taller: agreed → in_review → resolved / answered / needs_owner / failed. La app los lee con RLS; nadie los escribe directo (20261205003000).';
comment on column public.problem_reports.kind is
  'broken: algo falla. data_mismatch: un dato no cuadra. missing: falta algo. idea: una mejora.';
comment on column public.problem_reports.context is
  'Dónde estaba quien reportó, tal como lo dijo la app: screen, route, appVersion, platform. Nunca lo escribe el modelo.';
comment on column public.problem_reports.timeline is
  'Los pasos que se le muestran a quien reportó, en orden: [{at, kind, text}]. kind ∈ agreed, claimed, cause_found, fix_tested, published, note, resolved, answered, needs_owner, failed, feedback_ok, reopened.';

create index problem_reports_reporter_idx
  on public.problem_reports (tenant_id, reported_by, created_at desc);
create index problem_reports_open_idx
  on public.problem_reports (tenant_id, created_at)
  where status in ('agreed', 'in_review');

alter table public.problem_reports enable row level security;

create policy problem_reports_select on public.problem_reports
  for select to authenticated
  using (
    tenant_id = (select public.user_tenant_id())
    and (
      reported_by = (select auth.uid())
      or (select public.can_manage_tenant_users((select public.user_tenant_id())))
    )
  );

revoke all on table public.problem_reports from public, anon, authenticated;
grant select on table public.problem_reports to authenticated;
grant all on table public.problem_reports to service_role;
do $grant$
begin
  if exists (select 1 from pg_roles where rolname = 'codex_test_runner') then
    execute 'grant select on table public.problem_reports to codex_test_runner';
  end if;
end
$grant$;

create trigger problem_reports_updated_at
  before update on public.problem_reports
  for each row execute function public.set_updated_at();

-- La app escucha el tema de su taller y el propio: un reporte que cambia se
-- vuelve a leer con RLS. Mismo contrato que las demás tablas (20261204090000).
create trigger table_changes_broadcast_insert after insert on public.problem_reports
  referencing new table as changed_rows for each statement
  execute function public.broadcast_table_changes('user:reported_by');
create trigger table_changes_broadcast_update after update on public.problem_reports
  referencing new table as changed_rows for each statement
  execute function public.broadcast_table_changes('user:reported_by');
create trigger table_changes_broadcast_delete after delete on public.problem_reports
  referencing old table as changed_rows for each statement
  execute function public.broadcast_table_changes('user:reported_by');

-- ---------------------------------------------------------------------------
-- 2. Piezas internas
-- ---------------------------------------------------------------------------

create or replace function private.problem_report_context_valid(p_context jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog, pg_temp
as $$
  select coalesce(
    jsonb_typeof(p_context) = 'object'
    and (select count(*) from jsonb_object_keys(p_context)) = 4
    and p_context ?& array['screen', 'route', 'appVersion', 'platform']
    and jsonb_typeof(p_context -> 'screen') = 'string'
    and octet_length(p_context ->> 'screen') between 1 and 120
    and jsonb_typeof(p_context -> 'route') = 'string'
    and octet_length(p_context ->> 'route') between 1 and 200
    and (p_context ->> 'route') ~ '^/'
    and jsonb_typeof(p_context -> 'appVersion') = 'string'
    and (p_context ->> 'appVersion') ~ '^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,4}([+][0-9]{1,6})?$'
    and p_context ->> 'platform' in ('macos', 'windows', 'linux', 'android', 'ios', 'web'),
    false
  )
$$;

-- Un borrador del modelo vale si cada campo tiene la forma que la tarjeta y
-- la tabla aceptan. Lo usan quien prepara y quien aprueba: la misma regla.
create or replace function private.problem_report_draft_valid(p_draft jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog, pg_temp
as $$
  select coalesce(
    jsonb_typeof(p_draft) = 'object'
    and not exists (
      select 1 from jsonb_object_keys(p_draft) key
       where key not in ('kind', 'title', 'statement', 'evidence', 'context')
    )
    and p_draft ->> 'kind' in ('broken', 'data_mismatch', 'missing', 'idea')
    and jsonb_typeof(p_draft -> 'title') = 'string'
    and octet_length(btrim(p_draft ->> 'title')) between 3 and 160
    and jsonb_typeof(p_draft -> 'statement') = 'string'
    and octet_length(btrim(p_draft ->> 'statement')) between 10 and 500
    and jsonb_typeof(p_draft -> 'evidence') = 'array'
    and jsonb_array_length(p_draft -> 'evidence') <= 4
    and not exists (
      select 1 from jsonb_array_elements(p_draft -> 'evidence') line
       where jsonb_typeof(line) <> 'string'
          or octet_length(btrim(line #>> '{}')) not between 1 and 64
    )
    and private.problem_report_context_valid(p_draft -> 'context'),
    false
  )
$$;

-- El nombre con que el taller conoce a una persona: su ficha de trabajador,
-- o la parte de su correo antes de la arroba.
create or replace function private.problem_report_person_name(p_tenant_id uuid, p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = pg_catalog, public, auth, pg_temp
as $$
  select coalesce(
    (select nullif(btrim(concat_ws(' ', employee.first_name, employee.last_name)), '')
       from public.user_profiles profile
       join public.employees employee
         on employee.tenant_id = profile.tenant_id
        and (employee.id = profile.employee_id
             or (profile.employee_id is null and employee.user_id = profile.user_id))
      where profile.tenant_id = p_tenant_id and profile.user_id = p_user_id
      limit 1),
    (select nullif(split_part(auth_user.email, '@', 1), '')
       from auth.users auth_user where auth_user.id = p_user_id),
    'Alguien del taller'
  )
$$;

create or replace function private.problem_report_timeline_add(
  p_timeline jsonb,
  p_kind text,
  p_text text,
  p_at timestamptz
)
returns jsonb
language sql
immutable
set search_path = pg_catalog, pg_temp
as $$
  -- Los últimos 60 pasos: un reporte que pasa de eso ya no se lee entero.
  select coalesce(jsonb_agg(step order by ordinality), '[]'::jsonb)
    from (
      select step, ordinality
        from jsonb_array_elements(
               coalesce(p_timeline, '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
                 'at', to_char(p_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
                 'kind', p_kind,
                 'text', nullif(btrim(coalesce(p_text, '')), '')
               ))
             ) with ordinality as step(step, ordinality)
       order by ordinality desc
       limit 60
    ) kept
$$;

revoke all on function private.problem_report_draft_valid(jsonb) from public, anon, authenticated, service_role;
revoke all on function private.problem_report_context_valid(jsonb) from public, anon, authenticated, service_role;
revoke all on function private.problem_report_person_name(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.problem_report_timeline_add(jsonb, text, text, timestamptz) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. El despertador del Mac: un aviso sin contenido por un tema público
-- ---------------------------------------------------------------------------

-- Público a propósito: el vigilante del Mac no inicia sesión como nadie del
-- taller. Por eso no lleva nada: ni id, ni taller, ni texto. Sólo «hay un
-- reporte esperando»; el contenido se lee con la credencial de la base.
create or replace function private.problem_report_wake()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then
    return null;
  end if;
  if exists (select 1 from changed_rows where status = 'agreed') then
    perform realtime.send('{}'::jsonb, 'waiting', 'agent-wake:problem-reports', false);
  end if;
  return null;
end;
$$;

revoke all on function private.problem_report_wake() from public, anon, authenticated, service_role;

create trigger problem_reports_wake_insert after insert on public.problem_reports
  referencing new table as changed_rows for each statement
  execute function private.problem_report_wake();
create trigger problem_reports_wake_update after update on public.problem_reports
  referencing new table as changed_rows for each statement
  execute function private.problem_report_wake();

-- ---------------------------------------------------------------------------
-- 4. Avisos: al terminar, a quien reportó y al dueño
-- ---------------------------------------------------------------------------

-- Mismo contrato que los demás avisos al teléfono (20261204020000): el
-- secreto vive en Vault, sin secreto no se encola el push y un fallo del push
-- nunca hace fallar el aviso del ERP. Cada aviso es de una persona, así que
-- su entity_id es propio (la unicidad es por tipo y entidad).
create or replace function private.problem_report_notify(p_report_id uuid, p_event text)
returns integer
language plpgsql
security definer
set search_path = public, vault, net, pg_catalog
as $$
declare
  v_report record;
  v_recipient uuid;
  v_notice_id uuid;
  v_created integer := 0;
  v_secret text;
  v_title text;
  v_body text;
  v_severity text;
begin
  select report.id, report.tenant_id, report.report_no, report.reported_by,
         report.reporter_name, report.title, report.status, report.reply
    into v_report
    from public.problem_reports report
   where report.id = p_report_id;
  if not found then
    return 0;
  end if;

  v_title := case p_event
    when 'resolved' then 'Reporte ' || v_report.report_no || ' arreglado'
    when 'answered' then 'Reporte ' || v_report.report_no || ' respondido'
    when 'needs_owner' then 'Reporte ' || v_report.report_no || ' espera al dueño'
    when 'failed' then 'Reporte ' || v_report.report_no || ' no se pudo arreglar solo'
    else null end;
  if v_title is null then
    return 0;
  end if;
  v_severity := case p_event when 'resolved' then 'success'
    when 'answered' then 'info' else 'warning' end;
  v_body := left(v_report.title || coalesce(' — ' || v_report.reply, ''), 480);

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

  for v_recipient in
    select distinct recipient
      from (
        select v_report.reported_by as recipient
        union all
        select auth_user.id
          from public.tenants tenant
          join auth.users auth_user
            on lower(auth_user.email) = lower(tenant.owner_email)
          join public.user_profiles profile
            on profile.user_id = auth_user.id
           and profile.tenant_id = tenant.id
           and coalesce(profile.is_active, true)
         where tenant.id = v_report.tenant_id
      ) recipients
     where recipient is not null
  loop
    insert into public.erp_notifications (
      tenant_id, type, title, body, route, entity_type, entity_id,
      severity, data, recipient_user_id, occurred_at
    ) values (
      v_report.tenant_id,
      'problem_report_' || p_event,
      v_title,
      v_body,
      '/asistente/reportes/' || v_report.id::text,
      'problem_report_notice',
      gen_random_uuid(),
      v_severity,
      jsonb_build_object('reportId', v_report.id, 'reportNo', v_report.report_no),
      v_recipient,
      clock_timestamp()
    )
    returning id into v_notice_id;
    v_created := v_created + 1;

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
            'record', jsonb_build_object('id', v_notice_id, 'tenant_id', v_report.tenant_id)
          ),
          timeout_milliseconds := 5000
        );
      exception
        when others then
          raise warning 'Problem report push could not be queued';
      end;
    end if;
  end loop;
  return v_created;
end;
$$;

revoke all on function private.problem_report_notify(uuid, text) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. El asistente prepara el reporte: una aprobación de 10 minutos
-- ---------------------------------------------------------------------------

alter table public.assistant_approvals
  drop constraint if exists assistant_approvals_action_name_check;
alter table public.assistant_approvals
  add constraint assistant_approvals_action_name_check
  check (action_name in ('create_task', 'update_diagnosis', 'add_workshop_item', 'create_problem_report'));

-- Igual que assistant_prepare_task_v1: la corrida y el intento del modelo
-- tienen que ser de quien pregunta; la misma llamada del modelo con los
-- mismos argumentos devuelve la misma aprobación. El contexto (pantalla,
-- ruta, versión, plataforma) lo pone el servidor con lo que dijo la app;
-- el modelo nunca lo escribe.
create or replace function public.assistant_prepare_problem_report_v1(
  p_kind text,
  p_title text,
  p_statement text,
  p_evidence jsonb,
  p_context jsonb,
  p_run_id uuid,
  p_provider_attempt_no integer,
  p_provider_call_hash text,
  p_arguments_hash text
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth', 'extensions', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_authority record;
  v_run record;
  v_attempt record;
  v_existing record;
  v_approval record;
  v_payload jsonb;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_current_authority_internal_v1() authority;

  v_payload := jsonb_build_object(
    'kind', p_kind,
    'title', btrim(coalesce(p_title, '')),
    'statement', btrim(coalesce(p_statement, '')),
    'evidence', coalesce((
      select jsonb_agg(to_jsonb(btrim(line #>> '{}')) order by ordinality)
        from jsonb_array_elements(
          case when jsonb_typeof(p_evidence) = 'array' then p_evidence else '[]'::jsonb end
        ) with ordinality as evidence(line, ordinality)
       where jsonb_typeof(line) = 'string'
    ), '[]'::jsonb),
    'context', p_context
  );
  if coalesce(jsonb_typeof(p_evidence), '') <> 'array'
     or (case when jsonb_typeof(p_evidence) = 'array' then jsonb_array_length(p_evidence) else -1 end)
        <> jsonb_array_length(v_payload -> 'evidence')
     or not private.problem_report_draft_valid(v_payload)
     or coalesce(p_provider_call_hash, '') !~ '^[0-9a-f]{64}$'
     or coalesce(p_arguments_hash, '') !~ '^[0-9a-f]{64}$'
     or p_provider_attempt_no is null or p_provider_attempt_no not between 1 and 42 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;

  select run.id, run.tenant_id, run.actor_user_id, run.thread_id
  into v_run
  from public.assistant_runs run
  where run.id = p_run_id
    and run.tenant_id = v_authority.tenant_id
    and run.actor_user_id = v_authority.actor_user_id
    and run.authority_fingerprint = v_authority.authority_fingerprint
    and run.status in ('running', 'waiting_tool')
    and run.expires_at > statement_timestamp();
  if not found then
    raise exception 'Assistant run is unavailable' using errcode = '42501';
  end if;
  select attempt.id into v_attempt
  from public.assistant_provider_attempts attempt
  where attempt.run_id = v_run.id
    and attempt.attempt_no = p_provider_attempt_no
    and attempt.status = 'succeeded'
    and attempt.finish_reason = 'tool_calls';
  if not found then
    raise exception 'Assistant provider attempt is unavailable'
      using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(
    'assistant:prepare-problem-report:' || v_run.id::text || ':' || p_provider_call_hash, 0
  ));
  select approval.id, approval.action_name, approval.state,
    approval.expires_at, approval.arguments_hash, approval.action_payload,
    approval.authority_fingerprint
  into v_existing
  from public.assistant_approvals approval
  where approval.run_id = v_run.id
    and approval.provider_call_hash = p_provider_call_hash
  for update;
  if found then
    if v_existing.arguments_hash <> p_arguments_hash
       or v_existing.action_payload <> v_payload
       or v_existing.authority_fingerprint <> v_authority.authority_fingerprint then
      raise exception 'AI preparation idempotency conflict' using errcode = '22023';
    end if;
    v_approval := v_existing;
  else
    insert into public.assistant_approvals (
      tenant_id, actor_user_id, thread_id, run_id, provider_attempt_id,
      provider_call_hash, arguments_hash, authority_fingerprint,
      action_name, action_payload, created_at, expires_at
    ) values (
      v_run.tenant_id, v_run.actor_user_id, v_run.thread_id, v_run.id,
      v_attempt.id, p_provider_call_hash, p_arguments_hash,
      v_authority.authority_fingerprint, 'create_problem_report', v_payload,
      statement_timestamp(), statement_timestamp() + interval '10 minutes'
    ) returning id, action_name, state, expires_at, arguments_hash,
      action_payload, authority_fingerprint into v_approval;
  end if;

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id,
    'asOf', statement_timestamp(),
    'status', 'success',
    'items', jsonb_build_array(jsonb_build_object(
      'approvalId', v_approval.id,
      'action', v_approval.action_name,
      'state', v_approval.state,
      'kind', v_payload ->> 'kind',
      'title', v_payload ->> 'title',
      'statement', v_payload ->> 'statement',
      'evidence', v_payload -> 'evidence',
      'expiresAt', to_char(v_approval.expires_at at time zone 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
    )),
    'resultCount', 1,
    'hasMore', false
  );
end;
$function$;

revoke all on function public.assistant_prepare_problem_report_v1(text, text, text, jsonb, jsonb, uuid, integer, text, text)
  from public, anon, authenticated, service_role;
grant execute on function public.assistant_prepare_problem_report_v1(text, text, text, jsonb, jsonb, uuid, integer, text, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 6. «Sí, ese es el problema»: la aprobación crea el reporte
-- ---------------------------------------------------------------------------

-- El mismo recorrido que la rama general de assistant_apply_approval_v2:
-- bloqueo por acción del cliente, idempotencia, corrida terminada, recibo y
-- estado de la tarjeta en el mensaje. Lo propio: el número correlativo del
-- taller, el nombre de quien reportó y el primer paso «acordado».
create or replace function public.assistant_apply_problem_report_approval_v1(
  p_approval_id uuid,
  p_action text,
  p_client_action_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth', 'extensions', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_authority record; v_approval record; v_run record; v_payload jsonb;
  v_response jsonb; v_result jsonb; v_final_state text;
  v_now timestamptz := statement_timestamp();
  v_report_id uuid; v_report_no integer;
  v_receipt_id uuid; v_receipt_ordinal integer; v_action_call_hash text;
  v_output_hash text;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_current_authority_internal_v1() authority;
  if p_approval_id is null or p_client_action_id is null
     or p_action not in ('approve', 'discard') then
    raise exception 'Invalid approval action' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'assistant:approval-action:' || v_authority.actor_user_id::text || ':'
      || p_client_action_id::text, 0
  ));
  if exists (select 1 from public.assistant_approvals other
    where other.tenant_id = v_authority.tenant_id
      and other.actor_user_id = v_authority.actor_user_id
      and other.client_action_id = p_client_action_id and other.id <> p_approval_id
  ) then raise exception 'Approval action id was already used' using errcode = '22023'; end if;
  select approval.id, approval.run_id, approval.thread_id, approval.provider_attempt_id,
    approval.arguments_hash, approval.authority_fingerprint,
    approval.action_name, approval.action_payload, approval.state,
    approval.expires_at, approval.client_action_id, approval.decision,
    approval.decision_response
  into v_approval from public.assistant_approvals approval
  where approval.id = p_approval_id and approval.tenant_id = v_authority.tenant_id
    and approval.actor_user_id = v_authority.actor_user_id
  for update;
  if not found or v_approval.authority_fingerprint <> v_authority.authority_fingerprint
     or v_approval.action_name <> 'create_problem_report' then
    raise exception 'Approval is unavailable' using errcode = '42501';
  end if;
  if v_approval.state <> 'pending' then
    if v_approval.client_action_id = p_client_action_id
       and v_approval.decision = p_action
       and v_approval.decision_response is not null then
      return v_approval.decision_response;
    end if;
    raise exception 'Approval was already consumed' using errcode = '22023';
  end if;
  select run.id, run.status into v_run from public.assistant_runs run
  where run.id = v_approval.run_id and run.tenant_id = v_authority.tenant_id
    and run.actor_user_id = v_authority.actor_user_id
    and run.authority_fingerprint = v_authority.authority_fingerprint
  for update;
  if not found or v_run.status <> 'succeeded' then
    raise exception 'Approval run is unavailable' using errcode = '42501';
  end if;
  if v_approval.expires_at <= v_now then v_final_state := 'expired';
  elsif p_action = 'discard' then v_final_state := 'discarded';
  else v_final_state := 'approved'; end if;

  if v_final_state <> 'approved' then
    v_response := jsonb_build_object(
      'authorityTenantId', v_authority.tenant_id, 'actorUserId', v_authority.actor_user_id,
      'approvalId', v_approval.id, 'clientActionId', p_client_action_id,
      'approvalState', v_final_state, 'action', v_approval.action_name, 'result', null
    );
    update public.assistant_approvals set state = v_final_state,
      client_action_id = p_client_action_id, decision = p_action,
      decision_response = v_response, decided_at = v_now, updated_at = v_now
    where id = v_approval.id;
  else
    v_payload := v_approval.action_payload;
    if not private.problem_report_draft_valid(v_payload) then
      raise exception 'Approval payload is invalid' using errcode = '22023';
    end if;
    perform pg_advisory_xact_lock(hashtextextended(
      'problem-report-no:' || v_authority.tenant_id::text, 0
    ));
    select coalesce(max(report.report_no), 0) + 1 into v_report_no
      from public.problem_reports report
     where report.tenant_id = v_authority.tenant_id;
    insert into public.problem_reports (
      tenant_id, report_no, reported_by, reporter_name, kind, title, statement,
      evidence, context, thread_id, approval_id, status, timeline,
      created_at, updated_at
    ) values (
      v_authority.tenant_id, v_report_no, v_authority.actor_user_id,
      private.problem_report_person_name(v_authority.tenant_id, v_authority.actor_user_id),
      v_payload ->> 'kind', btrim(v_payload ->> 'title'), btrim(v_payload ->> 'statement'),
      v_payload -> 'evidence', v_payload -> 'context', v_approval.thread_id,
      v_approval.id, 'agreed',
      private.problem_report_timeline_add('[]'::jsonb, 'agreed', null, v_now),
      v_now, v_now
    ) returning id into v_report_id;
    select jsonb_build_object(
      'entityId', report.id, 'reportNo', report.report_no, 'title', report.title,
      'status', report.status,
      'createdAt', to_char(report.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
    ) into strict v_result
    from public.problem_reports report
    where report.id = v_report_id and report.tenant_id = v_authority.tenant_id;

    v_response := jsonb_build_object(
      'authorityTenantId', v_authority.tenant_id, 'actorUserId', v_authority.actor_user_id,
      'approvalId', v_approval.id, 'clientActionId', p_client_action_id,
      'approvalState', 'approved', 'action', v_approval.action_name, 'result', v_result
    );
    v_action_call_hash := encode(extensions.digest(convert_to(
      'assistant:approval-action:' || p_client_action_id::text, 'UTF8'
    ), 'sha256'), 'hex');
    v_output_hash := encode(extensions.digest(convert_to(v_result::text, 'UTF8'),
      'sha256'), 'hex');
    select coalesce(max(receipt.ordinal), 0) + 1 into v_receipt_ordinal
    from public.assistant_tool_receipts receipt where receipt.run_id = v_run.id;
    insert into public.assistant_tool_receipts (
      tenant_id, actor_user_id, run_id, provider_attempt_id, ordinal,
      provider_call_hash, tool_name, tool_version, risk, policy_decision, status,
      arguments_hash, output_hash, result_count, output_bytes, approval_used,
      read_back_verified, failure_code, started_at, completed_at
    ) values (
      v_authority.tenant_id, v_authority.actor_user_id, v_run.id,
      v_approval.provider_attempt_id, v_receipt_ordinal, v_action_call_hash,
      v_approval.action_name, 'v1', 'reversible_write', 'allowed', 'succeeded',
      v_approval.arguments_hash, v_output_hash, 1, octet_length(v_response::text),
      true, true, null, v_now, v_now
    ) returning id into v_receipt_id;
    update public.assistant_approvals set state = 'approved',
      client_action_id = p_client_action_id, decision = p_action,
      decision_response = v_response, created_entity_id = v_report_id,
      action_receipt_id = v_receipt_id, decided_at = v_now, updated_at = v_now
    where id = v_approval.id;
  end if;
  update public.assistant_messages message set cards = coalesce((
    select jsonb_agg(case when card.value #>> '{approvalRef,id}' = v_approval.id::text
      then jsonb_set(card.value, '{approvalRef,state}', to_jsonb(v_final_state), false)
      else card.value end order by card.ordinality)
    from jsonb_array_elements(message.cards) with ordinality card(value, ordinality)
  ), '[]'::jsonb)
  where message.run_id = v_run.id and exists (
    select 1 from jsonb_array_elements(message.cards) card
    where card #>> '{approvalRef,id}' = v_approval.id::text
  );
  return v_response;
end;
$function$;

-- La llama assistant_apply_approval_v2 (dueño postgres); nadie más.
revoke all on function public.assistant_apply_problem_report_approval_v1(uuid, text, uuid)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 7. Las tres funciones del asistente que conocen las acciones
-- ---------------------------------------------------------------------------
-- Cuerpos tomados de producción el 2026-12-04 (pg_get_functiondef) con sólo
-- las líneas marcadas 20261205003000 agregadas.

CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_cards_valid_v1(p_cards jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  v_card jsonb; v_chip jsonb; v_entity_ref jsonb; v_approval_ref jsonb;
  v_list_ref jsonb; v_list_entity_id jsonb; v_list_entity_ids text[];
  v_list_result_count integer; v_list_has_more boolean;
  v_supply_draft jsonb; v_supply_line jsonb; v_supply_predicate jsonb;
  v_supply_value jsonb; v_supply_line_refs text[]; v_supply_fields text[];
  v_kind text; v_destination text; v_expected_action text;
begin
  if p_cards is null or jsonb_typeof(p_cards) <> 'array'
     or jsonb_array_length(p_cards) > 6 then return false; end if;
  for v_card in select value from jsonb_array_elements(p_cards) element(value)
  loop
    if jsonb_typeof(v_card) <> 'object'
       or not (v_card ? 'kind' and v_card ? 'title'
         and v_card ? 'destination' and v_card ? 'chips')
       or jsonb_typeof(v_card -> 'kind') <> 'string'
       or jsonb_typeof(v_card -> 'title') <> 'string'
       or jsonb_typeof(v_card -> 'destination') <> 'string'
       or jsonb_typeof(v_card -> 'chips') <> 'array'
       or (v_card ? 'eyebrow' and jsonb_typeof(v_card -> 'eyebrow') <> 'string')
       or (v_card ? 'subtitle' and jsonb_typeof(v_card -> 'subtitle') <> 'string')
       or (v_card ? 'description' and jsonb_typeof(v_card -> 'description') <> 'string')
       or (v_card ? 'entityRef' and jsonb_typeof(v_card -> 'entityRef') <> 'object')
       or (v_card ? 'approvalRef' and jsonb_typeof(v_card -> 'approvalRef') <> 'object')
       or (v_card ? 'listRef' and jsonb_typeof(v_card -> 'listRef') <> 'object')
       or (v_card ? 'supplyNeedDraft'
         and jsonb_typeof(v_card -> 'supplyNeedDraft') <> 'object')
       or (v_card ? 'options' and jsonb_typeof(v_card -> 'options') <> 'array')
       or (v_card ? 'optionKind' and jsonb_typeof(v_card -> 'optionKind') <> 'string')
       or exists (select 1 from jsonb_object_keys(v_card) key where key not in (
         'kind','title','destination','eyebrow','subtitle','description',
         'chips','entityRef','approvalRef','listRef','supplyNeedDraft',
         'options','optionKind'
       )) then return false; end if;
    v_kind := v_card ->> 'kind'; v_destination := v_card ->> 'destination';
    if v_kind !~ '^[a-z][a-z0-9_]{0,31}$'
       or octet_length(v_kind) > 32
       or octet_length(v_card ->> 'title') not between 1 and 160
       or octet_length(coalesce(v_card ->> 'eyebrow','')) > 80
       or octet_length(coalesce(v_card ->> 'subtitle','')) > 240
       or octet_length(coalesce(v_card ->> 'description','')) > 500
       or not (
         (v_kind = 'customer' and v_destination = 'customers')
         or (v_kind = 'supplier' and v_destination = 'suppliers')
         or (v_kind in ('job','diagnosis_preview','workshop_item_preview')
           and v_destination = 'workshop_jobs')
         or (v_kind = 'sales_invoice' and v_destination = 'sales_invoices')
         or (v_kind in ('purchase_invoice','supply_need_draft')
           and v_destination = 'purchases')
         or (v_kind = 'inventory' and v_destination = 'inventory_products')
         or (v_kind in ('task','task_preview') and v_destination = 'tasks')
         or (v_kind = 'expense' and v_destination = 'expenses')
         or (v_kind in ('conversation','customer_contact')
           and v_destination = 'conversations')
         -- 20261205003000: el reporte de un problema y su borrador.
         or (v_kind in ('problem_report','problem_report_preview')
           and v_destination = 'problem_reports')
       ) or jsonb_array_length(v_card -> 'chips') > 4 then return false; end if;
    if v_card ? 'entityRef' then
      v_entity_ref := v_card -> 'entityRef';
      if v_kind in (
           'task_preview','diagnosis_preview','workshop_item_preview',
           'supply_need_draft','problem_report_preview'
         ) or v_card ? 'listRef' or v_card ? 'supplyNeedDraft'
         or not (v_entity_ref ? 'kind' and v_entity_ref ? 'id')
         or jsonb_typeof(v_entity_ref -> 'kind') <> 'string'
         or jsonb_typeof(v_entity_ref -> 'id') <> 'string'
         or exists (select 1 from jsonb_object_keys(v_entity_ref) key
           where key not in ('kind','id'))
         or lower(v_entity_ref ->> 'id') !~
           '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
         or not (
           (v_kind = 'customer' and v_entity_ref ->> 'kind' = 'customer')
           or (v_kind = 'supplier' and v_entity_ref ->> 'kind' = 'supplier')
           or (v_kind = 'job' and v_entity_ref ->> 'kind' = 'workshopJob')
           or (v_kind = 'sales_invoice' and v_entity_ref ->> 'kind' = 'salesInvoice')
           or (v_kind = 'purchase_invoice' and v_entity_ref ->> 'kind' = 'purchaseInvoice')
           or (v_kind = 'inventory' and v_entity_ref ->> 'kind' = 'product')
           or (v_kind = 'expense' and v_entity_ref ->> 'kind' = 'expense')
           or (v_kind = 'conversation' and v_entity_ref ->> 'kind' = 'conversation')
           -- La tarjeta de contacto apunta al cliente: desde ahí se abre su ficha.
           or (v_kind = 'customer_contact' and v_entity_ref ->> 'kind' = 'customer')
           or (v_kind = 'problem_report' and v_entity_ref ->> 'kind' = 'problemReport')
         ) then return false; end if;
    end if;
    -- Las opciones son excluyentes y cerradas: id, rótulo y la revisión que se
    -- mostrará antes de confirmar. Elegir una nunca ejecuta nada, así que aquí
    -- no viaja ninguna referencia ni acción: sólo texto que el operador leerá.
    if v_card ? 'options' then
      if jsonb_array_length(v_card -> 'options') > 6
         or coalesce(octet_length(v_card ->> 'optionKind'), 0) not between 1 and 40
         or exists (
           select 1 from jsonb_array_elements(v_card -> 'options') option
           where jsonb_typeof(option) <> 'object'
             or not (option ? 'id' and option ? 'label')
             or jsonb_typeof(option -> 'id') <> 'string'
             or jsonb_typeof(option -> 'label') <> 'string'
             or (option ? 'description'
               and jsonb_typeof(option -> 'description') <> 'string')
             or octet_length(option ->> 'id') not between 1 and 64
             or octet_length(option ->> 'label') not between 1 and 80
             or coalesce(octet_length(option ->> 'description'), 0) > 600
             or exists (select 1 from jsonb_object_keys(option) key
               where key not in ('id','label','description'))
         ) then return false; end if;
    elsif v_card ? 'optionKind' then
      -- Una familia de opciones sin opciones no ofrece nada.
      return false;
    end if;
    if v_card ? 'listRef' then
      v_list_ref := v_card -> 'listRef';
      if v_kind <> 'inventory' or v_destination <> 'inventory_products'
         or v_card ? 'entityRef' or v_card ? 'approvalRef'
         or v_card ? 'supplyNeedDraft'
         or not (v_list_ref ? 'kind' and v_list_ref ? 'query'
           and v_list_ref ? 'availability' and v_list_ref ? 'resultCount'
           and v_list_ref ? 'hasMore' and v_list_ref ? 'entityIds'
           and v_list_ref ? 'autoOpen')
         or exists (select 1 from jsonb_object_keys(v_list_ref) key where key not in (
           'kind','query','availability','resultCount','hasMore','entityIds','autoOpen'
         ))
         or jsonb_typeof(v_list_ref -> 'kind') <> 'string'
         or jsonb_typeof(v_list_ref -> 'query') <> 'string'
         or jsonb_typeof(v_list_ref -> 'availability') <> 'string'
         or jsonb_typeof(v_list_ref -> 'resultCount') <> 'number'
         or jsonb_typeof(v_list_ref -> 'hasMore') <> 'boolean'
         or jsonb_typeof(v_list_ref -> 'autoOpen') <> 'boolean'
         or v_list_ref ->> 'kind' <> 'inventory'
         or octet_length(btrim(v_list_ref ->> 'query')) not between 1 and 240
         or v_list_ref ->> 'availability' not in (
           'any','in_stock','low_stock','out_of_stock'
         ) or v_list_ref ->> 'resultCount' !~ '^(0|[1-9]|10)$' then
        return false;
      end if;
      v_list_result_count := (v_list_ref ->> 'resultCount')::integer;
      v_list_has_more := (v_list_ref ->> 'hasMore')::boolean;
      if v_list_has_more then
        if v_list_ref -> 'entityIds' <> 'null'::jsonb then return false; end if;
      else
        if jsonb_typeof(v_list_ref -> 'entityIds') <> 'array'
           or jsonb_array_length(v_list_ref -> 'entityIds') <> v_list_result_count
          then return false; end if;
        v_list_entity_ids := array[]::text[];
        for v_list_entity_id in select value
          from jsonb_array_elements(v_list_ref -> 'entityIds') element(value)
        loop
          if jsonb_typeof(v_list_entity_id) <> 'string'
             or lower(v_list_entity_id #>> '{}') !~
               '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
             or lower(v_list_entity_id #>> '{}') = any(v_list_entity_ids)
            then return false; end if;
          v_list_entity_ids := array_append(
            v_list_entity_ids, lower(v_list_entity_id #>> '{}')
          );
        end loop;
      end if;
    end if;
    v_expected_action := case v_kind
      when 'task_preview' then 'create_task'
      when 'diagnosis_preview' then 'update_diagnosis'
      when 'workshop_item_preview' then 'add_workshop_item'
      when 'problem_report_preview' then 'create_problem_report'
      else null end;
    if v_expected_action is not null then
      if not (v_card ? 'approvalRef') or v_card ? 'listRef'
         or v_card ? 'supplyNeedDraft' then return false; end if;
      v_approval_ref := v_card -> 'approvalRef';
      if not (v_approval_ref ? 'id' and v_approval_ref ? 'action'
          and v_approval_ref ? 'state' and v_approval_ref ? 'expiresAt')
         or exists (select 1 from jsonb_object_keys(v_approval_ref) key
           where key not in ('id','action','state','expiresAt'))
         or jsonb_typeof(v_approval_ref -> 'id') <> 'string'
         or jsonb_typeof(v_approval_ref -> 'action') <> 'string'
         or jsonb_typeof(v_approval_ref -> 'state') <> 'string'
         or jsonb_typeof(v_approval_ref -> 'expiresAt') <> 'string'
         or lower(v_approval_ref ->> 'id') !~
           '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
         or v_approval_ref ->> 'action' <> v_expected_action
         or v_approval_ref ->> 'state' not in ('pending','approved','discarded','expired')
         or v_approval_ref ->> 'expiresAt' !~
           '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}([.]\d{1,6})?(Z|[+-]\d{2}:\d{2})$'
        then return false; end if;
    elsif v_card ? 'approvalRef' then return false; end if;

    if v_kind = 'supply_need_draft' then
      if not (v_card ? 'supplyNeedDraft') or v_card ? 'entityRef'
         or v_card ? 'approvalRef' or v_card ? 'listRef' then return false; end if;
      v_supply_draft := v_card -> 'supplyNeedDraft';
      if not (v_supply_draft ? 'profile' and v_supply_draft ? 'lines')
         or exists (select 1 from jsonb_object_keys(v_supply_draft) key
           where key not in ('profile','lines'))
         or jsonb_typeof(v_supply_draft -> 'profile') <> 'string'
         or v_supply_draft ->> 'profile' not in (
           'balanced','profitability','urgent_local'
         )
         or jsonb_typeof(v_supply_draft -> 'lines') <> 'array'
         or jsonb_array_length(v_supply_draft -> 'lines') not between 1 and 8
        then return false; end if;
      v_supply_line_refs := array[]::text[];
      for v_supply_line in select value
        from jsonb_array_elements(v_supply_draft -> 'lines') element(value)
      loop
        if jsonb_typeof(v_supply_line) <> 'object'
           or not (
             v_supply_line ? 'lineRef' and v_supply_line ? 'description'
             and v_supply_line ? 'productId' and v_supply_line ? 'productName'
             and v_supply_line ? 'productSku' and v_supply_line ? 'identityState'
             and v_supply_line ? 'quantity' and v_supply_line ? 'unit'
             and v_supply_line ? 'technicalPredicates'
             and v_supply_line ? 'preference' and v_supply_line ? 'clarification'
             and v_supply_line ? 'clarificationRequired'
           )
           or exists (select 1 from jsonb_object_keys(v_supply_line) key where key not in (
             'lineRef','description','productId','productName','productSku',
             'identityState','quantity','unit','technicalPredicates','preference',
             'clarification','clarificationRequired',
             -- Procedencia de categoria (fase A, 20260817150000).
             'categoryId','categoryPath','technicalFamily',
             -- Objetivo comercial elegido por la IA. Opcional, como las de
             -- arriba: las tarjetas anteriores no lo traen.
             'commercialTarget'
           ))
           or (v_supply_line ? 'commercialTarget' and not (
             jsonb_typeof(v_supply_line -> 'commercialTarget') = 'null'
             or (
               jsonb_typeof(v_supply_line -> 'commercialTarget') = 'object'
               -- Dominio cerrado, identico al de
               -- `supply_need_commercial_revisions`: un validador que admita
               -- mas que la tabla deja pasar tarjetas que el comando despues
               -- rechaza, y el operador ve fallar algo que la interfaz mostro
               -- como valido.
               and not exists (
                 select 1
                 from jsonb_object_keys(v_supply_line -> 'commercialTarget') key
                 where key not in (
                   'gama','preferredBrandId','maxLandedUnitCostNet',
                   'minGrossMarginRatio'
                 )
               )
               -- La moneda es server-owned y **no es representable**: una
               -- tarjeta que la traiga se rechaza, no se ignora.
               and not (v_supply_line -> 'commercialTarget' ? 'currencyCode')
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'gama')
                 or (v_supply_line -> 'commercialTarget' ->> 'gama')
                   in ('economica','media','alta')
               )
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'preferredBrandId')
                 or lower(
                   v_supply_line -> 'commercialTarget' ->> 'preferredBrandId'
                 ) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
               )
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'maxLandedUnitCostNet')
                 or (
                   jsonb_typeof(
                     v_supply_line -> 'commercialTarget' -> 'maxLandedUnitCostNet'
                   ) = 'number'
                   -- `between` deja fuera `NaN` e `Infinity`, que numeric
                   -- acepta y los dos son mayores que cero.
                   and (v_supply_line -> 'commercialTarget'
                     ->> 'maxLandedUnitCostNet')::numeric
                     between 0.0001 and 999999999
                 )
               )
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'minGrossMarginRatio')
                 or (
                   jsonb_typeof(
                     v_supply_line -> 'commercialTarget' -> 'minGrossMarginRatio'
                   ) = 'number'
                   and (v_supply_line -> 'commercialTarget'
                     ->> 'minGrossMarginRatio')::numeric between 0 and 1
                 )
               )
               -- Un objetivo vacio no es un objetivo: seria ruido que el
               -- comando tendria que distinguir de «no se pidio nada».
               and (v_supply_line -> 'commercialTarget') <> '{}'::jsonb
             )
           ))
           -- **Opcionales, no exigidas.** Las 18 tarjetas ya persistidas son
           -- anteriores a la fase A y no las traen; exigirlas convertiria esta
           -- migracion en una que rompe filas vivas. Presentes, se comprueban
           -- entera y explicitamente: la ausencia se distingue del null.
           or (v_supply_line ? 'categoryId' and not (
             jsonb_typeof(v_supply_line -> 'categoryId') = 'null'
             or (jsonb_typeof(v_supply_line -> 'categoryId') = 'string'
               and lower(v_supply_line ->> 'categoryId') ~
                 '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
           ))
           or (v_supply_line ? 'categoryPath' and (
             jsonb_typeof(v_supply_line -> 'categoryPath') not in ('null','string')
             or (jsonb_typeof(v_supply_line -> 'categoryPath') = 'string'
               and octet_length(btrim(v_supply_line ->> 'categoryPath'))
                 not between 1 and 500)
           ))
           or (v_supply_line ? 'technicalFamily' and (
             jsonb_typeof(v_supply_line -> 'technicalFamily') not in ('null','string')
             or (jsonb_typeof(v_supply_line -> 'technicalFamily') = 'string'
               and octet_length(btrim(v_supply_line ->> 'technicalFamily'))
                 not between 1 and 120)
           ))
           -- Sin identidad de categoria no hay ruta ni familia: una glosa sin
           -- nada detras seria una afirmacion que nada respalda. Misma regla
           -- que el cliente aplica en `validateSupplyNeedDraft`.
           or (coalesce(jsonb_typeof(v_supply_line -> 'categoryId'), 'null') = 'null'
             and (
               coalesce(jsonb_typeof(v_supply_line -> 'categoryPath'), 'null') <> 'null'
               or coalesce(jsonb_typeof(v_supply_line -> 'technicalFamily'), 'null') <> 'null'
             ))
           or jsonb_typeof(v_supply_line -> 'lineRef') <> 'string'
           or v_supply_line ->> 'lineRef' !~ '^line-[1-8]$'
           or v_supply_line ->> 'lineRef' = any(v_supply_line_refs)
           or jsonb_typeof(v_supply_line -> 'description') <> 'string'
           or octet_length(btrim(v_supply_line ->> 'description')) not between 1 and 2000
           or not (
             jsonb_typeof(v_supply_line -> 'productId') = 'null'
             or (jsonb_typeof(v_supply_line -> 'productId') = 'string'
               and lower(v_supply_line ->> 'productId') ~
                 '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
           )
           or jsonb_typeof(v_supply_line -> 'productName') not in ('null','string')
           or jsonb_typeof(v_supply_line -> 'productSku') not in ('null','string')
           or jsonb_typeof(v_supply_line -> 'identityState') <> 'string'
           or v_supply_line ->> 'identityState' not in ('unresolved','confirmed')
           or jsonb_typeof(v_supply_line -> 'quantity') <> 'number'
           or (v_supply_line ->> 'quantity')::numeric not between 0.001 and 999999
           or jsonb_typeof(v_supply_line -> 'unit') <> 'string'
           or octet_length(btrim(v_supply_line ->> 'unit')) not between 1 and 32
           or jsonb_typeof(v_supply_line -> 'technicalPredicates') <> 'array'
           or jsonb_array_length(v_supply_line -> 'technicalPredicates') > 8
           or jsonb_typeof(v_supply_line -> 'preference') not in ('null','string')
           or (jsonb_typeof(v_supply_line -> 'preference') = 'string'
             and octet_length(btrim(v_supply_line ->> 'preference')) not between 1 and 240)
           or jsonb_typeof(v_supply_line -> 'clarification') not in ('null','string')
           or (jsonb_typeof(v_supply_line -> 'clarification') = 'string'
             and octet_length(btrim(v_supply_line ->> 'clarification')) not between 1 and 500)
           or jsonb_typeof(v_supply_line -> 'clarificationRequired') <> 'boolean'
          then return false; end if;

        if v_supply_line ->> 'identityState' = 'unresolved' then
          if jsonb_typeof(v_supply_line -> 'productId') <> 'null'
             or jsonb_typeof(v_supply_line -> 'productName') <> 'null'
             or jsonb_typeof(v_supply_line -> 'productSku') <> 'null'
            then return false; end if;
        else
          if jsonb_typeof(v_supply_line -> 'productId') <> 'string'
             or jsonb_typeof(v_supply_line -> 'productName') <> 'string'
             or octet_length(btrim(v_supply_line ->> 'productName')) not between 1 and 500
             or (jsonb_typeof(v_supply_line -> 'productSku') = 'string'
               and octet_length(btrim(v_supply_line ->> 'productSku')) not between 1 and 160)
            then return false; end if;
        end if;
        if (v_supply_line ->> 'clarificationRequired')::boolean
           and (jsonb_typeof(v_supply_line -> 'clarification') <> 'string'
             or jsonb_typeof(v_supply_line -> 'productId') <> 'null')
          then return false; end if;

        v_supply_fields := array[]::text[];
        for v_supply_predicate in select value
          from jsonb_array_elements(v_supply_line -> 'technicalPredicates') element(value)
        loop
          if jsonb_typeof(v_supply_predicate) <> 'object'
             or not (v_supply_predicate ? 'field'
               and v_supply_predicate ? 'operator' and v_supply_predicate ? 'values')
             or exists (select 1 from jsonb_object_keys(v_supply_predicate) key
               where key not in ('field','operator','values'))
             or jsonb_typeof(v_supply_predicate -> 'field') <> 'string'
             or v_supply_predicate ->> 'field' !~ '^[a-z][a-z0-9_]{1,63}$'
             or v_supply_predicate ->> 'field' = any(v_supply_fields)
             or jsonb_typeof(v_supply_predicate -> 'operator') <> 'string'
             or v_supply_predicate ->> 'operator' not in (
               'eq','neq','lt','lte','gt','gte','between','in','contains'
             )
             or jsonb_typeof(v_supply_predicate -> 'values') <> 'array'
             or jsonb_array_length(v_supply_predicate -> 'values') not between 1 and 10
             or (v_supply_predicate ->> 'operator' = 'between'
               and jsonb_array_length(v_supply_predicate -> 'values') <> 2)
             or (v_supply_predicate ->> 'operator' not in ('between','in')
               and jsonb_array_length(v_supply_predicate -> 'values') <> 1)
            then return false; end if;
          for v_supply_value in select value
            from jsonb_array_elements(v_supply_predicate -> 'values') element(value)
          loop
            if jsonb_typeof(v_supply_value) not in ('string','number','boolean')
               or (jsonb_typeof(v_supply_value) = 'string'
                 and octet_length(v_supply_value #>> '{}') > 160)
              then return false; end if;
          end loop;
          v_supply_fields := array_append(
            v_supply_fields, v_supply_predicate ->> 'field'
          );
        end loop;
        v_supply_line_refs := array_append(
          v_supply_line_refs, v_supply_line ->> 'lineRef'
        );
      end loop;
    elsif v_card ? 'supplyNeedDraft' then return false; end if;

    for v_chip in select value from jsonb_array_elements(v_card -> 'chips') element(value)
    loop
      if jsonb_typeof(v_chip) <> 'string'
         or octet_length(v_chip #>> '{}') not between 1 and 64 then return false; end if;
    end loop;
  end loop;
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_apply_approval_v2(p_approval_id uuid, p_action text, p_client_action_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record; v_action_name text; v_legacy jsonb; v_approval record;
  v_run record; v_payload jsonb; v_response jsonb; v_result jsonb;
  v_final_state text; v_now timestamptz := statement_timestamp();
  v_job record; v_job_bike record; v_product record; v_invoice record;
  v_sheet jsonb; v_section jsonb; v_job_item_id uuid; v_affected_id uuid;
  v_receipt_id uuid; v_receipt_ordinal integer; v_action_call_hash text;
  v_output_hash text;
begin
  select authority.tenant_id,authority.actor_user_id,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_current_authority_internal_v1() authority;
  if p_approval_id is null or p_client_action_id is null
     or p_action not in ('approve','discard') then
    raise exception 'Invalid approval action' using errcode = '22023';
  end if;
  select approval.action_name into v_action_name
  from public.assistant_approvals approval
  where approval.id = p_approval_id and approval.tenant_id = v_authority.tenant_id
    and approval.actor_user_id = v_authority.actor_user_id
    and approval.authority_fingerprint = v_authority.authority_fingerprint;
  if not found then raise exception 'Approval is unavailable' using errcode = '42501'; end if;
  if v_action_name = 'create_task' then
    v_legacy := public.assistant_apply_task_approval_v1(
      p_approval_id,p_action,p_client_action_id
    );
    return jsonb_build_object(
      'authorityTenantId',v_legacy -> 'authorityTenantId',
      'actorUserId',v_legacy -> 'actorUserId','approvalId',v_legacy -> 'approvalId',
      'clientActionId',v_legacy -> 'clientActionId',
      'approvalState',v_legacy -> 'approvalState','action','create_task',
      'result',v_legacy -> 'task'
    );
  end if;
  -- 20261205003000: «Sí, ese es el problema» crea el reporte en su propia
  -- función, con el mismo recorrido de esta.
  if v_action_name = 'create_problem_report' then
    return public.assistant_apply_problem_report_approval_v1(
      p_approval_id,p_action,p_client_action_id
    );
  end if;
  if v_action_name not in ('update_diagnosis','add_workshop_item') then
    raise exception 'Approval is unavailable' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'assistant:approval-action:' || v_authority.actor_user_id::text || ':'
      || p_client_action_id::text,0
  ));
  if exists (select 1 from public.assistant_approvals other
    where other.tenant_id = v_authority.tenant_id
      and other.actor_user_id = v_authority.actor_user_id
      and other.client_action_id = p_client_action_id and other.id <> p_approval_id
  ) then raise exception 'Approval action id was already used' using errcode = '22023'; end if;
  select approval.id, approval.run_id, approval.provider_attempt_id,
    approval.arguments_hash, approval.authority_fingerprint,
    approval.action_name, approval.action_payload, approval.state,
    approval.expires_at, approval.client_action_id, approval.decision,
    approval.decision_response
  into v_approval from public.assistant_approvals approval
  where approval.id = p_approval_id and approval.tenant_id = v_authority.tenant_id
    and approval.actor_user_id = v_authority.actor_user_id
  for update;
  if not found or v_approval.authority_fingerprint <>
      v_authority.authority_fingerprint then
    raise exception 'Approval is unavailable' using errcode = '42501';
  end if;
  if v_approval.state <> 'pending' then
    if v_approval.client_action_id = p_client_action_id
       and v_approval.decision = p_action
       and v_approval.decision_response is not null then
      return v_approval.decision_response;
    end if;
    raise exception 'Approval was already consumed' using errcode = '22023';
  end if;
  select run.id,run.status into v_run from public.assistant_runs run
  where run.id = v_approval.run_id and run.tenant_id = v_authority.tenant_id
    and run.actor_user_id = v_authority.actor_user_id
    and run.authority_fingerprint = v_authority.authority_fingerprint
  for update;
  if not found or v_run.status <> 'succeeded' then
    raise exception 'Approval run is unavailable' using errcode = '42501';
  end if;
  if v_approval.expires_at <= v_now then v_final_state := 'expired';
  elsif p_action = 'discard' then v_final_state := 'discarded';
  else v_final_state := 'approved'; end if;
  if v_final_state <> 'approved' then
    v_response := jsonb_build_object(
      'authorityTenantId',v_authority.tenant_id,'actorUserId',v_authority.actor_user_id,
      'approvalId',v_approval.id,'clientActionId',p_client_action_id,
      'approvalState',v_final_state,'action',v_approval.action_name,'result',null
    );
    update public.assistant_approvals set state=v_final_state,
      client_action_id=p_client_action_id,decision=p_action,
      decision_response=v_response,decided_at=v_now,updated_at=v_now
    where id=v_approval.id;
  else
    v_payload := v_approval.action_payload;
    if jsonb_typeof(v_payload) <> 'object' then
      raise exception 'Approval payload is invalid' using errcode = '22023';
    end if;
    if v_approval.action_name = 'update_diagnosis' then
      if exists (select 1 from jsonb_object_keys(v_payload) key where key not in (
        'jobId','jobBikeId','jobNumber','bikeLabel','section','jsonKey','field',
        'fieldLabel','storedValue','previousValue','previousDisplay','newDisplay',
        'expectedUpdatedAt'
      )) then raise exception 'Approval payload is invalid' using errcode = '22023'; end if;
      select job.id,job.job_number,job.deleted_at,job.delivered_at,job.completed_at,
        job.status,status.code status_code,status.phase,status.triggers_delivery
      into v_job from public.mechanic_jobs job
      left join public.job_statuses status
        on status.id=job.status_id and status.tenant_id=job.tenant_id
      where job.id=(v_payload ->> 'jobId')::uuid
        and job.tenant_id=v_authority.tenant_id for update of job;
      if not found or v_job.job_number <> v_payload ->> 'jobNumber'
         or v_job.deleted_at is not null or v_job.delivered_at is not null
         or v_job.completed_at is not null or coalesce(v_job.phase,'in_progress')='complete'
         or coalesce(v_job.triggers_delivery,false)
         or upper(coalesce(v_job.status_code,v_job.status,'')) in (
           'CANCELADO','CANCELADA','ANULADO','ANULADA','CANCELLED','CANCELED',
           'ENTREGADO','ENTREGADA','DELIVERED','COMPLETADO','COMPLETADA',
           'FINALIZADO','FINALIZADA','COMPLETED','COMPLETE'
         ) then raise exception 'Workshop target is unavailable' using errcode='42501'; end if;
      select job_bike.id,job_bike.diagnosis_sheet_data,
        job_bike.diagnosis_sheet_updated_at
      into v_job_bike from public.mechanic_job_bikes job_bike
      where job_bike.id=(v_payload ->> 'jobBikeId')::uuid
        and job_bike.job_id=v_job.id and job_bike.tenant_id=v_authority.tenant_id
      for update;
      if not found or v_job_bike.diagnosis_sheet_updated_at is distinct from
          nullif(v_payload ->> 'expectedUpdatedAt','')::timestamptz
         or coalesce(
           coalesce(v_job_bike.diagnosis_sheet_data,'{}'::jsonb)
             #> array[v_payload ->> 'section',v_payload ->> 'jsonKey'],
           'null'::jsonb
         ) is distinct from v_payload -> 'previousValue' then
        raise exception 'Workshop diagnosis revision changed' using errcode='22023';
      end if;
      if not exists (select 1
        from public.assistant_diagnosis_field_registry_internal_v1() registry
        where registry.section_key=v_payload ->> 'section'
          and registry.json_key=v_payload ->> 'jsonKey'
          and registry.label=v_payload ->> 'fieldLabel'
      ) then raise exception 'Approval payload is invalid' using errcode='22023'; end if;
      v_sheet := case when jsonb_typeof(v_job_bike.diagnosis_sheet_data)='object'
        then v_job_bike.diagnosis_sheet_data else '{}'::jsonb end;
      v_section := case when jsonb_typeof(v_sheet -> (v_payload ->> 'section'))='object'
        then v_sheet -> (v_payload ->> 'section') else '{}'::jsonb end;
      v_section := jsonb_set(v_section,array[v_payload ->> 'jsonKey'],
        v_payload -> 'storedValue',true);
      v_sheet := jsonb_set(v_sheet,array[v_payload ->> 'section'],v_section,true);
      update public.mechanic_job_bikes set diagnosis_sheet_data=v_sheet,
        diagnosis_sheet_key=coalesce(diagnosis_sheet_key,'basic_workshop_v1'),
        diagnosis_sheet_updated_at=v_now,updated_at=v_now
      where id=v_job_bike.id;
      select jsonb_build_object(
        'entityId',v_job.id,'jobBikeId',job_bike.id,'jobNumber',v_job.job_number,
        'bikeLabel',v_payload ->> 'bikeLabel','field',v_payload ->> 'field',
        'fieldLabel',v_payload ->> 'fieldLabel','newValue',v_payload ->> 'newDisplay',
        'updatedAt',to_char(job_bike.diagnosis_sheet_updated_at at time zone 'UTC',
          'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
      ) into strict v_result from public.mechanic_job_bikes job_bike
      where job_bike.id=v_job_bike.id and job_bike.tenant_id=v_authority.tenant_id
        and job_bike.diagnosis_sheet_data #>
          array[v_payload ->> 'section',v_payload ->> 'jsonKey']
          = v_payload -> 'storedValue';
      v_affected_id := v_job_bike.id;
    else
      if exists (select 1 from jsonb_object_keys(v_payload) key where key not in (
        'jobId','jobBikeId','jobNumber','bikeLabel','catalogItemId','itemName',
        'itemSku','itemType','quantity','unitPrice','lineTotal','notes','invoiceId',
        'invoiceNumber','expectedJobUpdatedAt'
      )) then raise exception 'Approval payload is invalid' using errcode='22023'; end if;
      -- Respect the workshop global lock order: linked invoice, then job.
      if v_payload -> 'invoiceId' <> 'null'::jsonb then
        select invoice.id, invoice.invoice_number, invoice.status,
          invoice.paid_amount
        into v_invoice from public.sales_invoices invoice
        where invoice.id=(v_payload ->> 'invoiceId')::uuid
          and invoice.tenant_id=v_authority.tenant_id for update;
        if not found or v_invoice.invoice_number <> v_payload ->> 'invoiceNumber'
           or lower(coalesce(v_invoice.status,'')) in ('paid','pagado','pagada')
           or coalesce(v_invoice.paid_amount,0)>0
           or exists (select 1 from public.sales_payments payment
             where payment.tenant_id=v_authority.tenant_id
               and payment.invoice_id=v_invoice.id and payment.deleted_at is null
               and payment.amount>0)
          then raise exception 'Workshop invoice has financial history' using errcode='42501'; end if;
      end if;
      select job.id,job.job_number,job.updated_at,job.invoice_id,job.deleted_at,
        job.delivered_at,job.completed_at,job.status,status.code status_code,
        status.phase,status.triggers_delivery
      into v_job from public.mechanic_jobs job
      left join public.job_statuses status
        on status.id=job.status_id and status.tenant_id=job.tenant_id
      where job.id=(v_payload ->> 'jobId')::uuid
        and job.tenant_id=v_authority.tenant_id for update of job;
      if not found or v_job.job_number <> v_payload ->> 'jobNumber'
         or v_job.updated_at is distinct from
           (v_payload ->> 'expectedJobUpdatedAt')::timestamptz
         or v_job.invoice_id is distinct from nullif(v_payload ->> 'invoiceId','')::uuid
         or v_job.deleted_at is not null or v_job.delivered_at is not null
         or v_job.completed_at is not null or coalesce(v_job.phase,'in_progress')='complete'
         or coalesce(v_job.triggers_delivery,false)
         or upper(coalesce(v_job.status_code,v_job.status,'')) in (
           'CANCELADO','CANCELADA','ANULADO','ANULADA','CANCELLED','CANCELED',
           'ENTREGADO','ENTREGADA','DELIVERED','COMPLETADO','COMPLETADA',
           'FINALIZADO','FINALIZADA','COMPLETED','COMPLETE'
         ) then raise exception 'Workshop target is unavailable' using errcode='42501'; end if;
      if v_payload -> 'jobBikeId' <> 'null'::jsonb and not exists (
        select 1 from public.mechanic_job_bikes job_bike
        where job_bike.id=(v_payload ->> 'jobBikeId')::uuid
          and job_bike.job_id=v_job.id and job_bike.tenant_id=v_authority.tenant_id
      ) then raise exception 'Workshop bike is unavailable' using errcode='42501'; end if;
      select product.id,product.name,product.sku,product.price,
        case when coalesce(product.is_service,false)
          or product.product_type='service' then 'service' else 'product' end item_type
      into v_product from public.products product
      where product.id=(v_payload ->> 'catalogItemId')::uuid
        and product.tenant_id=v_authority.tenant_id and product.is_active is true
      for share;
      if not found or v_product.name <> v_payload ->> 'itemName'
         or v_product.sku is distinct from nullif(v_payload ->> 'itemSku','')
         or v_product.item_type <> v_payload ->> 'itemType'
         or v_product.price <> (v_payload ->> 'unitPrice')::numeric
         or round((v_payload ->> 'quantity')::numeric * v_product.price,2)
           <> (v_payload ->> 'lineTotal')::numeric then
        raise exception 'Catalog item changed' using errcode='22023';
      end if;
      insert into public.mechanic_job_items (
        tenant_id,job_id,job_bike_id,product_id,service_product_id,
        product_name,product_sku,quantity,unit_price,total_price,notes,
        description,item_type,created_at,updated_at
      ) values (
        v_authority.tenant_id,v_job.id,nullif(v_payload ->> 'jobBikeId','')::uuid,
        case when v_product.item_type='product' then v_product.id else null end,
        case when v_product.item_type='service' then v_product.id else null end,
        v_product.name,v_product.sku,(v_payload ->> 'quantity')::numeric,
        v_product.price,(v_payload ->> 'lineTotal')::numeric,
        v_payload ->> 'notes',v_payload ->> 'notes',v_product.item_type,v_now,v_now
      ) returning id into v_job_item_id;
      if v_job.invoice_id is not null then perform public.sync_job_to_invoice(v_job.id); end if;
      select jsonb_build_object(
        'entityId',v_job.id,'jobItemId',item.id,'jobBikeId',item.job_bike_id,
        'jobNumber',v_job.job_number,'bikeLabel',v_payload -> 'bikeLabel',
        'itemName',item.product_name,'itemType',item.item_type,
        'quantity',item.quantity,'unitPrice',item.unit_price,
        'lineTotal',item.total_price,'invoiceNumber',v_payload -> 'invoiceNumber'
      ) into strict v_result from public.mechanic_job_items item
      where item.id=v_job_item_id and item.tenant_id=v_authority.tenant_id
        and item.job_id=v_job.id and item.total_price=(v_payload ->> 'lineTotal')::numeric;
      v_affected_id := v_job_item_id;
    end if;
    v_response := jsonb_build_object(
      'authorityTenantId',v_authority.tenant_id,'actorUserId',v_authority.actor_user_id,
      'approvalId',v_approval.id,'clientActionId',p_client_action_id,
      'approvalState','approved','action',v_approval.action_name,'result',v_result
    );
    v_action_call_hash := encode(extensions.digest(convert_to(
      'assistant:approval-action:' || p_client_action_id::text,'UTF8'
    ),'sha256'),'hex');
    v_output_hash := encode(extensions.digest(convert_to(v_result::text,'UTF8'),
      'sha256'),'hex');
    select coalesce(max(receipt.ordinal),0)+1 into v_receipt_ordinal
    from public.assistant_tool_receipts receipt where receipt.run_id=v_run.id;
    insert into public.assistant_tool_receipts (
      tenant_id,actor_user_id,run_id,provider_attempt_id,ordinal,
      provider_call_hash,tool_name,tool_version,risk,policy_decision,status,
      arguments_hash,output_hash,result_count,output_bytes,approval_used,
      read_back_verified,failure_code,started_at,completed_at
    ) values (
      v_authority.tenant_id,v_authority.actor_user_id,v_run.id,
      v_approval.provider_attempt_id,v_receipt_ordinal,v_action_call_hash,
      v_approval.action_name,'v1','reversible_write','allowed','succeeded',
      v_approval.arguments_hash,v_output_hash,1,octet_length(v_response::text),
      true,true,null,v_now,v_now
    ) returning id into v_receipt_id;
    update public.assistant_approvals set state='approved',
      client_action_id=p_client_action_id,decision=p_action,
      decision_response=v_response,created_entity_id=v_affected_id,
      action_receipt_id=v_receipt_id,decided_at=v_now,updated_at=v_now
    where id=v_approval.id;
  end if;
  update public.assistant_messages message set cards=coalesce((
    select jsonb_agg(case when card.value #>> '{approvalRef,id}'=v_approval.id::text
      then jsonb_set(card.value,'{approvalRef,state}',to_jsonb(v_final_state),false)
      else card.value end order by card.ordinality)
    from jsonb_array_elements(message.cards) with ordinality card(value,ordinality)
  ),'[]'::jsonb)
  where message.run_id=v_run.id and exists (
    select 1 from jsonb_array_elements(message.cards) card
    where card #>> '{approvalRef,id}'=v_approval.id::text
  );
  return v_response;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 8. Quien reportó dice si quedó bien
-- ---------------------------------------------------------------------------

-- «Sí, quedó bien» cierra la conversación. «Todavía falla» lo reabre con lo
-- que dijo, hasta tres intentos; al cuarto espera al dueño, que ya recibió
-- los avisos de los tres anteriores.
create or replace function public.problem_report_feedback_v1(
  p_report_id uuid,
  p_verdict text,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_user_id uuid := auth.uid();
  v_report record;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_now timestamptz := statement_timestamp();
begin
  if v_tenant_id is null or v_user_id is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;
  if p_report_id is null or p_verdict not in ('ok', 'still_failing')
     or octet_length(coalesce(v_note, '')) > 1000 then
    raise exception 'Invalid report feedback' using errcode = '22023';
  end if;
  select report.id, report.status, report.attempts, report.timeline, report.feedback
    into v_report
    from public.problem_reports report
   where report.id = p_report_id
     and report.tenant_id = v_tenant_id
     and report.reported_by = v_user_id
   for update;
  if not found then
    raise exception 'Report is unavailable' using errcode = '42501';
  end if;
  if v_report.status not in ('resolved', 'answered') then
    raise exception 'Report is not waiting for feedback' using errcode = '22023';
  end if;

  if p_verdict = 'ok' then
    update public.problem_reports set
      feedback = 'ok', feedback_note = v_note, feedback_at = v_now,
      timeline = private.problem_report_timeline_add(timeline, 'feedback_ok', v_note, v_now)
    where id = v_report.id;
  elsif v_report.attempts >= 3 then
    update public.problem_reports set
      status = 'needs_owner', feedback = 'still_failing', feedback_note = v_note,
      feedback_at = v_now, closed_at = v_now,
      reply = 'Se intentó tres veces sin dejarlo bien. Lo revisa el dueño.',
      timeline = private.problem_report_timeline_add(
        private.problem_report_timeline_add(timeline, 'reopened', v_note, v_now),
        'needs_owner', 'Tres intentos sin dejarlo bien', v_now)
    where id = v_report.id;
    perform private.problem_report_notify(v_report.id, 'needs_owner');
  else
    update public.problem_reports set
      status = 'agreed', feedback = 'still_failing', feedback_note = v_note,
      feedback_at = v_now, closed_at = null, reply = null, resolved_version = null,
      timeline = private.problem_report_timeline_add(timeline, 'reopened', v_note, v_now)
    where id = v_report.id;
  end if;

  return (
    select jsonb_build_object('id', report.id, 'status', report.status, 'feedback', report.feedback)
      from public.problem_reports report where report.id = v_report.id
  );
end;
$$;

revoke all on function public.problem_report_feedback_v1(uuid, text, text)
  from public, anon, authenticated, service_role;
grant execute on function public.problem_report_feedback_v1(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 9. Lo que usa el vigilante del Mac (sólo con la credencial de la base)
-- ---------------------------------------------------------------------------

-- Todo lo que necesita la sesión de Claude Code para entender el reporte:
-- el reporte y la conversación en que se acordó (los últimos 40 mensajes).
create or replace function private.problem_report_get_v1(p_tenant_id uuid, p_report_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select jsonb_build_object(
    'id', report.id,
    'reportNo', report.report_no,
    'kind', report.kind,
    'title', report.title,
    'statement', report.statement,
    'evidence', report.evidence,
    'context', report.context,
    'reporterName', report.reporter_name,
    'status', report.status,
    'claimedBy', report.claimed_by,
    'attempts', report.attempts,
    'reply', report.reply,
    'feedbackNote', report.feedback_note,
    'createdAt', report.created_at,
    'timeline', report.timeline,
    'conversation', coalesce((
      select jsonb_agg(jsonb_build_object(
               'role', message.role,
               'at', message.created_at,
               'text', left(message.content, 4000)
             ) order by message.sequence_no)
        from (
          select recent.role, recent.created_at, recent.content, recent.sequence_no
            from public.assistant_messages recent
           where recent.thread_id = report.thread_id
             and recent.tenant_id = report.tenant_id
             and recent.role in ('user', 'assistant')
           order by recent.sequence_no desc
           limit 40
        ) message
    ), '[]'::jsonb)
  )
  from public.problem_reports report
  where report.id = p_report_id and report.tenant_id = p_tenant_id
$$;

-- Toma el reporte acordado más antiguo de ese taller, o uno cuya revisión
-- quedó abandonada (plazo vencido). Un reporte que ya tuvo tres revisiones y
-- vuelve a quedar abandonado no se toma otra vez: falla y avisa.
create or replace function private.problem_report_claim_v1(
  p_tenant_id uuid,
  p_worker text,
  p_lease_minutes integer default 180
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_report record;
  v_now timestamptz := clock_timestamp();
begin
  if p_tenant_id is null or octet_length(coalesce(p_worker, '')) not between 1 and 80
     or p_lease_minutes not between 10 and 720 then
    raise exception 'Invalid claim' using errcode = '22023';
  end if;
  loop
    select report.id, report.status, report.attempts
      into v_report
      from public.problem_reports report
     where report.tenant_id = p_tenant_id
       and (report.status = 'agreed'
            or (report.status = 'in_review' and report.lease_expires_at < v_now))
     order by report.created_at
     limit 1
     for update skip locked;
    if not found then
      return null;
    end if;
    exit when v_report.attempts < 3;
    update public.problem_reports set
      status = 'failed', claimed_by = null, claimed_at = null, lease_expires_at = null,
      closed_at = v_now,
      reply = coalesce(reply, 'Claude lo intentó tres veces sin terminar. Lo revisa el dueño.'),
      timeline = private.problem_report_timeline_add(timeline, 'failed', 'Tres revisiones sin terminar', v_now)
    where id = v_report.id;
    perform private.problem_report_notify(v_report.id, 'failed');
  end loop;

  update public.problem_reports set
    status = 'in_review', claimed_by = p_worker, claimed_at = v_now,
    lease_expires_at = v_now + make_interval(mins => p_lease_minutes),
    attempts = attempts + 1,
    timeline = private.problem_report_timeline_add(timeline, 'claimed', null, v_now)
  where id = v_report.id;
  return private.problem_report_get_v1(p_tenant_id, v_report.id);
end;
$$;

-- Un paso que quien reportó ve: encontré la causa, probé el arreglo,
-- publiqué, o una nota. Cada paso estira el plazo una hora.
create or replace function private.problem_report_progress_v1(
  p_tenant_id uuid,
  p_report_id uuid,
  p_worker text,
  p_kind text,
  p_text text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
begin
  if p_kind not in ('cause_found', 'fix_tested', 'published', 'note')
     or octet_length(coalesce(btrim(p_text), '')) not between 1 and 300 then
    raise exception 'Invalid progress step' using errcode = '22023';
  end if;
  update public.problem_reports set
    lease_expires_at = greatest(lease_expires_at, v_now + interval '60 minutes'),
    timeline = private.problem_report_timeline_add(timeline, p_kind, p_text, v_now)
  where id = p_report_id and tenant_id = p_tenant_id
    and status = 'in_review' and claimed_by = p_worker;
  if not found then
    raise exception 'Report is not in review by this worker' using errcode = '42501';
  end if;
  return private.problem_report_get_v1(p_tenant_id, p_report_id);
end;
$$;

-- El final: arreglado (con la versión que lo lleva, si cambió la app),
-- respondido (no había nada que cambiar), espera al dueño o falló. La
-- respuesta es lo que quien reportó lee en el ERP.
create or replace function private.problem_report_finish_v1(
  p_tenant_id uuid,
  p_report_id uuid,
  p_worker text,
  p_status text,
  p_reply text,
  p_version text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_reply text := nullif(btrim(coalesce(p_reply, '')), '');
begin
  if p_status not in ('resolved', 'answered', 'needs_owner', 'failed')
     or octet_length(coalesce(v_reply, '')) not between 1 and 2000
     or (p_version is not null and p_version !~ '^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,4}$') then
    raise exception 'Invalid report finish' using errcode = '22023';
  end if;
  update public.problem_reports set
    status = p_status, reply = v_reply, resolved_version = p_version,
    closed_at = v_now, claimed_by = null, claimed_at = null, lease_expires_at = null,
    feedback = null, feedback_note = null, feedback_at = null,
    timeline = private.problem_report_timeline_add(timeline, p_status, null, v_now)
  where id = p_report_id and tenant_id = p_tenant_id
    and status = 'in_review' and claimed_by = p_worker;
  if not found then
    raise exception 'Report is not in review by this worker' using errcode = '42501';
  end if;
  perform private.problem_report_notify(p_report_id, p_status);
  return private.problem_report_get_v1(p_tenant_id, p_report_id);
end;
$$;

-- Lo que le queda al vigilante si la sesión de Claude Code terminó sin decir
-- nada: soltar el reporte para que otra revisión lo tome, o darlo por fallido.
create or replace function private.problem_report_release_v1(
  p_tenant_id uuid,
  p_report_id uuid,
  p_worker text,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_attempts integer;
begin
  if octet_length(coalesce(btrim(p_reason), '')) not between 1 and 300 then
    raise exception 'Invalid release' using errcode = '22023';
  end if;
  select report.attempts into v_attempts
    from public.problem_reports report
   where report.id = p_report_id and report.tenant_id = p_tenant_id
     and report.status = 'in_review' and report.claimed_by = p_worker
   for update;
  if not found then
    raise exception 'Report is not in review by this worker' using errcode = '42501';
  end if;
  if v_attempts >= 3 then
    update public.problem_reports set
      status = 'failed', claimed_by = null, claimed_at = null, lease_expires_at = null,
      closed_at = v_now,
      reply = 'Claude lo intentó tres veces sin terminar. Lo revisa el dueño.',
      timeline = private.problem_report_timeline_add(timeline, 'failed', p_reason, v_now)
    where id = p_report_id;
    perform private.problem_report_notify(p_report_id, 'failed');
  else
    update public.problem_reports set
      status = 'agreed', claimed_by = null, claimed_at = null, lease_expires_at = null,
      timeline = private.problem_report_timeline_add(timeline, 'note', p_reason, v_now)
    where id = p_report_id;
  end if;
  return private.problem_report_get_v1(p_tenant_id, p_report_id);
end;
$$;

revoke all on function private.problem_report_get_v1(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.problem_report_claim_v1(uuid, text, integer) from public, anon, authenticated, service_role;
revoke all on function private.problem_report_progress_v1(uuid, uuid, text, text, text) from public, anon, authenticated, service_role;
revoke all on function private.problem_report_finish_v1(uuid, uuid, text, text, text, text) from public, anon, authenticated, service_role;
revoke all on function private.problem_report_release_v1(uuid, uuid, text, text) from public, anon, authenticated, service_role;

commit;
