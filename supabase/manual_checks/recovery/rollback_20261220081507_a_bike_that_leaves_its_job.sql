-- Vuelta atrás de 20261220081507: cada bici vuelve a comparar el pedido sólo con sus líneas, lo
-- pendiente de la que salió vuelve al trabajo que dejó, y «Hoy» ya no la muestra.
begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_change record;
  v_def text;
begin
  for v_change in
    select * from (values
      ('public.agent_today_line_internal(text,jsonb,timestamptz,text)',
       $b$    -- La bici que salió de un trabajo y no está en ninguno (20261220081507).
    case when p_data ? 'loose' then concat_ws(' · ', who,
      'salió ' || public.agent_today_ago_internal((p_data#>>'{loose,left_at}')::timestamptz, p_now, p_zone),
      (select string_agg(a.value, ', ') from jsonb_array_elements_text(p_data#>'{loose,asks}') a),
      public.agent_money_internal((p_data#>>'{loose,total}')::numeric)) end,
    case when p_kind = 'app_behind' then 'atrasado ' ||$b$,
       $a$    case when p_kind = 'app_behind' then 'atrasado ' ||$a$),
      ('public.agent_today_list_internal(uuid,uuid,timestamptz)',
       $b$foreach v_source in array array['work', 'bikes', $b$,
       $a$foreach v_source in array array['work', $a$),
      ('public.bike_pending_work_internal(uuid,uuid[],uuid)',
       $b$       -- Lo de una bici que ya no está en este trabajo se fue con ella.
       and (judged.bike_id = any (p_bike_ids)
            or (judged.job_id = p_job_id and (judged.job_bike_id is null or exists (
                  select 1 from public.mechanic_job_bikes still
                   where still.id = judged.job_bike_id and still.tenant_id = p_tenant_id))))$b$,
       $a$       and (judged.bike_id = any (p_bike_ids) or judged.job_id = p_job_id)$a$),
      ('public.bike_pending_work_internal(uuid,uuid[],uuid)',
       $b$                        where job_bike.tenant_id = p_tenant_id and job_bike.bike_id = any (p_bike_ids))
         -- El trabajo del que salió: lo que se le ofreció ahí es de ella.
         or job.id in (select away.job_id from public.mechanic_job_declined_items away
                        where away.tenant_id = p_tenant_id and away.bike_id = any (p_bike_ids)
                          and not exists (select 1 from public.mechanic_job_bikes still
                                           where still.id = away.job_bike_id and still.tenant_id = p_tenant_id)))$b$,
       $a$                        where job_bike.tenant_id = p_tenant_id and job_bike.bike_id = any (p_bike_ids)))$a$)
    ) as change(fn, was, becomes)
  loop
    v_def := pg_get_functiondef(v_change.fn::regprocedure);
    if position(v_change.was in v_def) = 0 then
      raise exception '% no tiene el texto esperado', v_change.fn;
    end if;
    execute replace(v_def, v_change.was, v_change.becomes);
  end loop;
end;
$patch$;

CREATE OR REPLACE FUNCTION public.job_request_gaps_saved_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean DEFAULT false)
 RETURNS TABLE(job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with asked as materialized (
    select job_bike.id, job_bike.job_id, coalesce(job_bike.bike_id, job.bike_id) as bike_id,
           coalesce(nullif(btrim(job_bike.work_requested), ''), job.client_request) as request,
           job_bike.diagnosis_sheet_data as data, job.created_at
      from public.mechanic_job_bikes job_bike
      join public.mechanic_jobs job on job.id = job_bike.job_id and job.tenant_id = job_bike.tenant_id
     where job_bike.tenant_id = p_tenant_id
       and job_bike.job_id = any (p_job_ids)
       and nullif(btrim(coalesce(nullif(btrim(job_bike.work_requested), ''), job.client_request)), '') is not null
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
  ), after as materialized (
    -- Los trabajos que vinieron después, para la misma bici.
    select asked.id as asked_id, job.id as job_id, job_bike.id as job_bike_id
      from asked
      join public.mechanic_job_bikes job_bike
        on p_later and job_bike.tenant_id = p_tenant_id and job_bike.bike_id = asked.bike_id and job_bike.job_id <> asked.job_id
      join public.mechanic_jobs job
        on job.id = job_bike.job_id and job.deleted_at is null and job.created_at > asked.created_at
  ), lines as materialized (
    select asked.id as asked_id, public.job_gap_lines_internal(p_tenant_id, (
             select jsonb_agg(jsonb_build_object('product_id', coalesce(item.service_product_id, item.product_id),
                      'item_type', item.item_type, 'system_key', item.system_key, 'name', item.product_name, 'side', item.location_key))
               from public.mechanic_job_items item
              where item.tenant_id = p_tenant_id
                and (item.job_id = asked.job_id and (item.job_bike_id is null or item.job_bike_id = asked.id)
                  or exists (select 1 from after where after.asked_id = asked.id and after.job_id = item.job_id
                              and (item.job_bike_id is null or item.job_bike_id = after.job_bike_id)))), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = p_tenant_id
                and gone.restored_at is null
                and public.job_line_left_for_real_internal(gone)
                and (gone.job_id = asked.job_id and (gone.job_bike_id is null or gone.job_bike_id = asked.id)
                  or exists (select 1 from after where after.asked_id = asked.id and after.job_id = gone.job_id
                              and (gone.job_bike_id is null or gone.job_bike_id = after.job_bike_id))))) as list
      from asked
  )
  select asked.job_id, asked.id, asked.bike_id, gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity,
         gap.service, gap.search, gap.part
    from asked
    join lines on lines.asked_id = asked.id
    cross join lateral public.job_request_gaps_internal(
      asked.request, asked.data, public.job_bike_has_rim_brakes_internal(p_tenant_id, asked.bike_id, lines.list, asked.data),
      lines.list) gap
   where not exists (
           select 1 from public.mechanic_job_declined_items mark
            where mark.tenant_id = p_tenant_id
              and mark.operation_key = 'gap:' || asked.id || ':' || gap.key
              and mark.dismissed_at is not null
              and mark.note = gap.reason)
$function$;

CREATE OR REPLACE FUNCTION public.job_diagnosis_gaps_v1(p_sheet jsonb, p_lines jsonb, p_job_id uuid DEFAULT NULL::uuid, p_bike_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text, job_bike_id uuid)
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
  ), asked as (
    select coalesce(nullif(btrim(job_bike.work_requested), ''), job.client_request) as request
      from tenant
      join public.mechanic_jobs job on job.id = p_job_id and job.tenant_id = tenant.id
      left join public.mechanic_job_bikes job_bike on job_bike.id = (select here.id from here) and job_bike.tenant_id = tenant.id
     where public.job_request_gaps_on_internal(tenant.id)
  ), found as (
    select gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity, gap.service, gap.search, gap.part
      from judged
      cross join lateral public.job_sheet_gaps_internal(p_sheet, judged.rim, judged.list) gap
    union all
    select gap.ord + 100, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity, gap.service, gap.search, gap.part
      from judged
      cross join asked
      cross join lateral public.job_request_gaps_internal(asked.request, p_sheet, judged.rim, judged.list) gap
  )
  select found.key, found.name, found.detail, found.reason, found.side, found.quantity, found.service, found.search, found.part,
         (select here.id from here)
    from tenant
    cross join found
   where tenant.id is not null
     and not exists (
       select 1 from public.mechanic_job_declined_items mark
        where mark.tenant_id = tenant.id
          and mark.operation_key = 'gap:' || (select here.id from here) || ':' || found.key
          and mark.dismissed_at is not null
          and mark.note = found.reason)
   order by found.ord
$function$;

drop function public.agent_today_bikes_internal(uuid, uuid, timestamptz);
drop function public.bikes_without_a_job_internal(uuid, timestamptz);
drop function public.job_request_scope_internal(uuid, uuid[]);
drop index if exists public.mechanic_job_line_saves_bikes_left_idx;

commit;
