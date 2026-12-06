-- Un reporte que llega por WhatsApp (2026-12-05).
--
-- El dueño, antes de explicarle a su coworker el «Reportar un problema» del
-- asistente: «dejemos seteado que tú puedas ver mi WhatsApp, por si mi
-- coworker mañana tiene algún problema le puedas responder y solucionarlo».
-- El puente del Mac (`scripts/reports/whatsapp_bridge.mjs`, sin IA) lee sólo
-- el chat de esa persona y despierta a Claude Code; la sesión decide si es un
-- problema del ERP y, si lo es, lo abre con esta función. La respuesta va por
-- el ERP, como la de cualquier reporte: desde WhatsApp no se contesta.
--
-- Nace en revisión y a nombre de la sesión que lo abre: el aviso del
-- despertador sólo sale con `agreed`, así que el vigilante de siempre no lo
-- toma dos veces. Si la sesión muere sin responder, el puente lo suelta y
-- queda `agreed` para el vigilante, como cualquier otro.

begin;

create or replace function private.problem_report_open_from_whatsapp_v1(
  p_tenant_id uuid,
  p_reporter uuid,
  p_kind text,
  p_title text,
  p_statement text,
  p_worker text,
  p_lease_minutes integer default 180
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_report_no integer;
  v_report_id uuid;
begin
  if p_tenant_id is null or p_reporter is null
     or p_kind is null or p_kind not in ('broken', 'data_mismatch', 'missing', 'idea')
     or octet_length(btrim(coalesce(p_title, ''))) not between 3 and 160
     or octet_length(btrim(coalesce(p_statement, ''))) not between 10 and 500
     or octet_length(coalesce(p_worker, '')) not between 1 and 80
     or p_lease_minutes is null or p_lease_minutes not between 10 and 720 then
    raise exception 'Invalid WhatsApp report' using errcode = '22023';
  end if;
  -- Quien escribió tiene que ser del mismo taller: el reporte se le muestra a
  -- él en Reportes y el aviso le llega a su teléfono.
  if not exists (
    select 1 from public.user_profiles profile
     where profile.tenant_id = p_tenant_id and profile.user_id = p_reporter
  ) then
    raise exception 'Reporter is not part of this shop' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(
    'problem-report-no:' || p_tenant_id::text, 0
  ));
  select coalesce(max(report.report_no), 0) + 1 into v_report_no
    from public.problem_reports report
   where report.tenant_id = p_tenant_id;

  insert into public.problem_reports (
    tenant_id, report_no, reported_by, reporter_name, kind, title, statement,
    evidence, context, status, claimed_by, claimed_at, lease_expires_at,
    attempts, timeline, created_at, updated_at
  ) values (
    p_tenant_id, v_report_no, p_reporter,
    private.problem_report_person_name(p_tenant_id, p_reporter),
    p_kind, btrim(p_title), btrim(p_statement), '[]'::jsonb,
    -- La página Reportes lo muestra «desde WhatsApp»; no hay ruta ni versión.
    jsonb_build_object('screen', 'WhatsApp'),
    'in_review', p_worker, v_now, v_now + make_interval(mins => p_lease_minutes),
    1,
    private.problem_report_timeline_add(
      private.problem_report_timeline_add('[]'::jsonb, 'agreed', 'Llegó por WhatsApp', v_now),
      'claimed', null, v_now
    ),
    v_now, v_now
  ) returning id into v_report_id;

  return private.problem_report_get_v1(p_tenant_id, v_report_id);
end;
$$;

revoke all on function private.problem_report_open_from_whatsapp_v1(
  uuid, uuid, text, text, text, text, integer
) from public, anon, authenticated, service_role;

comment on function private.problem_report_open_from_whatsapp_v1(
  uuid, uuid, text, text, text, text, integer
) is
  'Abre un reporte que llegó por WhatsApp, ya en revisión por la sesión que lo abre (20261205110000). Sólo la credencial de la base.';

commit;
