-- Deshace 20270102280000_what_is_usual_for_a_bike_like_this. Las medidas de rayos y las formas nuevas que alguien haya anotado se quedan en la
-- ficha de la bici: el cálculo deja de leerlas.
begin;
set local lock_timeout = '4s';

do $cron$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_bike_norms';
end $cron$;

drop function public.fit_sources_internal(uuid, uuid, uuid, timestamptz, jsonb);
drop function public.fit_told_internal(uuid, jsonb);
drop function public.fit_noted_sources_internal(uuid, uuid, uuid, timestamptz, jsonb);
drop function public.fit_told_noted_internal(uuid, jsonb);
drop function public.fit_usual_internal(text, jsonb);
drop function public.bike_norms_exam_internal();
drop table public.bike_norms;

CREATE OR REPLACE FUNCTION public.fit_sources_internal(p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamp with time zone, p_worn jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  with bike as materialized (
    select b.wheel_size,b.bike_type,coalesce(p.technical_profile,'{}') as sheet
      from public.bikes b left join public.bike_profiles p on p.tenant_id = p_tenant_id and p.bike_id = b.id
     where b.tenant_id = p_tenant_id and b.id = p_bike_id
  ), sides(side) as (values ('front'),('rear')),
  held as materialized (
    select w.*,coalesce(w.side,case coalesce(w.f#>>'{hub_package_position,v}',w.f#>>'{wheel_position,v}',w.f#>>'{brake_position,v}')
                           when 'Delantera' then 'front' when 'Trasera' then 'rear'
                           when 'Delantero' then 'front' when 'Trasero' then 'rear' end) as at_side,
           jsonb_build_object('product',w.product_id,'job',w.job_id,'family',w.family,'slot',w.slot_key) as origin
      from jsonb_to_recordset(p_worn) w(product_id uuid,job_id uuid,family text,slot_key text,side text,fresh boolean,f jsonb)
     where exists (select from bike)
  ), rules as materialized (
    select u.*,replace(u.fact,'{side}',s.side) as k
      from public.fit_unions u cross join sides s
     where u.is_active and (u.fact like '%{side}%' or s.side = 'front')
  ), other_fields(family,field,k,dict) as (
    -- Segundas fichas que registran el mismo dato, además de la contraparte
    -- principal de cada unión. Las traducciones dependen del campo de origen.
    select with_family,with_field,k,case when with_field = field then reads end from rules where with_family is not null
    union
    -- La pieza que sale es la mejor pista de la que entra: su propia medida dice cómo es el lugar donde iba.
    select family,field,k,reads from rules where compares in ('same','in_list')
    union
    select * from (values
      ('freewheel','sprocket_count','rearCogCount',null::jsonb),
      ('chain','chain_speeds','rearCogCount',null),
      ('freewheel','largest_cog_teeth','largestCogTeeth',null),
      ('brake_shift_combined_control','shifter_indexed_positions','rearCogCount',null),
      ('crank_arm','pedal_thread','pedalThread',null),
      ('freewheel','chain_width_family','chainWidthFamily',null),
      ('fixed_cog','chain_width_family','chainWidthFamily',null)
    ) extra
    union
    select e.family,e.field,s.side || e.suffix,e.dict from sides s cross join (values
      ('mechanical_disc_brake','pad_shape_code','BrakePadShape',null::jsonb),
      ('brake_caliper','pad_shape_code','BrakePadShape',null),
      ('brake_caliper','fluid_type','BrakeFluidType',null),
      ('mechanical_disc_brake','cable_pull_required','BrakeCablePull',null),
      ('rim_brake','cable_pull_required','BrakeCablePull',null),
      ('wheel','bead_seat_diameter_mm','WheelBsdMm',null),
      ('wheel','spoke_hole_count','SpokeHoles',null)
    ) e(family,field,suffix,dict)
  ), maps as materialized (
    select o.family,o.field,o.k,
           coalesce((select r.reads from rules r where r.k = o.k and r.family = o.family
                      and r.field = o.field and r.reads <> '{}' order by r.place limit 1), o.dict,
                    (select r.reads from rules r where r.k = o.k and r.field = o.field
                      and r.reads <> '{}' order by r.place limit 1),'{}') as dict
      from other_fields o
  ), links as (
    -- Un enlace de la ficha que se queda también sirve si la unión no conoce
    -- esa ficha. Respetar lado, condición, constante y escala del enlace.
    select h.*,l.bike_fact_key as k,l.spec_key as field,
           case when l.constant_value is not null then
             jsonb_build_object('v',l.constant_value,'s','family','c',coalesce(test.item->>'c','declared'))
             else h.f->l.spec_key end as item,
           l.value_map as dict
      from held h join public.bike_fact_spec_links l on (l.template_key is null or h.family = l.template_key)
       and (l.position = 'none' or h.at_side is null or h.at_side = l.position)
      cross join bike b
      cross join lateral (select h.f->(l.product_condition->>'spec_key') as item) test
     where (l.requires_fact_key is null or (b.sheet->'values'->>l.requires_fact_key) = any(l.requires_fact_values))
       and (l.product_condition is null or case
         when test.item is null then coalesce((l.product_condition->>'missing_ok')::boolean,false)
         when l.product_condition ? 'values' then (l.product_condition->'values') ? (test.item->>'v')
         when test.item->>'v' ~ '^\d+(\.\d+)?$' then (test.item->>'v')::numeric between
              (l.product_condition->>'min')::numeric and (l.product_condition->>'max')::numeric else false end)
       and (l.max_value = 0 or case when h.f#>>array[l.spec_key,'v'] ~ '^\d+(\.\d+)?$'
            then (h.f#>>array[l.spec_key,'v'])::numeric between l.min_value and l.max_value else false end)
  ), readings as (
    select h.*,m.k,m.field,h.f->m.field as item,m.dict
      from held h join maps m on m.family = h.family
     where h.f ? m.field
    union all
    select * from links where item is not null and k <> 'drivetrainConfig'
  ), translated as materialized (
    select r.*,public.fit_values_internal(r.item->'v',r.dict) as vals
      from readings r
     where (r.at_side is null or r.k !~ '^(front|rear)(Wheel|Tire|Hub|Axle|Spoke|Rotor|Brake|RimPad)' or r.k like r.at_side || '%')
       and (r.k <> 'freehubType' or r.at_side is distinct from 'front')
  ), actual as (
    select distinct k,case when family = 'chain' and k = 'rearCogCount' then 6 when fresh then 1 else 2 end as turn,
           origin || item || jsonb_build_object('field',field,'label',item->'v',
             'v',case when jsonb_array_length(vals)=1 then vals->0 else vals end,
             'c',case when at_side is null and k ~ '^(front|rear)(Wheel|Tire|Hub|Axle|Spoke|Rotor|Brake|RimPad)'
                           and family not in ('fork','frame') then 'suggested' else item->>'c' end) as fact
      from translated
     where vals is not null and (k = 'chainWidthFamily' or not exists (
             select from jsonb_array_elements(vals) v where not public.bike_fact_valid_internal(k,v)))
    union all
    select 'rearCogCount',case when fresh then 1 else 2 end,origin || (f->'single_cog_teeth') || '{"v":1}'
      from held where family = 'fixed_cog' and f ? 'single_cog_teeth'
    union all
    select s.side || case v.key when 'size' then 'WheelBsdMm' else 'TireWidthMm' end,
           case when h.fresh then 1 else 2 end,h.origin || v.value ||
           case when h.at_side is null then '{"c":"suggested"}'::jsonb else '{}' end
      from held h join sides s on h.at_side is null or h.at_side = s.side
      cross join lateral jsonb_each(case when h.f ? 'tire_etrto' then
        public.fit_tire_size_internal(h.f#>>'{tire_etrto,v}',h.f#>>'{tire_etrto,c}',h.f#>>'{tire_etrto,s}')
        when h.f ? 'tire_width_mm' then jsonb_build_object('width',h.f->'tire_width_mm' || '{"approximate":true}') end) v
     where h.family = 'tire'
  ), profile as materialized (
    select e.key,e.value,b.sheet->'sources'->>e.key as source,r.because,
           case when b.sheet->'confirmed'->>e.key = 'true' then 'verified'
                when b.sheet->'sources'->>e.key in ('mechanic','part_change','history') then 'declared'
                else 'suggested' end as grade,
           array_remove(array[p.template_key,q.template_key],null) as written_by
      from bike b
      cross join lateral jsonb_each(case when jsonb_typeof(b.sheet->'values')='object' then b.sheet->'values' else '{}' end) e
      left join public.bike_fact_reasons r on r.tenant_id = p_tenant_id and r.bike_id = p_bike_id and r.fact_key = e.key
      left join public.product_spec_bindings_internal_v1 p on p.tenant_id = p_tenant_id and p.product_id =
        case when r.because->>'product' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (r.because->>'product')::uuid end
      left join public.product_spec_bindings_internal_v1 q on q.tenant_id = p_tenant_id and q.product_id =
        case when r.because->>'with' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (r.because->>'with')::uuid end
      left join public.mechanic_jobs j on j.tenant_id = p_tenant_id and j.id =
        case when r.because->>'job' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (r.because->>'job')::uuid end
     where (p_job_id is null or r.because->>'job' is distinct from p_job_id::text)
       and (r.because is not null or coalesce(p_at,now()) > now() - interval '1 day'
            or b.sheet->'sources'->>e.key is distinct from 'job_completion')
       and (j.id is null or coalesce(j.completed_at,j.delivered_at,j.arrival_date,j.created_at) < coalesce(p_at,now()))
  ), sheet_data as (
    select p.*,v.k,v.v from profile p
    cross join lateral (
      -- Fichas antiguas también guardan una medida como texto, p. ej. "73.0".
      select p.key,case when jsonb_typeof(p.value)='string'
                          and p.value#>>'{}' ~ '^[0-9]{1,6}([.][0-9]{1,6})?$'
                        then to_jsonb((p.value#>>'{}')::numeric) else p.value end
       where p.key <> 'drivetrainConfig'
      union all
      select 'rearCogCount',to_jsonb(case when p.value#>>'{}'='singlespeed' then 1
            else substring(p.value#>>'{}' from 'x([0-9]{1,2})$')::integer end) where p.key='drivetrainConfig'
      union all
      select 'frontChainringCount',to_jsonb(case when p.value#>>'{}'='singlespeed' then 1
            else substring(p.value#>>'{}' from '^([1-3])x')::integer end) where p.key='drivetrainConfig'
    ) v(k,v)
    where p.key <> 'drivetrainConfig' or public.bike_fact_valid_internal(p.key,p.value)
  ), everything as (
    select * from actual
    union all
    -- Una contraparte nueva sin medida deja la medida pendiente. La ficha de
    -- ayer tampoco puede completar el estriado que falta en una maza nueva.
    select distinct m.k,1,h.origin || '{"pending":true}'
      from held h join (
        select family,k from maps
        union select 'tire','frontTireWidthMm'
        union select 'tire','rearTireWidthMm'
      ) m on m.family = h.family
     where h.fresh and (h.at_side is null or m.k !~ '^(front|rear)(Wheel|Tire|Hub|Axle|Spoke|Rotor|Brake|RimPad)'
                        or m.k like h.at_side || '%')
       and (m.k <> 'freehubType' or h.at_side is distinct from 'front')
       and not (m.k = 'rearCogCount' and h.f#>>'{shifter_position,v}' = 'Izquierdo (delantero)' and h.f ? 'shifter_position')
    union all
    select k,3,jsonb_strip_nulls(jsonb_build_object('v',v,'s',coalesce(source,'profile'),'c',grade,'because',because,
             'written_by',written_by,'raw',case when key <> k then value end))
      from sheet_data where v is not null and v not in ('[]','null')
       and not exists (select from jsonb_array_elements(case when jsonb_typeof(v)='array' then v else jsonb_build_array(v) end) x
                        where not public.bike_fact_valid_internal(k,x))
    union all
    select s.side || case v.key when 'size' then 'WheelBsdMm' else 'TireWidthMm' end,4,v.value
      from bike b cross join sides s cross join lateral jsonb_each(public.fit_tire_size_internal(
        b.sheet#>>'{photoObservations,tires}',case when b.sheet->'confirmedObservations' ? 'tires'
        then 'verified' else 'suggested' end,'photo')) v
     where b.sheet#>>'{photoObservations,tires}' is not null
    union all
    select s.side || g.k,5,jsonb_strip_nulls(jsonb_build_object('v',g.v,'s','wheel_size','c','suggested',
                                              'raw',b.wheel_size,'approximate',g.approx))
      from bike b cross join sides s cross join lateral (values
        ('WheelBsdMm',case when b.wheel_size = '26"' and b.bike_type in ('mountain','mountain_hardtail') then '559'::jsonb
                           else public.fit_wheel_sizes_internal(b.wheel_size) end,null::boolean),
        ('TireWidthMm',public.fit_tire_widths_internal(b.wheel_size),true)) g(k,v,approx)
     where g.v is not null
  )
  select coalesce(jsonb_object_agg(k,facts),'{}') from (
    select k,jsonb_agg(fact || jsonb_build_object('turn',turn) order by turn,fact) as facts
      from everything where fact ? 'v' or fact ? 'pending' group by k
  ) grouped
$function$;

CREATE OR REPLACE FUNCTION public.fit_told_internal(p_tenant_id uuid, p_told jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    select s.side || 'TireWidthMm', 5, jsonb_build_object('v', w.v, 's', 'wheel_size', 'c', 'suggested', 'approximate', true)
      from sides s cross join (select public.fit_tire_widths_internal(p_told ->> 'wheel') as v) w where w.v is not null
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
$function$;

CREATE OR REPLACE FUNCTION public.fit_origin_internal(p_known jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select case when p_known ->> 'c' = 'verified' then 'Confirmado' when p_known ->> 's' = 'told' then 'Lo que dijo' when p_known ->> 's' = 'photo' then 'Foto'
              when p_known ->> 's' in ('catalog', 'model') then 'Modelo' when p_known ->> 's' = 'bike_type' then 'Tipo de bici'
              when p_known ->> 's' in ('record', 'wheel_size') then 'Aro anotado' when p_known ->> 's' = 'mechanic' and not p_known ? 'product' then 'Taller'
              when p_known ? 'product' or p_known ->> 's' in ('history', 'part_change', 'job_completion') then 'Lo que lleva' else 'Anotado' end
$function$;

CREATE OR REPLACE FUNCTION public.fit_fact_label_internal(p_fact text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.bike_fact_valid_internal(p_key text, p_value jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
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
    when p_key in ('frontBrakePadShape', 'rearBrakePadShape') then p_value in ('"B01S"', '"Zoom"', '"Avid BB5"', '"Avid BB7 y Juicy"', '"A01S"', '"Shimano D03S"', '"SRAM Guide y G2"', '"Magura MT de 2 pistones"', '"Redonda de 23,5 mm"', '"SRAM Level y DB"', '"Shimano G03S y J04C"', '"MJ-944"')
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
$function$;

revoke all on function public.fit_sources_internal(uuid, uuid, uuid, timestamptz, jsonb), public.fit_told_internal(uuid, jsonb) from public, anon, authenticated;

delete from public.fit_unions where key = 'rayo-largo';
update public.fit_unions set if_known = false where key in ('rayo-anclaje', 'puno-manubrio-largo');
update public.fit_unions set reads = reads - array['Shimano K05S', 'Tektro N11.11', 'Tektro IOX.11', 'SRAM Code', 'SRAM HRD', 'Hayes CX y MX', 'Hayes HFX-9', 'Hayes Ryde'] where key = 'pastilla-forma';
update public.fit_unions set fact = 'seatTubeBoreMm', says = 'El poste de asiento debe calzar en la boca del cuadro.', asks = '¿Me muestras el borde del cuadro donde entra el poste de asiento?',
       solves = 'Si es más delgado, confirma el casquillo para ambas medidas. Revisa la inserción.'
 where key = 'tija-cuadro-diametro';
update public.spec_definition_values v set is_active = false, updated_at = now() from public.spec_definitions d
 where d.id = v.spec_definition_id and d.key = 'pad_shape_code' and v.tenant_id is null
   and v.label in ('Shimano K05S', 'Tektro N11.11', 'Tektro IOX.11', 'SRAM Code', 'SRAM HRD', 'Hayes CX y MX', 'Hayes HFX-9', 'Hayes Ryde');
update public.spec_definition_values set reading_terms = reading_terms || array['k02s', 'k03s', 'l03a', 'l05a'], updated_at = now() where code = 'shimano_g03s_y_j04c' and tenant_id is null;

commit;
