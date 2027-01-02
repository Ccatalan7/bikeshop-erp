-- Vuelve al estado anterior a 20270102270000.
begin;
set local lock_timeout = '4s';
CREATE OR REPLACE FUNCTION public.bike_fit_board_v1(p_bike_id uuid DEFAULT NULL::uuid, p_family text DEFAULT NULL::text, p_told jsonb DEFAULT NULL::jsonb, p_products uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
             'missing', (select jsonb_agg(distinct public.fit_fact_label_internal(m #>> '{}')) from jsonb_array_elements(f -> 'missing') m), 'missing_facts', case when v_open then (
               select jsonb_agg(jsonb_build_object('label', q.label, 'keys', q.keys) order by q.label) from (
                 select public.fit_fact_label_internal(m #>> '{}') as label,
                        case when m #>> '{}' not like '{side}%' then jsonb_build_array(m #>> '{}')
                             when side is null or twin then jsonb_build_array(replace(m #>> '{}', '{side}', 'front'), replace(m #>> '{}', '{side}', 'rear'))
                             else jsonb_build_array(replace(m #>> '{}', '{side}', side)) end as keys
                   from jsonb_array_elements(f -> 'missing') m) q) end,
             'ask', f ->> 'ask',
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
end $function$;
CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('list_today', 'read', 'allowed', 20),
    ('list_stock_needs', 'read', 'allowed', 20),
    ('read_fitment_guide', 'read', 'allowed', 3),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_business_result', 'read', 'allowed', 6),
    ('cut_business', 'read', 'allowed', 62),
    ('check_available_funds', 'read', 'allowed', 1),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('read_chats', 'read', 'allowed', 5),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('explore_data', 'read', 'allowed', 20),
    ('query_data', 'read', 'allowed', 200),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_stock_event', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;
commit;
