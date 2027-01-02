-- Lo que distingue a cada repuesto cuando a la bici le falta ese dato: con el largo del eje sin medir, tres motores
-- «coinciden» y lo único que sirve para elegir es que uno tiene 118 y otro 127,5. Y adelante y atrás, si es lo mismo, una fila.
begin;
set local lock_timeout = '4s';

-- Cómo se dice la medida de un repuesto, con las mismas palabras que la de la bici.
create function public.fit_part_says_internal(p_family text, p_check jsonb)
returns text language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select case when jsonb_typeof(p_check -> 'part') = 'object' and p_check #> '{part,v}' not in ('null', '[]', '""') then coalesce(
      public.fit_phrase_internal(p_check ->> 'fact', case when jsonb_typeof(said.v) = 'array' and jsonb_array_length(said.v) = 1 then said.v -> 0 else said.v end, dict.reads),
      p_check #>> '{part,v}') end
    from (select coalesce((select u.reads from public.fit_unions u where u.is_active and u.family = p_family and u.key = p_check ->> 'check'), '{}') as reads) dict
    cross join lateral (select public.fit_values_internal(p_check #> '{part,v}', dict.reads) as v) said
$$;
revoke all on function public.fit_part_says_internal(text, jsonb) from public, anon, authenticated;

create or replace function public.bike_fit_board_v1(p_bike_id uuid default null, p_family text default null, p_told jsonb default null, p_products uuid[] default null)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_open boolean := p_family is not null or p_products is not null;
  v_board jsonb;
  v_told jsonb;
  v_models jsonb;
  v_bike jsonb;
  v_wrong text;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'bike_fit_forbidden';
  end if;

  -- Una bici que no está en el ERP: su modelo si se reconoce uno solo, y lo que dice la persona.
  if p_bike_id is null then
    if jsonb_typeof(p_told) is distinct from 'object' or not p_told ?| array['model', 'wheel', 'tire', 'facts'] then
      raise exception using errcode = '22023', message = 'bike_not_described';
    end if;
    select string_agg(k.key, ', ') into v_wrong from jsonb_each(case when jsonb_typeof(p_told -> 'facts') = 'object' then p_told -> 'facts' else '{}' end) k
     where k.key <> 'bikeType' and not public.bike_fact_valid_internal(k.key, k.value) and not public.bike_fact_valid_internal('rear' || upper(left(k.key, 1)) || substr(k.key, 2), k.value);
    if v_wrong is not null then raise exception using errcode = '22023', message = 'bike_fact_not_valid: ' || v_wrong; end if;
    select jsonb_agg(jsonb_build_object('model_id', m.model_id, 'name', m.name, 'sure', m.sure)) into v_models
      from public.bike_models_named_internal(v_tenant, p_told ->> 'model') m;
    v_told := p_told - 'model_id' || case when v_models #>> '{0,sure}' = 'true' then jsonb_build_object('model_id', v_models #>> '{0,model_id}') else '{}' end;
    select jsonb_strip_nulls(jsonb_build_object('model_id', v_told ->> 'model_id', 'name', case when v_told ? 'model_id' then v_models #>> '{0,name}' end,
             'could_be', case when not v_told ? 'model_id' then v_models end, 'wheels', (select jsonb_agg(s.wheel_size order by s.wheel_size) from public.bike_model_sheets s
               where s.model_id = (v_told ->> 'model_id')::uuid and s.wheel_size <> ''), 'versions', sheet.versions, 'ask', nullif(sheet.question, '')))
      into v_bike from (select 1) one left join public.bike_model_sheets sheet on sheet.model_id = (v_told ->> 'model_id')::uuid and sheet.wheel_size = '';
  end if;

  v_board := public.bike_fit_board_internal(v_tenant, p_bike_id, p_family, v_told, p_products);
  if v_board is null then raise exception using errcode = 'P0002', message = 'bike_not_found'; end if;

  return jsonb_build_object('bike_id', p_bike_id, 'family', p_family) || coalesce(jsonb_build_object('bike', v_bike), '{}') || jsonb_build_object('parts', coalesce((
    with place(system, turn, family, n) as (
      select s.system, s.turn, x.family, x.n
        from (values ('wheels', 1, array['tube','tire','rim','spoke','hub','wheel','valve_small_part','pump']),
                     ('drivetrain', 2, array['chain','cassette','freewheel','rear_derailleur','front_derailleur','shifter','brake_shift_combined_control','chainring']),
                     ('bottom_bracket', 3, array['bottom_bracket','pedal']),
                     ('brakes', 4, array['brake_pad','rotor','brake_caliper','brake_mount_adapter','brake_lever','control_cable','brake_fluid','rim_brake']),
                     ('cockpit', 5, array['headset','fork','stem','handlebar','grip','seatpost','seat_clamp','seatpost_shim'])) s(system, turn, families)
        cross join lateral unnest(s.families) with ordinality x(family, n)
    ), rows_in as (
      select f, p.*, f ->> 'side' as side,
             -- Lo que pide, cuántos hay y qué falta: si adelante y atrás son iguales, es una sola fila.
             jsonb_build_array(f -> 'summary', f -> 'total', f -> 'fits', f -> 'conditional', f -> 'agree', f -> 'in_stock', f -> 'missing') as same
        from jsonb_array_elements(v_board -> 'families') f join place p on p.family = f ->> 'family'
    ), rows_out as (
      select r.*, exists (select from rows_in o where o.family = r.family and o.side <> r.side and o.same = r.same) as twin from rows_in r
    )
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'family', family, 'side', case when not twin then side end, 'system', system,
             'name', coalesce((select w.says from (values ('rotor','Disco de freno'),('brake_pad','Pastillas o patines'),('front_derailleur','Desviador'),('chainring','Plato'),
                                 ('seatpost','Tija'),('seatpost_shim','Reductor de tija'),('control_cable','Piola'),('headset','Dirección'),('wheel','Rueda'),
                                 ('valve_small_part','Repuesto de válvula'),('brake_mount_adapter','Adaptador de freno'),('brake_shift_combined_control','Manilla con mando'),
                                 ('seat_clamp','Collarín'),('brake_fluid','Líquido de freno')) w(part, says) where w.part = family), f ->> 'name'),
             'takes', nullif(nullif(f ->> 'summary', 'Por confirmar'), 'Sin regla de calce'), 'certainty', f -> 'certainty',
             'total', f -> 'total', 'matches', (f ->> 'fits')::integer + (f ->> 'conditional')::integer + (f ->> 'agree')::integer,
             'confirmed', f -> 'fits', 'in_stock', f -> 'in_stock', 'undecided', f -> 'pending', 'not_worn', f -> 'not_worn',
             'missing', (select jsonb_agg(distinct public.fit_fact_label_internal(m #>> '{}')) from jsonb_array_elements(f -> 'missing') m), 'ask', f ->> 'ask',
             'knows', case when v_open then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('label', public.fit_fact_label_internal(k.key), 'from', public.fit_origin_internal(k.value),
                        'sure', k.value ->> 'c' = 'verified',
                        'job', (select j.job_number from public.mechanic_jobs j where j.tenant_id = v_tenant and j.id::text = coalesce(k.value ->> 'job', k.value #>> '{because,job}')),
                        'says', case when k.value ->> 'approximate' = 'true' and jsonb_typeof(k.value -> 'v') = 'array' then (
                            select replace(trim_scale(min(v::numeric))::text, '.', ',') || ' a ' || replace(trim_scale(max(v::numeric))::text, '.', ',') || ' mm' from jsonb_array_elements_text(k.value -> 'v') v)
                          else public.fit_phrase_internal(k.key, k.value -> 'v', coalesce((select u.reads from public.fit_unions u
                            where u.is_active and u.family = rows_out.family and u.fact = k.key and u.reads <> '{}' order by u.place limit 1), '{}')) end))
                        order by case when k.key like '%WheelBsdMm' then 0 else (select min(u.place) from public.fit_unions u where u.is_active and u.family = rows_out.family and u.fact = k.key) end, k.key)
                 from jsonb_each(case when jsonb_typeof(f -> 'known') = 'object' then f -> 'known' else '{}' end) k) end,
             'products', case when v_open then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'product_id', p ->> 'product_id', 'name', p ->> 'name', 'sku', product.sku, 'price', p -> 'price', 'stock', p -> 'stock', 'used', p -> 'used',
                        'image_url', coalesce(nullif(product.image_url_optimized, ''), product.image_url),
                        'verdict', case when p -> 'hit' = 'true' then 'matches' when p #>> '{answer,verdict}' = 'unknown' and p #>> '{answer,agrees}' = 'false' then 'differs'
                                        else p #>> '{answer,verdict}' end,
                        'marks', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('label', coalesce(public.fit_fact_label_internal(
                                             coalesce(c ->> 'fact', case c ->> 'check' when 'size' then 'rearWheelBsdMm' when 'width' then 'rearTireWidthMm' when 'valve' then 'valveType'
                                               when 'stem' then 'rearMinValveLengthMm' when 'cogs' then 'rearCogCount' when 'cog_width' then 'chainWidthFamily' end)), c ->> 'check'),
                                             'says', c ->> 'says', 'who', c ->> 'who', 'has', case when c ->> 'says' <> 'yes' then public.fit_part_says_internal(rows_out.family, c) end,
                                             'solve', case when c ->> 'says' in ('no', 'with') then c ->> 'solve' end)))
                                    from jsonb_array_elements(p #> '{answer,checks}') c))) order by n)
                 from jsonb_array_elements(f -> 'products') with ordinality x(p, n)
                 join public.products product on product.id = (p ->> 'product_id')::uuid and product.tenant_id = v_tenant
                where p_products is not null or p #>> '{answer,verdict}' <> 'no' and p #>> '{answer,agrees}' is distinct from 'false') end))
             order by turn, n, side)
      from rows_out where not (twin and side = 'rear')), '[]'::jsonb));
end $$;

commit;
