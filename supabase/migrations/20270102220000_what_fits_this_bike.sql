-- Qué le sirve a esta bici, para mostrarlo en su ficha y para que el asistente conteste con lo mismo.
--
-- El tablero ya se calcula (`bike_fit_board_internal`). Aquí se le pueden pedir todos los repuestos de una pieza, cada dato
-- tiene su nombre en palabras del taller, y el equipo lo puede leer.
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

-- 1. Cada dato, con su nombre -----------------------------------------------------------------
create function public.fit_fact_label_internal(p_fact text)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case regexp_replace(p_fact, '^(\{side\}|front|rear)(?=[A-Z])', '')
    when 'WheelBsdMm' then 'Aro' when 'TireWidthMm' then 'Ancho del neumático' when 'valveType' then 'Válvula'
    when 'MinValveLengthMm' then 'Largo de la válvula' when 'SpokeHoles' then 'Hoyos' when 'SpokeHead' then 'Cabeza del rayo'
    when 'HubSpacingMm' then 'Ancho de la maza' when 'AxleInterface' then 'Eje de la rueda' when 'freehubType' then 'Núcleo'
    when 'RotorMount' then 'Anclaje del disco' when 'RotorSizeMm' then 'Medida del disco' when 'CogCount' then 'Piñones atrás'
    when 'ChainringCount' then 'Platos' when 'largestCogTeeth' then 'Piñón más grande' when 'chainWidthFamily' then 'Ancho del piñón'
    when 'drivetrainPlatform' then 'Sistema de la transmisión' when 'requiredDerailleurCapacityTeeth' then 'Dientes de platos y piñones'
    when 'DerailleurMount' then 'Fijación de la pata de cambio' when 'DerailleurTubeMm' then 'Abrazadera del desviador'
    when 'shiftActuationFamily' then 'Tiro del mando' when 'controlsBarDiameterMm' then 'Manubrio junto al puño'
    when 'handlebarClampMm' then 'Manubrio al centro' when 'gripFreeLengthMm' then 'Espacio para el puño'
    when 'bottomBracketFamily' then 'Caja del motor' when 'bbShellWidthMm' then 'Ancho de la caja' when 'spindleInterface' then 'Eje de las bielas'
    when 'spindleLengthMm' then 'Largo del eje' when 'pedalThread' then 'Rosca del pedal' when 'chainringBcdMm' then 'Círculo de pernos del plato'
    when 'BrakePadShape' then 'Forma de la pastilla' when 'RotorPadCompounds' then 'Pastilla que admite el disco'
    when 'RimPadStudType' then 'Fijación del patín' when 'BrakeMount' then 'Anclaje del freno' when 'BrakeFluidType' then 'Líquido de freno'
    when 'BrakeCablePull' then 'Tiro del freno' when 'BrakeCableHead' then 'Cabeza de la piola' when 'rimBrakeFamily' then 'Tipo de freno'
    when 'steererFit' then 'Tubo de la horquilla' when 'steererThreaded' then 'Horquilla con hilo' when 'quillDiameterMm' then 'Espiga de la tee'
    when 'headsetUpperShis' then 'Dirección, arriba' when 'headsetLowerShis' then 'Dirección, abajo'
    when 'seatTubeBoreMm' then 'Tubo del asiento, por dentro' when 'seatTubeOuterDiameterMm' then 'Tubo del asiento, por fuera'
    when 'seatpostDiameterMm' then 'Diámetro de la tija' when 'side' then 'Lado' end
$$;

-- 2. El aro se dice como en el taller, con su medida al lado -----------------------------------
select pg_temp.patch_function('public.fit_phrase_internal(text,jsonb,jsonb)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$  if p_key like '%WheelBsdMm' then return token; end if;$old$,
$new$  if p_key like '%WheelBsdMm' then
    return coalesce((select r.says || ' (' || token || ')' from (values ('622','Aro 29 o 700C'),('584','Aro 27,5'),('559','Aro 26'),('507','Aro 24'),
      ('406','Aro 20'),('305','Aro 16'),('355','Aro 18'),('254','Aro 14'),('203','Aro 12'),('451','Aro 20 angosto'),('349','Aro 16 angosto'),
      ('540','Aro 24 angosto'),('630','Aro 27'),('571','650C'),('590','26 × 1 3/8')) r(bsd,says) where r.bsd = token), token || ' mm');
  end if;$new$)));

-- La cadena que llevaba dice qué cadena va, pero lo que alguien contó o dice el modelo vale más.
select pg_temp.patch_function('public.fit_sources_internal(uuid,uuid,uuid,timestamptz,jsonb)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    select distinct k,case when fresh then 1 else 2 end as turn,
           origin || item$old$,
$new$    select distinct k,case when family = 'chain' and k = 'rearCogCount' then 6 when fresh then 1 else 2 end as turn,
           origin || item$new$)));

-- 3. El tablero, entero o de una sola pieza --------------------------------------------------
-- Una pieza coincide si nada la contradice y su ficha dice lo que decide. Una cámara de carretilla con la misma válvula, no.
do $one$
declare
  v_source text := pg_get_functiondef('public.bike_fit_board_internal(uuid,uuid)'::regprocedure);
  pair jsonb;
begin
  for pair in select value from jsonb_array_elements(jsonb_build_array(
    jsonb_build_array('public.bike_fit_board_internal(p_tenant_id uuid, p_bike_id uuid)',
                      'public.bike_fit_board_internal(p_tenant_id uuid, p_bike_id uuid, p_family text default null)'),
    jsonb_build_array($old$    select distinct family from public.fit_unions where is_active union select unnest(array['tube','chain'])
$old$, $new$    select j.family from (select distinct family from public.fit_unions where is_active union select unnest(array['tube','chain'])) j
     where p_family is null or j.family = p_family
$new$),
    jsonb_build_array('filter(where n<=6) as products', 'filter(where n <= case when p_family is null then 6 else 60 end) as products'),
    jsonb_build_array($old$           j.answer->>'verdict' as verdict,
           row_number()$old$, $new$           j.answer->>'verdict' as verdict, told.hit,
           row_number()$new$),
    jsonb_build_array($old$             case j.answer->>'verdict' when 'fits' then 0 when 'conditional' then 1 when 'no' then 5
               else case when j.answer->>'offer' = 'true' then 2 when j.answer->>'agrees'='false' then 4 else 3 end end,$old$,
                      $new$             case j.answer->>'verdict' when 'fits' then 0 when 'conditional' then 1 when 'no' then 6
               else case when told.hit and j.answer->>'offer' = 'true' then 2 when told.hit then 3 when j.answer->>'agrees'='false' then 5 else 4 end end,$new$),
    jsonb_build_array($old$           p(product_id uuid,name text,price numeric,stock integer)
$old$, $new$           p(product_id uuid,name text,price numeric,stock integer)
      cross join lateral (select j.answer->>'verdict' = 'unknown' and j.answer->>'agrees' = 'true' and not exists (
        select from jsonb_array_elements(j.answer->'checks') x
         where x->>'says' = 'missing' and x->>'who' = 'part' and coalesce(x->>'weight','stops') = 'stops') as hit) told
$new$),
    jsonb_build_array($old$count(*) filter (where verdict='unknown' and answer->>'agrees'='true') as agree,$old$, $new$count(*) filter (where hit) as agree,$new$),
    jsonb_build_array($old$(verdict in ('fits','conditional') or verdict='unknown' and answer->>'agrees'='true')) as in_stock$old$, $new$(verdict in ('fits','conditional') or hit)) as in_stock$new$),
    jsonb_build_array($old$count(*) filter (where verdict='conflict' or verdict='unknown' and answer->>'agrees' is null) as pending,$old$,
                      $new$count(*) filter (where verdict='conflict' or verdict='unknown' and not hit and answer->>'agrees' is distinct from 'false') as pending,$new$),
    jsonb_build_array($old$              'stock',stock,'used',used,'answer',answer) order by n)$old$, $new$              'stock',stock,'used',used,'hit',hit,'answer',answer) order by n)$new$))) loop
    if position(pair ->> 0 in v_source) = 0 then raise exception 'No está en el tablero: %', left(pair ->> 0, 100); end if;
    v_source := replace(v_source, pair ->> 0, pair ->> 1);
  end loop;
  drop function public.bike_fit_board_internal(uuid, uuid);
  execute v_source;
end $one$;
revoke all on function public.bike_fit_board_internal(uuid, uuid, text), public.fit_fact_label_internal(text) from public, anon, authenticated;

-- 4. Lo que lee el equipo --------------------------------------------------------------------
create function public.bike_fit_board_v1(p_bike_id uuid, p_family text default null)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_board jsonb;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'bike_fit_forbidden';
  end if;
  v_board := public.bike_fit_board_internal(v_tenant, p_bike_id, p_family);
  if v_board is null then raise exception using errcode = 'P0002', message = 'bike_not_found'; end if;
  return jsonb_build_object('bike_id', p_bike_id, 'family', p_family, 'parts', coalesce((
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
             'ask', f ->> 'ask',
             'products', case when p_family is not null then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'product_id', p ->> 'product_id', 'name', p ->> 'name', 'sku', product.sku, 'price', p -> 'price', 'stock', p -> 'stock', 'used', p -> 'used',
                        'image_url', coalesce(nullif(product.image_url_optimized, ''), product.image_url),
                        'verdict', case when p -> 'hit' = 'true' then 'matches' else p #>> '{answer,verdict}' end,
                        'marks', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('label', coalesce(public.fit_fact_label_internal(
                                             coalesce(c ->> 'fact', case c ->> 'check' when 'size' then 'rearWheelBsdMm' when 'width' then 'rearTireWidthMm' when 'valve' then 'valveType'
                                               when 'stem' then 'rearMinValveLengthMm' when 'cogs' then 'rearCogCount' when 'cog_width' then 'chainWidthFamily' end)), c ->> 'check'),
                                             'says', c ->> 'says', 'who', c ->> 'who', 'solve', case when c ->> 'says' in ('no', 'with') then c ->> 'solve' end)))
                                    from jsonb_array_elements(p #> '{answer,checks}') c))) order by n)
                 from jsonb_array_elements(f -> 'products') with ordinality x(p, n)
                 join public.products product on product.id = (p ->> 'product_id')::uuid and product.tenant_id = v_tenant
                where p #>> '{answer,verdict}' <> 'no' and p #>> '{answer,agrees}' is distinct from 'false') end))
             order by place.turn, place.n, f ->> 'side')
      from jsonb_array_elements(v_board -> 'families') f
      join (values ('wheels', 1, array['tube','tire','rim','spoke','hub','wheel','valve_small_part','pump']),
                   ('drivetrain', 2, array['chain','cassette','freewheel','rear_derailleur','front_derailleur','shifter','brake_shift_combined_control','chainring']),
                   ('bottom_bracket', 3, array['bottom_bracket','pedal']),
                   ('brakes', 4, array['brake_pad','rotor','brake_caliper','brake_mount_adapter','brake_lever','control_cable','brake_fluid','rim_brake']),
                   ('cockpit', 5, array['headset','fork','stem','handlebar','grip','seatpost','seat_clamp','seatpost_shim'])) s(system, turn, families) on true
      cross join lateral (select s.system, s.turn, array_position(s.families, f ->> 'family') as n) place
     where place.n is not null), '[]'::jsonb));
end $$;
revoke all on function public.bike_fit_board_v1(uuid, text) from public, anon;
grant execute on function public.bike_fit_board_v1(uuid, text) to authenticated;
comment on function public.bike_fit_board_v1(uuid, text) is
  'Qué repuestos le sirven a una bici: por pieza, qué lleva, cuántos coinciden, cuántos hay y qué falta saber. Con p_family, también los productos.';

commit;
