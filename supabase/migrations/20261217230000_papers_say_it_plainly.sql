-- Los papeles que recibe el cliente dicen las cosas como se conversan (2026-12-17).
--
-- El PDF del presupuesto y el comprobante de entrega imprimían lo que el taller escribió
-- para sí mismo: la ficha del repuesto como viene en la caja, y las notas de «Lo que pidió»,
-- «Diagnóstico» y «Trabajo realizado», que a veces son un recado entre mecánicos. Ahora:
--
--   - Un repuesto se nombra como se pide en el taller, con su medida, y su marca aparte
--     (`job_line_paper_name_internal`: «Cámara 29, válvula auto · Maxxis»). Sale de la misma
--     necesidad con que se compra; sin ella, del nombre corto del mensaje.
--   - Ninguna nota escrita a mano sale en un papel, tampoco en los que ya se entregaron: lo
--     que se entrega es la proyección, y ahí se quitan. Los correos y «Mi cuenta», igual.
--   - El presupuesto dice cómo está cada cosa, según el diagnóstico, con lo de seguridad
--     primero, y lo que quedó para más adelante.
--   - El comprobante dice lo que quedó para más adelante: sólo lo que el cliente ya sabía,
--     porque iba en un presupuesto enviado o dijo que no. Lo que nadie le ofreció se le dice
--     en el mesón («Hoy» lo avisa al retirar).
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217230000_papers_say_it_plainly.sql

begin;

set local lock_timeout = '5s';

-- Cómo se llama una línea en un papel del cliente. El repuesto, por lo que es y su medida; la
-- marca, aparte, y sólo si es una marca. Una ficha unida a otra se llama como la que quedó.
-- Una línea sin ficha, o con una que no tiene necesidad (archivada, por ejemplo), se lee por el
-- texto, si los dos parten por la misma palabra: «Adaptador de disco» no es un disco.
create or replace function public.job_line_paper_name_internal(p_tenant_id uuid, p_item_type text, p_product_id uuid, p_product_name text, p_short text)
returns table (name text, brand text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select upper(left(plain.name, 1)) || substr(plain.name, 2),
         case when own.brand is not null and not named.yes then own.brand end
    from (select 1) one
    left join lateral (
      select case when coalesce(brand.name, product.brand) !~* '^\s*(gen[eé]ric[oa]?|taiw[aá]n|china|alternativ[oa]|varios|sin marca)?\s*$'
                  then btrim(coalesce(brand.name, product.brand)) end as brand, need.label
        from public.products line
        join public.products product on product.id = coalesce(line.merged_into_product_id, line.id) and product.tenant_id = line.tenant_id
        left join public.product_brands brand on brand.id = product.brand_id and brand.tenant_id = product.tenant_id
        left join public.stock_need_products mine on mine.tenant_id = product.tenant_id and mine.product_id = product.id
        left join public.stock_needs need on need.tenant_id = mine.tenant_id and need.need_key = mine.need_key
       where line.tenant_id = p_tenant_id and p_item_type = 'product'
         and line.id = p_product_id) own on true
    left join lateral (
      select need.label
        from public.stock_need_internal(public.stock_need_text_family_internal(p_product_name), p_product_name, '{}'::jsonb) need
       where p_item_type = 'product' and own.label is null
         and split_part(public.stock_need_fold_internal(need.label), ' ', 1) = split_part(public.stock_need_fold_internal(p_product_name), ' ', 1)
       limit 1) read on true
   cross join lateral (
      select coalesce(nullif(regexp_replace(regexp_replace(regexp_replace(
               coalesce(own.label, read.label, p_short, ''), '\m1 v\M', '1 velocidad', 'g'), '(\d) v\M', '\1 velocidades', 'g'),
               '[\s\-–,.·]+$', ''), ''), 'Repuesto') as name) said
   cross join lateral (select own.brand is not null and position(lower(own.brand) in lower(said.name)) > 0 as yes) named
   -- La marca dentro del nombre vuelve a escribirse como es: «beto» era «BETO» en la caja.
   cross join lateral (
      select case when named.yes
        then overlay(said.name placing own.brand from position(lower(own.brand) in lower(said.name)) for length(own.brand))
        else said.name end as name) plain
$$;

-- Las líneas de un trabajo como van en un papel: las mismas del mensaje, con el nombre de
-- arriba, la rueda o el lado, y cuánto vale cada una sólo cuando son varias iguales.
create or replace function public.job_paper_lines_internal(p_tenant_id uuid, p_job_id uuid)
returns table (item_id uuid, rank integer, ord bigint, job_bike_id uuid, kind text, name text, detail text, each_one text,
               quantity numeric, unit_price numeric, amount numeric, reason text, safety boolean, catalog_name text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select line.item_id, line.rank, line.ord, item.job_bike_id,
         case item.item_type when 'service' then 'service' when 'product' then 'part' else 'other' end,
         paper.name,
         nullif(upper(left(told.detail, 1)) || substr(told.detail, 2), ''),
         case when several.yes then replace(rtrim(rtrim(to_char(line.quantity, 'FM999990.99'), '0'), '.'), '.', ',') || ' × '
                || public.workshop_notice_money_internal(line.unit_price) end,
         line.quantity, line.unit_price, line.amount, line.reason, line.safety, btrim(item.product_name)
    from public.job_quote_lines_internal(p_tenant_id, p_job_id) line
    join public.mechanic_job_items item on item.id = line.item_id and item.tenant_id = p_tenant_id
   cross join lateral public.job_line_paper_name_internal(p_tenant_id, item.item_type, item.product_id, item.product_name, line.name) paper
   cross join lateral (select line.sides is null and line.part is distinct from 'cleaning' and coalesce(line.quantity, 1) <> 1 as yes) several
   cross join lateral (
     -- `says` trae la cantidad, el nombre y dónde: acá va sólo dónde.
     select concat_ws(' · ', paper.brand, nullif(btrim(replace(replace(ltrim(
              substr(regexp_replace(line.says, '^[\d,]+ × ', ''), length(line.name) + 1), ', '), '(', '· '), ')', ''), ' ·'), '')) as detail) told
$$;

-- Qué se le hace a la bicicleta, en nombres: cada cosa una vez, lo de seguridad primero. Dos
-- ruedas enrayadas son un solo nombre. Para «Mi cuenta» y los correos, que no llevan precios.
create or replace function public.job_paper_names_internal(p_tenant_id uuid, p_job_id uuid)
returns text[]
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select coalesce(array_agg(one.name order by one.rank, one.ord), '{}')
    from (select line.name, min(line.rank) as rank, min(line.ord) as ord
            from public.job_paper_lines_internal(p_tenant_id, p_job_id) line group by line.name) one
$$;

-- Lo que el cliente dejó para más adelante en ese trabajo, y que ya sabía: iba en un
-- presupuesto enviado, lo había aprobado o dijo que no. Dos iguales son una sola fila.
create or replace function public.job_paper_later_internal(p_tenant_id uuid, p_job_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', one.name, 'detail', nullif(one.detail, ''), 'reason', one.reason,
             'safety', nullif(one.safety, false), 'amount', one.amount))
           order by one.safety desc, (one.reason is not null) desc, one.amount desc nulls last, one.name), '[]'::jsonb)
    from (
      select paper.name, told.detail, gone.reason, public.job_reason_is_safety_internal(gone.part, gone.reason) as safety, sum(round(gone.total)) as amount
        from public.mechanic_jobs job
       cross join lateral public.bike_pending_work_internal(p_tenant_id,
         array(select distinct own.bike_id from (
                 select job.bike_id union all
                 select job_bike.bike_id from public.mechanic_job_bikes job_bike
                  where job_bike.tenant_id = p_tenant_id and job_bike.job_id = job.id) own(bike_id) where own.bike_id is not null), job.id) gone
       cross join lateral public.job_line_paper_name_internal(p_tenant_id, gone.item_type, gone.product_id, gone.name, gone.short_name) paper
       cross join lateral (
         select concat_ws(' · ', paper.brand, public.job_side_for_customer_internal(paper.name, gone.part,
                  public.job_line_side_internal(gone.item_type, gone.item->>'location_key', gone.item->'service_configuration_data', true))) as text) whole
       cross join lateral (select upper(left(whole.text, 1)) || substr(whole.text, 2) as detail) told
       where job.id = p_job_id and job.tenant_id = p_tenant_id
         and gone.same_job and gone.basis in ('sent', 'approved', 'declined')
       group by 1, 2, 3, 4) one
$$;

-- Lo hecho y lo instalado, en el orden en que se anotó y sin precio. Dos lados son uno adelante
-- y otro atrás, no «× 2», y una limpieza «× 3» es una más larga.
create or replace function public.job_delivery_lines_internal(p_tenant_id uuid, p_job_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'kind', line.kind, 'name', line.name, 'quantity', case when line.each_one is null then 1 else line.quantity end,
           'job_bike_id', line.job_bike_id, 'catalog_name', line.catalog_name)
           || jsonb_strip_nulls(jsonb_build_object('detail', line.detail)) order by line.ord), '[]'::jsonb)
    from public.job_paper_lines_internal(p_tenant_id, p_job_id) line
$$;

-- Al entregar: el registro guarda también el texto de la ficha (`catalog_name`), que es del
-- taller; lo que sale es la proyección de abajo.
create or replace function public.job_delivery_document_snapshot_internal(p_tenant_id uuid, p_job_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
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
    'lines', public.job_delivery_lines_internal(job.tenant_id, job.id),
    'later', public.job_paper_later_internal(job.tenant_id, job.id)
  )
    from public.mechanic_jobs job
    left join public.customers customer
      on customer.id = job.customer_id
     and customer.tenant_id = job.tenant_id
   where job.tenant_id = p_tenant_id
     and job.id = p_job_id;
$function$;

-- Lo que sale de un comprobante, el de hoy y los ya entregados: nada escrito a mano por el
-- taller, ni el texto de la ficha, y la bicicleta con el nombre de los mensajes.
create or replace function public.job_delivery_document_projection_internal(p_document_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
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

-- El PDF del presupuesto: cada línea con cómo está según el diagnóstico, lo de seguridad
-- primero, y lo que quedó para más adelante. `catalog_name` y `position` no salen al cliente
-- (los quita `workshop_notice_document_v1`): con ellos se compara lo de hoy con lo enviado.
create or replace function public.job_quote_document_projection_internal(p_job_id uuid, p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'job_id', job.id,
    'job_number', job.job_number,
    'valid_until', job.quotation_valid_until,
    'customer', jsonb_build_object('name', nullif(btrim(customer.name), '')),
    'item', public.workshop_notice_item_internal(job),
    'lines', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'kind', line.kind,
          'name', line.name,
          'detail', line.detail,
          'quantity', line.quantity,
          'unit_price', line.unit_price,
          'total', line.amount,
          -- `5 × $500`, sólo cuando son varias iguales.
          'each_one', line.each_one,
          'reason', line.reason,
          'safety', nullif(line.safety, false),
          'catalog_name', line.catalog_name,
          'position', line.ord)) order by line.rank, line.ord)
        from public.job_paper_lines_internal(job.tenant_id, job.id) line
    ), '[]'::jsonb),
    'later', public.job_paper_later_internal(job.tenant_id, job.id),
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

-- Si un presupuesto cambió desde que se envió se sabe por lo mismo de antes: el texto de la
-- ficha y el orden en que se anotó. Sin esto, cambiarle el nombre a una línea en el papel
-- haría ver como cambiados todos los que ya se enviaron. Un documento de antes no trae
-- `catalog_name` ni `position`: vale su `name` y su lugar.
create or replace function public.mechanic_job_quote_content_hash_internal(p_document jsonb)
returns text
language sql
immutable
parallel safe
set search_path to 'pg_catalog'
as $function$
  select case when p_document is null then null else md5(jsonb_build_object(
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
          'name', btrim(coalesce(line ->> 'catalog_name', line ->> 'name', '')),
          'quantity', round(coalesce(nullif(line ->> 'quantity', '')::numeric, 0), 3),
          'unit_price', round(coalesce(nullif(line ->> 'unit_price', '')::numeric, 0)),
          'total', round(coalesce(nullif(line ->> 'total', '')::numeric, 0)))
        order by coalesce((line ->> 'position')::bigint, position), position)
        from jsonb_array_elements(coalesce(p_document -> 'lines', '[]'::jsonb))
          with ordinality as lines(line, position)
    ), '[]'::jsonb),
    'discount', round(coalesce(nullif(p_document ->> 'discount', '')::numeric, 0)),
    'total', round(coalesce(nullif(p_document ->> 'total', '')::numeric, 0))
  )::text) end;
$function$;

-- Qué cambió entre dos versiones: se junta por el texto de la ficha y se dice con el nombre
-- del papel.
create or replace function public.mechanic_job_quote_diff_internal(p_before jsonb, p_after jsonb)
returns jsonb
language sql
immutable
parallel safe
set search_path to 'pg_catalog'
as $function$
  with before_lines as (
    select btrim(coalesce(line ->> 'catalog_name', line ->> 'name', '')) as key,
           max(btrim(coalesce(line ->> 'name', ''))) as name,
           sum(coalesce(nullif(line ->> 'quantity', '')::numeric, 0)) as quantity,
           sum(round(coalesce(nullif(line ->> 'total', '')::numeric, 0))) as total
      from jsonb_array_elements(coalesce(p_before -> 'lines', '[]'::jsonb)) line
     group by 1
  ), after_lines as (
    select btrim(coalesce(line ->> 'catalog_name', line ->> 'name', '')) as key,
           max(btrim(coalesce(line ->> 'name', ''))) as name,
           sum(coalesce(nullif(line ->> 'quantity', '')::numeric, 0)) as quantity,
           sum(round(coalesce(nullif(line ->> 'total', '')::numeric, 0))) as total
      from jsonb_array_elements(coalesce(p_after -> 'lines', '[]'::jsonb)) line
     group by 1
  ), joined as (
    select coalesce(a.name, b.name) as name,
           b.quantity as before_quantity, a.quantity as after_quantity,
           coalesce(b.total, 0) as before_total, coalesce(a.total, 0) as after_total,
           case when b.key is null then 'added'
                when a.key is null then 'removed'
                else 'changed' end as kind
      from after_lines a
      full join before_lines b on b.key = a.key
     where b.key is null or a.key is null
        or b.quantity is distinct from a.quantity
        or b.total is distinct from a.total
  )
  select jsonb_build_object(
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
          'kind', joined.kind,
          'name', joined.name,
          'before_quantity', joined.before_quantity,
          'after_quantity', joined.after_quantity,
          'amount', joined.after_total - joined.before_total)
        order by case joined.kind when 'added' then 0 when 'changed' then 1 else 2 end, joined.name)
        from joined
    ), '[]'::jsonb),
    'discount', round(coalesce(nullif(p_after ->> 'discount', '')::numeric, 0))
      - round(coalesce(nullif(p_before ->> 'discount', '')::numeric, 0)),
    'amount', round(coalesce(nullif(p_after ->> 'total', '')::numeric, 0))
      - round(coalesce(nullif(p_before ->> 'total', '')::numeric, 0))
  );
$function$;

-- El presupuesto de hoy, lo justo para compararlo con el último enviado: sus líneas como se
-- anotaron, el descuento y el total. Da la misma huella que el papel entero y cuesta una
-- lectura, porque la tabla de trabajos lo pregunta por todos a la vez.
create or replace function public.job_quote_compare_internal(p_tenant_id uuid, p_job_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select jsonb_build_object(
           'lines', coalesce((
             select jsonb_agg(jsonb_build_object('name', btrim(item.product_name), 'quantity', item.quantity,
                      'unit_price', item.unit_price, 'total', item.total_price) order by item.created_at, item.id)
               from public.mechanic_job_items item
              where item.job_id = job.id and item.tenant_id = job.tenant_id
                and nullif(btrim(item.product_name), '') is not null), '[]'::jsonb),
           'discount', round(coalesce(job.discount_amount, 0)),
           'total', public.workshop_notice_quote_total_internal(job))
    from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = p_tenant_id and job.deleted_at is null
$$;

create or replace function public.mechanic_job_quote_versions_v1(p_job_ids uuid[])
 RETURNS TABLE(job_id uuid, versions jsonb, pending jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with jobs as (
    select job.*
      from public.mechanic_jobs job
     where job.tenant_id = public.user_tenant_id()
       and job.id = any (coalesce(p_job_ids, '{}'::uuid[]))
       and job.deleted_at is null
  ), versions as (
    select version.*,
           lag(version.document) over (partition by version.job_id order by version.version) as before_document,
           lag(version.total) over (partition by version.job_id order by version.version) as before_total,
           row_number() over (partition by version.job_id order by version.version desc) as from_last
      from public.mechanic_job_quote_versions version
      join jobs job on job.id = version.job_id and job.tenant_id = version.tenant_id
  ), now_is as materialized (
    -- Lo justo para saber si cambió: el papel entero se arma sólo cuando hay algo que contar.
    select sent.job_id, public.job_quote_compare_internal(sent.tenant_id, sent.job_id) as document
      from versions sent
     where sent.from_last = 1
  )
  select job.id,
         coalesce((
           select jsonb_agg(jsonb_build_object(
               'id', version.id,
               'version', version.version,
               'total', version.total,
               'first_sent_at', version.first_sent_at,
               'last_sent_at', version.last_sent_at,
               'sends', version.sends,
               'source', version.source,
               'has_lines', version.document is not null,
               'approved', exists (
                 select 1 from public.mechanic_job_approvals approval
                  where approval.tenant_id = job.tenant_id
                    and approval.job_id = job.id
                    and approval.quote_version_id = version.id
                    and approval.undone_at is null),
               'changes', case
                 when version.version = 1 then null
                 when version.document is not null and version.before_document is not null
                   then public.mechanic_job_quote_diff_internal(version.before_document, version.document)
                 else jsonb_build_object('lines', '[]'::jsonb, 'discount', 0,
                   'amount', version.total - coalesce(version.before_total, 0))
               end)
             order by version.version desc)
             from versions version
            where version.job_id = job.id
         ), '[]'::jsonb),
         (
           select case
             when current_doc.document is null then null
             when last_version.content_hash = public.mechanic_job_quote_content_hash_internal(current_doc.document) then null
             when last_version.document is null
               and round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)) = last_version.total
               then null
             else jsonb_build_object(
               'total', round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)),
               'changes', case
                 when last_version.document is not null
                   then public.mechanic_job_quote_diff_internal(last_version.document,
                          public.job_quote_document_projection_internal(job.id, job.tenant_id))
                 else jsonb_build_object('lines', '[]'::jsonb, 'discount', 0,
                   'amount', round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)) - last_version.total)
               end)
           end
             from versions last_version
             join now_is current_doc on current_doc.job_id = last_version.job_id
            where last_version.job_id = job.id
              and last_version.from_last = 1
         )
    from jobs job;
$function$;

-- Lo que la tienda recibe para dibujar el PDF de un aviso.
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
      end));
end;
$function$;

-- Los correos del taller: el pedido y el trabajo iban como se anotaron; ahora, con los nombres
-- de los papeles.
create or replace function public.workshop_notice_email_payload_internal(p_notice_id uuid)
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
      -- Qué se le hace, con los nombres de los papeles; al recibirla todavía no se sabe.
      'work', case when v_notice.kind in ('quote_ready', 'ready') then
        nullif(array_to_string(public.job_paper_names_internal(v_job.tenant_id, v_job.id), ' · '), '') end,
      'receivedAt', coalesce(v_job.arrival_date, v_job.created_at),
      'total', case
        when v_notice.kind = 'quote_ready' and coalesce(v_job.total_cost, 0) > 0 then v_job.total_cost
      end
    )),
    'delivery', case when v_notice.kind = 'delivered' and v_document.id is not null then
      jsonb_strip_nulls(jsonb_build_object(
        'deliveredAt', v_document.delivered_at,
        'workPerformed', (
          select string_agg(one.name, ' · ' order by one.ord)
            from (select line.value->>'name' as name, min(line.ordinality) as ord
                    from jsonb_array_elements(coalesce(v_document.snapshot->'lines', '[]'::jsonb)) with ordinality line
                   group by 1) one),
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

-- Los comprobantes ya entregados, con los nombres de ahora: sólo si el trabajo sigue teniendo
-- las mismas líneas que se entregaron. `before` es cómo decía, por si hay que volver atrás.
update public.mechanic_job_delivery_documents document
   set snapshot = jsonb_set(document.snapshot, '{lines}', fresh.lines)
  from (
    select old.id, jsonb_agg(now_is.value || jsonb_build_object('before', was.value) order by was.ordinality) as lines
      from public.mechanic_job_delivery_documents old
     cross join lateral jsonb_array_elements(old.snapshot->'lines') with ordinality was
      join lateral jsonb_array_elements(public.job_delivery_lines_internal(old.tenant_id, old.job_id)) with ordinality now_is
        on now_is.ordinality = was.ordinality and now_is.value->>'catalog_name' = was.value->>'name'
       and not was.value ? 'before'
     where jsonb_typeof(old.snapshot->'lines') = 'array'
     group by old.id
    having count(*) = max(jsonb_array_length(old.snapshot->'lines'))) fresh
 where fresh.id = document.id;

-- «Mi cuenta» del cliente: de cada trabajo suyo, sólo lo que se le muestra, con su bicicleta
-- nombrada como en los mensajes. El resto de la fila del trabajo es del taller.
create or replace function public.list_my_workshop_jobs_v1(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', mine.id,
           'job_number', mine.job_number,
           'bike_id', mine.bike_id,
           'bike_model', public.bike_name_for_customer_internal(bike.brand, bike.model),
           'bike_color', nullif(btrim(bike.color), ''),
           'bike_type', bike.bike_type,
           'bike_wheel_size', bike.wheel_size,
           'status', mine.status,
           'approved_by_customer', mine.approved_by_customer,
           'arrival_date', mine.arrival_date,
           'created_at', mine.created_at,
           'deadline', mine.deadline,
           'total_cost', mine.total_cost,
           'final_cost', mine.final_cost,
           'estimated_cost', mine.estimated_cost,
           'image_urls', mine.image_urls,
           'invoice_id', mine.invoice_id,
           -- Qué se le hace, cuando ya se le dijo: antes es alguien armándolo.
           'work', case when mine.told then to_jsonb(public.job_paper_names_internal(mine.tenant_id, mine.id)) end)
           order by mine.created_at desc), '[]'::jsonb)
    from (
      select job.*,
             coalesce(status.stage, public.job_status_default_stage(job.status)) is distinct from 'recepcion'
               and (coalesce(status.stage, public.job_status_default_stage(job.status)) is distinct from 'con_cliente'
                    or exists (select 1 from public.mechanic_job_quote_versions version
                                where version.tenant_id = job.tenant_id and version.job_id = job.id)) as told
        from public.mechanic_jobs job
        join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id
         and auth.uid() is not null
         and customer.auth_user_id = auth.uid()
         and customer.is_active is true
         and public.is_tenant_active(customer.tenant_id)
         and job.deleted_at is null
       order by job.created_at desc
       limit 200) mine
    left join public.bikes bike on bike.id = mine.bike_id and bike.tenant_id = mine.tenant_id
$$;

-- Y de cada bicicleta suya, lo que la describe: ni las notas ni lo que costó.
create or replace function public.list_my_bikes_v1(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', bike.id,
           'model', public.bike_name_for_customer_internal(bike.brand, bike.model),
           'year', bike.year,
           'color', nullif(btrim(bike.color), ''),
           'bike_type', bike.bike_type,
           'wheel_size', bike.wheel_size,
           'frame_size', bike.frame_size,
           'serial_number', bike.serial_number,
           'purchase_date', bike.purchase_date,
           'warranty_until', bike.warranty_until,
           'image_url', bike.image_url,
           'image_urls', bike.image_urls,
           'created_at', bike.created_at) order by bike.created_at desc), '[]'::jsonb)
    from public.bikes bike
    join public.customers customer on customer.id = bike.customer_id and customer.tenant_id = bike.tenant_id
   where bike.tenant_id = p_tenant_id
     and auth.uid() is not null
     and customer.auth_user_id = auth.uid()
     and customer.is_active is true
     and public.is_tenant_active(customer.tenant_id)
     and bike.is_active is true
$$;

revoke all on function public.job_line_paper_name_internal(uuid, text, uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_paper_lines_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_paper_names_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_paper_later_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_compare_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_delivery_lines_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.list_my_workshop_jobs_v1(uuid) from public, anon, authenticated, service_role;
revoke all on function public.list_my_bikes_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.list_my_workshop_jobs_v1(uuid) to authenticated;
grant execute on function public.list_my_bikes_v1(uuid) to authenticated;

notify pgrst, 'reload schema';

commit;
