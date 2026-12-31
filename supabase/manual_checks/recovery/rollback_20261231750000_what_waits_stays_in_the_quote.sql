-- Vuelta atrás de 20261231750000: lo que se deja para después vuelve a contar sólo si llevaba una hora o se había enviado, y
-- `job_quote_kinds_v1` vuelve a decir «sin agregar» de lo que ya salió del presupuesto. Las filas marcadas `later:` se quedan:
-- sin estas funciones, esa marca no significa nada.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text)', jsonb_build_array(
  jsonb_build_array($a$                           order by newest.declined_at desc limit 1);
      end if;
      -- Se dejó a propósito: queda anotado aunque la línea lleve un minuto (20261231750000).
      update public.mechanic_job_declined_items gone
         set operation_key = 'later:' || v_key || ':' || v_line.item_id
       where gone.id = (select newest.id from public.mechanic_job_declined_items newest
                         where newest.tenant_id = v_tenant and newest.item_id = v_line.item_id
                           and newest.origin = 'left' and newest.restored_at is null
                         order by newest.declined_at desc limit 1);
    end loop;$a$, $b$                           order by newest.declined_at desc limit 1);
      end if;
    end loop;$b$)));

select pg_temp.patch_function('public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text)', jsonb_build_array(
  jsonb_build_array($a$  v_result jsonb;
  v_reopens boolean;
begin$a$, $b$  v_result jsonb;
begin$b$),
  jsonb_build_array($a$  -- La fecha no lo cierra: guardarlo se puede, y volver a presentarlo lo reabre, como en «Sigue» (20261231750000).
  v_reopens := coalesce(v_job.quotation_status = 'pending' and v_job.quotation_valid_until <= clock_timestamp(), false) and p_then <> 'save';
  if v_job.quotation_status = 'pending' then v_job.quotation_valid_until := null; end if;
$a$, $b$$b$),
  jsonb_build_array($a$    if v_reopens then
      update public.mechanic_jobs job set quotation_valid_until = null where job.id = v_job.id and job.tenant_id = v_tenant;
    end if;
$a$, $b$$b$)));

select pg_temp.patch_function('public.job_quote_adjust_v1(uuid, uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  -- La fecha no lo cierra: volver a presentarlo lo reabre (20261231750000).
  if v_job.quotation_status = 'pending' then v_job.quotation_valid_until := null; end if;
$a$, $b$$b$)));

select pg_temp.patch_function('public.job_line_left_for_real_internal(public.mechanic_job_declined_items)', jsonb_build_array(
  jsonb_build_array($a$      or (p_gone.origin = 'left' and (
        -- Lo dejó para después una persona (20261231750000).
        p_gone.operation_key like 'later:%'
        or p_gone.declined_at - came.at >= interval '1 hour'$a$, $b$      or (p_gone.origin = 'left' and (
        p_gone.declined_at - came.at >= interval '1 hour'$b$)));

select pg_temp.patch_function('public.bike_pending_work_internal(uuid, uuid[], uuid)', jsonb_build_array(
  jsonb_build_array($a$            and case when line.id = judged.item_id then not judged.lowered
                  -- Lo que ya estaba cuando se dejó no la reemplaza.
                  when judged.said_later then line.created_at > judged.left_at
                  else line.created_at > coalesce(judged.sent_at, judged.added_at) end$a$, $b$            and case when line.id = judged.item_id then not judged.lowered
                  else line.created_at > coalesce(judged.sent_at, judged.added_at) end$b$),
  jsonb_build_array($a$       and (not judged.lowered or judged.said_later or (judged.basis in ('sent', 'approved') and judged.part is distinct from 'cleaning'))$a$, $b$       and (not judged.lowered or (judged.basis in ('sent', 'approved') and judged.part is distinct from 'cleaning'))$b$),
  jsonb_build_array($a$             when gone.said_later or gone.origin <> 'cancelled' and gone.left_at - gone.added_at >= interval '1 hour' then 'job'$a$, $b$             when gone.origin <> 'cancelled' and gone.left_at - gone.added_at >= interval '1 hour' then 'job'$b$),
  jsonb_build_array($a$           greatest(line.status_updated_at, line.created_at), false, line.quantity, false
$a$, $b$           greatest(line.status_updated_at, line.created_at), false, line.quantity
$b$),
  jsonb_build_array($a$             else line.quantity end as quantity,
           -- Lo dejó para después una persona (20261231750000).
           line.origin = 'left' and line.operation_key like 'later:%' as said_later
      from jobs$a$, $b$             else line.quantity end as quantity
      from jobs$b$)));

select pg_temp.patch_function('public.job_quote_kinds_internal(uuid, uuid, numeric)', jsonb_build_array(
  jsonb_build_array($a$'waits', w.waits, 'missing', w.item_id is null and w.waits is null or null, 'gap', w.gap,$a$, $b$'missing', w.item_id is null or null,$b$)));

drop function public.job_quote_works_internal(uuid, uuid, boolean);

CREATE OR REPLACE FUNCTION public.job_quote_works_internal(p_tenant uuid, p_job_id uuid, p_missing boolean DEFAULT true)
 RETURNS TABLE(item_id uuid, slot text, part text, name text, reason text, need text, asked boolean, safety boolean, only_if text, amount numeric, lowest numeric, lowest_name text, about boolean, ord bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with bikes as (
    select b.id, b.bike_id, coalesce(b.diagnosis_sheet_data, '{}'::jsonb) as sheet, coalesce(nullif(btrim(b.work_requested), ''), j.client_request) as request
      from public.mechanic_jobs j join public.mechanic_job_bikes b on b.job_id = j.id and b.tenant_id = p_tenant
     where j.id = p_job_id and j.tenant_id = p_tenant
  ), proposed as materialized (
    select bikes.*, public.job_quote_proposal_internal(p_tenant, bikes.bike_id, bikes.request, bikes.sheet) as proposal from bikes
  ), planned as materialized (
    select proposed.*, (proposal->>'rim')::boolean as rim, public.quote_plan_internal(p_tenant, proposal->'items', sheet, proposal->'asks', request,
             (public.fit_best_internal(public.fit_drive_internal(p_tenant, bike_id, p_job_id, now())->'rear')->>'v')::integer,
             case when (proposal->>'rim')::boolean then false else (
               select p.technical_profile#>>'{values,brakeType}' = 'hydraulic_disc' from public.bike_profiles p
                where p.tenant_id = p_tenant and p.bike_id = proposed.bike_id and p.technical_profile#>>'{values,brakeType}' is not null) end) as items
      from proposed
  ), found as materialized (
    select planned.id as job_bike_id, item, item->>'part' as part, item->>'side' as side, ask.covers
      from planned cross join lateral jsonb_array_elements(planned.items) item
      left join lateral (select a.covers from public.job_sheet_asks_internal(planned.sheet, planned.rim) a
                          where a.key = item->>'key' and a.side = item->>'side' and not a.service limit 1) ask on true
     where item->>'source' = 'sheet'
  ), asks as (
    select planned.id as job_bike_id, a->>'key' as key, coalesce(a->>'side', 'none') as side, a->>'kind' as kind, rule.covers
      from planned cross join lateral jsonb_array_elements(planned.proposal->'asks') a
      left join public.job_request_rules_internal() rule on rule.key = a->>'key'
     where a->>'kind' <> 'full'
  ), lines as (
    select l.*, i.job_bike_id, coalesce(i.service_product_id, i.product_id) as product_id, kind.is_service, kind.whole,
           translate(lower(kind.path), 'áéíóúüñ', 'aeiouun') as path,
           case when l.sides is not null then 'none' when i.location_key in ('front', 'rear') then i.location_key
                when l.side in ('front_wheel', 'front') then 'front' when l.side in ('rear_wheel', 'rear') then 'rear' else 'none' end as at
      from public.job_quote_lines_internal(p_tenant, p_job_id) l
      join public.mechanic_job_items i on i.id = l.item_id and i.tenant_id = p_tenant
     cross join lateral public.job_line_kind_internal(p_tenant, coalesce(i.product_id, i.service_product_id), i.item_type, i.system_key, i.product_name) kind
  ), judged as (
    select lines.*, best.item as finding, lines.part is null or lines.whole and exists (select from planned where request ~* 'mantenci')
             or exists (select from asks a where (lines.job_bike_id is null or a.job_bike_id = lines.job_bike_id) and (a.side in ('none', 'both') or lines.at in ('none', a.side))
                          and (a.covers is not null and lines.path ~ a.covers or lines.part = split_part(a.key, ':', 2)
                               or a.key = 'drivetrain:drivetrain' and lines.part in ('chain', 'sprockets', 'shifting'))) as wanted
      from lines left join lateral (
        -- Lo que pide esa pieza; si no, lo peor de esa parte de la bici.
        select f.item from found f
         where (lines.job_bike_id is null or f.job_bike_id = lines.job_bike_id) and f.part = lines.part and (f.side = 'none' or lines.at in ('none', f.side))
         order by case when lines.is_service then (f.item->'works') @> jsonb_build_array(jsonb_build_object('id', lines.product_id)) else lines.path ~ f.covers end desc nulls last,
                  array_position(array['vital', 'soon', 'later'], f.item->>'need')
         limit 1) best on true
  )
  select judged.item_id, null, judged.part, judged.says, judged.reason,
         case when judged.path ~ '/ camaras' then 'vital'
              when judged.finding is not null then judged.finding->>'need'
              when judged.part = 'brakes' then 'vital'
              when judged.is_service and judged.name ~* '(mantenci|engras|[oó]xido)' then 'later' else 'soon' end,
         judged.wanted, judged.safety, null, judged.amount,
         coalesce(cheaper.price * coalesce(judged.quantity, 1), judged.amount), cheaper.name, false, judged.ord
    from judged left join lateral (
      select (w->>'price')::numeric as price, w->>'name' as name from jsonb_array_elements(judged.finding->'works') w
       where w->'kinds' ? 'essential' and (w->>'price')::numeric < judged.unit_price
         and judged.finding->'works' @> jsonb_build_array(jsonb_build_object('id', judged.product_id)) limit 1) cheaper on true
  union all
  select null, item->>'slot', item->>'part', coalesce(usual.name, item#>>'{required_part,name}', item->>'reason') || case item->>'side' when 'front' then ', adelante' when 'rear' then ', atrás' else '' end,
         item->>'reason', item->>'need', coalesce((item->>'asked')::boolean, false), coalesce((item->>'safety')::boolean, false), item->>'only_if',
         coalesce(usual.price, guess.price), coalesce(cheap.price, guess.price), nullif(cheap.name, usual.name), usual.price is null and guess.price is not null, 1000 + row_number() over ()
    from planned cross join lateral jsonb_array_elements(planned.items) item
    left join lateral (select (w->>'price')::numeric as price, w->>'name' as name from jsonb_array_elements(item->'works') w where w->'kinds' ? 'recommended' limit 1) usual on true
    left join lateral (select (w->>'price')::numeric as price, w->>'name' as name from jsonb_array_elements(item->'works') w where w->'kinds' ? 'essential' limit 1) cheap on true
    left join lateral (select coalesce(o.offer#>>'{best,price}', o.offer->>'about')::numeric + case when item->>'key' in ('pads:brakes', 'tube:tubes') and (public.fitted_elsewhere_internal(p_tenant, p_job_id, planned.id, item->>'key', item->>'side', '{}')
                                  or exists (select from found f where f.job_bike_id = planned.id and f.side = item->>'side'
                                                and case item->>'key' when 'pads:brakes' then f.part = 'brakes' and (f.item->>'service')::boolean and f.item ? 'works' else f.part = 'tires' end))
                                then 0 else coalesce((item->>'install')::numeric, 0) end as price from (select public.part_offer_internal(p_tenant, item->>'key', item#>>'{required_part,search}', planned.bike_id, item->>'side', 1, p_job_id) as offer) o
                        where jsonb_typeof(item->'required_part') = 'object') guess on true
   where p_missing and item->>'source' = 'sheet'
     and not (item->>'slot' = any (public.quick_review_covered_internal(p_tenant, p_job_id, planned.id, planned.items, planned.sheet, planned.rim, '{}')))
  union all
  -- Lo que pidió y nadie puso, aunque nadie haya revisado la bici.
  select null, 'asked:' || gap.key, gap.part, coalesce(offer.it#>>'{best,name}', gap.name) || coalesce(', ' || lower(gap.detail), ''), 'Lo pidió', 'vital', true, false, null,
         price.amount, price.amount, null, offer.it ? 'about', 2000 + gap.ord
    from public.job_request_gaps_saved_internal(p_tenant, array[p_job_id]) gap
    join planned on planned.id = gap.job_bike_id
    cross join lateral (select case gap.reason when 'Cambio pedido' then 'change' when 'Servicio pedido' then 'service' end as kind) asked
    cross join lateral (
      select public.asked_offer_internal(p_tenant, gap.key, asked.kind, (
               select said.said from public.job_request_asks_internal(planned.request) said where said.key = gap.key order by said.ord limit 1),
             gap.search, planned.bike_id, gap.side, gap.quantity, p_job_id) as it) offer
    cross join lateral (
      -- La cámara no suma su instalación si también pidió el neumático, ni las pastillas si pidió el freno.
      select (coalesce((offer.it#>>'{best,price}')::numeric, (offer.it->>'about')::numeric)
              + case when asked.kind = 'change' and not exists (
                       select from asks other where other.job_bike_id = gap.job_bike_id and (gap.side = 'none' or other.side in ('none', 'both', gap.side))
                                               and other.key = case gap.key when 'tube:tubes' then 'tire:tires' when 'pads:brakes' then 'brake:brakes' end)
                     then coalesce(public.install_price_internal(p_tenant, gap.key), 0) else 0 end) * gap.quantity as amount) price
   where p_missing and asked.kind is not null and public.job_request_gaps_on_internal(p_tenant)
     -- Lo que la hoja ya propone para esa parte no se cuenta dos veces.
     and not exists (select from found f where f.job_bike_id = gap.job_bike_id and f.part = gap.part and (gap.side = 'none' or f.side in ('none', gap.side))
                       and (offer.it#>>'{best,service}' = 'true' or f.item->>'key' = gap.key))
     and not (gap.key = 'spokes:truing' and exists (select from asks other where other.job_bike_id = gap.job_bike_id and other.key = 'wheel:truing' and other.kind <> 'change' and (gap.side = 'none' or other.side in ('none', 'both', gap.side))))
$function$;

revoke all on function public.job_quote_works_internal(uuid, uuid, boolean) from public, anon, authenticated, service_role;

do $say$
declare
  v_function constant regprocedure := 'public.job_quote_kinds_v1(uuid, numeric)';
begin
  execute format('comment on function %s is %L', v_function,
    replace(obj_description(v_function), ' waits = salió de él y quedó para después, gap = con qué se agrega, para la app,', ''));
end;
$say$;

commit;
