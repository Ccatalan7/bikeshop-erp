-- Ajustar un presupuesto cuando el cliente duda (2026-12-17).
--
-- «¿Hay algo que se pueda abaratar o prescindir?» Hasta ahora se contestaba escribiendo el
-- detalle a mano, se borraban las líneas en el formulario y se enviaba otro PDF, o no se
-- enviaba nada. La hoja de ajuste muestra cada línea con el motivo que anotó el
-- diagnóstico; se apaga lo que queda para después y, en un solo paso:
--
--   - `send`: sale por WhatsApp con el detalle escrito y «Sí, apruebo», si el cliente
--     escribió en las últimas 24 horas; si no, el mismo PDF de siempre.
--   - `approve`: ya dijo que sí, en persona o por teléfono, y queda anotado.
--   - `save`: sólo cambia el presupuesto.
--
-- Se baja el alcance, no el precio: una línea sale entera, o de a un lado cuando son dos
-- (los dos frenos, las dos ruedas). Lo que sale queda pendiente en la bicicleta, como todo
-- lo que sale de un trabajo. Si no se puede enviar, el presupuesto no cambia.
--
-- De paso, lo que lee el cliente:
--   - El resumen para aprobar nombraba cada repuesto como viene en la caja; ahora, como se
--     dice: «Piñón», «Cadena».
--   - Una bici sin marca o sin modelo se nombraba «Generica Genérico»; ahora va lo que se
--     sabe, o «bicicleta».
--   - Un servicio de un solo lado dice cuál.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217180000_the_quote_can_be_adjusted.sql

begin;

set local lock_timeout = '5s';

alter table public.mechanic_job_timeline
  drop constraint mechanic_job_timeline_event_type_check,
  add constraint mechanic_job_timeline_event_type_check check (event_type in (
    'created', 'status_changed', 'assigned', 'diagnosis_added', 'parts_added', 'labor_added', 'photo_added',
    'note_added', 'approved', 'invoiced', 'paid', 'completed', 'delivered', 'approval_undone',
    'line_declined', 'line_restored', 'quote_adjusted'));

-- Cómo se le dice la bicicleta a su dueño: la marca y el modelo, sin lo que se anotó para
-- llenar el casillero y sin decir lo mismo dos veces. Nulo si no se sabe nada.
create function public.bike_name_for_customer_internal(p_brand text, p_model text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  with said as (
    select raw.ord, btrim(regexp_replace(raw.name, '\s+', ' ', 'g')) as name
      from (values (1, p_brand), (2, p_model)) raw(ord, name)
     where translate(lower(btrim(raw.name)), 'áéíóúü', 'aeiouu')
             !~ '^([-._/* ]*|x{2,}|generic[oa]|sin (marca|modelo|nombre)|no (tiene|sabe)|desconocid[oa]|n/?a|s/?m)$'
  )
  select case
    when brand.name is null or model.name is null then coalesce(brand.name, model.name)
    when lower(model.name) = lower(brand.name) or starts_with(lower(model.name), lower(brand.name) || ' ') then model.name
    else brand.name || ' ' || model.name end
    from (select 1) one
    left join said brand on brand.ord = 1
    left join said model on model.ord = 2
$$;

CREATE OR REPLACE FUNCTION public.workshop_notice_item_internal(p_job mechanic_jobs)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_item text;
begin
  select public.bike_name_for_customer_internal(bike.brand, bike.model)
    into v_item
    from public.mechanic_job_bikes job_bike
    join public.bikes bike
      on bike.id = job_bike.bike_id
     and bike.tenant_id = job_bike.tenant_id
   where job_bike.tenant_id = p_job.tenant_id
     and job_bike.job_id = p_job.id
   order by job_bike.order_index, job_bike.created_at
   limit 1;
  if v_item is null and p_job.bike_id is not null then
    select public.bike_name_for_customer_internal(bike.brand, bike.model)
      into v_item
      from public.bikes bike
     where bike.id = p_job.bike_id
       and bike.tenant_id = p_job.tenant_id;
  end if;
  if v_item is null and p_job.intake_kind = 'component' and p_job.subject_id is not null then
    select lower(nullif(btrim(subject.name), ''))
      into v_item
      from public.job_subjects subject
     where subject.id = p_job.subject_id
       and subject.tenant_id = p_job.tenant_id;
  end if;
  return coalesce(v_item, case when p_job.intake_kind = 'component' then 'componente' else 'bicicleta' end);
end;
$function$;

-- Los dos lados de una línea que viene de a dos: los frenos, las ruedas, los cambios. Nulo
-- si es una sola cosa, si ya dice de qué lado es o si la cantidad es otra cosa (una
-- limpieza «× 3» es una limpieza más larga).
create function public.job_line_sides_internal(
  p_service boolean, p_path text, p_part text, p_whole boolean, p_quantity numeric, p_side text, p_config jsonb
)
returns text[]
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_quantity is distinct from 2 or coalesce(p_whole, false) or coalesce(p_side, 'none') <> 'none' then null
    -- Con una rueda marcada y dos unidades, la cantidad es el precio; salvo en una maza,
    -- que hay una por rueda.
    when coalesce(p_config->>'which_wheel', 'both') <> 'both' and p_part is distinct from 'hubs' then null
    when not p_service and translate(lower(coalesce(p_path, '')), 'áéíóúüñ', 'aeiouun')
      ~ '(/ cambios / shifters|/ frenos / manillas)' then array['left', 'right']
    when p_part in ('hubs', 'truing', 'brakes', 'tires', 'shifting') then array['front', 'rear'] end
$$;

-- Un servicio de una sola parte que dice su lado («Mantención de freno», atrás). De una
-- mantención completa el lado no significa nada.
create function public.job_line_says_side_internal(
  p_tenant_id uuid, p_product_id uuid, p_item_type text, p_system_key text, p_name text, p_side text, p_config jsonb
)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select case when p_item_type = 'service' and p_side in ('front', 'rear') and p_config->>'which_wheel' is null then (
    select coalesce(kind.part in ('hubs', 'truing', 'brakes', 'tires', 'shifting'), false) and not kind.whole
      from public.job_line_kind_internal(p_tenant_id, p_product_id, p_item_type, p_system_key, p_name) kind
  ) else false end
$$;

-- El lado, como se le dice al cliente. Nulo cuando sobra: un piñón va siempre atrás, y un
-- «Cambio trasero» ya lo dice.
create function public.job_side_for_customer_internal(p_name text, p_part text, p_side text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_name ~* '(delanter|traser|izquierd|derech)' or p_part in ('sprockets', 'chain', 'bottom_bracket', 'headset', 'cleaning') then null
    when p_side in ('both', 'both_wheels') then 'adelante y atrás'
    when p_side in ('front_wheel', 'front') then
      case when p_name !~* 'rueda' and (p_side = 'front_wheel' or p_part in ('hubs', 'truing', 'tires')) then 'rueda delantera' else 'adelante' end
    when p_side in ('rear_wheel', 'rear') then
      case when p_name !~* 'rueda' and (p_side = 'rear_wheel' or p_part in ('hubs', 'truing', 'tires')) then 'rueda trasera' else 'atrás' end
    when p_side = 'left' then 'lado izquierdo'
    when p_side = 'right' then 'lado derecho' end
$$;

-- Si dejarlo para después es andar con algo peligroso: frenos, un neumático dañado, una
-- llanta trizada, una dirección o una horquilla con juego.
create function public.job_reason_is_safety_internal(p_part text, p_reason text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select coalesce(case p_part
    when 'brakes' then p_reason ~ '^(Cambio urgente|Para cambiar|Gastad|Delgado|Frena|Manilla esponjosa)'
    when 'tires' then p_reason ~ '^(Para cambiar|Dañado)'
    when 'truing' then p_reason ~ '^(Llanta trizada|Llanta para cambiar|Rayo cortado)'
    when 'headset' then p_reason ~ '^(Para cambiar|Con juego)'
    when 'suspension' then p_reason ~ '^(Para cambiar|Con juego)' end, false)
$$;

-- Las líneas de un presupuesto, como se conversan: cómo se llama cada una, de qué lado es,
-- por qué la pide el diagnóstico y cómo se le escribe al cliente. Primero lo de seguridad,
-- después lo que tiene un motivo, y al final lo demás.
create function public.job_quote_lines_internal(p_tenant_id uuid, p_job_id uuid)
returns table (item_id uuid, rank integer, ord bigint, name text, part text, quantity numeric, unit_price numeric, amount numeric,
  sides text[], side text, reason text, side_reasons jsonb, safety boolean, says text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with lines as (
    select item.id, item.item_type, item.quantity, item.unit_price, item.total_price, item.location_key, item.job_bike_id,
           coalesce(item.service_configuration_data, '{}'::jsonb) as config, item.product_name,
           row_number() over (order by item.created_at, item.id) as ord,
           -- Otra línea del mismo trabajo se llama igual.
           count(*) over (partition by public.job_line_name_key_internal(item.product_name)) > 1 as repeated,
           kind.is_service, kind.path, kind.part, kind.whole
      from public.mechanic_job_items item
      cross join lateral public.job_line_kind_internal(
        p_tenant_id, coalesce(item.product_id, item.service_product_id), item.item_type, item.system_key, item.product_name) kind
     where item.job_id = p_job_id
       and item.tenant_id = p_tenant_id
       and nullif(btrim(item.product_name), '') is not null
  ), named as (
    select lines.*, public.job_line_short_name_internal(lines.is_service, lines.path, lines.product_name) as short,
           two.sides,
           case when two.sides is null then public.job_line_side_internal(lines.item_type, lines.location_key, lines.config,
             lines.repeated or coalesce(lines.part in ('hubs', 'truing', 'brakes', 'tires', 'shifting'), false) and not lines.whole) end as side,
           nullif(concat_ws(', ',
             case when lines.config->>'wheel_size' ~ '^v_[0-9]+(_[0-9]+)?$' then replace(substr(lines.config->>'wheel_size', 3), '_', ',') || '"'
                  when lower(coalesce(lines.config->>'wheel_size', '')) = 'v_700c' then '700c' end,
             case when lines.config->>'hole_count' ~ '^[0-9]+$' then (lines.config->>'hole_count') || 'H' end), '') as size
      from lines
      cross join lateral (
        select public.job_line_sides_internal(lines.is_service, lines.path, lines.part, lines.whole, lines.quantity,
                                              lines.location_key, lines.config) as sides
      ) two
  ), seen as (
    select named.*, why.reason, why.side_reasons
      from named
      left join lateral (
        select job_bike.diagnosis_sheet_data as data
          from public.mechanic_job_bikes job_bike
         where job_bike.tenant_id = p_tenant_id
           and job_bike.job_id = p_job_id
           and (job_bike.id = named.job_bike_id or named.job_bike_id is null)
         order by job_bike.order_index, job_bike.created_at
         limit 1
      ) sheet on true
      cross join lateral (
        -- Las pastillas se gastan; los patines, también, pero en masculino.
        select case when named.short like 'Patines%' then replace(said.reason, 'adas', 'ados') else said.reason end as reason,
               case when named.short like 'Patines%' then replace(said.side_reasons::text, 'adas', 'ados')::jsonb else said.side_reasons end as side_reasons
          from (select public.job_line_sheet_reason_internal(named.part, named.path, named.is_service,
                         case when named.side in ('front_wheel', 'front') then 'front' when named.side in ('rear_wheel', 'rear') then 'rear' else named.location_key end,
                         sheet.data) as reason,
                       case when named.sides is not null then (
                         select jsonb_object_agg(one.side, public.job_line_sheet_reason_internal(named.part, named.path, named.is_service, one.side, sheet.data))
                           from unnest(named.sides) one(side)) end as side_reasons) said
      ) why
  )
  select seen.id,
         case when public.job_reason_is_safety_internal(seen.part, seen.reason) then 0 when seen.reason is not null then 1 else 2 end,
         seen.ord, seen.called, seen.part, seen.quantity, seen.unit_price, seen.total_price, seen.sides, seen.side, seen.reason, seen.side_reasons,
         public.job_reason_is_safety_internal(seen.part, seen.reason),
         case when seen.sides is not null or seen.part = 'cleaning' or coalesce(seen.quantity, 1) = 1 then ''
              else replace(rtrim(rtrim(to_char(seen.quantity, 'FM999990.99'), '0'), '.'), '.', ',') || ' × ' end
           || seen.called || seen.where_to
    from (
      -- Dos ejes distintos no son dos veces «Eje»: ahí sí va el nombre del repuesto.
      select told.*, case when count(*) over (partition by told.short, told.where_to) > 1
               then public.job_line_short_name_internal(false, null, told.product_name) else told.short end as called
        from (
          select seen.*,
                 case when seen.sides = array['left', 'right'] then ', izquierda y derecha'
                      else coalesce(', ' || public.job_side_for_customer_internal(seen.short, seen.part,
                             case when seen.sides is not null then 'both' else seen.side end), '') end
                   || coalesce(' (' || seen.size || ')', '') as where_to
            from seen
        ) told
    ) seen
$$;

create or replace function public.workshop_quote_review_summary_internal(p_job public.mechanic_jobs, p_first text)
returns text
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_item record;
  v_lines text[] := array[]::text[];
  v_used integer := 0;
  v_more integer := 0;
  v_line text;
  v_discount numeric := round(coalesce(p_job.discount_amount, 0));
  v_ready text;
begin
  for v_item in
    select line.says, line.amount from public.job_quote_lines_internal(p_job.tenant_id, p_job.id) line order by line.ord
  loop
    v_line := '• ' || v_item.says || ': '
      || case when v_item.amount > 0 then public.workshop_notice_money_internal(v_item.amount) else 'sin costo' end;
    if v_used + length(v_line) > 700 then
      v_more := v_more + 1;
    else
      v_lines := v_lines || v_line;
      v_used := v_used + length(v_line) + 1;
    end if;
  end loop;

  if v_more > 0 then
    v_lines := v_lines || ('• ' || v_more || case when v_more = 1 then ' trabajo más' else ' trabajos más' end || ', en el PDF');
  end if;

  if p_job.deadline is not null and p_job.deadline > clock_timestamp() then
    v_ready := case when p_job.intake_kind = 'component' then 'Listo' else 'Lista' end
      || ' aprox. el '
      || (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[
           extract(isodow from (p_job.deadline at time zone 'America/Santiago'))::integer]
      || ' ' || public.workshop_notice_date_internal(p_job.deadline) || '.';
  end if;

  return 'Este es el resumen antes de aprobar, ' || p_first || ':'
    || E'\n\n' || array_to_string(v_lines, E'\n')
    || E'\n\n'
    || case when v_discount > 0 then 'Descuento: -' || public.workshop_notice_money_internal(v_discount) || E'\n' else '' end
    || 'Total: ' || public.workshop_notice_money_internal(public.workshop_notice_quote_total_internal(p_job))
    || coalesce(E'\n' || v_ready, '')
    || E'\n\n' || '¿Confirmas que apruebas el presupuesto?';
end;
$$;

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

-- Por qué un presupuesto ya no se toca: lo mismo para enviarlo y para ajustarlo. Nulo
-- mientras siga por decidir.
create function public.job_quote_state_refusal_internal(p_job public.mechanic_jobs, p_now timestamptz)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_job.workflow_kind is distinct from 'quotation' or p_job.job_type is distinct from 'quotation' then 'not_a_quote'
    when p_job.approved_by_customer is true or p_job.quotation_status = 'approved' then 'quote_approved'
    when p_job.quotation_status = 'rejected' then 'quote_rejected'
    when p_job.quotation_status = 'expired' or p_job.quotation_valid_until <= p_now then 'quote_expired'
    when p_job.quotation_status is distinct from 'pending' then 'quote_not_pending' end
$$;

-- Si el presupuesto se puede enviar, a qué número, por qué chat y si el cliente escribió
-- hace menos de 24 horas: sólo entonces WhatsApp acepta un mensaje escrito. El cuarto de
-- hora de margen cubre lo que tarda en salir.
create function public.job_quote_send_check_internal(p_job public.mechanic_jobs, p_conversation_id uuid, p_now timestamptz)
returns table (reason text, phone text, conversation_id uuid, window_open boolean)
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_customer public.customers%rowtype;
  v_binding public.whatsapp_conversation_bindings%rowtype;
begin
  window_open := false;
  reason := public.job_quote_state_refusal_internal(p_job, p_now);
  if reason is null and not exists (
    select 1 from public.mechanic_job_items item
     where item.job_id = p_job.id and item.tenant_id = p_job.tenant_id) then
    reason := 'no_lines';
  end if;
  if reason is null and public.workshop_notice_quote_total_internal(p_job) <= 0 then
    reason := 'no_total';
  end if;
  if reason is not null then
    return next;
    return;
  end if;

  select * into v_customer
    from public.customers customer
   where customer.id = p_job.customer_id
     and customer.tenant_id = p_job.tenant_id;
  if not found or v_customer.is_active is not true
     or nullif(btrim(coalesce(v_customer.name, '')), '') is null then
    reason := 'no_customer';
    return next;
    return;
  end if;

  if p_conversation_id is not null then
    select * into v_binding
      from public.whatsapp_conversation_bindings binding
     where binding.tenant_id = p_job.tenant_id
       and binding.conversation_id = p_conversation_id
     order by binding.last_inbound_at desc nulls last, binding.created_at
     limit 1;
    if not found or v_binding.customer_id is distinct from v_customer.id then
      reason := 'conversation_mismatch';
      return next;
      return;
    end if;
    phone := public.normalize_whatsapp_phone(v_binding.external_wa_id);
    if phone !~ '^[0-9]{8,15}$' then
      phone := null;
    end if;
  else
    phone := public.normalize_whatsapp_phone(v_customer.phone);
    if phone !~ '^569[0-9]{8}$' then
      phone := null;
    end if;
    select * into v_binding
      from public.whatsapp_conversation_bindings binding
     where binding.tenant_id = p_job.tenant_id
       and binding.customer_id = v_customer.id
       and binding.external_wa_id = phone
     order by binding.last_inbound_at desc nulls last, binding.created_at
     limit 1;
  end if;
  if phone is null then
    reason := 'no_mobile';
  end if;
  conversation_id := v_binding.conversation_id;
  window_open := coalesce(reason is null and v_binding.last_inbound_at > p_now - interval '23 hours 45 minutes', false);
  return next;
end;
$$;

CREATE OR REPLACE FUNCTION public.job_quote_send_refusal_internal(p_reason text, p_detail text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'ok', false,
    'accepted', false,
    'retry_safe', false,
    'reason', p_reason,
    'message', case p_reason
      when 'job_not_found' then 'No encontramos ese trabajo.'
      when 'not_a_quote' then 'Este trabajo ya no tiene un presupuesto por aprobar.'
      when 'quote_approved' then 'El presupuesto ya está aprobado.'
      when 'quote_rejected' then 'El cliente rechazó este presupuesto. Déjalo pendiente de nuevo antes de enviarlo.'
      when 'quote_expired' then 'El presupuesto venció. Extiende su vigencia antes de enviarlo.'
      when 'quote_not_pending' then 'El presupuesto ya no está pendiente.'
      when 'quote_changed' then 'Alguien cambió el presupuesto recién. Se volvió a cargar.'
      when 'nothing_left' then 'Falta dejar algo en el presupuesto.'
      when 'no_lines' then 'El presupuesto todavía no tiene trabajos ni repuestos.'
      when 'no_total' then 'El presupuesto suma $0. Revisa los precios antes de enviarlo.'
      when 'no_customer' then 'El trabajo no tiene un cliente activo con nombre.'
      when 'conversation_mismatch' then 'Este chat no es del cliente del trabajo.'
      when 'no_mobile' then 'El cliente no tiene un celular válido para WhatsApp.'
      when 'sent_just_now' then 'El presupuesto salió hace un momento. Si cambiaste algo, espera un par de minutos y envíalo de nuevo.'
      when 'template_not_approved' then 'Meta todavía no aprueba el mensaje del presupuesto. Saldrá solo apenas lo apruebe.'
      when 'waiting_template' then 'Meta todavía no aprueba el mensaje del presupuesto. Saldrá solo apenas lo apruebe.'
      when 'no_actor' then 'Tu usuario no puede enviar mensajes por WhatsApp.'
      when 'no_channel' then 'El taller no tiene un WhatsApp conectado.'
      when 'send_failed' then 'WhatsApp no aceptó el envío. Inténtalo de nuevo.'
      else 'No se pudo enviar el presupuesto.'
    end)
    || case when p_detail is null then '{}'::jsonb
            else jsonb_build_object('detail', left(p_detail, 280)) end;
$function$;

-- El presupuesto sale al cliente. Con `p_text`, escrito en el chat y con sus botones,
-- si WhatsApp lo acepta; si no, el aviso de siempre, con su PDF.
create function public.job_quote_send_internal(
  p_job_id uuid, p_conversation_id uuid, p_text text default null, p_message_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid := public.user_tenant_id();
  v_now timestamptz := clock_timestamp();
  v_job public.mechanic_jobs%rowtype;
  v_check record;
  v_notice public.workshop_customer_notices%rowtype;
  v_customer_name text;
  v_channel uuid;
  v_conversation uuid;
  v_sent jsonb;
  v_resent boolean := false;
  v_state text;
  v_reason text;
begin
  if v_actor is null or v_tenant is null
     or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'Active messaging staff required' using errcode = '42501';
  end if;

  -- El trabajo queda tomado hasta terminar: dos toques seguidos no mandan
  -- dos presupuestos.
  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = v_tenant
     and job.deleted_at is null
   for update;
  if not found then
    return public.job_quote_send_refusal_internal('job_not_found');
  end if;
  select * into v_check from public.job_quote_send_check_internal(v_job, p_conversation_id, v_now);
  if v_check.reason is not null then
    return public.job_quote_send_refusal_internal(v_check.reason);
  end if;

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.tenant_id = v_tenant
     and notice.job_id = v_job.id
     and notice.kind = 'quote_ready'
     and notice.channel = 'whatsapp'
   for update;
  if found then
    -- El mismo, dos veces seguidas. Uno ajustado es otro, y trae su propia llave.
    if p_message_key is null and v_notice.state = 'sent' and v_notice.sent_at > v_now - interval '2 minutes' then
      return public.job_quote_send_refusal_internal('sent_just_now');
    end if;
    v_resent := v_notice.state = 'sent';
    update public.workshop_customer_notices
       set state = 'pending',
           reason = null,
           sent_at = null,
           message_id = null,
           provider_message_id = null,
           lease_owner = null,
           lease_until = null,
           customer_id = v_job.customer_id,
           recipient = v_check.phone,
           actor_id = v_actor,
           requested_by = v_actor,
           requested_at = v_now,
           source_at = v_now,
           available_at = v_now,
           expires_at = v_now + public.workshop_notice_lifetime_internal('quote_ready'),
           updated_at = v_now
     where id = v_notice.id;
  else
    insert into public.workshop_customer_notices (
      tenant_id, job_id, customer_id, kind, channel, source_id, source_at, actor_id,
      recipient, state, available_at, expires_at, requested_by, requested_at
    ) values (
      v_tenant, v_job.id, v_job.customer_id, 'quote_ready', 'whatsapp', gen_random_uuid(), v_now,
      v_actor, v_check.phone, 'pending', v_now,
      v_now + public.workshop_notice_lifetime_internal('quote_ready'), v_actor, v_now
    )
    returning * into v_notice;
  end if;

  if p_text is not null and v_check.window_open then
    select btrim(customer.name) into v_customer_name
      from public.customers customer where customer.id = v_job.customer_id and customer.tenant_id = v_tenant;
    select channel.id into v_channel
      from public.whatsapp_channels channel
     where channel.tenant_id = v_tenant and channel.is_active
     order by channel.created_at
     limit 1;
    if v_channel is null then
      return public.job_quote_send_refusal_internal('no_channel');
    end if;
    begin
      -- El chat queda atado a este trabajo: sin eso los botones no aprueban.
      v_conversation := (public.ensure_whatsapp_conversation_binding(
        p_tenant_id => v_tenant, p_channel_id => v_channel, p_wa_id => v_check.phone, p_phone_number => v_check.phone,
        p_contact_name => v_customer_name, p_customer_id => v_job.customer_id,
        p_context_type => 'job', p_context_id => v_job.id, p_conversation_id => null)->>'conversation_id')::uuid;
      v_sent := public.enqueue_whatsapp_message_v1(jsonb_build_object(
        'conversationId', v_conversation,
        'phoneNumber', v_check.phone,
        'contactName', v_customer_name,
        'customerId', v_job.customer_id,
        'contextType', 'job',
        'contextId', v_job.id,
        'type', 'interactive',
        'text', p_text,
        'actionType', 'confirm_quote',
        'actionKind', 'job',
        'actionTargetId', v_job.id,
        'amount', public.workshop_notice_quote_total_internal(v_job),
        'metadata', jsonb_build_object(
          'source', 'workshop_quote_adjusted',
          'client_message_id', coalesce(p_message_key, 'quote-text:' || v_notice.id || ':' || v_notice.attempt_count),
          -- La misma tarjeta que el resumen de «Revisar y aprobar».
          'card_kind', 'quote_confirmation',
          'workshop_notice_id', v_notice.id,
          'job_id', v_job.id)));
      update public.workshop_customer_notices
         set state = 'sent', sent_at = clock_timestamp(), template_name = null,
             message_id = (v_sent->>'message_id')::uuid, attempt_count = least(attempt_count + 1, max_attempts),
             updated_at = clock_timestamp()
       where id = v_notice.id;
      v_state := 'sent';
    exception when others then
      return public.job_quote_send_refusal_internal('send_failed', sqlerrm);
    end;
  else
    -- El despacho firma como quien lo pidió y devuelve la sesión como la
    -- encontró.
    v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);
  end if;

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = v_notice.id;

  if v_state = 'sent' and v_notice.message_id is not null then
    -- Lo que salió deja el trabajo esperando la respuesta.
    perform public.mechanic_job_follow_step_internal(
      v_tenant, v_job.id, 'send_quote',
      'paso:send_quote:' || v_notice.id::text || ':'
        || floor(extract(epoch from v_now) * 1000)::bigint::text);
    return jsonb_build_object(
      'ok', true,
      'accepted', true,
      'queued', true,
      'retry_safe', false,
      'external_status', 'queued',
      'message_id', v_notice.message_id,
      'conversation_id', (
        select message.conversation_id
          from public.messages message
         where message.id = v_notice.message_id),
      'template_name', v_notice.template_name,
      'notice_id', v_notice.id,
      'resent', v_resent);
  end if;
  if v_state = 'pending' then
    return public.job_quote_send_refusal_internal('waiting_template');
  end if;
  v_reason := coalesce(v_notice.reason, 'not_sent');
  return public.job_quote_send_refusal_internal(
    case
      when v_reason like 'send_%' then 'send_failed'
      when v_reason = 'job_moved_on' then 'quote_not_pending'
      else v_reason
    end,
    v_reason);
end;
$$;

create or replace function public.send_job_quote_v1(p_job_id uuid, p_conversation_id uuid default null)
returns jsonb
language sql
security definer
set search_path to 'public', 'pg_temp'
as $$
  select public.job_quote_send_internal(p_job_id, p_conversation_id)
$$;

-- Lo que se apagó en la hoja: la línea entera, o uno de sus lados. Los dos lados es entera.
create function public.job_quote_out_internal(p_out jsonb)
returns table (id uuid, side text)
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select one.id, case when bool_or(one.side is null) or count(distinct one.side) > 1 then null else min(one.side) end
    from (
      select (raw.value->>'id')::uuid as id, nullif(btrim(raw.value->>'side'), '') as side
        from jsonb_array_elements(case when jsonb_typeof(p_out) = 'array' then p_out else '[]'::jsonb end) raw
       where raw.value->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    ) one
   group by one.id
$$;

-- La huella de las líneas que se vieron: si otra persona las cambió, no se aplica nada.
create function public.job_quote_seen_internal(p_tenant_id uuid, p_job_id uuid)
returns text
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select md5(coalesce(string_agg(concat_ws(':', item.id, item.quantity::float8, item.unit_price::float8, item.location_key, item.product_name),
                                 '|' order by item.id), '')
             || '#' || (select coalesce(job.discount_amount, 0)::float8 from public.mechanic_jobs job where job.id = p_job_id))
    from public.mechanic_job_items item
   where item.tenant_id = p_tenant_id
     and item.job_id = p_job_id
$$;

-- El presupuesto escrito para WhatsApp sin lo que se apagó, con su total y lo que queda
-- para después. Cabe en un mensaje con botones (1.024 letras).
create function public.job_quote_text_internal(p_job public.mechanic_jobs, p_first text, p_out jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_line record;
  v_says text;
  v_stays text;
  v_why text;
  v_amount numeric;
  v_gone numeric;
  v_lines text[] := array[]::text[];
  v_used integer := 0;
  v_more integer := 0;
  v_more_amount numeric := 0;
  v_later text[] := array[]::text[];
  v_later_used integer := 0;
  v_later_more integer := 0;
  v_later_total numeric := 0;
  v_total numeric := 0;
  v_discount numeric := round(coalesce(p_job.discount_amount, 0));
  v_names text;
begin
  for v_line in
    select line.*, gone.id is not null as touched, gone.side as out_side
      from public.job_quote_lines_internal(p_job.tenant_id, p_job.id) line
      left join public.job_quote_out_internal(p_out) gone on gone.id = line.item_id
     order by line.rank, line.ord
  loop
    v_stays := (select one.side from unnest(v_line.sides) one(side) where one.side <> v_line.out_side limit 1);
    v_gone := case when not v_line.touched then 0 when v_line.out_side is null then v_line.amount else v_line.unit_price end;
    v_amount := v_line.amount - v_gone;

    if not v_line.touched or v_line.out_side is not null then
      v_says := case when v_line.out_side is null then v_line.says
        else v_line.name || coalesce(', ' || public.job_side_for_customer_internal(v_line.name, v_line.part, v_stays), '') end
        || ': ' || case when v_amount > 0 then public.workshop_notice_money_internal(v_amount) else 'sin costo' end;
      v_total := v_total + v_amount;
      if v_used + length(v_says) + 3 > 580 then
        v_more := v_more + 1;
        v_more_amount := v_more_amount + v_amount;
      else
        v_lines := v_lines || ('• ' || v_says);
        v_used := v_used + length(v_says) + 3;
      end if;
    end if;

    if v_line.touched then
      v_why := case when v_line.out_side is null then v_line.reason else v_line.side_reasons->>v_line.out_side end;
      v_why := concat_ws(', ',
        case when v_line.out_side is not null then public.job_side_for_customer_internal(v_line.name, v_line.part, v_line.out_side) end,
        -- Lo que es de seguridad se deja dicho; lo demás ya lo conversaron.
        case when public.job_reason_is_safety_internal(v_line.part, v_why) then lower(replace(v_why, ' · ', ', ')) end);
      v_says := lower(left(v_line.name, 1)) || substr(v_line.name, 2) || coalesce(' (' || nullif(v_why, '') || ')', '');
      v_later_total := v_later_total + v_gone;
      if v_later_used + length(v_says) > 190 then
        v_later_more := v_later_more + 1;
      else
        v_later := v_later || v_says;
        v_later_used := v_later_used + length(v_says) + 2;
      end if;
    end if;
  end loop;

  if v_more > 0 then
    v_lines := v_lines || ('• y ' || v_more || ' más: ' || public.workshop_notice_money_internal(v_more_amount));
  end if;
  if v_later_more > 0 then
    v_later := v_later || (v_later_more || ' más');
  end if;
  v_total := round(greatest(v_total - v_discount, 0));
  v_names := case when cardinality(v_later) > 1
    then array_to_string(v_later[1:cardinality(v_later) - 1], ', ')
      || case when v_later[cardinality(v_later)] ~ '^h?i[^ae]' then ' e ' else ' y ' end || v_later[cardinality(v_later)]
    else v_later[1] end;

  return jsonb_build_object(
    'total', v_total,
    'later_total', round(v_later_total),
    'later_count', cardinality(v_later) - case when v_later_more > 0 then 1 else 0 end + v_later_more,
    'lines_left', cardinality(v_lines),
    'text', p_first || ', el presupuesto '
      || case when p_job.intake_kind is distinct from 'component' and (
                select count(*) from public.mechanic_job_bikes job_bike
                 where job_bike.tenant_id = p_job.tenant_id and job_bike.job_id = p_job.id) < 2
           then 'de la ' || public.workshop_notice_item_internal(p_job) || ' ' else '' end
      || 'queda así:'
      || E'\n\n' || array_to_string(v_lines, E'\n')
      || E'\n\n' || case when v_discount > 0 then 'Descuento: -' || public.workshop_notice_money_internal(v_discount) || E'\n' else '' end
      || 'Total: ' || public.workshop_notice_money_internal(v_total)
      || coalesce(E'\n\n' || 'Para más adelante queda anotado, por ' || public.workshop_notice_money_internal(v_later_total) || ': ' || v_names || '.', '')
      || E'\n\n' || '¿Lo dejamos así?');
end;
$$;

-- La hoja de ajuste: las líneas, lo último que escribió el cliente, el mensaje y por
-- dónde va a salir. Con `p_out`, sólo el mensaje y el total que quedarían.
create function public.job_quote_adjust_v1(p_job_id uuid, p_conversation_id uuid default null, p_out jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_now timestamptz := clock_timestamp();
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_first text;
  v_reason text;
  v_check record;
  v_version public.mechanic_job_quote_versions%rowtype;
  v_conversation uuid;
begin
  if auth.uid() is null or v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  select * into v_job from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = v_tenant and job.deleted_at is null;
  if not found then
    return public.job_quote_send_refusal_internal('job_not_found');
  end if;
  select * into v_check from public.job_quote_send_check_internal(v_job, p_conversation_id, v_now);
  v_reason := public.job_quote_state_refusal_internal(v_job, v_now);
  if v_reason is not null or v_check.reason = 'no_lines' then
    return public.job_quote_send_refusal_internal(coalesce(v_reason, v_check.reason));
  end if;
  select * into v_customer from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_tenant;
  v_first := coalesce(public.customer_greeting_internal(v_customer), 'Hola');

  if p_out is not null then
    return jsonb_build_object('ok', true, 'seen', public.job_quote_seen_internal(v_tenant, v_job.id))
      || public.job_quote_text_internal(v_job, v_first, p_out);
  end if;

  select * into v_version from public.mechanic_job_quote_versions version
   where version.tenant_id = v_tenant and version.job_id = v_job.id
   order by version.version desc limit 1;
  v_conversation := coalesce(v_check.conversation_id,
    (select message.conversation_id from public.messages message where message.id = v_version.last_message_id and message.tenant_id = v_tenant));

  return jsonb_build_object(
    'ok', true,
    'job_id', v_job.id,
    'job_number', v_job.job_number,
    'customer', v_first,
    'item', public.workshop_notice_item_internal(v_job),
    'seen', public.job_quote_seen_internal(v_tenant, v_job.id),
    'discount', round(coalesce(v_job.discount_amount, 0)),
    'version', v_version.version,
    'sent_total', v_version.total,
    'sent_at', v_version.last_sent_at,
    -- Escrito en el chat, el PDF de siempre, o por qué no se puede enviar.
    'via', case when v_check.reason is not null then null when v_check.window_open then 'chat' else 'pdf' end,
    'refusal', case when v_check.reason is not null then public.job_quote_send_refusal_internal(v_check.reason) end,
    'said', coalesce((
      select jsonb_agg(jsonb_build_object('text', said.content, 'at', said.created_at) order by said.created_at)
        from (
          select left(btrim(message.content), 280) as content, message.created_at
            from public.messages message
           where message.tenant_id = v_tenant
             and message.conversation_id = v_conversation
             and message.message_direction = 'inbound'
             and message.created_at > coalesce(v_version.last_sent_at, v_now - interval '2 days')
             and (message.type = 'text' or message.content = 'Audio recibido')
             and nullif(btrim(message.content), '') is not null
           order by message.created_at desc
           limit 3
        ) said), '[]'::jsonb),
    'lines', (
      select jsonb_agg(jsonb_build_object(
          'id', line.item_id,
          'name', line.name,
          'quantity', line.quantity,
          'unit_price', round(line.unit_price),
          'amount', round(line.amount),
          'sides', line.sides,
          'side', public.job_side_for_customer_internal(line.name, line.part, line.side),
          'reason', line.reason,
          'side_reasons', line.side_reasons,
          'safety', line.safety,
          'cleaning', coalesce(line.part = 'cleaning', false))
        order by line.rank, line.ord)
        from public.job_quote_lines_internal(v_tenant, v_job.id) line)
  ) || public.job_quote_text_internal(v_job, v_first, '[]'::jsonb);
end;
$$;

-- Aplica la hoja. `p_then`: 'send', 'approve' (con `p_channel`) o 'save'. `p_seen` es la
-- huella de lo que se vio. Todo o nada: si no sale o no se puede aprobar, el presupuesto
-- queda como estaba.
create function public.adjust_job_quote_v1(
  p_job_id uuid, p_out jsonb, p_seen text, p_then text, p_channel text default null,
  p_conversation_id uuid default null, p_operation_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_key text := nullif(btrim(coalesce(p_operation_key, '')), '');
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_line record;
  v_stays text;
  v_before numeric;
  v_after numeric;
  v_names text;
  v_text jsonb;
  v_result jsonb;
begin
  if v_actor is null or v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  if v_key is null or length(v_key) > 100 or p_then is null or p_then not in ('send', 'approve', 'save') then
    raise exception 'Falta qué hacer con el presupuesto.' using errcode = '22023';
  end if;
  -- Una línea que no se entiende no puede pasar por «nada que sacar»: saldría completo.
  if jsonb_typeof(p_out) is distinct from 'array' or exists (
    select 1 from jsonb_array_elements(p_out) raw
     where coalesce(raw.value->>'id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then
    raise exception 'No se entiende qué queda para después.' using errcode = '22023';
  end if;

  select * into v_job from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = v_tenant and job.deleted_at is null
   for update;
  if not found then
    return public.job_quote_send_refusal_internal('job_not_found');
  end if;

  -- La misma orden otra vez, porque la respuesta no llegó: ya está hecha.
  if exists (select 1 from public.mechanic_job_timeline event
              where event.job_id = v_job.id and event.event_type = 'quote_adjusted' and event.new_value = v_key)
     or exists (select 1 from public.mechanic_job_approvals approval
                 where approval.tenant_id = v_tenant and approval.operation_key = v_key)
     or exists (select 1 from public.whatsapp_outbox sent
                 where sent.tenant_id = v_tenant and sent.actor_id = v_actor and sent.client_message_id = 'quote-adjust:' || v_key) then
    return jsonb_build_object('ok', true, 'duplicate', true, 'then', p_then,
      'total', public.workshop_notice_quote_total_internal(v_job));
  end if;

  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null then
    return public.job_quote_send_refusal_internal(public.job_quote_state_refusal_internal(v_job, clock_timestamp()));
  end if;
  if p_seen is distinct from public.job_quote_seen_internal(v_tenant, v_job.id)
     or exists (
       select 1 from public.job_quote_out_internal(p_out) gone
         left join public.job_quote_lines_internal(v_tenant, v_job.id) line on line.item_id = gone.id
        where line.item_id is null or (gone.side is not null and not coalesce(gone.side = any (line.sides), false))) then
    return public.job_quote_send_refusal_internal('quote_changed');
  end if;

  select * into v_customer from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_tenant;
  v_before := public.workshop_notice_quote_total_internal(v_job);
  v_text := public.job_quote_text_internal(v_job, coalesce(public.customer_greeting_internal(v_customer), 'Hola'), p_out);
  if (v_text->>'lines_left')::integer = 0 or (v_text->>'total')::numeric <= 0 then
    return public.job_quote_send_refusal_internal('nothing_left');
  end if;

  begin
    for v_line in
      select line.item_id, line.name, line.sides, gone.side
        from public.job_quote_out_internal(p_out) gone
        join public.job_quote_lines_internal(v_tenant, v_job.id) line on line.item_id = gone.id
       order by line.rank, line.ord
    loop
      v_names := concat_ws(', ', v_names, v_line.name || coalesce(' ' || case v_line.side when 'front' then 'adelante' when 'rear' then 'atrás'
        when 'left' then 'izquierda' when 'right' then 'derecha' end, ''));
      if v_line.side is null then
        delete from public.mechanic_job_items item where item.id = v_line.item_id and item.tenant_id = v_tenant;
      else
        v_stays := (select one.side from unnest(v_line.sides) one(side) where one.side <> v_line.side limit 1);
        update public.mechanic_job_items item
           set quantity = 1,
               location_key = v_stays,
               service_configuration_data = case when item.service_configuration_data ? 'which_wheel'
                 then item.service_configuration_data || jsonb_build_object('which_wheel', v_stays)
                 else item.service_configuration_data end
         where item.id = v_line.item_id and item.tenant_id = v_tenant;
        -- Lo que salió es el otro lado: así vuelve, y así se sabe si después se hizo.
        update public.mechanic_job_declined_items gone
           set item = gone.item || jsonb_build_object('location_key', v_line.side)
                 || case when gone.item->'service_configuration_data' ? 'which_wheel'
                      then jsonb_build_object('service_configuration_data',
                             (gone.item->'service_configuration_data') || jsonb_build_object('which_wheel', v_line.side))
                      else '{}'::jsonb end
         where gone.id = (select newest.id from public.mechanic_job_declined_items newest
                           where newest.tenant_id = v_tenant and newest.item_id = v_line.item_id
                             and newest.origin = 'left' and newest.restored_at is null
                           order by newest.declined_at desc limit 1);
      end if;
    end loop;

    select * into v_job from public.mechanic_jobs job where job.id = v_job.id;
    v_after := public.workshop_notice_quote_total_internal(v_job);
    if v_after is distinct from (v_text->>'total')::numeric then
      -- El cliente no puede leer un total y aprobar otro.
      raise exception 'El total no calza con el mensaje: % y %', v_after, v_text->>'total' using errcode = 'P0001';
    end if;
    if v_names is not null then
      insert into public.mechanic_job_timeline (job_id, tenant_id, event_type, new_value, description, created_by, created_at)
      values (v_job.id, v_tenant, 'quote_adjusted', v_key,
        left('Presupuesto ajustado · ' || public.workshop_notice_money_internal(v_before) || ' → '
          || public.workshop_notice_money_internal(v_after) || ' · para después: ' || v_names, 500),
        v_actor, clock_timestamp());
    end if;

    v_result := case p_then
      when 'send' then public.job_quote_send_internal(v_job.id, p_conversation_id, v_text->>'text', 'quote-adjust:' || v_key)
      when 'approve' then jsonb_build_object('ok', true, 'approval',
        public.register_mechanic_job_approval_v1(v_job.id, p_channel, null, v_key))
      else jsonb_build_object('ok', true) end;
    if not coalesce((v_result->>'ok')::boolean, false) then
      raise exception 'not_sent' using errcode = 'VB409';
    end if;
  exception when sqlstate 'VB409' then
    return v_result;
  end;

  return v_result || jsonb_build_object('then', p_then, 'before', v_before, 'total', v_after,
    'later_total', (v_text->>'later_total')::numeric, 'later_count', (v_text->>'later_count')::integer);
end;
$$;

revoke all on function public.bike_name_for_customer_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_line_sides_internal(boolean, text, text, boolean, numeric, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_line_says_side_internal(uuid, uuid, text, text, text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_side_for_customer_internal(text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_reason_is_safety_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_lines_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_state_refusal_internal(public.mechanic_jobs, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_send_check_internal(public.mechanic_jobs, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_send_internal(uuid, uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_out_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_seen_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_text_internal(public.mechanic_jobs, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_adjust_v1(uuid, uuid, jsonb) from public, anon, service_role;
revoke all on function public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text) from public, anon, service_role;
grant execute on function public.job_quote_adjust_v1(uuid, uuid, jsonb) to authenticated;
grant execute on function public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text) to authenticated;

notify pgrst, 'reload schema';

commit;
