-- Una bici que sale de un trabajo no se pierde (2026-12-20, R-125).
--
-- El 19 de diciembre, para mandar el presupuesto de una de las dos bicis de un trabajo, el
-- taller sacó la otra. Pasaron cuatro cosas:
--   1. «Hoy» pidió completar el presupuesto con la maza de la que se fue. «Pide» se escribe una
--      vez, en la primera pestaña, y cada bici sin el suyo usa ese texto; pero se comparaba
--      sólo con las líneas de esa bici.
--   2. La bici quedó en el taller sin ningún trabajo: no está en la tabla ni en «Hoy».
--   3. Lo que se le había ofrecido desapareció de su historia.
--   4. Y salió como «para después» en el presupuesto de la otra.
--
-- * `job_request_scope_internal`: de quién es cada pedido de un trabajo. El que llevan dos
--   bicis se revisa una sola vez, contra las líneas y las hojas de todas las que lo llevan y
--   contra lo que se sacó con una que ya no está.
-- * `bike_pending_work_internal`: lo pendiente de una bici se va con ella.
-- * `bikes_without_a_job_internal` y `agent_today_bikes_internal`: «Hoy» muestra la bici que salió de un trabajo con algo
--   pedido y no está en ninguno. Sale sola cuando vuelve a un trabajo, o con «Ya está».
--
-- Nada detiene el guardado ni devuelve la bici: quién la arregla lo decide el taller.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261220081507_a_bike_that_leaves_its_job.sql

begin;

set local lock_timeout = '5s';

-- Dos funciones se reescriben enteras: sólo sobre el cuerpo que se revisó.
do $guard$
declare
  v_known record;
  v_body text;
begin
  for v_known in
    select * from (values
      ('public.job_request_gaps_saved_internal(uuid,uuid[],boolean)', '7706162e45f8d533cbff95570be90c19'),
      ('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'f72113eabad79b7d439652ef7eaf145c')
    ) as known(fn, body)
  loop
    select p.prosrc into strict v_body from pg_proc p where p.oid = v_known.fn::regprocedure;
    if md5(v_body) <> v_known.body and position('job_request_scope_internal' in v_body) = 0 then
      raise exception '% cambió desde que se revisó', v_known.fn;
    end if;
  end loop;
end;
$guard$;

-- 1. De quién es cada pedido.
create or replace function public.job_request_scope_internal(p_tenant_id uuid, p_job_ids uuid[])
returns table (job_id uuid, job_bike_id uuid, request text, first boolean, shares uuid[], with_gone boolean)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  with bikes as (
    select job_bike.id, job_bike.job_id, job_bike.order_index, job_bike.created_at,
           nullif(btrim(job_bike.work_requested), '') as own, nullif(btrim(job.client_request), '') as general
      from public.mechanic_job_bikes job_bike
      join public.mechanic_jobs job on job.id = job_bike.job_id and job.tenant_id = job_bike.tenant_id
     where job_bike.tenant_id = p_tenant_id
       and job_bike.job_id = any (p_job_ids)
  ), told as (
    select bikes.*, coalesce(bikes.own, bikes.general) as request,
           btrim(translate(lower(regexp_replace(coalesce(bikes.own, bikes.general), '\s+', ' ', 'g')), 'áéíóúüñ', 'aeiouun')) as said,
           btrim(translate(lower(regexp_replace(bikes.general, '\s+', ' ', 'g')), 'áéíóúüñ', 'aeiouun')) as whole
      from bikes
  )
  select told.job_id, told.id, told.request,
         -- Se muestra una vez: en la bici que lo tiene escrito, o en la primera.
         row_number() over (partition by told.job_id, told.said
                            order by told.own is null, told.order_index, told.created_at, told.id) = 1,
         -- Las que llevan el mismo texto, y las que no tienen ninguno.
         array(select other.id from told other
                where other.job_id = told.job_id and (other.said = told.said or other.said is null)),
         -- El texto del trabajo también era de la que salió.
         coalesce(told.said = told.whole, false)
    from told
   where told.said is not null
$function$;

-- El mismo pedido en varias bicis lo resuelve la línea o la hoja de cualquiera: se compara con
-- cada hoja y falta lo que falta en todas. Va en la misma consulta y no en una función aparte:
-- dentro de otra, la base planificaba las reglas de nuevo en cada trabajo.
create or replace function public.job_request_gaps_saved_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean default false)
returns table (job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text, side text,
               quantity integer, service boolean, search text, part text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  with asked as materialized (
    select scope.job_bike_id as id, scope.job_id, coalesce(job_bike.bike_id, job.bike_id) as bike_id,
           scope.request, scope.shares, scope.with_gone, job.created_at
      from public.job_request_scope_internal(p_tenant_id, p_job_ids) scope
      join public.mechanic_jobs job on job.id = scope.job_id and job.tenant_id = p_tenant_id
      join public.mechanic_job_bikes job_bike on job_bike.id = scope.job_bike_id and job_bike.tenant_id = p_tenant_id
     where scope.first
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
  ), bikes as materialized (
    -- Las bicis de ese pedido, cada una con su hoja.
    select asked.id as asked_id, job_bike.id, coalesce(job_bike.bike_id, job.bike_id) as bike_id,
           job_bike.diagnosis_sheet_data as data
      from asked
      join public.mechanic_job_bikes job_bike on job_bike.tenant_id = p_tenant_id and job_bike.id = any (asked.shares)
      join public.mechanic_jobs job on job.id = job_bike.job_id and job.tenant_id = p_tenant_id
  ), after as materialized (
    -- Los trabajos que vinieron después, para la misma bici.
    select asked.id as asked_id, job.id as job_id, job_bike.id as job_bike_id
      from asked
      join bikes on bikes.asked_id = asked.id
      join public.mechanic_job_bikes job_bike
        on p_later and job_bike.tenant_id = p_tenant_id and job_bike.bike_id = bikes.bike_id and job_bike.job_id <> asked.job_id
      join public.mechanic_jobs job
        on job.id = job_bike.job_id and job.deleted_at is null and job.created_at > asked.created_at
  ), lines as materialized (
    select asked.id as asked_id, public.job_gap_lines_internal(p_tenant_id, (
             select jsonb_agg(jsonb_build_object('product_id', coalesce(item.service_product_id, item.product_id),
                      'item_type', item.item_type, 'system_key', item.system_key, 'name', item.product_name, 'side', item.location_key))
               from public.mechanic_job_items item
              where item.tenant_id = p_tenant_id
                and (item.job_id = asked.job_id and (item.job_bike_id is null or item.job_bike_id = any (asked.shares))
                  or exists (select 1 from after where after.asked_id = asked.id and after.job_id = item.job_id
                              and (item.job_bike_id is null or item.job_bike_id = after.job_bike_id)))), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = p_tenant_id
                and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_id = asked.job_id and (gone.job_bike_id is null or gone.job_bike_id = any (asked.shares)
                      -- Se fue con su bici.
                      or (asked.with_gone and not exists (
                            select 1 from public.mechanic_job_bikes here
                             where here.id = gone.job_bike_id and here.tenant_id = p_tenant_id)))
                  or exists (select 1 from after where after.asked_id = asked.id and after.job_id = gone.job_id
                              and (gone.job_bike_id is null or gone.job_bike_id = after.job_bike_id))))) as list
      from asked
  ), each as materialized (
    select asked.id as asked_id, gap.*, count(*) over (partition by asked.id, gap.key) as seen,
           row_number() over (partition by asked.id, gap.key order by gap.quantity, bikes.id <> asked.id, bikes.id) as place
      from asked
      join lines on lines.asked_id = asked.id
      join bikes on bikes.asked_id = asked.id
      cross join lateral public.job_request_gaps_internal(asked.request, bikes.data,
        public.job_bike_has_rim_brakes_internal(p_tenant_id, bikes.bike_id, lines.list, bikes.data), lines.list) gap
  )
  select asked.job_id, asked.id, asked.bike_id, gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity,
         gap.service, gap.search, gap.part
    from asked
    join each gap on gap.asked_id = asked.id and gap.place = 1 and gap.seen = cardinality(asked.shares)
   where not exists (
           select 1 from public.mechanic_job_declined_items mark
            where mark.tenant_id = p_tenant_id
              and mark.operation_key = any (array(select 'gap:' || share.id || ':' || gap.key from unnest(asked.shares) share(id)))
              and mark.dismissed_at is not null
              and mark.note = gap.reason)
$function$;

-- El formulario, con las líneas de la pantalla. Un pedido de dos bicis se ve en las dos
-- pestañas y se va de las dos con una línea en cualquiera.
create or replace function public.job_diagnosis_gaps_v1(p_sheet jsonb, p_lines jsonb, p_job_id uuid default null, p_bike_id uuid default null)
returns table (key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text,
               job_bike_id uuid)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  with tenant as (
    select public.user_tenant_id() as id
  ), here as (
    select job_bike.id
      from tenant
      join public.mechanic_job_bikes job_bike
        on job_bike.tenant_id = tenant.id and job_bike.job_id = p_job_id and job_bike.bike_id is not distinct from p_bike_id
     limit 1
  ), lines as materialized (
    select public.job_gap_lines_internal(tenant.id, p_lines, (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = tenant.id and gone.job_id = p_job_id and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_bike_id is null or gone.job_bike_id = (select here.id from here)))) as list
      from tenant
  ), judged as (
    select lines.list, public.job_bike_has_rim_brakes_internal(tenant.id, p_bike_id, lines.list, p_sheet) as rim
      from tenant
      cross join lines
  ), asked as materialized (
    select coalesce(scope.request, job.client_request) as request, coalesce(scope.shares, '{}'::uuid[]) as shares,
           coalesce(scope.with_gone, false) as with_gone
      from tenant
      join public.mechanic_jobs job on job.id = p_job_id and job.tenant_id = tenant.id
      left join lateral (
        select one.* from public.job_request_scope_internal(tenant.id, array[p_job_id]) one
         where one.job_bike_id = (select here.id from here)) scope on true
     where public.job_request_gaps_on_internal(tenant.id)
  ), wide as materialized (
    -- A las líneas de esta pestaña se suman las guardadas de las otras bicis del mismo pedido,
    -- y lo que se sacó con una que ya no está.
    select public.job_gap_lines_internal(tenant.id,
             case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end || coalesce((
               select jsonb_agg(jsonb_build_object('product_id', coalesce(item.service_product_id, item.product_id),
                        'item_type', item.item_type, 'system_key', item.system_key, 'name', item.product_name, 'side', item.location_key))
                 from public.mechanic_job_items item
                where item.tenant_id = tenant.id and item.job_id = p_job_id and item.job_bike_id = any (asked.shares)
                  and item.job_bike_id is distinct from (select here.id from here)), '[]'::jsonb), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = tenant.id and gone.job_id = p_job_id and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_bike_id is null or gone.job_bike_id = any (asked.shares)
                     or (asked.with_gone and not exists (
                           select 1 from public.mechanic_job_bikes still
                            where still.id = gone.job_bike_id and still.tenant_id = tenant.id))))) as list
      from tenant
      cross join asked
  ), sheets as materialized (
    -- La hoja de la pantalla, y las guardadas de las otras bicis del mismo pedido.
    select p_sheet as data, judged.rim, 0 as n from judged
    union all
    select other.diagnosis_sheet_data, public.job_bike_has_rim_brakes_internal(tenant.id, other.bike_id, wide.list, other.diagnosis_sheet_data), 1
      from tenant
      cross join asked
      cross join wide
      join public.mechanic_job_bikes other on other.tenant_id = tenant.id and other.id = any (asked.shares)
                                          and other.id is distinct from (select here.id from here)
  ), each as materialized (
    select gap.*, count(*) over (partition by gap.key) as seen,
           row_number() over (partition by gap.key order by gap.quantity, sheets.n) as place
      from asked
      cross join wide
      cross join sheets
      cross join lateral public.job_request_gaps_internal(asked.request, sheets.data, sheets.rim, wide.list) gap
  ), found as (
    select gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity, gap.service, gap.search, gap.part,
           array[(select here.id from here)] as marks
      from judged
      cross join lateral public.job_sheet_gaps_internal(p_sheet, judged.rim, judged.list) gap
    union all
    select each.ord + 100, each.key, each.name, each.detail, each.reason, each.side, each.quantity, each.service, each.search, each.part,
           asked.shares
      from each
      cross join asked
     where each.place = 1 and each.seen = (select count(*) from sheets)
  )
  select found.key, found.name, found.detail, found.reason, found.side, found.quantity, found.service, found.search, found.part,
         (select here.id from here)
    from tenant
    cross join found
   where tenant.id is not null
     and not exists (
       select 1 from public.mechanic_job_declined_items mark
        where mark.tenant_id = tenant.id
          and mark.operation_key = any (array(select 'gap:' || share.id || ':' || found.key from unnest(found.marks) share(id)))
          and mark.dismissed_at is not null
          and mark.note = found.reason)
   order by found.ord
$function$;

-- 2. La bici que salió de un trabajo y no está en ninguno. Lo dice el recibo de cada guardado:
-- qué bicis quedaron y cuántas salieron.
create index if not exists mechanic_job_line_saves_bikes_left_idx
  on public.mechanic_job_line_saves (tenant_id, completed_at desc)
  where (result_snapshot->>'job_bikes_deleted')::integer > 0;

-- Cuáles son. Casi siempre ninguna, y por eso va aparte del detalle, que es lo caro.
create or replace function public.bikes_without_a_job_internal(p_tenant_id uuid, p_now timestamptz)
returns table (job_id uuid, left_at timestamptz, job_bike_id uuid, bike_id uuid, own text, sheet jsonb, job_number text, customer_id uuid,
               client_request text, brand text, bike text)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with exits as materialized (
    select saved.job_id, saved.completed_at as left_at,
           case when jsonb_typeof(saved.result_snapshot->'job_bikes') = 'array'
             then saved.result_snapshot->'job_bikes' else '[]'::jsonb end as stayed
      from public.mechanic_job_line_saves saved
     where saved.tenant_id = p_tenant_id
       and (saved.result_snapshot->>'job_bikes_deleted')::integer > 0
       -- Una por otra es corregir cuál era.
       and coalesce((saved.result_snapshot->>'job_bikes_inserted')::integer, 0) < (saved.result_snapshot->>'job_bikes_deleted')::integer
       and saved.completed_at > p_now - interval '30 days'
       and saved.completed_at <= p_now
  ), gone as materialized (
    select distinct on (away.bike_id) exits.job_id, exits.left_at, away.job_bike_id, away.bike_id, away.own, away.sheet
      from exits
      cross join lateral (
        -- Como estaba en el recibo anterior; sin uno, por las líneas que se fueron con ella.
        select (old.item->>'id')::uuid as job_bike_id, (old.item->>'bike_id')::uuid as bike_id,
               nullif(btrim(old.item#>>'{row,work_requested}'), '') as own, old.item#>'{row,diagnosis_sheet_data}' as sheet, 1 as place
          from (select earlier.result_snapshot->'job_bikes' as bikes
                  from public.mechanic_job_line_saves earlier
                 where earlier.tenant_id = p_tenant_id and earlier.job_id = exits.job_id and earlier.completed_at < exits.left_at
                   and jsonb_typeof(earlier.result_snapshot->'job_bikes') = 'array'
                 order by earlier.completed_at desc
                 limit 1) before
          cross join lateral jsonb_array_elements(before.bikes) old(item)
        union all
        select line.job_bike_id, line.bike_id, null, null, 2
          from public.mechanic_job_declined_items line
         where line.tenant_id = p_tenant_id and line.job_id = exits.job_id
           and line.declined_at between exits.left_at - interval '1 minute' and exits.left_at + interval '1 minute'
      ) away
     -- Sin otra bici, el trabajo la sigue siguiendo.
     where jsonb_array_length(exits.stayed) > 0
       and away.bike_id is not null and away.job_bike_id is not null
       and not exists (select 1 from jsonb_array_elements(exits.stayed) here
                        where here.value->>'id' = away.job_bike_id::text or here.value->>'bike_id' = away.bike_id::text)
     order by away.bike_id, exits.left_at desc, away.place
  ), loose as materialized (
    select gone.*, job.job_number, job.customer_id, job.client_request, bike.brand,
           nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '') as bike
      from gone
      join public.mechanic_jobs job on job.id = gone.job_id and job.tenant_id = p_tenant_id and job.deleted_at is null
      -- La de otra persona se había elegido por error.
      join public.bikes bike on bike.id = gone.bike_id and bike.tenant_id = p_tenant_id and bike.customer_id = job.customer_id
     where not public.job_is_test_internal(job)
       and not exists (
         select 1
           from public.mechanic_jobs other
           left join public.job_statuses status on status.id = other.status_id and status.tenant_id = other.tenant_id
          where other.tenant_id = p_tenant_id and other.deleted_at is null
            -- Sus bicis son las de sus pestañas; la del encabezado, si no tiene ninguna.
            and (exists (select 1 from public.mechanic_job_bikes here
                          where here.tenant_id = p_tenant_id and here.job_id = other.id and here.bike_id = gone.bike_id)
                 or (other.bike_id = gone.bike_id and not exists (
                       select 1 from public.mechanic_job_bikes here
                        where here.tenant_id = p_tenant_id and here.job_id = other.id)))
            and (other.id = gone.job_id or other.created_at > job.created_at
                 or coalesce(status.stage, public.job_status_default_stage(other.status)) <> 'cerrado'))
  )
  select loose.job_id, loose.left_at, loose.job_bike_id, loose.bike_id, loose.own, loose.sheet, loose.job_number, loose.customer_id,
         loose.client_request, loose.brand, loose.bike
    from loose
$function$;

create or replace function public.agent_today_bikes_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
#variable_conflict use_column
declare
  v_bike record;
  v_names text[];
  v_total numeric;
  v_brand text;
  v_request text;
  v_lines jsonb;
begin
  for v_bike in select * from public.bikes_without_a_job_internal(p_tenant_id, p_now) loop
    -- Lo que se le ofreció; si no se le ofreció nada, lo que se anotó para ella.
    select array_agg(one.name order by one.total desc nulls last, one.name), sum(one.total)
      into v_names, v_total
      from (select pending.short_name as name, sum(pending.total) as total, bool_or(pending.basis <> 'job') as told,
                   bool_or(bool_or(pending.basis <> 'job')) over () as any_told
              from public.bike_pending_work_internal(p_tenant_id, array[v_bike.bike_id], null) pending
             where pending.job_id = v_bike.job_id and pending.basis <> 'sheet'
             group by pending.short_name) one
     where one.told or not one.any_told;

    if v_names is null then
      -- Salió antes de tener líneas. Vale su propio pedido, o los renglones del pedido del
      -- trabajo que nombran su marca.
      v_brand := btrim(regexp_replace(public.mail_fold_internal(coalesce(v_bike.brand, '')), '[^a-z0-9]+', ' ', 'g'));
      v_request := case
        when v_bike.own is not null
             and public.mail_fold_internal(regexp_replace(v_bike.own, '\s+', ' ', 'g'))
                 is distinct from public.mail_fold_internal(regexp_replace(btrim(v_bike.client_request), '\s+', ' ', 'g'))
          then v_bike.own
        when length(v_brand) >= 2 then (
          select string_agg(part.said, E'\n' order by part.n)
            from regexp_split_to_table(v_bike.client_request, '[\n;]+') with ordinality part(said, n)
           where position(' ' || v_brand || ' ' in
                   ' ' || regexp_replace(public.mail_fold_internal(part.said), '[^a-z0-9]+', ' ', 'g') || ' ') > 0) end;
      continue when v_request is null;
      if exists (select 1 from public.job_request_asks_internal(v_request)) then
        -- Lo que el trabajo ya tiene, puesto o sacado, se anotó en la otra.
        select public.job_gap_lines_internal(p_tenant_id, (
                 select jsonb_agg(jsonb_build_object('product_id', coalesce(item.service_product_id, item.product_id),
                          'item_type', item.item_type, 'system_key', item.system_key, 'name', item.product_name, 'side', item.location_key))
                   from public.mechanic_job_items item
                  where item.tenant_id = p_tenant_id and item.job_id = v_bike.job_id), (
                 select jsonb_agg(jsonb_build_object('product_id', away.product_id, 'item_type', away.item_type,
                          'system_key', away.item->>'system_key', 'name', away.product_name, 'side', away.item->>'location_key'))
                   from public.mechanic_job_declined_items away
                  where away.tenant_id = p_tenant_id and away.job_id = v_bike.job_id and away.restored_at is null
                    and public.job_line_left_for_real_internal(away)))
          into v_lines;
        select array_agg(gap.name order by gap.ord) into v_names
          from public.job_request_gaps_internal(v_request, v_bike.sheet, null, v_lines) gap;
      else
        v_names := array[left(v_request, 80)];
      end if;
    end if;
    continue when v_names is null;

    -- Va con el tipo de siempre (`ask`) para las versiones que no conocen `loose`.
    return query
      select 'bike:' || v_bike.job_bike_id || ':loose', 'ask', 'first', 'shop', 22::numeric, v_bike.left_at, null::timestamptz,
             jsonb_strip_nulls(jsonb_build_object(
               'customer', (select jsonb_build_object('id', customer.id, 'name', customer.name) from public.customers customer
                             where customer.id = v_bike.customer_id and customer.tenant_id = p_tenant_id),
               'job', jsonb_build_object('id', v_bike.job_id, 'number', v_bike.job_number),
               'ask', jsonb_build_object('id', v_bike.job_bike_id, 'type', 'otra',
                 'title', coalesce(v_bike.bike, 'Bicicleta') || ' sin trabajo',
                 'detail', concat_ws(' · ', 'Salió de ' || v_bike.job_number || ' el '
                     || to_char(v_bike.left_at at time zone public.workshop_time_zone_internal(p_tenant_id), 'DD-MM'),
                   array_to_string(v_names, ', '), public.agent_money_internal(nullif(v_total, 0)))),
               'loose', jsonb_build_object('bike_id', v_bike.bike_id, 'bike', coalesce(v_bike.bike, 'Bicicleta'), 'left_at', v_bike.left_at,
                 'asks', to_jsonb(v_names), 'total', nullif(v_total, 0),
                 'conversation_id', (select binding.conversation_id from public.whatsapp_conversation_bindings binding
                                      where binding.tenant_id = p_tenant_id and binding.customer_id = v_bike.customer_id
                                      order by binding.last_inbound_at desc nulls last limit 1))));
  end loop;
end;
$function$;

revoke all on function public.job_request_scope_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.bikes_without_a_job_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_bikes_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

-- 3. Lo que cambia dentro de funciones que otros también tocan, sobre su cuerpo de hoy.
do $patch$
declare
  v_change record;
  v_def text;
begin
  for v_change in
    select * from (values
      ('public.bike_pending_work_internal(uuid,uuid[],uuid)',
       $a$                        where job_bike.tenant_id = p_tenant_id and job_bike.bike_id = any (p_bike_ids)))$a$,
       $b$                        where job_bike.tenant_id = p_tenant_id and job_bike.bike_id = any (p_bike_ids))
         -- El trabajo del que salió: lo que se le ofreció ahí es de ella.
         or job.id in (select away.job_id from public.mechanic_job_declined_items away
                        where away.tenant_id = p_tenant_id and away.bike_id = any (p_bike_ids)
                          and not exists (select 1 from public.mechanic_job_bikes still
                                           where still.id = away.job_bike_id and still.tenant_id = p_tenant_id)))$b$),
      ('public.bike_pending_work_internal(uuid,uuid[],uuid)',
       $a$       and (judged.bike_id = any (p_bike_ids) or judged.job_id = p_job_id)$a$,
       $b$       -- Lo de una bici que ya no está en este trabajo se fue con ella.
       and (judged.bike_id = any (p_bike_ids)
            or (judged.job_id = p_job_id and (judged.job_bike_id is null or exists (
                  select 1 from public.mechanic_job_bikes still
                   where still.id = judged.job_bike_id and still.tenant_id = p_tenant_id))))$b$),
      ('public.agent_today_list_internal(uuid,uuid,timestamptz)',
       $a$foreach v_source in array array['work', $a$,
       $b$foreach v_source in array array['work', 'bikes', $b$),
      ('public.agent_today_line_internal(text,jsonb,timestamptz,text)',
       $a$    case when p_kind = 'app_behind' then 'atrasado ' ||$a$,
       $b$    -- La bici que salió de un trabajo y no está en ninguno (20261220081507).
    case when p_data ? 'loose' then concat_ws(' · ', who,
      'salió ' || public.agent_today_ago_internal((p_data#>>'{loose,left_at}')::timestamptz, p_now, p_zone),
      (select string_agg(a.value, ', ') from jsonb_array_elements_text(p_data#>'{loose,asks}') a),
      public.agent_money_internal((p_data#>>'{loose,total}')::numeric)) end,
    case when p_kind = 'app_behind' then 'atrasado ' ||$b$)
    ) as change(fn, was, becomes)
  loop
    v_def := pg_get_functiondef(v_change.fn::regprocedure);
    -- Aplicada de nuevo, no hay nada que cambiar.
    continue when position(v_change.becomes in v_def) > 0;
    if position(v_change.was in v_def) = 0 then
      raise exception '% no tiene el texto esperado', v_change.fn;
    end if;
    execute replace(v_def, v_change.was, v_change.becomes);
  end loop;
end;
$patch$;

commit;
