-- El repuesto que calza, a un toque (2026-12-22, R-170).
--
-- Contrato: BIKE_WORKSHOP_MASTER_SCHEMA.md §6. «El diagnóstico pide» ya ofrecía productos en el
-- formulario, pero decidía si calzaban leyendo el nombre; ahora, con las familias encendidas, decide
-- la ficha. Y en el Diagnóstico rápido un repuesto deja de quedar «Por cotizar»: se elige ahí mismo.
--
-- Interruptor: `company_settings` `fit_families`, las familias encendidas («chain»). Sin él todo sigue
-- como antes. Una familia se enciende cuando deja la pieza que el taller puso igual o más arriba en la
-- lista que el nombre. Al 2026-12-22, en 180 días: cadenas, entre las cinco primeras 37 de 41 veces con
-- los dos, y la ficha además recomienda en 21; cámaras, 27 de 49 con la ficha y 33 con el nombre, así
-- que siguen por nombre hasta que se anote la medida del neumático.
--
-- Nada se elige solo ni se esconde: las opciones son las primeras de la lista, y el catálogo completo
-- sigue a un toque.
--
-- Ver supabase/tests/does_it_fit.sql, what_the_diagnosis_asks.sql y quick_review_quote.sql.
begin;
set local lock_timeout = '5s';

-- El cálculo, con lo que corrigió su revisión ------------------------------------------------

create or replace function public.fit_answer_internal(p_rule text, p_checks jsonb, p_ask text)
returns jsonb language sql immutable set search_path = pg_catalog, pg_temp as $$
  with c as (
    select x->>'says' as says, coalesce((x->>'certainty')::integer, 0) as sure, x->>'needs' as needs
      from jsonb_array_elements(p_checks) x
  ), told as (
    select case
      when exists (select from c where says = 'no' and sure = 3) then 'no'
      when exists (select from c where says = 'clash') then 'conflict'
      when exists (select from c where says in ('no', 'maybe', 'missing') or sure < 3) then 'unknown'
      when exists (select from c where says = 'with') then 'conditional'
      when exists (select from c) then 'fits'
      else 'unknown' end as verdict
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'verdict', verdict,
    -- Lo que se sabe apunta a que calza, a que no, o no apunta a nada. Sirve para ordenar.
    'agrees', case when exists (select from c where says = 'no') then to_jsonb(false)
                   when exists (select from c where says in ('yes', 'with')) then to_jsonb(true) end,
    -- Que una medida coincida no alcanza para ofrecer el producto: hace falta que coincida todo lo
    -- que importa, y que los dos lados lo hayan dicho.
    'offer', exists (select from c) and not exists (select from c where says not in ('yes', 'with') or sure < 2),
    'needs', (select jsonb_agg(needs) from c where needs is not null),
    'ask', case when verdict in ('unknown', 'conflict') then p_ask end,
    'checks', p_checks, 'rule', p_rule))
    from told
$$;

-- La de antes. Lo que ya confirmó una persona no se vuelve a preguntar, aunque la duda sea de la
-- ficha del producto. Y un ancho puede ser varios.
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
$$;

create or replace function public.fit_chain_internal(p_case jsonb)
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
    elsif public.fit_certainty_internal(rear->>'c') < 3 then ask := 'rear_cogs'; end if;
    -- Con 12 la cantidad no alcanza: Eagle, T-Type, Flattop e Hyperglide+ no se cruzan. Ni las cadenas
    -- ni las bicis lo tienen anotado todavía. LINKGLIDE lleva la de 11 también en 9 y 10, y aquí no se
    -- distingue: al 2026-12-22 van 2 repuestos puestos en toda la historia y ninguna bici.
    if said <> 'no' and behind >= 12 then
      checks := checks || jsonb_build_object('check', 'platform', 'says', 'missing', 'who', 'bike');
      ask := coalesce(ask, 'drivetrain_platform');
    end if;
  end if;
  return public.fit_answer_internal('chain@1', checks, ask);
end;
$$;

-- El ancho que lleva un aro escrito así, en milímetros: una sospecha, para ordenar mientras nadie
-- mida el neumático. De lo puesto en el taller al 2026-12-22: 29 lleva 56 y 57; 27,5, de 53 a 57; 26, de
-- 44 a 60, y 700C, de 25 a 38.
create function public.fit_tire_widths_internal(p_label text)
returns jsonb language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  select case regexp_replace(lower(replace(coalesce(p_label, ''), ',', '.')), '[^0-9.bc]', '', 'g')
    when '29' then '[50, 54, 57, 60]' when '27.5' then '[50, 54, 57, 60]' when '650b' then '[47, 50, 54, 57]'
    when '26' then '[44, 50, 54, 60]' when '28' then '[28, 32, 35, 38, 42, 47]'
    when '700c' then '[25, 28, 32, 35, 38]' when '700' then '[25, 28, 32, 35, 38]'
    when '24' then '[44, 47, 50, 54]' when '20' then '[44, 47, 50, 54]' when '16' then '[44, 47, 50, 54]'
    when '18' then '[44, 47, 50, 54]' when '14' then '[44, 47, 50, 54]' when '12' then '[44, 47, 50, 54]'
  end::jsonb
$$;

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
$$;

-- Las opciones --------------------------------------------------------------------------------

create function public.fit_families_on_internal(p_tenant_id uuid)
returns text[] language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select regexp_split_to_array(btrim(value), '\s*,\s*') from public.company_settings
                    where tenant_id = p_tenant_id and key = 'fit_families' and btrim(value) <> ''), '{}')
$$;

-- Con qué se resuelve algo que pide el diagnóstico, lo mejor primero: lo que calza por completo, lo
-- que coincide en más cosas, lo que hay y lo que más pone el taller. `fits` lo dice la ficha si la
-- familia está encendida; si no, el nombre.
create function public.job_part_options_internal(p_tenant_id uuid, p_key text, p_search text, p_bike_id uuid, p_side text, p_quantity numeric, p_job_id uuid)
returns table(product_id uuid, name text, price numeric, stock integer, used integer, service boolean, fits boolean, answer jsonb, place integer)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with tenant as (
    select p_tenant_id as id
  ), ask as (
    select found.part, found.service, found.covers
      from (select ask.part, ask.service, ask.covers, 1 as source
              from public.job_sheet_asks_internal('{"front_brake": {}, "rear_brake": {}, "front_wheel": {}, "rear_wheel": {}, "drivetrain": {}, "cockpit": {}, "bottom_bracket": {}, "suspension": {}}', null) ask
             where ask.key = p_key
            union all
            select split_part(rule.key, ':', 2), false, rule.covers, 2
              from public.job_request_rules_internal() rule
             where rule.key = p_key and rule.covers is not null) found
     order by found.source
     limit 1
  ), bike as (
    select jsonb_build_object(
             'speeds', coalesce((regexp_match(sheet.data->>'drivetrainConfig', 'x(\d{1,2})$'))[1]::integer,
                         case when sheet.data->>'drivetrainConfig' = 'singlespeed' then 1
                              when sheet.data->>'drivetrainSpeeds' ~ '^([1-9]|1[0-3])$' then (sheet.data->>'drivetrainSpeeds')::integer end),
             'rotor', case when sheet.data->>(case p_side when 'front' then 'frontRotorSizeMm' else 'rearRotorSizeMm' end) ~ '^\d{3}$'
                        then (sheet.data->>(case p_side when 'front' then 'frontRotorSizeMm' else 'rearRotorSizeMm' end))::integer end,
             'road', case when sheet.data->>'rimBrakeFamily' like 'road%' then true when sheet.data->>'rimBrakeFamily' is not null then false end,
             'wheel', (regexp_match(replace(bike.wheel_size, ',', '.'), '(12|16|18|20|24|26|27\.5|28|29|650|700)'))[1]) as said
      from tenant
      join public.bikes bike on bike.id = p_bike_id and bike.tenant_id = tenant.id
      left join public.bike_profiles profile on profile.bike_id = bike.id and profile.tenant_id = tenant.id
      cross join lateral (select case when jsonb_typeof(profile.technical_profile->'values') = 'object' then profile.technical_profile->'values' else '{}'::jsonb end as data) sheet
  ), found as (
    select product.id, btrim(regexp_replace(product.name, '\s+', ' ', 'g')) as name, product.price, false as service,
           greatest(coalesce(product.inventory_qty, 0), 0) as stock
      from tenant
      join ask on not ask.service
      join public.product_categories category on category.tenant_id = tenant.id
       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') ~ ask.covers
       and translate(lower(category.full_path), 'áéíóúüñ', 'aeiouun') !~ '(/ calipers|/ herraduras|/ frenos hidraulicos|/ kits|/ biela izquierda|/ catalina)'
      join public.products product on product.category_id = category.id and product.tenant_id = tenant.id
     where product.is_active and product.price > 0 and not coalesce(product.is_service, false)
       and case p_key
             when 'pads:brakes' then product.name !~* 'el[eé]ctrico' and case
               when p_search like 'patin%' then product.name ~* '(pat[ií]n|zapata|goma)'
               when p_search like 'pastilla%' then product.name ~* 'pastilla' else true end
             when 'shifter:shifting' then product.name ~* '(cambio|shifter|vel|speed)' else true end
    union all
    select product.id, btrim(regexp_replace(product.name, '\s+', ' ', 'g')), product.price, true, null
      from tenant
      join ask on ask.service
      join public.products product on product.tenant_id = tenant.id and product.is_service
      cross join lateral public.job_line_kind_internal(tenant.id, product.id, 'service', null, product.name) kind
     where product.is_active and product.price > 0 and kind.part = ask.part and not kind.whole
  ), family as (
    select case p_key when 'chain:chain' then 'chain' when 'tube:tubes' then 'tube' end as name
  ), known as materialized (
    select family.name, public.fit_bike_internal(p_tenant_id, family.name, p_bike_id, case when p_side in ('front', 'rear') then p_side end, p_job_id, now()) as facts
      from family where family.name = any (public.fit_families_on_internal(p_tenant_id)) and p_bike_id is not null
  ), judged as (
    select t.product_id, public.fit_judge_internal(known.facts || jsonb_build_object('family', known.name, 'part', t.part)) as answer
      from known cross join lateral public.fit_parts_internal(p_tenant_id, known.name, array(select found.id from found)) t
  ), counted as (
    select found.*, judged.answer, (select count(distinct item.job_id)::integer from public.mechanic_job_items item
                      where item.tenant_id = p_tenant_id
                        and (item.product_id = found.id or item.service_product_id = found.id)
                        and item.created_at > now() - interval '1 year') as used,
           case when found.service then null when exists (select from known) then (judged.answer->>'agrees')::boolean
                else public.job_option_fits_internal(p_key, found.name, (select bike.said from bike)) end as fits,
           coalesce((judged.answer->>'offer')::boolean, false) as offer,
           (select count(*) from jsonb_array_elements(judged.answer->'checks') x where x->>'says' in ('yes', 'with') and (x->>'certainty')::integer >= 2) as agreed
      from found left join judged on judged.product_id = found.id
  )
  -- Lo sospechado (el ancho que suele llevar un aro) descarta, pero no pasa por encima de lo que hay
  -- ni de lo que más se pone.
  select counted.id, counted.name, counted.price, counted.stock, counted.used, counted.service, counted.fits, counted.answer,
         row_number() over (order by counted.offer desc,
           case when exists (select from known) then counted.agreed when counted.fits then 1 else 0 end desc,
           coalesce(counted.stock >= greatest(p_quantity, 1), true) desc, coalesce(counted.stock > 0, true) desc,
           counted.used desc, counted.price, counted.name)::integer
    from counted
   where coalesce(counted.fits, true)
$$;

create or replace function public.job_diagnosis_gap_options_v1(p_key text, p_search text default null, p_bike_id uuid default null, p_side text default 'none', p_quantity numeric default 1)
returns table(product_id uuid, name text, price numeric, stock integer, used integer, service boolean, fits boolean)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select o.product_id, o.name, o.price, o.stock, o.used, o.service, o.fits
    from public.job_part_options_internal(public.user_tenant_id(), p_key, p_search, p_bike_id, p_side, p_quantity, null) o
   order by o.place limit 5
$$;

-- Lo mismo para el Diagnóstico rápido, con lo que se sabe de la transmisión y si hace falta decirla.
create function public.job_part_options_v1(p_key text, p_search text, p_bike_id uuid, p_side text default 'none', p_quantity numeric default 1, p_job_id uuid default null)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with tenant as (
    select public.user_tenant_id() as id
  ), rear as (
    select public.fit_best_internal(public.fit_drive_internal(tenant.id, p_bike_id, p_job_id, now())->'rear') as fact
      from tenant where split_part(p_key, ':', 1) in ('chain', 'sprockets', 'shifter', 'derailleur')
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'drivetrain', (select coalesce(fact->>'raw', fact->>'v') from rear),
    'ask', (select 'drivetrain' from rear where fact is null or fact ? 'clash' or public.fit_certainty_internal(fact->>'c') < 3),
    'options', coalesce((select jsonb_agg(jsonb_build_object('product_id', o.product_id, 'name', o.name, 'price', o.price, 'stock', o.stock,
        'service', o.service, 'offer', coalesce((o.answer->>'offer')::boolean, false)) order by o.place)
      from tenant cross join lateral public.job_part_options_internal(tenant.id, p_key, p_search, p_bike_id, p_side, p_quantity, p_job_id) o
     where o.place <= 6), '[]')))
$$;

-- «3x7» en la ficha, dicho por quien tiene la bici al frente.
create function public.say_bike_drivetrain_v1(p_operation_key text, p_bike_id uuid, p_job_id uuid, p_config text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  tenant uuid := public.user_tenant_id();
  sheet jsonb;
  receipt jsonb;
begin
  if public.drivetrain_rear_cog_count(p_config) is null then
    raise exception 'No se reconoce esa transmisión.' using errcode = '22023';
  end if;
  select p.result_snapshot into receipt from public.bike_technical_fact_patches p
   where p.tenant_id = tenant and p.operation_key = btrim(p_operation_key) and p.bike_id = p_bike_id;
  if receipt is not null then return receipt || '{"replayed": true}'; end if;
  select p.technical_profile into sheet from public.bike_profiles p where p.tenant_id = tenant and p.bike_id = p_bike_id;
  return public.patch_bike_technical_facts_v1(p_operation_key, p_bike_id, p_job_id, 'service_wizard', (
    select jsonb_agg(jsonb_build_object('key', said.key, 'op', 'set', 'value', said.value, 'expected', sheet->'values'->said.key,
             'expected_confirmed', coalesce(sheet->'confirmed'->said.key = 'true'::jsonb, false)))
      from (values ('drivetrainConfig', to_jsonb(p_config)), ('drivetrainSpeeds', to_jsonb(public.drivetrain_total_speeds(p_config)))) said(key, value)));
end;
$$;

-- El repuesto en el presupuesto de la revisión --------------------------------------------------

lock table public.quick_review_quotes in access exclusive mode;
alter table public.quick_review_quotes add column chosen jsonb not null default '{}';

-- Lo elegido, por pregunta y lado: el producto y cómo se veía la lista en ese momento (en qué lugar
-- iba, cuál era la primera y qué dijo el cálculo). Eso es el examen con decisiones de verdad.
create function public.quick_review_chosen_internal(p_tenant uuid, p_job_id uuid, p_bike public.mechanic_job_bikes, p_items jsonb, p_before jsonb, p_choose jsonb)
returns jsonb language plpgsql stable set search_path = pg_catalog, public, pg_temp as $$
declare
  chosen jsonb := p_before;
  pick record;
  item jsonb;
begin
  for pick in select * from jsonb_each(coalesce(p_choose, '{}')) loop
    item := (select x from jsonb_array_elements(p_items) x where x->>'slot' = pick.key and jsonb_typeof(x->'required_part') = 'object');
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

create function public.quick_review_with_parts_internal(p_tenant uuid, p_items jsonb, p_chosen jsonb)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(jsonb_agg(case when p.id is null then item else item || jsonb_strip_nulls(jsonb_build_object(
           'product_id', p.id, 'product_name', btrim(regexp_replace(p.name, '\s+', ' ', 'g')), 'sku', p.sku, 'unit_price', p.price,
           'stock', greatest(coalesce(p.inventory_qty, 0), 0), 'needs_quote', false, 'picked', p_chosen#>array[item->>'slot', 'picked'])) end order by n), '[]')
    from jsonb_array_elements(p_items) with ordinality x(item, n)
    left join public.products p on p.tenant_id = p_tenant and p.is_active and p.price > 0 and not coalesce(p.is_service, false)
     and jsonb_typeof(item->'required_part') = 'object' and p.id = (p_chosen#>>array[item->>'slot', 'product_id'])::uuid
$$;

drop function public.quick_review_to_quote_v1(uuid, text[], text[], boolean);
drop function public.quick_review_quote_internal(uuid, uuid, boolean, text[], text[]);

create function public.quick_review_quote_internal(
  p_tenant uuid, p_job_bike_id uuid, p_write boolean, p_remove text[], p_restore text[], p_choose jsonb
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

  -- El repuesto lo elige una persona; aquí sólo se le pone nombre y precio.
  chosen := public.quick_review_chosen_internal(p_tenant,job.id,bike,proposal->'items',coalesce(link.chosen,'{}'),p_choose);
  proposal := proposal || jsonb_build_object('chooses',public.fit_families_on_internal(p_tenant) <> '{}',
    'items',public.quick_review_with_parts_internal(p_tenant,proposal->'items',chosen),
    -- Para mostrar la bici que es: su foto, la imagen de su modelo o la silueta de su tipo.
    'bike',(select jsonb_strip_nulls(jsonb_build_object('id',b.id,'tenant_id',b.tenant_id,'brand',b.brand,'brand_id',b.brand_id,'model',b.model,
              'model_id',b.model_id,'color',b.color,'wheel_size',b.wheel_size,'bike_type',b.bike_type,'image_url',b.image_url,'image_urls',b.image_urls))
              from public.bikes b where b.id = bike.bike_id and b.tenant_id = p_tenant));

  -- La identidad es la pregunta y su lado. Cambiar el síntoma de un mismo
  -- freno no lo repone si la persona ya lo quitó. Nunca se copia como línea
  -- un pedido textual, una decisión pendiente o un repuesto sin seleccionar.
  select coalesce(jsonb_object_agg(item->>'slot',item)
                    filter (where coalesce(item->>'service_product_id',item->>'product_id') is not null),'{}'),
         coalesce(array_agg(item->>'slot'),'{}')
    into wanted,proposed_slots
    from jsonb_array_elements(proposal->'items') item
   where item->>'source' = 'sheet';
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
    'removed',coalesce(link.removed,'{}'),'status',coalesce(refusal,'preview'));
  proposal := proposal || jsonb_build_object('covered',public.quick_review_covered_internal(p_tenant,job.id,bike.id,
    proposal->'items',bike.diagnosis_sheet_data,rim,array(select l.value::uuid from jsonb_each_text(proposal->'lines') l)));
  if not p_write or refusal is not null then return proposal; end if;

  if p_remove is null or p_restore is null or p_remove && p_restore
     or exists (select from unnest(p_remove || p_restore) k
                  where k is null or not (k = any(proposed_slots) or coalesce(link.managed ? k,false)
                                         or k = any(coalesce(link.removed,'{}')))) then
    raise exception 'La propuesta cambió. Vuelve a abrirla.' using errcode = '22023';
  end if;
  removed := coalesce(link.removed,'{}') || p_remove;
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
      -- Una observación corregida no es un trabajo pendiente del cliente.
      if not (previous.key = any(removed)) then
        update public.mechanic_job_declined_items d set dismissed_at = clock_timestamp()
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

  insert into public.quick_review_quotes as q (tenant_id,job_bike_id,linked_by,removed,managed,chosen)
  values (p_tenant,bike.id,coalesce(link.linked_by,auth.uid()),removed,managed,chosen)
  on conflict (job_bike_id) do update set removed = excluded.removed, managed = excluded.managed, chosen = excluded.chosen
   where q.tenant_id = excluded.tenant_id and (q.removed,q.managed,q.chosen) is distinct from (excluded.removed,excluded.managed,excluded.chosen);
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
    perform public.quick_review_quote_internal(new.tenant_id,new.id,true,'{}','{}','{}');
  end if;
  return null;
end
$$;

-- `p_choose`: {"chain:chain:none": producto} lo elige, y con null lo suelta. Una app anterior no lo manda.
create function public.quick_review_to_quote_v1(
  p_job_bike_id uuid, p_remove text[] default '{}', p_restore text[] default '{}', p_preview boolean default false, p_choose jsonb default '{}'
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or tenant is null or public.messaging_is_staff_in_tenant(tenant) is not true then
    raise exception 'Se necesita una sesión del taller.' using errcode = '42501';
  end if;
  return public.quick_review_quote_internal(tenant,p_job_bike_id,p_preview is false,p_remove,p_restore,p_choose);
end
$$;

revoke all on function public.fit_tire_widths_internal(text), public.fit_families_on_internal(uuid),
  public.job_part_options_internal(uuid, text, text, uuid, text, numeric, uuid),
  public.quick_review_chosen_internal(uuid, uuid, public.mechanic_job_bikes, jsonb, jsonb, jsonb),
  public.quick_review_with_parts_internal(uuid, jsonb, jsonb),
  public.quick_review_quote_internal(uuid, uuid, boolean, text[], text[], jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric),
  public.job_part_options_v1(text, text, uuid, text, numeric, uuid), public.say_bike_drivetrain_v1(text, uuid, uuid, text),
  public.quick_review_to_quote_v1(uuid, text[], text[], boolean, jsonb) from public, anon, service_role;
grant execute on function public.job_diagnosis_gap_options_v1(text, text, uuid, text, numeric),
  public.job_part_options_v1(text, text, uuid, text, numeric, uuid), public.say_bike_drivetrain_v1(text, uuid, uuid, text),
  public.quick_review_to_quote_v1(uuid, text[], text[], boolean, jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;
