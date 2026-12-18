-- Lo pedido que falta, a la vista (2026-12-18).
--
-- Lo que pidió el cliente y ninguna línea resuelve (`job_request_gaps_internal`,
-- 20261218170000) sale donde ya salen los vacíos de la hoja: en el formulario del trabajo,
-- con sus opciones y «No hace falta»; en «Hoy» y el asistente, con lo que le falta a cada
-- trabajo; y en lo que la bici se llevó sin hacer. No le pide a nadie anotar nada: lo
-- cierran las líneas que el taller ya escribe.
--   - Avisa y nada más: no frena un envío, un cambio de estado ni una entrega.
--   - Interruptor sin publicar la app: `company_settings` «request_gaps» = «off».
--   - En la historia de la bici cuenta desde hoy: lo de antes no se le carga a nadie.
--   - Si la hoja dice algo de la misma pieza, el aviso es el de la hoja.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218190000_what_was_asked_shows_up.sql

begin;

set local lock_timeout = '5s';

-- El interruptor.
create or replace function public.job_request_gaps_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select not exists (
    select 1 from public.company_settings setting
     where setting.tenant_id = p_tenant_id and setting.key = 'request_gaps' and lower(btrim(setting.value)) = 'off')
$$;

revoke all on function public.job_request_gaps_on_internal(uuid) from public, anon, authenticated, service_role;

-- Los vacíos de la hoja, como estaban.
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

revoke all on function public.job_sheet_gaps_saved_internal(uuid, uuid[], boolean) from public, anon, authenticated, service_role;

-- Los dos: lo que pide la hoja y lo que pidió el cliente, la hoja primero.
create or replace function public.job_gaps_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean default false)
returns table (job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text,
  side text, quantity integer, service boolean, search text, part text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select * from public.job_sheet_gaps_saved_internal(p_tenant_id, p_job_ids, p_later)
  union all
  select gap.job_id, gap.job_bike_id, gap.bike_id, gap.ord + 100, gap.key, gap.name, gap.detail, gap.reason, gap.side,
         gap.quantity, gap.service, gap.search, gap.part
    from public.job_request_gaps_saved_internal(p_tenant_id, p_job_ids, p_later) gap
   where public.job_request_gaps_on_internal(p_tenant_id)
     -- Lo que la bici se llevó sin hacer cuenta desde que existe la regla.
     and (not p_later or exists (
           select 1 from public.mechanic_jobs job
            where job.id = gap.job_id and job.tenant_id = p_tenant_id
              and job.created_at >= timestamptz '2026-12-18 00:00:00-03'))
$$;

revoke all on function public.job_gaps_internal(uuid, uuid[], boolean) from public, anon, authenticated, service_role;

-- El formulario: con la hoja y las líneas como están en la pantalla, y lo pedido como quedó
-- guardado en la bici o en el trabajo.
create or replace function public.job_diagnosis_gaps_v1(p_sheet jsonb, p_lines jsonb, p_job_id uuid default null, p_bike_id uuid default null)
returns table (key text, name text, detail text, reason text, side text, quantity integer, service boolean,
  search text, part text, job_bike_id uuid)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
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
$$;

-- «No hace falta» también para lo pedido.
do $dismiss$
declare
  v_def text := pg_get_functiondef('public.dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean)'::regprocedure);
  v_was constant text := $a$  if not exists (select 1 from public.job_sheet_asks_internal(
       '{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
      where ask.key = btrim(p_key)) or nullif(btrim(p_reason), '') is null then$a$;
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
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'dismiss_job_diagnosis_gap_v1 no tiene la validación que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$dismiss$;

revoke all on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) from public, anon, service_role;
grant execute on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid) to authenticated;
revoke all on function public.dismiss_job_diagnosis_gap_v1(uuid, text, text, text, boolean) from public, anon, service_role;
grant execute on function public.dismiss_job_diagnosis_gap_v1(uuid, text, text, text, boolean) to authenticated;

notify pgrst, 'reload schema';

commit;
