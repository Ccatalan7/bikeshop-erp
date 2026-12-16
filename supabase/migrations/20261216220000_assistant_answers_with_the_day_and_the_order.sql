-- El asistente contesta con la lista del día, con lo que falta pedir y con la
-- forma de las ventas (2026-12-16).
--
-- El dueño: «en el reactivo, en el agente que ya existe, te debería responder
-- con CTAs también… puede presentar gráficos interactivos». La app dibuja los
-- botones y el gráfico; aquí está lo que el modelo lee, en renglones cortos para
-- gastar pocos tokens:
--
-- * `assistant_list_today_v1`: lo mismo que «Hoy», en su orden. Antes leía otra
--   lista (entregas y tareas) y podía decir algo distinto de la pestaña de al
--   lado. `agent_today_rows_internal` es la lectura común de las dos.
-- * `assistant_list_stock_needs_v1`: lo que no puede faltar, por necesidad.
--   Antes contestaba por código: una cámara en cero con otras cuatro iguales en
--   el estante salía como quiebre.
-- * `assistant_analyze_sales_period_v3`: la de siempre, más cómo se repartió el
--   período (por día, semana o mes) y cuánto llevaba el anterior a esta altura.

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- «Hoy»: una sola lectura para la pestaña y para el asistente
-- ---------------------------------------------------------------------------

create or replace function public.agent_today_rows_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select coalesce(jsonb_agg(l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end)), '[]'::jsonb)
    from jsonb_array_elements(public.agent_today_list_internal(p_tenant_id, p_actor, p_now)) l(item)
    left join lateral (
      select m.decision, m.until from public.agent_today_marks m
       where m.tenant_id = p_tenant_id and m.item_key = l.item->>'item_key' and m.decision <> 'acted'
         and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
       order by m.created_at desc limit 1) mark on true
   where coalesce(mark.decision, '') not in ('done', 'dismissed')
$function$;

do $hoy$
declare
  v_function regprocedure := 'public.agent_today_v1()'::regprocedure;
  v_body text := pg_get_functiondef(v_function);
  v_from integer := position('  select coalesce(jsonb_agg(l.item || jsonb_build_object(''later_until''' in v_body);
  v_end text := 'where coalesce(mark.decision, '''') not in (''done'', ''dismissed'');';
  v_to integer := position(v_end in v_body);
begin
  if v_from = 0 or v_to < v_from then
    raise exception 'agent_today_v1 no es la que se revisó';
  end if;
  execute left(v_body, v_from - 1)
    || '  v_rows := public.agent_today_rows_internal(v_tenant, v_actor, v_now);'
    || substr(v_body, v_to + length(v_end));
end;
$hoy$;

create or replace function public.agent_today_ago_internal(p_at timestamptz, p_now timestamptz, p_zone text)
returns text
language sql
stable
set search_path = pg_catalog
as $function$
  select case
    when p_at is null then null
    when d.days <= 0 then 'hoy ' || to_char(p_at at time zone p_zone, 'HH24:MI')
    when d.days = 1 then 'ayer ' || to_char(p_at at time zone p_zone, 'HH24:MI')
    when d.days < 14 then 'hace ' || d.days || ' días'
    when d.days < 60 then 'hace ' || round(d.days / 7.0) || ' semanas'
    else 'hace ' || round(d.days / 30.4) || ' meses' end
  from (select (p_now at time zone p_zone)::date - (p_at at time zone p_zone)::date as days) d
$function$;

create or replace function public.agent_money_internal(p_amount numeric)
returns text
language sql
stable
set search_path = pg_catalog
as $function$
  select '$' || replace(to_char(round(p_amount), 'FM999,999,999,990'), ',', '.')
$function$;

-- Una cosa de «Hoy» en un renglón: qué hacer, con quién y el dato que apura.
create or replace function public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamptz, p_zone text)
returns text
language sql
stable
set search_path = pg_catalog, public
as $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      else coalesce(ask, 'Pendiente') end,
    bike, number,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind = 'job_pickup' then coalesce('dijo «' || (p_data#>>'{visit,said}') || '»', 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total) end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end), 480)
    from f
$function$;

create or replace function public.assistant_list_today_v1(p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_tenant uuid;
  v_actor uuid;
  v_owner uuid;
  v_zone text;
  v_now timestamptz := statement_timestamp();
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id, authority.actor_user_id into strict v_tenant, v_actor
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_limit is null or p_limit not between 1 and 20 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_owner := public.agent_today_owner_internal(v_tenant);
  v_zone := public.workshop_time_zone_internal(v_tenant);
  with listed as (
    select n.kind, n.grp, n.data, row_number() over (
             order by case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
                      n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key) as ordinal
      from jsonb_to_recordset(public.agent_today_rows_internal(v_tenant, v_actor, v_now))
           n(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, data jsonb, later_until timestamptz)
     where (n.later_until is null or n.later_until <= v_now)
       and (n.audience = 'shop' or v_owner is null or v_owner = v_actor)
       and n.kind <> 'source_down'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'part', case l.grp when 'first' then 'no espera' when 'pickup' then 'vienen hoy' when 'workshop' then 'en el taller'
                              when 'calm' then 'con calma' else 'en camino' end,
           'what', public.agent_today_line_internal(l.kind, l.data, v_now, v_zone)) order by l.ordinal)
           filter (where l.ordinal <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from listed l;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
end;
$function$;

-- ---------------------------------------------------------------------------
-- Lo que no puede faltar
-- ---------------------------------------------------------------------------

create or replace function public.assistant_list_stock_needs_v1(p_query text, p_scope text, p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_tenant uuid;
  v_words text[];
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_scope is null or p_scope not in ('to_order', 'running_out', 'shelf', 'surplus', 'all')
     or p_limit is null or p_limit not between 1 and 20
     or (p_query is not null and (btrim(p_query) = '' or octet_length(p_query) > 240)) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  -- «cámaras 27,5» encuentra «Cámara 27.5, válvula auto».
  select coalesce(array_agg(distinct case when length(w) > 4 then regexp_replace(w, 'e?s$', '') else w end), '{}')
    into v_words
    from regexp_split_to_table(public.stock_need_fold_internal(p_query), '[^a-z0-9.]+') w
   where length(w) > 1 and w not in ('de', 'del', 'la', 'las', 'el', 'los', 'para', 'con', 'que', 'hay', 'nos', 'me', 'falta', 'faltan', 'queda', 'quedan');
  with needs as materialized (
    select n.*, case
             when n.suggest > 0 then 1
             when n.topup > 0 then 2
             when n.by_eye and n.state = 'unseen' then 3
             when n.state in ('none', 'low') then 4
             when n.state = 'over' then 5 else 6 end as place,
           greatest(n.suggest, n.topup) as units
      from public.stock_needs_now_internal(v_tenant) n
     where case p_scope
             when 'to_order' then n.suggest > 0 or n.topup > 0
             when 'running_out' then not n.by_eye and n.rhythm = 'always' and n.state in ('none', 'low')
             when 'shelf' then n.by_eye
             when 'surplus' then n.state = 'over'
             else true end
       and not exists (
             select 1 from unnest(v_words) w
              where position(w in public.stock_need_fold_internal(concat_ws(' ', n.label, n.family, n.buy->>'supplier',
                      (select string_agg(p.name, ' ') from public.stock_need_products m
                         join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                        where m.tenant_id = v_tenant and m.need_key = n.need_key)))) = 0)
  ), ranked as (
    select needs.*, row_number() over (order by place, (state = 'none') desc,
             case when p_scope = 'surplus' then -months end, per_month desc, label) as ordinal,
           sum(suggest * coalesce((buy->>'cost')::numeric, 0)) over () as must_net,
           count(*) filter (where suggest > 0) over () as must_count
      from needs
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'need', r.label,
           'group', (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place],
           'detail', concat_ws(', ',
             case when r.by_eye then case r.seen when 'plenty' then 'visto: harto' when 'low' then 'visto: poco' when 'none' then 'visto: nada'
                                                 else 'nadie lo ha mirado este mes' end
                  when r.have <= 0 then 'no queda' when r.have = 1 then 'queda 1' else 'quedan ' || r.have end,
             case when r.coming > 0 then 'vienen ' || r.coming::integer end,
             case when r.on_site > 0 then r.on_site::integer || ' en una caja sin ingresar' end,
             case when r.per_month > 0 then 'se van ' || replace(trim_scale(r.per_month)::text, '.', ',') || ' al mes' end,
             case when r.months >= 24 then 'alcanza para ' || round(r.months / 12) || ' años'
                  when r.months >= 2 then 'alcanza para ' || round(r.months) || ' meses'
                  when r.months * 4.3 >= 1.5 then 'alcanza para ' || round(r.months * 4.3) || ' semanas'
                  when r.months > 0 then 'alcanza para una semana' end,
             case r.rhythm when 'sometimes' then 'se usa a veces' when 'order' then 'sólo a pedido' end),
           'orderUnits', r.units,
           'orderNet', round(r.units * coalesce((r.buy->>'cost')::numeric, 0)),
           'product', r.buy->>'name',
           'supplierName', r.buy->>'supplier',
           'mustOrderCount', case when r.ordinal = 1 then r.must_count end,
           'mustOrderNet', case when r.ordinal = 1 then round(r.must_net) end) order by r.ordinal)
           filter (where r.ordinal <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from ranked r;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
end;
$function$;

-- ---------------------------------------------------------------------------
-- Cómo van las ventas
-- ---------------------------------------------------------------------------

create or replace function public.assistant_analyze_sales_period_v3(
  p_basis text, p_range_mode text, p_relative_period text, p_start_date text, p_end_date text, p_invoice_status text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '6000ms'
as $function$
declare
  v_tenant uuid;
  v_zone text;
  v_today date;
  v_answer jsonb;
  v_item jsonb;
  v_from date;
  v_to date;
  v_before_from date;
  v_before_to date;
  v_unit text;
  v_series jsonb;
  v_before numeric;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.sales') authority;
  v_answer := public.assistant_analyze_sales_period_v2(p_basis, p_range_mode, p_relative_period, p_start_date, p_end_date, p_invoice_status);
  v_item := v_answer#>'{items,0}';
  v_from := (v_item->>'startDate')::date;
  v_to := (v_item->>'endDate')::date;
  select coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago') into v_zone from public.tenants t where t.id = v_tenant;
  v_today := (statement_timestamp() at time zone v_zone)::date;

  -- El anterior, a la misma altura: noviembre hasta el 16 contra diciembre
  -- hasta el 16. Un mes entero se compara con el mes entero de antes.
  if v_from = date_trunc('month', v_from)::date and (v_to = v_today or v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1)
     and v_to < (date_trunc('month', v_from) + interval '1 month')::date then
    v_before_from := (v_from - interval '1 month')::date;
    v_before_to := case when v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1 then v_from - 1
                        else least((v_to - interval '1 month')::date, v_from - 1) end;
  elsif v_from = date_trunc('year', v_from)::date and v_to - v_from > 31 then
    v_before_from := (v_from - interval '1 year')::date;
    v_before_to := (v_to - interval '1 year')::date;
  else
    v_before_from := v_from - greatest(v_to - v_from + 1, 7);
    v_before_to := v_before_from + (v_to - v_from);
  end if;
  v_unit := case when v_to - v_from <= 31 then 'day' when v_to - v_from <= 120 then 'week' else 'month' end;

  -- Las mismas reglas que la cifra del período (`…_v2`): sin estado, lo
  -- emitido no cuenta las anuladas.
  with invoice as materialized (
    select i.id, i.total, (i.date at time zone v_zone)::date as on_day,
           case when lower(coalesce(i.status, '')) in ('cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada') then 'cancelled'
                when lower(coalesce(i.status, '')) in ('paid', 'pagado', 'pagada') or coalesce(i.balance, 0) <= 0 then 'paid'
                else 'open' end as state
      from public.sales_invoices i
     where i.tenant_id = v_tenant and lower(coalesce(i.status, '')) not in ('draft', 'borrador')
  ), money as materialized (
    select i.on_day, i.total as amount
      from invoice i
     where p_basis = 'issued' and i.on_day between v_before_from and v_to
       and case p_invoice_status when 'any' then i.state <> 'cancelled' else i.state = p_invoice_status end
    union all
    select (p.date at time zone v_zone)::date, p.amount
      from public.sales_payments p
      join invoice i on i.id = p.invoice_id
     where p_basis = 'collected' and p.tenant_id = v_tenant and p.deleted_at is null and p.amount > 0
       and (p.date at time zone v_zone)::date between v_before_from and v_to
       and (p_invoice_status = 'any' or i.state = p_invoice_status)
  ), bucket as (
    select b::date as starts from generate_series(date_trunc(v_unit, v_from::timestamp), v_to::timestamp, ('1 ' || v_unit)::interval) b
  )
  select (select coalesce(sum(m.amount), 0) from money m where m.on_day between v_before_from and v_before_to),
         (select jsonb_agg(to_char(b.starts, 'YYYY-MM-DD') || '|' || round(coalesce((
                    select sum(m.amount) from money m
                     where m.on_day between v_from and v_to and date_trunc(v_unit, m.on_day::timestamp)::date = b.starts), 0))
                  order by b.starts) from bucket b)
    into v_before, v_series;
  -- Sin ventas anotadas desde antes, ese período está a medias y no se compara.
  if not exists (select 1 from public.sales_invoices i where i.tenant_id = v_tenant and (i.date at time zone v_zone)::date < v_before_from) then
    v_before := null;
  end if;

  return jsonb_set(v_answer, '{items,0}', v_item || jsonb_build_object(
    'previousStartDate', v_before_from, 'previousEndDate', v_before_to, 'previousTotalAmount', round(v_before),
    'chart', case p_basis when 'issued' then 'ventas-' else 'cobros-' end || v_from, 'chartUnit', v_unit, 'chartPoints', coalesce(v_series, '[]'::jsonb)));
end;
$function$;

-- ---------------------------------------------------------------------------
-- Los recibos: dos herramientas nuevas (cuerpo de 20261216130000)
-- ---------------------------------------------------------------------------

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
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

revoke all on function public.agent_today_rows_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_ago_internal(timestamptz, timestamptz, text) from public, anon, authenticated, service_role;
revoke all on function public.agent_money_internal(numeric) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_line_internal(text, jsonb, timestamptz, text) from public, anon, authenticated, service_role;
revoke all on function public.assistant_list_today_v1(integer) from public, anon, authenticated, service_role;
revoke all on function public.assistant_list_stock_needs_v1(text, text, integer) from public, anon, authenticated, service_role;
revoke all on function public.assistant_analyze_sales_period_v3(text, text, text, text, text, text) from public, anon, authenticated, service_role;
revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.assistant_list_today_v1(integer) to authenticated;
grant execute on function public.assistant_list_stock_needs_v1(text, text, integer) to authenticated;
grant execute on function public.assistant_analyze_sales_period_v3(text, text, text, text, text, text) to authenticated;

commit;
