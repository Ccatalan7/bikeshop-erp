-- «El diagnóstico pide» agrega el repuesto con lo que cuesta puesto (2026-12-22, R-180).
--
-- El formulario ofrecía las pastillas a $8.000 y el Diagnóstico rápido, a $12.000. Quien dice qué falta
-- ya mira las líneas que hay en la pantalla, guardadas o no: ahí se sabe si ese freno además se regula.
-- Una app anterior no lee la columna nueva y sigue como estaba.
begin;
set local lock_timeout = '5s';

drop function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid);
CREATE FUNCTION public.job_diagnosis_gaps_v1(p_sheet jsonb, p_lines jsonb, p_job_id uuid DEFAULT NULL::uuid, p_bike_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text, job_bike_id uuid, install numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
         (select here.id from here),
         -- Lo que se suma por ponerlo, salvo que una línea del trabajo ya regule ese freno.
         case when not found.service and not (found.key = 'pads:brakes' and not exists (
                select from unnest(case when found.side in ('front', 'rear') then array[found.side] else array['front', 'rear'] end) wheel(side)
                 where not exists (
                   select from judged cross join lateral jsonb_to_recordset(judged.list) as line(part text, whole boolean, service boolean, side text, gone boolean)
                    where line.service and not coalesce(line.gone, false)
                      and (line.whole or line.part = 'brakes' and coalesce(line.side, 'none') in ('none', wheel.side)))))
              then public.install_price_internal(tenant.id, found.key) end
    from tenant
    cross join found
   where tenant.id is not null
     and not public.quote_left_for_later_internal(tenant.id, (select here.id from here), found.key, found.side, found.quantity)
     and not exists (
       select 1 from public.mechanic_job_declined_items mark
        where mark.tenant_id = tenant.id
          and mark.operation_key = any (array(select 'gap:' || share.id || ':' || found.key from unnest(found.marks) share(id)))
          and mark.dismissed_at is not null
          and mark.note = found.reason)
   order by found.ord
$function$;

revoke all on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) from public, anon, authenticated, service_role;
-- Las de 20261223160000 quedaron además para el servidor, que no las usa.
revoke all on function public.install_price_internal(uuid, text), public.quote_kind_applied_internal(jsonb, text, text[], jsonb, text[]),
  public.brake_serviced_internal(uuid, uuid, uuid, text, uuid[]), public.install_prices_v1(), public.set_install_price_v1(text, numeric) from service_role;
grant execute on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) to authenticated;

commit;
