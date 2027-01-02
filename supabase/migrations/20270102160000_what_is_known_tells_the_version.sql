-- Qué versión de un modelo es la bici, por lo que ya se sabe de ella.
--
-- El Trek Marlin 5 salió con 3x7, con 2x8 y con 1x9, y de 606 bicis 13 dicen el año. Pero si el taller contó dos platos, es la de
-- 2022, y con eso se saben también su piñón, su mando y su maza. Es lo que hace Bike Matrix cuando el cliente elige el año; aquí lo
-- dicen las piezas.
begin;

create or replace function public.bike_version_internal(p_tenant_id uuid, p_bike_ids uuid[])
returns table(bike_id uuid, model_id uuid, fact_key text, value jsonb, versions jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with bikes as materialized (
    select b.id, b.model_id, btrim(b.wheel_size) as wheel, b.front_hub_spacing_mm as front, b.rear_hub_spacing_mm as rear, p.technical_profile as sheet
      from public.bikes b left join public.bike_profiles p on p.bike_id = b.id and p.tenant_id = b.tenant_id
     where b.tenant_id = p_tenant_id and b.id = any (p_bike_ids)
  ), told as materialized (
    -- Cada dato con la versión que lo dice: {"v": "2x8", "in": ["2022"]}.
    select b.id as bike_id, b.model_id, k.key, e.value -> 'v' as v, l.label
      from bikes b join public.bike_model_sheets s on s.model_id = b.model_id and s.wheel_size in ('', b.wheel)
      cross join lateral jsonb_each(s.varies) k
      cross join lateral jsonb_array_elements(case when jsonb_typeof(k.value) = 'array' then k.value end) e
      cross join lateral jsonb_array_elements_text(case when jsonb_typeof(e.value -> 'in') = 'array' then e.value -> 'in' end) l(label)
  ), known as (
    -- Lo que no salió del propio modelo ni del tipo de bici.
    select b.id as bike_id, k.key, k.value as v from bikes b cross join lateral jsonb_each(case when jsonb_typeof(b.sheet -> 'values') = 'object' then b.sheet -> 'values' end) k
     where coalesce(b.sheet #>> array['sources', k.key], 'mechanic') not in ('catalog', 'bike_type') and k.value not in ('null', '""', '"unknown"')
    union all
    select b.id, 'frontHubSpacingMm', to_jsonb(b.front) from bikes b where b.front is not null and coalesce(b.sheet #>> '{sources,frontHubSpacingMm}', '') <> 'catalog'
    union all
    select b.id, 'rearHubSpacingMm', to_jsonb(b.rear) from bikes b where b.rear is not null and coalesce(b.sheet #>> '{sources,rearHubSpacingMm}', '') <> 'catalog'
  ), labels as (
    select distinct t.bike_id, t.label from told t
  ), out as (
    select distinct t.bike_id, t.label from told t join known k on k.bike_id = t.bike_id and k.key = t.key
     group by t.bike_id, t.label, t.key having not bool_or(t.v = k.v or t.v #>> '{}' = k.v #>> '{}')
  ), stay as (
    select * from labels except select * from out
  )
  select t.bike_id, t.model_id, t.key, (array_agg(t.v))[1], jsonb_agg(distinct t.label)
    from told t join stay using (bike_id, label)
   group by t.bike_id, t.model_id, t.key
  having count(distinct t.v) = 1
     -- Una versión que no lo dice no respalda ni contradice; hacen falta dos, o que sea la única que queda.
     and (count(distinct t.label) > 1 or (select count(*) from stay s where s.bike_id = t.bike_id) = 1)
$function$;
revoke all on function public.bike_version_internal(uuid, uuid[]) from public, anon, authenticated;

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
    union all
    -- Un modelo sale distinto según el año, y el año casi nunca se sabe. Lo que ya se sabe de la bici descarta versiones; lo que
    -- dicen igual todas las que quedan también es suyo.
    select n.bike_id, n.fact_key, n.value, 'catalog', 8, null, jsonb_build_object('model', n.model_id, 'versions', n.versions)
      from public.bike_version_internal(p_tenant_id, p_bike_ids) n
  )
  select s.bike_id, s.k, s.v, s.src, s.turn, s.put_at, s.because from said s
   where s.v is not null and public.bike_fact_valid_internal(s.k, s.v)
$function$;

commit;
