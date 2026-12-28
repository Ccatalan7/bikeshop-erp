-- Lo que le falta a un trabajo se lee por sus trabajos y no recorriendo todas
-- las líneas del taller.
--
-- `job_sheet_gaps_saved_internal` y `job_request_gaps_saved_internal` buscaban
-- las líneas de un trabajo con «son de este trabajo, o de uno que vino después»,
-- y ese «o» le quita el índice a la base: recorría `mechanic_job_items` y
-- `mechanic_job_declined_items` enteras por cada bici. Con los 728 trabajos de
-- producción y contando los posteriores (la ficha de la bici, el papel que se
-- entrega y el aviso de mantención) eran 49 segundos y ahora son 4,4; «Hoy» baja
-- un 8 %. Se dice primero de qué trabajos se lee; lo demás queda igual, y las dos
-- versiones respondieron las mismas filas en los 728.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

CREATE OR REPLACE FUNCTION public.job_sheet_gaps_saved_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean DEFAULT false)
 RETURNS TABLE(job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with sheets as materialized (
    select job_bike.id, job_bike.job_id, coalesce(job_bike.bike_id, job.bike_id) as bike_id,
           job_bike.diagnosis_sheet_data as data, job.created_at
      from public.mechanic_job_bikes job_bike
      join public.mechanic_jobs job on job.id = job_bike.job_id and job.tenant_id = job_bike.tenant_id
     where job_bike.tenant_id = p_tenant_id
       and job_bike.job_id = any (p_job_ids)
       and jsonb_typeof(job_bike.diagnosis_sheet_data) = 'object'
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
  ), after as materialized (
    -- Los trabajos que vinieron después, para la misma bici.
    select sheets.id as sheet_id, job.id as job_id, job_bike.id as job_bike_id, job_bike.diagnosis_sheet_data as data
      from sheets
      join public.mechanic_job_bikes job_bike
        on p_later and job_bike.tenant_id = p_tenant_id and job_bike.bike_id = sheets.bike_id and job_bike.job_id <> sheets.job_id
      join public.mechanic_jobs job
        on job.id = job_bike.job_id and job.deleted_at is null and job.created_at > sheets.created_at
  ), lines as materialized (
    select sheets.id as sheet_id, public.job_gap_lines_internal(p_tenant_id, (
             select jsonb_agg(jsonb_build_object('product_id', coalesce(item.service_product_id, item.product_id),
                      'item_type', item.item_type, 'system_key', item.system_key, 'name', item.product_name, 'side', item.location_key))
               from public.mechanic_job_items item
              where item.tenant_id = p_tenant_id
                -- Primero los trabajos, para ir por su índice.
                and item.job_id = any (array(select sheets.job_id union all
                                             select after.job_id from after where after.sheet_id = sheets.id))
                and (item.job_id = sheets.job_id and (item.job_bike_id is null or item.job_bike_id = sheets.id)
                  or exists (select 1 from after where after.sheet_id = sheets.id and after.job_id = item.job_id
                              and (item.job_bike_id is null or item.job_bike_id = after.job_bike_id)))), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = p_tenant_id
                and gone.job_id = any (array(select sheets.job_id union all
                                             select after.job_id from after where after.sheet_id = sheets.id))
                and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_id = sheets.job_id and (gone.job_bike_id is null or gone.job_bike_id = sheets.id)
                  or exists (select 1 from after where after.sheet_id = sheets.id and after.job_id = gone.job_id
                              and (gone.job_bike_id is null or gone.job_bike_id = after.job_bike_id))))) as list
      from sheets
  )
  select sheets.job_id, sheets.id, sheets.bike_id, gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity,
         gap.service, gap.search, gap.part
    from sheets
    join lines on lines.sheet_id = sheets.id
    cross join lateral public.job_sheet_gaps_internal(
      sheets.data, public.job_bike_has_rim_brakes_internal(p_tenant_id, sheets.bike_id, lines.list, sheets.data), lines.list) gap
   where (p_later or not public.quote_left_for_later_internal(p_tenant_id, sheets.id, gap.key, gap.side, gap.quantity))
     and not exists (
           select 1 from public.mechanic_job_declined_items mark
            where mark.tenant_id = p_tenant_id
              and mark.operation_key = 'gap:' || sheets.id || ':' || gap.key
              and mark.dismissed_at is not null
              and mark.note = gap.reason)
     -- La hoja más nueva que dice algo de esa pieza es la que vale.
     and not exists (
           select 1 from after cross join lateral public.job_sheet_asks_internal(after.data, null) newer
            where after.sheet_id = sheets.id and newer.key = gap.key and newer.seen)
$function$;

revoke all on function public.job_sheet_gaps_saved_internal(uuid, uuid[], boolean)
  from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.job_request_gaps_saved_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean DEFAULT false)
 RETURNS TABLE(job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
                -- Primero los trabajos, para ir por su índice.
                and item.job_id = any (array(select asked.job_id union all
                                             select after.job_id from after where after.asked_id = asked.id))
                and (item.job_id = asked.job_id and (item.job_bike_id is null or item.job_bike_id = any (asked.shares))
                  or exists (select 1 from after where after.asked_id = asked.id and after.job_id = item.job_id
                              and (item.job_bike_id is null or item.job_bike_id = after.job_bike_id)))), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = p_tenant_id
                and gone.job_id = any (array(select asked.job_id union all
                                             select after.job_id from after where after.asked_id = asked.id))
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

revoke all on function public.job_request_gaps_saved_internal(uuid, uuid[], boolean)
  from public, anon, authenticated, service_role;

commit;
