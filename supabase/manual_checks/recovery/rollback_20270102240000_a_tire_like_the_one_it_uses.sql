-- Vuelve al estado anterior a 20270102240000.
begin;
set local lock_timeout = '4s';
CREATE OR REPLACE FUNCTION public.fit_by_union_internal(p_case jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  u jsonb;
  k text;
  made jsonb;
  known jsonb;
  facts jsonb;
  accepted jsonb;
  checks jsonb := '[]';
  said text;
  who text;
  sure integer;
  ask text;
  priority integer;
  best integer;
  part jsonb := p_case->'part';
  bike jsonb := p_case->'bike';
  side text := case when p_case->>'side' in ('front','rear') then p_case->>'side' end;
  position_fact jsonb := coalesce(part->'hub_package_position',part->'wheel_position',part->'brake_position');
begin
  -- Un lado pedido expresamente también es una interfaz. No se deduce del nombre comercial.
  if side in ('front','rear') and position_fact->>'v' in ('Delantera','Trasera','Delantero','Trasero')
     and (side = 'front') <> (position_fact->>'v' like 'Delanter%') then
    checks := checks || jsonb_build_object('check','side','fact','side','weight','stops','says','no',
      'certainty',public.fit_certainty_internal(position_fact->>'c'),'part',position_fact,
      'bike',jsonb_build_object('v',side,'s','request','c','verified'));
    ask := '¿Es para adelante o para atrás?';
    best := 0;
  end if;
  for u in select j from jsonb_array_elements(p_case->'unions') with ordinality t(j,n)
             where coalesce(j->>'family',p_case->>'family') = p_case->>'family'
               and j->>'is_active' is distinct from 'false'
             order by coalesce((j->>'place')::integer,n), n
  loop
    if part->'none' ? (u->>'field') or (side is not null and u->>'on_side' <> side) then continue; end if;
    k := u->>'fact';
    made := part->(u->>'field');
    facts := bike->k;
    if facts is null and k like '%{side}%' then
      facts := case when side in ('front','rear') then bike->replace(k,'{side}',side)
                    else public.fit_both_internal(bike->replace(k,'{side}','front'),bike->replace(k,'{side}','rear')) end;
    end if;
    known := case when facts is not null then public.fit_best_internal(facts) end;
    who := null;
    sure := null;
    if made->'v' is null or made->'v' in ('null','[]','""') then
      said := 'missing'; who := 'part';
    elsif known is null then
      said := 'missing'; who := 'bike';
    elsif known ? 'clash' then
      said := 'clash';
    else
      sure := least(public.fit_certainty_internal(made->>'c'),public.fit_certainty_internal(known->>'c'));
      accepted := public.fit_values_internal(made->'v',u->'reads');
      said := public.fit_compare_internal(accepted,known->'options',u->>'compares',coalesce((u->>'slack')::numeric,0));
      -- Traducir una etiqueta puede perder información. La coincidencia
      -- de la familia HG no certifica S frente a M, ni BB30 frente a PF30.
      if said = 'yes' and u->'confirm_detail' ? (known->>'v') and
          (known->>'field' is distinct from u->>'field' or known->'label' is distinct from made->'v') then
        said := 'maybe';
      end if;
      if said = 'no' and u->>'weight' is distinct from 'stops' then sure := least(sure,2); end if;
    end if;
    if side is null and u->>'on_side' is not null then
      -- No exigir a la vez los dos montajes de un adaptador reversible.
      if said in ('yes','no') then said := 'maybe'; end if;
      ask := '¿Es para adelante o para atrás?';
      best := 0;
    end if;
    checks := checks || jsonb_build_object('check',u->>'key','field',u->>'field','fact',k,
      'weight',u->>'weight','says',said,'who',who,'certainty',sure,
      'bike',coalesce(known->'clash',known - 'options'),'part',made,
      'why',u->>'says','solve',case when said <> 'yes' then u->>'solves' end);
    if said in ('clash','missing','maybe') or sure < 3 then
      priority := case u->>'weight' when 'stops' then 10 when 'limits' then 20 else 30 end
                + case when known is null or said = 'clash' then 0 when said in ('maybe','no') then 1
                       when known->>'c' <> 'verified' then 2 else 3 end;
      if (best is null or priority < best) and nullif(u->>'asks','') is not null then
        ask := u->>'asks'; best := priority;
      end if;
    end if;
  end loop;
  return public.fit_answer_internal('unions@1',checks,ask);
end $function$;
CREATE OR REPLACE FUNCTION public.fit_brief_internal(p_family text, p_rules jsonb, p_known jsonb, p_applied jsonb, p_brake text)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  u jsonb;
  k text;
  h jsonb;
  seen jsonb := '{}';
  missing jsonb := '[]';
  unconfirmed jsonb := '[]';
  phrase text;
  pieces text[] := '{}';
  question text;
  certainty integer := 3;
  disc boolean := p_known ?| array['{side}BrakePadShape','{side}RotorPadCompounds'];
  rim boolean := p_known ? '{side}RimPadStudType';
begin
  if p_family='brake_pad' and not disc and not rim then
    disc := coalesce(p_brake in ('mechanical_disc','hydraulic_disc'),false);
    rim := coalesce(p_brake = 'rim',false);
    if not disc and not rim and p_applied ? 'patin-fijacion' and p_applied ? 'pastilla-forma' then
      question := '¿Frena en el disco o en la llanta?';
    end if;
  end if;
  for u in select j from jsonb_array_elements(p_rules) j
            order by case j->>'weight' when 'stops' then 1 when 'limits' then 2 else 3 end,(j->>'place')::integer
  loop
    k := u->>'fact';
    -- No preguntar por un campo que ningún producto del grupo utiliza,
    -- ni por la fijación del patín si se está viendo un freno de disco.
    if u ? 'field' and not (p_applied ? (u->>'key')) then continue; end if;
    if p_family='brake_pad' and disc <> rim and (k='{side}RimPadStudType') <> rim then continue; end if;
    if seen ? k or missing ? k then continue; end if;
    h := public.fit_best_internal(p_known->k);
    if h is null and u->>'optional' = 'true' then continue; end if;
    if h is null then
      missing := missing || to_jsonb(k);
      question := coalesce(question,u->>'asks');
    else
      seen := seen || jsonb_build_object(k,h - 'options');
      certainty := least(certainty,public.fit_certainty_internal(h->>'c'));
      if h ? 'clash' or h->>'c' is distinct from 'verified' or jsonb_array_length(h->'options') > 1
         or (u->'confirm_detail' ? (h->>'v') and h->>'field' is distinct from u->>'field') then
        unconfirmed := unconfirmed || to_jsonb(k);
        question := coalesce(question,u->>'asks');
      end if;
      if k like '%TireWidthMm' and h->>'approximate' = 'true' and jsonb_array_length(h->'options') > 1 then
        select replace(trim_scale(min(v::numeric))::text,'.',',') || ' a ' ||
               replace(trim_scale(max(v::numeric))::text,'.',',') || ' mm' into phrase
          from jsonb_array_elements_text(h->'options') v;
      else
        phrase := public.fit_phrase_internal(k,h->'v',u->'reads');
      end if;
      if phrase is not null and not (phrase = any(pieces)) then pieces := array_append(pieces,phrase); end if;
    end if;
  end loop;
  if p_family = 'bottom_bracket' and jsonb_typeof(seen#>'{bbShellWidthMm,v}')='number'
     and jsonb_typeof(seen#>'{spindleLengthMm,v}')='number' then
    phrase := 'Motor ' || replace(trim_scale((seen#>>'{bbShellWidthMm,v}')::numeric)::text,'.',',') ||
      ' × ' || replace(trim_scale((seen#>>'{spindleLengthMm,v}')::numeric)::text,'.',',');
    phrase := concat_ws(', ',phrase,public.fit_phrase_internal('spindleInterface',seen#>'{spindleInterface,v}','{}'));
  else
    phrase := nullif(array_to_string(pieces[1:3],' · '),'');
  end if;
  if p_family = 'chain' and jsonb_typeof(seen#>'{rearCogCount,v}') = 'array' then
    question := '¿Cuántos piñones cuentas atrás?';
  elsif p_family = 'chain' and seen#>>'{rearCogCount,v}' in ('12','13','14') then
    missing := missing || '["drivetrainPlatform"]';
    question := coalesce(question,'¿Qué modelo de cadena o de cassette lleva?');
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'summary',coalesce(phrase,case when p_rules = '[]' then 'Sin regla de calce' else 'Por confirmar' end),
    'known',seen,'missing',missing,'unconfirmed',unconfirmed,'ask',question,
    'certainty',case when seen='{}' then 0 else certainty end));
end $function$;
CREATE OR REPLACE FUNCTION public.fit_told_internal(p_tenant_id uuid, p_told jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with sides(side) as (values ('front'), ('rear')),
  given as (
    select k.key, k.value from jsonb_each(case when jsonb_typeof(p_told -> 'facts') = 'object' then p_told -> 'facts' else '{}' end) k
  ), model as (
    select s.wheel_size, f.key, f.value -> 'v' as value
      from public.bike_model_sheets s join public.bike_models m on m.id = s.model_id and (m.tenant_id is null or m.tenant_id = p_tenant_id)
      cross join lateral jsonb_each(s.facts) f
     where s.model_id = (p_told ->> 'model_id')::uuid and f.value ? 'v'
       and (s.wheel_size = '' or nullif(p_told ->> 'wheel', '') is null
            or public.fit_wheel_sizes_internal(s.wheel_size) = public.fit_wheel_sizes_internal(p_told ->> 'wheel'))
  ), kind as (
    select coalesce((select value #>> '{}' from given where key = 'bikeType'), (select value #>> '{}' from model where key = 'bikeType' limit 1)) as bike_type
  ), everything as (
    -- {"rotorSizeMm": 160} vale para las dos ruedas; {"rearRotorSizeMm": 160}, sólo para la de atrás.
    select x.k, 0 as turn, jsonb_build_object('v', x.v, 's', 'told', 'c', 'declared') as fact
      from given g cross join lateral (
        select g.key as k, g.value as v where g.key <> 'drivetrainConfig' and public.bike_fact_valid_internal(g.key, g.value)
        union all
        select s.side || upper(left(g.key, 1)) || substr(g.key, 2), g.value from sides s
         where not public.bike_fact_valid_internal(g.key, g.value) and public.bike_fact_valid_internal(s.side || upper(left(g.key, 1)) || substr(g.key, 2), g.value)
        union all
        select c.k, to_jsonb(c.n) from (values ('rearCogCount', case when g.value #>> '{}' = 'singlespeed' then 1 else substring(g.value #>> '{}' from 'x([0-9]{1,2})$')::integer end),
            ('frontChainringCount', case when g.value #>> '{}' = 'singlespeed' then 1 else substring(g.value #>> '{}' from '^([1-3])x')::integer end)) c(k, n)
         where g.key = 'drivetrainConfig' and public.bike_fact_valid_internal(g.key, g.value)) x
    union all
    select s.side || case v.key when 'size' then 'WheelBsdMm' else 'TireWidthMm' end, 0, v.value
      from sides s cross join lateral jsonb_each(public.fit_tire_size_internal(p_told ->> 'tire', 'declared', 'told')) v
     where nullif(p_told ->> 'tire', '') is not null
    union all
    select s.side || 'WheelBsdMm', 1, jsonb_build_object('v', w.v, 's', 'told', 'c', 'declared')
      from sides s cross join lateral (select case when bike_type like 'mountain%' and z.sizes @> '[559]' then '559'::jsonb
                                                   when jsonb_array_length(z.sizes) = 1 then z.sizes -> 0 else z.sizes end as v
                                         from kind cross join (select public.fit_wheel_sizes_internal(p_told ->> 'wheel') as sizes) z) w
     where w.v is not null
    union all
    -- El mismo modelo en dos aros deja las dos medidas como posibles.
    select m.key, 3, jsonb_build_object('v', case when count(distinct m.value) = 1 then (array_agg(m.value))[1] else jsonb_agg(distinct m.value) end, 's', 'model', 'c', 'suggested')
      from model m
     where not exists (select from jsonb_array_elements(case when jsonb_typeof(m.value) = 'array' then m.value else jsonb_build_array(m.value) end) v
                        where not public.bike_fact_valid_internal(m.key, v))
     group by m.key
  )
  select coalesce(jsonb_object_agg(k, facts), '{}') from (
    select k, jsonb_agg(fact || jsonb_build_object('turn', turn) order by turn, fact) as facts from everything where fact ? 'v' group by k) x
$function$;
CREATE OR REPLACE FUNCTION public.bike_fit_board_v1(p_bike_id uuid DEFAULT NULL::uuid, p_family text DEFAULT NULL::text, p_told jsonb DEFAULT NULL::jsonb, p_products uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_board jsonb;
  v_told jsonb;
  v_models jsonb;
  v_bike jsonb;
  v_wrong text;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'bike_fit_forbidden';
  end if;
  if p_bike_id is null then
    if jsonb_typeof(p_told) is distinct from 'object' or not p_told ?| array['model', 'wheel', 'tire', 'facts'] then
      raise exception using errcode = '22023', message = 'bike_not_described';
    end if;
    select string_agg(k.key, ', ') into v_wrong from jsonb_each(case when jsonb_typeof(p_told -> 'facts') = 'object' then p_told -> 'facts' else '{}' end) k
     where k.key <> 'bikeType' and not public.bike_fact_valid_internal(k.key, k.value) and not public.bike_fact_valid_internal('rear' || upper(left(k.key, 1)) || substr(k.key, 2), k.value);
    if v_wrong is not null then raise exception using errcode = '22023', message = 'bike_fact_not_valid: ' || v_wrong; end if;
    select jsonb_agg(jsonb_build_object('model_id', m.model_id, 'name', m.name, 'sure', m.sure)) into v_models
      from public.bike_models_named_internal(v_tenant, p_told ->> 'model') m;
    v_told := p_told - 'model_id' || case when v_models #>> '{0,sure}' = 'true' then jsonb_build_object('model_id', v_models #>> '{0,model_id}') else '{}' end;
    select jsonb_strip_nulls(jsonb_build_object('model_id', v_told ->> 'model_id', 'name', case when v_told ? 'model_id' then v_models #>> '{0,name}' end,
             'could_be', case when not v_told ? 'model_id' then v_models end, 'wheels', (select jsonb_agg(s.wheel_size order by s.wheel_size) from public.bike_model_sheets s
               where s.model_id = (v_told ->> 'model_id')::uuid and s.wheel_size <> ''), 'versions', sheet.versions, 'ask', nullif(sheet.question, '')))
      into v_bike from (select 1) one left join public.bike_model_sheets sheet on sheet.model_id = (v_told ->> 'model_id')::uuid and sheet.wheel_size = '';
  end if;
  v_board := public.bike_fit_board_internal(v_tenant, p_bike_id, p_family, v_told, p_products);
  if v_board is null then raise exception using errcode = 'P0002', message = 'bike_not_found'; end if;
  return jsonb_build_object('bike_id', p_bike_id, 'family', p_family) || coalesce(jsonb_build_object('bike', v_bike), '{}') || jsonb_build_object('parts', coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'family', f ->> 'family', 'side', f ->> 'side', 'system', place.system,
             'name', coalesce((select w.says from (values ('rotor','Disco de freno'),('brake_pad','Pastillas o patines'),('front_derailleur','Desviador'),('chainring','Plato'),
                                 ('seatpost','Tija'),('seatpost_shim','Reductor de tija'),('control_cable','Piola'),('headset','Dirección'),('wheel','Rueda'),
                                 ('valve_small_part','Repuesto de válvula'),('brake_mount_adapter','Adaptador de freno'),('brake_shift_combined_control','Manilla con mando'),
                                 ('seat_clamp','Collarín'),('brake_fluid','Líquido de freno')) w(family, says) where w.family = f ->> 'family'), f ->> 'name'),
             'takes', nullif(nullif(f ->> 'summary', 'Por confirmar'), 'Sin regla de calce'), 'certainty', f -> 'certainty',
             'total', f -> 'total', 'matches', (f ->> 'fits')::integer + (f ->> 'conditional')::integer + (f ->> 'agree')::integer,
             'confirmed', f -> 'fits', 'in_stock', f -> 'in_stock', 'undecided', f -> 'pending',
             'missing', (select jsonb_agg(distinct public.fit_fact_label_internal(m #>> '{}')) from jsonb_array_elements(f -> 'missing') m),
             'ask', f ->> 'ask', 'not_worn', f -> 'not_worn',
             'products', case when p_family is not null or p_products is not null then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'product_id', p ->> 'product_id', 'name', p ->> 'name', 'sku', product.sku, 'price', p -> 'price', 'stock', p -> 'stock', 'used', p -> 'used',
                        'image_url', coalesce(nullif(product.image_url_optimized, ''), product.image_url),
                        'verdict', case when p -> 'hit' = 'true' then 'matches' when p #>> '{answer,verdict}' = 'unknown' and p #>> '{answer,agrees}' = 'false' then 'differs' else p #>> '{answer,verdict}' end,
                        'marks', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('label', coalesce(public.fit_fact_label_internal(
                                             coalesce(c ->> 'fact', case c ->> 'check' when 'size' then 'rearWheelBsdMm' when 'width' then 'rearTireWidthMm' when 'valve' then 'valveType'
                                               when 'stem' then 'rearMinValveLengthMm' when 'cogs' then 'rearCogCount' when 'cog_width' then 'chainWidthFamily' end)), c ->> 'check'),
                                             'says', c ->> 'says', 'who', c ->> 'who', 'solve', case when c ->> 'says' in ('no', 'with') then c ->> 'solve' end)))
                                    from jsonb_array_elements(p #> '{answer,checks}') c))) order by n)
                 from jsonb_array_elements(f -> 'products') with ordinality x(p, n)
                 join public.products product on product.id = (p ->> 'product_id')::uuid and product.tenant_id = v_tenant
                where p_products is not null or p #>> '{answer,verdict}' <> 'no' and p #>> '{answer,agrees}' is distinct from 'false') end))
             order by place.turn, place.n, f ->> 'side')
      from jsonb_array_elements(v_board -> 'families') f
      join (values ('wheels', 1, array['tube','tire','rim','spoke','hub','wheel','valve_small_part','pump']),
                   ('drivetrain', 2, array['chain','cassette','freewheel','rear_derailleur','front_derailleur','shifter','brake_shift_combined_control','chainring']),
                   ('bottom_bracket', 3, array['bottom_bracket','pedal']),
                   ('brakes', 4, array['brake_pad','rotor','brake_caliper','brake_mount_adapter','brake_lever','control_cable','brake_fluid','rim_brake']),
                   ('cockpit', 5, array['headset','fork','stem','handlebar','grip','seatpost','seat_clamp','seatpost_shim'])) s(system, turn, families) on true
      cross join lateral (select s.system, s.turn, array_position(s.families, f ->> 'family') as n) place
     where place.n is not null), '[]'::jsonb));
end $function$;
delete from public.fit_unions where family = 'tire' and key = 'neumatico-ancho';
alter table public.fit_unions drop column if exists if_known;
drop function if exists public.fit_origin_internal(jsonb);
commit;
