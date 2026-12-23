-- Lo que pidió el cliente, con su precio, sin esperar a que alguien revise la bici (2026-12-22, R-181).
--
-- En 180 días, 85 bicis llegaron con un pedido que no necesita diagnóstico («cambio de cámara trasera»,
-- «centrado de rueda»). Sólo 21 tuvieron su línea al recibirlas; 33 esperaron hasta otro día. El ERP ya
-- leía esos pedidos (20261218160000), pero el formulario preguntaba sólo con la hoja de diagnóstico llena.
--
-- Ahora contesta también con el texto que se está escribiendo, y dice con qué se resuelve:
--   * un servicio, el que nombra su verbo: «regulación» es regular, «mantención» es mantener. En 78 de los
--     85 pedidos de servicio de 400 días que se cobraron, fue ése. Va con «Agregar»;
--   * un repuesto, desde cuánto. De un toque sólo si la ficha de la bici y la del repuesto coinciden y hay;
--     si no, se elige.
-- Nada se agrega solo, y lo que se pide «revisar» sigue siendo del diagnóstico.
begin;
set local lock_timeout = '5s';

-- 1. Dos servicios que se piden por su nombre y ningún hallazgo de la hoja proponía ---------------
alter table public.quick_review_interventions drop constraint quick_review_interventions_intervention_check;
alter table public.quick_review_interventions add constraint quick_review_interventions_intervention_check check (intervention in (
  'adjust_brake', 'adjust_shifting', 'true_wheel', 'adjust_hub', 'service_hub', 'clean_drivetrain', 'stiff_shift_cable', 'frayed_shift_cable',
  'service_brake', 'bleed_brake', 'tighten_hub', 'cables_and_housing', 'full_cleaning', 'adjust_headset', 'service_headset',
  'adjust_bottom_bracket', 'service_bottom_bracket', 'service_fork', 'lace_wheel', 'refill_tubeless'));
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id)
select p.tenant_id, v.code, p.id
  from (values ('lace_wheel', 'enrayado + centrado'), ('refill_tubeless', 'recarga de tubeless')) v(code, said)
  join public.products p on lower(btrim(p.name)) = v.said and p.is_active and p.is_service and p.price > 0
on conflict do nothing;

-- 2. Leer mejor el pedido -------------------------------------------------------------------------
do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.job_request_asks_internal(text)', $a$  -- Cada expresión corre sólo si el texto trae$a$,
     $b$  if v_text like any (array['%camio%', '%canbio%']) then v_text := regexp_replace(v_text, '\m(camio|canbio)\M', 'cambio', 'g'); end if;

  -- Cada expresión corre sólo si el texto trae$b$),
    ('public.job_request_asks_internal(text)', $a$'\s+(?=(revision|revisar|cambio de|$a$, $b$'\s+(?=(revision|revisar|recarga de|recargar|cambio de|$b$),
    ('public.job_request_asks_internal(text)', $a$('service', '\m(manten|mantecion|$a$, $b$('service', '\m(recarga\M|recargar|rellen|manten|mantecion|$b$),
    ('public.job_request_asks_internal(text)', $a$array['%manten%', '%mantecion%', $a$, $b$array['%recarga%', '%rellen%', '%manten%', '%mantecion%', $b$),
    ('public.job_request_gaps_internal(text,jsonb,boolean,jsonb)', $a$                          or (asked.kind <> 'change'
                              and (coalesce(lines.whole, false)$a$, $b$                          or (asked.key = 'spokes:truing' and coalesce(lines.part = 'truing', false))
                          or (asked.kind <> 'change'
                              and (coalesce(lines.whole, false)$b$),
    -- «Recarga de tubeless ambas cámaras»: son las dos ruedas, no dos cámaras nuevas.
    ('public.job_request_asks_internal(text)', $a$'\m(camaras?|tubos?|valvulas?)\M|\m(pinchad|parch|desinfl)', null, null,$a$,
     $b$'\m(camaras?|tubos?|valvulas?)\M|\m(pinchad|parch|desinfl)', null, '\m(recarga|recargar|rellen\w*)\M.*\m(tubular|tubeless|sellante)',$b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %: %', change.fn, left(change.anchor, 70);
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;

-- 3. Cambiar una maza ofrece mazas, no su mantención -----------------------------------------------
do $options$
declare
  parts text := pg_get_functiondef('public.job_part_options_internal(uuid,text,text,uuid,text,numeric,uuid)'::regprocedure);
  picker text := pg_get_functiondef('public.job_diagnosis_gap_options_v1(text,text,uuid,text,numeric)'::regprocedure);
begin
  if cardinality(string_to_array(parts, 'p_job_id uuid)')) <> 2 or cardinality(string_to_array(parts, 'order by found.source')) <> 2
     or cardinality(string_to_array(picker, 'p_quantity numeric DEFAULT 1)')) <> 2 or cardinality(string_to_array(picker, 'p_quantity, null) o')) <> 2 then
    raise exception 'Revisar las definiciones actuales de las opciones de un repuesto';
  end if;
  drop function public.job_part_options_internal(uuid, text, text, uuid, text, numeric, uuid);
  drop function public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric);
  execute replace(replace(parts, 'p_job_id uuid)', 'p_job_id uuid, p_change boolean DEFAULT false)'),
                  'order by found.source', 'order by case when p_change and found.service then 3 else found.source end');
  execute replace(replace(picker, 'p_quantity numeric DEFAULT 1)', 'p_quantity numeric DEFAULT 1, p_change boolean DEFAULT false)'),
                  'p_quantity, null) o', 'p_quantity, null, p_change) o');
end
$options$;

-- 4. Con qué se resuelve -----------------------------------------------------------------------------
-- El servicio que dice el verbo. Si no lo dice («arreglar freno»), nadie lo supone.
create function public.asked_intervention_internal(p_key text, p_kind text, p_said text)
returns text language sql immutable set search_path to 'pg_catalog', 'pg_temp' as $$
  select case
    when p_key = 'bleed:brakes' then 'bleed_brake'
    when p_key = 'wash:cleaning' then 'full_cleaning'
    when p_key in ('dirt:cleaning', 'chain:chain', 'sprockets:sprockets') and p_kind = 'service' and s.said ~ 'limpi' and s.said ~ '(transmis|transim|cadena|pinon|cassette)' then 'clean_drivetrain'
    when p_key = 'wheel:truing' and p_kind = 'service' and s.said ~ 'enray' then 'lace_wheel'
    when p_key = 'wheel:truing' and p_kind = 'service' and s.said ~ 'centr' then 'true_wheel'
    -- Reponer un rayo es centrar esa rueda: así se cobró en 5 de los 8 trabajos que lo pidieron.
    when p_key = 'spokes:truing' then 'true_wheel'
    when p_key = 'tubeless:tubes' and s.said ~ '(recarg|rellen)' then 'refill_tubeless'
    when p_key = 'cables:shifting' and p_kind = 'change' and s.said ~ 'funda' then 'cables_and_housing'
    when p_key = 'cables:shifting' and p_kind = 'change' and s.said ~ 'piola' then 'frayed_shift_cable'
    when p_kind <> 'service' then null
    when s.said ~ '\m(regul|ajust|agust|apret|apriet)' or s.keep and s.said ~ 'basic' then case split_part(p_key, ':', 2)
      when 'brakes' then case when p_key = 'brake:brakes' then 'adjust_brake' end
      when 'shifting' then case when p_key in ('cables:shifting', 'derailleur:shifting', 'front_derailleur:shifting') then 'adjust_shifting' end
      when 'hubs' then case when p_key = 'bearing:hubs' then 'tighten_hub' end
      when 'headset' then 'adjust_headset' when 'bottom_bracket' then 'adjust_bottom_bracket' end
    when s.keep then case split_part(p_key, ':', 2)
      when 'brakes' then case when p_key = 'brake:brakes' then 'service_brake' end
      when 'shifting' then case when p_key in ('cables:shifting', 'derailleur:shifting', 'front_derailleur:shifting') then 'stiff_shift_cable' end
      when 'hubs' then case when p_key = 'bearing:hubs' then 'service_hub' end
      when 'headset' then 'service_headset' when 'bottom_bracket' then 'service_bottom_bracket' when 'suspension' then 'service_fork' end end
    from (select coalesce(p_said, '') as said, coalesce(p_said, '') ~ '\m(manten|mantec)' as keep) s
$$;

-- `best`: lo que se agrega de un toque. `about`: el precio del primero, cuando hay que elegir.
create function public.asked_offer_internal(p_tenant uuid, p_key text, p_kind text, p_said text, p_search text, p_bike_id uuid, p_side text, p_quantity numeric, p_job_id uuid)
returns jsonb language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select coalesce((
    select jsonb_build_object('best', jsonb_build_object('product_id', p.id, 'name', btrim(regexp_replace(p.name, '\s+', ' ', 'g')), 'price', p.price, 'service', true))
      from public.quick_review_interventions v
      join public.products p on p.id = v.service_product_id and p.tenant_id = v.tenant_id and p.is_active and p.price > 0
     where v.tenant_id = p_tenant and v.intervention = public.asked_intervention_internal(p_key, p_kind, p_said)), (
    select case when (o.answer->>'offer')::boolean and o.stock >= greatest(p_quantity, 1)
                then jsonb_build_object('best', jsonb_build_object('product_id', o.product_id, 'name', o.name, 'price', o.price, 'stock', o.stock, 'service', false, 'offer', true))
                else jsonb_build_object('about', o.price) end
      from public.job_part_options_internal(p_tenant, p_key, p_search, p_bike_id, p_side, p_quantity, p_job_id, true) o
     where p_kind = 'change' and not o.service
     order by o.place limit 1))
$$;

-- 5. En el formulario, también mientras se recibe la bici ----------------------------------------------
drop function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid);
create function public.job_diagnosis_gaps_v1(p_sheet jsonb, p_lines jsonb, p_job_id uuid default null, p_bike_id uuid default null, p_request text default null)
returns table(key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text, job_bike_id uuid, install numeric,
  asked text, best jsonb, about numeric)
language sql stable security definer set search_path to 'public', 'pg_temp' as $function$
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
    -- El texto de la pantalla manda: al recibir, el trabajo todavía no existe.
    select coalesce(nullif(btrim(p_request), ''), scope.request, job.client_request) as request, coalesce(scope.shares, '{}'::uuid[]) as shares,
           coalesce(scope.with_gone, false) as with_gone
      from tenant
      left join public.mechanic_jobs job on job.id = p_job_id and job.tenant_id = tenant.id
      left join lateral (
        select one.* from public.job_request_scope_internal(tenant.id, array[p_job_id]) one
         where one.job_bike_id = (select here.id from here)) scope on true
     where public.job_request_gaps_on_internal(tenant.id)
       and coalesce(nullif(btrim(p_request), ''), scope.request, job.client_request) is not null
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
  ), told as materialized (
    select said.key, (array_agg(said.said order by said.ord))[1] as said from asked cross join lateral public.job_request_asks_internal(asked.request) said group by said.key
  ), found as materialized (
    select gap.ord, gap.key, gap.name, gap.detail, gap.reason, gap.side, gap.quantity, gap.service, gap.search, gap.part,
           array[(select here.id from here)] as marks, null::text as asked
      from judged
      cross join lateral public.job_sheet_gaps_internal(p_sheet, judged.rim, judged.list) gap
    union all
    select each.ord + 100, each.key, case when pads.rim then 'Patines' else each.name end, each.detail, each.reason, each.side, each.quantity, each.service,
           case when pads.rim then 'patin freno' when each.key = 'pads:brakes' then 'pastilla freno' else each.search end, each.part,
           asked.shares, case each.reason when 'Cambio pedido' then 'change' when 'Servicio pedido' then 'service' when 'Revisión pedida' then 'review' else 'full' end
      from each
      cross join asked
      left join told on told.key = each.key
      cross join lateral (select each.key = 'pads:brakes' and (coalesce(told.said ~ '\m(patin|zapata)', false) or coalesce((select judged.rim from judged), false)) as rim) pads
     where each.place = 1 and each.seen = (select count(*) from sheets)
  ), offered as materialized (
    select found.*, public.asked_offer_internal(tenant.id, found.key, found.asked, told.said, found.search, p_bike_id, found.side, found.quantity, p_job_id) as it
      from tenant
      cross join found
      left join told on told.key = found.key
  )
  select found.key, found.name,
         -- Pidió cambiarla y ya se vio que está buena: quien atiende lo sabe antes de cobrarla.
         case when found.asked = 'change' and exists (
                select from judged cross join lateral public.job_sheet_asks_internal(p_sheet, judged.rim) seen
                 where seen.key = found.key and seen.seen and seen.reason is null and (found.side = 'none' or seen.side in ('none', found.side)))
              then concat_ws(' · ', found.detail, 'Se revisó, está bien') else found.detail end,
         found.reason, found.side, found.quantity, found.service, found.search, found.part,
         (select here.id from here),
         -- Lo que se suma por ponerlo, salvo que una línea del trabajo ya regule ese freno.
         case when not found.service and not (found.key in ('pads:brakes', 'tube:tubes') and (
                -- Una sola, sin decir de qué rueda, basta con que ya se trabaje en alguna.
                select count(*) filter (where done.it) >= case when found.side = 'none' and found.quantity = 1 then 1 else count(*) end
                  from unnest(case when found.side in ('front', 'rear') then array[found.side] else array['front', 'rear'] end) wheel(side)
                 cross join lateral (select exists (
                   select from judged cross join lateral jsonb_to_recordset(judged.list) as line(part text, whole boolean, service boolean, side text, gone boolean, path text)
                    where not coalesce(line.gone, false) and coalesce(line.side, 'none') in ('none', wheel.side)
                      and case found.key when 'pads:brakes' then line.service and (line.whole or line.part = 'brakes')
                            else line.service and line.part = 'tires' or line.path ~ '/ ruedas / neumaticos' end)
                   -- O lo que falta incluye ponerlo: el neumático de esa rueda, o el servicio de ese freno.
                   or exists (select from offered other where other.side in ('none', wheel.side)
                               and case found.key when 'tube:tubes' then other.key = 'tire:tires' else other.key = 'brake:brakes' and other.service end) as it) done))
              then public.install_price_internal(tenant.id, found.key) end,
         found.asked, found.it->'best', (found.it->>'about')::numeric
    from tenant
    cross join offered found
   where tenant.id is not null
     -- «Reponer rayos y centrado»: es un solo centrado.
     and not exists (select from offered first where first.ord < found.ord and first.side = found.side and first.it#>>'{best,product_id}' = found.it#>>'{best,product_id}')
     and not public.quote_left_for_later_internal(tenant.id, (select here.id from here), found.key, found.side, found.quantity)
     and not exists (
       select 1 from public.mechanic_job_declined_items mark
        where mark.tenant_id = tenant.id
          and mark.operation_key = any (array(select 'gap:' || share.id || ':' || found.key from unnest(found.marks) share(id)))
          and mark.dismissed_at is not null
          and mark.note = found.reason)
   order by found.ord
$function$;


-- 6. Para el asistente: lo pedido, lo que dice la ficha y lo que quedó de otra visita -------------------
do $works$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.job_quote_works_internal(uuid,uuid,boolean)', $a$planned.sheet, planned.rim, '{}')))
$function$$a$, $b$planned.sheet, planned.rim, '{}')))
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
     and not (gap.key = 'spokes:truing' and exists (select from asks other where other.job_bike_id = gap.job_bike_id and other.key = 'wheel:truing' and (gap.side = 'none' or other.side in ('none', 'both', gap.side))))
$function$$b$),
    ('public.job_quote_kinds_v1(uuid,numeric)', $a$'suggested', public.quote_kind_asked_internal(job.client_request))$a$,
     $b$'suggested', public.quote_kind_asked_internal(job.client_request),
           'bikes', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', btrim(concat_ws(' ', k.brand, k.model)), 'wheel', k.wheel_size,
                              'gears', p.technical_profile#>>'{values,drivetrainConfig}', 'brakes', p.technical_profile#>>'{values,brakeType}')) order by b.order_index, b.id)
                       from public.mechanic_job_bikes b
                       join public.bikes k on k.id = b.bike_id and k.tenant_id = tenant
                       left join public.bike_profiles p on p.bike_id = k.id and p.tenant_id = tenant
                      where b.job_id = job.id and b.tenant_id = tenant),
           'left_before', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('work', w.name, 'detail', w.detail, 'why', w.reason, 'job', w.job_number)))
                             from public.bike_pending_work_v1(null, job.id) w where not w.same_job))$b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(rtrim(source, E'\n'), change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %: %', change.fn, left(change.anchor, 70);
    end if;
    execute replace(rtrim(source, E'\n'), change.anchor, change.replacement);
  end loop;
end
$works$;

do $comment$
begin
  execute format('comment on function public.job_quote_kinds_v1(uuid, numeric) is %L', obj_description('public.job_quote_kinds_v1(uuid,numeric)'::regprocedure)
    || ' why «Lo pidió» = lo que el cliente pidió al dejarla y todavía no está en el presupuesto; con about, el repuesto está por elegir. bikes = lo que ya dice la ficha de la bicicleta'
    || ' (gears 3x7 = 7 piñones atrás): no se vuelve a preguntar. left_before = lo que quedó sin hacer en otra visita: se menciona, no se suma.');
end
$comment$;

revoke all on function public.asked_intervention_internal(text, text, text), public.asked_offer_internal(uuid, text, text, text, text, uuid, text, numeric, uuid),
  public.job_part_options_internal(uuid, text, text, uuid, text, numeric, uuid, boolean) from public, anon, authenticated, service_role;
revoke all on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid, text), public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid, text), public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric, boolean) to authenticated;

commit;
