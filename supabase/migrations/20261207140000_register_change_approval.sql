-- B3.2 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- registrar desde el ERP el sí a un cambio.
--
-- Con una aprobación vigente, la app no ofrecía registrar otra: un cambio
-- aprobado en el mesón o por teléfono no tenía dónde anotarse. Desde aquí,
-- register_mechanic_job_approval_v1 anota un cambio (scope = change) si ya
-- hay una aprobación vigente, y el presupuesto (scope = quote) si no, como
-- hasta hoy. El monto es el total de hoy y la foto cubre las líneas de hoy,
-- así que cada línea vuelve a quedar aprobada (B3.1), el historial dice
-- «Cambio aprobado · Por teléfono · $40.000» y el chat lo muestra (B2.3).
--
-- Volver atrás: supabase/manual_checks/recovery/rollback_20261207140000_register_change_approval.sql
-- (la definición de producción anterior, tal cual).

create or replace function public.register_mechanic_job_approval_v1(
  p_job_id uuid,
  p_channel text,
  p_note text default null,
  p_operation_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_tenant uuid;
  v_channel text := lower(btrim(coalesce(p_channel, '')));
  v_scope text;
  v_result jsonb;
begin
  if v_channel not in ('in_person', 'phone', 'whatsapp_text', 'workshop') then
    raise exception 'Desde el ERP la aprobación se registra en persona, por teléfono, por WhatsApp escrito o como autorización del taller.'
      using errcode = '22023';
  end if;
  select tenant_id into v_tenant
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if v_tenant is null then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);

  -- Con un sí vigente, el nuevo es el sí a un cambio.
  v_scope := case
    when exists (
      select 1
      from public.mechanic_job_approvals approval
      where approval.tenant_id = v_tenant
        and approval.job_id = p_job_id
        and approval.undone_at is null
    ) then 'change'
    else 'quote'
  end;

  v_result := public.register_mechanic_job_approval_internal(
    p_job_id, v_channel, v_scope, null, '{}'::jsonb, p_note, auth.uid(),
    null, p_operation_key, true
  );
  -- Con el sí registrado, el presupuesto queda aprobado y se puede facturar
  -- (B1.3): aprobar ya no congela nada. Un cambio lo encuentra ya aprobado.
  if not coalesce((v_result->>'duplicate')::boolean, false) then
    perform public.mechanic_job_approval_open_gate_internal(
      p_job_id, 'Aprobación registrada · '
        || public.mechanic_job_approval_channel_label(v_channel));
  end if;
  return v_result;
end;
$function$;

revoke all on function public.register_mechanic_job_approval_v1(uuid, text, text, text)
  from public, anon;
grant execute on function public.register_mechanic_job_approval_v1(uuid, text, text, text)
  to authenticated;
