-- Lo normal en una bici así, cuando nadie lo ha medido. Un mecánico no pregunta con qué rosca va el pedal de una de cerro: sabe que es 9/16.
--
-- Cada norma dice qué tiene que cumplir la bici y qué dato se sigue. Se usa sólo si nadie dijo ese dato, entra como supuesto (ordena los
-- repuestos y no confirma ninguno) y se examina sola cada madrugada con lo que el taller midió: si baja de nueve de cada diez, deja de
-- usarse. Agregar una norma es agregar una fila.
begin;
set local lock_timeout = '4s';

create table public.bike_norms (
  id text primary key check (id ~ '^[a-z0-9-]{3,60}$'),
  needs jsonb not null check (jsonb_typeof(needs) = 'object'),
  fact text not null,
  value jsonb,
  same_as text,
  says text not null check (length(says) between 10 and 160),
  source text not null,
  place integer not null,
  is_active boolean not null default true,
  seen integer not null default 0 check (seen >= 0),
  agreed integer not null default 0 check (agreed between 0 and seen),
  holds boolean not null default true,
  checked_at timestamptz,
  check ((value is null) <> (same_as is null))
);
comment on table public.bike_norms is
  'Si la bici cumple needs, lo normal es que fact valga value (o lo mismo que same_as). seen y agreed: cuántas bicis medidas la cumplen; holds se apaga sola bajo 90 %.';
comment on column public.bike_norms.is_active is 'El interruptor de una persona. holds es el de las medidas.';
alter table public.bike_norms enable row level security;
revoke all on public.bike_norms from public, anon, authenticated;

insert into public.bike_norms (id, needs, fact, value, same_as, says, source, place) values
  ('mandos-plano', '{"bikeType": ["mountain", "mountain_hardtail", "hybrid", "paseo", "bmx"]}', 'controlsBarDiameterMm', '22.2', null, 'Con manubrio plano, los mandos y los puños van en 22,2 mm.', 'manubrio-potencia-y-tija.md', 1),
  ('mandos-curvo', '{"bikeType": ["road"]}', 'controlsBarDiameterMm', '23.8', null, 'Con manubrio de ruta, las manillas van en 23,8 mm.', 'https://www.sheldonbrown.com/cribsheet-handlebars.html', 2),
  ('tee-centro-cerro', '{"bikeType": ["mountain", "mountain_hardtail"], "frontWheelBsdMm": [622, 584]}', 'handlebarClampMm', '31.8', null, 'En una de cerro aro 27,5 o 29, la tee toma el manubrio en 31,8 mm.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 3),
  ('pedal-una-pieza', '{"spindleInterface": ["one_piece"]}', 'pedalThread', '"1/2"', null, 'El volante de una pieza lleva pedal de 1/2.', 'https://www.sheldonbrown.com/pedals.html', 4),
  ('pedal-tres-piezas', '{"spindleInterface": ["square_jis", "square_iso", "square_taper", "hollowtech_24", "sram_gxp", "sram_dub", "isis", "octalink"]}', 'pedalThread', '"9/16"', null, 'El volante de tres piezas lleva pedal de 9/16.', 'https://www.sheldonbrown.com/pedals.html', 5),
  ('pedal-adulto', '{"bikeType": ["mountain", "mountain_hardtail", "road", "gravel", "hybrid"]}', 'pedalThread', '"9/16"', null, 'Una bici de adulto lleva pedal de 9/16.', 'https://www.sheldonbrown.com/pedals.html', 6),
  ('piola-llanta-plano', '{"rimBrakeFamily": ["v_brake", "cantilever", "u_brake"], "bikeType": ["mountain", "mountain_hardtail", "hybrid", "paseo", "bmx"]}', '{side}BrakeCableHead', '"Barril (MTB / manillas planas)"', null, 'La manilla de manubrio plano lleva piola con cabeza de barril.', 'https://www.sheldonbrown.com/cables.html', 7),
  ('piola-disco-plano', '{"brakeType": ["mechanical_disc"], "bikeType": ["mountain", "mountain_hardtail", "hybrid", "paseo", "bmx"]}', '{side}BrakeCableHead', '"Barril (MTB / manillas planas)"', null, 'La manilla de manubrio plano lleva piola con cabeza de barril.', 'https://www.sheldonbrown.com/cables.html', 8),
  ('piola-llanta-ruta', '{"rimBrakeFamily": ["cantilever", "road_caliper_short_reach", "road_caliper_long_reach"], "bikeType": ["road"]}', '{side}BrakeCableHead', '"Pera (ruta)"', null, 'La manilla de ruta lleva piola con cabeza de pera.', 'https://www.sheldonbrown.com/cables.html', 9),
  ('piola-disco-ruta', '{"brakeType": ["mechanical_disc"], "bikeType": ["road"]}', '{side}BrakeCableHead', '"Pera (ruta)"', null, 'La manilla de ruta lleva piola con cabeza de pera.', 'https://www.sheldonbrown.com/cables.html', 10),
  ('tiro-vbrake', '{"rimBrakeFamily": ["v_brake"], "bikeType": ["mountain", "mountain_hardtail", "hybrid", "paseo", "bmx"]}', '{side}BrakeCablePull', '"Tiro largo (V-brake / disco mecánico tiro largo)"', null, 'El V-brake lleva manilla de tiro largo.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 11),
  ('patin-vbrake', '{"rimBrakeFamily": ["v_brake"]}', '{side}RimPadStudType', '"Espárrago roscado"', null, 'El patín de V-brake va con espárrago con hilo.', 'https://www.sheldonbrown.com/canti-direct.html', 12),
  ('patin-herradura', '{"rimBrakeFamily": ["road_caliper_short_reach"]}', '{side}RimPadStudType', '"Perno de ruta"', null, 'El patín de herradura va con perno.', 'https://www.parktool.com/en-int/blog/repair-help/brake-pad-replacement-rim-brakes', 13),
  ('pastilla-hidraulico-cerro', '{"bikeType": ["mountain", "mountain_hardtail"], "brakeType": ["hydraulic_disc"], "rearCogCount": [6, 7, 8, 9]}', '{side}BrakePadShape', '"B01S"', null, 'En una de cerro de 6 a 9 piñones con disco hidráulico, la pastilla es B01S.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 14),
  ('seis-pernos-atras', '{"bikeType": ["mountain", "mountain_hardtail"], "brakeType": ["mechanical_disc", "hydraulic_disc"], "rearCogCount": [6, 7, 8]}', 'rearRotorMount', '"six_bolt"', null, 'En una de cerro de 6 a 8 piñones, el disco va con seis pernos.', 'https://www.specialized.com/cl/es/rockhopper-sport-de-hombre/p/154445', 15),
  ('seis-pernos-adelante', '{"bikeType": ["mountain", "mountain_hardtail"], "brakeType": ["mechanical_disc", "hydraulic_disc"], "rearCogCount": [6, 7, 8]}', 'frontRotorMount', '"six_bolt"', null, 'En una de cerro de 6 a 8 piñones, el disco va con seis pernos.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 16),
  ('maza-trasera-135', '{"bikeType": ["mountain", "mountain_hardtail"], "rearCogCount": [6, 7, 8, 9]}', 'rearHubSpacingMm', '135', null, 'En una de cerro de 6 a 9 piñones, la maza trasera mide 135 mm.', 'https://www.giant-bicycles.com/es/talon-3-2025', 17),
  ('maza-delantera-100', '{"bikeType": ["mountain", "mountain_hardtail"], "rearCogCount": [6, 7, 8, 9], "frontChainringCount": [2, 3]}', 'frontHubSpacingMm', '100', null, 'En una de cerro con dos o tres platos, la maza delantera mide 100 mm.', 'mazas-ejes-y-espaciado.md', 18),
  ('nucleo-5-6', '{"rearCogCount": [5, 6]}', 'freehubType', '"threaded_freewheel"', null, 'Con 5 o 6 piñones, el piñón va a rosca.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 19),
  ('nucleo-8', '{"rearCogCount": [8]}', 'freehubType', '"shimano_hg"', null, 'Con 8 piñones, el cassette va en núcleo HG.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 20),
  ('nucleo-9-10', '{"bikeType": ["mountain", "mountain_hardtail"], "rearCogCount": [9, 10]}', 'freehubType', '"shimano_hg"', null, 'En una de cerro de 9 o 10 piñones, el cassette va en núcleo HG.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 21),
  ('motor-cuadrado', '{"bikeType": ["mountain", "mountain_hardtail", "paseo", "hybrid"], "frontChainringCount": [2, 3], "rearCogCount": [6, 7, 8]}', 'spindleInterface', '["square_jis", "square_taper", "square_iso"]', null, 'Con dos o tres platos y hasta 8 piñones, el motor es de eje cuadrado.', 'https://si.shimano.com/en/pdfs/si/6UAFA/SI-6UAFA-003-ENG.pdf#page=1', 22),
  ('motor-rosca-inglesa', '{"bikeType": ["mountain", "mountain_hardtail", "paseo", "hybrid"], "frontChainringCount": [2, 3], "rearCogCount": [6, 7, 8]}', 'bottomBracketFamily', '"bsa_threaded"', null, 'Con dos o tres platos y hasta 8 piñones, la caja lleva hilo inglés.', 'pedalier.md', 23),
  ('motor-caja', '{"bikeType": ["mountain", "mountain_hardtail", "paseo", "hybrid"], "frontChainringCount": [2, 3], "rearCogCount": [6, 7, 8]}', 'bbShellWidthMm', '[68, 73]', null, 'Con dos o tres platos y hasta 8 piñones, la caja mide 68 o 73 mm.', 'pedalier.md', 24),
  ('direccion-conica-sin-hilo', '{"steererFit": ["tapered_1_1_8_1_5"]}', 'steererThreaded', 'false', null, 'La horquilla de tubo cónico va sin hilo.', 'https://www.parktool.com/en-int/blog/repair-help/standardized-headset-identification-system', 25),
  ('direccion-recta-cerro', '{"bikeType": ["mountain", "mountain_hardtail"], "rearCogCount": [6, 7, 8]}', 'steererFit', '"straight_1_1_8"', null, 'En una de cerro de 6 a 8 piñones, la horquilla lleva tubo recto de 1 1/8.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 26),
  ('tija-desde-cuadro', '{}', 'seatpostDiameterMm', null, 'seatTubeBoreMm', 'La tija mide lo que el cuadro por dentro.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 27),
  ('tiro-shimano-6-9', '{"bikeType": ["mountain", "mountain_hardtail", "hybrid", "paseo", "bmx", "child"], "rearCogCount": [6, 7, 8, 9]}', 'shiftActuationFamily', '"shimano_sis_6_9"', null, 'Con 6 a 9 piñones, el mando tira como Shimano.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 28),
  ('pata-a-la-postiza', '{"bikeType": ["mountain", "mountain_hardtail"], "rearCogCount": [8, 9, 10, 11, 12]}', 'rearDerailleurMount', '"Pata/postiza estándar"', null, 'En una de cerro de 8 o más piñones, la pata de cambio va a la postiza.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 29),
  ('pinon-grande', '{"bikeType": ["mountain", "mountain_hardtail"], "frontChainringCount": [2, 3], "rearCogCount": [6, 7, 8]}', 'largestCogTeeth', '[28, 30, 32, 34]', null, 'Con dos o tres platos y hasta 8 piñones, el piñón más grande tiene de 28 a 34 dientes.', 'Fichas de fábrica de los modelos del taller, 2027-01-02', 30);

-- Una norma no puede decir algo que la ficha de la bici no acepta.
do $check$
declare bad text;
begin
  select string_agg(n.id, ', ') into bad from public.bike_norms n cross join (values ('front'), ('rear')) s(side)
   where n.value is not null and exists (select from jsonb_array_elements(case when jsonb_typeof(n.value) = 'array' then n.value else jsonb_build_array(n.value) end) v
           where not public.bike_fact_valid_internal(replace(n.fact, '{side}', s.side), v));
  if bad is not null then raise exception 'Normas fuera de la lista: %', bad; end if;
end $check$;

create function public.fit_usual_internal(p_type text, p_data jsonb)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with known as materialized (
    select d.key as k, d.value #> '{0,v}' as v from jsonb_each(coalesce(p_data, '{}')) d where jsonb_typeof(d.value) = 'array' and d.value -> 0 ? 'v'
    union all
    select 'bikeType', to_jsonb(p_type) where nullif(p_type, '') is not null and not coalesce(p_data, '{}') ? 'bikeType'
  ), hit as (
    select distinct on (w.k) w.k, coalesce(n.value, same.v) as v, n.id, n.says
      from public.bike_norms n
      cross join (values ('front'), ('rear')) s(side)
      cross join lateral (select replace(n.fact, '{side}', s.side) as k) w
      left join known same on same.k = replace(n.same_as, '{side}', s.side)
     where n.is_active and n.holds and (s.side = 'front' or n.fact like '%{side}%')
       and not coalesce(p_data, '{}') ? w.k and coalesce(n.value, same.v) is not null
       -- Un dato con dos valores posibles cumple si los dos están permitidos.
       and not exists (select from jsonb_each(n.needs) need where not exists (
             select from known x where x.k = replace(need.key, '{side}', s.side)
                and need.value @> case when jsonb_typeof(x.v) = 'array' then x.v else jsonb_build_array(x.v) end))
     order by w.k, n.place
  )
  select coalesce(p_data, '{}') || coalesce(jsonb_object_agg(k, jsonb_build_array(jsonb_build_object(
           'v', v, 's', 'usual', 'c', 'suggested', 'turn', 8, 'because', jsonb_build_object('usual', id, 'says', says)))), '{}') from hit
$$;

-- El ancho de las mazas vive en columnas de la bici y el cálculo no lo miraba: lo daba por no medido.
do $hubs$
declare
  v_source text := pg_get_functiondef('public.fit_sources_internal(uuid,uuid,uuid,timestamptz,jsonb)'::regprocedure);
  v_old constant text := $old$select b.wheel_size,b.bike_type,coalesce(p.technical_profile,'{}') as sheet$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then raise exception 'La ficha no es la esperada'; end if;
  execute replace(v_source, v_old, $new$select b.wheel_size,b.bike_type,coalesce(p.technical_profile,'{}') || jsonb_build_object('values',
             coalesce(p.technical_profile->'values','{}') || jsonb_strip_nulls(jsonb_build_object(
               'frontHubSpacingMm',b.front_hub_spacing_mm,'rearHubSpacingMm',b.rear_hub_spacing_mm))) as sheet$new$);
end $hubs$;

-- Lo que se sabe de la bici sigue igual: lo normal entra al final, sólo donde no hay nada.
alter function public.fit_sources_internal(uuid, uuid, uuid, timestamptz, jsonb) rename to fit_noted_sources_internal;
create function public.fit_sources_internal(p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamptz, p_worn jsonb)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select public.fit_usual_internal((select b.bike_type from public.bikes b where b.tenant_id = p_tenant_id and b.id = p_bike_id),
                                   public.fit_noted_sources_internal(p_tenant_id, p_bike_id, p_job_id, p_at, p_worn))
$$;

alter function public.fit_told_internal(uuid, jsonb) rename to fit_told_noted_internal;
create function public.fit_told_internal(p_tenant_id uuid, p_told jsonb)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select public.fit_usual_internal(coalesce(
           p_told #>> '{facts,bikeType}',
           (select s.facts #>> '{bikeType,v}' from public.bike_model_sheets s where s.model_id = (p_told ->> 'model_id')::uuid and s.facts ? 'bikeType' order by s.wheel_size limit 1),
           (select b.bike_type from public.bikes b where b.tenant_id = p_tenant_id and b.model_id = (p_told ->> 'model_id')::uuid and b.bike_type <> ''
             group by 1 order by count(*) desc, 1 limit 1)),
         public.fit_told_noted_internal(p_tenant_id, p_told))
$$;

do $origin$
declare
  v_source text := pg_get_functiondef('public.fit_origin_internal(jsonb)'::regprocedure);
  v_old constant text := $old$when p_known ->> 's' = 'photo' then 'Foto'$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then raise exception 'El origen no es el esperado'; end if;
  execute replace(v_source, v_old, v_old || $new$ when p_known ->> 's' = 'usual' then 'Lo normal'$new$);
end $origin$;

-- Las formas de pastilla que faltaban, vistas en los frenos que traen de fábrica las bicis del taller.
-- La K de Shimano, de ruta, estaba junto con la G, que es otra forma.
select public.spec_definitions_adjust_internal_v1($pads$[{"k": "pad_shape_code", "options": [
  {"v": "Shimano K05S", "d": "K05S (Shimano de ruta y gravel; con aletas, L04C y L05A)", "r": ["k02s", "k03s", "k04s", "k05s", "k03ti", "l03a", "l04c", "l05a"]},
  {"v": "Tektro N11.11", "d": "N11.11 (Tektro IO y Novela antiguas)", "r": ["n11.11"]},
  {"v": "Tektro IOX.11", "d": "IOX.11 (Tektro Novela nueva, IOX y Lyra)", "r": ["iox.11", "l10.11"]},
  {"v": "SRAM Code", "d": "SRAM Code, DB8 y Guide RE (grande)", "r": ["sram code", "sram db8", "sram db6", "sram db4", "guide re", "g2 re"]},
  {"v": "SRAM HRD", "d": "SRAM de ruta y Level monobloque (chica asimétrica)", "r": ["sram hrd", "sram red", "sram force", "hydror"]},
  {"v": "Hayes CX y MX", "d": "Hayes CX, MX y Sole; Bengal PH02", "r": ["hayes cx", "hayes mx", "hayes sole", "ph02"]},
  {"v": "Hayes HFX-9", "d": "Hayes HFX-9 y Promax DSK-908", "r": ["hfx", "dsk-908"]},
  {"v": "Hayes Ryde", "d": "Hayes Dyno, Radar y Ryde", "r": ["hayes dyno", "hayes radar", "hayes ryde", "stroker ryde"]}]}]$pads$::jsonb);
update public.spec_definition_values v set reading_terms = array(select t from unnest(v.reading_terms) t where t not in ('k02s', 'k03s', 'l03a', 'l05a')), updated_at = now()
 where v.code = 'shimano_g03s_y_j04c' and v.tenant_id is null;

create or replace function public.bike_fact_valid_internal(p_key text, p_value jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select coalesce(case
    when p_key in ('frontWheelBsdMm', 'rearWheelBsdMm') then p_value in
      ('152', '203', '254', '279', '288', '298', '305', '317', '337', '340', '349', '355', '390', '400', '406', '419', '428', '438', '440',
       '451', '457', '507', '520', '534', '540', '541', '547', '559', '571', '584', '590', '597', '599', '622', '630', '635', '642')
    when p_key in ('frontSpokeHoles', 'rearSpokeHoles') then p_value in ('16', '18', '20', '24', '28', '32', '36', '40', '48')
    when p_key in ('frontRotorSizeMm', 'rearRotorSizeMm') then p_value in ('140', '160', '180', '183', '185', '200', '203', '220')
    when p_key in ('frontRotorMount', 'rearRotorMount') then p_value in ('"six_bolt"', '"centerlock"')
    when p_key = 'frontHubSpacingMm' then p_value in ('70', '74', '80', '89', '90', '91', '93', '95', '96', '100', '110', '135', '150')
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
      ('square_jis', 'square_iso', 'square_taper', 'hollowtech_24', 'sram_gxp', 'sram_dub', 'isis', 'octalink', 'bmx_19', 'bmx_22', 'bmx_24', 'one_piece')
    when p_key = 'steererFit' then p_value #>> '{}' in
      ('straight_1', 'straight_1_1_8', 'straight_1_1_4', 'straight_1_5', 'tapered_1_1_8_1_5')
    when p_key in ('headsetUpperShis', 'headsetLowerShis') then p_value #>> '{}' ~ '^(ZS|EC|IS)\d{2}(/\d{2}(\.\d)?)?$'
    when p_key = 'handlebarClampMm' then p_value in ('22.2', '25.4', '25.8', '26', '26.4', '31.8', '35')
    when p_key = 'controlsBarDiameterMm' then p_value in ('12.7', '15.5', '19', '22.2', '23.5', '23.8', '24', '24.2')
    when p_key = 'seatpostDiameterMm' then jsonb_typeof(p_value) = 'number' and (p_value #>> '{}')::numeric between 22 and 34.9
    when p_key = 'seatpostKind' then p_value in ('"rigid"', '"suspension"', '"dropper"')
    when p_key = 'suspensionLayout' then p_value in ('"rigid"', '"front_suspension"', '"full_suspension"')
    when p_key in ('frontSpokeLengthMm', 'rearSpokeLengthMm') then jsonb_typeof(p_value) = 'number' and p_value >= '50'::jsonb and p_value <= '330'::jsonb
    when p_key in ('frontSpokeHead', 'rearSpokeHead') then p_value in ('"J-Bend"', '"Straight Pull"')
    when p_key in ('frontTireWidthMm', 'rearTireWidthMm') then p_value in ('18', '20', '23', '25', '26', '28', '30', '32', '33', '35', '37', '38', '40', '42', '44', '45', '47', '50', '52', '54', '55', '56', '57', '58', '59', '60', '61', '62', '64', '65')
    when p_key in ('frontMinValveLengthMm', 'rearMinValveLengthMm') then
      jsonb_typeof(p_value) = 'number' and p_value > '0'::jsonb
    when p_key = 'rearCogCount' then p_value in ('1', '5', '6', '7', '8', '9', '10', '11', '12', '13')
    when p_key = 'frontChainringCount' then p_value in ('1', '2', '3')
    when p_key = 'rearDerailleurMount' then p_value in ('"Con uña / claw"', '"Direct mount"', '"Pata/postiza estándar"')
    when p_key = 'frontDerailleurTubeMm' then p_value in ('28.6', '31.8', '34.9')
    when p_key = 'spindleLengthMm' then p_value in ('103', '107', '108', '109', '109.5', '110', '110.5', '111', '113', '113.5', '115', '116', '117.5', '118', '118.5', '119', '120', '121', '122', '122.5', '123', '124', '124.5', '125', '125.5', '126', '127', '127.5', '128', '131')
    when p_key = 'pedalThread' then p_value in ('"1/2"', '"9/16"')
    when p_key = 'chainringBcdMm' then p_value in ('58', '64', '68', '74', '76', '80', '88', '94', '96', '104', '107', '110', '120', '130', '135')
    when p_key = 'shiftActuationFamily' then p_value in ('"shimano_sis_6_9"', '"shimano_dynasys_10"', '"shimano_dynasys_11_12"', '"shimano_linkglide"', '"shimano_road"', '"sram_exact"', '"sram_x_actuation"', '"sram_axs_road"', '"sram_t_type"', '"campagnolo"', '"microshift_advent"', '"friction_universal"')
    when p_key = 'largestCogTeeth' then p_value in ('14', '15', '16', '17', '18', '19', '20', '21', '22', '23', '24', '25', '26', '27', '28', '29', '30', '32', '34', '36', '38', '40', '42', '44', '46', '48', '50', '51', '52')
    when p_key = 'requiredDerailleurCapacityTeeth' then
      jsonb_typeof(p_value) = 'number' and (p_value #>> '{}') ~ '^[0-9]+([.]0+)?$'
    when p_key in ('frontBrakePadShape', 'rearBrakePadShape') then p_value in ('"B01S"', '"Zoom"', '"Avid BB5"', '"Avid BB7 y Juicy"', '"A01S"', '"Shimano D03S"', '"SRAM Guide y G2"', '"Magura MT de 2 pistones"', '"Redonda de 23,5 mm"', '"SRAM Level y DB"', '"Shimano G03S y J04C"', '"MJ-944"', '"Shimano K05S"', '"Tektro N11.11"', '"Tektro IOX.11"', '"SRAM Code"', '"SRAM HRD"', '"Hayes CX y MX"', '"Hayes HFX-9"', '"Hayes Ryde"')
    when p_key in ('frontRotorPadCompounds', 'rearRotorPadCompounds') then p_value in ('"Sólo resina"', '"Resina o metálica"')
      or (jsonb_typeof(p_value) = 'array' and p_value <> '[]' and p_value <@ '["Sólo resina","Resina o metálica"]'::jsonb)
    when p_key in ('frontRimPadStudType', 'rearRimPadStudType') then p_value in ('"Espárrago roscado"', '"Poste liso"', '"Perno de ruta"')
    when p_key in ('frontBrakeMount', 'rearBrakeMount') then p_value in ('"International Standard"', '"Post Mount"', '"Flat Mount"')
    when p_key in ('frontBrakeCablePull', 'rearBrakeCablePull') then p_value in ('"Tiro largo (V-brake / disco mecánico tiro largo)"', '"Tiro corto (ruta / cantilever / caliper)"')
    when p_key in ('frontBrakeCableHead', 'rearBrakeCableHead') then p_value in ('"Barril (MTB / manillas planas)"', '"Pera (ruta)"')
    when p_key in ('frontBrakeFluidType', 'rearBrakeFluidType') then p_value in ('"aceite_mineral"', '"dot_4"', '"dot_5_1"')
    when p_key = 'steererThreaded' then jsonb_typeof(p_value) = 'boolean'
    when p_key = 'quillDiameterMm' then p_value in ('21.1', '22', '22.2', '25.4', '28.6')
    when p_key = 'seatTubeBoreMm' then p_value in ('22', '22.2', '24', '25', '25.4', '25.6', '25.8', '26', '26.2', '26.4', '26.6', '26.8', '27', '27.2', '27.4', '27.6', '27.8', '28', '28.6', '29.4', '29.6', '29.8', '30', '30.2', '30.4', '30.6', '30.8', '30.9', '31.4', '31.6', '31.8', '32', '33.9', '34.9')
    when p_key = 'seatTubeOuterDiameterMm' then p_value in ('25.4', '28.6', '29.8', '30', '31.8', '34.9', '36.4', '38.6', '40')
    when p_key = 'gripFreeLengthMm' then jsonb_typeof(p_value) = 'number' and p_value > '0'::jsonb and p_value <= '300'::jsonb
  end, false)
$$;

do $label$
declare
  v_source text := pg_get_functiondef('public.fit_fact_label_internal(text)'::regprocedure);
  v_old constant text := $old$when 'SpokeHead' then 'Cabeza del rayo'$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then raise exception 'Los nombres no son los esperados'; end if;
  execute replace(v_source, v_old, v_old || $new$ when 'SpokeLengthMm' then 'Largo del rayo'$new$);
end $label$;

-- Lo que decide un rayo es su largo, y no se comparaba: con saber que es con codo, servían los 57. El codo se ve, no se pregunta.
insert into public.fit_unions (key, family, field, fact, compares, slack, weight, reads, says, solves, asks, sources, place, confirm_detail, if_known)
values ('rayo-largo', 'spoke', 'spoke_length_mm', '{side}SpokeLengthMm', 'same', 1, 'stops', '{}', 'El rayo nuevo mide lo mismo que el que sale.',
  'Mide uno sano del mismo lado de la rueda: atrás, los del lado del piñón son más cortos.', '¿Cuánto mide un rayo sano de ese lado, del codo a la punta?',
  '["https://www.parktool.com/en-us/blog/repair-help/determining-spoke-length-for-wheel-building"]', 6, '[]', false);
update public.fit_unions set if_known = true, place = 7 where key = 'rayo-anclaje';
-- Las formas nuevas se comparan consigo mismas.
update public.fit_unions u set reads = u.reads || (select jsonb_object_agg(v.label, v.label) from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
   where d.key = 'pad_shape_code' and d.tenant_id is null and v.tenant_id is null and v.is_active
     and v.label in ('Shimano K05S', 'Tektro N11.11', 'Tektro IOX.11', 'SRAM Code', 'SRAM HRD', 'Hayes CX y MX', 'Hayes HFX-9', 'Hayes Ryde'))
 where u.key = 'pastilla-forma';
-- El largo del puño importa sólo si hay un mando que lo acorta: no se pregunta.
update public.fit_unions set if_known = true where key = 'puno-manubrio-largo';
-- Una tija se cambia por otra de la misma medida, y eso es lo que dice la ficha de la bici. El interior del cuadro casi nunca se sabe.
update public.fit_unions set fact = 'seatpostDiameterMm', says = 'La tija nueva mide lo mismo que la que sale.', asks = '¿Qué medida dice la tija que lleva, abajo?',
       solves = 'Mide con pie de metro la que sale. Si entra en un casquillo, la nueva va en el mismo casquillo.'
 where key = 'tija-cuadro-diametro';

-- El examen: de las bicis que cumplen la norma y tienen ese dato medido, cuántas le dan la razón.
create function public.bike_norms_exam_internal()
returns jsonb
language sql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with bikes as materialized (
    select b.id, b.bike_type, public.fit_noted_sources_internal(b.tenant_id, b.id, null, now(), null) as data from public.bikes b
  ), facts as materialized (
    select b.id, d.key as k, d.value #> '{0,v}' as v, d.value #>> '{0,c}' in ('verified', 'declared') as measured
      from bikes b cross join lateral jsonb_each(b.data) d where jsonb_typeof(d.value) = 'array' and d.value -> 0 ? 'v'
    union all
    select id, 'bikeType', to_jsonb(bike_type), false from bikes where bike_type <> ''
  ), told as (
    select n.id, count(*) as seen, count(*) filter (where coalesce(n.value, same.v) @> f.v or coalesce(n.value, same.v) = f.v) as agreed
      from public.bike_norms n cross join (values ('front'), ('rear')) s(side)
      join facts f on f.measured and f.k = replace(n.fact, '{side}', s.side)
      left join facts same on same.id = f.id and same.k = replace(n.same_as, '{side}', s.side)
     where (s.side = 'front' or n.fact like '%{side}%') and coalesce(n.value, same.v) is not null
       and not exists (select from jsonb_each(n.needs) need where not exists (
             select from facts x where x.id = f.id and x.k = replace(need.key, '{side}', s.side)
                and need.value @> case when jsonb_typeof(x.v) = 'array' then x.v else jsonb_build_array(x.v) end))
     group by n.id
  ), written as (
    update public.bike_norms n set seen = coalesce(t.seen, 0), agreed = coalesce(t.agreed, 0), checked_at = clock_timestamp(),
           holds = coalesce(t.seen, 0) < 8 or t.agreed >= t.seen * 0.9
      from public.bike_norms o left join told t on t.id = o.id where o.id = n.id
    returning n.id, n.seen, n.agreed, n.holds
  )
  select jsonb_build_object('norms', count(*), 'measured', count(*) filter (where seen >= 8), 'off', coalesce(jsonb_agg(id order by id) filter (where not holds), '[]')) from written
$$;

revoke all on function public.fit_usual_internal(text, jsonb), public.fit_sources_internal(uuid, uuid, uuid, timestamptz, jsonb), public.fit_told_internal(uuid, jsonb),
  public.fit_noted_sources_internal(uuid, uuid, uuid, timestamptz, jsonb), public.fit_told_noted_internal(uuid, jsonb), public.bike_norms_exam_internal() from public, anon, authenticated;

select public.bike_norms_exam_internal();
select cron.schedule('vinabike_bike_norms', '25 11 * * *', 'select public.bike_norms_exam_internal()');

commit;
