-- 20261205013000: los avisos de un reporte abren la página Reportes, el
-- dueño puede mandar un reporte cerrado de vuelta a Claude y los cuatro
-- reportes del formulario «Debug» pasan a la lista nueva.
--
-- 1. La app nueva tiene la página Reportes en /reportes y /reportes/<id>
--    (reemplaza el formulario /debug). 20261205003000 dejaba la ruta
--    /asistente/reportes/<id>, que no existe: el aviso no abría nada.
-- 2. problem_report_requeue_v1: quien administra el taller vuelve a mandar
--    a Claude un reporte cerrado (espera al dueño, falló, o él cree que no
--    quedó). Parte con tres intentos nuevos; queda en la línea de tiempo.
-- 3. Los cuatro reportes de bug_reports (febrero a abril de 2026, ninguno
--    resuelto) entran como «espera al dueño», con su foto en el contexto,
--    para que él decida si van a Claude. bug_reports se conserva mientras la
--    app vieja lo lea; se borra después (AGENT_ROOT_FIX_PLAN.md).
--
-- Locks: CREATE OR REPLACE de una función, una función nueva y un INSERT
-- en problem_reports. Recuperación: aplicar de nuevo el cuerpo de
-- private.problem_report_notify de 20261205003000, drop de la función
-- nueva y delete de las filas con context ? 'legacyBugReportId'.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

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
      '/reportes/' || v_report.id::text,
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

create or replace function public.problem_report_requeue_v1(
  p_report_id uuid,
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
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_now timestamptz := statement_timestamp();
begin
  if v_tenant_id is null or auth.uid() is null
     or not public.can_manage_tenant_users(v_tenant_id) then
    raise exception 'Only the shop administrator can send a report back' using errcode = '42501';
  end if;
  if p_report_id is null or octet_length(coalesce(v_note, '')) > 300 then
    raise exception 'Invalid requeue' using errcode = '22023';
  end if;
  update public.problem_reports set
    status = 'agreed', attempts = 0, reply = null, resolved_version = null,
    closed_at = null, feedback = null, feedback_note = null, feedback_at = null,
    timeline = private.problem_report_timeline_add(
      timeline, 'reopened', coalesce(v_note, 'El dueño lo mandó a Claude'), v_now)
  where id = p_report_id and tenant_id = v_tenant_id
    and status in ('needs_owner', 'failed', 'resolved', 'answered');
  if not found then
    raise exception 'Report is unavailable or still open' using errcode = '42501';
  end if;
  return jsonb_build_object('id', p_report_id, 'status', 'agreed');
end;
$$;

revoke all on function public.problem_report_requeue_v1(uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.problem_report_requeue_v1(uuid, text) to authenticated;

-- Los reportes del formulario «Debug». Una sola vez: cada uno lleva su id
-- antiguo en el contexto.
insert into public.problem_reports (
  tenant_id, report_no, reported_by, reporter_name, kind, title, statement,
  evidence, context, status, reply, closed_at, timeline, created_at, updated_at
)
select bug.tenant_id,
       coalesce((select max(existing.report_no) from public.problem_reports existing
                  where existing.tenant_id = bug.tenant_id), 0)
         + row_number() over (partition by bug.tenant_id order by bug.created_at),
       bug.reported_by,
       coalesce(nullif(btrim(bug.reported_by_name), ''),
                private.problem_report_person_name(bug.tenant_id, bug.reported_by)),
       case when bug.type = 'suggestion' then 'idea' else 'broken' end,
       left(btrim(bug.title), 150),
       left(coalesce(nullif(btrim(bug.description), ''), btrim(bug.title)) || ' (formulario Debug)', 240),
       '[]'::jsonb,
       jsonb_build_object(
         'screen', coalesce(nullif(btrim(bug.module), ''), 'Formulario Debug'),
         'legacyBugReportId', bug.id,
         'imageUrls', to_jsonb(coalesce(bug.image_urls, '{}'::text[]))
       ),
       'needs_owner',
       'Reporte del formulario antiguo «Debug». Si todavía pasa, el dueño lo manda a Claude con «Enviar a Claude».',
       now(),
       jsonb_build_array(
         jsonb_build_object('at', to_char(bug.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
                            'kind', 'agreed', 'text', 'Formulario Debug'),
         jsonb_build_object('at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
                            'kind', 'needs_owner', 'text', 'Traído a Reportes')
       ),
       bug.created_at,
       now()
  from public.bug_reports bug
 where bug.reported_by is not null
   and bug.status <> 'resolved'
   and not exists (
     select 1 from public.problem_reports imported
      where imported.tenant_id = bug.tenant_id
        and imported.context ->> 'legacyBugReportId' = bug.id::text
   );

commit;
