-- Lo que espera de un presupuesto queda anotado, y lo que falta dice con qué se agrega (R-375, tercera parte).
--
-- La página del trabajo pone una casilla en cada línea del presupuesto: sin marcar, espera. Tres cosas no alcanzaban:
--
-- 1. **Lo que se deja para después a propósito cuenta desde el primer minuto.** Una línea que sale de un trabajo antes de
--    una hora se toma por una corrección, y «Ajustar» usaba ese mismo camino: al cliente se le escribía «para más adelante
--    queda anotado» y no quedaba. Ahora lo que saca `adjust_job_quote_v1` lleva su marca (`later:` en `operation_key`), y con
--    ella vale lo mismo que haberlo enviado: sale en la bici, en sus papeles y en «Hoy». Quitar una línea recién puesta sigue
--    siendo una corrección.
-- 2. **Lo que ya se descartó no vuelve como faltante.** De 26 cosas que `job_quote_kinds_v1` daba por no agregadas en 60 días,
--    10 las había descartado alguien («No hace falta») o habían salido de ese presupuesto. Lo que salió viene ahora con `waits`,
--    juzgado igual que las líneas: a qué grupo pertenece y por qué.
-- 3. **Cada cosa que falta trae con qué se agrega** (`gap`): el servicio que se cobra por eso, o el repuesto que calza y está
--    en la bodega. Si hay que elegir, cómo se busca. Es lo mismo que ya entrega `job_diagnosis_gaps_v1`. Y su `reason`: con
--    ése se descarta («No hace falta»). Lo que pidió el cliente se guarda como «Cambio pedido», no como «Lo pidió».
-- 4. **Un presupuesto que venció por fecha se puede ajustar.** La vigencia corre desde que se crea: 4 de 9 presupuestos abiertos
--    estaban vencidos sin haberse enviado nunca, y no se les podía ni sacar una línea. Guardar no mira la fecha; volver a
--    presentarlo lo reabre, igual que en «Sigue». El que alguien marcó vencido o rechazado se sigue protegiendo.
--
-- No escribe datos. Prueba: supabase/tests/what_waits_stays_in_the_quote.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231750000_what_waits_stays_in_the_quote.sql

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

-- ---------------------------------------------------------------------------
-- 1. Dejarlo para después queda dicho.
select pg_temp.patch_function('public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text)', jsonb_build_array(
  jsonb_build_array($a$                           order by newest.declined_at desc limit 1);
      end if;
    end loop;$a$, $b$                           order by newest.declined_at desc limit 1);
      end if;
      -- Se dejó a propósito: queda anotado aunque la línea lleve un minuto (20261231750000).
      update public.mechanic_job_declined_items gone
         set operation_key = 'later:' || v_key || ':' || v_line.item_id
       where gone.id = (select newest.id from public.mechanic_job_declined_items newest
                         where newest.tenant_id = v_tenant and newest.item_id = v_line.item_id
                           and newest.origin = 'left' and newest.restored_at is null
                         order by newest.declined_at desc limit 1);
    end loop;$b$)));

select pg_temp.patch_function('public.job_line_left_for_real_internal(public.mechanic_job_declined_items)', jsonb_build_array(
  jsonb_build_array($a$      or (p_gone.origin = 'left' and (
        p_gone.declined_at - came.at >= interval '1 hour'$a$, $b$      or (p_gone.origin = 'left' and (
        -- Lo dejó para después una persona (20261231750000).
        p_gone.operation_key like 'later:%'
        or p_gone.declined_at - came.at >= interval '1 hour'$b$)));

select pg_temp.patch_function('public.bike_pending_work_internal(uuid, uuid[], uuid)', jsonb_build_array(
  jsonb_build_array($a$             else line.quantity end as quantity
      from jobs$a$, $b$             else line.quantity end as quantity,
           -- Lo dejó para después una persona (20261231750000).
           line.origin = 'left' and line.operation_key like 'later:%' as said_later
      from jobs$b$),
  jsonb_build_array($a$           greatest(line.status_updated_at, line.created_at), false, line.quantity
$a$, $b$           greatest(line.status_updated_at, line.created_at), false, line.quantity, false
$b$),
  jsonb_build_array($a$             when gone.origin <> 'cancelled' and gone.left_at - gone.added_at >= interval '1 hour' then 'job'$a$,
    $b$             when gone.said_later or gone.origin <> 'cancelled' and gone.left_at - gone.added_at >= interval '1 hour' then 'job'$b$),
  jsonb_build_array($a$       and (not judged.lowered or (judged.basis in ('sent', 'approved') and judged.part is distinct from 'cleaning'))$a$,
    $b$       and (not judged.lowered or judged.said_later or (judged.basis in ('sent', 'approved') and judged.part is distinct from 'cleaning'))$b$),
  jsonb_build_array($a$            and case when line.id = judged.item_id then not judged.lowered
                  else line.created_at > coalesce(judged.sent_at, judged.added_at) end$a$,
    $b$            and case when line.id = judged.item_id then not judged.lowered
                  -- Lo que ya estaba cuando se dejó no la reemplaza.
                  when judged.said_later then line.created_at > judged.left_at
                  else line.created_at > coalesce(judged.sent_at, judged.added_at) end$b$)));

-- ---------------------------------------------------------------------------
-- 4. Vencido por fecha no es cerrado.
select pg_temp.patch_function('public.job_quote_adjust_v1(uuid, uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  select * into v_check from public.job_quote_send_check_internal(v_job, p_conversation_id, v_now);$a$,
    $b$  -- La fecha no lo cierra: volver a presentarlo lo reabre (20261231750000).
  if v_job.quotation_status = 'pending' then v_job.quotation_valid_until := null; end if;
  select * into v_check from public.job_quote_send_check_internal(v_job, p_conversation_id, v_now);$b$)));

select pg_temp.patch_function('public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text)', jsonb_build_array(
  jsonb_build_array($a$  v_result jsonb;
begin$a$, $b$  v_result jsonb;
  v_reopens boolean;
begin$b$),
  jsonb_build_array($a$  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null then$a$,
    $b$  -- La fecha no lo cierra: guardarlo se puede, y volver a presentarlo lo reabre, como en «Sigue» (20261231750000).
  v_reopens := coalesce(v_job.quotation_status = 'pending' and v_job.quotation_valid_until <= clock_timestamp(), false) and p_then <> 'save';
  if v_job.quotation_status = 'pending' then v_job.quotation_valid_until := null; end if;
  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null then$b$),
  jsonb_build_array($a$    v_result := case p_then$a$, $b$    if v_reopens then
      update public.mechanic_jobs job set quotation_valid_until = null where job.id = v_job.id and job.tenant_id = v_tenant;
    end if;
    v_result := case p_then$b$)));

-- ---------------------------------------------------------------------------
-- 2 y 3. Lo que lleva el presupuesto, lo que salió de él y lo que falta. Cambia lo que devuelve: se crea de nuevo.
drop function public.job_quote_works_internal(uuid, uuid, boolean);

create function public.job_quote_works_internal(p_tenant uuid, p_job_id uuid, p_missing boolean default true)
returns table (item_id uuid, slot text, part text, name text, reason text, need text, asked boolean, safety boolean, only_if text,
               amount numeric, lowest numeric, lowest_name text, about boolean, ord bigint, waits uuid, gap jsonb)
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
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
  ), lines as materialized (
    select l.item_id, null::uuid as waits, l.name, l.says, l.part, l.quantity, l.unit_price, l.amount, l.reason, l.safety, i.created_at as made_at,
           i.job_bike_id, coalesce(i.service_product_id, i.product_id) as product_id, kind.is_service, kind.whole,
           translate(lower(kind.path), 'áéíóúüñ', 'aeiouun') as path,
           case when l.sides is not null then 'none' when i.location_key in ('front', 'rear') then i.location_key
                when l.side in ('front_wheel', 'front') then 'front' when l.side in ('rear_wheel', 'rear') then 'rear' else 'none' end as at
      from public.job_quote_lines_internal(p_tenant, p_job_id) l
      join public.mechanic_job_items i on i.id = l.item_id and i.tenant_id = p_tenant
     cross join lateral public.job_line_kind_internal(p_tenant, coalesce(i.product_id, i.service_product_id), i.item_type, i.system_key, i.product_name) kind
    union all
    -- Lo que salió de este presupuesto y espera se juzga como si siguiera (20261231750000).
    select null, w.declined_id, w.short_name, concat_ws(' · ', w.short_name, w.detail), w.part, w.quantity, w.unit_price, w.total, w.reason,
           public.job_reason_is_safety_internal(w.part, w.reason), coalesce(nullif(w.item->>'created_at', '')::timestamptz, w.left_at),
           nullif(w.item->>'job_bike_id', '')::uuid, w.product_id, kind.is_service, kind.whole, translate(lower(kind.path), 'áéíóúüñ', 'aeiouun'),
           coalesce((select said.at from unnest(array[w.item->>'location_key', w.item#>>'{service_configuration_data,which_wheel}']) with ordinality said(at, n)
                      where said.at in ('front', 'rear') order by said.n limit 1), 'none')
      from public.bike_pending_work_internal(p_tenant, array(select bikes.bike_id from bikes where bikes.bike_id is not null), p_job_id) w
     cross join lateral public.job_line_kind_internal(p_tenant, w.product_id, w.item_type, w.item->>'system_key', w.name) kind
     where p_missing and w.same_job and w.declined_id is not null
  ), judged as (
    select lines.*, row_number() over (order by lines.made_at, coalesce(lines.item_id, lines.waits)) as ord, best.item as finding,
           lines.part is null or lines.whole and exists (select from planned where request ~* 'mantenci')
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
         coalesce(cheaper.price * coalesce(judged.quantity, 1), judged.amount), cheaper.name, false, judged.ord, judged.waits, null
    from judged left join lateral (
      select (w->>'price')::numeric as price, w->>'name' as name from jsonb_array_elements(judged.finding->'works') w
       where w->'kinds' ? 'essential' and (w->>'price')::numeric < judged.unit_price
         and judged.finding->'works' @> jsonb_build_array(jsonb_build_object('id', judged.product_id)) limit 1) cheaper on true
  union all
  select null, item->>'slot', item->>'part', coalesce(usual.name, item#>>'{required_part,name}', item->>'reason') || case item->>'side' when 'front' then ', adelante' when 'rear' then ', atrás' else '' end,
         item->>'reason', item->>'need', coalesce((item->>'asked')::boolean, false), coalesce((item->>'safety')::boolean, false), item->>'only_if',
         coalesce(usual.price, piece.price), coalesce(cheap.price, piece.price), nullif(cheap.name, usual.name),
         -- El que calza y está en la bodega ya tiene su precio.
         usual.price is null and piece.price is not null and not coalesce(piece.offer ? 'best', false), 1000 + row_number() over (), null,
         jsonb_strip_nulls(jsonb_build_object('key', item->>'key', 'job_bike_id', planned.id, 'side', item->>'side', 'quantity', 1, 'service', (item->>'service')::boolean,
           'reason', item->>'reason', 'search', coalesce(item#>>'{required_part,search}', ask.search), 'install', nullif(piece.install, 0), 'about', piece.offer->'about',
           'best', case when usual.id is not null then jsonb_build_object('product_id', usual.id, 'name', usual.name, 'price', usual.price, 'service', true) else piece.offer->'best' end))
    from planned cross join lateral jsonb_array_elements(planned.items) item
   cross join lateral (select item->>'key' as key, item->>'reason' as reason) told
    left join lateral (select a.covers, a.search from public.job_sheet_asks_internal(planned.sheet, planned.rim) a
                        where a.key = item->>'key' and a.side = item->>'side' limit 1) ask on true
    left join lateral (select w->>'id' as id, (w->>'price')::numeric as price, w->>'name' as name from jsonb_array_elements(item->'works') w where w->'kinds' ? 'recommended' limit 1) usual on true
    left join lateral (select (w->>'price')::numeric as price, w->>'name' as name from jsonb_array_elements(item->'works') w where w->'kinds' ? 'essential' limit 1) cheap on true
    left join lateral (select o.offer, fit.install, coalesce(o.offer#>>'{best,price}', o.offer->>'about')::numeric + fit.install as price
                         from (select public.part_offer_internal(p_tenant, item->>'key', item#>>'{required_part,search}', planned.bike_id, item->>'side', 1, p_job_id) as offer) o
                        cross join lateral (
                          select case when item->>'key' in ('pads:brakes', 'tube:tubes') and (public.fitted_elsewhere_internal(p_tenant, p_job_id, planned.id, item->>'key', item->>'side', '{}')
                                  or exists (select from found f where f.job_bike_id = planned.id and f.side = item->>'side'
                                                and case item->>'key' when 'pads:brakes' then f.part = 'brakes' and (f.item->>'service')::boolean and f.item ? 'works' else f.part = 'tires' end))
                                then 0 else coalesce((item->>'install')::numeric, 0) end as install) fit
                        where jsonb_typeof(item->'required_part') = 'object') piece on true
   where p_missing and item->>'source' = 'sheet'
     and not (item->>'slot' = any (public.quick_review_covered_internal(p_tenant, p_job_id, planned.id, planned.items, planned.sheet, planned.rim, '{}')))
     -- Alguien dijo que no hace falta. Si después está peor, se vuelve a pedir. Esa tabla también tiene un `item`: aquí va `told`.
     and not exists (select from public.mechanic_job_declined_items mark
                      where mark.tenant_id = p_tenant and mark.operation_key = 'gap:' || planned.id || ':' || told.key and mark.dismissed_at is not null
                        and strpos(replace(mark.note, 'adas', 'ados'), replace(told.reason, 'adas', 'ados')) > 0)
     -- Salió de este presupuesto: está arriba, y espera.
     and not exists (select from lines gone
                      where gone.waits is not null and (gone.job_bike_id is null or gone.job_bike_id = planned.id)
                        and case when (item->>'service')::boolean
                              then public.job_line_same_work_internal((item->>'service_product_id')::uuid, true, null, item->>'part', item->>'side',
                                     gone.product_id, gone.is_service, null, gone.part, gone.at, gone.whole)
                              else gone.path ~ ask.covers and (item->>'side' = 'none' or gone.at in ('none', item->>'side')) end)
  union all
  -- Lo que pidió y nadie puso, aunque nadie haya revisado la bici.
  select null, 'asked:' || gap.key, gap.part, coalesce(offer.it#>>'{best,name}', gap.name) || coalesce(', ' || lower(gap.detail), ''), 'Lo pidió', 'vital', true, false, null,
         price.amount, price.amount, null, offer.it ? 'about', 2000 + gap.ord, null,
         jsonb_strip_nulls(jsonb_build_object('key', gap.key, 'job_bike_id', gap.job_bike_id, 'side', gap.side, 'quantity', gap.quantity, 'service', gap.service,
           'reason', gap.reason, 'search', gap.search, 'asked', asked.kind, 'install', nullif(put.install, 0), 'about', offer.it->'about', 'best', offer.it->'best'))
    from public.job_request_gaps_saved_internal(p_tenant, array[p_job_id]) gap
    join planned on planned.id = gap.job_bike_id
    cross join lateral (select case gap.reason when 'Cambio pedido' then 'change' when 'Servicio pedido' then 'service' end as kind) asked
    cross join lateral (
      select public.asked_offer_internal(p_tenant, gap.key, asked.kind, (
               select said.said from public.job_request_asks_internal(planned.request) said where said.key = gap.key order by said.ord limit 1),
             gap.search, planned.bike_id, gap.side, gap.quantity, p_job_id) as it) offer
    cross join lateral (
      -- La cámara no suma su instalación si también pidió el neumático, ni las pastillas si pidió el freno.
      select case when asked.kind = 'change' and not exists (
                       select from asks other where other.job_bike_id = gap.job_bike_id and (gap.side = 'none' or other.side in ('none', 'both', gap.side))
                                               and other.key = case gap.key when 'tube:tubes' then 'tire:tires' when 'pads:brakes' then 'brake:brakes' end)
                     then coalesce(public.install_price_internal(p_tenant, gap.key), 0) else 0 end as install) put
    cross join lateral (
      select (coalesce((offer.it#>>'{best,price}')::numeric, (offer.it->>'about')::numeric) + put.install) * gap.quantity as amount) price
   where p_missing and asked.kind is not null and public.job_request_gaps_on_internal(p_tenant)
     -- Lo que la hoja ya propone para esa parte no se cuenta dos veces.
     and not exists (select from found f where f.job_bike_id = gap.job_bike_id and f.part = gap.part and (gap.side = 'none' or f.side in ('none', gap.side))
                       and (offer.it#>>'{best,service}' = 'true' or f.item->>'key' = gap.key))
     and not (gap.key = 'spokes:truing' and exists (select from asks other where other.job_bike_id = gap.job_bike_id and other.key = 'wheel:truing' and other.kind <> 'change' and (gap.side = 'none' or other.side in ('none', 'both', gap.side))))
$$;

revoke all on function public.job_quote_works_internal(uuid, uuid, boolean) from public, anon, authenticated, service_role;

comment on function public.job_quote_works_internal(uuid, uuid, boolean) is
  'Cada trabajo de un presupuesto con qué tan pronto hay que hacerlo: lo que lleva (item_id), lo que salió de él y espera (waits, su fila en mechanic_job_declined_items) y lo que el diagnóstico o el cliente pidió y nadie puso (gap: con qué se agrega y con qué motivo se descarta). Con p_missing en falso, sólo lo que lleva.';

select pg_temp.patch_function('public.job_quote_kinds_internal(uuid, uuid, numeric)', jsonb_build_array(
  jsonb_build_array($a$'missing', w.item_id is null or null,$a$, $b$'waits', w.waits, 'missing', w.item_id is null and w.waits is null or null, 'gap', w.gap,$b$)));

do $say$
declare
  v_function constant regprocedure := 'public.job_quote_kinds_v1(uuid, numeric)';
  v_was text := obj_description(v_function);
  v_now text := replace(v_was, 'missing = no está en el presupuesto,', 'missing = no está en el presupuesto, waits = salió de él y quedó para después, gap = con qué se agrega, para la app,');
begin
  if v_now = v_was then
    raise exception 'job_quote_kinds_v1 ya no se explica así';
  end if;
  execute format('comment on function %s is %L', v_function, v_now);
end;
$say$;

commit;
