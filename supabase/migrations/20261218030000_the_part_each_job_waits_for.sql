-- El repuesto que espera cada trabajo, de por pedir a puesto (2026-12-18).
--
-- El ERP ya sabía qué lleva cada trabajo, qué hay y qué viene en cada pedido a un
-- proveedor, y nadie lo juntaba. Lo que faltaba se anotaba a mano en `supply_needs`
-- y ahí quedaba: ninguna de las anotadas avanzó nunca, ni las de bicicletas ya
-- entregadas. En qué iba un repuesto lo sabía quien lo había pedido.
--
--   1. `supply_need_links`: el lazo formal con lo que lo trae. Un pedido leído del
--      correo o del portal, uno escrito desde el ERP o uno hecho por fuera.
--   2. `job_parts_settle_internal` pone al día la lista entera: anota sola lo que le
--      falta a un trabajo que sigue adelante, lo une al pedido que lo trae, lo da por
--      llegado cuando entra al stock y por puesto cuando el trabajo termina. Cada
--      unidad es de quien dijo que sí primero.
--   3. `job_parts_v1` la muestra, con las fechas del pedido y cuándo llega según lo
--      que ha demorado ese proveedor.
--   4. Con `job_parts_wait_mode = on`, el trabajo que espera pasa a REPUESTOS y vuelve
--      solo a donde estaba. Lo que una persona mueve no se toca.
--
-- Reemplaza la sombra de 20261207210000, que miraba en cada guardado de un trabajo, una
-- línea o un producto: aquí se mira al leer la tabla y en la pasada de los pedidos. Sus
-- disparadores se van en 20261218031000, que pide bloqueos y se aplica con el taller
-- cerrado.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- 1. El lazo -----------------------------------------------------------------------

create table if not exists public.supply_need_links (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  supply_need_id uuid not null,
  supplier_id uuid references public.suppliers (id) on delete set null,
  order_id uuid references public.supplier_orders (id) on delete set null,
  ask_id uuid references public.stock_need_asks (id) on delete set null,
  -- Lo que viene: el mismo producto, u otro que sirve para lo mismo.
  product_id uuid,
  quantity numeric not null check (quantity > 0),
  source text not null check (source in ('erp', 'person')),
  asked_at timestamptz not null default clock_timestamp(),
  expected_on date,
  actor uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  undone_at timestamptz,
  undone_by uuid references auth.users (id) on delete set null,
  foreign key (tenant_id, supply_need_id) references public.supply_needs (tenant_id, id) on delete cascade
);
create unique index if not exists supply_need_links_one_live on public.supply_need_links (supply_need_id) where undone_at is null;
create index if not exists supply_need_links_by_order on public.supply_need_links (order_id) where undone_at is null;
create index if not exists supply_need_links_by_need on public.supply_need_links (tenant_id, supply_need_id);
create index if not exists supply_needs_by_job on public.supply_needs (tenant_id, mechanic_job_id) where mechanic_job_id is not null;

alter table public.supply_need_links enable row level security;
drop policy if exists supply_need_links_read on public.supply_need_links;
create policy supply_need_links_read on public.supply_need_links
  for select to authenticated using (tenant_id = (select public.user_tenant_id()));
revoke all on public.supply_need_links from public, anon, authenticated;
grant select on public.supply_need_links to authenticated;
grant all on public.supply_need_links to service_role;

comment on table public.supply_need_links is
  'Qué trae el repuesto que espera un trabajo: el pedido a un proveedor, lo escrito desde el ERP o lo pedido por fuera. Uno vivo por repuesto (20261218030000).';

-- Lo que se le dijo al cliente: para cuándo. El mensaje queda escrito en su chat y lo
-- manda una persona, así que vale cuando sale uno que nombra ese día.
create table if not exists public.job_part_tells (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  mechanic_job_id uuid not null references public.mechanic_jobs (id) on delete cascade,
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  promised_on date not null,
  day_text text not null check (length(btrim(day_text)) between 5 and 60),
  actor uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists job_part_tells_by_job on public.job_part_tells (tenant_id, mechanic_job_id, created_at desc);
create index if not exists job_part_tells_by_chat on public.job_part_tells (conversation_id);
alter table public.job_part_tells enable row level security;
drop policy if exists job_part_tells_read on public.job_part_tells;
create policy job_part_tells_read on public.job_part_tells
  for select to authenticated using (tenant_id = (select public.user_tenant_id()));
revoke all on public.job_part_tells from public, anon, authenticated;
grant select on public.job_part_tells to authenticated;
grant all on public.job_part_tells to service_role;
comment on table public.job_part_tells is
  'Para cuándo se le dijo a un cliente que llega su repuesto, escrito en su chat por una persona (20261218030000).';

-- La espera de un trabajo entero: cuándo empezó, cuándo terminó y si el ERP lo movió.
alter table public.mechanic_job_parts_waits add column if not exists paused_at timestamptz;
alter table public.mechanic_job_parts_waits add column if not exists resumed_at timestamptz;

-- 2. Qué sirve para lo mismo, qué falta y qué trae cada pedido -----------------------

-- Una cámara, una cadena o un motor de la misma medida se cambian por otra marca sin
-- preguntar. Un cassette, un neumático o un sillín los eligió el cliente.
create or replace function public.job_part_key_internal(p_tenant_id uuid, p_product_id uuid)
returns text
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce(
    (select member.need_key from public.stock_need_products member
      where member.tenant_id = p_tenant_id and member.product_id = p_product_id
        and member.need_key ~ '^(camara|cadena|missinglink|pastillas|pinon|motor:[0-9])'),
    p_product_id::text)
$function$;

-- Cómo se le dice a la pieza: `cadena`, `cambio trasero`, `tubo de asiento`. Manda su
-- categoría, con el mismo nombre que lleva en el presupuesto; sin ella, la palabra con
-- que parte. Nulo si parte con una marca, una medida o un código.
create or replace function public.job_part_short_internal(p_path text, p_name text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select case
    when said.by_category <> said.by_name then lower(said.by_category)
    when said.name ~ '^pata( de)? cambio' then 'pata de cambio'
    when said.name ~ '^pata\M' then 'pata de apoyo'
    when said.name ~ '^tubo\M' then 'tubo de asiento'
    when said.name ~ '^juego( de)? direcci' then 'juego de dirección'
    when said.word ~ '[0-9]' or length(said.word) < 3
      or said.word in ('set', 'kit', 'par', 'pack', 'juego', 'jgo', 'groupset', 'shimano', 'sram', 'sunrace', 'kmc', 'mtb', 'ruta', 'genérico', 'generico') then null
    else coalesce((select called.word from (values
           ('camara', 'cámara'), ('neumatico', 'neumático'), ('neum', 'neumático'), ('pinon', 'piñón'), ('piñon', 'piñón'), ('direccion', 'dirección'),
           ('valvula', 'válvula'), ('bombin', 'bombín'), ('collerin', 'collarín'), ('collerín', 'collarín'), ('sillin', 'asiento'), ('sillín', 'asiento'),
           ('desviador', 'cambio'), ('potencia', 'tee'), ('stem', 'tee'), ('cable', 'piola'), ('patin', 'patines'), ('patín', 'patines'), ('pastilla', 'pastillas')
         ) called(raw, word) where called.raw = said.word), said.word)
  end
    from (
      select public.job_line_short_name_internal(false, p_path, p_name) as by_category, public.job_line_short_name_internal(false, null, p_name) as by_name,
             clean.name, split_part(clean.name, ' ', 1) as word
        from (select btrim(regexp_replace(lower(coalesce(p_name, '')), '[\s/.,;:()«»"]+', ' ', 'g')) as name) clean) said
$function$;

-- Y con su artículo, como se le dice a un cliente: `el volante`, `las pastillas de freno`.
create or replace function public.job_part_spoken_internal(p_short text)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $function$
  select case
    when said.word in ('luz', 'llave') or said.word ~ '(a|ión)$' then 'la '
    when said.word in ('luces', 'llaves') or said.word ~ 'as$' then 'las '
    when said.word ~ '(os|es)$' then 'los '
    else 'el ' end || p_short
    from (select split_part(p_short, ' ', 1) as word) said
$function$;

-- Un trabajo de prueba se puede mirar, pero va al final de la fila y no sale en «Hoy».
create or replace function public.job_is_test_internal(p_job public.mechanic_jobs)
returns boolean
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select public.mechanic_job_is_test_fixture_internal((p_job).job_number, (p_job).client_request, (p_job).diagnosis, (p_job).work_performed,
           (p_job).notes, customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
    from (select 1) one
    left join public.customers customer on customer.id = (p_job).customer_id and customer.tenant_id = (p_job).tenant_id
    left join public.bikes bike on bike.id = (p_job).bike_id and bike.tenant_id = (p_job).tenant_id
$function$;

-- Lo que piden los trabajos que siguen adelante, y cuánto no hay. Adelante es con el
-- sí del cliente o ya en el taller; uno por recibir no aparta ni espera nada.
create or replace function public.job_parts_lines_internal(p_tenant_id uuid)
returns table (job_id uuid, product_id uuid, name text, wanted numeric, short numeric, since timestamptz)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with going as (
    select job.id, job.created_at, coalesce(yes.at, job.created_at) as since, public.job_is_test_internal(job) as test
      from public.mechanic_jobs job
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
      left join public.sales_invoices invoice on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
      left join lateral (
        select min(approval.approved_at) as at from public.mechanic_job_approvals approval
         where approval.tenant_id = job.tenant_id and approval.job_id = job.id and approval.undone_at is null) yes on true
     where job.tenant_id = p_tenant_id and job.workflow_kind <> 'sale'
       and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
       and (yes.at is not null or status.stage = 'taller')
       -- Un borrador todavía no descuenta stock: el trabajo sigue apartando.
       and public.mechanic_job_holds_parts(
             job.deleted_at, case when invoice.status = 'draft' then null else job.invoice_id end,
             status.stage, job.workflow_kind, job.quotation_status, yes.at is not null)
  ), wanted as (
    select going.id as job_id, item.product_id, sum(item.quantity) as wanted, going.since, going.created_at, going.test
      from going
      join public.mechanic_job_items item on item.tenant_id = p_tenant_id and item.job_id = going.id
       and item.item_type = 'product' and item.product_id is not null and item.quantity > 0
     group by going.id, item.product_id, going.since, going.created_at, going.test
    union all
    -- Lo que alguien anotó a mano y no es una línea del trabajo.
    select going.id, need.product_id, sum(need.quantity), going.since, going.created_at, going.test
      from going
      join public.supply_needs need on need.tenant_id = p_tenant_id and need.mechanic_job_id = going.id
       and need.created_by is not null and need.product_id is not null
       and need.supply_state in ('open', 'committed', 'in_purchase', 'received')
     where not exists (select 1 from public.mechanic_job_items item
                        where item.tenant_id = p_tenant_id and item.job_id = going.id and item.product_id = need.product_id)
     group by going.id, need.product_id, going.since, going.created_at, going.test
  ), keyed as (
    select wanted.*, product.name, public.job_part_key_internal(p_tenant_id, wanted.product_id) as what
      from wanted
      join public.products product on product.id = wanted.product_id and product.tenant_id = p_tenant_id
     where public.product_counts_job_stock(product.track_stock, product.is_service, product.is_set, product.product_type)
       and coalesce(product.purchase_treatment, 'inventory') = 'inventory'
  ), stock as (
    -- Lo que hay de eso, sumando las marcas que sirven igual. Un saldo bajo cero es
    -- una que se puso y se anotó como otra: también resta.
    select each.what, sum(product.stock_quantity - coalesce(reserved.units, 0)) as units
      from (select distinct keyed.what from keyed) each
      join lateral (
        select member.product_id from public.stock_need_products member
         where member.tenant_id = p_tenant_id and member.need_key = each.what
        union
        select keyed.product_id from keyed where keyed.what = each.what) same on true
      join public.products product on product.id = same.product_id and product.tenant_id = p_tenant_id
      left join lateral (
        select sum(reservation.quantity) as units from public.online_order_inventory_reservations reservation
         where reservation.tenant_id = p_tenant_id and reservation.product_id = product.id
           and reservation.state = 'active' and reservation.expires_at > clock_timestamp()) reserved on true
     group by each.what
  ), queued as (
    select keyed.*, sum(keyed.wanted) over (partition by keyed.what order by keyed.test, keyed.since, keyed.created_at, keyed.job_id, keyed.product_id
                                            rows between unbounded preceding and current row) as upto
      from keyed
  )
  select queued.job_id, queued.product_id, queued.name, queued.wanted,
         least(queued.wanted, greatest(0, queued.upto - greatest(coalesce(stock.units, 0), 0))), queued.since
    from queued left join stock on stock.what = queued.what
$function$;

comment on function public.job_parts_lines_internal(uuid) is
  'Lo que lleva cada trabajo que sigue adelante y cuánto no hay, repartiendo lo que hay por orden del sí (20261218030000).';

-- Entró una al stock desde entonces, de ésa o de otra que sirve igual.
create or replace function public.job_part_entered_internal(p_tenant_id uuid, p_product_id uuid, p_since timestamptz)
returns boolean
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select exists (
    select 1 from public.stock_movements movement
     where movement.tenant_id = p_tenant_id and movement.type = 'IN' and movement.quantity > 0 and movement.created_at > p_since
       and (movement.product_id = p_product_id or movement.product_id in (
              select member.product_id from public.stock_need_products member
               where member.tenant_id = p_tenant_id and member.need_key = public.job_part_key_internal(p_tenant_id, p_product_id))))
$function$;

-- Lo que trae un pedido, sin importar si se leyó del correo o se mandó desde el ERP.
create or replace function public.supplier_order_units_internal(p_order public.supplier_orders)
returns table (product_id uuid, units numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select line.product_id, sum(line.quantity)
    from public.supplier_order_lines line
   where line.order_id = (p_order).id and line.product_id is not null and (p_order).origin <> 'erp'
   group by line.product_id
  union all
  select line.product_id, sum(line.quantity)
    from public.purchase_invoice_lines line
   where (p_order).origin = 'erp' and line.tenant_id = (p_order).tenant_id
     and line.purchase_invoice_id = (p_order).purchase_invoice_id and line.product_id is not null
   group by line.product_id
$function$;

-- 3. Cuánto demora cada proveedor, y cuándo llega un pedido --------------------------

create or replace function public.supplier_days_internal(p_tenant_id uuid, p_supplier_id uuid)
returns table (orders integer, fastest integer, typical integer, slowest integer, transit integer)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with arrived as (
    select so.ordered_at,
           min(event.occurred_at) filter (where event.kind in ('shipped', 'out_for_delivery')) as shipped_at,
           -- Sin aviso del transporte vale el día en que se ingresó.
           coalesce(min(event.occurred_at) filter (where event.kind = 'delivered'),
                    min(event.occurred_at) filter (where event.kind = 'received')) as arrived_at,
           bool_or(event.kind = 'delivered') as told
      from public.supplier_orders so
      join public.supplier_order_events event on event.order_id = so.id
     where so.tenant_id = p_tenant_id and so.supplier_id = p_supplier_id and so.ordered_at > clock_timestamp() - interval '1 year'
     group by so.id, so.ordered_at
  ), days as (
    select greatest(1, ceil(extract(epoch from arrived_at - ordered_at) / 86400))::integer as total,
           case when told and shipped_at is not null and shipped_at < arrived_at
             then greatest(1, ceil(extract(epoch from arrived_at - shipped_at) / 86400))::integer end as transit
      from arrived
     where arrived_at > ordered_at
     order by ordered_at desc
     limit 8
  )
  select count(*)::integer, min(days.total), percentile_disc(0.5) within group (order by days.total), max(days.total),
         percentile_disc(0.5) within group (order by days.transit)
    from days
$function$;

-- El primer día abierto del taller desde una fecha: el transporte no entrega cerrado.
create or replace function public.workshop_next_open_day_internal(p_tenant_id uuid, p_day date)
returns date
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce((select min(period.open_day) from public.workshop_open_periods_internal(p_tenant_id, p_day, p_day + 14) period), p_day)
$function$;

-- `on` es cuándo debiera llegar y `latest` la fecha que se le puede prometer a un
-- cliente: lo más que ha demorado ese proveedor.
create or replace function public.supplier_order_arrival_internal(p_order public.supplier_orders, p_now timestamptz default clock_timestamp())
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with facts as (
    select min(event.occurred_at) filter (where event.kind in ('shipped', 'out_for_delivery')) as shipped_at,
           min(event.occurred_at) filter (where event.kind = 'delivered') as delivered_at,
           min(event.occurred_at) filter (where event.kind = 'received') as received_at
      from public.supplier_order_events event where event.order_id = (p_order).id
  ), guess as (
    select facts.*, zone.name as zone,
           case when facts.shipped_at is not null then facts.shipped_at + make_interval(days => coalesce(days.transit, 2))
                else (p_order).ordered_at + make_interval(days => coalesce(days.typical, 7)) end as due,
           greatest((p_order).ordered_at + make_interval(days => coalesce(days.slowest, 10)),
                    facts.shipped_at + make_interval(days => coalesce(days.transit, 2) + 1)) as latest
      from facts
      cross join (select public.workshop_time_zone_internal((p_order).tenant_id) as name) zone
      cross join lateral public.supplier_days_internal((p_order).tenant_id, (p_order).supplier_id) days
  ), dated as (
    select guess.*, public.workshop_next_open_day_internal((p_order).tenant_id, (guess.due at time zone guess.zone)::date) as due_on,
           public.tenant_business_date((p_order).tenant_id, p_now) as today
      from guess
     -- Lo pedido por fuera no tiene pedido que mirar.
     where (p_order).id is not null and guess.delivered_at is null and guess.received_at is null
  )
  select jsonb_strip_nulls(jsonb_build_object(
           'on', dated.due_on,
           'latest', greatest(public.workshop_next_open_day_internal((p_order).tenant_id, (dated.latest at time zone dated.zone)::date), dated.due_on),
           'late_days', nullif(greatest(dated.today - dated.due_on, 0), 0)))
    from dated
$function$;

-- 4. Al día --------------------------------------------------------------------------

create or replace function public.job_part_event_internal(p_tenant_id uuid, p_need_id uuid, p_action text, p_details jsonb, p_actor uuid default null)
returns void
language sql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  insert into public.supply_need_events (tenant_id, supply_need_id, action, changed, actor_id, operation_key, request_snapshot, response_snapshot, occurred_at)
  select p_tenant_id, need.id, p_action, true, p_actor, 'job-part:' || need.id || ':' || need.version || ':' || p_action,
         coalesce(p_details, '{}'::jsonb), jsonb_build_object('supply_state', need.supply_state, 'usage_state', need.usage_state, 'version', need.version),
         clock_timestamp()
    from public.supply_needs need
   where need.tenant_id = p_tenant_id and need.id = p_need_id
  on conflict (tenant_id, operation_key) do nothing
$function$;

-- Lleva un repuesto a otro momento y lo deja escrito.
create or replace function public.job_part_move_internal(
  p_tenant_id uuid, p_need_id uuid, p_state text, p_action text, p_details jsonb default '{}'::jsonb, p_actor uuid default null, p_used boolean default false)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  update public.supply_needs need
     set supply_state = p_state,
         usage_state = case when p_used then 'installed' else 'pending' end,
         cancelled_at = case when p_state = 'cancelled' then clock_timestamp() end,
         cancelled_by = case when p_state = 'cancelled' then p_actor end,
         cancellation_reason = case when p_state = 'cancelled' then coalesce(nullif(btrim(p_details->>'reason'), ''), 'Ya no hace falta') end,
         version = need.version + 1, updated_by = p_actor, updated_at = clock_timestamp()
   where need.tenant_id = p_tenant_id and need.id = p_need_id
     and (need.supply_state <> p_state or (p_used and need.usage_state <> 'installed'));
  if found then
    perform public.job_part_event_internal(p_tenant_id, p_need_id, p_action, p_details, p_actor);
  end if;
end;
$function$;

-- Mueve el trabajo como lo haría su botón. Si algo lo impide, queda donde estaba.
create or replace function public.job_parts_step_internal(p_tenant_id uuid, p_job_id uuid, p_step text, p_status_id uuid, p_key text)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_customer_tenant text := current_setting('app.messaging_customer_workshop_transition_tenant', true);
  v_step text := current_setting('vinabike.job_step', true);
  v_source text := current_setting('vinabike.job_step_source', true);
  v_done boolean := true;
begin
  if p_status_id is null then
    return false;
  end if;
  begin
    perform set_config('app.messaging_customer_workshop_transition_tenant', p_tenant_id::text, true);
    perform set_config('vinabike.job_step', p_step, true);
    perform set_config('vinabike.job_step_source', 'accion', true);
    perform public.transition_mechanic_job_status(p_job_id, p_status_id, p_key);
  exception when others then
    raise warning 'job_parts_step job=% step=% error=%', p_job_id, p_step, sqlerrm;
    v_done := false;
  end;
  perform set_config('vinabike.job_step', coalesce(v_step, ''), true);
  perform set_config('vinabike.job_step_source', coalesce(v_source, ''), true);
  perform set_config('app.messaging_customer_workshop_transition_tenant', coalesce(v_customer_tenant, ''), true);
  return v_done;
end;
$function$;

create or replace function public.job_parts_settle_internal(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_mode text := public.job_parts_wait_mode(p_tenant_id);
  v_now timestamptz := clock_timestamp();
  v_lines jsonb;
  v_row record;
  v_id uuid;
  v_found record;
  v_new integer := 0;
  v_linked integer := 0;
  v_here integer := 0;
  v_ended integer := 0;
  v_paused uuid[] := '{}';
  v_resumed uuid[] := '{}';
begin
  if v_mode = 'off' or p_tenant_id is null then
    return jsonb_build_object('skipped', 'off');
  end if;
  -- Dos lecturas a la vez no anotan dos veces lo mismo: la segunda sólo lee.
  if not pg_try_advisory_xact_lock(hashtextextended('job_parts:' || p_tenant_id::text, 0)) then
    return jsonb_build_object('skipped', 'busy');
  end if;

  -- 4.1 El trabajo terminó o no se hizo: lo suyo se cierra solo.
  for v_row in
    select need.id, job.deleted_at is not null or upper(btrim(coalesce(status.code, job.status, ''))) in ('CANCELADO', 'RETIRO_SIN_SERVICIO') as dropped
      from public.supply_needs need
      join public.mechanic_jobs job on job.id = need.mechanic_job_id and job.tenant_id = need.tenant_id
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
     where need.tenant_id = p_tenant_id and need.origin_kind = 'mechanic_job' and need.usage_state = 'pending' and need.supply_state <> 'cancelled'
       and (job.deleted_at is not null or status.stage in ('para_retirar', 'cerrado'))
  loop
    if v_row.dropped then
      perform public.job_part_move_internal(p_tenant_id, v_row.id, 'cancelled', 'cancelled', jsonb_build_object('reason', 'El trabajo no se hizo'));
    else
      perform public.job_part_move_internal(p_tenant_id, v_row.id, 'covered', 'covered', '{}'::jsonb, null, true);
    end if;
    v_ended := v_ended + 1;
  end loop;

  v_lines := coalesce((select jsonb_agg(to_jsonb(line)) from public.job_parts_lines_internal(p_tenant_id) line), '[]'::jsonb);

  -- 4.2 Salió del trabajo, llegó, o se volvió a acabar. Lo que una persona dio por
  -- resuelto no se discute.
  for v_row in
    select need.id, need.supply_state, need.quantity, need.created_by, line.job_id is not null as listed, coalesce(line.short, 0) as short,
           need.product_id, need.created_at
      from public.supply_needs need
      left join jsonb_to_recordset(v_lines) line(job_id uuid, product_id uuid, short numeric)
        on line.job_id = need.mechanic_job_id and line.product_id = need.product_id
     where need.tenant_id = p_tenant_id and need.origin_kind = 'mechanic_job' and need.usage_state = 'pending'
       and need.supply_state in ('open', 'committed', 'in_purchase', 'received') and need.product_id is not null
  loop
    if not v_row.listed then
      if v_row.created_by is null then
        perform public.job_part_move_internal(p_tenant_id, v_row.id, 'cancelled', 'cancelled', jsonb_build_object('reason', 'Salió del trabajo'));
        v_ended := v_ended + 1;
      end if;
    elsif v_row.short = 0 and v_row.supply_state <> 'received' then
      -- Alguien fue a buscarlo y no estaba: el número del ERP no le discute, y
      -- llega cuando entra una.
      if v_row.created_by is null or public.job_part_entered_internal(p_tenant_id, v_row.product_id, v_row.created_at) then
        perform public.job_part_move_internal(p_tenant_id, v_row.id, 'received', 'received');
        v_here := v_here + 1;
      end if;
    elsif v_row.short > 0 and v_row.supply_state = 'received' then
      perform public.job_part_move_internal(p_tenant_id, v_row.id, 'open', 'updated', jsonb_build_object('short', v_row.short));
    elsif v_row.short > 0 and v_row.created_by is null and v_row.quantity <> v_row.short then
      update public.supply_needs need set quantity = v_row.short, version = need.version + 1, updated_at = clock_timestamp()
       where need.id = v_row.id and need.tenant_id = p_tenant_id;
      perform public.job_part_event_internal(p_tenant_id, v_row.id, 'updated', jsonb_build_object('quantity', v_row.short));
    end if;
  end loop;

  -- 4.3 Lo que falta y nadie había anotado.
  for v_row in
    select line.* from jsonb_to_recordset(v_lines) line(job_id uuid, product_id uuid, name text, short numeric)
     where line.short > 0
       and not exists (
         select 1 from public.supply_needs need
          where need.tenant_id = p_tenant_id and need.mechanic_job_id = line.job_id and need.product_id = line.product_id
            and (need.supply_state <> 'cancelled' or need.cancelled_by is not null))
  loop
    -- Sin la bicicleta: guardar el trabajo puede rehacer sus bicicletas, y esto no
    -- frena un guardado.
    insert into public.supply_needs (tenant_id, origin_kind, mechanic_job_id, original_description, product_id, quantity, unit,
                                     identity_state, supply_state, usage_state, version, created_at, updated_at)
    values (p_tenant_id, 'mechanic_job', v_row.job_id, left(btrim(v_row.name), 500), v_row.product_id, v_row.short, 'unit',
            'confirmed', 'open', 'pending', 1, v_now, v_now)
    returning id into v_id;
    insert into public.supply_need_interpretation_revisions (tenant_id, supply_need_id, revision_no, source, raw_description, identity_state,
                                                             canonical_product_id, constraints, clarifications, evidence_snapshot, formula_version)
    values (p_tenant_id, v_id, 1, 'system', left(btrim(v_row.name), 500), 'confirmed', v_row.product_id, '[]', '[]', '{}', 'job-part-v1');
    perform public.job_part_event_internal(p_tenant_id, v_id, 'created', jsonb_build_object('short', v_row.short));
    v_new := v_new + 1;
  end loop;

  -- 4.4 Un lazo que ya no dice la verdad. Lo escrito a un proveedor pasa a ser su
  -- pedido en cuanto llega el correo; un pedido que entró sin eso lo suelta.
  for v_row in
    select link.id, link.supply_need_id, link.supplier_id, link.ask_id, link.order_id, link.asked_at, link.product_id, link.quantity,
           need.supply_state, public.job_part_key_internal(p_tenant_id, need.product_id) as what,
           link.order_id is null and link.ask_id is null and link.source = 'erp' as loose,
           coalesce(ask.cancelled_at is not null, false) as unasked,
           coalesce(so.closed_at is not null or exists (
             select 1 from public.supplier_order_events event where event.order_id = so.id and event.kind = 'received'), false) as over
      from public.supply_need_links link
      join public.supply_needs need on need.id = link.supply_need_id and need.tenant_id = link.tenant_id
      left join public.stock_need_asks ask on ask.id = link.ask_id
      left join public.supplier_orders so on so.id = link.order_id
     where link.tenant_id = p_tenant_id and link.undone_at is null and need.usage_state = 'pending'
  loop
    if v_row.order_id is null and v_row.supplier_id is not null and v_row.supply_state = 'in_purchase' then
      select so.id into v_id
        from public.supplier_orders so
       where so.tenant_id = p_tenant_id and so.supplier_id = v_row.supplier_id and so.closed_at is null
         and so.ordered_at >= v_row.asked_at - interval '1 day'
         and (so.lines_state = 'none' and so.origin <> 'erp' or exists (
               select 1 from public.supplier_order_units_internal(so) brings
                where public.job_part_key_internal(p_tenant_id, brings.product_id) = v_row.what))
       order by so.ordered_at
       limit 1;
      if v_id is not null then
        update public.supply_need_links set order_id = v_id where id = v_row.id;
        continue;
      end if;
    end if;
    if v_row.supply_state = 'cancelled' or v_row.unasked or v_row.loose or (v_row.over and v_row.supply_state in ('open', 'in_purchase')) then
      update public.supply_need_links set undone_at = v_now where id = v_row.id;
      if v_row.supply_state = 'in_purchase' then
        perform public.job_part_move_internal(p_tenant_id, v_row.supply_need_id, 'open', 'updated', jsonb_build_object('order', 'sin este repuesto'));
      end if;
    end if;
  end loop;

  -- 4.5 Cada repuesto por pedir, con lo primero que lo trae y todavía tiene libre.
  for v_row in
    select need.id, need.quantity, need.mechanic_job_id, need.product_id, public.job_part_key_internal(p_tenant_id, need.product_id) as what
      from public.supply_needs need
      left join jsonb_to_recordset(v_lines) line(job_id uuid, product_id uuid, since timestamptz)
        on line.job_id = need.mechanic_job_id and line.product_id = need.product_id
     where need.tenant_id = p_tenant_id and need.origin_kind = 'mechanic_job' and need.usage_state = 'pending'
       and need.supply_state = 'open' and need.product_id is not null
       and not exists (select 1 from public.supply_need_links link where link.supply_need_id = need.id and link.undone_at is null)
     order by line.since nulls last, need.created_at, need.id
  loop
    select source.* into v_found
      from (
        select so.id as order_id, null::uuid as ask_id, so.supplier_id, so.ordered_at as asked_at, brings.product_id, brings.units,
               coalesce((select sum(link.quantity) from public.supply_need_links link
                           join public.supply_needs other on other.id = link.supply_need_id and other.tenant_id = link.tenant_id
                          where link.order_id = so.id and link.undone_at is null and other.usage_state = 'pending' and other.supply_state <> 'cancelled'
                            and public.job_part_key_internal(p_tenant_id, coalesce(link.product_id, other.product_id)) = v_row.what), 0) as taken,
               0 as place
          from public.supplier_orders so
          cross join lateral (
            -- El mismo producto antes que otro que sirve igual.
            select (array_agg(units.product_id order by units.product_id = v_row.product_id desc, units.units desc, units.product_id))[1] as product_id,
                   sum(units.units) as units
              from public.supplier_order_units_internal(so) units
             where public.job_part_key_internal(p_tenant_id, units.product_id) = v_row.what) brings
         where so.tenant_id = p_tenant_id and so.closed_at is null and so.ordered_at > v_now - interval '60 days' and brings.units > 0
           and not exists (select 1 from public.supplier_order_events event where event.order_id = so.id and event.kind = 'received')
           -- Quien dijo que no viene ahí, ya lo dijo.
           and not exists (select 1 from public.supply_need_links said
                            where said.supply_need_id = v_row.id and said.order_id = so.id and said.undone_by is not null)
        union all
        select null, ask.ask_id, ask.supplier_id, ask.asked_at, ask.product_id, ask.quantity,
               coalesce((select sum(link.quantity) from public.supply_need_links link where link.ask_id = ask.ask_id and link.undone_at is null), 0), 1
          from public.stock_need_asks_open_internal(p_tenant_id) ask
         where public.job_part_key_internal(p_tenant_id, ask.product_id) = v_row.what
           and not exists (select 1 from public.supply_need_links said
                            where said.supply_need_id = v_row.id and said.ask_id = ask.ask_id and said.undone_by is not null)) source
     where source.units - source.taken >= v_row.quantity
     order by source.place, source.asked_at
     limit 1;
    if found then
      insert into public.supply_need_links (tenant_id, supply_need_id, supplier_id, order_id, ask_id, product_id, quantity, source, asked_at)
      values (p_tenant_id, v_row.id, v_found.supplier_id, v_found.order_id, v_found.ask_id, v_found.product_id, v_row.quantity, 'erp', v_found.asked_at);
      perform public.job_part_move_internal(p_tenant_id, v_row.id, 'in_purchase', 'purchase_planned',
                jsonb_strip_nulls(jsonb_build_object('order_id', v_found.order_id, 'ask_id', v_found.ask_id)));
      v_linked := v_linked + 1;
    end if;
  end loop;

  -- 4.6 La espera del trabajo entero, y su estado.
  for v_row in
    select job.id as job_id, upper(btrim(coalesce(status.code, job.status, ''))) as code, status.stage,
           count(need.id) filter (where need.supply_state in ('open', 'committed', 'in_purchase'))::integer as waiting,
           wait.id as wait_id, wait.paused_at
      from public.mechanic_jobs job
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
      left join public.supply_needs need on need.tenant_id = job.tenant_id and need.mechanic_job_id = job.id
       and need.usage_state = 'pending' and need.supply_state <> 'cancelled'
      left join public.mechanic_job_parts_waits wait on wait.tenant_id = job.tenant_id and wait.job_id = job.id and wait.closed_at is null
     where job.tenant_id = p_tenant_id
       and (wait.id is not null or (need.id is not null and need.supply_state in ('open', 'committed', 'in_purchase')))
     group by job.id, status.code, status.stage, wait.id, wait.paused_at
  loop
    if v_row.waiting > 0 and v_row.wait_id is null then
      insert into public.mechanic_job_parts_waits (tenant_id, job_id, opened_by, status_at_open, missing, mode)
      values (p_tenant_id, v_row.job_id, 'lines', v_row.code, coalesce((
                select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('need_id', need.id, 'product_id', need.product_id, 'quantity', need.quantity)) order by need.created_at, need.id)
                  from public.supply_needs need
                 where need.tenant_id = p_tenant_id and need.mechanic_job_id = v_row.job_id and need.usage_state = 'pending'
                   and need.supply_state in ('open', 'committed', 'in_purchase')), '[]'::jsonb), v_mode)
      on conflict (tenant_id, job_id) where closed_at is null do nothing
      returning id into v_id;
      -- Sólo el que está en la fila. Uno en curso tiene otras cosas que hacerle, y el
      -- que alguien ya movió se queda donde lo puso.
      if v_id is not null and v_mode = 'on' and v_row.code = 'COMENZAR'
         and public.job_parts_step_internal(p_tenant_id, v_row.job_id, 'missing_part', (
               select target.id from public.job_statuses target
                where target.tenant_id = p_tenant_id and target.is_active and upper(btrim(target.code)) = 'ESPERANDO_REPUESTOS'
                order by target.sort_order limit 1), 'repuesto:falta:' || v_id) then
        update public.mechanic_job_parts_waits set paused_at = v_now where id = v_id;
        v_paused := v_paused || v_row.job_id;
      end if;
    elsif v_row.waiting = 0 and v_row.wait_id is not null then
      update public.mechanic_job_parts_waits
         set closed_at = v_now, status_at_close = v_row.code,
             closed_by = case when v_row.stage in ('para_retirar', 'cerrado') then 'not_holding' else 'stock' end
       where id = v_row.wait_id;
      if v_mode = 'on' and v_row.code = 'ESPERANDO_REPUESTOS'
         and public.job_parts_step_internal(p_tenant_id, v_row.job_id, 'part_arrived', (
               select origin.status_id from public.mechanic_job_wait_origin_internal(p_tenant_id, v_row.job_id, v_row.code) origin limit 1),
               'repuesto:llego:' || v_row.wait_id) then
        update public.mechanic_job_parts_waits set resumed_at = v_now where id = v_row.wait_id;
        v_resumed := v_resumed || v_row.job_id;
      end if;
    end if;
  end loop;

  return jsonb_build_object('new', v_new, 'linked', v_linked, 'here', v_here, 'ended', v_ended, 'paused', to_jsonb(v_paused), 'resumed', to_jsonb(v_resumed));
end;
$function$;

comment on function public.job_parts_settle_internal(uuid) is
  'Pone al día los repuestos que esperan los trabajos: anota, une al pedido que los trae, da por llegado y por puesto (20261218030000).';

-- La pasada de los pedidos, cada diez minutos, también mira los repuestos.
create or replace function public.supplier_orders_settle_all_v1()
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid;
  v_done integer := 0;
begin
  for v_tenant in
    select distinct b.tenant_id from public.mail_mailboxes b where b.is_active
  loop
    perform public.supplier_orders_settle_internal(v_tenant);
    begin
      perform public.job_parts_settle_internal(v_tenant);
    exception when others then
      raise warning 'job_parts_settle tenant=% error=%', v_tenant, sqlerrm;
    end;
    v_done := v_done + 1;
  end loop;
  return v_done;
end;
$function$;

-- 5. Lo que se ve --------------------------------------------------------------------

-- Lo último que se le dijo desde que falta, si de verdad salió. Lo de una espera
-- anterior del mismo trabajo no cuenta: la de ahora no es un atraso.
create or replace function public.job_part_told_internal(p_tenant_id uuid, p_job_id uuid, p_since timestamptz)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_build_object('at', message.created_at, 'on', tell.promised_on)
    from public.job_part_tells tell
    cross join lateral (
      select sent.created_at from public.messages sent
       where sent.tenant_id = p_tenant_id and sent.conversation_id = tell.conversation_id and sent.message_direction = 'outbound'
         and sent.created_at between tell.created_at - interval '1 minute' and tell.created_at + interval '7 days'
         and position(lower(btrim(tell.day_text)) in lower(coalesce(sent.content, ''))) > 0
       order by sent.created_at limit 1) message
   where tell.tenant_id = p_tenant_id and tell.mechanic_job_id = p_job_id and message.created_at >= p_since
   order by message.created_at desc
   limit 1
$function$;

create or replace function public.job_parts_read_internal(p_tenant_id uuid, p_job_ids uuid[] default null, p_now timestamptz default clock_timestamp())
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z, public.tenant_business_date(p_tenant_id, p_now) as today
  ), jobs as (
    select job.id, job.job_number, job.status_updated_at, upper(btrim(coalesce(status.code, job.status, ''))) as code,
           nullif(split_part(btrim(customer.name), ' ', 1), '') as who,
           -- Sólo a un celular chileno se le escribe.
           case when right(regexp_replace(coalesce(customer.phone, ''), '\D', '', 'g'), 9) ~ '^9\d{8}$' then customer.id end as reach,
           nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '') as bike
      from public.mechanic_jobs job
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
     where job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind <> 'sale'
       and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
       and (p_job_ids is null or job.id = any (p_job_ids))
  ), parts as (
    select need.id, need.mechanic_job_id as job_id, need.product_id, need.quantity, need.supply_state, need.created_at, need.updated_at,
           need.version, need.created_by, need.original_description, need.job_bike_id,
           link.id as link_id, link.order_id, link.ask_id, link.supplier_id, link.source, link.asked_at, link.expected_on, link.product_id as brings_id,
           link.quantity as link_units
      from jobs
      join public.supply_needs need on need.tenant_id = p_tenant_id and need.mechanic_job_id = jobs.id
       and need.usage_state = 'pending' and need.supply_state <> 'cancelled'
      left join public.supply_need_links link on link.supply_need_id = need.id and link.undone_at is null
  ), orders as materialized (
    select so.id, so.supplier_id, public.supplier_order_json_internal(so) as o, public.supplier_order_arrival_internal(so, p_now) as arrival
      from public.supplier_orders so
     where so.tenant_id = p_tenant_id and so.id in (select parts.order_id from parts where parts.order_id is not null)
  ), shown as (
    select parts.job_id, parts.created_at, parts.id,
           case when parts.supply_state = 'covered' then 'here'
                when parts.supply_state = 'received' then 'here'
                when parts.link_id is null then 'missing'
                when orders.o ? 'delivered_at' then 'arrived'
                when orders.o ? 'shipped_at' then 'coming'
                else 'ordered' end as step,
           jsonb_strip_nulls(jsonb_build_object(
             'id', parts.id, 'version', parts.version, 'quantity', parts.quantity, 'since', parts.created_at, 'bike_id', parts.job_bike_id,
             'name', coalesce(nullif(btrim(product.website_name), ''), product.name, parts.original_description),
             'short', called.short, 'spoken', public.job_part_spoken_internal(called.short),
             'by_hand', nullif(parts.created_by is not null, false),
             'here_at', case when parts.supply_state in ('received', 'covered') then parts.updated_at end,
             'said', nullif(parts.supply_state = 'covered', false),
             'product', case when product.id is not null then jsonb_strip_nulls(jsonb_build_object('id', product.id, 'sku', product.sku,
               'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')))) end,
             -- Viene otra marca que sirve para lo mismo.
             'instead', case when brings.id is not null and brings.id <> parts.product_id
               then coalesce(nullif(btrim(brings.website_name), ''), brings.name) end,
             'order', case when parts.link_id is not null then jsonb_strip_nulls(jsonb_build_object(
               'id', parts.order_id, 'ref', orders.o->>'ref', 'supplier_id', parts.supplier_id, 'supplier', supplier.name,
               'asked_at', coalesce((orders.o->>'ordered_at')::timestamptz, parts.asked_at), 'ready_at', orders.o->>'ready_at',
               'shipped_at', orders.o->>'shipped_at', 'carrier', orders.o#>>'{freight,carrier}', 'freight', orders.o#>>'{freight,freight_order}',
               'arrived_at', orders.o->>'delivered_at', 'entered_at', orders.o->>'received_at', 'purchase_id', orders.o#>>'{purchases,0,id}',
               'by_person', nullif(parts.source = 'person', false), 'seen', nullif(parts.order_id is not null, false),
               'on', coalesce(parts.expected_on::text, orders.arrival->>'on',
                              case when parts.order_id is null and days.typical is not null
                                then public.workshop_next_open_day_internal(p_tenant_id, (parts.asked_at at time zone zone.z)::date + days.typical)::text end),
               'latest', coalesce(parts.expected_on::text, orders.arrival->>'latest'),
               'late_days', coalesce((orders.arrival->>'late_days')::integer, nullif(greatest(zone.today - parts.expected_on, 0), 0)),
               'units', units.units, 'for', others.who)) end,
             'buy', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then bought.item end)) as item
      from parts
      cross join zone
      left join public.products product on product.id = parts.product_id and product.tenant_id = p_tenant_id
      left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
      cross join lateral (
        select public.job_part_short_internal(category.full_path, coalesce(product.name, parts.original_description)) as short) called
      left join public.products brings on brings.id = parts.brings_id and brings.tenant_id = p_tenant_id
      left join public.suppliers supplier on supplier.id = parts.supplier_id and supplier.tenant_id = p_tenant_id
      left join orders on orders.id = parts.order_id
      left join lateral public.supplier_days_internal(p_tenant_id, parts.supplier_id) days on parts.supplier_id is not null
      left join lateral (
        -- Cuántas vienen de eso, y quién más espera una.
        select sum(brought.units) as units
          from public.supplier_orders so
          cross join lateral public.supplier_order_units_internal(so) brought
         where so.id = parts.order_id and brought.product_id = parts.brings_id) units on parts.order_id is not null
      left join lateral (
        select jsonb_agg(distinct nullif(split_part(btrim(customer.name), ' ', 1), '')) filter (where customer.name is not null) as who
          from public.supply_need_links other
          join public.supply_needs need on need.id = other.supply_need_id and need.tenant_id = other.tenant_id and need.usage_state = 'pending'
          join public.mechanic_jobs job on job.id = need.mechanic_job_id and job.tenant_id = need.tenant_id
          left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
         where other.order_id = parts.order_id and other.undone_at is null and need.mechanic_job_id <> parts.job_id
           and not public.job_is_test_internal(job)
           and public.job_part_key_internal(p_tenant_id, need.product_id) = public.job_part_key_internal(p_tenant_id, parts.product_id)) others on parts.order_id is not null
      left join lateral (
        -- La última vez que se compró: a quién, a cuánto y cuánto demora.
        select jsonb_strip_nulls(jsonb_build_object('supplier_id', last.supplier_id, 'supplier', seller.name, 'cost', last.cost, 'on', last.bought_on,
                 'fastest', waited.fastest, 'slowest', waited.slowest)) as item
          from (
            select invoice.supplier_id, line.unit_cost as cost, invoice.date::date as bought_on
              from public.purchase_invoice_lines line
              join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
             where line.tenant_id = p_tenant_id and line.product_id = parts.product_id and invoice.supplier_id is not null
               and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
             order by invoice.date desc, invoice.created_at desc
             limit 1) last
          left join public.suppliers seller on seller.id = last.supplier_id and seller.tenant_id = p_tenant_id
          left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought on parts.product_id is not null and parts.link_id is null
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'job_id', jobs.id, 'number', jobs.job_number, 'who', jobs.who, 'reach', jobs.reach, 'bike', jobs.bike,
           'told', public.job_part_told_internal(p_tenant_id, jobs.id, mine.waiting_since),
           -- En REPUESTOS sin decir cuál.
           'unknown', nullif(jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null, false),
           'lines', case when jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null then (
             select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', coalesce(nullif(btrim(product.website_name), ''), product.name),
                      'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')),
                      'quantity', item.quantity, 'stock', product.stock_quantity)) order by item.created_at, item.id)
               from public.mechanic_job_items item
               join public.products product on product.id = item.product_id and product.tenant_id = item.tenant_id
              where item.tenant_id = p_tenant_id and item.job_id = jobs.id and item.quantity > 0
                and public.product_counts_job_stock(product.track_stock, product.is_service, product.is_set, product.product_type)) end,
           'paused', nullif(jobs.code = 'ESPERANDO_REPUESTOS', false),
           'since', case when jobs.code = 'ESPERANDO_REPUESTOS' then jobs.status_updated_at end,
           'parts', coalesce(mine.parts, '[]'::jsonb))) order by mine.first_at nulls last, jobs.job_number), '[]'::jsonb)
    from jobs
    left join lateral (
      select jsonb_agg(shown.item || jsonb_build_object('step', shown.step)
                       order by array_position(array['missing', 'ordered', 'coming', 'arrived', 'here'], shown.step), shown.created_at, shown.id) as parts,
             min(shown.created_at) as first_at, min(shown.created_at) filter (where shown.step <> 'here') as waiting_since
        from shown where shown.job_id = jobs.id) mine on true
   where mine.parts is not null or jobs.code = 'ESPERANDO_REPUESTOS'
$function$;

create or replace function public.job_parts_v1(p_job_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_mode text;
  v_done jsonb;
begin
  if auth.uid() is null or v_tenant is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'job_parts_forbidden' using errcode = '42501';
  end if;
  v_mode := public.job_parts_wait_mode(v_tenant);
  if v_mode = 'off' then
    return jsonb_build_object('mode', v_mode, 'jobs', '[]'::jsonb);
  end if;
  -- Se pone al día al mirar: lo que se lee es lo de ahora. Si algo falla, se lee igual.
  begin
    v_done := public.job_parts_settle_internal(v_tenant);
  exception when others then
    raise warning 'job_parts_v1: %', sqlerrm;
  end;
  -- `moved`: los que cambiaron de estado recién, para volver a leerlos.
  return jsonb_build_object('mode', v_mode, 'moved', coalesce(v_done->'paused', '[]'::jsonb) || coalesce(v_done->'resumed', '[]'::jsonb),
                            'jobs', public.job_parts_read_internal(v_tenant, p_job_ids));
end;
$function$;

comment on function public.job_parts_v1(uuid[]) is
  'Los repuestos que esperan los trabajos en curso, con su pedido y cuándo llegan (20261218030000).';

-- 6. Lo que decide una persona ---------------------------------------------------------

-- `here` ya está aquí · `ordered` ya se pidió (a quién, en qué pedido, para cuándo) ·
-- `not_there` no viene en ese pedido · `drop` ya no hace falta · `back` deshacer.
create or replace function public.job_part_decide_v1(p_need_id uuid, p_action text, p_details jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_need public.supply_needs%rowtype;
  v_order public.supplier_orders%rowtype;
  v_supplier uuid := nullif(p_details->>'supplier_id', '')::uuid;
begin
  if v_actor is null or v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'job_parts_forbidden' using errcode = '42501';
  end if;
  if p_action is null or p_action not in ('here', 'ordered', 'not_there', 'drop', 'back') then
    raise exception 'job_part_bad_action' using errcode = '22023';
  end if;
  select * into v_need from public.supply_needs need
   where need.tenant_id = v_tenant and need.id = p_need_id and need.origin_kind = 'mechanic_job'
   for update;
  if not found or v_need.usage_state <> 'pending' then
    raise exception 'job_part_unknown' using errcode = 'P0002';
  end if;

  if p_action = 'here' then
    perform public.job_part_move_internal(v_tenant, v_need.id, 'covered', 'covered', jsonb_build_object('said', 'ya está aquí'), v_actor);
  elsif p_action = 'drop' then
    update public.supply_need_links set undone_at = clock_timestamp(), undone_by = v_actor where supply_need_id = v_need.id and undone_at is null;
    perform public.job_part_move_internal(v_tenant, v_need.id, 'cancelled', 'cancelled', jsonb_build_object('reason', 'Ya no hace falta'), v_actor);
  elsif p_action = 'not_there' then
    update public.supply_need_links set undone_at = clock_timestamp(), undone_by = v_actor where supply_need_id = v_need.id and undone_at is null;
    perform public.job_part_move_internal(v_tenant, v_need.id, 'open', 'updated', jsonb_build_object('said', 'no viene ahí'), v_actor);
  elsif p_action = 'back' then
    -- Deshacer lo que dijo una persona. Lo que dice el stock se vuelve a mirar
    -- solo, y el pedido que se había soltado se puede volver a unir.
    update public.supply_need_links set undone_at = clock_timestamp()
     where supply_need_id = v_need.id and undone_at is null and source = 'person';
    update public.supply_need_links set undone_by = null
     where supply_need_id = v_need.id and undone_by is not null;
    perform public.job_part_move_internal(v_tenant, v_need.id, 'open', 'updated', jsonb_build_object('said', 'deshacer'), v_actor);
  else
    if p_details ? 'order_id' then
      select * into v_order from public.supplier_orders so
       where so.tenant_id = v_tenant and so.id = (p_details->>'order_id')::uuid and so.closed_at is null;
      if not found then
        raise exception 'job_part_order_unknown' using errcode = 'P0002';
      end if;
      v_supplier := v_order.supplier_id;
    elsif v_supplier is not null and not exists (
      select 1 from public.suppliers s where s.id = v_supplier and s.tenant_id = v_tenant) then
      raise exception 'job_part_order_unknown' using errcode = 'P0002';
    end if;
    update public.supply_need_links set undone_at = clock_timestamp() where supply_need_id = v_need.id and undone_at is null;
    insert into public.supply_need_links (tenant_id, supply_need_id, supplier_id, order_id, product_id, quantity, source, asked_at, expected_on, actor)
    values (v_tenant, v_need.id, v_supplier, v_order.id, v_need.product_id, v_need.quantity, 'person',
            coalesce(v_order.ordered_at, clock_timestamp()), nullif(p_details->>'expected_on', '')::date, v_actor);
    perform public.job_part_move_internal(v_tenant, v_need.id, 'in_purchase', 'purchase_planned',
              jsonb_strip_nulls(jsonb_build_object('order_id', v_order.id, 'supplier_id', v_supplier)), v_actor);
  end if;
  return public.job_parts_v1(array[v_need.mechanic_job_id]);
end;
$function$;

comment on function public.job_part_decide_v1(uuid, text, jsonb) is
  'Lo que una persona dice del repuesto que espera un trabajo: ya está aquí, ya se pidió, no viene ahí, ya no hace falta o deshacer (20261218030000).';

-- Queda escrito en el chat del cliente para cuándo llega lo suyo.
create or replace function public.job_part_tell_v1(p_job_id uuid, p_conversation_id uuid, p_promised_on date, p_day_text text)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'job_parts_forbidden' using errcode = '42501';
  end if;
  if p_promised_on is null or length(btrim(coalesce(p_day_text, ''))) not between 5 and 60
     or not exists (select 1 from public.mechanic_jobs job where job.id = p_job_id and job.tenant_id = v_tenant)
     or not exists (select 1 from public.conversations chat where chat.id = p_conversation_id and chat.tenant_id = v_tenant) then
    raise exception 'job_part_unknown' using errcode = 'P0002';
  end if;
  insert into public.job_part_tells (tenant_id, mechanic_job_id, conversation_id, promised_on, day_text, actor)
  values (v_tenant, p_job_id, p_conversation_id, p_promised_on, btrim(p_day_text), auth.uid());
end;
$function$;

comment on function public.job_part_tell_v1(uuid, uuid, date, text) is
  'Anota para cuándo se le va a decir a un cliente que llega su repuesto; cuenta cuando sale el mensaje (20261218030000).';

-- 7. Un repuesto de un trabajo también se pide --------------------------------------------

-- Lo que no tiene concepto en «Lo que no puede faltar» se pide por su producto.
do $patch$
declare
  v_def text := pg_get_functiondef('public.stock_need_ask_v1(uuid,jsonb,uuid)'::regprocedure);
  v_old constant text := $old$select v_tenant, p_supplier_id, member.product_id, member.need_key, line.quantity, p_conversation_id, auth.uid()
      from jsonb_to_recordset(p_lines) line(product_id uuid, quantity integer)
      join public.stock_need_products member on member.tenant_id = v_tenant and member.product_id = line.product_id$old$;
  v_new constant text := $new$select v_tenant, p_supplier_id, product.id, coalesce(member.need_key, 'producto:' || product.id), line.quantity, p_conversation_id, auth.uid()
      from jsonb_to_recordset(p_lines) line(product_id uuid, quantity integer)
      join public.products product on product.id = line.product_id and product.tenant_id = v_tenant and product.is_active
      left join public.stock_need_products member on member.tenant_id = v_tenant and member.product_id = line.product_id$new$;
begin
  if position(v_new in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'stock_need_ask_v1 no tiene la parte que guarda el pedido';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.stock_need_asks_open_internal(uuid)'::regprocedure);
  v_old constant text := $old$                         select 1 from public.purchase_invoice_lines l
                           join public.stock_need_products member on member.tenant_id = a.tenant_id and member.product_id = l.product_id
                          where l.purchase_invoice_id = i.id and member.need_key = a.need_key))))$old$;
  v_new constant text := $new$                         select 1 from public.purchase_invoice_lines l
                           left join public.stock_need_products member on member.tenant_id = a.tenant_id and member.product_id = l.product_id
                          where l.purchase_invoice_id = i.id and (member.need_key = a.need_key or l.product_id = a.product_id)))))$new$;
begin
  if position(v_new in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'stock_need_asks_open_internal no tiene la parte de la factura';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

-- 8. «Hoy» y los chats --------------------------------------------------------------------

-- Lo que falta pedir y lo que nadie dijo. Lo que viene en camino va en la fila de su
-- pedido, con quién lo espera.
create or replace function public.agent_today_parts_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with jobs as materialized (
    select job.value as item from jsonb_array_elements(
      case when public.job_parts_wait_mode(p_tenant_id) = 'off' then '[]'::jsonb
           else public.job_parts_read_internal(p_tenant_id, array(
                  select active.job_id from public.workshop_active_jobs_internal_v1(p_tenant_id) active), p_now) end) job
  )
  select 'part:' || (part.value->>'id') || ':buy', 'part_buy', 'first', 'shop', 13::numeric, (part.value->>'since')::timestamptz, null::timestamptz,
         jsonb_build_object('job', jsonb_build_object('id', jobs.item->>'job_id', 'number', jobs.item->>'number'),
           'customer', jsonb_build_object('name', jobs.item->>'who'), 'part', part.value)
    from jobs cross join lateral jsonb_array_elements(jobs.item->'parts') part
   where part.value->>'step' = 'missing'
  union all
  select 'part:' || (jobs.item->>'job_id') || ':which', 'part_which', case when (jobs.item->>'since')::timestamptz < p_now - interval '1 day' then 'first' else 'calm' end,
         'shop', 14, (jobs.item->>'since')::timestamptz, (jobs.item->>'since')::timestamptz,
         jsonb_build_object('job', jsonb_build_object('id', jobs.item->>'job_id', 'number', jobs.item->>'number', 'since', jobs.item->>'since'),
           'customer', jsonb_build_object('name', jobs.item->>'who'))
    from jobs where (jobs.item->>'unknown')::boolean
$function$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_list_internal(uuid,uuid,timestamptz)'::regprocedure);
  v_old constant text := $old$array['work', 'orders', 'tasks',$old$;
  v_new constant text := $new$array['work', 'orders', 'parts', 'tasks',$new$;
begin
  if position(v_new in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'agent_today_list_internal no tiene la lista de fuentes';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

-- El trabajo que espera ya sale por su repuesto: no es además «En pausa hace 5 días».
do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure);
  v_old constant text := $old$jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'),$old$;
  v_new constant text := $new$jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'
                and (jobs.status_code <> 'ESPERANDO_REPUESTOS' or public.job_parts_wait_mode(p_tenant_id) = 'off')),$new$;
begin
  if position(v_new in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'agent_today_work_internal no tiene la pausa';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

-- El pedido dice quién lo espera, cuándo llega y si viene atrasado.
do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_orders_internal(uuid,uuid,timestamptz)'::regprocedure);
  v_from constant text := $old$    select o.value as o, case when o.value->>'state' = 'arrived' then 'enter' else 'coming' end as word
      from jsonb_array_elements(public.supplier_orders_in_transit_internal(p_tenant_id)->'orders') o
     where coalesce(o.value->>'stale', 'false') <> 'true'$old$;
  v_to constant text := $new$    select o.value as o, case when o.value->>'state' = 'arrived' then 'enter' else 'coming' end as word,
           waiting.jobs as waiting, case when waiting.jobs is not null and o.value->>'state' <> 'arrived' then (
             select public.supplier_order_arrival_internal(so, p_now) from public.supplier_orders so
              where so.id = (o.value->>'id')::uuid and so.tenant_id = p_tenant_id) end as arrival
      from jsonb_array_elements(public.supplier_orders_in_transit_internal(p_tenant_id)->'orders') o
      left join lateral (
        select jsonb_agg(jsonb_build_object('job_id', job.id, 'number', job.job_number, 'who', nullif(split_part(btrim(customer.name), ' ', 1), ''))
                         order by job.created_at, job.id) as jobs
          from public.mechanic_jobs job
          left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
         where job.tenant_id = p_tenant_id and job.deleted_at is null and not public.job_is_test_internal(job) and exists (
                 select 1 from public.supply_need_links link
                   join public.supply_needs need on need.id = link.supply_need_id and need.tenant_id = link.tenant_id
                  where link.order_id = (o.value->>'id')::uuid and link.undone_at is null and need.mechanic_job_id = job.id
                    and need.usage_state = 'pending' and need.supply_state in ('open', 'in_purchase'))) waiting on true
     where coalesce(o.value->>'stale', 'false') <> 'true'$new$;
  v_group_old constant text := $old$case when orders.word = 'coming' then 'coming'
              when$old$;
  v_group_new constant text := $new$case when orders.word = 'coming' and orders.arrival ? 'late_days' then 'first'
              when orders.word = 'coming' then 'coming'
              when orders.waiting is not null then 'first'
              when$new$;
  v_data_old constant text := $old$'purchase_id', orders.o#>>'{purchases,0,id}')))
    from orders$old$;
  v_data_new constant text := $new$'purchase_id', orders.o#>>'{purchases,0,id}', 'waiting', orders.waiting,
           'on', orders.arrival->>'on', 'late_days', (orders.arrival->>'late_days')::integer)))
    from orders$new$;
begin
  if position(v_to in v_def) = 0 then
    if position(v_from in v_def) = 0 or position(v_group_old in v_def) = 0 or position(v_data_old in v_def) = 0 then
      raise exception 'agent_today_orders_internal cambió: revisar el parche';
    end if;
    execute replace(replace(replace(v_def, v_from, v_to), v_group_old, v_group_new), v_data_old, v_data_new);
  end if;
end;
$patch$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_title_internal(text,jsonb)'::regprocedure);
  v_old constant text := $old$    p_data#>>'{ask,title}', p_data#>>'{task,title}',$old$;
  v_new constant text := $new$    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    case when p_data ? 'part' then concat_ws(' · ', p_data#>>'{part,name}', p_data#>>'{customer,name}') end,$new$;
begin
  if position(v_new in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'agent_today_title_internal cambió: revisar el parche';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

-- Claude, en el chat: en qué va el repuesto y para cuándo.
do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure);
  v_old constant text := $old$               'anotado', public.chat_review_stamp_internal(need.created_at)
             )) order by need.created_at, need.id)$old$;
  v_new constant text := $new$               'anotado', public.chat_review_stamp_internal(need.created_at),
               'estado', case when need.supply_state = 'received' then 'ya está en el taller'
                 when link.id is null then 'falta pedirlo'
                 when exists (select 1 from public.supplier_order_events event where event.order_id = so.id and event.kind = 'delivered') then 'llegó al taller, sin ingresar'
                 when exists (select 1 from public.supplier_order_events event where event.order_id = so.id and event.kind in ('shipped', 'out_for_delivery')) then 'pedido y en camino'
                 else 'pedido' end,
               'pedido', case when link.id is not null then public.chat_review_stamp_internal(link.asked_at) end,
               'llega', coalesce(link.expected_on::text, public.supplier_order_arrival_internal(so)->>'on'),
               'a_mas_tardar', coalesce(link.expected_on::text, public.supplier_order_arrival_internal(so)->>'latest')
             )) order by need.created_at, need.id)$new$;
  v_join_old constant text := $old$          on product.id = need.product_id
         and product.tenant_id = need.tenant_id
       where need.tenant_id = p_job.tenant_id
         and need.mechanic_job_id = p_job.id
         and need.cancelled_at is null
         and need.supply_state = 'open'$old$;
  v_join_new constant text := $new$          on product.id = need.product_id
         and product.tenant_id = need.tenant_id
        left join public.supply_need_links link
          on link.supply_need_id = need.id
         and link.undone_at is null
        left join public.supplier_orders so
          on so.id = link.order_id
         and so.tenant_id = need.tenant_id
       where need.tenant_id = p_job.tenant_id
         and need.mechanic_job_id = p_job.id
         and need.cancelled_at is null
         and need.usage_state = 'pending'
         and need.supply_state in ('open', 'in_purchase', 'received')$new$;
begin
  if position(v_join_new in v_def) = 0 then
    if position(v_old in v_def) = 0 or position(v_join_old in v_def) = 0 then
      raise exception 'chat_review_job_card_internal cambió: revisar el parche';
    end if;
    execute replace(replace(v_def, v_old, v_new), v_join_old, v_join_new);
  end if;
end;
$patch$;

-- 9. Quién puede ----------------------------------------------------------------------------

revoke all on function public.job_part_key_internal(uuid, uuid) from public, anon, authenticated;
revoke all on function public.job_part_short_internal(text, text) from public, anon, authenticated;
revoke all on function public.job_part_spoken_internal(text) from public, anon, authenticated;
revoke all on function public.job_is_test_internal(public.mechanic_jobs) from public, anon, authenticated;
revoke all on function public.job_parts_lines_internal(uuid) from public, anon, authenticated;
revoke all on function public.job_part_entered_internal(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.supplier_order_units_internal(public.supplier_orders) from public, anon, authenticated;
revoke all on function public.supplier_days_internal(uuid, uuid) from public, anon, authenticated;
revoke all on function public.workshop_next_open_day_internal(uuid, date) from public, anon, authenticated;
revoke all on function public.supplier_order_arrival_internal(public.supplier_orders, timestamptz) from public, anon, authenticated;
revoke all on function public.job_part_event_internal(uuid, uuid, text, jsonb, uuid) from public, anon, authenticated;
revoke all on function public.job_part_move_internal(uuid, uuid, text, text, jsonb, uuid, boolean) from public, anon, authenticated;
revoke all on function public.job_parts_step_internal(uuid, uuid, text, uuid, text) from public, anon, authenticated;
revoke all on function public.job_parts_settle_internal(uuid) from public, anon, authenticated;
revoke all on function public.job_parts_read_internal(uuid, uuid[], timestamptz) from public, anon, authenticated;
revoke all on function public.agent_today_parts_internal(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.job_part_told_internal(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.job_parts_v1(uuid[]) from public, anon;
revoke all on function public.job_part_tell_v1(uuid, uuid, date, text) from public, anon;
grant execute on function public.job_part_tell_v1(uuid, uuid, date, text) to authenticated, service_role;
revoke all on function public.job_part_decide_v1(uuid, text, jsonb) from public, anon;
grant execute on function public.job_parts_v1(uuid[]) to authenticated, service_role;
grant execute on function public.job_part_decide_v1(uuid, text, jsonb) to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
