-- Inicio clasifica cada trabajo una sola vez. Repuestos utiliza los trabajos
-- ya seleccionados y sólo calcula los demás clientes cuando se pide el detalle.
-- Prueba: supabase/tests/home_classifies_jobs_once.sql
-- Recuperación: rollback_20261219068000_home_classifies_jobs_once.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Una versión distinta merece una nueva comparación, no una sobrescritura.
do $guard$
declare
  changed text;
begin
  select string_agg(expected.signature, ', ') into changed
    from (values
      ('public.mechanic_job_is_test_fixture_internal(text,text,text,text,text,text,text,text,integer,text)', '1e3ed26885ed5e6afb6cde2764bb9dc1', '5376d68c6ec8f2f50436b190245c7771'),
      ('public.job_parts_read_internal(uuid,uuid[],timestamptz)', 'a9d9672c576fb69c4c6b4958ebd44228', 'c17f471b7a9b53fb5fe200e65d20d89d'),
      ('public.home_queues_internal(uuid,timestamptz)', 'a0f4357fc3761f62d365e4093f76f6db', 'fc67df8c7099b0c96b9d5813cd79f610')
    ) expected(signature, before_hash, after_hash)
    left join pg_proc p on p.oid=to_regprocedure(expected.signature)
   where p.oid is null or md5(p.prosrc) not in (expected.before_hash, expected.after_hash)
      or p.prosecdef is distinct from (p.proname <> 'mechanic_job_is_test_fixture_internal')
      or (p.prosecdef and p.proconfig is distinct from array['search_path=pg_catalog, public'])
      or has_function_privilege('authenticated', p.oid, 'execute')
      or has_function_privilege('anon', p.oid, 'execute');
  if changed is not null then
    raise exception 'Revisar las funciones de Inicio que cambiaron: %', changed;
  end if;
  if exists (select 1 from pg_proc where oid=to_regprocedure('public.job_parts_display_internal(uuid,uuid[],timestamptz,boolean)')
             and md5(prosrc)<>'7212fb00c1bc8ff7a1e960f17d9d3d4e') then
    raise exception 'Cambió el detalle de pedidos compartidos';
  end if;
end;
$guard$;

-- La única regla de prueba sigue en R-47. Normalizar cada texto una vez.
create or replace function public.mechanic_job_is_test_fixture_internal(
  p_job_number text,
  p_client_request text,
  p_diagnosis text,
  p_work_performed text,
  p_notes text,
  p_customer_name text,
  p_bike_brand text,
  p_bike_model text,
  p_bike_year integer,
  p_bike_serial text
)
returns boolean
language plpgsql
immutable
parallel safe
as $$
declare
  customer_label text := lower(btrim(coalesce(p_customer_name, '')));
  bike_label text := lower(btrim(concat_ws(' ', nullif(p_bike_brand, ''),
                       nullif(p_bike_model, ''), p_bike_year::text)));
  description text;
begin
  if customer_label = 'test' or starts_with(customer_label, 'test ')
     or bike_label = 'test' or starts_with(bike_label, 'test ') then
    return true;
  end if;

  description := lower(concat_ws(' ', p_job_number, p_client_request,
    p_diagnosis, p_work_performed, p_notes, p_bike_brand, p_bike_model, p_bike_serial));
  return strpos(description, '[test') > 0
      or strpos(description, 'test perfil') > 0
      or strpos(description, 'test data') > 0
      or strpos(description, 'sandbox') > 0
      or strpos(description, 'dummy') > 0;
end;
$$;

-- El pedido puede servir a varios trabajos. Mantener una sola definición
-- del repuesto y omitir la búsqueda de otros clientes cuando no se muestran.
create or replace function public.job_parts_display_internal(
  p_tenant_id uuid, p_job_ids uuid[], p_now timestamptz, p_include_waiters boolean)
returns jsonb
language plpgsql
stable security invoker
set search_path to 'pg_catalog', 'public'
as $function$
begin
  return (
    with zone as (
      select public.workshop_time_zone_internal(p_tenant_id) as z, public.tenant_business_date(p_tenant_id, p_now) as today
    ), jobs as (
      select job.id, job.job_number, job.status_updated_at, upper(btrim(coalesce(status.code, job.status, ''))) as code,
             nullif(split_part(btrim(customer.name), ' ', 1), '') as who,
             -- Sólo a un celular chileno se le escribe.
             case when right(regexp_replace(coalesce(customer.phone, ''), '\D', '', 'g'), 9) ~ '^9\d{8}$' then customer.id end as reach,
             nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '') as bike
        from public.mechanic_jobs job
        left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind <> 'sale'
         and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
         and (p_job_ids is null or job.id = any (p_job_ids))
    ), parts as (
      select need.id, need.mechanic_job_id as job_id, need.product_id, need.quantity, need.supply_state, need.created_at, need.updated_at,
             need.version, need.created_by, need.original_description, need.job_bike_id,
             link.id as link_id, link.order_id, link.ask_id, link.supplier_id, link.source, link.asked_at, link.expected_on, link.product_id as brings_id,
             case when p_include_waiters and link.order_id is not null
               then public.job_part_key_internal(p_tenant_id, need.product_id) end as part_key
        from jobs
        join public.supply_needs need on need.tenant_id = p_tenant_id and need.mechanic_job_id = jobs.id
         and need.usage_state = 'pending' and need.supply_state <> 'cancelled'
        left join public.supply_need_links link on link.supply_need_id = need.id and link.undone_at is null
    ), orders as materialized (
      select so.id, so.supplier_id, public.supplier_order_json_internal(so) as o, public.supplier_order_arrival_internal(so, p_now) as arrival
        from public.supplier_orders so
       where so.tenant_id = p_tenant_id and so.id in (select parts.order_id from parts where parts.order_id is not null)
    ), waiting_links as materialized (
      -- Los demás trabajos de un pedido compartido sólo aparecen en el detalle.
      select other.order_id, need.mechanic_job_id, need.tenant_id,
             public.job_part_key_internal(p_tenant_id, need.product_id) as part_key
        from public.supply_need_links other
        join public.supply_needs need on need.id = other.supply_need_id
         and need.tenant_id = other.tenant_id and need.usage_state = 'pending'
       where p_include_waiters and other.tenant_id = p_tenant_id and other.undone_at is null
         and other.order_id in (select order_id from parts where order_id is not null)
    ), waiters as materialized (
      -- Comprobar cada trabajo a lo sumo una vez aunque espere varias piezas.
      select job.id, customer.name
        from (select distinct tenant_id, mechanic_job_id from waiting_links) waiting
        join public.mechanic_jobs job on job.id = waiting.mechanic_job_id and job.tenant_id = waiting.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
       where not public.mechanic_job_is_test_fixture_internal(job.job_number, job.client_request, job.diagnosis,
         job.work_performed, job.notes, customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
    ), shown as (
      select parts.job_id, parts.created_at, parts.id,
             case when parts.supply_state = 'covered' then 'here'
                  when parts.supply_state = 'received' then 'here'
                  when parts.link_id is null then 'missing'
                  when orders.o ? 'delivered_at' then 'arrived'
                  when orders.o ? 'shipped_at' then 'coming'
                  else 'ordered' end as step,
             jsonb_strip_nulls(jsonb_build_object(
               'id', parts.id, 'version', parts.version, 'quantity', parts.quantity, 'since', parts.created_at, 'bike_id', parts.job_bike_id,
               'name', coalesce(nullif(btrim(product.website_name), ''), product.name, parts.original_description),
               'short', called.short, 'spoken', public.job_part_spoken_internal(called.short),
               'by_hand', nullif(parts.created_by is not null, false),
               'here_at', case when parts.supply_state in ('received', 'covered') then parts.updated_at end,
               'said', nullif(parts.supply_state = 'covered', false),
               'product', case when product.id is not null then jsonb_strip_nulls(jsonb_build_object('id', product.id, 'sku', product.sku,
                 'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')))) end,
               -- Viene otra marca que sirve para lo mismo.
               'instead', case when brings.id is not null and brings.id <> parts.product_id
                 then coalesce(nullif(btrim(brings.website_name), ''), brings.name) end,
               'order', case when parts.link_id is not null then jsonb_strip_nulls(jsonb_build_object(
                 'id', parts.order_id, 'ref', orders.o->>'ref', 'supplier_id', parts.supplier_id, 'supplier', supplier.name,
                 'asked_at', coalesce((orders.o->>'ordered_at')::timestamptz, parts.asked_at), 'ready_at', orders.o->>'ready_at',
                 'shipped_at', orders.o->>'shipped_at', 'carrier', orders.o#>>'{freight,carrier}', 'freight', orders.o#>>'{freight,freight_order}',
                 'arrived_at', orders.o->>'delivered_at', 'entered_at', orders.o->>'received_at', 'purchase_id', orders.o#>>'{purchases,0,id}',
                 'by_person', nullif(parts.source = 'person', false), 'seen', nullif(parts.order_id is not null, false),
                 'on', coalesce(parts.expected_on::text, orders.arrival->>'on',
                                case when parts.order_id is null and days.typical is not null
                                  then public.workshop_next_open_day_internal(p_tenant_id, (parts.asked_at at time zone zone.z)::date + days.typical)::text end),
                 'latest', coalesce(parts.expected_on::text, orders.arrival->>'latest'),
                 'late_days', coalesce((orders.arrival->>'late_days')::integer, nullif(greatest(zone.today - parts.expected_on, 0), 0)),
                 'units', units.units, 'for', others.who)) end,
               'buy', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then bought.item end)) as item
        from parts
        cross join zone
        left join public.products product on product.id = parts.product_id and product.tenant_id = p_tenant_id
        left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
        cross join lateral (
          select public.job_part_short_internal(category.full_path, coalesce(product.name, parts.original_description)) as short) called
        left join public.products brings on brings.id = parts.brings_id and brings.tenant_id = p_tenant_id
        left join public.suppliers supplier on supplier.id = parts.supplier_id and supplier.tenant_id = p_tenant_id
        left join orders on orders.id = parts.order_id
        left join lateral public.supplier_days_internal(p_tenant_id, parts.supplier_id) days on parts.supplier_id is not null
        left join lateral (
          -- Cuántas vienen de eso, y quién más espera una.
          select sum(brought.units) as units
            from public.supplier_orders so
            cross join lateral public.supplier_order_units_internal(so) brought
           where so.id = parts.order_id and brought.product_id = parts.brings_id) units on parts.order_id is not null
        left join lateral (
          select jsonb_agg(distinct nullif(split_part(btrim(customer.name), ' ', 1), '')) filter (where customer.name is not null) as who
            from waiting_links need
            join waiters customer on customer.id = need.mechanic_job_id
           where need.order_id = parts.order_id and need.mechanic_job_id <> parts.job_id
             and need.part_key = parts.part_key) others on parts.order_id is not null
        left join lateral (
          -- La última vez que se compró: a quién, a cuánto y cuánto demora.
          select jsonb_strip_nulls(jsonb_build_object('supplier_id', last.supplier_id, 'supplier', seller.name, 'cost', last.cost, 'on', last.bought_on,
                   'fastest', waited.fastest, 'slowest', waited.slowest)) as item
            from (
              select invoice.supplier_id, line.unit_cost as cost, invoice.date::date as bought_on
                from public.purchase_invoice_lines line
                join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
               where line.tenant_id = p_tenant_id and line.product_id = parts.product_id and invoice.supplier_id is not null
                 and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
               order by invoice.date desc, invoice.created_at desc
               limit 1) last
            left join public.suppliers seller on seller.id = last.supplier_id and seller.tenant_id = p_tenant_id
            left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought on parts.product_id is not null and parts.link_id is null
    )
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'job_id', jobs.id, 'number', jobs.job_number, 'who', jobs.who, 'reach', jobs.reach, 'bike', jobs.bike,
             'told', public.job_part_told_internal(p_tenant_id, jobs.id, mine.waiting_since),
             -- En REPUESTOS sin decir cuál.
             'unknown', nullif(jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null, false),
             'lines', case when jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', coalesce(nullif(btrim(product.website_name), ''), product.name),
                        'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')),
                        'quantity', item.quantity, 'stock', product.stock_quantity)) order by item.created_at, item.id)
                 from public.mechanic_job_items item
                 join public.products product on product.id = item.product_id and product.tenant_id = item.tenant_id
                where item.tenant_id = p_tenant_id and item.job_id = jobs.id and item.quantity > 0
                  and public.product_counts_job_stock(product.track_stock, product.is_service, product.is_set, product.product_type)) end,
             'paused', nullif(jobs.code = 'ESPERANDO_REPUESTOS', false),
             'since', case when jobs.code = 'ESPERANDO_REPUESTOS' then jobs.status_updated_at end,
             'parts', coalesce(mine.parts, '[]'::jsonb))) order by mine.first_at nulls last, jobs.job_number), '[]'::jsonb)
      from jobs
      left join lateral (
        select jsonb_agg(shown.item || jsonb_build_object('step', shown.step)
                         order by array_position(array['missing', 'ordered', 'coming', 'arrived', 'here'], shown.step), shown.created_at, shown.id) as parts,
               min(shown.created_at) as first_at, min(shown.created_at) filter (where shown.step <> 'here') as waiting_since
          from shown where shown.job_id = jobs.id) mine on true
     where mine.parts is not null or jobs.code = 'ESPERANDO_REPUESTOS'
  );
end;
$function$;
revoke all on function public.job_parts_display_internal(uuid,uuid[],timestamptz,boolean)
  from public, anon, authenticated, service_role;

create or replace function public.job_parts_read_internal(p_tenant_id uuid, p_job_ids uuid[] default null, p_now timestamptz default clock_timestamp())
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  return public.job_parts_display_internal(p_tenant_id, p_job_ids, p_now, true);
end;
$function$;

create or replace function public.home_queues_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  return (
    with zone as (
      select public.workshop_time_zone_internal(p_tenant_id) as z, public.tenant_business_date(p_tenant_id, p_now) as today
    ), job as materialized (
      select j.id, j.job_number as number, j.created_at, j.status_updated_at, j.completed_at,
             upper(btrim(coalesce(status.code, j.status, ''))) as code,
             coalesce(nullif(btrim(status.name), ''), initcap(lower(replace(coalesce(j.status, ''), '_', ' ')))) as stage_name,
             -- Un estado sin etapa cuenta como taller: no se esconde.
             coalesce(status.stage, public.job_status_default_stage(coalesce(status.code, j.status)), 'taller') as stage,
             (j.workflow_kind = 'quotation' and coalesce(j.intake_kind, '') <> 'bike') as loose_quote,
             case when j.quotation_status in ('approved', 'rejected', 'expired') then j.quotation_status
                  when j.quotation_valid_until is not null and j.quotation_valid_until <= p_now then 'expired'
                  when j.quotation_status is not null then 'pending' end as quote_state,
             j.quotation_valid_until,
             coalesce(j.total_cost, 0) as total,
             case when invoice.id is not null then greatest(coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0), 0)
                  when coalesce(j.is_paid, false) then 0
                  else coalesce(j.total_cost, 0) end as to_collect,
             nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '') as bike
        from public.mechanic_jobs j
        left join public.job_statuses status on status.id = j.status_id and status.tenant_id = j.tenant_id
        left join public.sales_invoices invoice on invoice.id = j.invoice_id and invoice.tenant_id = j.tenant_id
        left join public.customers customer on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
        left join public.bikes bike on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
       where j.tenant_id = p_tenant_id and j.deleted_at is null and j.workflow_kind <> 'sale'
         -- Los cerrados con etapa explícita no figuran en ninguna cola.
         -- Una etapa nula conserva el tratamiento original por código.
         and status.stage is distinct from 'cerrado'
         and not public.mechanic_job_is_test_fixture_internal(j.job_number, j.client_request,
           j.diagnosis, j.work_performed, j.notes, customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
    ), dated as (
      select job.*,
             zone.today - (coalesce(job.status_updated_at, job.created_at) at time zone zone.z)::date as stage_days,
             zone.today - (job.created_at at time zone zone.z)::date as age_days,
             zone.today - (coalesce(job.completed_at, job.status_updated_at, job.created_at) at time zone zone.z)::date as done_days
        from job cross join zone
    ), parts_read as (
      select item
        -- Sólo los trabajos ya clasificados, sin volver a preguntar por quienes
        -- comparten el pedido. Inicio muestra el repuesto y la fecha.
        from jsonb_array_elements(public.job_parts_display_internal(
          p_tenant_id, array(select id from job), p_now, false)) item
    ), parts as (
      select (pr.item->>'job_id')::uuid as job_id, pr.item, dated.number, dated.bike, dated.created_at,
             -- Desde cuándo lo espera: lo más temprano entre anotarlo y pedirlo, nunca antes del trabajo.
             greatest(dated.created_at, coalesce(least(waiting.noted, waiting.asked), waiting.noted, waiting.asked,
                      (pr.item->>'since')::timestamptz, dated.created_at)) as waiting_since,
             waiting.missing
        from parts_read pr
        join dated on dated.id = (pr.item->>'job_id')::uuid
        cross join lateral (
          select min((part->>'since')::timestamptz) as noted,
                 min((part#>>'{order,asked_at}')::timestamptz) as asked,
                 jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                   'name', part->>'name', 'short', part->>'short', 'step', part->>'step',
                   'supplier', part#>>'{order,supplier}', 'asked_at', part#>>'{order,asked_at}',
                   'on', part#>>'{order,on}', 'latest', part#>>'{order,latest}',
                   'late_days', (part#>>'{order,late_days}')::integer))
                   order by array_position(array['missing', 'ordered', 'coming', 'arrived'], part->>'step')) as missing
            from jsonb_array_elements(pr.item->'parts') part
           where part->>'step' <> 'here') waiting
       where waiting.missing is not null or (pr.item->>'paused')::boolean is true
    ), open_job as (
      select * from dated where stage in ('recepcion', 'con_cliente', 'taller') and not loose_quote
    ), approval as (
      select * from dated
       where stage = 'con_cliente' and code = 'ESPERANDO_APROBACION' and coalesce(quote_state, 'pending') not in ('rejected', 'expired')
    ), pickup as (
      select * from dated where stage = 'para_retirar'
    ), stalled as (
      select * from open_job
       where stage_days > 7
         and id not in (select id from approval)
         and id not in (select job_id from parts)
    )
    select jsonb_build_object(
      'today', (select today from zone),
      'pickup', jsonb_build_object(
        'count', (select count(*) from pickup),
        'to_collect', (select coalesce(sum(to_collect), 0) from pickup),
        'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                   'job_id', id, 'number', number, 'bike', bike,
                   'since', (coalesce(completed_at, status_updated_at, created_at) at time zone (select z from zone))::date,
                   'days', done_days, 'to_collect', to_collect)) order by done_days desc, number) from pickup), '[]'::jsonb)),
      'stalled', jsonb_build_object(
        'count', (select count(*) from stalled),
        'after_days', 7,
        'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                   'job_id', id, 'number', number, 'bike', bike, 'stage', stage_name,
                   'since', (coalesce(status_updated_at, created_at) at time zone (select z from zone))::date,
                   'days', stage_days)) order by stage_days desc, number) from stalled), '[]'::jsonb)),
      'approval', jsonb_build_object(
        'count', (select count(*) from approval),
        'amount', (select coalesce(sum(total), 0) from approval),
        'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                   'job_id', id, 'number', number, 'bike', bike, 'amount', total,
                   'since', (coalesce(status_updated_at, created_at) at time zone (select z from zone))::date,
                   'days', stage_days, 'valid_until', (quotation_valid_until at time zone (select z from zone))::date))
                   order by stage_days desc, number) from approval), '[]'::jsonb)),
      'parts', jsonb_build_object(
        'count', (select count(*) from parts),
        'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                   'job_id', job_id, 'number', number, 'bike', bike,
                   'since', (waiting_since at time zone (select z from zone))::date,
                   'days', (select today from zone) - (waiting_since at time zone (select z from zone))::date,
                   'parts', missing)) order by waiting_since, number) from parts), '[]'::jsonb)),
      'in_shop', jsonb_build_object(
        'count', (select count(*) from open_job),
        'ages', jsonb_build_array(
          jsonb_build_object('label', '0–2 días', 'count', (select count(*) from open_job where age_days < 3)),
          jsonb_build_object('label', '3–5 días', 'count', (select count(*) from open_job where age_days between 3 and 5)),
          jsonb_build_object('label', '6–10 días', 'count', (select count(*) from open_job where age_days between 6 and 10)),
          jsonb_build_object('label', '11+ días', 'count', (select count(*) from open_job where age_days >= 11)))))
  );
end;
$function$;

commit;
