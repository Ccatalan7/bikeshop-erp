-- La ficha de la bici se llena con lo que ya se sabe de ella (dueño, 2027-01-01: «hay que empezar a llenar lo que podamos de
-- las fichas de las bicis»). De 606 bicis, 12 decían el diámetro de su rueda y 387 tenían al menos un repuesto puesto por el
-- taller con su ficha al lado.
--
-- Cuatro fuentes, de más a menos: la pieza que lleva puesta, el servicio que se le hizo, el aro anotado y el modelo de fábrica.
-- Ninguna pisa lo que escribió o confirmó una persona ni lo que leyó la foto: llenan lo vacío, y corrigen lo que ellas mismas
-- pusieron. Lo que se contradice no se escribe.
begin;

-- Qué trae de fábrica un modelo en todas las versiones que se vieron, y qué pregunta distingue las demás.
create table if not exists public.bike_model_sheets (
  model_id uuid not null references public.bike_models(id) on delete cascade,
  wheel_size text not null default '',
  facts jsonb not null default '{}'::jsonb check (jsonb_typeof(facts) = 'object'),
  varies jsonb not null default '{}'::jsonb check (jsonb_typeof(varies) = 'object'),
  question text check (length(question) <= 200),
  versions text check (length(versions) <= 60),
  seen integer not null default 1 check (seen > 0),
  checked_on date not null default current_date,
  primary key (model_id, wheel_size)
);
comment on table public.bike_model_sheets is
  'Lo que es igual en todas las versiones vistas de un modelo (facts: dato → {v, f: páginas}) y lo que cambia (varies). Con aro, vale sólo para las bicis de ese aro.';

-- Por qué dice eso la ficha: la pieza y el trabajo, el aro o la página del modelo.
create table if not exists public.bike_fact_reasons (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  bike_id uuid not null references public.bikes(id) on delete cascade,
  fact_key text not null,
  value jsonb not null,
  source text not null check (source in ('history', 'record', 'catalog')),
  because jsonb not null,
  noted_at timestamptz not null default clock_timestamp(),
  primary key (bike_id, fact_key)
);
create index if not exists bike_fact_reasons_tenant on public.bike_fact_reasons (tenant_id);

alter table public.bike_model_sheets enable row level security;
alter table public.bike_fact_reasons enable row level security;
revoke all on public.bike_model_sheets, public.bike_fact_reasons from public, anon, authenticated;

-- Los porqués se vuelven a calcular cada madrugada: al recuperar un respaldo no hace falta traerlos.
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  seen constant text := $a$'catalog_search_words'$a$;
begin
  if cardinality(string_to_array(source, seen)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, seen, seen || $a$, 'bike_fact_reasons'$a$);
end
$policy$;

-- El vocabulario de cada dato de la bici: nada entra fuera de su lista o de su rango.
create or replace function public.bike_fact_valid_internal(p_key text, p_value jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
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

-- Todo lo que se puede decir de estas bicis sin preguntarle a nadie, cada cosa con su porqué.
create or replace function public.bike_signs_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(bike_id uuid, fact_key text, value jsonb, source text, turn integer, told_at timestamptz, because jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with bikes as materialized (
    select b.id, b.model_id, b.bike_type, btrim(b.wheel_size) as wheel, public.fit_wheel_sizes_internal(b.wheel_size) as sizes
      from public.bikes b where b.tenant_id = p_tenant_id and b.id = any (p_bike_ids)
  ), worn as materialized (
    select p.bike_id, p.slot_key as slot, p.put_at, p.quantity, t.key as sheet, f.facts as f,
           case when p.system_key like 'front\_%' then 'front' when p.system_key like 'rear\_%' then 'rear' end as side,
           jsonb_build_object('product', p.product_id, 'job', p.job_id) as because
      from public.bike_parts_internal(p_tenant_id, p_bike_ids) p
      join public.product_spec_bindings_internal_v1 b on b.product_id = p.product_id and b.tenant_id = p_tenant_id
      join public.spec_templates t on t.id = b.template_id
      join public.product_fit_facts_internal(p_tenant_id, array(
             select distinct x.product_id from public.bike_parts_internal(p_tenant_id, p_bike_ids) x)) f on f.product_id = p.product_id
     where p.gone_at is null
  ), wheels as materialized (
    -- Una maza dice de qué lado es aunque la línea no lo diga.
    select w.*, coalesce(w.side, case w.f #>> '{hub_package_position,v}' when 'Delantera' then 'front' when 'Trasera' then 'rear' end,
                         case w.f #>> '{wheel_position,v}' when 'Delantera' then 'front' when 'Trasera' then 'rear' end) as at
      from worn w where w.slot in ('tire', 'tube', 'rim', 'hub', 'wheel', 'hub_axle')
  ), sides(side) as (values ('front'), ('rear')),
  sizes as (
    select w.bike_id, w.at, w.put_at, w.because,
           case when w.sheet = 'tube' then one.bsd else (w.f #>> '{bead_seat_diameter_mm,v}')::numeric end as bsd
      from wheels w
      left join lateral (
        -- Una cámara para dos aros no dice cuál es.
        select min((r #>> '{values,bead_seat_diameter_mm}')::numeric) as bsd
          from jsonb_array_elements(case when jsonb_typeof(w.f #> '{tube_fit_rows,v,rows}') = 'array' then w.f #> '{tube_fit_rows,v,rows}' end) r
        having count(distinct r #>> '{values,bead_seat_diameter_mm}') = 1) one on w.sheet = 'tube'
     where w.slot in ('tire', 'tube', 'rim', 'wheel')
  ), said as (
    -- El diámetro: la pieza de ese lado; si ninguna dice el lado, vale para las dos ruedas.
    select s.bike_id, sides.side || 'WheelBsdMm' as k, to_jsonb(s.bsd::integer) as v, 'history' as src, case when s.at is null then 2 else 1 end as turn, s.put_at, s.because
      from sizes s join bikes b on b.id = s.bike_id cross join sides
     where s.bsd is not null and (s.at is null or s.at = sides.side)
       -- Si no es ninguno de los que puede ser ese aro, una de las dos cosas está mal anotada: no se escribe.
       and (b.sizes is null or b.sizes @> to_jsonb(s.bsd::integer))
    union all
    select b.id, sides.side || 'WheelBsdMm', to_jsonb(case
             when b.wheel in ('29"', '700c') then 622 when b.wheel in ('27.5"', '650b') then 584
             when b.wheel = '26"' and b.bike_type in ('mountain', 'mountain_hardtail') then 559
             when b.bike_type in ('child', 'bmx', 'mountain', 'mountain_hardtail') then
               case b.wheel when '24"' then 507 when '20"' then 406 when '16"' then 305 when '12"' then 203 end
             when b.wheel = '12"' then 203 end), 'record', 5, null, jsonb_build_object('wheel', b.wheel)
      from bikes b cross join sides
    union all
    select w.bike_id, 'valveType', case w.f #>> '{valve_standard,v}' when 'Francesa (Presta)' then '"presta"'::jsonb
             when 'Auto (Schrader / americana)' then '"schrader"' when 'Dunlop (inglesa)' then '"dunlop"' end, 'history', 1, w.put_at, w.because
      from wheels w where w.slot = 'tube'
    union all
    select w.bike_id, w.at || 'SpokeHoles', w.f #> '{spoke_hole_count,v}', 'history', 1, w.put_at, w.because
      from wheels w where w.slot in ('rim', 'hub', 'wheel') and w.at is not null
    union all
    select w.bike_id, w.at || 'HubSpacingMm', w.f #> '{hub_old_mm,v}', 'history', 1, w.put_at, w.because
      from wheels w where w.slot in ('hub', 'wheel') and w.at is not null
    union all
    select w.bike_id, w.at || 'RotorMount', case w.f #>> '{rotor_mount_type,v}' when '6 pernos' then '"six_bolt"'::jsonb when 'Centerlock' then '"centerlock"' end,
           'history', 1, w.put_at, w.because
      from (select bike_id, at, f, put_at, because from wheels where slot in ('hub', 'wheel')
            union all select bike_id, side, f, put_at, because from worn where slot = 'rotor') w where w.at is not null
    union all
    select w.bike_id, w.side || 'RotorSizeMm', w.f #> '{rotor_diameter_mm_value,v}', 'history', 1, w.put_at, w.because
      from worn w where w.slot = 'rotor' and w.side is not null
    union all
    select w.bike_id, w.at || 'AxleInterface', to_jsonb(case
             when a.kind = 'Cierre rápido' or a.thread like 'Hueco%' then
               case w.at when 'front' then 'catalog_70d7fea9eaec337320d0814e6a8e7836' else 'catalog_8a246b8f84c98b2fda1d402e902355a4' end
             when a.kind = 'Eje pasante' then case a.wide when 12 then 'catalog_04c89a1828095f03f3c390c821f8bccd'
               when 15 then 'catalog_d2128659275dc69ee5e50dc9500992fa' when 20 then 'catalog_855ee050fed24e28691a34b52fb4105e' end
             when a.thread like '3/8"%' then 'catalog_4e5d230b5cd1c062e5addf17bb19909a'
             when a.thread like '5/16"%' then 'catalog_e574e4ca8fa443b057c9d2595063c918'
             when a.thread like 'M10%' then 'catalog_cd4327044ca6b8f574153f9ba85d39fc' end), 'history', case w.slot when 'hub_axle' then 2 else 1 end, w.put_at, w.because
      from wheels w
      cross join lateral (select w.f #>> '{hub_axle_mount_kind,v}' as kind, w.f #>> '{axle_diameter_thread,v}' as thread, (w.f #>> '{hub_axle_diameter_mm,v}')::numeric as wide) a
     where w.slot in ('hub', 'hub_axle') and w.at is not null
    union all
    select w.bike_id, 'freehubType', to_jsonb(case
             when w.sheet = 'freewheel' or w.f #>> '{hub_drive_receiver_kind,v}' = 'Rosca para piñón (rueda libre)' then 'threaded_freewheel'
             when w.f #>> '{hub_drive_receiver_kind,v}' = 'Rosca para piñón fijo' then 'fixed_threaded'
             when w.f #>> '{hub_drive_receiver_kind,v}' = 'Driver BMX' then 'bmx_driver'
             when spline like 'Shimano HG spline L%' then 'shimano_hg_road_11' when spline like 'Shimano HG%' then 'shimano_hg'
             when spline like 'Shimano MICRO SPLINE%' then 'microspline' when spline = 'SRAM XDR' then 'sram_xdr' when spline = 'SRAM XD' then 'sram_xd'
             when spline = 'Campagnolo N3W' then 'campagnolo_n3w' when spline = 'Campagnolo' then 'campagnolo' end),
           'history', case w.slot when 'cassette' then 2 else 1 end, w.put_at, w.because
      from worn w cross join lateral (select w.f #>> '{cassette_spline_standard,v}' as spline) s
     where (w.slot = 'cassette' and (w.sheet <> 'freewheel' or (w.f #>> '{sprocket_count,v}')::numeric > 1))
        or (w.slot in ('hub', 'wheel') and coalesce(w.f #>> '{hub_package_position,v}', w.f #>> '{wheel_position,v}') in ('Trasera', 'Juego (delantera y trasera)'))
    union all
    -- Platos y piñones van juntos en la ficha: sólo si se saben los dos.
    select cogs.bike_id, 'drivetrainConfig', to_jsonb((rings.f #>> '{included_chainring_count,v}') || 'x' || (cogs.f #>> '{sprocket_count,v}')),
           'history', 1, greatest(cogs.put_at, rings.put_at), cogs.because || jsonb_build_object('with', rings.because -> 'product')
      from worn cogs join worn rings on rings.bike_id = cogs.bike_id and rings.slot = 'crankset' and (rings.f #>> '{included_chainring_count,v}')::numeric between 1 and 3
     where cogs.slot = 'cassette' and cogs.f ? 'sprocket_count'
    union all
    select w.bike_id, 'drivetrainConfig', to_jsonb((w.f #>> '{shifter_front_positions,v}') || 'x' || (w.f #>> '{shifter_indexed_positions,v}')), 'history', 2, w.put_at, w.because
      from worn w where w.slot in ('shifter', 'brake_shift_control') and w.f #>> '{shifter_position,v}' = 'Par' and w.f ? 'shifter_front_positions' and w.f ? 'shifter_indexed_positions'
    union all
    select w.bike_id, 'brakeType', to_jsonb(case
             when w.sheet = 'hydraulic_disc_brake' then 'hydraulic_disc' when w.sheet = 'mechanical_disc_brake' then 'mechanical_disc'
             when w.slot = 'rim_brake' or w.slot = 'brake_pad' and w.f #>> '{braking_surface,v}' = 'Llanta' then 'rim'
             when w.slot = 'brake_caliper' and w.f #>> '{braking_surface,v}' = 'Disco' then
               case w.f #>> '{brake_actuation,v}' when 'Hidráulico' then 'hydraulic_disc' when 'Mecánico (cable)' then 'mechanical_disc' end end),
           'history', 1, w.put_at, w.because
      from worn w where w.slot in ('complete_brake', 'brake_caliper', 'rim_brake', 'brake_pad')
    union all
    -- A un freno de piola no se le purga el líquido.
    select job.bike_id, 'brakeType', '"hydraulic_disc"', 'history', 2, job.done_at, jsonb_build_object('service', i.product_name, 'job', job.job_id)
      from public.bike_jobs_internal(p_tenant_id, p_bike_ids) job
      join public.mechanic_job_items i on i.job_id = job.job_id and i.tenant_id = p_tenant_id and i.job_bike_id is not distinct from job.job_bike_id
     where job.done and i.product_name ~* '\m(purgado|sangrado)\M.*\mfreno'
    union all
    select w.bike_id, 'rimBrakeFamily', case w.f #>> '{rim_brake_family,v}' when 'V-Brake' then '"v_brake"'::jsonb when 'Mini V-Brake' then '"v_brake"'
             when 'Cantilever' then '"cantilever"' when 'U-Brake' then '"u_brake"' end, 'history', 1, w.put_at, w.because
      from worn w where w.slot = 'rim_brake'
    union all
    select w.bike_id, 'bottomBracketFamily', to_jsonb(case
             when shell like 'BSA%' then 'bsa_threaded' when shell like 'BB86%' then 'pressfit' when shell like 'PF30%' or shell like 'BB30 %' then 'bb30_pf30'
             when shell like 'Mid BMX%' then 'mid' when w.f #>> '{spindle_interface,v}' like 'One-piece%' then 'one_piece' end), 'history', 1, w.put_at, w.because
      from worn w cross join lateral (select w.f #>> '{bb_shell_standard,v}' as shell) s where w.slot in ('bottom_bracket', 'crankset')
    union all
    select w.bike_id, 'bbShellWidthMm', w.f #> '{bb_shell_width_mm,v}', 'history', 1, w.put_at, w.because from worn w where w.slot = 'bottom_bracket'
    union all
    select w.bike_id, 'spindleInterface', to_jsonb(case w.f #>> '{spindle_interface,v}'
             when 'Cuadrado JIS' then 'square_jis' when 'Cuadrado ISO' then 'square_iso' when 'Hollowtech / 24mm' then 'hollowtech_24'
             when 'SRAM DUB 28.99mm' then 'sram_dub' when 'ISIS' then 'isis' when 'Octalink' then 'octalink' when 'BMX 19mm' then 'bmx_19'
             when 'BMX 22mm' then 'bmx_22' when 'BMX 24mm' then 'bmx_24' when 'One-piece / americano' then 'one_piece' end),
           'history', case w.slot when 'bottom_bracket' then 1 else 2 end, w.put_at, w.because
      from worn w where w.slot in ('bottom_bracket', 'crankset')
    union all
    select w.bike_id, 'steererFit', to_jsonb(case w.f #>> '{steerer_fit,v}' when '1" (25.4 mm)' then 'straight_1' when '1 1/8" (28.6 mm)' then 'straight_1_1_8'
             when '1 1/4" (31.8 mm)' then 'straight_1_1_4' when '1.5" (38.1 mm)' then 'straight_1_5' when 'Tapered 1 1/8" – 1.5"' then 'tapered_1_1_8_1_5' end),
           'history', case w.slot when 'fork' then 1 else 2 end, w.put_at, w.because
      from worn w where w.slot in ('fork', 'headset')
    union all
    select w.bike_id, 'headsetUpperShis', w.f #> '{headset_upper_shis,v}', 'history', 1, w.put_at, w.because from worn w where w.slot = 'headset'
    union all
    select w.bike_id, 'headsetLowerShis', w.f #> '{headset_lower_shis,v}', 'history', 1, w.put_at, w.because from worn w where w.slot = 'headset'
    union all
    select w.bike_id, 'handlebarClampMm', w.f #> '{bar_clamp_diameter_mm,v}', 'history', 1, w.put_at, w.because from worn w where w.slot in ('handlebar', 'stem')
    union all
    select w.bike_id, 'controlsBarDiameterMm', coalesce(w.f #> '{grip_area_diameter_mm,v}', w.f #> '{handlebar_clamp_mm,v}', w.f #> '{grip_bar_nominal_diameter_mm,v}'),
           'history', 1, w.put_at, w.because from worn w where w.slot in ('handlebar', 'brake_lever', 'shifter', 'brake_shift_control', 'grip')
    union all
    select w.bike_id, 'seatpostDiameterMm', w.f #> '{seatpost_diameter_mm,v}', 'history', 1, w.put_at, w.because from worn w where w.slot = 'seatpost'
    union all
    select w.bike_id, 'seatpostKind', case w.f #>> '{seatpost_kind,v}' when 'Rígida' then '"rigid"'::jsonb when 'Con suspensión' then '"suspension"' when 'Telescópica (dropper)' then '"dropper"' end,
           'history', 1, w.put_at, w.because from worn w where w.slot = 'seatpost'
    union all
    select b.id, k.key, k.value -> 'v', 'catalog', case when s.wheel_size = '' then 7 else 6 end, null, jsonb_build_object('model', s.model_id, 'pages', k.value -> 'f')
      from bikes b join public.bike_model_sheets s on s.model_id = b.model_id and s.wheel_size in ('', b.wheel)
      cross join lateral jsonb_each(s.facts) k
  )
  select s.bike_id, s.k, s.v, s.src, s.turn, s.put_at, s.because from said s
   where s.v is not null and public.bike_fact_valid_internal(s.k, s.v)
$function$;

-- Lo que queda de cada dato: la fuente más directa. Si en ese mismo escalón dicen cosas distintas, no se elige a dedo.
create or replace function public.bike_known_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(bike_id uuid, fact_key text, value jsonb, source text, because jsonb, clash jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with signs as materialized (
    select s.*, min(s.turn) over (partition by s.bike_id, s.fact_key) as first from public.bike_signs_internal(p_tenant_id, p_bike_ids) s
  ), best as (
    select s.bike_id, s.fact_key, count(distinct s.value) as voices, jsonb_agg(distinct s.value) as said,
           (array_agg(s.value order by s.told_at desc nulls last))[1] as value, min(s.source) as source,
           (array_agg(s.because order by s.told_at desc nulls last))[1] as because
      from signs s where s.turn = s.first group by 1, 2
  )
  select b.bike_id, b.fact_key, case when b.voices = 1 then b.value end, b.source, b.because, case when b.voices > 1 then b.said end
    from best b
$function$;

create or replace function public.fill_bike_sheets_internal(p_tenant_id uuid, p_bike_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  ids uuid[] := coalesce(p_bike_ids, array(select id from public.bikes where tenant_id = p_tenant_id));
  bike record;
  fact record;
  sheet jsonb;
  was jsonb;
  own constant text[] := array['history', 'record', 'catalog'];
  columns constant text[] := array['frontHubSpacingMm', 'rearHubSpacingMm'];
  written integer := 0;
  touched integer := 0;
  clashes integer := 0;
  hubs jsonb;
begin
  create temporary table if not exists bike_known on commit drop as select * from public.bike_known_internal(p_tenant_id, array[]::uuid[]);
  truncate bike_known;
  insert into bike_known select * from public.bike_known_internal(p_tenant_id, ids);
  select count(*) into clashes from bike_known where clash is not null;

  for bike in
    select b.id, b.front_hub_spacing_mm, b.rear_hub_spacing_mm from public.bikes b
     where b.tenant_id = p_tenant_id and b.id = any (ids)
       and (exists (select from bike_known k where k.bike_id = b.id) or exists (select from public.bike_fact_reasons r where r.bike_id = b.id and r.tenant_id = p_tenant_id))
     order by b.id
  loop
    insert into public.bike_profiles (tenant_id, bike_id) values (p_tenant_id, bike.id) on conflict (bike_id) do nothing;
    select coalesce(p.technical_profile, '{}') into sheet from public.bike_profiles p where p.bike_id = bike.id and p.tenant_id = p_tenant_id for update;
    continue when sheet is null;
    sheet := jsonb_build_object('values', '{}'::jsonb, 'sources', '{}'::jsonb, 'confirmed', '{}'::jsonb) || sheet;
    was := sheet;
    hubs := jsonb_strip_nulls(jsonb_build_object('frontHubSpacingMm', bike.front_hub_spacing_mm, 'rearHubSpacingMm', bike.rear_hub_spacing_mm));

    -- Lo que puso esto y ya no se sostiene (la pieza se corrigió o se cambió) se retira antes.
    for fact in
      select r.fact_key from public.bike_fact_reasons r
       where r.bike_id = bike.id and r.tenant_id = p_tenant_id
         and not exists (select from bike_known k where k.bike_id = bike.id and k.fact_key = r.fact_key and k.value is not null)
    loop
      if sheet #>> array['sources', fact.fact_key] = any (own) and coalesce(sheet #>> array['confirmed', fact.fact_key], 'false') <> 'true' then
        sheet := sheet #- array['values', fact.fact_key] #- array['sources', fact.fact_key] #- array['confirmed', fact.fact_key];
        hubs := hubs - fact.fact_key;
      end if;
      delete from public.bike_fact_reasons r where r.bike_id = bike.id and r.fact_key = fact.fact_key;
    end loop;

    for fact in select * from bike_known k where k.bike_id = bike.id and k.value is not null order by k.fact_key loop
      continue when coalesce(sheet #>> array['confirmed', fact.fact_key], 'false') = 'true';
      if fact.fact_key = any (columns) then
        continue when hubs ? fact.fact_key and coalesce(sheet #>> array['sources', fact.fact_key], '') <> all (own);
        hubs := hubs || jsonb_build_object(fact.fact_key, fact.value);
      else
        continue when nullif(sheet #>> array['values', fact.fact_key], '') is not null
                  and coalesce(sheet #>> array['sources', fact.fact_key], '') <> all (own || 'bike_type'::text);
        sheet := jsonb_set(sheet, array['values', fact.fact_key], fact.value);
      end if;
      sheet := jsonb_set(jsonb_set(sheet, array['sources', fact.fact_key], to_jsonb(fact.source)), array['confirmed', fact.fact_key], 'false');
      insert into public.bike_fact_reasons as r (tenant_id, bike_id, fact_key, value, source, because)
      values (p_tenant_id, bike.id, fact.fact_key, fact.value, fact.source, fact.because)
      on conflict (bike_id, fact_key) do update set value = excluded.value, source = excluded.source, because = excluded.because, noted_at = clock_timestamp()
       where (r.value, r.source, r.because) is distinct from (excluded.value, excluded.source, excluded.because);
      written := written + 1;
    end loop;

    -- Un freno de disco no tiene familia de llanta, y uno de llanta no tiene discos.
    if sheet #>> '{values,brakeType}' like '%disc' and sheet #>> '{sources,rimBrakeFamily}' = any (own) then
      sheet := sheet #- '{values,rimBrakeFamily}' #- '{sources,rimBrakeFamily}' #- '{confirmed,rimBrakeFamily}';
    end if;
    if sheet is distinct from was then
      update public.bike_profiles p set technical_profile = sheet where p.bike_id = bike.id and p.tenant_id = p_tenant_id;
      touched := touched + 1;
    end if;
    update public.bikes b set front_hub_spacing_mm = (hubs ->> 'frontHubSpacingMm')::numeric, rear_hub_spacing_mm = (hubs ->> 'rearHubSpacingMm')::numeric
     where b.id = bike.id and b.tenant_id = p_tenant_id
       and (b.front_hub_spacing_mm, b.rear_hub_spacing_mm) is distinct from ((hubs ->> 'frontHubSpacingMm')::numeric, (hubs ->> 'rearHubSpacingMm')::numeric);
  end loop;
  return jsonb_build_object('bikes', touched, 'facts', written, 'clashes', clashes);
end
$function$;

create or replace function public.fill_bike_sheets_every_night_internal()
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  shop record;
begin
  for shop in select t.id from public.tenants t where t.is_active order by t.id loop
    perform public.fill_bike_sheets_internal(shop.id);
  end loop;
end
$function$;

revoke all on function public.bike_fact_valid_internal(text, jsonb), public.bike_signs_internal(uuid, uuid[]), public.bike_known_internal(uuid, uuid[]),
  public.fill_bike_sheets_internal(uuid, uuid[]), public.fill_bike_sheets_every_night_internal() from public, anon, authenticated;
grant execute on function public.fill_bike_sheets_internal(uuid, uuid[]) to service_role;

select cron.schedule('vinabike_bike_sheets', '5 11 * * *', 'select public.fill_bike_sheets_every_night_internal()');

commit;
