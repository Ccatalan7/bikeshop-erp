-- Vuelve atrás 20261207140000 (B3.2): register_mechanic_job_approval_v1 vuelve
-- a anotar siempre el presupuesto (scope = quote), como en producción antes de
-- ese día. Definición viva copiada con pg_get_functiondef el 2026-12-07.
CREATE OR REPLACE FUNCTION public.register_mechanic_job_approval_v1(p_job_id uuid, p_channel text, p_note text DEFAULT NULL::text, p_operation_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid;
  v_channel text := lower(btrim(coalesce(p_channel, '')));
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

  v_result := public.register_mechanic_job_approval_internal(
    p_job_id, v_channel, 'quote', null, '{}'::jsonb, p_note, auth.uid(),
    null, p_operation_key, true
  );
  -- Con el sí registrado, el presupuesto queda aprobado y se puede facturar
  -- (B1.3): aprobar ya no congela nada.
  if not coalesce((v_result->>'duplicate')::boolean, false) then
    perform public.mechanic_job_approval_open_gate_internal(
      p_job_id, 'Aprobación registrada · '
        || public.mechanic_job_approval_channel_label(v_channel));
  end if;
  return v_result;
end;
$function$;
