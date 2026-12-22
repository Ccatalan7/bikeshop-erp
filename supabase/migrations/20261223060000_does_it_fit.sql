-- ¿Calza? El cálculo nuevo, por familia, y su examen con lo que ya se hizo (2026-12-22, R-170).
--
-- Contrato: BIKE_WORKSHOP_MASTER_SCHEMA.md §6. Parte por cámaras y no lo ve nadie: esto no
-- detiene, no esconde y no escribe en la ficha ni en el trabajo. El motor anterior sigue apagado.
--
-- `fit_judge_internal` es pura: recibe los hechos y contesta, sin leer nada. Los hechos los juntan
-- `fit_wheel_internal`, de una bici, y `fit_tubes_internal`, de unos productos.
--
-- Un hecho es {"v": valor, "c": certeza, "s": de dónde salió, "raw": como estaba escrito}.
-- `v` puede ser una lista: un aro escrito «26» es 559, 571 o 590. La certeza es `verified`,
-- `declared` o `suggested`, y vale para ese dato, no para la pieza. Un dato puede traer varios.
--
-- Ver supabase/tests/does_it_fit.sql.
begin;
set local lock_timeout = '5s';

create function public.fit_certainty_internal(p_certainty text)
returns integer language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case p_certainty when 'verified' then 3 when 'declared' then 2 when 'suggested' then 1 else 0 end
$$;

-- El mejor hecho de una lista. Dos fuentes que valen (declaradas o mejores), igual de seguras y
-- que no comparten ningún valor, son un conflicto: se devuelven las dos.
create function public.fit_best_internal(p_facts jsonb)
returns jsonb language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  with facts as (
    select f, public.fit_certainty_internal(f->>'c') as rank,
           case when jsonb_typeof(f->'v') = 'array' then f->'v' else jsonb_build_array(f->'v') end as options, n
      from jsonb_array_elements(case when jsonb_typeof(p_facts) = 'array' then p_facts else '[]'::jsonb end)
             with ordinality as every(f, n)
     where jsonb_typeof(f->'v') is distinct from 'null' and f ? 'v'
       and (jsonb_typeof(f->'v') <> 'array' or jsonb_array_length(f->'v') > 0)
  ), top as (
    select * from facts where rank = (select max(rank) from facts)
  )
  select case
    when not exists (select from facts) then null
    when (select max(rank) from facts) >= 2 and exists (
      select from top a join top b on a.n < b.n
       where not exists (select from jsonb_array_elements(a.options) x where b.options @> jsonb_build_array(x)))
      then jsonb_build_object('clash', (select jsonb_agg(f order by n) from top))
    else (select f || jsonb_build_object('options', options) from top order by n limit 1)
  end
$$;

-- La respuesta para una cámara. El caso trae la rueda como quedará al terminar el trabajo:
--   wheel: {"side", "size": [hechos con el BSD], "width": [ancho del neumático en mm],
--           "valve": [la válvula que usa la llanta], "stem": [largo mínimo en mm]}
--   part:  {"rows": {"v": [{"bsd","lo","hi"}], "c"}, "valve": [hechos], "stem": [hechos]}
--
-- Una cámara es de goma (Sheldon Brown, «Inner Tubes»; Park Tool, «Tire, Wheel and Inner Tube Fit
-- Standards»): se estira unos milímetros más allá de lo que dice, y la misma sirve en 622 y en 630,
-- un salto que no se generaliza a otros. Eso no es calzar limpio ni es un no: queda por confirmar.
create function public.fit_tube_internal(p_case jsonb)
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
    checks := checks || jsonb_build_object('check', 'size', 'says', 'missing', 'who', 'wheel');
    ask := 'tire_size';
  elsif size ? 'clash' then
    checks := checks || jsonb_build_object('check', 'size', 'says', 'clash', 'wheel', size->'clash');
    ask := 'tire_size';
  else
    sure := least(public.fit_certainty_internal(size->>'c'), public.fit_certainty_internal(made->>'c'));
    select count(*) filter (where rows.bsds @> array[bsd]),
           count(*) filter (where rows.bsds @> array[bsd] or bsd in (622, 630) and rows.bsds && array[622, 630]::numeric[])
      into covers, close
      from (select (option#>>'{}')::numeric as bsd from jsonb_array_elements(size->'options') option) options,
           (select array_agg((r->>'bsd')::numeric) as bsds from jsonb_array_elements(made->'v') r) rows;
    said := case when covers = jsonb_array_length(size->'options') then 'yes' when close = 0 then 'no' else 'maybe' end;
    checks := checks || jsonb_build_object('check', 'size', 'says', said, 'certainty', sure, 'wheel', size - 'options',
      'part', (select jsonb_agg(distinct r->'bsd') from jsonb_array_elements(made->'v') r));
    if said <> 'yes' or sure < 3 then ask := 'tire_size'; end if;

    if said <> 'no' then
      if width is null then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'missing', 'who', 'wheel');
        ask := 'tire_size';
      elsif width ? 'clash' then
        checks := checks || jsonb_build_object('check', 'width', 'says', 'clash', 'wheel', width->'clash');
        ask := 'tire_size';
      else
        sure := least(public.fit_certainty_internal(width->>'c'), public.fit_certainty_internal(made->>'c'));
        select case when bool_or(over <= slack and under <= slack) then 'yes'
                    when bool_or(over <= stretches and under <= folds) then 'maybe' else 'no' end into said
          from (select (width->>'v')::numeric - (r->>'hi')::numeric as over, (r->>'lo')::numeric - (width->>'v')::numeric as under
                  from jsonb_array_elements(made->'v') r
                 where exists (select from jsonb_array_elements(size->'options') option
                                where r->>'bsd' = option#>>'{}' or (r->>'bsd' in ('622', '630') and option#>>'{}' in ('622', '630')))) fits;
        checks := checks || jsonb_build_object('check', 'width', 'says', said, 'certainty', sure, 'wheel', width - 'options',
          'part', (select jsonb_agg(jsonb_build_array(r->'bsd', r->'lo', r->'hi')) from jsonb_array_elements(made->'v') r));
        if sure < 3 then ask := coalesce(ask, 'tire_size'); end if;
      end if;
    end if;
  end if;

  if valve is null then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'missing', 'who', 'part');
  elsif hole is null then
    checks := checks || jsonb_build_object('check', 'valve', 'says', 'missing', 'who', 'wheel');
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
      'wheel', hole - 'options', 'part', valve - 'options', 'needs', case said when 'with' then 'valve_reducer' end));
    if sure < 3 then ask := coalesce(ask, 'valve'); end if;
  end if;

  if shortest is not null and stem is not null and not (shortest ? 'clash') and not (stem ? 'clash') then
    sure := least(public.fit_certainty_internal(shortest->>'c'), public.fit_certainty_internal(stem->>'c'));
    checks := checks || jsonb_build_object('check', 'stem', 'certainty', sure, 'wheel', shortest - 'options', 'part', stem - 'options',
      'says', case when (stem->>'v')::numeric >= (shortest->>'v')::numeric then 'yes' else 'no' end);
    if sure < 3 then ask := coalesce(ask, 'stem'); end if;
  end if;

  return public.fit_answer_internal('tube@1', checks, ask);
end;
$$;

-- De las comparaciones a una de las cinco respuestas. Vale para cualquier familia.
create function public.fit_answer_internal(p_rule text, p_checks jsonb, p_ask text)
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
    'needs', (select jsonb_agg(needs) from c where needs is not null),
    'ask', case when verdict in ('unknown', 'conflict') then p_ask end,
    'checks', p_checks, 'rule', p_rule))
    from told
$$;

create function public.fit_judge_internal(p_case jsonb)
returns jsonb language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  select case p_case->>'family' when 'tube' then public.fit_tube_internal(p_case) end
$$;

-- De dónde salen los hechos ------------------------------------------------------------------

-- La ficha de unos productos, dato por dato, con su origen y su certeza. `get_product_spec_contexts_v1`
-- entrega los valores sin eso.
create function public.product_fit_facts_internal(p_tenant_id uuid, p_product_ids uuid[])
returns table(product_id uuid, facts jsonb) language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select f.subject_id, jsonb_object_agg(d.key, jsonb_build_object('v', said.v, 's', f.source, 'c', case
           when f.confirmed then 'verified' when f.source in ('name_reading', 'inferred') then 'suggested' else 'declared' end))
    from public.spec_facts f
    join public.spec_definitions d on d.id = f.spec_definition_id
    left join lateral (
      select jsonb_agg(v.label order by fv.position) as labels
        from public.spec_fact_values fv join public.spec_definition_values v on v.id = fv.value_id
       where fv.fact_id = f.id and v.label !~* 'desconocid') picked on true
    cross join lateral (select case d.data_type
        when 'number' then to_jsonb(f.value_number) when 'boolean' then to_jsonb(f.value_boolean)
        when 'single_select' then picked.labels->0 when 'multi_select' then picked.labels
        when 'json' then coalesce(f.value_json, to_jsonb(f.value_text)) else to_jsonb(f.value_text) end as v) said
   where f.tenant_id = p_tenant_id and f.subject_type = 'product' and f.subject_id = any (p_product_ids)
     and f.subject_scope is null and said.v is not null and said.v <> 'null'::jsonb
   group by f.subject_id
$$;

-- Los diámetros que puede ser un aro escrito. «29» es uno; «26», seis (Sheldon Brown, «Tire
-- Sizing»). A diferencia de `iso_bsd_candidates_for_wheel_size`, aquí el ambiguo se entrega con
-- todos: no confirma, y sirve para ordenar.
create function public.fit_wheel_sizes_internal(p_label text)
returns jsonb language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  select case regexp_replace(lower(replace(coalesce(p_label, ''), ',', '.')), '[^0-9.bc]', '', 'g')
    when '29' then '[622]' when '700c' then '[622]' when '700' then '[622]'
    when '27.5' then '[584]' when '650b' then '[584]'
    when '28' then '[622, 635, 642]'
    when '26' then '[559, 571, 584, 590, 597, 599]'
    when '24' then '[507, 520, 534, 540, 541, 547]'
    when '20' then '[406, 419, 428, 438, 440, 451]'
    when '18' then '[355, 390, 400]' when '16' then '[305, 317, 337, 340, 349]'
    when '14' then '[254, 279, 288, 298]' when '12' then '[203]'
  end::jsonb
$$;

-- «52-559» o «29x2.1», con su diámetro y su ancho en milímetros. Un ancho en pulgadas es
-- aproximado: 2.1 son 53,34 en la cuenta y 52 o 54 en el costado.
create function public.fit_tire_size_internal(p_text text, p_certainty text, p_source text)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select case when m ? 'lo' or m ? 'bsd' then jsonb_strip_nulls(jsonb_build_object(
      'size', case when m ? 'bsd' then jsonb_build_object('v', m->'bsd', 'c', p_certainty, 's', p_source, 'raw', p_text) end,
      'width', case when m ? 'lo' then jsonb_build_object('v', m->'lo', 'c', p_certainty, 's', p_source, 'raw', p_text,
        'approximate', p_text !~ '\m\d{2,3}\s*-\s*\d{3}\M' and p_text !~* '\m700\s*c?\s*x') end)) end
    from (select public.assistant_tube_measure_internal_v1(
            (regexp_match(p_text, '(\d{2,3}\s*-\s*\d{3}|(?:700\s*c?|650\s*b|\d{2}(?:[.,]\d)?)\s*"?\s*[xX×]\s*\d{1,3}(?:[.,]\d+)?\s*c?)'))[1]) as m) read
$$;

-- La rueda de una bici, para una cámara: lo que se sabe de su neumático, y de dónde. Si el mismo
-- trabajo cambia el neumático, manda el nuevo. `p_at` es cuándo: lo puesto después no cuenta.
create function public.fit_wheel_internal(p_tenant_id uuid, p_bike_id uuid, p_side text, p_job_id uuid, p_at timestamptz)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with fresh as (
    select i.product_id, 1 as turn
      from public.mechanic_job_items i
      join public.product_spec_bindings_internal_v1 b on b.product_id = i.product_id and b.tenant_id = i.tenant_id and b.technical_family = 'tire'
      left join public.mechanic_job_bikes jb on jb.id = i.job_bike_id and jb.tenant_id = i.tenant_id
     where i.tenant_id = p_tenant_id and i.job_id = p_job_id and (jb.bike_id = p_bike_id or i.job_bike_id is null)
       and (p_side is null or i.location_key is null or i.location_key not in ('front', 'rear') or i.location_key = p_side)
  ), fitted as (
    select part.product_id, 2 as turn
      from public.bike_parts_internal(p_tenant_id, array[p_bike_id]) part
     where part.slot_key = 'tire' and part.put_at < p_at and (part.gone_at is null or part.gone_at >= p_at)
       and (p_side is null or part.system_key not in ('front_wheel', 'rear_wheel') or part.system_key = p_side || '_wheel')
  ), tires as (
    select t.turn, f.facts from (select * from fresh union all select * from fitted where not exists (select from fresh)) t
      join public.product_fit_facts_internal(p_tenant_id, (select array_agg(product_id) from (select product_id from fresh union select product_id from fitted) every)) f
        on f.product_id = t.product_id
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
    -- El neumático que se leyó en la foto o que dice la ficha de fábrica.
    select 3, k.key, k.value from sheet cross join lateral jsonb_each(public.fit_tire_size_internal(
      sheet#>>'{photoObservations,tires}', case when sheet->'confirmedObservations' ? 'tires' then 'verified' else 'suggested' end, 'photo')) k
     where sheet#>>'{photoObservations,tires}' is not null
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
       where what = 'valve' or turn = 1 or not exists (select from fresh)
       group by what) by_kind), '{}')
$$;

-- Lo que dice la ficha de unas cámaras.
create function public.fit_tubes_internal(p_tenant_id uuid, p_product_ids uuid[])
returns table(product_id uuid, part jsonb) language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select f.product_id, jsonb_strip_nulls(jsonb_build_object(
      'rows', case when made.v is not null then jsonb_build_object('v', made.v, 'c', f.facts#>>'{tube_fit_rows,c}', 's', f.facts#>>'{tube_fit_rows,s}') end,
      'valve', case when kind.v is not null then jsonb_build_array(f.facts->'valve_standard' || jsonb_build_object('v', kind.v)) end,
      'stem', case when f.facts ? 'valve_length_mm_value' then jsonb_build_array(f.facts->'valve_length_mm_value') end))
    from public.product_fit_facts_internal(p_tenant_id, p_product_ids) f
    left join lateral (
      select jsonb_agg(jsonb_build_object('bsd', (r#>>'{values,bead_seat_diameter_mm}')::numeric,
               'lo', (r#>>'{values,width_min_mm}')::numeric, 'hi', (r#>>'{values,width_max_mm}')::numeric)) as v
        from jsonb_array_elements(case when jsonb_typeof(f.facts#>'{tube_fit_rows,v,rows}') = 'array' then f.facts#>'{tube_fit_rows,v,rows}' else '[]'::jsonb end) r
       where r#>>'{values,bead_seat_diameter_mm}' ~ '^\d+(\.\d+)?$' and r#>>'{values,width_min_mm}' ~ '^\d+(\.\d+)?$'
         and r#>>'{values,width_max_mm}' ~ '^\d+(\.\d+)?$') made on true
    left join lateral (select public.assistant_tube_measure_internal_v1(f.facts#>>'{valve_standard,v}')->>'valve' as v) kind on true
$$;

-- El examen de las cámaras: cada una que se puso, juzgada como si se fuera a elegir, contra todas
-- las que tienen su medida escrita. `better` son las que el cálculo habría puesto antes; `alike`,
-- las que no supo distinguir de ella.
create function public.fit_tube_exam_internal(p_tenant_id uuid, p_since timestamptz)
returns table(job_number text, line_id uuid, product_id uuid, answer jsonb, better integer, alike integer, against integer)
language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with chosen as (
    select j.job_number, i.id, i.product_id, coalesce(j.arrival_date, j.created_at) as at,
           public.fit_wheel_internal(p_tenant_id, coalesce(jb.bike_id, j.bike_id),
             case when i.location_key in ('front', 'rear') then i.location_key end, j.id, coalesce(j.arrival_date, j.created_at)) as wheel
      from public.mechanic_job_items i
      join public.mechanic_jobs j on j.id = i.job_id and j.tenant_id = i.tenant_id
      join public.product_spec_bindings_internal_v1 b on b.product_id = i.product_id and b.tenant_id = i.tenant_id and b.technical_family = 'tube'
      left join public.mechanic_job_bikes jb on jb.id = i.job_bike_id and jb.tenant_id = i.tenant_id
     where i.tenant_id = p_tenant_id and j.deleted_at is null and j.status in ('FINALIZADO', 'ENTREGADO')
       and coalesce(j.arrival_date, j.created_at) >= p_since
       -- Una línea de General no es de ninguna bici.
       and coalesce(jb.bike_id, case when not exists (select from public.mechanic_job_bikes own where own.job_id = j.id) then j.bike_id end) is not null
  ), tubes as (
    select t.product_id, t.part from public.fit_tubes_internal(p_tenant_id, array(
      select b.product_id from public.product_spec_bindings_internal_v1 b join public.products p on p.id = b.product_id and p.tenant_id = b.tenant_id
       where b.tenant_id = p_tenant_id and b.technical_family = 'tube' and p.is_active
      union select c.product_id from chosen c)) t
  ), wheels as (
    select distinct wheel from chosen
  ), judged as (
    select w.wheel, t.product_id, public.fit_judge_internal(jsonb_build_object('family', 'tube', 'wheel', w.wheel, 'part', t.part)) as answer
      from wheels w cross join tubes t
  ), scored as (
    select *, case answer->>'agrees' when 'true' then 100 when 'false' then -100 else 0 end
              + (select count(*) from jsonb_array_elements(answer->'checks') x where x->>'says' in ('yes', 'with')) as score
      from judged
  )
  select c.job_number, c.id, c.product_id, mine.answer,
         (select count(*)::integer from scored s where s.wheel = c.wheel and s.score > mine.score),
         (select count(*)::integer from scored s where s.wheel = c.wheel and s.score = mine.score and s.product_id <> c.product_id),
         (select count(*)::integer from scored s where s.wheel = c.wheel) - 1
    from chosen c join scored mine on mine.wheel = c.wheel and mine.product_id = c.product_id
   order by c.at desc
$$;

revoke all on function public.fit_certainty_internal(text), public.fit_best_internal(jsonb), public.fit_tube_internal(jsonb),
  public.fit_answer_internal(text, jsonb, text), public.fit_judge_internal(jsonb), public.product_fit_facts_internal(uuid, uuid[]),
  public.fit_wheel_sizes_internal(text), public.fit_tire_size_internal(text, text, text),
  public.fit_wheel_internal(uuid, uuid, text, uuid, timestamptz), public.fit_tubes_internal(uuid, uuid[]),
  public.fit_tube_exam_internal(uuid, timestamptz) from public, anon, authenticated, service_role;

commit;
