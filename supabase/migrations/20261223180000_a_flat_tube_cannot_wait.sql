-- «Pinchado» en el Diagnóstico rápido (2026-12-22, R-179).
--
-- El dueño, explicando qué no puede esperar: «si llego con la cámara pinchada, obviamente eso es
-- vital, no puedo andar con la cámara pinchada». Es además lo que más se cambia: 61 trabajos en 180
-- días, y en 41 de ellos la bici pasa por el diagnóstico. No había dónde marcarlo.
--
-- Queda en la hoja de esa rueda (`tube_condition`: `ok` o `flat`), aparte del neumático: uno gastado
-- también se pincha. Marcarlo pide la cámara de su aro, con su instalación; si en la misma rueda se
-- cambia el neumático, la instalación es una sola.
begin;
set local lock_timeout = '5s';

-- Lo que ya pone ese repuesto: regular el freno, para unas pastillas; el servicio de cambio o el
-- neumático nuevo de esa rueda, para una cámara. Reemplaza a `brake_serviced_internal`.
create function public.fitted_elsewhere_internal(p_tenant uuid, p_job_id uuid, p_job_bike_id uuid, p_key text, p_side text, p_except uuid[])
returns boolean language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select exists (
    select from public.mechanic_job_items i
     cross join lateral public.job_line_kind_internal(p_tenant, coalesce(i.service_product_id, i.product_id), i.item_type, i.system_key, i.product_name) kind
     where i.tenant_id = p_tenant and i.job_id = p_job_id and (i.job_bike_id is null or i.job_bike_id = p_job_bike_id) and not (i.id = any (p_except))
       and coalesce(i.location_key, 'none') in ('none', p_side)
       and case p_key when 'pads:brakes' then kind.is_service and (kind.whole or kind.part = 'brakes')
                      when 'tube:tubes' then kind.is_service and kind.part = 'tires' or translate(lower(kind.path), 'áéíóúüñ', 'aeiouun') ~ '/ ruedas / neumaticos' end)
$$;

create or replace function public.quote_kind_applied_internal(p_items jsonb, p_kind text, p_added text[], p_chosen jsonb, p_removed text[] default '{}')
returns jsonb language sql immutable set search_path to 'pg_catalog', 'pg_temp' as $$
  with applied as (
    select n, case when item->>'source' <> 'sheet' then item else
             (item - 'out' - 'installed') || coalesce((
               select jsonb_build_object('service_product_id', w->'id', 'service_name', w->'name', 'sku', w->'sku', 'unit_price', w->'price', 'needs_quote', false)
                 from jsonb_array_elements(item->'works') w
                order by (w->>'id' = p_chosen#>>array[item->>'slot', 'service_id']) is true desc, w->'kinds' ? p_kind desc, (w->>'price')::numeric
                limit 1), '{}')
             || case when item->'kinds' ? p_kind or item->>'slot' = any (p_added) then '{}' else '{"out": true}' end::jsonb end as item
      from jsonb_array_elements(p_items) with ordinality x(item, n)
  )
  select coalesce(jsonb_agg(applied.item || coalesce(fitted.price, '{}') order by applied.n), '[]')
    from applied left join lateral (
      select jsonb_strip_nulls(jsonb_build_object('unit_price', (applied.item->>'part_price')::numeric + due.amount,
               'estimate', (applied.item->>'guess')::numeric + due.amount, 'installed', nullif(due.amount, 0))) as price
        from (select case when applied.item->>'key' in ('pads:brakes', 'tube:tubes') and exists (
                 -- Regular ese freno ya es ponerle las pastillas, y cambiar el neumático, la cámara: si se
                 -- hacen juntos.
                 select from applied other
                  where other.item->>'source' = 'sheet' and other.item->>'side' = applied.item->>'side'
                    and (other.item ? 'out') = (applied.item ? 'out') and not (other.item->>'slot' = any (p_removed))
                    and case applied.item->>'key'
                          when 'pads:brakes' then (other.item->>'service')::boolean and other.item->>'unit_price' is not null and other.item->>'part' = applied.item->>'part'
                          else other.item->>'key' = 'tire:tires' end)
               then 0 else coalesce((applied.item->>'install')::numeric, 0) end as amount) due
       where applied.item->>'source' = 'sheet' and not (applied.item->>'service')::boolean) fitted on true
$$;

do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.job_sheet_asks_internal(jsonb,boolean)', $a$      (22, 'dirt', 'cleaning', 'none', 'drivetrain', true, null, null, 'Transmisión', 'limpieza', array['chain_lubrication_status'])
$a$, $b$      (22, 'dirt', 'cleaning', 'none', 'drivetrain', true, null, null, 'Transmisión', 'limpieza', array['chain_lubrication_status']),
      (23, 'tube', 'tubes', 'front', 'front_wheel', false, '/ ruedas / camaras', '(\mcamara)', 'Cámara', 'camara', array['tube_condition']),
      (24, 'tube', 'tubes', 'rear', 'rear_wheel', false, '/ ruedas / camaras', '(\mcamara)', 'Cámara', 'camara', array['tube_condition'])
$b$),
    ('public.job_sheet_piece_reason_internal(text,jsonb)', $a$    when 'chain' then case when seen.chain >= 75$a$,
     $b$    when 'tube' then case when p_seen->>'tube_condition' = 'flat' then 'Pinchada' end
    when 'chain' then case when seen.chain >= 75$b$),
    ('public.finding_work_internal(text,jsonb,integer,boolean,boolean)', $a$    when 'wheel:truing' then
$a$, $b$    when 'tube:tubes' then
      need := 'vital';
    when 'wheel:truing' then
$b$),
    -- Un neumático pinchado ya se miró, aunque nadie diga cómo está la goma.
    ('public.quick_review_progress_internal(text,jsonb)',
     $a$select 'brake:brakes', a.side from public.job_sheet_asks_internal(p_sheet, null) a where a.key = 'pads:brakes' and a.reason is not null$a$,
     $b$select case a.key when 'pads:brakes' then 'brake:brakes' else 'tire:tires' end, a.side from public.job_sheet_asks_internal(p_sheet, null) a where a.key in ('pads:brakes', 'tube:tubes') and a.reason is not null$b$),
    ('public.quote_plan_internal(uuid,jsonb,jsonb,jsonb,text,integer,boolean)', $a$in ('tires', 'truing', 'hubs') then$a$, $b$in ('tires', 'tubes', 'truing', 'hubs') then$b$),
    ('public.quick_review_quote_internal(uuid,uuid,boolean,text[],text[],jsonb,text)',
     $a$case when item->>'key' = 'pads:brakes' and item ? 'install'
        and public.brake_serviced_internal(p_tenant,job.id,bike.id,item->>'side',$a$,
     $b$case when item->>'key' in ('pads:brakes','tube:tubes') and item ? 'install'
        and public.fitted_elsewhere_internal(p_tenant,job.id,bike.id,item->>'key',item->>'side',$b$),
    ('public.job_quote_works_internal(uuid,uuid,boolean)',
     $a$case when item->>'key' = 'pads:brakes' and (public.brake_serviced_internal(p_tenant, p_job_id, planned.id, item->>'side', '{}')
                                  or exists (select from found f where f.job_bike_id = planned.id and f.part = 'brakes' and f.side = item->>'side' and (f.item->>'service')::boolean and f.item ? 'works'))$a$,
     $b$case when item->>'key' in ('pads:brakes', 'tube:tubes') and (public.fitted_elsewhere_internal(p_tenant, p_job_id, planned.id, item->>'key', item->>'side', '{}')
                                  or exists (select from found f where f.job_bike_id = planned.id and f.side = item->>'side'
                                                and case item->>'key' when 'pads:brakes' then f.part = 'brakes' and (f.item->>'service')::boolean and f.item ? 'works' else f.part = 'tires' end))$b$),
    ('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', $a$not (found.key = 'pads:brakes' and not exists ($a$, $b$not (found.key in ('pads:brakes', 'tube:tubes') and not exists ($b$),
    ('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)',
     $a$as line(part text, whole boolean, service boolean, side text, gone boolean)
                    where line.service and not coalesce(line.gone, false)
                      and (line.whole or line.part = 'brakes' and coalesce(line.side, 'none') in ('none', wheel.side)))))$a$,
     $b$as line(part text, whole boolean, service boolean, side text, gone boolean, path text)
                    where not coalesce(line.gone, false) and coalesce(line.side, 'none') in ('none', wheel.side)
                      and case found.key when 'pads:brakes' then line.service and (line.whole or line.part = 'brakes')
                            else line.service and line.part = 'tires' or line.path ~ '/ ruedas / neumaticos' end)
                   and not (found.key = 'tube:tubes' and exists (select from found tire where tire.key = 'tire:tires' and tire.side in ('none', wheel.side)))))$b$),
    ('public.install_prices_v1()', $a$    (7, 'tire:tires', 'Neumático', '/ ruedas / neumaticos', false)
$a$, $b$    (7, 'tire:tires', 'Neumático', '/ ruedas / neumaticos', false),
    (8, 'tube:tubes', 'Cámara', '/ ruedas / camaras', false)
$b$),
    ('public.install_prices_v1()', $a$public.brake_serviced_internal(tenant.id, item.job_id, item.job_bike_id, coalesce(item.location_key, 'none'), '{}')$a$,
     $b$public.fitted_elsewhere_internal(tenant.id, item.job_id, item.job_bike_id, parts.key, coalesce(item.location_key, 'none'), '{}')$b$),
    ('public.set_install_price_v1(text,numeric)', $a$'shifter:shifting', 'tire:tires')$a$, $b$'shifter:shifting', 'tire:tires', 'tube:tubes')$b$),
    ('public.bike_findings_internal(jsonb,boolean)', $a$    (26, 'wheel_true', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'attention',$a$,
     $b$    (25, 'tube', 'wheels', 'tube', 'Cámara', 'tube_condition', 'flat', 'Pinchada', 2, '{tube}', null, false, false),
    (26, 'wheel_true', 'wheels', 'wheel', 'Rueda', 'rim_condition', 'attention',$b$),
    -- Sin orden, el campo que dice «Centrada» (la llanta o los rayos) salía al azar del plan de la consulta:
    -- con una fila más en la lista, una rueda ya centrada seguía «Descentrada» en la memoria de la bici.
    ('public.bike_findings_internal(jsonb,boolean)', $a$    select distinct on (problem.q) problem.ord, problem.q, problem.place, problem.piece, problem.label, problem.field from problem
$a$, $b$    (select distinct on (problem.q) problem.ord, problem.q, problem.place, problem.piece, problem.label, problem.field from problem order by problem.q, problem.field)
$b$),
    ('public.assistant_diagnosis_field_registry_internal_v1()', $a$    ('front_wheel','rim_condition',$a$,
     $b$    ('front_wheel','tube_condition','Cámara delantera','text','none','none','ok,flat',null,null),
    ('front_wheel','rim_condition',$b$),
    ('public.assistant_diagnosis_field_registry_internal_v1()', $a$    ('rear_wheel','rim_condition',$a$,
     $b$    ('rear_wheel','tube_condition','Cámara trasera','text','none','none','ok,flat',null,null),
    ('rear_wheel','rim_condition',$b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %: %', change.fn, left(change.anchor, 70);
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;

drop function public.brake_serviced_internal(uuid, uuid, uuid, text, uuid[]);

-- Una app anterior a la 1.8.0 guarda la hoja entera con los campos que conoce: al guardar cualquier otra
-- cosa del trabajo borraría «Pinchado», y con él la cámara del presupuesto. Se distingue porque manda
-- todos sus campos menos ése; la nueva lo manda siempre, aunque sea vacío.
create function public.keep_tube_condition_internal()
returns trigger language plpgsql set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  wheel text;
begin
  foreach wheel in array array['front_wheel', 'rear_wheel'] loop
    if old.diagnosis_sheet_data #>> array[wheel, 'tube_condition'] is not null
       and new.diagnosis_sheet_data->wheel ?& array['tire_condition', 'rim_condition', 'tubeless_status']
       and not new.diagnosis_sheet_data->wheel ? 'tube_condition' then
      new.diagnosis_sheet_data := jsonb_set(new.diagnosis_sheet_data, array[wheel, 'tube_condition'], old.diagnosis_sheet_data #> array[wheel, 'tube_condition']);
    end if;
  end loop;
  return new;
end
$$;
create trigger trg_mechanic_job_bikes_keep_tube before update of diagnosis_sheet_data on public.mechanic_job_bikes
  for each row when (old.diagnosis_sheet_data is distinct from new.diagnosis_sheet_data) execute function public.keep_tube_condition_internal();

revoke all on function public.fitted_elsewhere_internal(uuid, uuid, uuid, text, text, uuid[]), public.keep_tube_condition_internal() from public, anon, authenticated, service_role;

commit;
