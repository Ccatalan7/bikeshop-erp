-- ¿Calza la cadena? Y el examen, igual para cualquier familia (2026-12-22, R-170).
--
-- Contrato: BIKE_WORKSHOP_MASTER_SCHEMA.md §6. Sigue en silencio: no lo ve nadie y no detiene nada.
-- Medido antes de escribirlo: de 112 cadenas puestas en 400 días, 31 iban en bicis con los piñones
-- contados y las 31 calzan; 42 iban con el piñón nuevo en el mismo trabajo.
--
-- Agregar una familia son tres piezas: qué sabe la bici (`fit_bike_internal`), qué dice la ficha
-- (`fit_parts_internal`) y cómo se comparan (`fit_judge_internal`).
--
-- Ver supabase/tests/does_it_fit.sql.
begin;
set local lock_timeout = '5s';

-- La pieza que llevará la bici en un lugar al terminar un trabajo: la nueva o, si no se cambia, la
-- que tenía a esa fecha. Una línea de General no es de ninguna bici.
create function public.fit_carried_internal(p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamptz, p_slot text, p_side text)
returns table(facts jsonb, fresh boolean) language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with incoming as (
    select i.product_id
      from public.bike_jobs_internal(p_tenant_id, array[p_bike_id]) job
      join public.mechanic_job_items i
        on i.job_id = job.job_id and i.tenant_id = p_tenant_id and i.job_bike_id is not distinct from job.job_bike_id
      join public.product_spec_bindings_internal_v1 b on b.product_id = i.product_id and b.tenant_id = i.tenant_id
      cross join lateral public.bike_part_of_family_internal(b.technical_family) part
     where job.job_id = p_job_id and part.slot_key = p_slot
       and (p_side is null or i.location_key is null or i.location_key not in ('front', 'rear') or i.location_key = p_side)
  ), stays as (
    select part.product_id from public.bike_parts_internal(p_tenant_id, array[p_bike_id]) part
     where part.slot_key = p_slot and part.put_at < p_at and (part.gone_at is null or part.gone_at >= p_at)
       and (p_side is null or part.system_key not in ('front_wheel', 'rear_wheel') or part.system_key = p_side || '_wheel')
       and not exists (select from incoming)
  )
  select f.facts, exists (select from incoming)
    from public.product_fit_facts_internal(p_tenant_id, array(select product_id from incoming union select product_id from stays)) f
$$;

-- La de antes, con la pieza nueva o puesta pedida a `fit_carried_internal`.
create or replace function public.fit_wheel_internal(p_tenant_id uuid, p_bike_id uuid, p_side text, p_job_id uuid, p_at timestamptz)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with tires as (
    select facts, fresh from public.fit_carried_internal(p_tenant_id, p_bike_id, p_job_id, p_at, 'tire', p_side)
  ), sheet as (
    select p.technical_profile as sheet from public.bike_profiles p where p.tenant_id = p_tenant_id and p.bike_id = p_bike_id
  ), said as (
    -- El neumático nuevo o el puesto, por su ficha.
    select 1 as turn, 'size' as what, facts->'bead_seat_diameter_mm' as fact from tires where facts ? 'bead_seat_diameter_mm'
    union all
    select 1, k.key, k.value from tires cross join lateral jsonb_each(public.fit_tire_size_internal(
      facts#>>'{tire_etrto,v}', facts#>>'{tire_etrto,c}', facts#>>'{tire_etrto,s}')) k where facts ? 'tire_etrto'
    union all
    select 1, 'width', facts->'tire_width_mm' || '{"approximate": true}' from tires where facts ? 'tire_width_mm' and not facts ? 'tire_etrto'
    union all
    -- El diámetro de esa rueda en la ficha de la bici.
    select 2, 'size', jsonb_build_object('v', (sheet#>>array['values', side || 'WheelBsdMm'])::numeric, 's', sheet#>>array['sources', side || 'WheelBsdMm'],
             'c', case when sheet#>>array['confirmed', side || 'WheelBsdMm'] = 'true' then 'verified' else 'declared' end)
      from sheet cross join (values ('front'), ('rear')) sides(side)
     where (p_side is null or side = p_side) and sheet#>>array['values', side || 'WheelBsdMm'] ~ '^\d+(\.\d+)?$'
    union all
    -- El neumático que se leyó en la foto o que dice la ficha de fábrica, si no se le puso otro.
    select 3, k.key, k.value from sheet cross join lateral jsonb_each(public.fit_tire_size_internal(
      sheet#>>'{photoObservations,tires}', case when sheet->'confirmedObservations' ? 'tires' then 'verified' else 'suggested' end, 'photo')) k
     where sheet#>>'{photoObservations,tires}' is not null and not exists (select from tires)
    union all
    select 4, 'size', jsonb_build_object('v', public.fit_wheel_sizes_internal(k.wheel_size), 'c', 'suggested', 's', 'wheel_size', 'raw', k.wheel_size)
      from public.bikes k where k.tenant_id = p_tenant_id and k.id = p_bike_id and public.fit_wheel_sizes_internal(k.wheel_size) is not null
    union all
    -- La válvula que usa hoy dice qué agujero tiene la llanta, sin haberlo medido.
    select 2, 'valve', jsonb_build_object('v', sheet#>'{values,valveType}', 's', sheet#>>'{sources,valveType}', 'c', 'declared')
      from sheet where sheet#>>'{values,valveType}' in ('presta', 'schrader', 'dunlop')
  )
  select jsonb_build_object('side', p_side) || coalesce((
    select jsonb_object_agg(what, facts) from (
      select what, jsonb_agg(fact order by turn) as facts from said
       -- Con un neumático nuevo, lo que se sabía de la rueda ya no la describe.
       where what = 'valve' or turn = 1 or not exists (select from tires where fresh)
       group by what) by_kind), '{}')
$$;

-- La transmisión de una bici, para una cadena: cuántos piñones hay atrás y de qué ancho.
create function public.fit_drive_internal(p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamptz)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with cogs as (
    select facts, fresh from public.fit_carried_internal(p_tenant_id, p_bike_id, p_job_id, p_at, 'cassette', null)
  ), sheet as (
    select p.technical_profile as sheet, p.technical_profile#>>'{values,drivetrainConfig}' as config
      from public.bike_profiles p where p.tenant_id = p_tenant_id and p.bike_id = p_bike_id
  ), said as (
    select 1 as turn, 'rear' as what, facts->'drivetrain_speeds' || jsonb_build_object('v', (facts#>>'{drivetrain_speeds,v,0}')::numeric) as fact
      from cogs where facts#>>'{drivetrain_speeds,v}' ~ '^\["\d+"\]$'
    union all
    select 1, 'cog_width', facts->'chain_width_family' from cogs where facts ? 'chain_width_family'
    union all
    -- «3x7» son 7 atrás; 21 son las marchas. La cuenta una persona.
    select 2, 'rear', jsonb_build_object('v', case when config = 'singlespeed' then 1 else substring(config from 'x(\d+)$')::numeric end,
             'raw', config, 's', sheet#>>'{sources,drivetrainConfig}',
             'c', case when sheet#>>'{confirmed,drivetrainConfig}' = 'true' then 'verified' else 'declared' end)
      from sheet where config = 'singlespeed' or config ~ '^\d+x\d+$'
  )
  select coalesce(jsonb_object_agg(what, facts), '{}') from (
    select what, jsonb_agg(fact order by turn) as facts from said
     where turn = 1 or not exists (select from cogs where fresh)
     group by what) by_kind
$$;

-- La de antes. En cada comparación, el lado de la bici se llama `bike` en todas las familias.
create or replace function public.fit_tube_internal(p_case jsonb)
returns jsonb language plpgsql immutable set search_path = pg_catalog, public, pg_temp as $$
declare
  size jsonb := public.fit_best_internal(p_case#>'{wheel,size}');
  width jsonb := public.fit_best_internal(p_case#>'{wheel,width}');
  hole jsonb := public.fit_best_internal(p_case#>'{wheel,valve}');
  shortest jsonb := public.fit_best_internal(p_case#>'{wheel,stem}');
  valve jsonb := public.fit_best_internal(p_case#>'{part,valve}');
  stem jsonb := public.fit_best_internal(p_case#>'{part,stem}');
  made jsonb := p_case#>'{part,rows}';
  -- Una medida pasada de pulgadas no rechaza por décimas.
  slack numeric := case when coalesce((width->>'approximate')::boolean, false) then 1 else 0 end;
  stretches constant numeric := 5;
  folds constant numeric := 3;
  checks jsonb := '[]';
  covers integer;
  close integer;
  said text;
  sure integer;  -- lo menos seguro de los dos lados
  ask text;
begin
  -- El diámetro y el ancho salen de una misma fila: mezclar el menor de una con el mayor de otra
  -- fue un error del motor anterior.
  if jsonb_typeof(made->'v') is distinct from 'array' or jsonb_array_length(made->'v') = 0 then
    checks := checks || jsonb_build_object('check', 'size', 'says', 'missing', 'who', 'part');
  elsif size is null then
    checks := checks || jsonb_build_object('check', 'size', 'says', 'missing', 'who', 'bike');
    ask := 'tire_size';
  elsif size ? 'clash' then
    checks := checks || jsonb_build_object('check', 'size', 'says', 'clash', 'bike', size->'clash');
    ask := 'tire_size';
  else
    sure := least(public.fit_certainty_internal(size->>'c'), public.fit_certainty_internal(made->>'c'));
    select count(*) filter (where rows.bsds @> array[bsd]),
           count(*) filter (where rows.bsds @> array[bsd] or bsd in (622, 630) and rows.bsds && array[622, 630]::numeric[])
      into covers, close
      from (select (option#>>'{}')::numeric as bsd from jsonb_array_elements(size->'options') option) options,
           (select array_agg((r->>'bsd')::numeric) as bsds from jsonb_array_elements(made->'v') r) rows;
    said := case when covers = jsonb_array_length(size->'options') then 'yes' when close = 0 then 'no' else 'maybe' end;
    checks := checks || jsonb_build_object('check', 'size', 'says', said, 'certainty', sure, 'bike', size - 'options',
      'part', (select jsonb_agg(distinct r->'bsd') from jsonb_array_elements(made->'v') r));
    if said <> 'yes' or sure < 3 then ask := 'tire_size'; end if;

    if said <> 'no' then
      if width is null then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'missing', 'who', 'bike');
        ask := 'tire_size';
      elsif width ? 'clash' then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'clash', 'bike', width->'clash');
        ask := 'tire_size';
      else
        sure := least(public.fit_certainty_internal(width->>'c'), public.fit_certainty_internal(made->>'c'));
        select case when bool_or(over <= slack and under <= slack) then 'yes'
                    when bool_or(over <= stretches and under <= folds) then 'maybe' else 'no' end into said
          from (select (width->>'v')::numeric - (r->>'hi')::numeric as over, (r->>'lo')::numeric - (width->>'v')::numeric as under
                  from jsonb_array_elements(made->'v') r
                 where exists (select from jsonb_array_elements(size->'options') option
                                where r->>'bsd' = option#>>'{}' or (r->>'bsd' in ('622', '630') and option#>>'{}' in ('622', '630')))) fits;
        checks := checks || jsonb_build_object('check', 'width', 'says', said, 'certainty', sure, 'bike', width - 'options',
          'part', (select jsonb_agg(jsonb_build_array(r->'bsd', r->'lo', r->'hi')) from jsonb_array_elements(made->'v') r));
        if sure < 3 then ask := coalesce(ask, 'tire_size'); end if;
      end if;
    end if;
  end if;

  if valve is null then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'missing', 'who', 'part');
  elsif hole is null then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'missing', 'who', 'bike');
    ask := coalesce(ask, 'valve');
  elsif valve ? 'clash' or hole ? 'clash' then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'clash');
    ask := coalesce(ask, 'valve');
  else
    sure := least(public.fit_certainty_internal(hole->>'c'), public.fit_certainty_internal(valve->>'c'));
    -- La auto y la inglesa ocupan el mismo agujero. Una fina entra ahí con su reductor; al revés no
    -- pasa sin agrandar la llanta.
    said := case when (hole->>'v' = 'presta') = (valve->>'v' = 'presta') then 'yes'
                 when valve->>'v' = 'presta' then 'with' else 'no' end;
    checks := checks || jsonb_strip_nulls(jsonb_build_object('check', 'valve', 'says', said, 'certainty', sure,
      'bike', hole - 'options', 'part', valve - 'options', 'needs', case said when 'with' then 'valve_reducer' end));
    if sure < 3 then ask := coalesce(ask, 'valve'); end if;
  end if;

  if shortest is not null and stem is not null and not (shortest ? 'clash') and not (stem ? 'clash') then
    sure := least(public.fit_certainty_internal(shortest->>'c'), public.fit_certainty_internal(stem->>'c'));
    checks := checks || jsonb_build_object('check', 'stem', 'certainty', sure, 'bike', shortest - 'options', 'part', stem - 'options',
      'says', case when (stem->>'v')::numeric >= (shortest->>'v')::numeric then 'yes' else 'no' end);
    if sure < 3 then ask := coalesce(ask, 'stem'); end if;
  end if;

  return public.fit_answer_internal('tube@1', checks, ask);
end;
$$;

-- La respuesta para una cadena:
--   drive: {"rear": [piñones atrás], "cog_width": [«1/8» o «3/32», si es de un piñón]}
--   part:  {"speeds": {"v": [6, 7, 8], "c"}}
--
-- De 4 a 8 piñones la cadena es la misma, 3/32 y unos 7 mm por fuera (Sheldon Brown, glosario; Park
-- Tool, «Chain Compatibility»). Una un paso más angosta casi nunca da problemas, aunque cambie menos
-- suave; una más ancha no entra entre los piñones. Con uno solo, una de 1/8 anda en cualquiera, y en
-- un piñón de 1/8 sólo entra una de 1/8 (Sheldon Brown, «6-speed … 11-speed?»).
create function public.fit_chain_internal(p_case jsonb)
returns jsonb language plpgsql immutable set search_path = pg_catalog, public, pg_temp as $$
declare
  rear jsonb := public.fit_best_internal(p_case#>'{drive,rear}');
  cog jsonb := public.fit_best_internal(p_case#>'{drive,cog_width}');
  made jsonb := p_case#>'{part,speeds}';
  behind numeric;  -- como los distingue una cadena: 1, 8, 9, 10…
  widest numeric;
  narrowest numeric;
  same boolean;
  said text;
  sure integer;
  ask text;
  checks jsonb := '[]';
begin
  if jsonb_typeof(made->'v') is distinct from 'array' or jsonb_array_length(made->'v') = 0 then
    checks := checks || jsonb_build_object('check', 'cogs', 'says', 'missing', 'who', 'part');
  elsif rear is null then
    checks := checks || jsonb_build_object('check', 'cogs', 'says', 'missing', 'who', 'bike');
    ask := 'rear_cogs';
  elsif rear ? 'clash' then
    checks := checks || jsonb_build_object('check', 'cogs', 'says', 'clash', 'bike', rear->'clash');
    ask := 'rear_cogs';
  else
    behind := (rear->>'v')::numeric;
    if behind between 4 and 8 then behind := 8; end if;
    select min(k), max(k), bool_or(k = behind) into widest, narrowest, same
      from (select case when n between 4 and 8 then 8 else n end as k
              from (select (x#>>'{}')::numeric as n from jsonb_array_elements(made->'v') x) speeds) kinds;
    sure := least(public.fit_certainty_internal(rear->>'c'), public.fit_certainty_internal(made->>'c'));
    if behind = 1 and not same and cog->>'v' in ('1/8', '3/32') then
      sure := least(sure, public.fit_certainty_internal(cog->>'c'));
      said := case when cog->>'v' = '1/8' then 'no' when widest = 8 then 'yes' else 'maybe' end;
    else
      said := case when same then 'yes' when behind < 4 or narrowest > behind then 'maybe' else 'no' end;
    end if;
    checks := checks || jsonb_build_object('check', 'cogs', 'says', said, 'certainty', sure, 'bike', rear - 'options', 'part', made);
    if said = 'maybe' and behind = 1 then ask := 'cog_width';
    elsif sure < 3 then ask := 'rear_cogs'; end if;
    -- Con 12, la cantidad no alcanza: Eagle, T-Type, Flattop e Hyperglide+ no se cruzan. Ni las
    -- cadenas ni las bicis lo tienen anotado todavía.
    if said <> 'no' and behind >= 12 then
      checks := checks || jsonb_build_object('check', 'platform', 'says', 'missing', 'who', 'bike');
      ask := 'drivetrain_platform';
    end if;
  end if;
  return public.fit_answer_internal('chain@1', checks, ask);
end;
$$;

create or replace function public.fit_judge_internal(p_case jsonb)
returns jsonb language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  select case p_case->>'family' when 'tube' then public.fit_tube_internal(p_case) when 'chain' then public.fit_chain_internal(p_case) end
$$;

-- Lo que se sabe de una bici para elegir una pieza de esa familia.
create function public.fit_bike_internal(p_tenant_id uuid, p_family text, p_bike_id uuid, p_side text, p_job_id uuid, p_at timestamptz)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select case p_family
    when 'tube' then jsonb_build_object('wheel', public.fit_wheel_internal(p_tenant_id, p_bike_id, p_side, p_job_id, p_at))
    when 'chain' then jsonb_build_object('drive', public.fit_drive_internal(p_tenant_id, p_bike_id, p_job_id, p_at)) end
$$;

-- Lo que dice la ficha de unos productos de esa familia.
create function public.fit_parts_internal(p_tenant_id uuid, p_family text, p_product_ids uuid[])
returns table(product_id uuid, part jsonb) language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select t.product_id, t.part from public.fit_tubes_internal(p_tenant_id, case when p_family = 'tube' then p_product_ids end) t
  union all
  select f.product_id, jsonb_strip_nulls(jsonb_build_object('speeds', f.facts->'chain_speeds'))
    from public.product_fit_facts_internal(p_tenant_id, case when p_family = 'chain' then p_product_ids end) f
$$;

drop function public.fit_tube_exam_internal(uuid, timestamptz);
-- El examen: cada pieza que se puso, juzgada como si se fuera a elegir, contra todas las de su
-- familia que están a la venta. `better` son las que el cálculo habría puesto antes; `alike`, las que
-- no supo distinguir de ella.
create function public.fit_exam_internal(p_tenant_id uuid, p_family text, p_since timestamptz)
returns table(job_number text, line_id uuid, product_id uuid, answer jsonb, better integer, alike integer, against integer)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with chosen as (
    select j.job_number, i.id, i.product_id, coalesce(j.arrival_date, j.created_at) as at,
           public.fit_bike_internal(p_tenant_id, p_family, coalesce(jb.bike_id, j.bike_id),
             case when i.location_key in ('front', 'rear') then i.location_key end, j.id, coalesce(j.arrival_date, j.created_at)) as bike
      from public.mechanic_job_items i
      join public.mechanic_jobs j on j.id = i.job_id and j.tenant_id = i.tenant_id
      join public.product_spec_bindings_internal_v1 b on b.product_id = i.product_id and b.tenant_id = i.tenant_id and b.technical_family = p_family
      left join public.mechanic_job_bikes jb on jb.id = i.job_bike_id and jb.tenant_id = i.tenant_id
     where i.tenant_id = p_tenant_id and j.deleted_at is null and j.status in ('FINALIZADO', 'ENTREGADO')
       and coalesce(j.arrival_date, j.created_at) >= p_since
       -- Una línea de General no es de ninguna bici.
       and coalesce(jb.bike_id, case when not exists (select from public.mechanic_job_bikes own where own.job_id = j.id) then j.bike_id end) is not null
  ), parts as (
    select t.product_id, t.part from public.fit_parts_internal(p_tenant_id, p_family, array(
      select b.product_id from public.product_spec_bindings_internal_v1 b join public.products p on p.id = b.product_id and p.tenant_id = b.tenant_id
       where b.tenant_id = p_tenant_id and b.technical_family = p_family and p.is_active
      union select c.product_id from chosen c)) t
  ), bikes as (
    select distinct bike from chosen
  ), judged as (
    select k.bike, t.product_id, public.fit_judge_internal(k.bike || jsonb_build_object('family', p_family, 'part', t.part)) as answer
      from bikes k cross join parts t
  ), scored as (
    select *, case answer->>'agrees' when 'true' then 100 when 'false' then -100 else 0 end
              + (select count(*) from jsonb_array_elements(answer->'checks') x where x->>'says' in ('yes', 'with')) as score
      from judged
  )
  select c.job_number, c.id, c.product_id, mine.answer,
         (select count(*)::integer from scored s where s.bike = c.bike and s.score > mine.score),
         (select count(*)::integer from scored s where s.bike = c.bike and s.score = mine.score and s.product_id <> c.product_id),
         (select count(*)::integer from scored s where s.bike = c.bike) - 1
    from chosen c join scored mine on mine.bike = c.bike and mine.product_id = c.product_id
   order by c.at desc
$$;

revoke all on function public.fit_carried_internal(uuid, uuid, uuid, timestamptz, text, text), public.fit_drive_internal(uuid, uuid, uuid, timestamptz),
  public.fit_chain_internal(jsonb), public.fit_bike_internal(uuid, text, uuid, text, uuid, timestamptz), public.fit_parts_internal(uuid, text, uuid[]),
  public.fit_exam_internal(uuid, text, timestamptz) from public, anon, authenticated, service_role;

commit;
