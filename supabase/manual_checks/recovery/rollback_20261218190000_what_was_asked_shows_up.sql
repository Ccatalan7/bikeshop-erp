-- Vuelta atrás de 20261218190000_what_was_asked_shows_up: lo pedido deja de verse en el
-- formulario, en «Hoy» y en la historia de la bici; los vacíos de la hoja quedan como en
-- 20261218170000. Lo marcado con «No hace falta» sobre lo pedido queda guardado y nadie lo
-- lee. Para apagarlo sin esto basta `company_settings` «request_gaps» = «off».

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.job_gaps_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean DEFAULT false)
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
                and (item.job_id = sheets.job_id and (item.job_bike_id is null or item.job_bike_id = sheets.id)
                  or exists (select 1 from after where after.sheet_id = sheets.id and after.job_id = item.job_id
                              and (item.job_bike_id is null or item.job_bike_id = after.job_bike_id)))), (
             select jsonb_agg(jsonb_build_object('product_id', gone.product_id, 'item_type', gone.item_type,
                      'system_key', gone.item->>'system_key', 'name', gone.product_name, 'side', gone.item->>'location_key'))
               from public.mechanic_job_declined_items gone
              where gone.tenant_id = p_tenant_id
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
   where not exists (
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
  )
  select gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity, gap.service, gap.search, gap.part, (select here.id from here)
    from tenant
    cross join lines
    cross join lateral public.job_sheet_gaps_internal(
      p_sheet, public.job_bike_has_rim_brakes_internal(tenant.id, p_bike_id, lines.list, p_sheet), lines.list) gap
   where tenant.id is not null
     and not exists (
       select 1 from public.mechanic_job_declined_items mark
        where mark.tenant_id = tenant.id
          and mark.operation_key = 'gap:' || (select here.id from here) || ':' || gap.key
          and mark.dismissed_at is not null
          and mark.note = gap.reason)
   order by gap.ord
$function$;

do $dismiss$
declare
  v_def text := pg_get_functiondef('public.dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean)'::regprocedure);
  v_now constant text := $b$  if (not exists (select 1 from public.job_sheet_asks_internal(
        '{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
       where ask.key = btrim(p_key))
      and not exists (
        select 1
          from public.mechanic_jobs job
          cross join lateral public.job_request_asks_internal(
            coalesce(nullif(btrim(v_job_bike.work_requested), ''), job.client_request)) ask
         where job.id = v_job_bike.job_id and job.tenant_id = v_tenant and ask.key = btrim(p_key)))
     or nullif(btrim(p_reason), '') is null then$b$;
  v_was constant text := $a$  if not exists (select 1 from public.job_sheet_asks_internal(
       '{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
      where ask.key = btrim(p_key)) or nullif(btrim(p_reason), '') is null then$a$;
begin
  if position(v_was in v_def) > 0 then
    return;
  end if;
  if position(v_now in v_def) = 0 then
    raise exception 'dismiss_job_diagnosis_gap_v1 no tiene la validación de 20261218190000';
  end if;
  execute replace(v_def, v_now, v_was);
end;
$dismiss$;

drop function if exists public.job_sheet_gaps_saved_internal(uuid, uuid[], boolean);
drop function if exists public.job_request_gaps_on_internal(uuid);

revoke all on function public.job_gaps_internal(uuid, uuid[], boolean) from public, anon, authenticated, service_role;
revoke all on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) from public, anon, service_role;
grant execute on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) to authenticated;

notify pgrst, 'reload schema';

commit;
