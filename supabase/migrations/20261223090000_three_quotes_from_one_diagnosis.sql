-- Tres presupuestos desde un mismo diagnóstico (2026-12-22, R-179).
--
-- Contrato: BIKE_WORKSHOP_MASTER_SCHEMA.md §7.6. Lo pidió el dueño: «a veces les ofrecemos el
-- presupuesto esencial y a veces el de absolutamente todo lo que tiene que hacer». Lo que se marcó
-- es uno solo; cambia cuánto se hace ahora.
--
--   esencial      lo que pidió y lo que no puede esperar, con el trabajo que alcanza
--   recomendado   además lo que conviene hacer antes de que salga más caro
--   completo      todo lo que se encontró, con mantención donde bastaba un ajuste
--
-- Son tres preguntas distintas y no se mezclan: qué necesita la bici (`finding_work_internal`),
-- cuánto trabajo se le hace (los servicios de cada línea) y qué repuesto lleva (se elige aparte,
-- `job_part_options_internal`).
--
-- Interruptor: `company_settings` `quote_kinds` = `on`. Apagado, la propuesta es la de antes.
-- Nada se esconde: lo que queda fuera sigue en la lista, con su precio y a un toque.
--
-- Ver supabase/tests/three_quotes_from_one_diagnosis.sql.
begin;
set local lock_timeout = '5s';

-- Qué tan necesario es ---------------------------------------------------------------------

-- `need`: vital, soon (muy recomendable) o later (puede esperar). `works`: el servicio de cada
-- presupuesto, del menor al mayor; vacío si es un repuesto o lo decide quien la mira. `only_if`: se
-- sabe al probar.
-- De Park Tool, «When to Replace a Chain»: 1 % con un piñón, 0,75 hasta diez y 0,5 desde once.
-- De Shimano, manual del freno: con poca fuerza de frenado no se sigue usando la bici.
create function public.finding_work_internal(p_key text, p_seen jsonb, p_cogs integer, p_drive boolean, p_hydraulic boolean)
returns jsonb language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  pads numeric := case when p_seen->>'pad_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'pad_wear_percent')::numeric end;
  chain numeric := case when p_seen->>'chain_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'chain_wear_percent')::numeric
                        else case p_seen->>'chain_wear_band' when 'over_75' then 75 when '50_to_75' then 50 end end;
  signs jsonb := case when jsonb_typeof(p_seen->'symptom_keys') = 'array' then p_seen->'symptom_keys' else '[]' end;
  bearing text := coalesce(p_seen->>'hub_bearing_condition', p_seen->>'headset_bearing_condition', p_seen->>'bearing_condition');
  cable text := p_seen->>'cable_condition';
  need text := 'later';
  works text[];
  only_if text;
begin
  -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
  if pads <= 1 then pads := pads * 100; end if;
  if chain <= 1 then chain := chain * 100; end if;

  case p_key
    when 'pads:brakes' then
      need := case when pads >= 75 or p_seen->>'pad_contamination_status' in ('contaminated', 'replace') then 'vital'
                   when pads >= 60 then 'soon' else 'later' end;
    when 'rotor:brakes' then  -- sólo llega el que hay que cambiar
      need := 'vital';
    when 'brake:brakes' then
      need := case when signs ?| array['low_power', 'spongy_lever', 'intermittent'] then 'vital'
                   when signs ?| array['rubbing', 'vibration'] then 'soon' else 'later' end;
      works := case when signs ? 'vibration' then null
                    when not signs ?| array['spongy_lever', 'intermittent'] or p_hydraulic is false then array['adjust_brake', 'adjust_brake', 'service_brake']
                    when p_hydraulic then array['bleed_brake', 'bleed_brake', 'bleed_brake'] end;
    when 'chain:chain' then
      need := case when chain >= 100 and p_drive then 'vital' when chain >= 75 or chain >= 50 and p_cogs >= 11 then 'soon' else 'later' end;
    when 'sprockets:sprockets' then
      if p_seen->>'cassette_condition' = 'replace' then
        need := case when p_drive then 'vital' else 'soon' end;
      elsif chain >= 75 then  -- con la cadena nueva se prueba: si no salta, no se cambia
        need := case when chain >= 100 and p_drive then 'vital' else 'soon' end;
        only_if := 'skips';
      elsif p_drive then
        need := 'soon';
      end if;
    when 'chainrings:chainrings' then
      need := case when p_seen->>'chainring_condition' = 'replace' then 'soon' else 'later' end;
    when 'tire:tires' then
      need := case when p_seen->>'tire_condition' = 'damaged' then 'vital' else 'soon' end;
    when 'wheel:truing' then
      if p_seen->>'rim_condition' in ('cracked', 'replace') or p_seen->>'spoke_condition' = 'broken' then
        need := 'vital';
      else
        need := 'soon';
        if p_seen->>'rim_condition' is distinct from 'bent' then works := array['true_wheel', 'true_wheel', 'true_wheel']; end if;
      end if;
    when 'bearing:hubs' then
      need := case when bearing in ('play', 'replace') then 'soon' else 'later' end;
      works := case when bearing = 'play' then array['tighten_hub', 'service_hub', 'service_hub']
                    when bearing <> 'replace' then array['service_hub', 'service_hub', 'service_hub'] end;
    when 'bearing:headset' then
      need := case bearing when 'play' then 'vital' when 'replace' then 'soon' else 'later' end;
      works := case when bearing = 'play' then array['adjust_headset', 'service_headset', 'service_headset']
                    when bearing is distinct from 'replace' then array['service_headset', 'service_headset', 'service_headset'] end;
    when 'bearing:bottom_bracket' then
      need := case when bearing in ('play', 'replace') then 'soon' else 'later' end;
      works := case when bearing = 'play' then array['adjust_bottom_bracket', 'service_bottom_bracket', 'service_bottom_bracket']
                    when bearing is distinct from 'replace' then array['service_bottom_bracket', 'service_bottom_bracket', 'service_bottom_bracket'] end;
    when 'shifter:shifting', 'derailleur:shifting' then
      need := 'soon';
    when 'cables:shifting' then
      if p_seen->>'rear_derailleur_condition' = 'bent' then  -- se puede meter en los rayos
        need := 'vital';
      elsif p_seen->>'rear_derailleur_condition' = 'replace' then
        need := 'soon';
      else
        need := case when cable = 'corroded' then 'later' else 'soon' end;
        works := case when cable in ('frayed', 'replace', 'corroded') then array['frayed_shift_cable', 'frayed_shift_cable', 'cables_and_housing']
                      when cable = 'housing_damaged' then array['cables_and_housing', 'cables_and_housing', 'cables_and_housing']
                      when cable = 'high_friction' then array['frayed_shift_cable', 'stiff_shift_cable', 'stiff_shift_cable']
                      else array['adjust_shifting', 'adjust_shifting', 'stiff_shift_cable'] end;
      end if;
    when 'fork:suspension' then
      need := case p_seen->>'fork_condition' when 'replace' then 'vital' when 'leaking' then 'soon' when 'play' then 'soon' else 'later' end;
      if p_seen->>'fork_condition' <> 'replace' then works := array['service_fork', 'service_fork', 'service_fork']; end if;
    when 'dirt:cleaning' then
      need := 'soon';
      works := array['clean_drivetrain', 'clean_drivetrain', 'full_cleaning'];
    else null;
  end case;
  return jsonb_strip_nulls(jsonb_build_object('need', need, 'works', to_jsonb(works), 'only_if', only_if));
end;
$$;

-- El presupuesto que pide sin decirlo. «Diagnóstico completo» es mirar todo, no hacer todo, y «si es
-- necesario» no pide lo mínimo: medido con los pedidos del taller.
create function public.quote_kind_asked_internal(p_request text)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case when said ~ ('\mlo (mas |justo y )?(critic|urgent|basic|esencial|minim|necesari)|\mlo justo|bajo presupuesto|para vender|\moperativ'
                        || '|(mantencion|reposicion|arreglo|presupuesto|opcion|algo|mas) (mas )?(basic|esencial|minim|economic|barat)'
                        || '|(dejar|dejarl[ao]|quede|quedar) .{0,12}funcional\M|(uso|forma|manera|quede|mas|y) segur[oa]\M'
                        || '|(enfocad[oa] en|enfasis en|prioridad a) .{0,20}seguridad') then 'essential'
              when said ~ '(impecable|como nueva|a fondo|mantencion (completa|full|general))' then 'complete'
              else 'recommended' end
    from (select translate(lower(coalesce(p_request, '')), 'áéíóúüñ', 'aeiouun') as said) told
$$;

create function public.quote_kinds_on_internal(p_tenant_id uuid)
returns boolean language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select exists (select from public.company_settings where tenant_id = p_tenant_id and key = 'quote_kinds' and value = 'on')
$$;

-- Los servicios que faltaban para hacer menos o más en la misma pieza ------------------------

alter table public.quick_review_interventions drop constraint quick_review_interventions_intervention_check;
alter table public.quick_review_interventions add constraint quick_review_interventions_intervention_check check (intervention in (
  'adjust_brake', 'adjust_shifting', 'true_wheel', 'adjust_hub', 'service_hub', 'clean_drivetrain', 'stiff_shift_cable', 'frayed_shift_cable',
  'service_brake', 'bleed_brake', 'tighten_hub', 'cables_and_housing', 'full_cleaning', 'adjust_headset', 'service_headset',
  'adjust_bottom_bracket', 'service_bottom_bracket', 'service_fork'));

-- El servicio del catálogo de cada taller que se llama así, si hay uno solo. Se cambia como los demás.
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id)
select p.tenant_id, wanted.intervention, (array_agg(p.id))[1]
  from (values
    ('service_brake', 'mantención de freno'), ('bleed_brake', 'purgado de frenos hidráulicos'), ('tighten_hub', 'ajuste de maza'),
    ('cables_and_housing', 'reemplazo de fundas y piolas + regulación de cambios'), ('full_cleaning', 'limpieza general'),
    ('adjust_headset', 'ajuste de dirección'), ('service_headset', 'mantención de dirección'),
    ('adjust_bottom_bracket', 'ajuste de motor'), ('service_bottom_bracket', 'mantención de motor'),
    ('service_fork', 'mantención de suspensión delantera')) wanted(intervention, name)
  join public.products p on lower(btrim(p.name)) = wanted.name and p.is_active and p.is_service and p.price > 0
 where exists (select from public.quick_review_interventions known where known.tenant_id = p.tenant_id)
 group by p.tenant_id, wanted.intervention
having count(*) = 1
on conflict do nothing;

-- Cada línea dice su necesidad, en qué presupuestos va y con qué servicio en cada uno.
create function public.quote_plan_internal(p_tenant uuid, p_items jsonb, p_sheet jsonb, p_asks jsonb, p_request text, p_cogs integer, p_hydraulic boolean)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with told as (
    select translate(lower(coalesce(p_request, '')), 'áéíóúüñ', 'aeiouun') ~ '(\msalta|\msalto|cruj|transmision|\mcadena|pinon|cassette|cambios)' as drive
  ), lines as (
    select item, n, case when split_part(item->>'key', ':', 2) = 'brakes' then (item->>'side') || '_brake'
                         when split_part(item->>'key', ':', 2) in ('tires', 'truing', 'hubs') then (item->>'side') || '_wheel'
                         when split_part(item->>'key', ':', 2) = 'headset' then 'cockpit'
                         when split_part(item->>'key', ':', 2) in ('bottom_bracket', 'suspension') then split_part(item->>'key', ':', 2)
                         else 'drivetrain' end as seat
      from jsonb_array_elements(p_items) with ordinality x(item, n)
  ), judged as (
    select lines.item, lines.n, said.asked, case when said.named then work - 'only_if' else work end as work
      from lines cross join told
      cross join lateral public.finding_work_internal(item->>'key', p_sheet->seat, p_cogs, told.drive, p_hydraulic) work
      cross join lateral (
        select count(*) > 0 as asked, coalesce(bool_or(a->>'key' = item->>'key'), false) as named
          from jsonb_array_elements(p_asks) a
         where a->>'kind' <> 'full'
           and (item->>'part' = split_part(a->>'key', ':', 2) or a->>'key' = 'drivetrain:drivetrain' and item->>'part' in ('chain', 'sprockets', 'shifting'))
           and (item->>'side' = 'none' or coalesce(a->>'side', 'none') in ('none', 'both', item->>'side'))) said
     where item->>'source' = 'sheet'
  )
  select coalesce(jsonb_agg(case when judged.n is null then lines.item else lines.item || jsonb_strip_nulls(judged.work - 'works' || jsonb_build_object(
           'asked', nullif(judged.asked, false),
           'safety', nullif(public.job_reason_is_safety_internal(judged.item->>'part', judged.item->>'reason'), false),
           'kinds', case when judged.work ? 'only_if' then '["complete"]'
                         when judged.asked or judged.work->>'need' = 'vital' then '["essential", "recommended", "complete"]'
                         when judged.work->>'need' = 'soon' then '["recommended", "complete"]' else '["complete"]' end::jsonb,
           'works', services.list)) end order by lines.n), '[]')
    from lines left join judged on judged.n = lines.n
    left join lateral (
      select jsonb_agg(jsonb_build_object('id', one.id, 'name', one.name, 'sku', one.sku, 'price', one.price, 'kinds', one.kinds) order by one.price, one.name) as list
        from (select p.id, p.name, p.sku, p.price, jsonb_agg(depth.kind order by depth.i) as kinds
                from unnest(array['essential', 'recommended', 'complete']) with ordinality depth(kind, i)
                join public.quick_review_interventions v on v.tenant_id = p_tenant and v.intervention = judged.work->'works'->>(depth.i::integer - 1)
                join public.products p on p.id = v.service_product_id and p.tenant_id = p_tenant and p.is_active
                                      and (p.is_service or p.product_type = 'service') and p.price > 0
               group by p.id, p.name, p.sku, p.price) one) services on true
$$;

-- La propuesta como queda con un presupuesto: el servicio de cada línea y cuáles esperan (`out`).
create function public.quote_kind_applied_internal(p_items jsonb, p_kind text, p_added text[], p_chosen jsonb)
returns jsonb language sql immutable set search_path = pg_catalog, pg_temp as $$
  select coalesce(jsonb_agg(case when item->>'source' <> 'sheet' then item else
           (item - 'out') || coalesce((
             select jsonb_build_object('service_product_id', w->'id', 'service_name', w->'name', 'sku', w->'sku', 'unit_price', w->'price', 'needs_quote', false)
               from jsonb_array_elements(item->'works') w
              order by (w->>'id' = p_chosen#>>array[item->>'slot', 'service_id']) is true desc, w->'kinds' ? p_kind desc, (w->>'price')::numeric
              limit 1), '{}')
           || case when item->'kinds' ? p_kind or item->>'slot' = any (p_added) then '{}' else '{"out": true}' end::jsonb end order by n), '[]')
    from jsonb_array_elements(p_items) with ordinality x(item, n)
$$;

-- Cuánto suma cada presupuesto. Un repuesto sin elegir entra con el precio del que se ofrece
-- primero, y se dice (`about`). Dos que dan lo mismo no se ofrecen dos veces.
create function public.quote_kinds_internal(p_items jsonb, p_covered text[], p_removed text[], p_added text[], p_chosen jsonb)
returns jsonb language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  with priced as (
    select kinds.kind, kinds.i, item->>'slot' as slot, item, item ? 'out' as waits, coalesce((item->>'unit_price')::numeric, (item->>'estimate')::numeric) as price,
           not coalesce(item ? 'unit_price' and item->'unit_price' <> 'null'::jsonb, false) as guessed
      from unnest(array['essential', 'recommended', 'complete']) with ordinality kinds(kind, i)
      cross join lateral jsonb_array_elements(public.quote_kind_applied_internal(p_items, kinds.kind, p_added, p_chosen)) item
     where item->>'source' = 'sheet' and not (item->>'slot' = any (p_covered || p_removed))
  ), summed as (
    select kind, i, count(*) filter (where not waits) as many, coalesce(sum(price) filter (where not waits), 0) as total,
           -- Todas, también las que esperan: cambiar de uno a otro no pregunta de nuevo.
           jsonb_object_agg(slot, jsonb_strip_nulls(jsonb_build_object('service_product_id', item->'service_product_id', 'service_name', item->'service_name',
             'unit_price', item->'unit_price', 'out', item->'out'))) as lines,
           coalesce(bool_or(guessed and price is not null) filter (where not waits), false) as about, count(*) filter (where price is null and not waits) as open
      from priced group by kind, i
  ), next as (
    select summed.*, lead(total) over (order by i) as above, lead(many) over (order by i) as more from summed
  )
  select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'total', total, 'about', about, 'open', open, 'lines', lines) order by i), '[]')
    from next where many > 0 and (total, many) is distinct from (above, more)
$$;

lock table public.quick_review_quotes in access exclusive mode;
alter table public.quick_review_quotes
  add column kind text check (kind in ('essential', 'recommended', 'complete')),
  add column added text[] not null default '{}',
  add column waits text[] not null default '{}';

create or replace function public.quick_review_chosen_internal(p_tenant uuid, p_job_id uuid, p_bike public.mechanic_job_bikes, p_items jsonb, p_before jsonb, p_choose jsonb)
returns jsonb language plpgsql stable set search_path = pg_catalog, public, pg_temp as $$
declare
  chosen jsonb := p_before;
  pick record;
  item jsonb;
begin
  for pick in select * from jsonb_each(coalesce(p_choose, '{}')) loop
    item := (select x from jsonb_array_elements(p_items) x where x->>'slot' = pick.key and (jsonb_typeof(x->'required_part') = 'object' or x ? 'works'));
    if item ? 'works' and (pick.value = 'null'::jsonb or exists (select from jsonb_array_elements(item->'works') w where w->'id' = pick.value)) then
      -- Ajuste o mantención en la misma pieza.
      chosen := chosen - pick.key || case when pick.value = 'null'::jsonb then '{}' else jsonb_build_object(pick.key, jsonb_build_object('service_id', pick.value)) end;
      continue;
    end if;
    if item is null or not (pick.value = 'null'::jsonb or exists (
      select from public.products p where p.tenant_id = p_tenant and p.id = (pick.value#>>'{}')::uuid
         and p.is_active and p.price > 0 and not coalesce(p.is_service, false))) then
      raise exception 'La propuesta cambió. Vuelve a abrirla.' using errcode = '22023';
    end if;
    chosen := chosen - pick.key;
    continue when pick.value = 'null'::jsonb;
    chosen := chosen || jsonb_build_object(pick.key, (
      select jsonb_strip_nulls(jsonb_build_object('product_id', pick.value, 'picked', jsonb_build_object(
               'place', max(o.place) filter (where o.product_id::text = pick.value#>>'{}'), 'of', count(*),
               'first', (array_agg(o.product_id order by o.place))[1], 'shown', to_jsonb((array_agg(o.product_id order by o.place))[1:6]),
               'answer', (jsonb_agg(o.answer) filter (where o.product_id::text = pick.value#>>'{}'))->0)))
        from public.job_part_options_internal(p_tenant, item->>'key', item#>>'{required_part,search}', p_bike.bike_id, item->>'side', 1, p_job_id) o));
  end loop;
  return chosen;
end;
$$;

drop function public.quick_review_to_quote_v1(uuid, text[], text[], boolean, jsonb);
drop function public.quick_review_quote_internal(uuid, uuid, boolean, text[], text[], jsonb);

create function public.quick_review_quote_internal(
  p_tenant uuid, p_job_bike_id uuid, p_write boolean, p_remove text[], p_restore text[], p_choose jsonb, p_kind text
) returns jsonb language plpgsql set search_path = pg_catalog, public, pg_temp as $$
declare
  job public.mechanic_jobs%rowtype;
  bike public.mechanic_job_bikes%rowtype;
  link public.quick_review_quotes%rowtype;
  line public.mechanic_job_items%rowtype;
  request text;
  proposal jsonb;
  progress jsonb;
  refusal text;
  wanted jsonb;
  proposed_slots text[];
  previous record;
  entry record;
  managed jsonb := '{}';
  removed text[];
  rim boolean;
  origin jsonb;
  target uuid;
  job_id_to_read uuid;
  chosen jsonb;
  shown_kind text;  -- nulo con el interruptor apagado
  added text[] := '{}';
  outside text[] := '{}';
  waits text[];
begin
  if not public.quick_review_on_internal(p_tenant) then
    return jsonb_build_object('status','off');
  end if;

  select b.job_id into job_id_to_read from public.mechanic_job_bikes b
   where b.tenant_id = p_tenant and b.id = p_job_bike_id;
  if p_write then
    -- El orden de save_mechanic_job_lines_v1 es línea, trabajo, bici.
    -- Un cambio directo de hoja puede traer el último candado tomado.
    -- NOWAIT deja reintentar la transacción en lugar de cruzar las esperas.
    perform i.id from public.mechanic_job_items i
     where i.tenant_id = p_tenant and i.job_id = job_id_to_read
     order by i.id for update nowait;
    select j.* into job from public.mechanic_jobs j
     where j.id = job_id_to_read and j.tenant_id = p_tenant and j.deleted_at is null for update nowait;
    select * into bike from public.mechanic_job_bikes b
     where b.tenant_id = p_tenant and b.job_id = job.id and b.id = p_job_bike_id for update nowait;
  else
    select j.* into job from public.mechanic_jobs j
     where j.id = job_id_to_read and j.tenant_id = p_tenant and j.deleted_at is null;
    select * into bike from public.mechanic_job_bikes b
     where b.tenant_id = p_tenant and b.job_id = job.id and b.id = p_job_bike_id;
  end if;
  if not found or job.intake_kind is distinct from 'bike' then
    return jsonb_build_object('status','not_found');
  end if;

  request := coalesce(nullif(btrim(bike.work_requested),''),job.client_request);
  progress := public.quick_review_progress_internal(request,bike.diagnosis_sheet_data);
  proposal := public.job_quote_proposal_internal(p_tenant,bike.bike_id,request,bike.diagnosis_sheet_data);
  rim := (proposal->>'rim')::boolean;
  select * into link from public.quick_review_quotes q
   where q.tenant_id = p_tenant and q.job_bike_id = bike.id;

  refusal := case
    when public.quick_review_sent_internal(job) then 'sent'
    when job.invoice_id is not null or job.is_invoiced then 'invoiced'
    when bike.approved_by_customer or exists (
      select from public.mechanic_job_approvals a where a.tenant_id = p_tenant and a.job_id = job.id and a.undone_at is null)
      then 'approved'
    when coalesce((select s.stage from public.job_statuses s where s.tenant_id = p_tenant and s.id = job.status_id),
                  public.job_status_default_stage(job.status)) is distinct from 'recepcion' then 'outside_reception'
    when progress->>'total' = '0' then 'no_review'
    else public.job_quote_state_refusal_internal(job,clock_timestamp()) end;

  if p_kind not in ('none', 'essential', 'recommended', 'complete') then
    raise exception 'Ese presupuesto no existe.' using errcode = '22023';
  end if;
  -- `none` es una app de antes, que no sabe de esto. Un borrador que nadie pasó con un presupuesto
  -- elegido sigue entero hasta que alguien lo elija: no se le cambian ni se le caen líneas solo.
  if public.quote_kinds_on_internal(p_tenant)
     and (link.kind is not null or p_kind in ('essential', 'recommended', 'complete') or p_kind is null and link.job_bike_id is null) then
    shown_kind := coalesce(nullif(p_kind, 'none'), link.kind, public.quote_kind_asked_internal(request));
    proposal := proposal || jsonb_build_object('items', public.quote_plan_internal(p_tenant, proposal->'items', bike.diagnosis_sheet_data, proposal->'asks', request,
      (public.fit_best_internal(public.fit_drive_internal(p_tenant, bike.bike_id, job.id, clock_timestamp())->'rear')->>'v')::integer,
      case when rim then false else (select p.technical_profile#>>'{values,brakeType}' = 'hydraulic_disc' from public.bike_profiles p
        where p.tenant_id = p_tenant and p.bike_id = bike.bike_id and p.technical_profile#>>'{values,brakeType}' is not null) end));
    -- Si en ése no queda nada, el siguiente.
    shown_kind := (select k.kind from unnest(array['essential', 'recommended', 'complete']) with ordinality k(kind, i)
                    where k.i >= array_position(array['essential', 'recommended', 'complete'], shown_kind)
                      and (k.kind = 'complete' or exists (select from jsonb_array_elements(proposal->'items') item where item->'kinds' ? k.kind))
                    order by k.i limit 1);
    outside := array(select item->>'slot' from jsonb_array_elements(proposal->'items') item where item->>'source' = 'sheet' and not item->'kinds' ? shown_kind);
    -- Agregar algo que espera no es lo mismo que reponer algo que se quitó.
    added := array(select distinct k from unnest(coalesce(link.added, '{}') || p_restore) k where not (k = any (p_remove)) and (k = any (outside) or k = any (coalesce(link.added, '{}'))) order by k);
  end if;

  -- El repuesto lo elige una persona; aquí sólo se le pone nombre y precio.
  chosen := public.quick_review_chosen_internal(p_tenant,job.id,bike,proposal->'items',coalesce(link.chosen,'{}'),p_choose);
  proposal := proposal || jsonb_build_object('chooses',public.fit_families_on_internal(p_tenant) <> '{}',
    'items',public.quick_review_with_parts_internal(p_tenant,proposal->'items',chosen),'kind',shown_kind,
    -- Para mostrar la bici que es: su foto, la imagen de su modelo o la silueta de su tipo.
    'bike',(select jsonb_strip_nulls(jsonb_build_object('id',b.id,'tenant_id',b.tenant_id,'brand',b.brand,'brand_id',b.brand_id,'model',b.model,
              'model_id',b.model_id,'color',b.color,'wheel_size',b.wheel_size,'bike_type',b.bike_type,'image_url',b.image_url,'image_urls',b.image_urls))
              from public.bikes b where b.id = bike.bike_id and b.tenant_id = p_tenant));
  if shown_kind is not null then
    proposal := proposal || jsonb_build_object('items',public.quote_kind_applied_internal(proposal->'items',shown_kind,added,chosen));
  end if;

  -- La identidad es la pregunta y su lado. Cambiar el síntoma de un mismo
  -- freno no lo repone si la persona ya lo quitó. Nunca se copia como línea
  -- un pedido textual, una decisión pendiente o un repuesto sin seleccionar.
  select coalesce(jsonb_object_agg(item->>'slot',item)
                    filter (where coalesce(item->>'service_product_id',item->>'product_id') is not null),'{}'),
         coalesce(array_agg(item->>'slot'),'{}')
    into wanted,proposed_slots
    from jsonb_array_elements(proposal->'items') item
   where item->>'source' = 'sheet';
  -- Lo que espera no se escribe.
  waits := array(select item->>'slot' from jsonb_array_elements(proposal->'items') item where item ? 'out' order by 1);
  wanted := wanted - waits;
  proposal := proposal || jsonb_build_object('progress',progress,'linked',link.job_bike_id is not null,
    'job_id',job.id,'job_number',job.job_number,'job_bike_id',bike.id,'bike_id',bike.bike_id,
    'bike_name',(select btrim(concat_ws(' ',b.brand,b.model)) from public.bikes b
                  where b.id = bike.bike_id and b.tenant_id = p_tenant),
    'request',request,'arrived_at',coalesce(job.arrival_date,job.created_at),
    'diagnosis_sheet_data',bike.diagnosis_sheet_data,'diagnosis_sheet_key',bike.diagnosis_sheet_key,
    'diagnosis_sheet_updated_at',bike.diagnosis_sheet_updated_at,
    'lines',(select coalesce(jsonb_object_agg(m.key,m.value->'id'),'{}')
               from jsonb_each(link.managed) m
               join public.mechanic_job_items i on i.id = (m.value->>'id')::uuid
                and i.tenant_id = p_tenant and i.job_bike_id = bike.id and i.job_id = job.id
              where public.quick_review_line_internal(i) = m.value),
    'removed',coalesce(link.removed,'{}'),'added',added,'chosen',chosen,'status',coalesce(refusal,'preview'));
  proposal := proposal || jsonb_build_object('covered',public.quick_review_covered_internal(p_tenant,job.id,bike.id,
    proposal->'items',bike.diagnosis_sheet_data,rim,array(select l.value::uuid from jsonb_each_text(proposal->'lines') l)));
  if not p_write or refusal is not null then return proposal; end if;

  if p_remove is null or p_restore is null or p_remove && p_restore
     or exists (select from unnest(p_remove || p_restore) k
                  where k is null or not (k = any(proposed_slots) or coalesce(link.managed ? k,false)
                                         or k = any(coalesce(link.removed,'{}')))) then
    raise exception 'La propuesta cambió. Vuelve a abrirla.' using errcode = '22023';
  end if;
  removed := coalesce(link.removed,'{}') || array(select k from unnest(p_remove) k where not (k = any (outside)));
  -- También se puede quitar desde el formulario de siempre. Se comprueba
  -- cada id dentro de la bici, nunca por nombre ni por el JSON del cliente.
  for previous in select * from jsonb_each(coalesce(link.managed,'{}')) loop
    select * into line from public.mechanic_job_items i
     where i.tenant_id = p_tenant and i.job_id = job.id and i.job_bike_id = bike.id
       and i.id = (previous.value->>'id')::uuid for update;
    if not found or public.quick_review_line_internal(line) is distinct from previous.value then
      removed := array_append(removed,previous.key);
      continue;
    end if;
    if previous.key = any(removed) or not (wanted ? previous.key)
       or line.product_id is distinct from coalesce(wanted->previous.key->>'service_product_id',wanted->previous.key->>'product_id')::uuid then
      delete from public.mechanic_job_items i where i.id = line.id and i.tenant_id = p_tenant;
      -- Lo que alguien quitó o pasó a esperar queda en «Quedó fuera» si estuvo una hora o alcanzó a
      -- enviarse. Otro servicio para lo mismo no es sacar nada, y una observación corregida no es un
      -- trabajo pendiente del cliente.
      if not (previous.key = any(removed) or previous.key = any(waits)) then
        update public.mechanic_job_declined_items d
           set restored_at = case when wanted ? previous.key then clock_timestamp() end,
               dismissed_at = case when not wanted ? previous.key then clock_timestamp() end
         where d.tenant_id = p_tenant and d.job_id = job.id and d.item_id = line.id
           and d.origin = 'left' and d.restored_at is null and d.dismissed_at is null;
      end if;
    else
      managed := managed || jsonb_build_object(previous.key,previous.value);
    end if;
  end loop;
  removed := array(select distinct k from unnest(removed) k where not (k = any(p_restore)) order by k);

  for entry in select * from jsonb_each(wanted) order by key loop
    continue when entry.key = any(removed);
    target := coalesce(entry.value->>'service_product_id',entry.value->>'product_id')::uuid;
    origin := jsonb_build_object('key',entry.value->>'key','side',entry.value->>'side',
      'answer',entry.value->'answer','reason',entry.value->>'reason','intervention',entry.value->>'intervention',
      'rules',proposal->>'rules') || jsonb_strip_nulls(jsonb_build_object('picked',entry.value->'picked'));
    if managed ? entry.key then
      -- El mismo servicio conserva id, tareas y posición. No se dispara un
      -- guardado de líneas por repetir «Pasar» con los mismos datos.
      update public.mechanic_job_items i
         set product_name = coalesce(entry.value->>'service_name',entry.value->>'product_name'), product_sku = entry.value->>'sku',
             unit_price = (entry.value->>'unit_price')::numeric, total_price = (entry.value->>'unit_price')::numeric,
             quick_review_origin = origin
       where i.tenant_id = p_tenant and i.job_id = job.id and i.job_bike_id = bike.id
         and i.id = (managed->entry.key->>'id')::uuid
         and (i.product_name, i.product_sku, i.unit_price, i.quick_review_origin) is distinct from
             (coalesce(entry.value->>'service_name',entry.value->>'product_name'), entry.value->>'sku', (entry.value->>'unit_price')::numeric, origin)
       returning * into line;
      if not found then continue; end if;
    else
      -- Nunca una línea doble: lo que ya hace otra línea no se agrega.
      continue when cardinality(public.quick_review_covered_internal(p_tenant,job.id,bike.id,
        jsonb_build_array(entry.value),bike.diagnosis_sheet_data,rim,'{}')) > 0;
      insert into public.mechanic_job_items
        (tenant_id,job_id,job_bike_id,product_id,service_product_id,product_name,product_sku,
         item_type,location_key,quantity,unit_price,total_price,quick_review_origin,
         system_key,component_slot_key,intervention_type,creates_lifecycle)
      select p_tenant,job.id,bike.id,target,(entry.value->>'service_product_id')::uuid,
        coalesce(entry.value->>'service_name',entry.value->>'product_name'),entry.value->>'sku',
        case when entry.value ? 'product_id' then 'product' else 'service' end,entry.value->>'side',1,
        (entry.value->>'unit_price')::numeric,(entry.value->>'unit_price')::numeric,origin,
        -- Un repuesto dice en qué parte de la bici va, como lo escribe el formulario.
        case when place.part is not null then public.bike_system_internal(place.part,entry.value->>'side') end,
        case when entry.value->>'side' in ('front','rear') then (entry.value->>'side') || '_' else '' end || place.slot_key,
        case when place.part is not null then 'replacement' end,place.part is not null
        from (select 1) one
        left join lateral (
          select part.part, part.slot_key from public.product_spec_bindings_internal_v1 b
            cross join lateral public.bike_part_of_family_internal(b.technical_family) part
           where entry.value ? 'product_id' and b.tenant_id = p_tenant and b.product_id = target limit 1) place on true
      returning * into line;
    end if;
    managed := managed || jsonb_build_object(entry.key,public.quick_review_line_internal(line));
  end loop;

  waits := array(select slot from unnest(waits) slot where not (slot = any (removed)) order by 1);
  insert into public.quick_review_quotes as q (tenant_id,job_bike_id,linked_by,removed,managed,chosen,kind,added,waits)
  values (p_tenant,bike.id,coalesce(link.linked_by,auth.uid()),removed,managed,chosen,coalesce(shown_kind,link.kind),added,waits)
  on conflict (job_bike_id) do update set removed = excluded.removed, managed = excluded.managed, chosen = excluded.chosen,
          kind = excluded.kind, added = excluded.added, waits = excluded.waits
   where q.tenant_id = excluded.tenant_id and (q.removed,q.managed,q.chosen,q.kind,q.added,q.waits)
         is distinct from (excluded.removed,excluded.managed,excluded.chosen,excluded.kind,excluded.added,excluded.waits);
  return proposal || jsonb_build_object('status','draft','linked',true,'removed',removed,
    'covered',public.quick_review_covered_internal(p_tenant,job.id,bike.id,proposal->'items',bike.diagnosis_sheet_data,rim,
      array(select (m.value->>'id')::uuid from jsonb_each(managed) m)),
    'lines',(select coalesce(jsonb_object_agg(key,value->'id'),'{}') from jsonb_each(managed)));
end
$$;

create or replace function public.quick_review_follow_sheet_internal()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if exists (select from public.quick_review_quotes q where q.tenant_id = new.tenant_id and q.job_bike_id = new.id) then
    perform public.quick_review_quote_internal(new.tenant_id,new.id,true,'{}','{}','{}',null);
  end if;
  return null;
end
$$;

create function public.quick_review_to_quote_v1(
  p_job_bike_id uuid, p_remove text[] default '{}', p_restore text[] default '{}', p_preview boolean default false, p_choose jsonb default '{}', p_kind text default 'none'
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  tenant uuid := public.user_tenant_id();
  proposal jsonb;
begin
  if auth.uid() is null or tenant is null or public.messaging_is_staff_in_tenant(tenant) is not true then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  proposal := public.quick_review_quote_internal(tenant,p_job_bike_id,p_preview is false,p_remove,p_restore,p_choose,p_kind);
  if proposal->>'kind' is null then return proposal; end if;
  if p_kind = 'none' then  -- la app de antes lo ve como quitado, y al volver a ponerlo se agrega
    return proposal || jsonb_build_object('removed', array(select jsonb_array_elements_text(proposal->'removed')
      union select item->>'slot' from jsonb_array_elements(proposal->'items') item where item ? 'out'));
  end if;
  -- Un repuesto sin elegir todavía: cuánto cuesta el que se ofrece primero.
  proposal := proposal || jsonb_build_object('items', (
    select coalesce(jsonb_agg(item || jsonb_strip_nulls(jsonb_build_object('estimate', guess.price)) order by n), '[]')
      from jsonb_array_elements(proposal->'items') with ordinality x(item, n)
      left join lateral (
        select o.price from public.job_part_options_internal(tenant,item->>'key',item#>>'{required_part,search}',(proposal->>'bike_id')::uuid,item->>'side',1,(proposal->>'job_id')::uuid) o
         where jsonb_typeof(item->'required_part') = 'object' and not item ? 'product_id'
         order by o.place limit 1) guess on true));
  return proposal || jsonb_build_object('kinds', public.quote_kinds_internal(proposal->'items',
    array(select jsonb_array_elements_text(proposal->'covered')), array(select jsonb_array_elements_text(proposal->'removed')),
    array(select jsonb_array_elements_text(proposal->'added')), proposal->'chosen'));
end
$$;

-- Los mismos tres para un trabajo que ya tiene líneas -----------------------------------------

-- Cada cosa del trabajo y, con `p_missing`, lo que la hoja pide y nadie puso, con su necesidad. `lowest` es lo mismo con el
-- trabajo que alcanza. Lo que no tiene motivo en la hoja: si lo pidió, va, y los frenos también; una
-- mantención espera; lo demás conviene. Una cámara no se cambia por si acaso.
create function public.job_quote_works_internal(p_tenant uuid, p_job_id uuid, p_missing boolean default true)
returns table (item_id uuid, slot text, part text, name text, reason text, need text, asked boolean, safety boolean, only_if text,
               amount numeric, lowest numeric, lowest_name text, about boolean, ord bigint)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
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
    select planned.id as job_bike_id, a->>'key' as key, coalesce(a->>'side', 'none') as side, rule.covers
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
    left join lateral (select o.price from public.job_part_options_internal(p_tenant, item->>'key', item#>>'{required_part,search}', planned.bike_id, item->>'side', 1, p_job_id) o
                        where jsonb_typeof(item->'required_part') = 'object' order by o.place limit 1) guess on true
   where p_missing and item->>'source' = 'sheet'
     and not (item->>'slot' = any (public.quick_review_covered_internal(p_tenant, p_job_id, planned.id, planned.items, planned.sheet, planned.rim, '{}')))
$$;

-- Los tres de un trabajo, y qué se alcanza a hacer con un monto.
create function public.job_quote_kinds_internal(p_tenant uuid, p_job_id uuid, p_up_to numeric)
returns jsonb language plpgsql stable set search_path = pg_catalog, public, pg_temp as $$
declare
  works jsonb;
  one record;
  spent numeric := 0;
  inside integer[] := '{}';
begin
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('n', n, 'line_id', w.item_id, 'work', w.name, 'why', w.reason, 'need', w.need, 'asked', nullif(w.asked, false),
           'risky_to_wait', nullif(w.safety, false), 'only_if', case w.only_if when 'skips' then 'salta con la cadena nueva' end, 'missing', w.item_id is null or null,
           'amount', round(w.amount), 'about', nullif(w.about, false), 'lowest_work', w.lowest_name, 'lowest', case when w.lowest < w.amount then round(w.lowest) end)) order by n), '[]')
    into works
    from (select x.*, row_number() over (order by not (x.asked or x.need = 'vital'), array_position(array['vital', 'soon', 'later'], x.need), not x.safety,
                     -- Primero lo que gasta otra pieza si se deja.
                     array_position(array['brakes', 'headset', 'tires', 'chain', 'sprockets', 'hubs', 'bottom_bracket', 'truing', 'shifting', 'suspension', 'chainrings', 'cleaning'], x.part) nulls last, x.ord) as n
            from public.job_quote_works_internal(p_tenant, p_job_id) x) w;

  if p_up_to is not null then
    for one in select (w->>'n')::integer as n, coalesce((w->>'lowest')::numeric, (w->>'amount')::numeric) as price
                 from jsonb_array_elements(works) w where not w ? 'only_if' and w ? 'amount' order by 1 loop
      if spent + one.price <= p_up_to then
        spent := spent + one.price;
        inside := inside || one.n;
      end if;
    end loop;
  end if;

  return (
    with priced as (
      select w, (w->>'n')::integer as n, coalesce((w->>'asked')::boolean, false) or w->>'need' = 'vital' as must, w->>'need' = 'soon' as soon, w ? 'only_if' as maybe,
             (w->>'amount')::numeric as amount, coalesce((w->>'lowest')::numeric, (w->>'amount')::numeric) as lowest
        from jsonb_array_elements(works) w
    ), kinds(kind, label, i) as (values ('essential', 'Esencial', 1), ('recommended', 'Recomendado', 2), ('complete', 'Completo', 3))
    select jsonb_strip_nulls(jsonb_build_object(
      'kinds', (select jsonb_agg(jsonb_build_object('kind', kinds.kind, 'label', kinds.label, 'total', told.total, 'about', told.about, 'open', told.open, 'does', told.does, 'waits', told.waits) order by kinds.i)
                  from kinds cross join lateral (
                    select coalesce(sum(case when kinds.i = 1 then lowest else amount end) filter (where goes), 0) as total,
                           coalesce(bool_or((w->>'about')::boolean) filter (where goes), false) as about, count(*) filter (where goes and amount is null) as open,
                           coalesce(jsonb_agg(n order by n) filter (where goes), '[]') as does, coalesce(jsonb_agg(n order by n) filter (where not goes), '[]') as waits
                      from (select priced.*, kinds.i = 3 or (must or kinds.i = 2 and soon) and not maybe as goes from priced) placed) told),
      'with_up_to', case when p_up_to is not null then jsonb_build_object('up_to', p_up_to, 'total', spent, 'does', to_jsonb(inside),
         'waits', (select coalesce(jsonb_agg(n order by n), '[]') from priced where not n = any (inside)),
         'short_for_essential', (select greatest(coalesce(sum(lowest), 0) - p_up_to, 0) from priced where must and not maybe)) end,
      'works', works))
  );
end;
$$;

-- Para la pantalla, el asistente y quien lee los chats.
create function public.job_quote_kinds_v1(p_job_id uuid, p_up_to numeric default null)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  tenant uuid := public.user_tenant_id();
  job public.mechanic_jobs%rowtype;
begin
  if auth.uid() is null or tenant is null or public.messaging_is_staff_in_tenant(tenant) is not true then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  select * into job from public.mechanic_jobs j where j.id = p_job_id and j.tenant_id = tenant and j.deleted_at is null;
  if not found then return null; end if;
  return jsonb_build_object('job_number', job.job_number, 'total_now', public.workshop_notice_quote_total_internal(job), 'request', job.client_request,
           'suggested', public.quote_kind_asked_internal(job.client_request)) || public.job_quote_kinds_internal(tenant, job.id, p_up_to);
end;
$$;
comment on function public.job_quote_kinds_v1(uuid, numeric) is
  'Presupuestos de un trabajo: esencial (lo que pidió y lo que no puede esperar, con el trabajo que alcanza), recomendado (además lo que conviene) y completo (todo, también lo que pide el diagnóstico y nadie puso). Sirve para «algo más barato», «lo básico», «qué puede esperar» o «tiene $40.000»: en p_up_to va lo que el cliente puede gastar. works numera cada trabajo (work, why = motivo del diagnóstico, need = vital, soon o later, asked = lo pidió, risky_to_wait = dejarlo es andar con algo peligroso, missing = no está en el presupuesto, amount, lowest = con menos trabajo); does y waits son esos números. about = hay repuestos sin elegir, precio aproximado; open = cuántos quedan por cotizar. suggested = el que conviene ofrecer primero por lo que pidió. No cambia nada: para enviarlo se usa «Ajustar» en el trabajo.';


-- «Ajustar»: cada línea dice desde qué presupuesto va. Con el interruptor apagado no lo dice, y la
-- hoja es la de antes.
do $patch$
declare
  source text := pg_get_functiondef('public.job_quote_adjust_v1(uuid,uuid,jsonb)'::regprocedure);
  change record;
begin
  for change in select * from (values
    ($a$select jsonb_agg(jsonb_build_object(
          'id', line.item_id,$a$, $b$select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', needs.kind)) || jsonb_build_object(
          'id', line.item_id,$b$),
    ($a$from public.job_quote_lines_internal(v_tenant, v_job.id) line),$a$, $b$from public.job_quote_lines_internal(v_tenant, v_job.id) line
         left join (
           select works.item_id, case when works.asked or works.need = 'vital' then 'essential' when works.need = 'soon' then 'recommended' else 'complete' end as kind
             from public.job_quote_works_internal(v_tenant, v_job.id, false) works where public.quote_kinds_on_internal(v_tenant)) needs on needs.item_id = line.item_id),$b$)
  ) as changes(anchor, replacement) loop
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de job_quote_adjust_v1';
    end if;
    source := replace(source, change.anchor, change.replacement);
  end loop;
  execute source;
end
$patch$;


-- Lo que se dejó para después al elegir el presupuesto no se olvidó: ni el formulario ni «Hoy» lo
-- reclaman. Al entregar la bici sí se dice que quedó sin hacer.
create function public.quote_left_for_later_internal(p_tenant uuid, p_job_bike_id uuid, p_key text, p_side text, p_quantity integer)
returns boolean language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select public.quote_kinds_on_internal(p_tenant) and exists (
    select from public.quick_review_quotes q where q.tenant_id = p_tenant and q.job_bike_id = p_job_bike_id
       and q.waits @> case when p_side = 'none' and p_quantity = 2 then array[p_key || ':front', p_key || ':rear'] else array[p_key || ':' || p_side] end)
$$;

do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', $a$   where tenant.id is not null
     and not exists ($a$, $b$   where tenant.id is not null
     and not public.quote_left_for_later_internal(tenant.id, (select here.id from here), found.key, found.side, found.quantity)
     and not exists ($b$),
    ('public.job_sheet_gaps_saved_internal(uuid,uuid[],boolean)', $a$   where not exists (
           select 1 from public.mechanic_job_declined_items mark$a$, $b$   where (p_later or not public.quote_left_for_later_internal(p_tenant_id, sheets.id, gap.key, gap.side, gap.quantity))
     and not exists (
           select 1 from public.mechanic_job_declined_items mark$b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %', change.fn;
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;


revoke all on function public.finding_work_internal(text, jsonb, integer, boolean, boolean), public.quote_kind_asked_internal(text),
  public.quote_kinds_on_internal(uuid), public.quote_plan_internal(uuid, jsonb, jsonb, jsonb, text, integer, boolean),
  public.quote_kind_applied_internal(jsonb, text, text[], jsonb), public.quote_kinds_internal(jsonb, text[], text[], text[], jsonb),
  public.job_quote_works_internal(uuid, uuid, boolean), public.job_quote_kinds_internal(uuid, uuid, numeric),
  public.quote_left_for_later_internal(uuid, uuid, text, text, integer),
  public.quick_review_quote_internal(uuid, uuid, boolean, text[], text[], jsonb, text) from public, anon, authenticated, service_role;
revoke all on function public.quick_review_to_quote_v1(uuid, text[], text[], boolean, jsonb, text), public.job_quote_kinds_v1(uuid, numeric) from public, anon, service_role;
grant execute on function public.quick_review_to_quote_v1(uuid, text[], text[], boolean, jsonb, text), public.job_quote_kinds_v1(uuid, numeric) to authenticated;

notify pgrst, 'reload schema';
commit;
