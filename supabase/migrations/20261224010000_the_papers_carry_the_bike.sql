-- Los papeles del cliente llevan la foto de su bici, su talla y la ciudad del taller, y le
-- dicen a la bici como se la nombra a su dueño (dueño, 2026-12-23: «me gustó lo que armaste de
-- los documentos»). Contrato: docs/architecture/documentos-para-el-cliente.md.
--
-- La huella del presupuesto sale sólo de sus líneas y sus montos: estas claves nuevas no hacen
-- otra versión de uno ya enviado (`mechanic_job_quote_content_hash_internal`).

begin;

set local lock_timeout = '5s';

create or replace function public.bike_name_for_customer_internal(p_brand text, p_model text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  -- Cómo se le nombra su bici al cliente, en un aviso y en un papel. Al ingresarla se escribe
  -- como se puede: «BICI NIÑO», «Generica», «RUEDA», «armada por cliente» (2026-12-23).
  with typed as (
    select raw.ord,
           btrim(regexp_replace(regexp_replace(coalesce(raw.name, ''), '\([^)]*\)', ' ', 'g'), '\s+', ' ', 'g')) as name
      from (values (1, p_brand), (2, p_model)) raw(ord, name)
  ), folded as (
    select typed.*, translate(lower(name), 'áéíóúüñ', 'aeiouun') as plain from typed
  ), said as (
    select ord,
           case
             when plain ~ '^(bici(cleta)?\s+)?(de\s+|para\s+)?nin[oa]s?$'
               then case when plain ~ 'nina' then 'de niña' else 'de niño' end
             when plain ~ '^sillas?\s+de\s+ruedas?$' then 'silla de ruedas'
             when plain ~ '^(rueda|bicicleta|bici|triciclo|monopatin|scooter|coche|carro)$' and name = upper(name) then lower(name)
             -- Escrito entero en minúsculas: «trek marlin».
             when name = lower(name) and plain ~ '^[a-z]' and plain !~ '\s(de|para|con)\s' then initcap(name)
             else name
           end as name,
           plain
      from folded
     where plain !~ '^([-._/* ]*|x{2,}|generic[oa]|sin (marca|modelo|nombre)|no (tiene|sabe)|desconocid[oa]|n/?a|nn|s/?m|armad[oa] por (el )?cliente|bici(cleta)?)$'
  )
  select case
    when brand.name is null and model.name is null then null
    when coalesce(brand.name, model.name) in ('de niño', 'de niña') and (brand.name is null or model.name is null)
      then 'bicicleta ' || coalesce(brand.name, model.name)
    when 'silla de ruedas' in (brand.name, model.name) then 'silla de ruedas'
    when brand.name is null or model.name is null then coalesce(brand.name, model.name)
    when model.plain = brand.plain or starts_with(model.plain, brand.plain || ' ') then model.name
    else brand.name || ' ' || model.name end
    from (select 1) one
    left join said brand on brand.ord = 1
    left join said model on model.ord = 2
$function$;

revoke all on function public.bike_name_for_customer_internal(text, text) from public, anon, authenticated, service_role;

-- La imagen de la bici de un trabajo. Con dos bicis no hay una que lo represente.
create or replace function public.job_bike_image_internal(p_job public.mechanic_jobs)
returns text
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select case when count(*) = 1 then max(one.image) end
    from (
      select bike.id, nullif(btrim(coalesce(nullif(btrim(bike.image_url), ''), bike.image_urls[1])), '') as image
        from public.bikes bike
       where bike.tenant_id = p_job.tenant_id
         and bike.id in (
           select job_bike.bike_id from public.mechanic_job_bikes job_bike
            where job_bike.tenant_id = p_job.tenant_id and job_bike.job_id = p_job.id
           union select p_job.bike_id)
    ) one;
$function$;

create or replace function public.shop_city_internal(p_tenant_id uuid)
returns text
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select nullif(btrim(setting.value), '')
    from public.website_settings setting
   where setting.tenant_id = p_tenant_id and setting.key = 'seo_address_city'
   limit 1;
$function$;

revoke all on function public.job_bike_image_internal(public.mechanic_jobs) from public, anon, authenticated, service_role;
revoke all on function public.shop_city_internal(uuid) from public, anon, authenticated, service_role;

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
    'bike_image_url', public.job_bike_image_internal(job),
    'city', public.shop_city_internal(job.tenant_id),
    'lines', public.job_quote_paper_lines_json_internal(job.tenant_id, job.id),
    'later', public.job_paper_all_later_internal(job.tenant_id, job.id, false),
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
            'frame_size', nullif(trim(bike.frame_size), ''),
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
            'frame_size', nullif(trim(bike.frame_size), ''),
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
    'lines', public.job_delivery_lines_internal(job.tenant_id, job.id),
    'later', public.job_paper_all_later_internal(job.tenant_id, job.id, true)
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
    'bike_image_url', public.job_bike_image_internal(job),
    'snapshot', (document.snapshot - 'client_request' - 'diagnosis' - 'work_performed')
      || jsonb_build_object(
        'bikes', coalesce((
          select jsonb_agg((bike.value - 'work_requested' - 'work_performed') || jsonb_build_object(
                   'brand', null,
                   'model', public.bike_name_for_customer_internal(bike.value->>'brand', bike.value->>'model'))
                 order by bike.ordinality)
            from jsonb_array_elements(case when jsonb_typeof(document.snapshot->'bikes') = 'array' then document.snapshot->'bikes' else '[]' end)
                   with ordinality bike), '[]'::jsonb),
        'lines', coalesce((
          select jsonb_agg(line.value - 'catalog_name' - 'before' order by line.ordinality)
            from jsonb_array_elements(case when jsonb_typeof(document.snapshot->'lines') = 'array' then document.snapshot->'lines' else '[]' end)
                   with ordinality line), '[]'::jsonb),
        -- Sin bicicleta, el componente: «Rueda», y no lo que se anotó de ella.
        'subject_notes', (
          select upper(left(item.name, 1)) || substr(item.name, 2)
            from (select nullif(public.workshop_notice_item_internal(job), 'componente') as name) item)),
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

commit;
