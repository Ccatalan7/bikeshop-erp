-- Vuelve al estado anterior a 20270102220000.
begin;
set local lock_timeout = '4s';
drop function if exists public.bike_fit_board_v1(uuid, text);
drop function if exists public.bike_fit_board_internal(uuid, uuid, text);
CREATE OR REPLACE FUNCTION public.fit_phrase_internal(p_key text, p_v jsonb, p_reads jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  shown text;
  token text := p_v#>>'{}';
begin
  if token is null then return null; end if;
  if jsonb_typeof(p_v) = 'array' then
    select string_agg(public.fit_phrase_internal(p_key,v,p_reads),' / ' order by n) into shown
      from jsonb_array_elements(p_v) with ordinality a(v,n);
    return shown;
  end if;
  if token ~ '^\d+(\.\d+)?$' then token := replace(trim_scale(token::numeric)::text,'.',','); end if;
  if p_key = 'rearCogCount' then return token || case token when '1' then ' piñón' else ' piñones' end; end if;
  if p_key = 'frontChainringCount' then return token || case token when '1' then ' plato' else ' platos' end; end if;
  if p_key like '%SpokeHoles' then return token || ' hoyos'; end if;
  if p_key like '%WheelBsdMm' then return token; end if;
  if p_key like '%RotorPadCompounds' then return token; end if;
  if p_key like '%Mm' then return token || ' mm'; end if;
  if p_key like '%Teeth' then return token || ' dientes'; end if;
  if p_key = 'pedalThread' then return 'Rosca ' || token || '″'; end if;
  if p_key = 'steererThreaded' then return case token when 'true' then 'Con hilo' else 'Sin hilo' end; end if;
  shown := case token when 'shimano_hg' then 'HG' when 'shimano_hg_road_11' then 'HG ruta'
    when 'sram_dub' then 'SRAM DUB' when 'sram_gxp' then 'SRAM GXP' when 'hollowtech_24' then 'Integrado de 24 mm'
    when 'campagnolo_n3w' then 'Campagnolo N3W' when 'sram_xd' then 'SRAM XD' when 'sram_xdr' then 'SRAM XDR'
    when 'bb30_pf30' then 'BB30 o PF30' when 'pressfit' then 'Caja a presión'
    when 'microspline' then 'Micro Spline' when 'threaded_freewheel' then 'Piñón de rosca'
    when 'fixed_threaded' then 'Piñón fijo' when 'bsa_threaded' then 'Caja BSA'
    when 'square_taper' then 'Cuadrado' when 'square_jis' then 'Cuadrado JIS' when 'square_iso' then 'Cuadrado ISO'
    when 'presta' then 'Francesa' when 'schrader' then 'Auto' when 'dunlop' then 'Inglesa'
    when 'six_bolt' then '6 pernos' when 'centerlock' then 'Center Lock' end;
  if shown is null then
    select min(key) into shown from jsonb_each(p_reads) where value = p_v having count(*) = 1;
    if shown ~ '^[0-9]+([.][0-9]+)?$' then shown := replace(shown,'.',',') || ' mm'; end if;
  end if;
  return coalesce(shown,case when token !~ '^catalog_' then replace(token,'_',' ') end);
end $function$;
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
    select distinct k,case when fresh then 1 else 2 end as turn,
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
CREATE OR REPLACE FUNCTION public.bike_fit_board_internal(p_tenant_id uuid, p_bike_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  with loaded as materialized (
    select * from public.fit_load_internal(p_tenant_id,p_bike_id,null,now(),true)
  ), joins(family) as materialized (
    -- Un casco o un candado no se unen a la bici: no tienen nada que calzar.
    select distinct family from public.fit_unions where is_active union select unnest(array['tube','chain'])
  ), sources as materialized (
    select public.fit_sources_internal(p_tenant_id,p_bike_id,null,now(),
            jsonb_agg(w || jsonb_build_object('f',l.facts))) as data
      from loaded l cross join lateral jsonb_array_elements(l.worn) w
  ), fields as (
    select family,array_agg(distinct field) as names from (
      select family,field from public.fit_unions where is_active
      union all values ('tube','tube_fit_rows'),('tube','valve_standard'),('tube','valve_length_mm_value'),('chain','chain_speeds')
    ) keys group by family
  ), templates as materialized (
    -- El precio y la descripción no cambian el calce. Sí lo hacen el origen,
    -- la certeza y los campos que habilitan otra medida en allowed_when.
    select l.*,x.conditions,f.names || array['hub_package_position','wheel_position','brake_position']
           || array(select distinct v#>>'{}' from jsonb_path_query(x.conditions,'$.*.rows[*][*].field') v) as wanted
      from (select distinct family,coalesce(allowed_when,'{}') as contract from loaded where for_sale) l
      left join fields f using(family)
      cross join lateral (select coalesce(jsonb_object_agg(key,value),'{}') as conditions
                            from jsonb_each(l.contract) where key = any(f.names)) x
  ), sales as materialized (
    select l.product_id,l.family,l.family_name,l.name,l.price,l.stock,
           coalesce((select jsonb_object_agg(k,v) from jsonb_each(l.facts) a(k,v)
                      where k = any(t.wanted)),'{}') as part,t.conditions
      from loaded l join templates t on t.family=l.family and t.contract=coalesce(l.allowed_when,'{}') join joins on joins.family = l.family
     where l.for_sale
  ), worn_not(family) as materialized (
    -- Lo que esa bici no lleva, no se muestra: un freno de llanta en una de disco, un piñón de rosca en un núcleo de cassette.
    select unnest(case when s.data#>>'{brakeType,0,v}' in ('mechanical_disc','hydraulic_disc') then array['rim_brake']
                       when s.data#>>'{brakeType,0,v}' = 'rim' then array['rotor','brake_caliper','brake_mount_adapter','brake_fluid'] else '{}' end
                || case when s.data#>>'{brakeType,0,v}' = 'mechanical_disc' then array['brake_fluid'] else '{}' end
                || case when s.data#>>'{freehubType,0,v}' = 'threaded_freewheel' then array['cassette']
                        when s.data#>>'{freehubType,0,v}' in ('bmx_driver','fixed_threaded','coaster_hub') then array['cassette','freewheel']
                        when s.data#>>'{freehubType,0,v}' is not null then array['freewheel'] else '{}' end
                || case when s.data#>>'{frontChainringCount,0,v}' = '1' then array['front_derailleur'] else '{}' end) from sources s
  ), families as (
    select family,min(family_name) as title,
           bool_or(coalesce(part#>>'{hub_package_position,v}',part#>>'{wheel_position,v}',part#>>'{brake_position,v}','')
                            in ('Delantera','Trasera','Delantero','Trasero')) as directional
      from sales where family not in (select family from worn_not) group by family
  ), scopes as materialized (
    select a.*,s.side,public.fit_rules_internal(a.family,s.side) as rules
      from families a cross join lateral unnest(case when a.family = 'tube' or exists (
        select from public.fit_unions u where u.is_active and u.family = a.family
           and (u.fact like '%{side}%' or u.on_side is not null))
        then array['front','rear'] else array[null::text] end) s(side)
  ), by_side as materialized (
    select s.*,public.fit_pick_internal(s.family,s.side,s.rules,x.data) as known
      from scopes s cross join sources x
  ), contexts as materialized (
    select a.family,a.title,case when b.family is null then a.side end as side,a.rules,a.known,
           public.fit_case_internal(a.family,case when b.family is null then a.side end,a.rules,a.known) as context
      from by_side a left join by_side b on b.family=a.family and b.side <> a.side
       and not a.directional and b.known = a.known and b.rules = a.rules
     where b.family is null or a.side = 'front'
  ), popular as materialized (
    select i.product_id,count(distinct i.job_id) as uses
      from public.mechanic_job_items i
      join public.mechanic_jobs j on j.id=i.job_id and j.tenant_id=p_tenant_id
     where i.tenant_id=p_tenant_id and i.product_id is not null and i.created_at > now() - interval '1 year'
       and j.deleted_at is null and j.status in ('ENTREGADO','FINALIZADO') and j.workflow_kind is distinct from 'sale'
     group by i.product_id
  ), distinct_parts as materialized (
    -- Llevar los productos con su comparación evita volver a unir dos lotes
    -- por igualdad de objetos JSON grandes tras el cálculo.
    select family,public.fit_part_internal(family,part,conditions) as prepared,
           jsonb_agg(jsonb_build_object('product_id',product_id,'name',name,'price',price,'stock',stock)) as products
      from sales group by family,part,conditions
  ), judged as materialized (
    select c.family,c.side,p.products,public.fit_judge_internal(
      c.context || jsonb_build_object('family',c.family,'part',p.prepared)) as answer
      from distinct_parts p join contexts c using(family)
  ), ranked as materialized (
    select p.product_id,j.family,j.side,p.name,p.price,p.stock,coalesce(u.uses,0) as used,j.answer,
           j.answer->>'verdict' as verdict,
           row_number() over (partition by j.family,j.side order by
             case j.answer->>'verdict' when 'fits' then 0 when 'conditional' then 1 when 'no' then 5
               else case when j.answer->>'offer' = 'true' then 2 when j.answer->>'agrees'='false' then 4 else 3 end end,
             (p.stock>0) desc,coalesce(u.uses,0) desc,p.price asc nulls last,p.name,p.product_id) as n
      from judged j cross join lateral jsonb_to_recordset(j.products)
           p(product_id uuid,name text,price numeric,stock integer)
      left join popular u on u.product_id=p.product_id
  ), counts as (
    select family,side,count(*) as total,count(*) filter (where verdict='fits') as fits,
           -- Coincide con lo que se sabe, sin que una persona lo haya confirmado: es lo que más se usa.
           count(*) filter (where verdict='unknown' and answer->>'agrees'='true') as agree,
           count(*) filter (where stock>0 and (verdict in ('fits','conditional') or verdict='unknown' and answer->>'agrees'='true')) as in_stock,
           count(*) filter (where stock>0) as stocked,
           count(*) filter (where verdict='conditional') as conditional,
           count(*) filter (where verdict='conflict' or verdict='unknown' and answer->>'agrees' is null) as pending,
           count(*) filter (where verdict='unknown' and answer->>'agrees'='false') as against,
           count(*) filter (where verdict='no') as rejected,
           jsonb_agg(jsonb_build_object('product_id',product_id,'name',name,'price',price,
              'stock',stock,'used',used,'answer',answer) order by n) filter(where n<=6) as products
      from ranked group by family,side
  ), rejected as (
    select family,side,coalesce(x->>'fact',x->>'check') as fact,x->>'check' as rule,
           x->>'why' as why,count(distinct product_id) as qty
      from ranked cross join lateral jsonb_array_elements(answer->'checks') x
     where verdict='no' and x->>'says'='no' and x->>'certainty'='3'
     group by 1,2,3,4,5
  ), reasons as materialized (
    select family,side,jsonb_agg(jsonb_strip_nulls(jsonb_build_object('fact',fact,'check',rule,'why',why,'count',qty))
           order by qty desc,rule) as items from rejected group by family,side
  ), applied as materialized (
    select j.family,j.side,jsonb_agg(distinct x->>'check') as keys
      from judged j cross join lateral jsonb_array_elements(j.answer->'checks') x
     group by j.family,j.side
  ), rows_out as (
    select a.family,a.side,public.fit_brief_internal(a.family,c.rules,c.known,coalesce(d.keys,'[]'),
                   (select data#>>'{brakeType,0,v}' from sources)) ||
         jsonb_strip_nulls(jsonb_build_object('family',a.family,'name',case a.family
             when 'rear_derailleur' then 'Pata de cambio' when 'shifter' then 'Mando de cambio'
             when 'freewheel' then 'Piñón de rosca' else c.title end,'side',a.side,
           'total',a.total,'fits',a.fits,'agree',a.agree,'in_stock',a.in_stock,'stocked',a.stocked,'conditional',a.conditional,
           'pending',a.pending,'against',a.against,'no',a.rejected,'reasons',coalesce(r.items,'[]'),'products',a.products)) as item
      from counts a join contexts c on c.family=a.family and c.side is not distinct from a.side
      left join applied d on d.family=a.family and d.side is not distinct from a.side
      left join reasons r on r.family=a.family and r.side is not distinct from a.side
  )
  select jsonb_build_object('bike_id',b.id,'families',
         coalesce((select jsonb_agg(item order by family,side) from rows_out),'[]'))
    from public.bikes b where b.tenant_id=p_tenant_id and b.id=p_bike_id
$function$;
revoke all on function public.bike_fit_board_internal(uuid, uuid) from public, anon, authenticated;
drop function if exists public.fit_fact_label_internal(text);
commit;
