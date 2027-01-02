-- Vuelve el cálculo de compatibilidad a como estaba antes de 20270102200000_where_two_parts_meet.
-- Nada de lo que escribe una persona vive aquí: la tabla de uniones es un catálogo y sale entera.
begin;
set local lock_timeout = '4s';
drop function if exists
  public.fit_values_internal(jsonb, jsonb),
  public.fit_compare_internal(jsonb, jsonb, text, numeric),
  public.fit_both_internal(jsonb, jsonb),
  public.fit_by_union_internal(jsonb),
  public.fit_part_internal(text, jsonb, jsonb),
  public.fit_load_internal(uuid, uuid, uuid, timestamptz, boolean),
  public.fit_sources_internal(uuid, uuid, uuid, timestamptz, jsonb),
  public.fit_rules_internal(text, text),
  public.fit_pick_internal(text, text, jsonb, jsonb),
  public.fit_known_internal(uuid, text, uuid, text, uuid, timestamptz),
  public.fit_case_internal(text, text, jsonb, jsonb),
  public.fit_phrase_internal(text, jsonb, jsonb),
  public.fit_brief_internal(text, jsonb, jsonb, jsonb, text),
  public.bike_fit_board_internal(uuid, uuid),
  public.fit_carried_internal(uuid, uuid, uuid, timestamptz);
drop table if exists public.fit_unions;

CREATE OR REPLACE FUNCTION public.bike_fact_valid_internal(p_key text, p_value jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select coalesce(case
    when p_key in ('frontWheelBsdMm', 'rearWheelBsdMm') then p_value in
      ('203', '254', '279', '288', '298', '305', '317', '337', '340', '349', '355', '390', '400', '406', '419', '428', '438', '440',
       '451', '507', '520', '534', '540', '541', '547', '559', '571', '584', '590', '597', '599', '622', '630', '635', '642')
    when p_key in ('frontSpokeHoles', 'rearSpokeHoles') then p_value in ('16', '18', '20', '24', '28', '32', '36', '40', '48')
    when p_key in ('frontRotorSizeMm', 'rearRotorSizeMm') then p_value in ('140', '160', '180', '183', '185', '200', '203', '220')
    when p_key in ('frontRotorMount', 'rearRotorMount') then p_value in ('"six_bolt"', '"centerlock"')
    when p_key = 'frontHubSpacingMm' then p_value in ('74', '80', '89', '90', '93', '95', '96', '100', '110', '135', '150')
    when p_key = 'rearHubSpacingMm' then p_value in
      ('110', '114', '116', '120', '126', '130', '135', '141', '142', '148', '150', '157', '170', '177', '190', '197')
    when p_key in ('frontAxleInterface', 'rearAxleInterface') then p_value #>> '{}' in
      ('catalog_70d7fea9eaec337320d0814e6a8e7836', 'catalog_8a246b8f84c98b2fda1d402e902355a4', 'catalog_04c89a1828095f03f3c390c821f8bccd',
       'catalog_d2128659275dc69ee5e50dc9500992fa', 'catalog_855ee050fed24e28691a34b52fb4105e', 'catalog_4e5d230b5cd1c062e5addf17bb19909a',
       'catalog_e574e4ca8fa443b057c9d2595063c918', 'catalog_cd4327044ca6b8f574153f9ba85d39fc')
    when p_key = 'valveType' then p_value in ('"presta"', '"schrader"', '"dunlop"')
    when p_key = 'brakeType' then p_value #>> '{}' in
      ('rim', 'mechanical_disc', 'hydraulic_disc', 'roller_brake', 'drum_brake', 'coaster_brake', 'band_brake')
    when p_key = 'rimBrakeFamily' then p_value #>> '{}' in
      ('v_brake', 'cantilever', 'road_caliper_short_reach', 'road_caliper_long_reach', 'u_brake', 'rod_brake')
    when p_key = 'drivetrainConfig' then p_value #>> '{}' ~ '^([1-3]x([1-9]|1[0-4])|singlespeed)$'
    when p_key = 'freehubType' then p_value #>> '{}' in
      ('shimano_hg', 'shimano_hg_road_11', 'microspline', 'sram_xd', 'sram_xdr', 'campagnolo', 'campagnolo_n3w', 'threaded_freewheel',
       'bmx_driver', 'fixed_threaded', 'coaster_hub')
    when p_key = 'bottomBracketFamily' then p_value #>> '{}' in ('bsa_threaded', 'pressfit', 'bb30_pf30', 'mid', 'one_piece')
    when p_key = 'bbShellWidthMm' then p_value in ('68', '70', '73', '83', '86.5', '89.5', '92', '100', '107', '121')
    when p_key = 'spindleInterface' then p_value #>> '{}' in
      ('square_jis', 'square_iso', 'square_taper', 'hollowtech_24', 'sram_dub', 'isis', 'octalink', 'bmx_19', 'bmx_22', 'bmx_24', 'one_piece')
    when p_key = 'steererFit' then p_value #>> '{}' in
      ('straight_1', 'straight_1_1_8', 'straight_1_1_4', 'straight_1_5', 'tapered_1_1_8_1_5')
    when p_key in ('headsetUpperShis', 'headsetLowerShis') then p_value #>> '{}' ~ '^(ZS|EC|IS)\d{2}(/\d{2}(\.\d)?)?$'
    when p_key = 'handlebarClampMm' then p_value in ('22.2', '25.4', '26', '31.8', '35')
    when p_key = 'controlsBarDiameterMm' then p_value in ('22.2', '23.8')
    when p_key = 'seatpostDiameterMm' then jsonb_typeof(p_value) = 'number' and (p_value #>> '{}')::numeric between 22 and 34.9
    when p_key = 'seatpostKind' then p_value in ('"rigid"', '"suspension"', '"dropper"')
    when p_key = 'suspensionLayout' then p_value in ('"rigid"', '"front_suspension"', '"full_suspension"')
  end, false)
$function$;

CREATE OR REPLACE FUNCTION public.fit_carried_internal(p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamp with time zone, p_slot text, p_side text)
 RETURNS TABLE(facts jsonb, fresh boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.fit_wheel_internal(p_tenant_id uuid, p_bike_id uuid, p_side text, p_job_id uuid, p_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    select 5, 'width', jsonb_build_object('v', public.fit_tire_widths_internal(k.wheel_size), 'c', 'suggested', 's', 'wheel_size', 'raw', k.wheel_size, 'approximate', true)
      from public.bikes k where k.tenant_id = p_tenant_id and k.id = p_bike_id and public.fit_tire_widths_internal(k.wheel_size) is not null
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
$function$;

CREATE OR REPLACE FUNCTION public.fit_tube_internal(p_case jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    if public.fit_certainty_internal(size->>'c') < 3 then ask := 'tire_size'; end if;

    if said <> 'no' then
      if width is null then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'missing', 'who', 'bike');
        ask := 'tire_size';
      elsif width ? 'clash' then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'clash', 'bike', width->'clash');
        ask := 'tire_size';
      else
        sure := least(public.fit_certainty_internal(width->>'c'), public.fit_certainty_internal(made->>'c'));
        select case when min(fit) = 2 then 'yes' when max(fit) = 0 then 'no' else 'maybe' end into said
          from (select max(case when over <= slack and under <= slack then 2 when over <= stretches and under <= folds then 1 else 0 end) as fit
                  from (select wide.n, (wide.v#>>'{}')::numeric - (r->>'hi')::numeric as over, (r->>'lo')::numeric - (wide.v#>>'{}')::numeric as under
                          from jsonb_array_elements(width->'options') with ordinality wide(v, n) cross join jsonb_array_elements(made->'v') r
                         where exists (select from jsonb_array_elements(size->'options') option
                                        where r->>'bsd' = option#>>'{}' or (r->>'bsd' in ('622', '630') and option#>>'{}' in ('622', '630')))) gaps
                 group by n) widths;
        checks := checks || jsonb_build_object('check', 'width', 'says', said, 'certainty', sure, 'bike', width - 'options',
          'part', (select jsonb_agg(jsonb_build_array(r->'bsd', r->'lo', r->'hi')) from jsonb_array_elements(made->'v') r));
        if public.fit_certainty_internal(width->>'c') < 3 then ask := coalesce(ask, 'tire_size'); end if;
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
    if public.fit_certainty_internal(hole->>'c') < 3 then ask := coalesce(ask, 'valve'); end if;
  end if;

  if shortest is not null and stem is not null and not (shortest ? 'clash') and not (stem ? 'clash') then
    sure := least(public.fit_certainty_internal(shortest->>'c'), public.fit_certainty_internal(stem->>'c'));
    checks := checks || jsonb_build_object('check', 'stem', 'certainty', sure, 'bike', shortest - 'options', 'part', stem - 'options',
      'says', case when (stem->>'v')::numeric >= (shortest->>'v')::numeric then 'yes' else 'no' end);
    if public.fit_certainty_internal(shortest->>'c') < 3 then ask := coalesce(ask, 'stem'); end if;
  end if;

  return public.fit_answer_internal('tube@1', checks, ask);
end;
$function$;

CREATE OR REPLACE FUNCTION public.fit_judge_internal(p_case jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select case p_case->>'family' when 'tube' then public.fit_tube_internal(p_case) when 'chain' then public.fit_chain_internal(p_case) end
$function$;

CREATE OR REPLACE FUNCTION public.fit_parts_internal(p_tenant_id uuid, p_family text, p_product_ids uuid[])
 RETURNS TABLE(product_id uuid, part jsonb)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select t.product_id, t.part from public.fit_tubes_internal(p_tenant_id, case when p_family = 'tube' then p_product_ids end) t
  union all
  select f.product_id, jsonb_strip_nulls(jsonb_build_object('speeds', f.facts->'chain_speeds'))
    from public.product_fit_facts_internal(p_tenant_id, case when p_family = 'chain' then p_product_ids end) f
$function$;

CREATE OR REPLACE FUNCTION public.fit_bike_internal(p_tenant_id uuid, p_family text, p_bike_id uuid, p_side text, p_job_id uuid, p_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select case p_family
    when 'tube' then jsonb_build_object('wheel', public.fit_wheel_internal(p_tenant_id, p_bike_id, p_side, p_job_id, p_at))
    when 'chain' then jsonb_build_object('drive', public.fit_drive_internal(p_tenant_id, p_bike_id, p_job_id, p_at)) end
$function$;

CREATE OR REPLACE FUNCTION public.fit_exam_internal(p_tenant_id uuid, p_family text, p_since timestamp with time zone)
 RETURNS TABLE(job_number text, line_id uuid, product_id uuid, answer jsonb, better integer, alike integer, against integer)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
$function$;

revoke all on function
  public.bike_fact_valid_internal(text,jsonb),
  public.fit_carried_internal(uuid,uuid,uuid,timestamp with time zone,text,text),
  public.fit_wheel_internal(uuid,uuid,text,uuid,timestamp with time zone),
  public.fit_tube_internal(jsonb),
  public.fit_judge_internal(jsonb),
  public.fit_parts_internal(uuid,text,uuid[]),
  public.fit_bike_internal(uuid,text,uuid,text,uuid,timestamp with time zone),
  public.fit_exam_internal(uuid,text,timestamp with time zone)
  from public, anon, authenticated;

commit;
