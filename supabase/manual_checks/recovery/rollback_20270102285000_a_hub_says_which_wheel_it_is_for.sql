-- Deshace 20270102285000_a_hub_says_which_wheel_it_is_for.
begin;
set local lock_timeout = '4s';

CREATE OR REPLACE FUNCTION public.fit_both_internal(p_front jsonb, p_rear jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  a jsonb := public.fit_best_internal(p_front);
  b jsonb := public.fit_best_internal(p_rear);
  grade integer;
  options jsonb;
begin
  if a is null and b is null then return null; end if;
  if a ? 'clash' then return p_front; elsif b ? 'clash' then return p_rear; end if;
  if a = b then return p_front; end if;
  grade := least(public.fit_certainty_internal(a->>'c'),public.fit_certainty_internal(b->>'c'));
  select jsonb_agg(distinct x order by x) into options
    from jsonb_array_elements(coalesce(a->'options','[]') || coalesce(b->'options','[]')) x;
  return jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
    'v',case when jsonb_array_length(options) = 1 then options->0 else options end,
    's','wheels','front',a - 'options','rear',b - 'options',
    'c',case grade when 3 then 'verified' when 2 then 'declared' else 'suggested' end)));
end $function$;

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
    if said = 'missing' and u->>'if_known' = 'true' then continue; end if;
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

update public.bike_norms set is_active = true where id = 'patin-herradura';

commit;
