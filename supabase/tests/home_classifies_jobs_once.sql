-- 20261219068000. Comparar la lectura completa y su clasificación en la misma
-- conexión. Las referencias temporales conservan los SELECT anteriores y se
-- llaman entre ellas. La fecha y todos los identificadores son de prueba.
begin;
select no_plan();
set local client_min_messages = warning;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('ba5e0000-0000-4000-8000-000000000001', 'Taller Inicio', 'inicio@example.invalid', 'America/Santiago', true),
  ('ba5e0000-0000-4000-8000-000000000002', 'Otro Inicio', 'otro-inicio@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('ba5e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-inicio@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('ba5e0000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'otro-inicio@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'ba5e0000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('ba5e0000-0000-4000-8000-000000000091', 'ba5e0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('ba5e0000-0000-4000-8000-000000000093', 'ba5e0000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select t.id, v.name, v.code, v.phase, v.sort_order, false, true
  from (values ('ba5e0000-0000-4000-8000-000000000001'::uuid), ('ba5e0000-0000-4000-8000-000000000002'::uuid)) t(id)
  cross join (values ('Pendiente', 'PENDIENTE', 'todo', 1), ('Esperando Aprobación', 'ESPERANDO_APROBACION', 'in_progress', 4),
                     ('Comenzar', 'COMENZAR', 'in_progress', 5), ('En Curso', 'EN_CURSO', 'in_progress', 6),
                     ('En Pausa', 'EN_PAUSA', 'in_progress', 7), ('Terminado', 'FINALIZADO', 'complete', 10),
                     ('Entregado', 'ENTREGADO', 'complete', 11)) v(name, code, phase, sort_order)
on conflict (tenant_id, code) do nothing;

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', 'ba5e0000-0000-4000-8000-0000000000' || p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce('ba5e0000-0000-4000-8000-0000000000' || p_user, ''), true);
$$;
create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('ba5e0000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.j(n text) returns uuid language sql immutable as $$ select ('ba5e0000-0000-4000-8000-0000000004' || n)::uuid $$;
create function pg_temp.c(n text) returns uuid language sql immutable as $$ select ('ba5e0000-0000-4000-8000-0000000005' || n)::uuid $$;
create function pg_temp.estado(p_tenant uuid, p_code text) returns uuid language sql stable as $$
  select id from public.job_statuses where tenant_id = p_tenant and upper(code) = p_code limit 1 $$;

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.c('01'), pg_temp.t(), 'Muestra A', true),
  (pg_temp.c('02'), pg_temp.t(), ' Test Etiqueta', true),
  (pg_temp.c('03'), pg_temp.t('2'), 'Muestra B', true);
-- R1 y R2 terminados; AP espera el sí; AX tiene el presupuesto vencido; ST está en pausa
-- hace nueve días; FR se movió hace dos; PT espera un repuesto; LQ es una cotización sin
-- bicicleta; TS es de prueba; DL ya se entregó; B1 es del otro taller.
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, quotation_status, quotation_valid_until,
  workflow_kind, intake_kind, status, status_id, priority, total_cost, is_paid, created_at, status_updated_at, completed_at)
select pg_temp.j(v.n), v.tenant, 'PG-I-' || v.n, v.customer, v.kind, v.quote, v.valid,
       v.kind, v.intake, v.code, pg_temp.estado(v.tenant, v.code), 'NORMAL', v.total, v.paid,
       now() - make_interval(days => v.age), now() - make_interval(days => v.moved), v.done
  from (values
    ('01', pg_temp.t(), pg_temp.c('01'), 'service', null::text, null::timestamptz, 'bike', 'FINALIZADO', 50000, false, 6, 3, now() - interval '3 days'),
    ('02', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'FINALIZADO', 20000, true, 4, 1, now() - interval '1 day'),
    ('03', pg_temp.t(), pg_temp.c('01'), 'service', 'pending', now() + interval '10 days', 'bike', 'ESPERANDO_APROBACION', 30000, false, 10, 10, null),
    ('04', pg_temp.t(), pg_temp.c('01'), 'service', 'pending', now() - interval '1 day', 'bike', 'ESPERANDO_APROBACION', 40000, false, 2, 2, null),
    ('05', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'EN_PAUSA', 18000, false, 12, 9, null),
    ('06', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'EN_CURSO', 9000, false, 4, 2, null),
    ('07', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'COMENZAR', 9000, false, 15, 15, null),
    ('08', pg_temp.t(), pg_temp.c('01'), 'quotation', 'pending', null, 'unspecified', 'PENDIENTE', 160000, false, 30, 30, null),
    ('09', pg_temp.t(), pg_temp.c('02'), 'service', null, null, 'bike', 'EN_PAUSA', 9000, false, 20, 20, null),
    ('10', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'ENTREGADO', 9000, true, 40, 30, now() - interval '30 days'),
    ('11', pg_temp.t('2'), pg_temp.c('03'), 'service', null, null, 'bike', 'EN_PAUSA', 9000, false, 20, 20, null)
  ) v(n, tenant, customer, kind, quote, valid, intake, code, total, paid, age, moved, done);
-- PT necesita una pieza que nadie ha pedido, anotada hace cuatro días.
insert into public.supply_needs (id, tenant_id, origin_kind, mechanic_job_id, original_description, quantity, unit,
  identity_state, supply_state, usage_state, created_at)
values ('ba5e0000-0000-4000-8000-000000000601', pg_temp.t(), 'mechanic_job', pg_temp.j('07'), 'Cámara 29', 1, 'unit',
        'unresolved', 'open', 'pending', now() - interval '4 days');

-- Pedidos compartidos. En la lista completa los trabajos de prueba siguen
-- apareciendo como propios, pero nunca cuentan como otro cliente en espera.
create function pg_temp.k(n int) returns uuid language sql immutable as $$
  select ('68a00000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
insert into public.bikes (id,tenant_id,customer_id,brand,model,serial_number) values
  (pg_temp.k(51),pg_temp.t(),pg_temp.c('01'),'  TEST ','Serie','50'),
  (pg_temp.k(52),pg_temp.t(),pg_temp.c('01'),'Normal','Otra','SANDBOX-1'),
  (pg_temp.k(53),pg_temp.t(),pg_temp.c('01'),'Testarossa','Normal','53'),
  (pg_temp.k(54),pg_temp.t('2'),pg_temp.c('03'),'Test','Otra','54');
insert into public.mechanic_jobs (id,tenant_id,job_number,customer_id,bike_id,job_type,workflow_kind,
  intake_kind,status,status_id,priority,client_request,diagnosis,work_performed,notes,created_at,status_updated_at)
select pg_temp.k(n),pg_temp.t(),'S-'||n,case when n=118 then pg_temp.c('02') else pg_temp.c('01') end,
  case when n between 101 and 104 then pg_temp.k(n-50) end,
  'service','service','bike','EN_PAUSA',pg_temp.estado(pg_temp.t(),'EN_PAUSA'),'NORMAL',
  case when n=105 then '[Test]' end,case when n=106 then 'dummy' end,
  case when n=107 then 'Test Perfil' end,case when n=108 then 'test DATA' end,
  now()-interval '15 days',now()-interval '9 days'
from generate_series(101,118) n;
update public.mechanic_jobs set deleted_at=now() where id=pg_temp.k(112);
insert into public.products(id,tenant_id,name,sku,price,cost,product_type,purchase_treatment,is_service,track_stock,is_set,is_active)
values(pg_temp.k(300),pg_temp.t(),'Cadena muestra','CAD-300',10,5,'product','inventory',false,true,false,true);
insert into public.supply_needs(id,tenant_id,origin_kind,mechanic_job_id,product_id,original_description,
  quantity,unit,identity_state,supply_state,usage_state,created_at)
select pg_temp.k(n+100),pg_temp.t(),'mechanic_job',pg_temp.k(n),pg_temp.k(300),'Cadena muestra',
       1,'unit','confirmed','in_purchase','pending',now()-n*interval '1 hour'
from generate_series(115,118) n;
insert into public.suppliers(id,tenant_id,name) values(pg_temp.k(301),pg_temp.t(),'Muestra');
insert into public.supplier_orders(id,tenant_id,supplier_id,origin,order_ref,ordered_at,total_amount,lines_state)
values(pg_temp.k(310),pg_temp.t(),pg_temp.k(301),'mail','OC-310',now()-interval '6 days',20,'ok');
insert into public.supply_need_links(tenant_id,supply_need_id,order_id,product_id,quantity,source,asked_at)
select pg_temp.t(),pg_temp.k(n+100),pg_temp.k(310),pg_temp.k(300),1,'person',now()-interval '6 days'
from generate_series(115,118) n;
-- Otra pieza del mismo pedido para el mismo trabajo.
insert into public.supply_needs(id,tenant_id,origin_kind,mechanic_job_id,product_id,original_description,
  quantity,unit,identity_state,supply_state,usage_state,created_at)
values(pg_temp.k(225),pg_temp.t(),'mechanic_job',pg_temp.k(115),pg_temp.k(300),'Cadena muestra',
       1,'unit','confirmed','in_purchase','pending',now()-interval '7 hours');
insert into public.supply_need_links(tenant_id,supply_need_id,order_id,product_id,quantity,source,asked_at)
values(pg_temp.t(),pg_temp.k(225),pg_temp.k(310),pg_temp.k(300),1,'person',now()-interval '6 days');
set local session_replication_role = origin;

-- Referencias de 20261210004300, 20261218030000 y 20261218073000.
create or replace function pg_temp.was_fixture(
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
language sql
immutable
parallel safe
as $$
  -- mechanicJobMatchesTestFixture (mechanic_job_visibility_policy.dart): el
  -- cliente o la bici se llaman «test», o el texto del trabajo y de la bici
  -- lleva una marca de prueba. Una bici sin marca, modelo ni año se llama
  -- «Bicicleta sin nombre», que no es de prueba. Corre por fila: va sin
  -- `set` para incrustarse en quien la llama, y sólo usa funciones del
  -- sistema.
  select lower(btrim(coalesce(p_customer_name, ''))) = 'test'
      or starts_with(lower(btrim(coalesce(p_customer_name, ''))), 'test ')
      or lower(btrim(concat_ws(' ', nullif(p_bike_brand, ''),
           nullif(p_bike_model, ''), p_bike_year::text))) = 'test'
      or starts_with(lower(btrim(concat_ws(' ', nullif(p_bike_brand, ''),
           nullif(p_bike_model, ''), p_bike_year::text))), 'test ')
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), '[test') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'test perfil') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'test data') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'sandbox') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'dummy') > 0;
$$;

create or replace function pg_temp.was_job(p_job public.mechanic_jobs)
returns boolean
language sql
stable security invoker
set search_path to 'pg_catalog', 'public'
as $function$
  select pg_temp.was_fixture((p_job).job_number, (p_job).client_request, (p_job).diagnosis, (p_job).work_performed,
           (p_job).notes, customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
    from (select 1) one
    left join public.customers customer on customer.id = (p_job).customer_id and customer.tenant_id = (p_job).tenant_id
    left join public.bikes bike on bike.id = (p_job).bike_id and bike.tenant_id = (p_job).tenant_id
$function$;

create or replace function pg_temp.was_parts(p_tenant_id uuid, p_job_ids uuid[] default null, p_now timestamptz default clock_timestamp())
returns jsonb
language sql
stable security invoker
set search_path to 'pg_catalog', 'public'
as $function$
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
           link.quantity as link_units
      from jobs
      join public.supply_needs need on need.tenant_id = p_tenant_id and need.mechanic_job_id = jobs.id
       and need.usage_state = 'pending' and need.supply_state <> 'cancelled'
      left join public.supply_need_links link on link.supply_need_id = need.id and link.undone_at is null
  ), orders as materialized (
    select so.id, so.supplier_id, public.supplier_order_json_internal(so) as o, public.supplier_order_arrival_internal(so, p_now) as arrival
      from public.supplier_orders so
     where so.tenant_id = p_tenant_id and so.id in (select parts.order_id from parts where parts.order_id is not null)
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
          from public.supply_need_links other
          join public.supply_needs need on need.id = other.supply_need_id and need.tenant_id = other.tenant_id and need.usage_state = 'pending'
          join public.mechanic_jobs job on job.id = need.mechanic_job_id and job.tenant_id = need.tenant_id
          left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
         where other.order_id = parts.order_id and other.undone_at is null and need.mechanic_job_id <> parts.job_id
           and not pg_temp.was_job(job)
           and public.job_part_key_internal(p_tenant_id, need.product_id) = public.job_part_key_internal(p_tenant_id, parts.product_id)) others on parts.order_id is not null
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
$function$;

create or replace function pg_temp.was_home(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns jsonb
language sql
stable security invoker
set search_path to 'pg_catalog', 'public'
as $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z, public.tenant_business_date(p_tenant_id, p_now) as today
  ), job as (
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
      left join public.bikes bike on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
     where j.tenant_id = p_tenant_id and j.deleted_at is null and j.workflow_kind <> 'sale'
       and not pg_temp.was_job(j)
  ), dated as (
    select job.*,
           zone.today - (coalesce(job.status_updated_at, job.created_at) at time zone zone.z)::date as stage_days,
           zone.today - (job.created_at at time zone zone.z)::date as age_days,
           zone.today - (coalesce(job.completed_at, job.status_updated_at, job.created_at) at time zone zone.z)::date as done_days
      from job cross join zone
  ), parts_read as (
    select item
      from jsonb_array_elements(pg_temp.was_parts(p_tenant_id, null, p_now)) item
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
        jsonb_build_object('label', '11+ días', 'count', (select count(*) from open_job where age_days >= 11)))));
$function$;

-- Los valores vienen de la copia anterior congelada en esta transacción.
select is(public.mechanic_job_is_test_fixture_internal(n,r,d,w,notes,c,b,m,y,s),
          pg_temp.was_fixture(n,r,d,w,notes,c,b,m,y,s), 'marcas por nombre y por texto '||pos)
from (values
 (1,null::text,null::text,null::text,null::text,null::text,null::text,null::text,null::text,null::integer,null::text),
 (2,null,null,null,null,null,'  Test ',null,null,null,null),
 (3,null,null,null,null,null,'Testarossa',null,null,null,null),
 (4,null,null,null,null,null,null,null,'test',2020,null),
 (5,null,null,null,null,null,null,' Test',null,null,null),
 (6,null,null,null,null,null,null,'Testarossa',null,null,null),
 (7,'A-1','teST','perfil',null,null,null,null,null,null,null),
 (8,'A-2',null,null,'test','data',null,null,null,null,null),
 (9,null,null,null,null,null,'sandbox',null,null,null,null),
 (10,null,null,null,null,null,null,null,null,null,'SANDBOX'),
 (11,'[test]',null,null,null,null,null,null,null,null,null),
 (12,null,null,null,null,'dummy',null,null,null,null,null)
) marks(pos,n,r,d,w,notes,c,b,m,y,s);

select is(count(*) filter(where public.job_is_test_internal(j) is distinct from pg_temp.was_job(j)),0::bigint,
          'misma clasificación, también sin bicicleta o con una referencia ajena')
from public.mechanic_jobs j where j.tenant_id in (pg_temp.t(),pg_temp.t('2'));
select is(public.home_queues_internal(tid,at_time),pg_temp.was_home(tid,at_time),
          'mismo JSON completo por taller y día, incluido el orden')
from (values (pg_temp.t()),(pg_temp.t('2'))) shops(tid)
cross join (values (now()), (now()-interval '3 days'), (now()+interval '15 days')) moments(at_time);
select is(public.job_parts_read_internal(pg_temp.t(),ids,now()),pg_temp.was_parts(pg_temp.t(),ids,now()),
          'mismos repuestos y otras personas en espera para '||label)
from (values (null::uuid[],'todos'), ('{}','ninguno'), (array[pg_temp.k(115)],'uno'),
  (array[pg_temp.k(116),pg_temp.k(117),pg_temp.k(118)],'varios')) q(ids,label);
select is(public.job_parts_read_internal(pg_temp.t(),array[pg_temp.k(115)],now())#>'{0,parts,0,order,for}',
          '["Muestra"]'::jsonb,'un pedido compartido no nombra al cliente de prueba');
select is(public.home_queues_internal(pg_temp.t(),now())#>>'{parts,count}','4',
          'una pieza suelta y tres trabajos reales con el pedido compartido');
select is(public.home_queues_internal(pg_temp.t(),now())#>>'{pickup,count}','2',
          'por retirar conserva a quien pagó y a quien debe');
select ok(not has_function_privilege('authenticated',
  'public.job_parts_display_internal(uuid,uuid[],timestamp with time zone,boolean)','execute')
  and not has_function_privilege('anon',
  'public.job_parts_display_internal(uuid,uuid[],timestamp with time zone,boolean)','execute'),
  'el detalle privado sólo se alcanza por la lectura autorizada');
select pg_temp.entra(null);
select throws_ok('select public.home_queues_v1()', '42501','home_queues_forbidden','sin sesión no hay lectura');
select pg_temp.entra('91');
select is((select array_agg(job_id order by job_id) from public.workshop_test_jobs_v1()),
          (select array_agg(j.id order by j.id) from public.mechanic_jobs j
            where j.tenant_id=pg_temp.t() and pg_temp.was_job(j)),
          'la lista pública reconoce exactamente los mismos trabajos de prueba');
select is(public.home_queues_v1(),pg_temp.was_home(pg_temp.t(),clock_timestamp()),'primera sesión');
select pg_temp.entra('93');
select is(public.home_queues_v1(),pg_temp.was_home(pg_temp.t('2'),clock_timestamp()),'segunda sesión en la misma conexión');
select pg_temp.entra('91');
select is(public.home_queues_v1(),pg_temp.was_home(pg_temp.t(),clock_timestamp()),'al volver sigue el taller correcto');
-- Medir cuántas veces clasifica cada trabajo en una lectura con pedido compartido.
-- Sólo en esta transacción, después de comparar las funciones reales.
create temporary table fixture_calls(number text);
create or replace function public.mechanic_job_is_test_fixture_internal(
  p_job_number text, p_client_request text, p_diagnosis text, p_work_performed text,
  p_notes text, p_customer_name text, p_bike_brand text, p_bike_model text,
  p_bike_year integer, p_bike_serial text
) returns boolean language plpgsql volatile as $$
begin
  insert into pg_temp.fixture_calls values(p_job_number);
  return pg_temp.was_fixture(p_job_number, p_client_request, p_diagnosis, p_work_performed,
    p_notes, p_customer_name, p_bike_brand, p_bike_model, p_bike_year, p_bike_serial);
end
$$;
select is(public.home_queues_internal(pg_temp.t(),now())#>>'{parts,count}', '4',
          'el pedido compartido permanece en la lectura instrumentada');
select is((select count(*) from fixture_calls where number like 'S-11%' and number>='S-115'),
          4::bigint, 'el pedido compartido clasifica sus cuatro trabajos una vez, incluido el de prueba');
select is((select max(n) from (select number,count(*) n from fixture_calls group by number) counted),
          1::bigint, 'ningún trabajo se clasifica dos veces en Inicio');
truncate fixture_calls;
select ok(jsonb_array_length(public.job_parts_read_internal(pg_temp.t(),null,now()))>0,
          'el detalle sigue teniendo trabajos');
select is((select max(n) from (select number,count(*) n from fixture_calls group by number) counted),
          1::bigint, 'el detalle clasifica una sola vez a cada trabajo que comparte el pedido');
select is((select count(*) from fixture_calls where number='S-115'),1::bigint,
          'un trabajo con dos piezas en el mismo pedido sólo se comprueba una vez');
select * from finish();
rollback;
