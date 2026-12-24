-- El cliente firma con el dedo desde el WhatsApp de su recepción (dueño, 2026-12-24: «pensé que
-- daría la opción para firmarla en el WhatsApp»). WhatsApp no tiene dónde dibujar una firma, así
-- que el mensaje lleva dos botones: «Acepto las condiciones», de un toque como hasta ahora, y
-- «Firmar con el dedo», que abre su documento en la tienda con un enlace propio.
--
-- El enlace vale sólo para la versión que llevaba ese mensaje. Aquí queda su huella, nunca el
-- código; y con la firma se guardan el celular al que salió y en qué mensaje iba.
--
-- Mientras Meta revisa la plantilla nueva sigue saliendo la de un solo botón.

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- 1. Otra forma de aceptar, y el enlace que la permite
-- ---------------------------------------------------------------------------

alter table public.mechanic_job_reception_acceptances
  drop constraint mechanic_job_reception_acceptances_method_check,
  drop constraint mechanic_job_reception_acceptances_proof,
  add constraint mechanic_job_reception_acceptances_method_check
    check (method in ('whatsapp_button', 'quote_button', 'signature', 'signature_link')),
  add constraint mechanic_job_reception_acceptances_proof check (
    case method
      when 'signature' then signature is not null
      when 'signature_link' then signature is not null and phone is not null
      else phone is not null and external_message_id is not null end);

create table public.mechanic_job_reception_links (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  document_id uuid not null references public.mechanic_job_reception_documents(id) on delete cascade,
  notice_id uuid references public.workshop_customer_notices(id) on delete set null,
  -- En qué mensaje va y a qué celular salió.
  message_id uuid,
  phone text not null check (phone ~ '^[0-9]{8,15}$'),
  token_sha256 text not null unique check (token_sha256 ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz not null,
  reads integer not null default 0,
  last_read_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);
create index mechanic_job_reception_links_tenant on public.mechanic_job_reception_links (tenant_id);
create index mechanic_job_reception_links_job on public.mechanic_job_reception_links (job_id);
create index mechanic_job_reception_links_document on public.mechanic_job_reception_links (document_id);
create index mechanic_job_reception_links_notice on public.mechanic_job_reception_links (notice_id);
comment on table public.mechanic_job_reception_links is
  'El enlace con que un cliente ve su recepción y la firma desde su celular. Sólo la huella del código; nadie la lee desde la app.';
alter table public.mechanic_job_reception_links enable row level security;
revoke all on table public.mechanic_job_reception_links from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''workshop_notice_document_tokens'']';
begin
  if source like '%mechanic_job_reception_links%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, '''workshop_notice_document_tokens'', ''mechanic_job_reception_links'']');
end
$policy$;

create or replace function public.job_reception_link_internal(
  p_document public.mechanic_job_reception_documents, p_notice public.workshop_customer_notices
) returns text
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_raw text := rtrim(translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/', '-_'), '=');
begin
  insert into public.mechanic_job_reception_links (tenant_id, job_id, document_id, notice_id, phone, token_sha256, expires_at)
  values (p_document.tenant_id, p_document.job_id, p_document.id, p_notice.id, p_notice.recipient,
    encode(extensions.digest(convert_to(v_raw, 'UTF8'), 'sha256'), 'hex'), clock_timestamp() + interval '120 days');
  return v_raw;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 2. El mensaje con sus dos botones, y el PDF que los nombra
-- ---------------------------------------------------------------------------

create or replace function public.workshop_notice_dispatch_whatsapp_internal(p_notice_id uuid, p_now timestamp with time zone, p_in_hours boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_reason text;
  v_template text;
  v_actor uuid;
  v_channel uuid;
  v_link text;
  v_code text;
  v_location jsonb;
  v_hours text;
  v_name text;
  v_greeting text;
  v_item text;
  v_number text;
  v_until text;
  v_params text[];
  v_caption text;
  v_components jsonb;
  v_binding jsonb;
  v_conversation uuid;
  v_result jsonb;
  v_message uuid;
  v_document_ready boolean := false;
  v_document_token text;
  v_total numeric;
  v_amount text;
  v_request jsonb;
  v_session_claims text;
  v_session_sub text;
  v_change_text text;
  v_change_amount text;
  v_ask_on date;
  v_part_on date;
  v_part_said text;
  v_reception public.mechanic_job_reception_documents%rowtype;
  v_signed boolean;
  v_paper text;
  v_free_until date;
  v_storage jsonb;
begin
  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = p_notice_id
     and notice.channel = 'whatsapp'
     and notice.state = 'pending'
   for update skip locked;
  if not found then
    return null;
  end if;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = v_notice.job_id and job.tenant_id = v_notice.tenant_id;
  v_reason := public.workshop_notice_stale_reason_internal(v_notice.kind, v_job);
  -- Un recordatorio se calla si el cliente escribió o dejó de recibir
  -- avisos después de armarlo (B6.2).
  if v_reason is null and v_notice.kind in ('quote_reminder', 'pickup_reminder', 'storage_notice') then
    v_reason := public.workshop_notice_reminder_hold_internal(
      v_notice.tenant_id, v_notice.kind, v_notice.source_id, p_now);
  end if;
  -- «Enviar presupuesto» (2026-12-03): lo pidió una persona, así que no
  -- depende de que el trabajo esté en «Esperando aprobación». Sí de que el
  -- presupuesto siga por decidir.
  if v_reason = 'job_moved_on' and v_notice.kind = 'quote_ready'
     and v_notice.requested_at is not null
     and v_job.approved_by_customer is not true
     and coalesce(v_job.quotation_status, '') not in ('approved', 'rejected', 'expired') then
    v_reason := null;
  end if;
  if v_reason is null then
    v_document_ready := public.workshop_notice_document_ready_internal(v_notice.kind, v_job);
    v_template := public.workshop_notice_template_v2_internal(
      v_notice.tenant_id, v_notice.kind, v_job.intake_kind, v_document_ready);
    -- El presupuesto en dos toques (2026-12-02), sólo donde está encendido
    -- y una vez que Meta aprobó la plantilla.
    if v_template in ('taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1')
       and public.workshop_quote_review_step_internal(v_notice.tenant_id, v_notice.recipient) then
      -- La v4 dice dónde está el PDF (dueño, 2026-12-02); mientras Meta la
      -- revisa, sale la v3.
      if public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v4') then
        v_template := 'taller_presupuesto_pdf_v4';
      elsif public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v3') then
        v_template := 'taller_presupuesto_pdf_v3';
      end if;
    end if;
    -- La recepción con su PDF (20261224020000): con el botón que la acepta, o firmada si ya
    -- firmó en el taller. Mientras alguien la tiene abierta para firmar, espera unos minutos.
    if v_notice.kind = 'received' and v_template is not null
       and public.workshop_notice_documents_enabled_internal(v_notice.tenant_id)
       and public.job_reception_applies_internal(v_job) then
      select document.* into v_reception
        from public.mechanic_job_reception_documents document
       where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id
       order by document.version desc limit 1;
      v_signed := exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                           where acceptance.tenant_id = v_job.tenant_id and acceptance.job_id = v_job.id);
      if v_reception.id is not null and not v_signed and v_reception.created_by is not null
         and v_notice.requested_at is null and v_reception.created_at > p_now - interval '10 minutes' then
        update public.workshop_customer_notices
           set available_at = least(v_reception.created_at + interval '10 minutes', expires_at - interval '1 minute'),
               updated_at = clock_timestamp()
         where id = v_notice.id;
        return 'pending';
      end if;
      -- La v2 se acepta con un toque o se firma con el dedo (20261224080000); mientras Meta la
      -- revisa, sale la v1.
      v_paper := case when v_signed then 'taller_recepcion_firmada_v1'
        when public.workshop_notice_template_usable_internal(v_notice.tenant_id, 'taller_recepcion_pdf_v2')
          then 'taller_recepcion_pdf_v2'
        else 'taller_recepcion_pdf_v1' end;
      if public.workshop_notice_template_usable_internal(v_notice.tenant_id, v_paper) then
        v_template := v_paper;
        v_reception := public.job_reception_current_internal(v_job, v_notice.actor_id);
      else
        v_reception := null;
      end if;
    elsif v_notice.kind = 'reception_copy' and v_template is not null then
      select document.* into v_reception
        from public.mechanic_job_reception_documents document
       where document.id = v_notice.source_id and document.tenant_id = v_notice.tenant_id;
    end if;
    -- «Lista» dice hasta cuándo es sin costo a quien aceptó sus condiciones.
    if v_template = 'taller_lista_v4' then
      select public.job_pickup_free_until_internal(v_job.tenant_id, p_now, (document.document #>> '{terms,free_days}')::integer)
        into v_free_until
        from public.mechanic_job_reception_documents document
       where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id
         and (document.document #>> '{terms,daily_amount}')::integer > 0
         and exists (select 1 from public.mechanic_job_reception_acceptances acceptance where acceptance.document_id = document.id)
       order by document.version desc limit 1;
      if v_free_until is not null and public.workshop_notice_template_usable_internal(v_notice.tenant_id, 'taller_lista_v5') then
        v_template := 'taller_lista_v5';
      end if;
    end if;
    -- El comprobante le pregunta si quiere que le avisen cuando le toque la
    -- próxima mantención (20261218015000), donde está encendido.
    if v_template = 'taller_entregada_pdf_v2' then
      v_ask_on := public.maintenance_question_internal(v_notice, v_job);
      if v_ask_on is not null then
        v_template := 'taller_entregada_pdf_v3';
      end if;
    end if;
  end if;

  if v_reason is null and p_now >= v_notice.expires_at then
    v_reason := case when v_template is null then 'template_not_approved' else 'expired' end;
  end if;
  if v_reason is not null then
    update public.workshop_customer_notices
       set state = 'skipped', reason = v_reason, updated_at = clock_timestamp()
     where id = v_notice.id;
    return 'skipped';
  end if;
  -- De noche, o sin plantilla aprobada todavía: espera la siguiente pasada.
  -- Lo que pidió una persona sale a la hora que lo pide.
  if (not p_in_hours and v_notice.requested_at is null) or v_template is null then
    return 'pending';
  end if;

  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_job.tenant_id;
  v_name := nullif(btrim(coalesce(v_customer.name, '')), '');
  v_greeting := public.customer_greeting_internal(v_customer);
  v_actor := public.workshop_notice_actor_internal(v_notice.tenant_id, v_notice.actor_id, v_job.created_by);
  select channel.id into v_channel
    from public.whatsapp_channels channel
   where channel.tenant_id = v_notice.tenant_id and channel.is_active
   order by channel.created_at
   limit 1;

  v_reason := case
    when v_name is null then 'no_customer'
    when v_actor is null then 'no_actor'
    when v_channel is null then 'no_channel'
  end;

  if v_reason is null then
    v_number := coalesce(nullif(btrim(v_job.job_number), ''), 'de taller');
    v_item := public.workshop_notice_item_internal(v_job);
  end if;

  if v_reason is null and v_template in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4', 'taller_lista_v5',
                                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
    v_location := public.workshop_notice_location_internal(v_notice.tenant_id);
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
    if v_location is null then
      v_reason := 'no_store_location';
    end if;
  elsif v_reason is null and v_template = 'taller_mantencion_v1' then
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
  end if;

  if v_reason is null
     and v_template in ('taller_entregada_v1', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                        'taller_entregada_pdf_v2', 'taller_entregada_pdf_v3') then
    select public.workshop_notice_date_internal(document.service_warranty_expires_at)
      into v_until
      from public.mechanic_job_delivery_documents document
     where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id;
    if v_until is null then
      select public.workshop_notice_date_internal(event.warranty_expires_at)
        into v_until
        from public.mechanic_job_delivery_events event
       where event.id = v_notice.source_id;
    end if;
    if v_until is null then
      v_reason := 'no_warranty';
    end if;
  end if;

  -- El link o el código, al final: cada uno deja un código de cuenta nuevo,
  -- y un aviso que no sale no debe dejar códigos sueltos.
  if v_reason is null then
    if v_template in ('taller_recibida_v1', 'taller_presupuesto_v1', 'taller_lista_v1', 'taller_entregada_v1') then
      v_link := public.workshop_notice_link_internal(v_job, v_notice.kind, v_actor);
      if v_link is null then
        v_reason := 'no_store_url';
      end if;
    elsif v_template in ('taller_recibida_v2', 'taller_presupuesto_v2', 'taller_lista_v2',
                         'taller_lista_v3', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                         'taller_recibida_v3', 'taller_lista_v4', 'taller_entregada_pdf_v2',
                         'taller_lista_v5', 'taller_recepcion_firmada_v1',
                         'taller_entregada_pdf_v3',
                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
      v_code := public.workshop_notice_claim_code_internal(v_job, v_notice.kind, v_actor);
      if v_code is null then
        v_reason := 'no_customer';
      end if;
    end if;
  end if;

  -- El PDF: el código de un solo uso con que la tienda lo dibuja al enviar.
  if v_reason is null and v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                                         'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4') then
    v_total := public.workshop_notice_quote_total_internal(v_job);
    v_amount := public.workshop_notice_money_internal(v_total);
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'quote');
  elsif v_reason is null and v_template in ('taller_entregada_pdf_v1', 'taller_entregada_pdf_v2',
                                            'taller_entregada_pdf_v3') then
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'delivery');
  elsif v_reason is null and v_template in ('taller_recepcion_pdf_v1', 'taller_recepcion_pdf_v2',
                                            'taller_recepcion_firmada_v1') then
    if v_reception.id is null then
      v_reason := 'no_reception';
    else
      v_document_token := public.job_reception_document_token_internal(v_reception, v_notice.id);
      if v_template = 'taller_recepcion_pdf_v2' then
        v_code := public.job_reception_link_internal(v_reception, v_notice);
      end if;
    end if;
  elsif v_reason is null and v_template = 'taller_bodegaje_aviso_v2' then
    v_storage := public.job_storage_internal(v_job, p_now);
    if v_storage is null or (v_storage->>'days')::integer > 0 then
      v_reason := 'job_moved_on';
    end if;
  elsif v_reason is null and v_template = 'taller_presupuesto_recordatorio_v1' then
    -- El recordatorio no dice el monto; la tarjeta del resumen sí lo lleva.
    v_total := public.workshop_notice_quote_total_internal(v_job);
  elsif v_reason is null and v_template in ('taller_cambio_aprobacion_v1', 'taller_cambio_aviso_v1') then
    -- Lo escribió quien pidió el cambio (B3.3): qué se encontró o se hizo,
    -- y la plata que se le dijo. El total con el cambio es el que aprueba
    -- «Sí, háganlo».
    v_change_text := nullif(btrim(coalesce(v_notice.details->>'description', '')), '');
    v_total := nullif(v_notice.details->>'total', '')::numeric;
    v_change_amount := public.workshop_notice_money_internal(case
      when v_template = 'taller_cambio_aprobacion_v1'
        then nullif(v_notice.details->>'amount', '')::numeric
      else v_total
    end);
    if v_change_text is null or v_total is null or v_change_amount is null then
      v_reason := 'no_change_details';
    end if;
  end if;

  if v_reason is null then
    -- Trato humano (2026-11-08): la bici o el componente en vez del número
    -- de trabajo, y el presupuesto sin el monto, que va en el PDF.
    if v_template = 'taller_recepcion_pdf_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Revísalo con calma y, si tienes alguna duda, la vemos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_recepcion_pdf_v2' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Puedes aceptarlas con un toque o firmar con el dedo. Si tienes alguna duda, la vemos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_recepcion_firmada_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Arriba va tu copia del comprobante que firmaste, con el estado en que llegó y las condiciones del servicio. Te iremos contando por aquí cómo va el trabajo y, si tienes alguna duda, la vemos en este mismo chat.',
        v_greeting, v_item);
    elsif v_template = 'taller_lista_v5' then
      v_params := array[v_greeting, v_item, v_hours,
        extract(day from v_free_until)::integer || ' de ' || public.month_name_internal(v_free_until)];
      v_caption := format(
        'Hola %s, terminamos el trabajo en tu %s y ya está todo listo para el retiro. Puedes pasar %s. El retiro es sin costo hasta el %s. Si necesitas coordinarlo, avísanos por aquí.',
        v_params[1], v_params[2], v_params[3], v_params[4]);
    elsif v_template = 'taller_bodegaje_aviso_v2' then
      v_free_until := (v_storage->>'free_until')::date;
      v_params := array[v_greeting, v_item, v_job.job_number,
        'list' || public.job_item_ending_internal(v_job, v_item, (
          select count(*)::integer from public.mechanic_job_bikes job_bike
           where job_bike.tenant_id = v_job.tenant_id and job_bike.job_id = v_job.id)),
        extract(day from v_free_until)::integer || ' de ' || public.month_name_internal(v_free_until),
        extract(day from v_free_until + 1)::integer
          || case when extract(month from v_free_until + 1) <> extract(month from v_free_until)
               then ' de ' || public.month_name_internal(v_free_until + 1) else '' end,
        public.workshop_notice_money_internal((v_storage->>'daily_amount')::numeric)];
      v_caption := format(
        'Hola %s, tu %s (trabajo %s) sigue %s para el retiro. Según las condiciones que aceptaste, el retiro es sin costo hasta el %s y desde el %s se aplica el bodegaje, %s por día. Si necesitas más tiempo, cuéntanos y lo conversamos.',
        v_params[1], v_params[2], v_params[3], v_params[4], v_params[5], v_params[6], v_params[7]);
    elsif v_template = 'taller_recibida_v3' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Te iremos contando por aquí cómo va el trabajo, y si te surge cualquier duda, respóndenos en este mismo chat.',
        v_greeting, v_item);
    elsif v_template = 'taller_presupuesto_pdf_v4' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, en la parte de arriba de este mensaje te dejamos el presupuesto para tu %s: %s. Al tocar el PDF verás el detalle de cada trabajo. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v3' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s: %s, con el detalle de cada trabajo en el PDF. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v2' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s en el PDF adjunto. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos. Si está todo en orden, puedes aprobarlo directamente desde este mensaje.',
        v_greeting, v_item);
    elsif v_template = 'taller_lista_v4' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, terminamos el trabajo en tu %s y ya está todo listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_puede_retirar_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, tu %s ya está disponible para el retiro en el taller. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_presupuesto_recordatorio_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te escribimos por el presupuesto de tu %s que te enviamos hace unos días y que todavía está pendiente. Si tienes dudas o quieres ajustar algo, lo conversamos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_retiro_recordatorio_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, te recordamos que el trabajo de tu %s está terminado y listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_cambio_aprobacion_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, durante el servicio de tu %s encontramos %s. Este cambio tiene un valor de %s y necesitamos tu confirmación antes de hacerlo.',
        v_greeting, v_item, v_change_text, v_change_amount);
    elsif v_template = 'taller_cambio_aviso_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, hicimos un cambio en el servicio de tu %s y te lo contamos: %s. Con esto, el total queda en %s. Si tienes alguna duda, lo conversamos por aquí.',
        v_greeting, v_item, v_change_text, v_change_amount);
    elsif v_template = 'taller_entregada_pdf_v2' then
      v_params := array[v_greeting, v_item, v_until];
      v_caption := format(
        'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.',
        v_greeting, v_item, v_until);
    elsif v_template = 'taller_entregada_pdf_v3' then
      v_params := array[v_greeting, v_item, v_until, public.month_name_internal(v_ask_on)];
      v_caption := format(
        E'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.\n\n¿Quieres que te avisemos en %s, cuando le toque la próxima mantención?',
        v_greeting, v_item, v_until, public.month_name_internal(v_ask_on));
    elsif v_template = 'taller_mantencion_v1' then
      v_params := array[v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours];
      v_caption := format(
        'Hola %s, nos pediste que te avisáramos cuando a tu %s le tocara mantención, y ya llegó la fecha. %s. Puedes traerla %s. Si prefieres otro momento, respóndenos por aquí.',
        v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours);
    elsif v_template in ('taller_repuesto_pedido_v1', 'taller_repuesto_atraso_v1') then
      -- La fecha de ahora, no la de cuando se armó el aviso.
      select due.promised_on, due.said into v_part_on, v_part_said
        from public.job_parts_tell_due_internal(v_notice.tenant_id, p_now, v_job.id) due;
      v_params := array[v_greeting, v_item, v_part_said,
        public.customer_day_internal(v_part_on, public.tenant_business_date(v_notice.tenant_id, p_now))];
      v_caption := format(case v_template
        when 'taller_repuesto_pedido_v1' then
          'Hola %s, para seguir con tu %s estamos esperando %s. Ya hicimos el pedido y llega a más tardar el %s. Apenas terminemos te avisamos por aquí.'
        else
          'Hola %s, tenemos un atraso con tu %s: seguimos esperando %s. La nueva fecha es a más tardar el %s. Disculpa la espera; apenas terminemos te avisamos por aquí.'
        end, v_params[1], v_params[2], v_params[3], v_params[4]);
      if v_part_on is null then
        v_reason := 'job_moved_on';
      end if;
    elsif v_template = 'taller_presupuesto_pdf_v1' then
      v_params := array[v_greeting, v_number, v_amount];
      v_caption := format(
        'Hola %s, te enviamos el presupuesto de tu trabajo %s por %s. ¿Lo apruebas?',
        v_greeting, v_number, v_amount);
    elsif v_template = 'taller_entregada_pdf_v1' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. Te dejamos tu comprobante; la garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v2' then
      v_params := array[v_greeting, v_item, v_number];
      v_caption := format(
        'Hola %s, recibimos tu %s. Tu número de trabajo es %s y te avisaremos por aquí cuando esté listo.',
        v_greeting, v_item, v_number);
    elsif v_template = 'taller_presupuesto_v2' then
      v_params := array[v_greeting, v_number];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Revísalo y respóndenos por aquí para aprobarlo o hacer una consulta.',
        v_greeting, v_number);
    elsif v_template = 'taller_lista_v3' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo. Puedes retirarlo %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_lista_v2' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar. Te esperamos %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_entregada_v2' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. La garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v1' then
      v_params := array[v_greeting, v_item, v_number, v_link];
      v_caption := format(
        'Hola %s, recibimos tu %s en Viñabike. Tu número de trabajo es %s y aquí puedes seguir su estado: %s Te avisaremos por este medio cuando esté listo.',
        v_greeting, v_item, v_number, v_link);
    elsif v_template = 'taller_presupuesto_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Puedes verlo aquí: %s Para aprobarlo o hacer una consulta, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_lista_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar en Viñabike. El detalle está aquí: %s Si necesitas coordinar el retiro, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_entregada_v1' then
      v_params := array[v_greeting, v_number, v_until, v_link];
      v_caption := format(
        'Hola %s, gracias por retirar tu trabajo %s. La garantía del servicio vale hasta el %s y tu comprobante está aquí: %s Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until, v_link);
    elsif v_template = 'seguimiento_presupuesto_bicicleta' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, necesitamos tu respuesta sobre un presupuesto o aprobación pendiente en %s. Responde este mensaje para continuar.',
        v_greeting, 'Viñabike');
    elsif v_template = 'bicicleta_lista_retiro' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, tu bicicleta está lista para retiro en %s. Responde este mensaje si necesitas coordinar algo.',
        v_greeting, 'Viñabike');
    end if;

    v_components := jsonb_build_array(jsonb_build_object(
      'type', 'body',
      'parameters', (
        select jsonb_agg(jsonb_build_object('type', 'text', 'text', value) order by ord)
          from unnest(v_params) with ordinality as param(value, ord)
      )));
    if v_location is not null then
      v_components := jsonb_build_array(jsonb_build_object(
        'type', 'header',
        'parameters', jsonb_build_array(jsonb_build_object(
          'type', 'location', 'location', v_location)))) || v_components;
    end if;
    if v_code is not null then
      v_components := v_components || jsonb_build_array(jsonb_build_object(
        'type', 'button',
        'sub_type', 'url',
        -- «Sí, avísame» y «Acepto las condiciones» van primero en el suyo.
        'index', case when v_template in ('taller_entregada_pdf_v3', 'taller_recepcion_pdf_v2') then '1' else '0' end,
        'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_code))));
    end if;
  end if;

  if v_reason is null then
    -- La sesión de quien llamó se guarda y vuelve tal como estaba.
    v_session_claims := current_setting('request.jwt.claims', true);
    v_session_sub := current_setting('request.jwt.claim.sub', true);
    begin
      -- Como quien hizo el cambio: la cola, la conversación y la bandeja
      -- aplican sus reglas de equipo y de tienda a esa persona.
      perform set_config('request.jwt.claims', jsonb_build_object(
        'sub', v_actor, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_actor::text, true);

      v_binding := public.ensure_whatsapp_conversation_binding(
        p_tenant_id => v_notice.tenant_id,
        p_channel_id => v_channel,
        p_wa_id => v_notice.recipient,
        p_phone_number => v_notice.recipient,
        p_contact_name => v_name,
        p_customer_id => v_customer.id,
        p_context_type => 'job',
        p_context_id => v_job.id,
        p_conversation_id => null);
      v_conversation := (v_binding->>'conversation_id')::uuid;

      v_request := jsonb_build_object(
        'conversationId', v_conversation,
        'phoneNumber', v_notice.recipient,
        'contactName', v_name,
        'customerId', v_customer.id,
        'contextType', 'job',
        'contextId', v_job.id,
        'type', 'template',
        'templateName', v_template,
        'templateLanguage', 'es_CL',
        'caption', v_caption,
        'templateComponents', v_components,
        'metadata', jsonb_build_object(
          'source', 'workshop_notice',
          -- Un reenvío es otro mensaje: lleva su número de intento para
          -- no chocar con la clave del anterior.
          'client_message_id', 'workshop-notice:' || v_notice.id
            || case when v_notice.attempt_count > 0
                 then ':' || v_notice.attempt_count else '' end,
          'greeting_name_source', 'contact_preference',
          'template_purpose', 'workshop_' || v_notice.kind,
          'template_name', v_template,
          'template_language', 'es_CL',
          'message_category', 'utility',
          'workshop_notice_id', v_notice.id,
          'job_id', v_job.id));
      if v_document_token is not null then
        v_request := v_request || jsonb_build_object('templateDocumentToken', v_document_token);
      end if;
      -- «Aprobar presupuesto» aprueba de verdad: whatsapp-send verifica el
      -- trabajo, pone la clave de un solo uso en la respuesta rápida y deja
      -- la tarjeta del presupuesto en la conversación
      -- (`apply_whatsapp_job_action`).
      -- En la v3, «Revisar y aprobar» pide el resumen (`review_quote`).
      -- El recordatorio del presupuesto lleva el mismo «Revisar y aprobar».
      if v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                        'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                        'taller_presupuesto_recordatorio_v1') then
        v_request := v_request || jsonb_build_object(
          'actionType', case when v_template in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                                                 'taller_presupuesto_recordatorio_v1')
            then 'review_quote' else 'approve_quote' end,
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          'amount', v_total);
      end if;
      -- «Acepto las condiciones» acepta la versión que va en este mismo mensaje.
      if v_template in ('taller_recepcion_pdf_v1', 'taller_recepcion_pdf_v2') then
        v_request := v_request || jsonb_build_object(
          'actionType', 'accept_reception',
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          -- Reenviado con otra versión, el mensaje anterior sigue aceptando la suya.
          'metadata', v_request->'metadata' || jsonb_build_object('reception_document_id', v_reception.id));
      end if;
      -- «Sí, háganlo» y «No, gracias» llevan su clave (B3.3); el monto de la
      -- tarjeta es el total con el cambio, el que queda aprobado.
      if v_template = 'taller_cambio_aprobacion_v1' then
        v_request := v_request || jsonb_build_object(
          'actionType', 'approve_change',
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          'amount', v_total);
      end if;
      v_result := public.enqueue_whatsapp_message_v1(v_request);
      v_message := nullif(v_result->>'message_id', '')::uuid;
      if v_message is null then
        v_reason := 'send_not_accepted';
      end if;
    exception when others then
      v_reason := left('send_failed: ' || sqlerrm, 280);
    end;
    perform set_config('request.jwt.claims', coalesce(v_session_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_session_sub, ''), true);
  end if;

  if v_message is not null then
    update public.workshop_customer_notices
       set state = 'sent', sent_at = clock_timestamp(), template_name = v_template,
           message_id = v_message, attempt_count = attempt_count + 1,
           reason = null, updated_at = clock_timestamp(),
           -- Lo que se le preguntó, tal cual, y para cuándo: es lo que acepta
           -- al tocar «Sí, avísame».
           details = case
             -- Qué versión de la recepción llevaba: es la que acepta su botón.
             when v_reception.id is not null then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('reception_document_id', v_reception.id)
             when v_template = 'taller_lista_v5' then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('free_until', v_free_until)
             -- Para cuándo se le dijo: si cambia, se le avisa.
             when v_part_on is not null then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('promised_on', v_part_on, 'part', v_part_said)
             when v_ask_on is null then details
             else coalesce(details, '{}'::jsonb) || jsonb_build_object(
               'maintenance_on', v_ask_on, 'maintenance_question', v_caption) end
     where id = v_notice.id;
    -- En qué mensaje va cada enlace para firmar: es parte de la prueba.
    update public.mechanic_job_reception_links link
       set message_id = v_message
     where link.notice_id = v_notice.id and link.message_id is null;
    return 'sent';
  end if;

  update public.workshop_customer_notices
     set state = case when v_reason like 'send_%' then 'failed' else 'skipped' end,
         reason = v_reason, template_name = v_template,
         attempt_count = attempt_count + 1, updated_at = clock_timestamp()
   where id = v_notice.id;
  return case when v_reason like 'send_%' then 'failed' else 'skipped' end;
end;
$function$;

create or replace function public.workshop_notice_document_v1(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_hash text;
  v_row public.workshop_notice_document_tokens%rowtype;
  v_order_token public.supplier_order_document_tokens%rowtype;
  v_notice public.workshop_customer_notices%rowtype;
  v_document_id uuid;
  v_quote jsonb;
  v_order jsonb;
  v_job public.mechanic_jobs%rowtype;
  v_reception public.mechanic_job_reception_documents%rowtype;
begin
  if coalesce(p_token, '') !~ '^[A-Za-z0-9_-]{43}$' then
    return null;
  end if;
  v_hash := encode(extensions.digest(convert_to(p_token, 'UTF8'), 'sha256'), 'hex');

  select * into v_row
    from public.workshop_notice_document_tokens token
   where token.token_sha256 = v_hash
   for update;
  if not found then
    -- El pedido de la mañana a un proveedor.
    select * into v_order_token
      from public.supplier_order_document_tokens token
     where token.token_sha256 = v_hash
     for update;
    if not found or v_order_token.expires_at <= clock_timestamp() or v_order_token.reads >= 10 then
      return null;
    end if;
    update public.supplier_order_document_tokens
       set reads = reads + 1, last_read_at = clock_timestamp()
     where id = v_order_token.id;
    v_order := public.purchase_order_document_projection_internal(
      v_order_token.purchase_invoice_id, v_order_token.tenant_id, v_order_token.created_at);
    if v_order is null or jsonb_array_length(v_order -> 'lines') = 0 then
      return null;
    end if;
    return jsonb_build_object('kind', 'supplier_order', 'document', v_order);
  end if;

  if v_row.expires_at <= clock_timestamp() or v_row.reads >= 10 then
    return null;
  end if;
  update public.workshop_notice_document_tokens
     set reads = reads + 1, last_read_at = clock_timestamp()
   where id = v_row.id;

  if v_row.kind = 'delivery' then
    select document.id into v_document_id
      from public.mechanic_job_standing_delivery_documents document
     where document.tenant_id = v_row.tenant_id
       and document.job_id = v_row.job_id;
    if v_document_id is null then
      return null;
    end if;
    return jsonb_build_object(
      'kind', 'delivery',
      'document', public.job_delivery_document_projection_internal(v_document_id));
  end if;

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = v_row.notice_id
     and notice.tenant_id = v_row.tenant_id;
  if v_row.kind = 'reception' then
    select * into v_reception
      from public.mechanic_job_reception_documents document
     where document.id = v_row.reception_document_id and document.tenant_id = v_row.tenant_id;
    return jsonb_build_object(
      'kind', 'reception',
      'document', public.job_reception_json_internal(v_reception,
        -- El botón con que este aviso se acepta, para que el PDF lo nombre.
        case when v_notice.template_name in ('taller_recepcion_pdf_v1', 'taller_recepcion_pdf_v2')
          then 'Acepto las condiciones' end)
        || case when v_notice.template_name = 'taller_recepcion_pdf_v2'
             then jsonb_build_object('sign_button', 'Firmar con el dedo') else '{}'::jsonb end);
  end if;
  select * into v_job from public.mechanic_jobs job where job.id = v_row.job_id and job.tenant_id = v_row.tenant_id;
  v_reception := public.job_reception_waiting_internal(v_job);
  v_quote := public.job_quote_document_projection_internal(v_row.job_id, v_row.tenant_id);
  if v_quote is null then
    return null;
  end if;
  return jsonb_build_object(
    'kind', 'quote',
    'document', v_quote || jsonb_build_object(
      -- El texto de la ficha y el lugar de cada línea son para comparar versiones.
      'lines', (select jsonb_agg(line.value - 'catalog_name' - 'position' order by line.ordinality)
                  from jsonb_array_elements(v_quote->'lines') with ordinality line),
      'issued_at', coalesce(v_notice.source_at, v_row.created_at),
      -- El botón con que este aviso se aprueba, para que el PDF lo nombre.
      'approve_button', case
        when v_notice.template_name in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4')
          then 'Revisar y aprobar'
        when v_notice.template_name in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2')
          then 'Aprobar presupuesto'
      end)
      -- La segunda oportunidad de aceptar las condiciones con que dejó la bici.
      || case when v_reception.id is null then '{}'::jsonb else jsonb_build_object('reception', jsonb_build_object(
           'steps', v_reception.document->'steps', 'conditions', v_reception.document->'conditions')) end);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Lo que pide la página de la firma
-- ---------------------------------------------------------------------------

-- La recepción de ese enlace: `open` mientras se puede firmar, `signed` si ya tiene firma y
-- `closed` si el trabajo se cerró o el cliente firmó otra versión.
create or replace function public.job_reception_link_state_internal(p_link public.mechanic_job_reception_links)
returns jsonb
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  -- «paper», no «document»: así se llama también su columna.
  select jsonb_build_object(
    'state', case
      when exists (select 1 from public.mechanic_job_reception_acceptances said
                    where said.document_id = paper.id and said.signature is not null) then 'signed'
      when public.workshop_notice_stale_reason_internal('received', job) is not null
        or exists (select 1 from public.mechanic_job_reception_acceptances said
                    where said.tenant_id = job.tenant_id and said.job_id = job.id and said.signature is not null) then 'closed'
      else 'open' end,
    'document', public.job_reception_json_internal(paper))
    from public.mechanic_job_reception_documents paper
    join public.mechanic_jobs job on job.id = paper.job_id and job.tenant_id = paper.tenant_id
   where paper.id = p_link.document_id and paper.tenant_id = p_link.tenant_id and job.deleted_at is null;
$function$;

-- Vacío si el código no existe, venció o ya se usó más de lo que se usa un documento.
create or replace function public.job_reception_link_open_internal(p_token text)
returns public.mechanic_job_reception_links
language plpgsql
security definer
set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_link public.mechanic_job_reception_links%rowtype;
begin
  if coalesce(p_token, '') !~ '^[A-Za-z0-9_-]{43}$' then
    return null;
  end if;
  update public.mechanic_job_reception_links link
     set reads = reads + 1, last_read_at = clock_timestamp()
   where link.token_sha256 = encode(extensions.digest(convert_to(p_token, 'UTF8'), 'sha256'), 'hex')
     and link.expires_at > clock_timestamp()
     and link.reads < 300
  returning * into v_link;
  return v_link;
end;
$function$;

create or replace function public.job_reception_by_link_v1(p_token text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_link public.mechanic_job_reception_links := public.job_reception_link_open_internal(p_token);
begin
  if v_link.id is null then
    return null;
  end if;
  return public.job_reception_link_state_internal(v_link);
end;
$function$;

-- La firma del cliente a la versión que está viendo. Contesta cómo quedó; si algo no calza lo
-- dice en `problem`, y no pierde lo que la página ya tiene dibujado.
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
  -- El mensaje ya no espera su respuesta en la bandeja.
  update public.messages message
     set metadata = message.metadata || jsonb_build_object(
           'status', 'accepted', 'responded_at', v_now, 'responded_via', 'signature_link')
   where message.id = v_link.message_id and message.tenant_id = v_link.tenant_id
     and message.type = 'action_request'
     and lower(coalesce(message.metadata->>'status', 'pending')) = 'pending';
  perform public.job_reception_send_copy_internal(v_link.document_id);
  return public.job_reception_link_state_internal(v_link);
end;
$function$;

revoke all on function
  public.job_reception_link_internal(public.mechanic_job_reception_documents, public.workshop_customer_notices),
  public.job_reception_link_state_internal(public.mechanic_job_reception_links),
  public.job_reception_link_open_internal(text),
  public.job_reception_by_link_v1(text),
  public.sign_job_reception_by_link_v1(text, text, jsonb)
  from public, anon, authenticated, service_role;
-- Las llama el servidor de la tienda, sin sesión: el código es la llave.
grant execute on function
  public.job_reception_by_link_v1(text),
  public.sign_job_reception_by_link_v1(text, text, jsonb)
  to anon;

-- ---------------------------------------------------------------------------
-- 4. El manual del taller, que lee el asistente, lo cuenta
-- ---------------------------------------------------------------------------

create or replace function public.shop_manual_terms_internal(p_tenant_id uuid)
 RETURNS TABLE(fact_key text, area text, title text, body text, why text, keywords text[], note text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with said as (
    select (terms->>'free_days')::integer as free, (terms->>'daily_amount')::integer as daily, (terms->>'cap_amount')::integer as cap,
           (terms->>'service_warranty_days')::integer as service, (terms->>'parts_warranty_months')::integer as parts
      from public.workshop_reception_terms_internal(p_tenant_id) terms
  ), words as (
    select said.*,
           case said.service when 1 then '1 día' else said.service || ' días' end as service_words,
           case said.parts when 1 then '1 mes' else said.parts || ' meses' end as parts_words,
           -- Los plazos en una frase, como en el documento.
           'retirarla es sin costo hasta ' || case said.free when 1 then '1 día' else said.free || ' días' end
             || ' después del aviso de que está lista'
             || case when said.daily > 0 then '; después, ' || public.workshop_notice_money_internal(said.daily) || ' por día'
                  || case when said.cap > 0 then ', con tope de ' || public.workshop_notice_money_internal(said.cap) else '' end
                else '' end as pickup,
           (select lower(btrim(setting.value)) = 'on' from public.company_settings setting
             where setting.tenant_id = p_tenant_id and setting.key = 'workshop_reception_mode') as is_on
      from said
  )
  select 'garantia', 'clientes', 'Qué garantía tiene lo que hace el taller',
         case when words.service > 0 or words.parts > 0 then concat_ws(E'\n',
           concat_ws(' y ', case when words.service > 0 then words.service_words || ' por el trabajo' end,
                            case when words.parts > 0 then words.parts_words || ' por los repuestos nuevos que puso el taller' end)
             || ', desde el día en que se entrega. Es sin perjuicio de la garantía legal.',
           'Cada entrega conserva la garantía con que salió: hasta cuándo dura lo dice su comprobante.') end,
         'Los plazos se cambian en Taller › Avisos y garantía.',
         array['garantía', 'cuánto dura', 'volvió', 'reclamo', 'falló', 'salió malo', 'repuesto malo', 'comprobante'],
         'los plazos de Avisos y garantía'
    from words
  union all
  select 'condiciones_recepcion', 'recepcion', 'Con qué condiciones se deja una bici',
         case when words.is_on then concat_ws(E'\n',
           'Al dejarla, el cliente acepta el retiro, el bodegaje y la garantía: ' || words.pickup || '.',
           -- Desde que Meta aprueba el mensaje con sus dos botones (20261224080000).
           case when public.workshop_notice_template_usable_internal(p_tenant_id, 'taller_recepcion_pdf_v2')
             then 'Le llega el documento por WhatsApp con dos botones: «Acepto las condiciones», de un toque, y «Firmar con el dedo», que lo abre para firmarlo en su celular. En el mesón firma en el celular del taller, en «Condiciones y firma».'
             else 'Le llega el documento por WhatsApp con el botón «Acepto las condiciones». En el mesón también puede firmar en el celular, en «Condiciones y firma».' end,
           'Si no quiere firmar, la bici se recibe igual y el trabajo sigue. Puede aceptar después, al aprobar el presupuesto.',
           case when words.daily > 0 then 'El bodegaje no se cobra solo: en la entrega se ven los días y el monto, y quien entrega decide si lo agrega a la factura. A quien no aceptó no se le cobra.' end,
           'Las bicis que ya estaban en el taller cuando se encendió no entran.',
           'El documento se ve y se manda de nuevo desde el trabajo: Estado › «Pasos del trabajo» › «Recepción».')
         else concat_ws(E'\n',
           'Los documentos con condiciones y firma están hechos y todavía apagados: se encienden en Taller › Avisos y garantía, «Recepción con condiciones». Mientras tanto nadie firma ni se cobra bodegaje.',
           'Cuando se enciendan, el cliente las acepta por WhatsApp o con su firma en el celular: ' || words.pickup || '.',
           'Si no las acepta, la bici se recibe igual y el trabajo sigue; a ese cliente no se le cobra bodegaje.') end,
         'Los plazos se cambian en Taller › Avisos y garantía. Un cobro que nadie aceptó antes no se puede hacer.',
         array['condiciones', 'firma', 'firmar', 'no quiere firmar', 'aceptar', 'recepción', 'bodegaje', 'guardar', 'retirar', 'hasta cuándo', 'plazo', 'documento', 'dejar la bici', 'abandonada'],
         'los plazos de Avisos y garantía'
    from words;
$function$;

-- El manual cambia cuando Meta aprueba el mensaje, sin que nadie se acuerde.
create or replace trigger shop_manual_follows_reception_message
  after insert or update of status, category on public.whatsapp_template_reviews
  for each row
  when (new.template_name = 'taller_recepcion_pdf_v2')
  execute function public.shop_manual_follows_terms_internal();

commit;
