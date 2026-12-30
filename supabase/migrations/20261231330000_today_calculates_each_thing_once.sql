-- «Hoy» calcula cada cosa una vez (R-333).
--
-- Es la segunda lectura que más ocupa la base: 2.200 en diez días, 0,8 s cada una estando sola. No había una parte culpable: el stock
-- entero es 22 %. Contadas las llamadas de una lectura (`track_functions`, 30-12-2026), lo que sobraba era trabajo repetido o botado.
--
-- 1. LO QUE SE CALCULABA Y SE BOTABA. Las cuentas por pagar armaban también los pedidos a proveedores, que ahí no salen. Lo pedido en un
--    trabajo de antes del 18-12-2026 se leía con todas sus reglas para descartarlo después. A cada trabajo se le buscaba qué preguntó el
--    cliente, aunque no hubiera nada que contestar. El nombre, la foto y el precio de mil productos, para quedarse con 203.
-- 2. LO QUE SE CALCULABA MÁS DE UNA VEZ. El costo de hoy de AliExpress, dos. El plazo de la bodega de una bici, cinco. Cada línea
--    vendida se volvía a leer por cada servicio: 81.000 comparaciones para 1.200 líneas.
-- 3. LA ZONA HORARIA DEL TALLER, 1.707 VECES. Escrita en un `with` o en un `lateral` de una fila, la base la copia en cada lugar donde
--    se usa y la llama por fila. Con `materialized` o como subconsulta, una.
-- 4. LO QUE SE BUSCABA DE A UNO porque la base creía que venía una fila: los 1.500 productos por contar, los movimientos del banco.
-- 5. LAS REGLAS QUE CORREN POR FILA: si un mensaje llegó, de qué parte es una línea, si un trabajo está en espera. Unas se llamaban en vez
--    de escribirse dentro de la consulta; otras volvían a compilar sus expresiones cada vez.
--
-- No se guarda nada de una lectura para otra: no hay respuesta vieja que mostrar. La respuesta es la misma, fila por fila.
--
-- Contrato: docs/development/AGENT_DATABASE_CONTRACT.md, «Una lectura que hace veinte cosas».
-- Prueba: supabase/tests/today_calculates_each_thing_once.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231330000_today_calculates_each_thing_once.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;


-- 1. Lo que se calculaba y se botaba ------------------------------------------------------------------------------------------

-- Las cuentas por pagar: «Hoy» pide tres tipos y se armaban los cinco, con los pedidos a proveedores enteros.
create function public.bills_ahead_all_internal(p_tenant_id uuid, p_until date, p_now timestamp with time zone, p_kinds text[])
 RETURNS TABLE(bill_key text, kind text, label text, month date, amount numeric, due_on date, estimated boolean, unclear boolean, ref_id uuid, account_id uuid, settled_from text, settled_on date, settled_amount numeric, settled_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  -- `p_kinds`, sólo esos tipos; sin él, todos. Lo que no se pide no se calcula: «Hoy» pregunta por el IVA, los pagos del mes y lo
  -- anotado, y hasta el 30-12-2026 se armaban también los pedidos a proveedores para botarlos (R-333).
  with place as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today,
           date_trunc('month', p_now at time zone zone.name)::date as this_month
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), bills as (
    -- El IVA de los meses ya cerrados. Se miran seis para que un pago viejo
    -- encuentre su mes, y se preguntan los cuatro últimos.
    select 'vat:' || to_char(vat.month, 'YYYY-MM') as bill_key, 'vat' as kind, null::text as label, vat.month, vat.due as amount,
           vat.due_on, true as estimated, null::uuid as ref_id, null::uuid as account_id
      from place
      cross join lateral public.vat_months_internal(p_tenant_id, (place.this_month - interval '6 months')::date,
                                                    (place.this_month - interval '1 month')::date, p_now) vat
     where vat.paid_on is null and vat.due > 0 and vat.month >= place.this_month - interval '4 months' and (p_kinds is null or 'vat' = any (p_kinds))
    union all
    -- El de fin de mes que espera la cartola no se pierde porque empezó otro.
    select 'monthly:' || md5(learned.payee) || ':' || to_char(turn.month, 'YYYY-MM'), 'monthly', learned.label, turn.month::date, learned.amount,
           least(turn.month::date + learned.due_day - 1, (turn.month + interval '1 month')::date - 1), true, null, learned.account_id
      from place
      cross join public.learned_monthly_bills_internal(p_tenant_id, p_now) learned
      cross join lateral generate_series(
        place.this_month::timestamp - make_interval(months => case when public.agent_today_statement_mode_internal(p_tenant_id) then 1 else 0 end),
        date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
     where date_trunc('month', learned.last_on::timestamp) < turn.month and (p_kinds is null or 'monthly' = any (p_kinds))
    union all
    select 'planned:' || bill.id || ':' || turn.due_on, 'planned', bill.label, date_trunc('month', turn.due_on::timestamp)::date, bill.amount,
           turn.due_on, false, bill.id, bill.account_id
      from place
      join public.planned_bills bill on bill.tenant_id = p_tenant_id and bill.is_active
      cross join lateral (
        select (bill.first_on + make_interval(months => n * coalesce(bill.every_months, 0)))::date as due_on
          from generate_series(0, case when bill.every_months is null then 0 else 600 / bill.every_months end) n
      ) turn
     where turn.due_on <= p_until and turn.due_on > place.today - 75 and (p_kinds is null or 'planned' = any (p_kinds))
       -- Su gasto ya está en el libro.
       and not exists (
         select 1 from public.expense_lines line
           join public.expenses expense on expense.id = line.expense_id and expense.tenant_id = p_tenant_id
          where line.account_id = bill.account_id and expense.posting_status = 'posted' and expense.total_amount >= bill.amount * 0.6
            and (expense.issue_date at time zone place.zone)::date between turn.due_on - 20 and turn.due_on + 20)
    union all
    -- Compras recibidas que se deben, y pedidos que el proveedor espera que se
    -- transfieran.
    select 'purchase:' || invoice.id, 'purchase', invoice.supplier_name, null, invoice.balance,
           coalesce(invoice.due_date, invoice.date)::date, false, invoice.id, null
      from public.purchase_invoices invoice
     where invoice.tenant_id = p_tenant_id and invoice.balance > 0
       and public.purchase_invoice_is_posted_internal(invoice.status) and (p_kinds is null or 'purchase' = any (p_kinds))
    union all
    select 'order:' || (pending.data#>>'{order,id}'), 'order', pending.data#>>'{order,supplier}', null,
           (pending.data#>>'{order,total}')::numeric, place.today, false, (pending.data#>>'{order,id}')::uuid, null
      from place cross join lateral public.agent_today_orders_internal(p_tenant_id, null, p_now) pending
     where pending.kind = 'order_pay' and (p_kinds is null or 'order' = any (p_kinds))
  )
  select bills.bill_key, bills.kind, bills.label, bills.month, round(bills.amount), bills.due_on, bills.estimated,
         -- Venció y no aparece pagado.
         bills.kind in ('vat', 'monthly', 'planned') and bills.due_on < place.today - 3,
         bills.ref_id, bills.account_id, settled.source, settled.paid_on, settled.amount, settled.settled_at
    from bills cross join place
    left join public.bill_settlements settled
      on settled.tenant_id = p_tenant_id and settled.bill_key = bills.bill_key
         -- Si su asiento se revirtió o su gasto se borró, vuelve a deberse.
     and (settled.source in ('bank', 'none')
          or exists (select 1 from public.journal_entries entry
                      where entry.id = settled.journal_entry_id and entry.status = 'posted'
                        and not exists (select 1 from public.journal_entries undone
                                         where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id and undone.status = 'posted'))
          or exists (select 1 from public.expenses expense
                      where expense.id = settled.expense_id and expense.posting_status <> 'void'))
   where bills.due_on <= p_until and bills.amount >= 1
$function$;

CREATE OR REPLACE FUNCTION public.bills_ahead_all_internal(p_tenant_id uuid, p_until date, p_now timestamp with time zone DEFAULT now())
 RETURNS TABLE(bill_key text, kind text, label text, month date, amount numeric, due_on date, estimated boolean, unclear boolean, ref_id uuid, account_id uuid, settled_from text, settled_on date, settled_amount numeric, settled_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select bill.bill_key, bill.kind, bill.label, bill.month, bill.amount, bill.due_on, bill.estimated, bill.unclear, bill.ref_id, bill.account_id,
         bill.settled_from, bill.settled_on, bill.settled_amount, bill.settled_at
    from public.bills_ahead_all_internal(p_tenant_id, p_until, p_now, null) bill
$function$;

select pg_temp.patch_function('public.agent_today_bills_all_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$      from place cross join lateral public.bills_ahead_internal(p_tenant_id, place.today + 5, p_now) bill
     where bill.kind in ('vat', 'monthly', 'planned')
$a$,
    $b$      -- Sólo esos tres se calculan: las compras y los pedidos tienen su propia fila.
      from place cross join lateral public.bills_ahead_all_internal(p_tenant_id, place.today + 5, p_now, array['vat', 'monthly', 'planned']) bill
     where bill.settled_from is null
$b$)));

select pg_temp.patch_function('public.job_gaps_internal(uuid,uuid[],boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    from public.job_request_gaps_saved_internal(p_tenant_id, p_job_ids, p_later) gap
   where public.job_request_gaps_on_internal(p_tenant_id)
     -- Lo que la bici se llevó sin hacer cuenta desde que existe la regla.
     and (not p_later or exists (
           select 1 from public.mechanic_jobs job
            where job.id = gap.job_id and job.tenant_id = p_tenant_id
              and job.created_at >= timestamptz '2026-12-18 00:00:00-03'))
$a$,
    $b$    from public.job_request_gaps_saved_internal(p_tenant_id,
           -- Lo que la bici se llevó sin hacer cuenta desde que existe la regla: un trabajo de antes no se lee, en vez de leerlo y botarlo.
           case when p_later is not false then array(
                  select job.id from public.mechanic_jobs job
                   where job.id = any (p_job_ids) and job.tenant_id = p_tenant_id
                     and job.created_at >= timestamptz '2026-12-18 00:00:00-03')
                else p_job_ids end, p_later) gap
   where public.job_request_gaps_on_internal(p_tenant_id)
$b$)));

select pg_temp.patch_function('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  with zone as (
$a$,
    $b$  with zone as materialized (
$b$),
  jsonb_build_array($a$      left join lateral public.agent_today_asked_internal(p_tenant_id, chat.conversation_id, chat.answered_sequence, p_now) asked on chat.waits_answer
$a$,
    $b$      -- Sólo donde hay algo que contestar: puesta en el `on`, se leía el chat de cada trabajo y después se botaba.
      left join lateral (
        select question.said, question.since from (select 1 where chat.waits_answer) waits
         cross join lateral public.agent_today_asked_internal(p_tenant_id, chat.conversation_id, chat.answered_sequence, p_now) question) asked on true
$b$)));

select pg_temp.patch_function('public.stock_need_position_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  ), buying as (
    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, entre lo que tiene a quién pedirse. Lo que su proveedor no tiene va después.
    select distinct on (member.need_key) member.need_key,
           case when product.price > 0 and costs.cost > 0 then greatest(product.price / 1.19 / costs.cost - 1, 0) end as ratio,
           case when member.bought_on is not null or supplier.id is not null then jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'image_url', coalesce(nullif(product.image_url_optimized,''),product.image_url),
             'stock',coalesce(product.stock_quantity,product.inventory_qty,0), 'price', product.price, 'cost', costs.cost, 'bought_on', member.bought_on,
             'supplier_id', supplier.id, 'supplier', supplier.name, 'ali', costs.ali, 'out_on', refused.day)) || costs.said end as buy
      from public.stock_need_products member
$a$,
    $b$  ), refusals as materialized (
    select said.product_id, said.supplier_id, said.answered_at
      from public.stock_need_asks said
     where said.tenant_id = p_tenant_id and said.offered < said.quantity and said.answered_at > clock_timestamp() - interval '21 days'
  ), chosen as (
    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, entre lo que tiene a quién pedirse. Lo que su proveedor no tiene va después.
    select distinct on (member.need_key) member.need_key, member.product_id, member.bought_on, supplier.id as supplier_id, supplier.name as supplier,
           costs.cost, costs.ali, costs.said, refused.day as out_on
      from public.stock_need_products member
$b$),
  jsonb_build_array($a$        select max(said.answered_at)::date as day from public.stock_need_asks said
         where said.tenant_id = p_tenant_id and said.product_id = member.product_id and said.supplier_id = supplier.id
           and said.offered < said.quantity and said.answered_at > clock_timestamp() - interval '21 days'
           and (member.bought_on is null or member.bought_on <= said.answered_at::date)) refused on true
$a$,
    $b$        select max(said.answered_at)::date as day from refusals said
         where said.product_id = member.product_id and said.supplier_id = supplier.id
           and (member.bought_on is null or member.bought_on <= said.answered_at::date)) refused on true
$b$),
  jsonb_build_array($a$supplier.id is not null desc, (refused.day is null and not costs.gone) desc, member.sold_year desc, member.bought_on desc nulls last, member.product_id
$a$,
    $b$supplier.id is not null desc, (refused.day is null and not costs.gone) desc, member.sold_year desc, member.bought_on desc nulls last, member.product_id
  ), buying as (
    -- Con su nombre, su foto y su precio, sólo el elegido: armarlo para los mil productos era tirar cuatro de cada cinco.
    select chosen.need_key,
           case when product.price > 0 and chosen.cost > 0 then greatest(product.price / 1.19 / chosen.cost - 1, 0) end as ratio,
           case when chosen.bought_on is not null or chosen.supplier_id is not null then jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'image_url', coalesce(nullif(product.image_url_optimized,''),product.image_url),
             'stock',coalesce(product.stock_quantity,product.inventory_qty,0), 'price', product.price, 'cost', chosen.cost, 'bought_on', chosen.bought_on,
             'supplier_id', chosen.supplier_id, 'supplier', chosen.supplier, 'ali', chosen.ali, 'out_on', chosen.out_on)) || chosen.said end as buy
      from chosen
      join public.products product on product.id = chosen.product_id and product.tenant_id = p_tenant_id
$b$),
  jsonb_build_array($a$      left join lateral (select public.stock_need_contents_internal(buying.buy->>'name', (buying.buy->>'cost')::numeric) as contents
                          where need.by_eye) box on true
$a$,
    $b$      left join lateral (select case when need.by_eye then public.stock_need_contents_internal(buying.buy->>'name', (buying.buy->>'cost')::numeric) end as contents) box on true
$b$)));

-- 2. Lo que se calculaba más de una vez ---------------------------------------------------------------------------------------

-- El pedido en curso, con el costo que ya trae cada necesidad.
create function public.stock_cart_rows_internal(p_tenant uuid, p_needs jsonb)
 RETURNS TABLE(id uuid, line_key text, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- `p_needs`, las necesidades de quien ya las leyó (`stock_needs_now_internal`): traen el costo de hoy del producto que pide cada una, y
  -- ése no se vuelve a calcular. Sin él, se busca el de todos.
  with open as materialized (
    select line.id, line.tenant_id, line.line_key, line.revision, line.kind, line.supplier_id, line.need_key, line.product_id, line.job_part_id,
           line.quantity, line.actor_id, line.updated_at, line.ask_id, line.listing
      from public.stock_cart_open_internal(p_tenant) line
  ), known as materialized (
    select distinct on (line.product_id, line.supplier_id) line.product_id, line.supplier_id, (need.buy ->> 'cost')::numeric as cost, need.buy -> 'ali' as ali,
           -- Lo que `stock_costs_internal` dice de ese precio.
           (select coalesce(jsonb_object_agg(part.key, part.value), '{}'::jsonb) from jsonb_each(need.buy) part
             where part.key in ('cost_from', 'cost_on', 'paid', 'gone')) as said
      from open line
      join jsonb_to_recordset(p_needs) as need(buy jsonb) on need.buy ->> 'product_id' = line.product_id::text and need.buy ->> 'supplier_id' = line.supplier_id::text
  ), costs as materialized (
    select known.product_id, known.supplier_id, known.cost, known.ali, known.said from known
    union all
    select today.product_id, today.supplier_id, today.cost, today.ali, today.said
      from (select jsonb_agg(jsonb_build_object('product_id', line.product_id, 'supplier_id', line.supplier_id)) as pairs
              from open line
             where line.product_id is not null and line.supplier_id is not null
               and not exists (select 1 from known where known.product_id = line.product_id and known.supplier_id = line.supplier_id)) missing
     cross join lateral public.stock_costs_internal(p_tenant, missing.pairs) today
     where missing.pairs is not null
  )
  select c.id,c.line_key,jsonb_strip_nulls(jsonb_build_object(
    'id',c.id,'revision',c.revision,'kind',c.kind,'supplier_id',c.supplier_id,'supplier',s.name,
    'need_key',c.need_key,'product_id',c.product_id,'job_part_id',c.job_part_id,
    'quantity',c.quantity,'actor_id',c.actor_id,'updated_at',c.updated_at,
    'actor',coalesce(nullif(btrim(e.first_name),''),'Equipo'),
    'pending_chat_id',case when a.cancelled_at is null then a.conversation_id end,
    'listing',c.listing,
    'official',case when c.kind='listing' and public.aliexpress_prices_on_internal(p_tenant) then (
      select public.aliexpress_quote_offer_internal(p_tenant,chosen.item_id,chosen.sku_id,chosen.units)
        from public.stock_cart_listings_internal(p_tenant) chosen where chosen.line_id=c.id) end,
    'buy',case when p.id is not null then jsonb_build_object(
      'product_id',p.id,'name',p.name,'sku',p.sku,'price',p.price,
      'ali',o.ali,'cost',coalesce(o.cost,p.cost),
      'bought_on',case when m.supplier_id=c.supplier_id then m.bought_on end,
      'contents',(select nullif(public.stock_need_contents_internal(p.name,coalesce(case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost)),1)
                    from public.stock_needs eye where eye.tenant_id=c.tenant_id and eye.need_key=c.need_key and eye.by_eye),
      'stock',coalesce(p.stock_quantity,p.inventory_qty,0),
      'image_url',coalesce(nullif(p.image_url_optimized,''),p.image_url),
      'supplier_id',c.supplier_id,'supplier',s.name)||coalesce(o.said,'{}'::jsonb) end))
    from open c
    left join public.stock_need_asks a on a.id=c.ask_id and a.tenant_id=c.tenant_id
    left join public.suppliers s on s.id=c.supplier_id and s.tenant_id=c.tenant_id
    left join public.products p on p.id=c.product_id and p.tenant_id=c.tenant_id
    left join public.stock_need_products m on m.product_id=p.id and m.tenant_id=c.tenant_id
    left join costs o on o.product_id=c.product_id and o.supplier_id=c.supplier_id
    left join public.user_profiles u on u.user_id=c.actor_id and u.tenant_id=c.tenant_id
    left join public.employees e on e.id=u.employee_id and e.tenant_id=c.tenant_id
$function$;

CREATE OR REPLACE FUNCTION public.stock_cart_rows_internal(p_tenant uuid)
 RETURNS TABLE(id uuid, line_key text, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select line.id, line.line_key, line.data from public.stock_cart_rows_internal(p_tenant, null) line
$function$;

select pg_temp.patch_function('public.stock_orders_internal(uuid,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$      from public.stock_cart_rows_internal(p_tenant_id) r
$a$,
    $b$      from public.stock_cart_rows_internal(p_tenant_id, p_needs) r
$b$),
  jsonb_build_array($a$     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  )
$a$,
    $b$     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  ), sellers as materialized (
    select supplier.id, supplier.name, supplier.is_active and public.supplier_no_tax_internal(p_tenant_id, supplier.id) as no_tax
      from public.suppliers supplier
     where supplier.tenant_id = p_tenant_id and supplier.id in (select lines.supplier_id from lines)
  )
$b$),
  jsonb_build_array($a$    join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
   cross join lateral (select s.is_active and public.supplier_no_tax_internal(p_tenant_id, s.id) as no_tax) taxed
$a$,
    $b$    join sellers s on s.id = l.supplier_id
$b$),
  jsonb_build_array($a$(select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid$a$,
    $b$(select case when s.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid$b$)));

select pg_temp.patch_function('public.stock_needs_now_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$on_site, coming, seen, seen_at, months, state, suggest, topup, buy, worth, loses, returns) as ($a$,
    $b$on_site, coming, seen, seen_at, months, state, suggest, topup, buy, worth, loses, returns) as materialized ($b$)));

select pg_temp.patch_function('public.job_storage_internal(public.mechanic_jobs,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$(select public.job_pickup_free_until_internal(p_job.tenant_id, told.at, terms.free_days) as until) free$a$,
    $b$(select public.job_pickup_free_until_internal(p_job.tenant_id, told.at, terms.free_days) as until offset 0) free$b$),
  jsonb_build_array($a$::date - free.until, 0) as days) counted$a$,
    $b$::date - free.until, 0) as days offset 0) counted$b$)));

select pg_temp.patch_function('public.service_prices_now_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    select p.id, p.name, p.sku, p.price, coalesce(p.show_on_website and p.is_published, false) as on_web
$a$,
    $b$    select p.id, p.id::text as key, p.name, p.sku, p.price, coalesce(p.show_on_website and p.is_published, false) as on_web
$b$),
  jsonb_build_array($a$  ), lines as (
    select s.id, s.price, (item.value->>'quantity')::numeric as quantity, (item.value->>'unit_price')::numeric as unit_price
      from today
$a$,
    $b$  ), sold as materialized (
    -- Cada línea vendida, ya leída: antes se volvía a leer por cada servicio, 68 veces las 1.200.
    select item.value->>'product_id' as product, (item.value->>'quantity')::numeric as quantity, (item.value->>'unit_price')::numeric as unit_price
      from today
$b$),
  jsonb_build_array($a$      join services s on s.id::text = item.value->>'product_id'
     where coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$' and coalesce(item.value->>'unit_price', '') ~ '^\d+(\.\d+)?$'
$a$,
    $b$     where coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$' and coalesce(item.value->>'unit_price', '') ~ '^\d+(\.\d+)?$'
  ), lines as (
    select s.id, s.price, sold.quantity, sold.unit_price from sold join services s on s.key = sold.product
$b$)));

select pg_temp.patch_function('public.freight_to_record_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$       and max((event.details->>'due')::numeric) > 0
  )
$a$,
    $b$       and max((event.details->>'due')::numeric) > 0
  ), paid as materialized (
    select regexp_replace(coalesce(expense.document_number, ''), '\D', '', 'g') as document,
           regexp_replace(coalesce(expense.reference, ''), '\D', '', 'g') as reference
      from public.expenses expense
     where expense.tenant_id = p_tenant_id and expense.posting_status <> 'void'
  )
$b$),
  jsonb_build_array($a$           select 1 from public.expenses expense
            where expense.tenant_id = p_tenant_id and expense.posting_status <> 'void'
              and (regexp_replace(coalesce(expense.document_number, ''), '\D', '', 'g') in (bill.folio, boxes.freight_order)
                   or regexp_replace(coalesce(expense.reference, ''), '\D', '', 'g') in (bill.folio, boxes.freight_order)))
$a$,
    $b$           select 1 from paid
            where paid.document in (bill.folio, boxes.freight_order) or paid.reference in (bill.folio, boxes.freight_order))
$b$)));

-- La lista de repuestos se arma tres veces en una lectura (los que faltan, los que se piden, los que vienen): se prepara una.
select pg_temp.patch_function('public.job_parts_display_internal(uuid,uuid[],timestamptz,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    ), jobs as (
      select job.id, job.job_number, job.status_updated_at, upper(btrim(coalesce(status.code, job.status, ''))) as code,
$a$,
    $b$    ), open as materialized (
      -- Primero cuáles están abiertos: son 18 de 737. Su cliente y su bici, sólo de ésos.
      select job.id, job.tenant_id, job.job_number, job.status_updated_at, job.customer_id, job.bike_id, coalesce(status.code, job.status, '') as code
        from public.mechanic_jobs job
        left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind <> 'sale'
         and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
         and (p_job_ids is null or job.id = any (p_job_ids))
    ), jobs as (
      select job.id, job.job_number, job.status_updated_at, upper(btrim(job.code)) as code,
$b$),
  jsonb_build_array($a$        from public.mechanic_jobs job
        left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind <> 'sale'
         and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
         and (p_job_ids is null or job.id = any (p_job_ids))
    ), parts as (
$a$,
    $b$        from open job
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
    ), parts as (
$b$),
  jsonb_build_array($a$ SET search_path TO 'pg_catalog', 'public'
$a$,
    $b$ SET search_path TO 'pg_catalog', 'public'
 SET plan_cache_mode TO 'force_generic_plan'
$b$)));

-- 3. La zona horaria, una vez por consulta ------------------------------------------------------------------------------------

select pg_temp.patch_function('public.workshop_open_periods_internal(uuid,date,date)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$with tz as ($a$,
    $b$with tz as materialized ($b$)));

select pg_temp.patch_function('public.agent_today_rhythm_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  with zone as (select$a$,
    $b$  with zone as materialized (select$b$)));

select pg_temp.patch_function('public.stock_supplier_rhythm_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$(i.date at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day$a$,
    $b$(i.date at time zone (select public.workshop_time_zone_internal(p_tenant_id)))::date as day$b$),
  jsonb_build_array($a$(min(r.received_at) at time zone public.workshop_time_zone_internal(p_tenant_id))::date - b.day$a$,
    $b$(min(r.received_at) at time zone (select public.workshop_time_zone_internal(p_tenant_id)))::date - b.day$b$)));

select pg_temp.patch_function('public.aliexpress_offers_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$select public.aliexpress_discount_internal(p_tenant_id) as discount
$a$,
    $b$select public.aliexpress_discount_internal(p_tenant_id) as discount, public.workshop_time_zone_internal(p_tenant_id) as zone
$b$),
  jsonb_build_array($a$(q.read_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as read_on$a$,
    $b$(q.read_at at time zone usual.zone)::date as read_on$b$)));

select pg_temp.patch_function('public.aliexpress_variants_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$(so.ordered_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as on_day$a$,
    $b$(so.ordered_at at time zone (select public.workshop_time_zone_internal(p_tenant_id)))::date as on_day$b$),
  jsonb_build_array($a$(find.confirmed_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date, member.bought_on,$a$,
    $b$(find.confirmed_at at time zone (select public.workshop_time_zone_internal(p_tenant_id)))::date, member.bought_on,$b$)));

select pg_temp.patch_function('public.stock_need_asks_open_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$(ask.asked_at at time zone public.workshop_time_zone_internal(ask.tenant_id))::date as asked_on$a$,
    $b$(ask.asked_at at time zone (select public.workshop_time_zone_internal(p_tenant_id)))::date as asked_on$b$)));

-- 4. Lo que se buscaba de a uno -----------------------------------------------------------------------------------------------

select pg_temp.patch_function('public.stock_count_items_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$     where p.tenant_id = p_tenant_id and p.is_active and p.merged_into_product_id is null
       and coalesce(p.product_type, 'product') <> 'service' and not coalesce(p.is_service, false) and not coalesce(p.is_set, false)
       and coalesce(p.track_stock, true) and coalesce(p.purchase_treatment, 'inventory') = 'inventory'
  )
$a$,
    $b$     -- Sin `coalesce`: con él la base cree que queda un producto, y busca los 1.500 de a uno.
     where p.tenant_id = p_tenant_id and p.is_active and p.merged_into_product_id is null
       and p.product_type is distinct from 'service' and p.is_service is not true and p.is_set is not true
       and p.track_stock is not false and (p.purchase_treatment = 'inventory' or p.purchase_treatment is null)
  ), moved as materialized (
    select distinct m.product_id from public.stock_movements m
     where m.tenant_id = p_tenant_id and m.created_at > now() - interval '90 days' and m.movement_type <> 'ledger_reconciliation'
  ), places as materialized (
    -- El nombre y si son herramientas, una vez por categoría y no por producto.
    select category.id, regexp_replace(category.full_path, '^.* / ', '') as label, category.full_path ~* '^herramientas( /|$)' as tools
      from public.product_categories category where category.tenant_id = p_tenant_id
  )
$b$),
  jsonb_build_array($a$select coalesce('need:' || need.need_key, 'category:' || category.id, 'category:none'),
         coalesce(need.label, regexp_replace(category.full_path, '^.* / ', ''), 'Cosas sin categoría'),
$a$,
    $b$select coalesce('need:' || need.need_key, 'category:' || place.id, 'category:none'),
         coalesce(need.label, place.label, 'Cosas sin categoría'),
$b$),
  jsonb_build_array($a$    left join public.product_categories category on category.id = g.category_id and category.tenant_id = p_tenant_id
   where not coalesce(need.by_eye, false)
     and coalesce(category.full_path, '') !~* '^herramientas( /|$)'
$a$,
    $b$    left join places place on place.id = g.category_id
   where not coalesce(need.by_eye, false) and place.tools is not true
$b$),
  jsonb_build_array($a$         g.stock = 0 and (need.need_key is null or not exists (
           select 1 from public.stock_movements m
            where m.tenant_id = p_tenant_id and m.product_id = g.id and m.created_at > now() - interval '90 days'
              and m.movement_type <> 'ledger_reconciliation'))
    from goods g
$a$,
    $b$         g.stock = 0 and (need.need_key is null or moved.product_id is null)
    from goods g
    left join moved on moved.product_id = g.id
$b$)));

select pg_temp.patch_function('public.bank_questions_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  select public.bank_public_question_internal(q) from public.bank_questions q
$a$,
    $b$  with automatic as materialized (
    -- Lo que se concilió solo, primero: buscarlo movimiento por movimiento recorría su índice entero cada vez.
    select d.id, d.row_id, d.import_id from public.bank_reconciliation_row_decisions d
     where d.tenant_id=t and d.automatic and d.disposition='reconciled'
  )
  select public.bank_public_question_internal(q) from public.bank_questions q
$b$),
  jsonb_build_array($a$    from public.bank_reconciliation_row_decisions d
    join public.bank_statement_imports i on i.id=d.import_id and i.tenant_id=t
$a$,
    $b$    from automatic d
    join public.bank_statement_imports i on i.id=d.import_id and i.tenant_id=t
$b$),
  jsonb_build_array($a$    where d.tenant_id=t and d.automatic and d.disposition='reconciled'
      and (s.item is null or$a$,
    $b$    where (s.item is null or$b$)));

select pg_temp.patch_function('public.workshop_active_jobs_internal_v1(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  where not judged.is_test_fixture
    and case
$a$,
    $b$  -- Si es de prueba se mira leyendo todos sus textos: sólo en los que ya calzan con lo demás.
  where case when (case
$b$),
  jsonb_build_array($a$          or (judged.is_invoiced and judged.is_paid)) then false
      else true
    end;$a$,
    $b$          or (judged.is_invoiced and judged.is_paid)) then false
      else true
    end) then not judged.is_test_fixture else false end;$b$)));

-- 5. Las reglas que corren por fila -------------------------------------------------------------------------------------------

-- Sin su propio `search_path`, la base las escribe dentro de la consulta que las usa en vez de llamarlas miles de veces. Sólo usan
-- operadores del sistema, nadie de afuera las puede ejecutar y quien las llama fija el suyo (AGENT_DATABASE_CONTRACT, «Cuatro trampas»).
alter function public.chat_message_class_internal(jsonb) reset search_path;
alter function public.agent_today_message_failed_internal(text, jsonb) reset search_path;
alter function public.chat_after_hours_is_tap_internal(jsonb) reset search_path;
alter function public.message_said_internal(text, jsonb) reset search_path;
alter function public.mechanic_job_step_is_wait_code(text) reset search_path;
alter function public.agent_today_streak_key_internal(text, text) reset search_path;
alter function public.stock_need_whole_packs_internal(jsonb, integer) reset search_path;
alter function public.stock_cart_ali_internal(text, text) reset search_path;

select pg_temp.patch_function('public.job_line_kind_internal(uuid,uuid,text,text,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$coalesce(category.full_path ~* '/ (mantenciones|packs)', false)$a$,
    $b$coalesce(category.full_path ilike any (array['%/ mantenciones%', '%/ packs%']), false)$b$),
  jsonb_build_array($a$ STABLE
 SET search_path TO 'public', 'pg_temp'
$a$,
    $b$ STABLE
$b$)));

select pg_temp.patch_function('public.job_sheet_asks_internal(jsonb,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$ IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
$a$,
    $b$ IMMUTABLE
$b$)));

select pg_temp.patch_function('public.job_bike_has_rim_brakes_internal(uuid,uuid,jsonb,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    select coalesce(said.lines ~ '\m(patin|patines|herradura|herraduras|v-?brake)\M', false) as rim,
           coalesce(said.lines ~ '(\mpastillas?\M|\mdisco|\mrotor|hidraulic|\mpurgado|\msangrado|\mcaliper)', false) as disc,
           case
             when said.notes ~ 'tipo de freno: (v-?brake|cantilever|herradura|caliper|tiro)' then true
             when said.notes ~ 'tipo de freno: (disco|hidraulic|mecanic)' then false
$a$,
    $b$    -- Cada expresión, sólo si el texto trae alguna de sus raíces (R-135).
    select coalesce(case when said.lines like any (array['%patin%', '%herradura%', '%vbrake%', '%v-brake%'])
                      then said.lines ~ '\m(patin|patines|herradura|herraduras|v-?brake)\M' end, false) as rim,
           coalesce(case when said.lines like any (array['%pastilla%', '%disco%', '%rotor%', '%hidraulic%', '%purgado%', '%sangrado%', '%caliper%'])
                      then said.lines ~ '(\mpastillas?\M|\mdisco|\mrotor|hidraulic|\mpurgado|\msangrado|\mcaliper)' end, false) as disc,
           case
             when said.notes like any (array['%tipo de freno: vbrake%', '%tipo de freno: v-brake%', '%tipo de freno: cantilever%', '%tipo de freno: herradura%',
                                             '%tipo de freno: caliper%', '%tipo de freno: tiro%']) then true
             when said.notes like any (array['%tipo de freno: disco%', '%tipo de freno: hidraulic%', '%tipo de freno: mecanic%']) then false
$b$)));

CREATE OR REPLACE FUNCTION public.job_line_part_internal(p_profile text, p_category text, p_system_key text, p_name text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare
  v_cat text;
  v_name text;
begin
  if p_profile in ('brake_adjustment', 'brake_cable_replace_adjust', 'brake_service_general', 'caliper_service',
                   'hydraulic_brake_bleed', 'piston_clean_and_reset', 'rotor_truing') then return 'brakes'; end if;
  if p_profile in ('bottom_bracket_adjustment', 'bottom_bracket_service') then return 'bottom_bracket'; end if;
  if p_profile = 'headset_service' then return 'headset'; end if;
  if p_profile = 'derailleur_adjustment' then return 'shifting'; end if;
  if p_profile = 'chain_lube' then return 'cleaning'; end if;
  if p_profile = 'hub_service' then return 'hubs'; end if;
  if p_profile in ('wheel_build_and_true', 'wheel_truing') then return 'truing'; end if;
  if p_profile in ('tube_replacement', 'tubeless_conversion') then return 'tires'; end if;

  -- El texto se prepara una vez, y se busca con `like`: PostgreSQL guarda 32 expresiones compiladas por conexión, aquí había 24 y en
  -- la misma lectura corren muchas más, así que cada línea las compilaba de nuevo (R-333, como en `job_request_asks_internal`).
  v_cat := translate(lower(coalesce(p_category, '')), 'áéíóúüñ', 'aeiouun');
  v_name := translate(lower(coalesce(p_name, '')), 'áéíóúüñ', 'aeiouun');
  return case
    -- «Fundas y piolas» es de los frenos o de los cambios: lo dice la línea.
    when v_cat like any (array['%cables y fundas%', '%fundas y piolas%']) then
      case when p_system_key like '%brake%' or v_name like '%fren%' and v_name not like '%cambio%' then 'brakes' else 'shifting' end
    when v_cat like '%/ frenos%' then 'brakes'
    when v_cat like '%/ motor%' then 'bottom_bracket'
    when v_cat like '%/ transmision / pinones%' then 'sprockets'
    when v_cat like any (array['%/ transmision / cadenas%', '%/ transmision / missinglink%']) then 'chain'
    when v_cat like '%/ suspension%' then 'suspension'
    when v_cat like '%/ cambios%' then 'shifting'
    when v_cat like '%/ limpieza%' then 'cleaning'
    when v_cat like '%/ ruedas / mazas%' then 'hubs'
    when v_cat like any (array['%/ ruedas / neumaticos%', '%/ ruedas / camaras%', '%/ ruedas / tubeless%']) then 'tires'
    when v_cat like any (array['%/ direccion / juego%', '%/ direccion / arana%', '%/ direccion / espaciador%'])
      or v_cat = 'servicio / direccion' and v_name not like '%cinta%' then 'headset'
    -- Sin ficha, por cómo se llama.
    when v_name like any (array['%manten%fren%', '%ajust%fren%', '%regul%fren%', '%servic%fren%', '%reempl%fren%', '%cambio de%fren%', '%pastilla%'])
      or case when v_name like '%patin%' then v_name ~ '\mpatin' else false end then 'brakes'
    when v_name like any (array['%manten%direccion%', '%ajust%direccion%', '%servic%direccion%']) then 'headset'
    when v_name like any (array['%manten%motor%', '%ajust%motor%', '%servic%motor%']) then 'bottom_bracket'
    when v_name like any (array['%manten%maza%', '%ajust%maza%', '%servic%maza%']) then 'hubs'
    when v_name like any (array['%manten%cambio%', '%ajust%cambio%', '%regul%cambio%']) then 'shifting'
    when v_name like '%centrado%' then 'truing'
    when v_name like any (array['%limpieza%', '%oxido%', '%lavado%', '%lubricacion%']) then 'cleaning'
    when case when v_name like '%cadena%' then v_name ~ '\mcadena' else false end then 'chain'
  end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.job_sheet_piece_reason_internal(p_piece text, p_seen jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare
  v_pads numeric;
  v_rotor numeric;
  v_chain numeric;
  v_signs jsonb;
  v_bearing text;
  v_noise text;
begin
  -- Cada medida se lee sólo para su pieza: un número mal escrito en otra parte de la hoja no la bota.
  case p_piece
    when 'pads' then
      -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
      v_pads := case when p_seen->>'pad_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'pad_wear_percent')::numeric end;
      v_pads := case when v_pads <= 1 then v_pads * 100 else v_pads end;
      return case
        when v_pads >= 75 then 'Cambio urgente'
        when p_seen->>'pad_contamination_status' = 'replace' then 'Para cambiar'
        when v_pads >= 60 then 'Gastadas'
        when p_seen->>'pad_contamination_status' = 'contaminated' then 'Contaminadas' end;
    when 'rotor' then
      if p_seen->>'rotor_trueness_status' = 'replace' or p_seen->>'rotor_contamination_status' = 'replace' then return 'Para cambiar'; end if;
      v_rotor := case when p_seen->>'rotor_thickness_mm' ~ '^[0-9.]+$' then (p_seen->>'rotor_thickness_mm')::numeric end;
      return case
        -- El espesor sí se mide.
        when v_rotor between 0.5 and 1.55 then 'Delgado, ' || replace(v_rotor::text, '.', ',') || ' mm'
        when p_seen->>'rotor_trueness_status' in ('attention', 'misaligned') then 'Desviado'
        when p_seen->>'rotor_contamination_status' = 'contaminated' then 'Contaminado' end;
    when 'brake' then
      v_signs := case when jsonb_typeof(p_seen->'symptom_keys') = 'array' then p_seen->'symptom_keys' else '[]'::jsonb end;
      return case
        when v_signs ? 'low_power' then 'Frena poco'
        when v_signs ? 'spongy_lever' then 'Manilla esponjosa'
        when v_signs ? 'intermittent' then 'Frena a ratos'
        when v_signs ? 'rubbing' then 'Roza'
        when v_signs ? 'vibration' then 'Vibra'
        when v_signs ? 'noise' then 'Suena' end;
    when 'bearing' then
      v_bearing := coalesce(p_seen->>'hub_bearing_condition', p_seen->>'headset_bearing_condition', p_seen->>'bearing_condition');
      v_noise := coalesce(p_seen->>'headset_noise_status', p_seen->>'noise_status');
      return case
        when v_bearing = 'replace' then 'Para cambiar'
        when v_bearing = 'play' then 'Con juego'
        when v_bearing = 'rough' then 'Gira áspero'
        when v_bearing = 'service' then 'Pide mantención'
        when v_noise in ('creaking', 'clicking', 'knocking', 'service') then 'Suena' end;
    when 'wheel' then
      return case
        when p_seen->>'rim_condition' = 'cracked' then 'Llanta trizada'
        when p_seen->>'rim_condition' = 'replace' then 'Llanta para cambiar'
        when p_seen->>'rim_condition' = 'bent' then 'Llanta doblada'
        when p_seen->>'spoke_condition' = 'broken' then 'Rayo cortado'
        when p_seen->>'spoke_condition' = 'loose' then 'Rayos sueltos'
        when p_seen->>'spoke_condition' = 'uneven' then 'Descentrada' end;
    when 'tire' then
      return case p_seen->>'tire_condition' when 'replace' then 'Para cambiar' when 'damaged' then 'Dañado' when 'worn' then 'Gastado' end;
    when 'tube' then
      return case when p_seen->>'tube_condition' = 'flat' then 'Pinchada' end;
    when 'chain' then
      v_chain := case when p_seen->>'chain_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'chain_wear_percent')::numeric end;
      v_chain := case when v_chain <= 1 then v_chain * 100 else v_chain end;
      return case when v_chain >= 75 then 'Muy gastada' when v_chain >= 50 then 'Gastada' when v_chain is not null then null
        when p_seen->>'chain_wear_band' = 'over_75' then 'Muy gastada' when p_seen->>'chain_wear_band' = '50_to_75' then 'Gastada' end;
    when 'sprockets' then
      return case p_seen->>'cassette_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end;
    when 'chainrings' then
      return case p_seen->>'chainring_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end;
    when 'derailleur' then
      return case p_seen->>'rear_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end;
    when 'front_derailleur' then
      return case p_seen->>'front_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end;
    when 'shifter' then
      return case p_seen->>'shifter_condition' when 'replace' then 'Para cambiar' when 'sticky' then 'Pegado' end;
    when 'cables' then
      return case
        when p_seen->>'cable_condition' = 'frayed' then 'Piola deshilachada'
        when p_seen->>'cable_condition' = 'replace' then 'Piolas para cambiar'
        when p_seen->>'cable_condition' = 'housing_damaged' then 'Funda dañada'
        when p_seen->>'cable_condition' = 'corroded' then 'Piola oxidada'
        when p_seen->>'rear_derailleur_condition' = 'bent' then 'Cambio trasero doblado'
        when p_seen->>'cable_condition' = 'high_friction' then 'Piola dura' end;
    when 'dirt' then
      return case p_seen->>'chain_lubrication_status'
        when 'contaminated' then 'Transmisión sucia' when 'dirty' then 'Transmisión sucia' when 'dry' then 'Transmisión seca' end;
    when 'fork' then
      return case p_seen->>'fork_condition'
        when 'replace' then 'Para cambiar' when 'leaking' then 'Con fuga' when 'play' then 'Con juego'
        when 'sticky' then 'Pegada' when 'rough' then 'Áspera' when 'service' then 'Pide mantención' end;
    else
      return null;
  end case;
end;
$function$;

do $$
declare
  v_name text;
begin
  foreach v_name in array array['bills_ahead_all_internal(uuid, date, timestamptz, text[])', 'stock_cart_rows_internal(uuid, jsonb)']
  loop
    execute format('revoke all on function public.%s from public, anon, authenticated, service_role', v_name);
  end loop;
end $$;

commit;
