-- Vuelve al estado anterior a 20270102230000.
begin;
set local lock_timeout = '4s';
drop function if exists public.bike_fit_board_v1(uuid, text, jsonb, uuid[]);
drop function if exists public.bike_fit_board_internal(uuid, uuid, text, jsonb, uuid[]);
drop function if exists public.fit_told_internal(uuid, jsonb);
drop function if exists public.bike_models_named_internal(uuid, text);
CREATE OR REPLACE FUNCTION public.fit_load_internal(p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamp with time zone, p_catalog boolean)
 RETURNS TABLE(product_id uuid, family text, facts jsonb, worn jsonb, for_sale boolean, name text, price numeric, stock integer, allowed_when jsonb, family_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  with held as materialized (
    select c.product_id, jsonb_agg(to_jsonb(c)) as worn
      from public.fit_carried_internal(p_tenant_id,p_bike_id,p_job_id,p_at) c group by c.product_id
  ), products as materialized (
    select p.id,b.template_key,h.worn,p.is_active and not coalesce(p.is_service,false) as sale,
           p.name,p.price,greatest(p.inventory_qty,0)::integer as stock,t.form_contract->'allowed_when' as conditions,t.name as title
      from public.products p
      join public.product_spec_bindings_internal_v1 b on b.tenant_id = p_tenant_id and b.product_id = p.id
      join public.spec_templates t on t.id = b.template_id and (t.tenant_id is null or t.tenant_id = p_tenant_id)
      left join held h on h.product_id = p.id
     where p.tenant_id = p_tenant_id and (h.product_id is not null or
            (p_catalog and p.is_active and not coalesce(p.is_service,false)))
       and exists (select from public.bikes k where k.tenant_id = p_tenant_id and k.id = p_bike_id)
  )
  select p.id,p.template_key,coalesce(f.facts,'{}'),p.worn,p.sale,p.name,p.price,p.stock,p.conditions,p.title
    from products p left join public.product_fit_facts_internal(p_tenant_id,array(select id from products)) f on f.product_id = p.id
$function$;
CREATE OR REPLACE FUNCTION public.bike_fit_board_internal(p_tenant_id uuid, p_bike_id uuid, p_family text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  with loaded as materialized (
    select * from public.fit_load_internal(p_tenant_id,p_bike_id,null,now(),true)
  ), joins(family) as materialized (
    -- Un casco o un candado no se unen a la bici: no tienen nada que calzar.
    select j.family from (select distinct family from public.fit_unions where is_active union select unnest(array['tube','chain'])) j
     where p_family is null or j.family = p_family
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
           j.answer->>'verdict' as verdict, told.hit,
           row_number() over (partition by j.family,j.side order by
             case j.answer->>'verdict' when 'fits' then 0 when 'conditional' then 1 when 'no' then 6
               else case when told.hit and j.answer->>'offer' = 'true' then 2 when told.hit then 3 when j.answer->>'agrees'='false' then 5 else 4 end end,
             (p.stock>0) desc,coalesce(u.uses,0) desc,p.price asc nulls last,p.name,p.product_id) as n
      from judged j cross join lateral jsonb_to_recordset(j.products)
           p(product_id uuid,name text,price numeric,stock integer)
      cross join lateral (select j.answer->>'verdict' = 'unknown' and j.answer->>'agrees' = 'true' and not exists (
        select from jsonb_array_elements(j.answer->'checks') x
         where x->>'says' = 'missing' and x->>'who' = 'part' and coalesce(x->>'weight','stops') = 'stops') as hit) told
      left join popular u on u.product_id=p.product_id
  ), counts as (
    select family,side,count(*) as total,count(*) filter (where verdict='fits') as fits,
           -- Coincide con lo que se sabe, sin que una persona lo haya confirmado: es lo que más se usa.
           count(*) filter (where hit) as agree,
           count(*) filter (where stock>0 and (verdict in ('fits','conditional') or hit)) as in_stock,
           count(*) filter (where stock>0) as stocked,
           count(*) filter (where verdict='conditional') as conditional,
           count(*) filter (where verdict='conflict' or verdict='unknown' and not hit and answer->>'agrees' is distinct from 'false') as pending,
           count(*) filter (where verdict='unknown' and answer->>'agrees'='false') as against,
           count(*) filter (where verdict='no') as rejected,
           jsonb_agg(jsonb_build_object('product_id',product_id,'name',name,'price',price,
              'stock',stock,'used',used,'hit',hit,'answer',answer) order by n) filter(where n <= case when p_family is null then 6 else 60 end) as products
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
CREATE OR REPLACE FUNCTION public.bike_fit_board_v1(p_bike_id uuid, p_family text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
end $function$;
revoke all on function public.bike_fit_board_internal(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.bike_fit_board_v1(uuid, text) from public, anon;
grant execute on function public.bike_fit_board_v1(uuid, text) to authenticated;
comment on function public.bike_fit_board_v1(uuid, text) is
  'Qué repuestos le sirven a una bici: por pieza, qué lleva, cuántos coinciden, cuántos hay y qué falta saber. Con p_family, también los productos.';
commit;
