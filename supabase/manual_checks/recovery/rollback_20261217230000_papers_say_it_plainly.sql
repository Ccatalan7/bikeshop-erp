-- Vuelta atrás de 20261217230000: los papeles vuelven a como estaban el 2026-12-17.
--
-- ANTES: si ya corrió 20261217231000, su vuelta atrás; y volver a la tienda de antes de ese
-- cambio, porque la de ahora lee «Mi cuenta» con las dos funciones que aquí se quitan.
--
-- Los comprobantes ya entregados recuperan el texto que tenían (`before`); los que nacieron
-- después, el de la ficha (`catalog_name`). No se pierde nada.
--
-- Cómo se comparan dos versiones de un presupuesto se queda como está (la huella, las
-- diferencias, `job_quote_compare_internal` y `mechanic_job_quote_versions_v1`): lee las dos
-- formas, y con la anterior las enviadas desde entonces se verían cambiadas.
begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.job_delivery_document_snapshot_internal(p_tenant_id uuid, p_job_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'job_number', job.job_number,
    'customer', jsonb_build_object('name', nullif(trim(customer.name), '')),
    'client_request', nullif(trim(job.client_request), ''),
    'diagnosis', nullif(trim(job.diagnosis), ''),
    'work_performed', nullif(trim(job.work_performed), ''),
    'subject_notes', nullif(trim(job.subject_notes), ''),
    'bikes', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'job_bike_id', job_bike.id,
            'brand', nullif(trim(bike.brand), ''),
            'model', nullif(trim(bike.model), ''),
            'year', bike.year,
            'color', nullif(trim(bike.color), ''),
            'serial_number', nullif(trim(bike.serial_number), ''),
            'work_requested', nullif(trim(job_bike.work_requested), ''),
            'work_performed', nullif(trim(job_bike.work_performed), '')
          )
          order by job_bike.order_index, job_bike.created_at
        )
          from public.mechanic_job_bikes job_bike
          left join public.bikes bike
            on bike.id = job_bike.bike_id
           and bike.tenant_id = job_bike.tenant_id
         where job_bike.tenant_id = job.tenant_id
           and job_bike.job_id = job.id
      ),
      (
        select jsonb_build_array(
          jsonb_build_object(
            'job_bike_id', null,
            'brand', nullif(trim(bike.brand), ''),
            'model', nullif(trim(bike.model), ''),
            'year', bike.year,
            'color', nullif(trim(bike.color), ''),
            'serial_number', nullif(trim(bike.serial_number), ''),
            'work_requested', nullif(trim(job.client_request), ''),
            'work_performed', nullif(trim(job.work_performed), '')
          )
        )
          from public.bikes bike
         where bike.id = job.bike_id
           and bike.tenant_id = job.tenant_id
      ),
      '[]'::jsonb
    ),
    'lines', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'kind', case item.item_type
              when 'service' then 'service'
              when 'product' then 'part'
              else 'other'
            end,
            'name', coalesce(
              nullif(trim(item.product_name), ''),
              nullif(trim(item.description), '')
            ),
            'quantity', item.quantity,
            'job_bike_id', item.job_bike_id
          )
          -- Qué rueda o qué lado, como en el presupuesto.
          || jsonb_strip_nulls(jsonb_build_object(
               'detail', public.job_line_customer_detail_internal(
                 item.item_type, item.location_key, item.service_configuration_data,
                 item.same_name > 1 or public.job_line_says_side_internal(item.tenant_id, coalesce(item.product_id, item.service_product_id),
                   item.item_type, item.system_key, item.product_name, item.location_key, item.service_configuration_data))))
          order by item.created_at, item.id
        )
          from (
            select line.*,
                   count(*) over (
                     partition by line.job_bike_id, public.job_line_name_key_internal(
                       coalesce(nullif(trim(line.product_name), ''), line.description))) as same_name
              from public.mechanic_job_items line
             where line.tenant_id = job.tenant_id
               and line.job_id = job.id
          ) item
      ),
      '[]'::jsonb
    )
  )
    from public.mechanic_jobs job
    left join public.customers customer
      on customer.id = job.customer_id
     and customer.tenant_id = job.tenant_id
   where job.tenant_id = p_tenant_id
     and job.id = p_job_id;
$function$;

CREATE OR REPLACE FUNCTION public.job_delivery_document_projection_internal(p_document_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'id', document.id,
    'job_id', document.job_id,
    'job_number', document.job_number,
    'delivered_at', document.delivered_at,
    'service_warranty_days', document.service_warranty_days,
    'service_warranty_expires_at',
      coalesce(warranty.warranty_expires_at, document.service_warranty_expires_at),
    'service_warranty_days_remaining', greatest(
      ceil(extract(epoch from (
        coalesce(warranty.warranty_expires_at, document.service_warranty_expires_at)
        - clock_timestamp()
      )) / 86400.0),
      0
    )::integer,
    'parts_warranty_months', document.parts_warranty_months,
    'parts_warranty_expires_at', document.parts_warranty_expires_at,
    'parts_warranty_days_remaining', greatest(
      ceil(extract(epoch from (document.parts_warranty_expires_at - clock_timestamp())) / 86400.0),
      0
    )::integer,
    'invoice_id', job.invoice_id,
    'snapshot', document.snapshot,
    -- El membrete y la dirección de la tienda, de la misma regla que la
    -- oferta de una cotización: lo que la tienda ya publica.
    'storefront', public.storefront_identity_internal(document.tenant_id)
      || jsonb_strip_nulls(jsonb_build_object('storeUrl', (
           select nullif(btrim(setting.value), '')
             from public.website_settings setting
            where setting.tenant_id = document.tenant_id
              and setting.key = 'store_url'
         )))
  )
    from public.mechanic_job_delivery_documents document
    join public.mechanic_jobs job
      on job.id = document.job_id
     and job.tenant_id = document.tenant_id
    left join public.mechanic_job_service_warranty_view warranty
      on warranty.job_id = document.job_id
     and warranty.tenant_id = document.tenant_id
   where document.id = p_document_id;
$function$;

CREATE OR REPLACE FUNCTION public.job_quote_document_projection_internal(p_job_id uuid, p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'job_id', job.id,
    'job_number', job.job_number,
    'valid_until', job.quotation_valid_until,
    'customer', jsonb_build_object('name', nullif(btrim(customer.name), '')),
    'item', public.workshop_notice_item_internal(job),
    'client_request', nullif(btrim(job.client_request), ''),
    'diagnosis', nullif(btrim(job.diagnosis), ''),
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
          'kind', case item.item_type
            when 'service' then 'service'
            when 'product' then 'part'
            else 'other'
          end,
          'name', coalesce(nullif(btrim(item.product_name), ''), nullif(btrim(item.description), ''), 'Ítem'),
          'quantity', item.quantity,
          'unit_price', item.unit_price,
          'total', item.total_price)
          -- Qué rueda o qué lado, sólo cuando la línea lo dice: dos
          -- enrayados no son la misma línea.
          || jsonb_strip_nulls(jsonb_build_object(
               'detail', public.job_line_customer_detail_internal(
                 item.item_type, item.location_key, item.service_configuration_data,
                 item.same_name > 1 or public.job_line_says_side_internal(item.tenant_id, coalesce(item.product_id, item.service_product_id),
                   item.item_type, item.system_key, item.product_name, item.location_key, item.service_configuration_data))))
        order by item.created_at, item.id)
        from (
          select line.*,
                 -- Cuántas líneas del trabajo se llaman igual.
                 count(*) over (
                   partition by public.job_line_name_key_internal(
                     coalesce(nullif(btrim(line.product_name), ''), line.description))) as same_name
            from public.mechanic_job_items line
           where line.job_id = job.id
             and line.tenant_id = job.tenant_id
        ) item
    ), '[]'::jsonb),
    'subtotal', (
      select round(coalesce(sum(item.total_price), 0))
        from public.mechanic_job_items item
       where item.job_id = job.id
         and item.tenant_id = job.tenant_id
    ),
    'discount', round(coalesce(job.discount_amount, 0)),
    'total', public.workshop_notice_quote_total_internal(job),
    'storefront', public.storefront_identity_internal(job.tenant_id)
  )
    from public.mechanic_jobs job
    left join public.customers customer
      on customer.id = job.customer_id
     and customer.tenant_id = job.tenant_id
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id
     and job.deleted_at is null;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_document_v1(p_token text)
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
      from public.mechanic_job_delivery_documents document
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
  v_quote := public.job_quote_document_projection_internal(v_row.job_id, v_row.tenant_id);
  if v_quote is null then
    return null;
  end if;
  return jsonb_build_object(
    'kind', 'quote',
    'document', v_quote || jsonb_build_object(
      'issued_at', coalesce(v_notice.source_at, v_row.created_at),
      -- El botón con que este aviso se aprueba, para que el PDF lo nombre.
      'approve_button', case
        when v_notice.template_name in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4')
          then 'Revisar y aprobar'
        when v_notice.template_name in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2')
          then 'Aprobar presupuesto'
      end));
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_email_payload_internal(p_notice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_tenant public.tenants%rowtype;
  v_settings public.transactional_email_settings%rowtype;
  v_document public.mechanic_job_delivery_documents%rowtype;
  v_store text;
  v_link text;
  v_has_parts boolean := false;
begin
  select * into v_notice from public.workshop_customer_notices where id = p_notice_id;
  select * into v_job from public.mechanic_jobs
   where id = v_notice.job_id and tenant_id = v_notice.tenant_id;
  select * into v_customer from public.customers
   where id = v_job.customer_id and tenant_id = v_job.tenant_id;
  select * into v_tenant from public.tenants where id = v_notice.tenant_id;
  select * into v_settings from public.transactional_email_settings where tenant_id = v_notice.tenant_id;
  v_store := public.workshop_notice_store_url_internal(v_notice.tenant_id);
  v_link := public.workshop_notice_link_internal(v_job, v_notice.kind, v_notice.actor_id);
  if v_notice.kind = 'delivered' then
    select * into v_document from public.mechanic_job_delivery_documents
     where tenant_id = v_job.tenant_id and job_id = v_job.id;
    v_has_parts := coalesce((
      select bool_or(line->>'kind' = 'part')
        from jsonb_array_elements(coalesce(v_document.snapshot->'lines', '[]'::jsonb)) line
    ), false);
  end if;

  return jsonb_build_object(
    'noticeId', v_notice.id,
    'kind', v_notice.kind,
    'recipient', v_notice.recipient,
    'sender', jsonb_strip_nulls(jsonb_build_object(
      'enabled', coalesce(v_settings.enabled, false) and v_settings.delivery_mode = 'send',
      'name', v_settings.from_name,
      'email', v_settings.from_email,
      'replyTo', v_settings.reply_to_email
    )),
    'store', jsonb_strip_nulls(jsonb_build_object(
      'name', v_tenant.shop_name,
      'logoUrl', case
        when v_tenant.logo_url ~* '^https://[^[:space:]]+$' then v_tenant.logo_url
        else (
          select setting.value from public.website_settings setting
           where setting.tenant_id = v_notice.tenant_id
             and setting.key = 'company_logo_url'
             and setting.value ~* '^https://[^[:space:]]+$'
           limit 1
        )
      end,
      'storeUrl', v_store,
      'timezone', coalesce(v_tenant.timezone, 'America/Santiago'),
      'brandColor', (
        select case
          when setting.value ~ '^#[0-9A-Fa-f]{6}$' then upper(setting.value)
          when setting.value ~ '^[0-9]{1,10}$'
            then '#' || upper(lpad(to_hex(setting.value::bigint & 16777215), 6, '0'))
        end
          from public.website_settings setting
         where setting.tenant_id = v_notice.tenant_id and setting.key = 'theme_primary_color'
         limit 1
      )
    )),
    'job', jsonb_strip_nulls(jsonb_build_object(
      'number', v_job.job_number,
      -- El saludo que eligió el cliente (20261121200000); el nombre entero
      -- queda para un correo anterior al cambio.
      'customerName', nullif(btrim(v_customer.name), ''),
      'customerGreeting', public.customer_greeting_internal(v_customer),
      'item', public.workshop_notice_item_internal(v_job),
      'intake', coalesce(v_job.intake_kind, 'bike'),
      'request', nullif(btrim(v_job.client_request), ''),
      'receivedAt', coalesce(v_job.arrival_date, v_job.created_at),
      'total', case
        when v_notice.kind = 'quote_ready' and coalesce(v_job.total_cost, 0) > 0 then v_job.total_cost
      end
    )),
    'delivery', case when v_notice.kind = 'delivered' and v_document.id is not null then
      jsonb_strip_nulls(jsonb_build_object(
        'deliveredAt', v_document.delivered_at,
        'workPerformed', coalesce(
          nullif(btrim(v_document.snapshot->>'work_performed'), ''),
          nullif(btrim(v_job.work_performed), '')),
        'serviceWarrantyUntil', case
          when v_document.service_warranty_days > 0 then v_document.service_warranty_expires_at
        end,
        'partsWarrantyUntil', case
          when v_has_parts and v_document.parts_warranty_months > 0 then v_document.parts_warranty_expires_at
        end
      ))
    end,
    'link', v_link,
    'linkKind', case when v_link like '%/cuenta/vincular#c=%' then 'claim' else 'portal' end,
    'preferencesLink', case when v_store is null then null else v_store || '/cuenta/perfil' end
  );
end;
$function$;

update public.mechanic_job_delivery_documents document
   set snapshot = (document.snapshot - 'later') || jsonb_build_object('lines', (
         select coalesce(jsonb_agg(coalesce(line.value->'before',
                  (line.value - 'catalog_name') || jsonb_build_object('name', line.value->'catalog_name')) order by line.ordinality), '[]'::jsonb)
           from jsonb_array_elements(document.snapshot->'lines') with ordinality line))
 where exists (select 1 from jsonb_array_elements(case when jsonb_typeof(document.snapshot->'lines') = 'array' then document.snapshot->'lines' else '[]' end) line
                where line ? 'catalog_name');

drop function public.list_my_workshop_jobs_v1(uuid);
drop function public.list_my_bikes_v1(uuid);
drop function public.job_delivery_lines_internal(uuid, uuid);
drop function public.job_paper_later_internal(uuid, uuid);
drop function public.job_paper_names_internal(uuid, uuid);
drop function public.job_paper_lines_internal(uuid, uuid);
drop function public.job_line_paper_name_internal(uuid, text, uuid, text, text);

notify pgrst, 'reload schema';

commit;
