-- Sólo lectura: cae antes de 20261224050000 y pasa después.
select 1 / (case when
  pg_get_functiondef('public.workshop_notice_template_v2_internal(uuid, text, text, boolean)'::regprocedure)
    like '%taller_bodegaje_aviso_v2%'
  and pg_get_functiondef('public.workshop_notice_dispatch_whatsapp_internal(uuid, timestamptz, boolean)'::regprocedure)
    like '%Según las condiciones que aceptaste%'
  and pg_get_functiondef('public.job_delivery_document_projection_internal(uuid)'::regprocedure) like '%<> ''bodegaje''%'
  and pg_get_functiondef('public.workshop_notice_email_payload_internal(uuid)'::regprocedure) like '%<> ''bodegaje''%'
  and not exists (
    select 1 from public.shop_manual_entries entry
     where entry.fact_key = 'condiciones_recepcion' and entry.retired_at is null
       and entry.body not like '%la bici se recibe igual%')
  then 1 else 0 end) as el_bodegaje_se_avisa_como_servicio;
