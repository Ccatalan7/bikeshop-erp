-- 20261219070000. Datos sintéticos en dos talleres. La referencia independiente
-- son los tres SELECT anteriores, sin permisos de definidor y sólo en pg_temp.
begin;
select plan(11);
set local timezone = 'UTC';
select ok((select bool_and(
       not has_function_privilege('anon', p.oid, 'execute')
       and not has_function_privilege('authenticated', p.oid, 'execute')
       and not has_function_privilege('service_role', p.oid, 'execute'))
    from (values
      ('public.workshop_notice_quote_total_internal(public.mechanic_jobs)'),
      ('public.job_quote_document_projection_internal(uuid,uuid)'),
      ('public.job_quote_paper_lines_json_internal(uuid,uuid)')
    ) e(fn)
    join pg_proc p on p.oid = e.fn::regprocedure),
    'todos los auxiliares siguen cerrados al cliente');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local session_replication_role=replica;
create function pg_temp.fixture(n int) returns uuid language sql immutable as $$
  select ('facedead-2026-4900-a500-'||lpad(n::text,12,'0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone)
select pg_temp.fixture(n), 'Taller de ejemplo '||n, 'taller-ficticio-'||n||'@example.invalid', 'America/Santiago'
from generate_series(1,2) n;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
                       raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.fixture(n+10),'authenticated','authenticated','ejemplo-'||n||'@example.invalid',
       '',now(),'{}','{}',now(),now() from generate_series(1,2) n;
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
select pg_temp.fixture(n+10),pg_temp.fixture(n),'admin','{}',true from generate_series(1,2) n;
insert into public.customers(id,tenant_id,name,is_active)
select pg_temp.fixture(n+20),pg_temp.fixture(n),'Contacto sintético '||n,true from generate_series(1,2) n;
insert into public.bikes(id,tenant_id,customer_id,brand,model)
select pg_temp.fixture(n+30),pg_temp.fixture(n),pg_temp.fixture(n+20),'Serie','Modelo '||n
from generate_series(1,2) n;
create function pg_temp.identify(staff int) returns void language plpgsql as $$
declare
  account uuid := pg_temp.fixture(staff+10);
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub',account,'role','authenticated')::text,true);
  perform set_config('request.jwt.claim.sub',coalesce(account::text,''),true);
end $$;
insert into public.mechanic_jobs (id,tenant_id,job_number,customer_id,bike_id,job_type,quotation_status,
    quotation_valid_until,status,priority,client_request,created_by,discount_amount,deleted_at)
select pg_temp.fixture(1000+n),pg_temp.fixture(shop),'LAB-'||n,pg_temp.fixture(20+shop),pg_temp.fixture(30+shop),
       'quotation','pending',now()+interval '7 days','DIAGNOSTICO','NORMAL','Ajustar',pg_temp.fixture(10+shop),
       case when n%3=0 then 7 else 0 end,case when n=2 then now() end
  from generate_series(1,7) n cross join lateral (select case when n=1 then 2 else 1 end shop) s;
insert into public.mechanic_job_items(id,tenant_id,job_id,product_name,item_type,quantity,
       unit_price,total_price,location_key,created_at)
select pg_temp.fixture(2000+n*10+line),pg_temp.fixture(case when n=1 then 2 else 1 end),
       pg_temp.fixture(1000+n),case line when 1 then 'Ajuste de rueda' when 2 then 'Funda' else 'Limpieza' end,
       case line when 2 then 'product' else 'service' end, line, 10, 10*line,'none',
       now()-make_interval(mins=>5-line)
  from generate_series(1,7) n cross join generate_series(1,3) line;
-- El trabajo modificado incluye dos bicis, un texto vacío y una pieza postergada.
insert into public.bikes(id, tenant_id, customer_id, brand, model)
values (pg_temp.fixture(33), pg_temp.fixture(1), pg_temp.fixture(21), 'Otra', 'Serie');
insert into public.mechanic_job_bikes(id, tenant_id, job_id, bike_id, order_index)
values
  (pg_temp.fixture(701), pg_temp.fixture(1), pg_temp.fixture(1004), pg_temp.fixture(33), 0),
  (pg_temp.fixture(702), pg_temp.fixture(1), pg_temp.fixture(1004), pg_temp.fixture(31), 1);
update public.mechanic_job_items
   set job_bike_id = pg_temp.fixture(case when quantity = 1 then 701 else 702 end),
       product_name = case when quantity = 3 then '   ' else product_name end
 where job_id = pg_temp.fixture(1004);
insert into public.mechanic_job_declined_items(tenant_id, job_id, item_id, job_bike_id, bike_id,
    product_name, item_type, quantity, unit_price, total_price, item, note, operation_key, origin)
values (pg_temp.fixture(1), pg_temp.fixture(1004), pg_temp.fixture(703), pg_temp.fixture(701), pg_temp.fixture(33),
    'Eje trasero', 'product', 1, 15, 15, '{"location_key":"rear"}', 'Para después', 'ejemplo-703', 'declined');
-- Casos con historia sin líneas, dos versiones enviadas y cambios pendientes.
insert into public.mechanic_job_quote_versions (id, tenant_id, job_id, version, total, document,
    content_hash, first_sent_at, last_sent_at, sends, source)
select pg_temp.fixture(4000+n*2+v),pg_temp.fixture(shop),pg_temp.fixture(1000+n),v,
       coalesce((doc->>'total')::numeric, 30),doc,public.mechanic_job_quote_content_hash_internal(doc),
       timestamptz '2031-10-01 10:00Z'-make_interval(hours=>5-v),timestamptz '2031-10-01 10:00Z'-make_interval(hours=>4-v),v,
       case when doc is null then 'historia' else 'envio' end
from generate_series(1,6) n
cross join lateral (select case when n=1 then 2 else 1 end shop) s
cross join lateral generate_series(1, case when n%10=3 then 1 else 2 end) v
cross join lateral (select case
  when v=1 and n%2=1 then null::jsonb
  when v=1 then '{"lines":[{"name":"Otros","quantity":1,"unit_price":12,"total":12}],"total":12}'::jsonb
  when n=4 then '{"lines":[{"name":"Ajuste de rueda","quantity":1,"unit_price":14,"total":14}],"total":14}'::jsonb
  else public.job_quote_compare_internal(pg_temp.fixture(shop),pg_temp.fixture(1000+n))
end as doc) val;
set local session_replication_role=origin;

create function pg_temp.total_before(p_job public.mechanic_jobs)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select round(greatest(coalesce(sum(item.total_price), 0) - coalesce(p_job.discount_amount, 0), 0))
    from public.mechanic_job_items item
   where item.job_id = p_job.id
     and item.tenant_id = p_job.tenant_id;
$function$;

create function pg_temp.paper_before(p_job_id uuid, p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'job_id', job.id,
    'job_number', job.job_number,
    'valid_until', job.quotation_valid_until,
    'customer', jsonb_build_object('name', nullif(btrim(customer.name), '')),
    'item', public.workshop_notice_item_internal(job),
    -- La foto de la bici y la ciudad del taller (20261224010000).
    'bike_image_url', public.job_bike_image_internal(job),
    'city', public.shop_city_internal(job.tenant_id),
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
    'total', pg_temp.total_before(job),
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

create function pg_temp.versions_before(p_job_ids uuid[])
 RETURNS TABLE(job_id uuid, versions jsonb, pending jsonb)
 LANGUAGE sql
 STABLE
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
                          pg_temp.paper_before(job.id, job.tenant_id))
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


create function pg_temp.job_ids() returns uuid[] language sql as $$
  select array(select pg_temp.fixture(1000+n) from generate_series(1,7) n)
    || array[pg_temp.fixture(1006)]
$$;
create function pg_temp.versions() returns jsonb language sql as $$
  select coalesce(jsonb_agg(to_jsonb(v) order by v.job_id),'[]'::jsonb)
    from public.mechanic_job_quote_versions_v1(pg_temp.job_ids()) v
$$;

-- Comparar el papel entero, incluido el campo que dejó de calcularse en la tabla.
select is((select count(*) from public.mechanic_jobs j
            where j.id = any(pg_temp.job_ids())
              and public.workshop_notice_quote_total_internal(j) = pg_temp.total_before(j)),
          7::bigint, 'el total por trabajo conserva el descuento y el redondeo');
select is((select count(*) from public.mechanic_jobs j
            where j.id = any(pg_temp.job_ids())
              and public.job_quote_document_projection_internal(j.id, j.tenant_id)
                  is not distinct from pg_temp.paper_before(j.id, j.tenant_id)),
          7::bigint, 'el documento completo es el mismo, incluidas las líneas, su orden y lo postergado');
select ok((select jsonb_array_length(paper->'later') = 1 and jsonb_array_length(paper->'lines') > 0
             from (select pg_temp.paper_before(pg_temp.fixture(1004), pg_temp.fixture(1)) as paper) prior),
          'el ejemplo de dos bicicletas incluye un repuesto para después y líneas vigentes');
select is(public.job_quote_document_projection_internal(pg_temp.fixture(1003), pg_temp.fixture(2)),
          null::jsonb, 'el documento no se muestra a otro taller');

-- La comparación anterior se calcula con las mismas identidades de sesión.
create temp table expected(staff int, answer jsonb) on commit drop;
grant select on expected to authenticated;
select pg_temp.identify(1);
insert into expected select 1, jsonb_agg(to_jsonb(v) order by v.job_id)
  from pg_temp.versions_before(pg_temp.job_ids()) v;
select pg_temp.identify(2);
insert into expected select 2, jsonb_agg(to_jsonb(v) order by v.job_id)
  from pg_temp.versions_before(pg_temp.job_ids()) v;

set local role authenticated;
select pg_temp.identify(1);
select is(pg_temp.versions(), (select answer from expected where staff=1),
          'mismas versiones, orden y cambios con historia incompleta, modificaciones y trabajos sin envío');
select is((select count(*) from public.mechanic_job_quote_versions_v1(pg_temp.job_ids())),
          5::bigint, 'sin duplicados, trabajos borrados ni otro taller');
select ok((select jsonb_array_length(pending->'changes'->'lines') > 0
             from public.mechanic_job_quote_versions_v1(pg_temp.job_ids())
            where job_id = pg_temp.fixture(1004)), 'el caso pendiente sí exige las líneas impresas');
select pg_temp.identify(2);
select is(pg_temp.versions(), (select answer from expected where staff=2),
          'la segunda persona en la misma conexión sólo ve su taller');
select pg_temp.identify(null);
select is(pg_temp.versions(), '[]'::jsonb, 'sin identidad no se reutiliza el taller anterior');
select pg_temp.identify(1);
select is((select count(*) from public.mechanic_job_quote_versions_v1(null)), 0::bigint,
          'sin identificadores no hay filas');
reset role;
select * from finish();
rollback;
