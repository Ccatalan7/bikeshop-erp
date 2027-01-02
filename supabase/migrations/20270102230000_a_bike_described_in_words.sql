-- Qué le sirve a una bici que no está en el ERP: por su modelo, su aro o lo que cuenta quien pregunta.
--
-- La cuenta es la misma del tablero de una bici registrada. Cambia de dónde salen los datos: lo que la persona dice
-- (aro, medida del neumático, platos y piñones, válvula, freno) y lo que dice la ficha del modelo. También se puede
-- preguntar por repuestos puntuales: si van, con qué condición o por qué no.
begin;
set local lock_timeout = '4s';

create function pg_temp.patch_function(p_function regprocedure, p_pairs jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  pair jsonb;
begin
  for pair in select value from jsonb_array_elements(p_pairs) loop
    if (length(v_source) - length(replace(v_source, pair ->> 0, ''))) / nullif(length(pair ->> 0), 0) is distinct from 1 then
      raise exception 'No está una sola vez en %: %', p_function, left(pair ->> 0, 120);
    end if;
    v_source := replace(v_source, pair ->> 0, pair ->> 1);
  end loop;
  execute v_source;
end $$;

-- 1. Qué modelo es «trek marlin 5 2022» ---------------------------------------------------------
create function public.bike_models_named_internal(p_tenant_id uuid, p_name text)
returns table (model_id uuid, name text, sure boolean)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with told as (select public.bike_name_key_internal(p_name) as key),
  models as materialized (
    select m.id, b.name || ' ' || m.name as full_name, public.bike_name_key_internal(b.name) as brand,
           public.bike_name_key_internal(b.name || m.name) as whole, public.bike_name_key_internal(m.name) as own,
           (select count(*) from public.bike_model_sheets s where s.model_id = m.id) as sheets
      from public.bike_models m join public.bike_brands b on b.id = m.brand_id
     where coalesce(m.is_active, true) and (m.tenant_id is null or m.tenant_id = p_tenant_id) and (b.tenant_id is null or b.tenant_id = p_tenant_id)
  ), close as (
    select m.*, case when m.whole = t.key then 0 when m.own = t.key then 1
                     when starts_with(t.key, m.whole) then 2
                     when length(m.own) >= 4 and position(m.own in t.key) > 0 and (position(m.brand in t.key) > 0 or not exists (
                       select from models o where position(o.brand in t.key) > 0)) then 3
                     when length(t.key) >= 3 and starts_with(m.whole, t.key) then 4
                     when length(t.key) >= 4 and position(t.key in m.own) > 0 then 5 end as place
      from models m cross join told t where t.key <> '' and m.own <> '' and m.brand <> ''
  ), best as (
    -- «Marlin 5» gana a «Marlin»: el nombre más largo que está entero en lo que se dijo.
    select distinct on (whole) c.*, rank() over (order by place, case when place in (2, 3) then -length(own) else 0 end) as r
      from close c where place is not null order by whole, sheets desc, id
  )
  -- «Scott Aspect 950» no es «Scott Aspect»: un número que sobra, si no es el año ni el aro, es otra versión.
  select id, full_name, place <= 3 and r = 1 and (select count(*) from best o where o.r = 1) = 1
         and regexp_replace(replace((select key from told), case when place in (1, 3) then own else whole end, ' '), '(19|20)[0-9]{2}|aro ?[0-9]{2,3}|(?<![0-9])(20|24|26|27|275|29|700)(?![0-9])', '', 'g') !~ '[0-9]'
    from best where r = 1 or not exists (select from best o where o.r = 1 and o.place <= 3)
   order by r, sheets desc, full_name limit 8
$$;

-- 2. Lo que se sabe de una bici descrita, con la misma forma que lo de una registrada ------------------------
create function public.fit_told_internal(p_tenant_id uuid, p_told jsonb)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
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
$$;

-- 3. El mismo tablero, también para una bici descrita o para unos repuestos ------------------------------------
select pg_temp.patch_function('public.fit_load_internal(uuid,uuid,uuid,timestamptz,boolean)'::regprocedure, jsonb_build_array(jsonb_build_array(
  'and exists (select from public.bikes k where k.tenant_id = p_tenant_id and k.id = p_bike_id)',
  'and (p_bike_id is null and p_catalog or exists (select from public.bikes k where k.tenant_id = p_tenant_id and k.id = p_bike_id))')));

do $one$
declare
  v_source text := pg_get_functiondef('public.bike_fit_board_internal(uuid,uuid,text)'::regprocedure);
  pair jsonb;
begin
  for pair in select value from jsonb_array_elements(jsonb_build_array(
    jsonb_build_array('p_family text DEFAULT NULL::text)', 'p_family text DEFAULT NULL::text, p_told jsonb DEFAULT NULL::jsonb, p_products uuid[] DEFAULT NULL::uuid[])'),
    jsonb_build_array($old$    select public.fit_sources_internal(p_tenant_id,p_bike_id,null,now(),
            jsonb_agg(w || jsonb_build_object('f',l.facts))) as data
      from loaded l cross join lateral jsonb_array_elements(l.worn) w
$old$, $new$    select case when p_bike_id is null then public.fit_told_internal(p_tenant_id,p_told) else
             public.fit_sources_internal(p_tenant_id,p_bike_id,null,now(),
              (select jsonb_agg(w || jsonb_build_object('f',l.facts)) from loaded l cross join lateral jsonb_array_elements(l.worn) w)) end as data
$new$),
    jsonb_build_array($old$     where l.for_sale
  ), worn_not(family)$old$, $new$     where l.for_sale and (p_products is null or l.product_id = any (p_products))
  ), worn_not(family)$new$),
    jsonb_build_array('from sales where family not in (select family from worn_not) group by family',
                      'from sales where p_products is not null or family not in (select family from worn_not) group by family'),
    jsonb_build_array('filter(where n <= case when p_family is null then 6 else 60 end) as products',
                      'filter(where n <= case when p_family is null and p_products is null then 6 else 60 end) as products'),
    jsonb_build_array($old$'no',a.rejected,'reasons'$old$, $new$'no',a.rejected,'not_worn',case when a.family in (select family from worn_not) then true end,'reasons'$new$),
    jsonb_build_array($old$  select jsonb_build_object('bike_id',b.id,'families',$old$, $new$  select jsonb_build_object('bike_id',p_bike_id,'families',$new$),
    jsonb_build_array($old$    from public.bikes b where b.tenant_id=p_tenant_id and b.id=p_bike_id$old$,
                      $new$   where p_bike_id is null and p_told is not null or exists (select from public.bikes b where b.tenant_id=p_tenant_id and b.id=p_bike_id)$new$))) loop
    if (length(v_source) - length(replace(v_source, pair ->> 0, ''))) / nullif(length(pair ->> 0), 0) is distinct from 1 then
      raise exception 'No está una sola vez en el tablero: %', left(pair ->> 0, 100);
    end if;
    v_source := replace(v_source, pair ->> 0, pair ->> 1);
  end loop;
  drop function public.bike_fit_board_internal(uuid, uuid, text);
  execute v_source;
end $one$;
revoke all on function public.bike_fit_board_internal(uuid, uuid, text, jsonb, uuid[]), public.fit_told_internal(uuid, jsonb),
  public.bike_models_named_internal(uuid, text) from public, anon, authenticated;

-- 4. Lo que lee el equipo y el asistente ---------------------------------------------------------------------
do $read$
declare
  v_source text := pg_get_functiondef('public.bike_fit_board_v1(uuid,text)'::regprocedure);
  pair jsonb;
begin
  for pair in select value from jsonb_array_elements(jsonb_build_array(
    jsonb_build_array('public.bike_fit_board_v1(p_bike_id uuid, p_family text DEFAULT NULL::text)',
                      'public.bike_fit_board_v1(p_bike_id uuid DEFAULT NULL::uuid, p_family text DEFAULT NULL::text, p_told jsonb DEFAULT NULL::jsonb, p_products uuid[] DEFAULT NULL::uuid[])'),
    jsonb_build_array($old$  v_board jsonb;
$old$, $new$  v_board jsonb;
  v_told jsonb;
  v_models jsonb;
  v_bike jsonb;
  v_wrong text;
$new$),
    jsonb_build_array($old$  v_board := public.bike_fit_board_internal(v_tenant, p_bike_id, p_family);
$old$, $new$  if p_bike_id is null then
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
$new$),
    jsonb_build_array($old$jsonb_build_object('bike_id', p_bike_id, 'family', p_family, 'parts',$old$, $new$jsonb_build_object('bike_id', p_bike_id, 'family', p_family) || coalesce(jsonb_build_object('bike', v_bike), '{}') || jsonb_build_object('parts',$new$),
    jsonb_build_array($old$'ask', f ->> 'ask',$old$, $new$'ask', f ->> 'ask', 'not_worn', f -> 'not_worn',$new$),
    jsonb_build_array($old$case when p -> 'hit' = 'true' then 'matches' else$old$, $new$case when p -> 'hit' = 'true' then 'matches' when p #>> '{answer,verdict}' = 'unknown' and p #>> '{answer,agrees}' = 'false' then 'differs' else$new$),
    jsonb_build_array('case when p_family is not null then (', 'case when p_family is not null or p_products is not null then ('),
    jsonb_build_array($old$where p #>> '{answer,verdict}' <> 'no' and p #>> '{answer,agrees}' is distinct from 'false')$old$,
                      $new$where p_products is not null or p #>> '{answer,verdict}' <> 'no' and p #>> '{answer,agrees}' is distinct from 'false')$new$))) loop
    if (length(v_source) - length(replace(v_source, pair ->> 0, ''))) / nullif(length(pair ->> 0), 0) is distinct from 1 then
      raise exception 'No está una sola vez en la lectura: %', left(pair ->> 0, 100);
    end if;
    v_source := replace(v_source, pair ->> 0, pair ->> 1);
  end loop;
  drop function public.bike_fit_board_v1(uuid, text);
  execute v_source;
end $read$;
revoke all on function public.bike_fit_board_v1(uuid, text, jsonb, uuid[]) from public, anon;
grant execute on function public.bike_fit_board_v1(uuid, text, jsonb, uuid[]) to authenticated;
comment on function public.bike_fit_board_v1(uuid, text, jsonb, uuid[]) is
  'Qué repuestos le sirven a una bici registrada o descrita (modelo, aro, neumático, datos): por pieza, qué lleva, cuántos coinciden, cuántos hay y qué falta saber. Con p_family o p_products, también los productos.';

commit;
