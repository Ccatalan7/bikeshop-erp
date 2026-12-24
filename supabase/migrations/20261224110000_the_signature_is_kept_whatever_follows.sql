-- La firma hecha desde el WhatsApp se guarda siempre (2026-12-24).
--
-- El dueño firmó su recepción de prueba y la página contestó «No se pudo enviar». Al firmar, la
-- base anota en el mensaje que ya tiene respuesta, y la guardia de los mensajes que salieron
-- rechaza a cualquiera que no sea el servidor: la tienda llama sin sesión (`anon`), y con la
-- anotación se perdía la firma entera. A quien antes había tocado «Acepto las condiciones» no le
-- pasaba, porque su mensaje ya estaba respondido. Así se había probado, y la prueba de la base no
-- llevaba el rol con que llama la tienda. Ningún cliente alcanzó a pasar por aquí.
--
-- 1. La guardia deja pasar esa anotación, y sólo ésa, cuando la firma existe: lo dice la
--    aceptación guardada y no quien llama.
-- 2. Guardar la firma no depende de lo que viene después. Si anotar el mensaje o pedir la copia
--    falla, la firma queda igual, y la falla en el registro de la base.

begin;

set local lock_timeout = '5s';

do $guard$
begin
  if exists (
    select 1
      from (values
        ('public.guard_whatsapp_outbox_message_v1()', 'a43cc33c061ab769ad2c6f6f8f3920a4', 'whatsapp_message_signed_by_link_internal'),
        ('public.sign_job_reception_by_link_v1(text, text, jsonb)', '16c34c17cc758c23ac081ec05f4a9604', 'quedó sin marcar')
      ) expected(signature, seen_hash, mark)
      join pg_proc p on p.oid = expected.signature::regprocedure
     where md5(p.prosrc) <> expected.seen_hash and position(expected.mark in p.prosrc) = 0
  ) then
    raise exception 'Una de las funciones cambió desde que se leyó: revisar antes de reemplazarla';
  end if;
end
$guard$;

-- La respuesta que alguien firmó en el enlace de este mensaje: las tres marcas que la anotan, sin
-- nada más distinto, y con su firma guardada.
create or replace function public.whatsapp_message_signed_by_link_internal(p_old public.messages, p_new public.messages)
returns boolean
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce(
    p_new.metadata->>'status' = 'accepted'
    and p_new.metadata->>'responded_via' = 'signature_link'
    and (p_new.metadata - array['status', 'responded_at', 'responded_via'])
      = (p_old.metadata - array['status', 'responded_at', 'responded_via'])
    and (p_new.content, p_new.type, p_new.external_status, p_new.external_provider, p_new.external_message_id, p_new.message_direction)
      is not distinct from
        (p_old.content, p_old.type, p_old.external_status, p_old.external_provider, p_old.external_message_id, p_old.message_direction)
    and exists (select 1 from public.mechanic_job_reception_acceptances said
                 where said.tenant_id = p_old.tenant_id and said.card_message_id = p_old.id and said.method = 'signature_link'),
    false);
$function$;
revoke all on function public.whatsapp_message_signed_by_link_internal(public.messages, public.messages)
  from public, anon, authenticated, service_role;

create or replace function public.guard_whatsapp_outbox_message_v1()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  if coalesce(auth.role(), '') not in ('', 'service_role')
     and exists (select 1 from public.whatsapp_outbox where message_id = old.id)
     and (new.content, new.type, new.metadata, new.external_status,
       new.external_provider, new.external_message_id, new.message_direction)
       is distinct from (old.content, old.type, old.metadata, old.external_status,
       old.external_provider, old.external_message_id, old.message_direction)
     and not public.whatsapp_message_signed_by_link_internal(old, new) then
    raise exception 'Accepted WhatsApp messages are server-owned' using errcode = '42501';
  end if;
  return new;
end;
$function$;

create or replace function public.sign_job_reception_by_link_v1(p_token text, p_content_hash text, p_signature jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_link public.mechanic_job_reception_links := public.job_reception_link_open_internal(p_token);
  v_signature jsonb := public.hand_signature_internal(p_signature);
  v_now timestamptz := clock_timestamp();
  v_state jsonb;
begin
  if v_link.id is null then
    return null;
  end if;
  -- Dos toques, o la misma página abierta dos veces, son una sola firma.
  perform pg_advisory_xact_lock(hashtextextended('job-reception:' || v_link.job_id::text, 0));
  v_state := public.job_reception_link_state_internal(v_link);
  if v_state is null or v_state->>'state' <> 'open' then
    return v_state;
  end if;
  if v_signature is null then
    return v_state || jsonb_build_object('problem', 'signature_invalid');
  end if;
  if v_state #>> '{document,content_hash}' is distinct from p_content_hash then
    return v_state || jsonb_build_object('problem', 'changed');
  end if;

  perform public.accept_job_reception_internal(
    p_document_id => v_link.document_id, p_method => 'signature_link', p_accepted_at => v_now,
    p_phone => v_link.phone, p_card_message_id => v_link.message_id, p_signature => v_signature,
    p_external_message_id => (
      select message.external_message_id from public.messages message
       where message.id = v_link.message_id and message.tenant_id = v_link.tenant_id));
  -- La firma ya quedó: lo que sigue no la puede botar.
  begin
    -- El mensaje ya no espera su respuesta en la bandeja.
    update public.messages message
       set metadata = message.metadata || jsonb_build_object(
             'status', 'accepted', 'responded_at', v_now, 'responded_via', 'signature_link')
     where message.id = v_link.message_id and message.tenant_id = v_link.tenant_id
       and message.type = 'action_request'
       and lower(coalesce(message.metadata->>'status', 'pending')) = 'pending';
  exception when others then
    raise warning 'Recepción % firmada: su mensaje quedó sin marcar (%: %)', v_link.document_id, sqlstate, sqlerrm;
  end;
  begin
    perform public.job_reception_send_copy_internal(v_link.document_id);
  exception when others then
    raise warning 'Recepción % firmada: su copia no salió (%: %)', v_link.document_id, sqlstate, sqlerrm;
  end;
  return public.job_reception_link_state_internal(v_link);
end;
$function$;

commit;
