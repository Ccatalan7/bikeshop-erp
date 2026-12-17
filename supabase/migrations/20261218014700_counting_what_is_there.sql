-- Contar lo que hay en la bodega, de a un grupo (2026-12-17).
--
-- El ERP decía tener cosas que no estaban, y por eso nadie las pedía. Las causas
-- son varias: una factura corregida que revivía lo vendido (20261218014500), lo
-- que se vende con el nombre de otra marca, lo que salió sin anotarse. Ninguna se
-- arregla sola: hace falta contar, y contar todo de una vez no se hace nunca.
--
-- Qué hace:
--   1. Arma grupos que están juntos en el estante (`stock_count_items_internal`):
--      una necesidad del comprador («Cámara 26, válvula auto») con todas sus
--      marcas, o la categoría si no tiene. Insumos y herramientas no entran.
--   2. Pone primero lo que se usa todo el tiempo y tiene algo que no puede ser
--      cierto: bajo cero, o con stock y fuera de la web. Después el resto de lo
--      dudoso, por lo que vale; y lo de uso diario vuelve a tocar cada dos meses.
--   3. «Hoy» ofrece un grupo por día. Quien cuenta no ve lo que decía la ficha
--      hasta guardar. Lo que el ERP da por agotado va aparte: puede aparecer.
--   4. Guardar corrige la ficha con su asiento, deja quién contó y cuándo
--      (`stock_counts`, también lo que no cambió) y vuelve a la tienda lo que
--      estaba y no se vendía ahí, si tiene foto y un precio sobre su costo.
--      El mismo envío dos veces no cuenta dos veces.
--   5. Dice qué piezas son de un trabajo abierto: la que ya está puesta y nadie
--      facturó todavía la cuenta la ficha, y la facturada que sigue en el estante
--      ya la restó. Sin eso, contar la descontaría dos veces o la sumaría de más.
--
-- `company_settings.stock_count_daily = off` deja de ofrecerlo en «Hoy».

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- 1. Cada conteo, también el que no cambió nada
-- ---------------------------------------------------------------------------

create table if not exists public.stock_counts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  product_id uuid not null references public.products (id) on delete cascade,
  group_key text not null,
  -- Lo que decía la ficha y lo que había.
  seen integer not null,
  counted integer not null,
  -- De esa cuenta, lo que no está en el estante porque ya está puesto en una bici
  -- sin facturar; negativo, lo que está en el estante y ya se facturó.
  apart integer not null default 0,
  -- El ajuste que dejó, si cambió.
  adjustment_id uuid,
  -- El envío que lo trajo: si la respuesta se pierde, el segundo lo reconoce.
  operation_key text not null,
  counted_by uuid default auth.uid(),
  counted_at timestamptz not null default clock_timestamp(),
  constraint stock_counts_counted check (counted between 0 and 9999),
  constraint stock_counts_key check (length(operation_key) between 8 and 180),
  constraint stock_counts_once unique (tenant_id, operation_key, product_id)
);
create index if not exists stock_counts_product_idx on public.stock_counts (product_id, counted_at desc);
create index if not exists stock_counts_day_idx on public.stock_counts (tenant_id, counted_at desc);

alter table public.stock_counts enable row level security;
drop policy if exists stock_counts_read on public.stock_counts;
create policy stock_counts_read on public.stock_counts for select to authenticated
  using (tenant_id = (select public.user_tenant_id()) and (select public.messaging_is_staff_in_tenant(stock_counts.tenant_id)));
revoke all on public.stock_counts from anon, authenticated;
grant select on public.stock_counts to authenticated;
grant all on public.stock_counts to service_role;

-- ---------------------------------------------------------------------------
-- 2. Qué está junto en el estante
-- ---------------------------------------------------------------------------

create or replace function public.stock_count_items_internal(p_tenant_id uuid)
returns table (group_key text, label text, always boolean, per_month numeric, product_id uuid, name text, sku text, image text,
               stock integer, cost numeric, off_web boolean, counted_at timestamptz, idle boolean)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with goods as (
    select p.id, p.sku, coalesce(nullif(btrim(p.website_name), ''), p.name) as name,
           coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')) as image,
           coalesce(p.stock_quantity, p.inventory_qty, 0) as stock, greatest(coalesce(p.cost, 0), 0) as cost, p.category_id,
           not (coalesce(p.is_published, false) and coalesce(p.show_on_website, false))
             and p.web_hidden_reason is distinct from 'not_for_web' as off_web
      from public.products p
     where p.tenant_id = p_tenant_id and p.is_active and p.merged_into_product_id is null
       and coalesce(p.product_type, 'product') <> 'service' and not coalesce(p.is_service, false) and not coalesce(p.is_set, false)
       and coalesce(p.track_stock, true) and coalesce(p.purchase_treatment, 'inventory') = 'inventory'
  )
  select coalesce('need:' || need.need_key, 'category:' || category.id, 'category:none'),
         coalesce(need.label, regexp_replace(category.full_path, '^.* / ', ''), 'Cosas sin categoría'),
         coalesce(need.rhythm, '') = 'always',
         round(greatest(coalesce(need.used_year, 0) / 12, coalesce(need.used_quarter, 0) / 3), 1),
         g.id, g.name, g.sku, g.image, g.stock, g.cost, g.off_web,
         (select max(c.counted_at) from public.stock_counts c where c.product_id = g.id),
         -- Lo que se movió hace poco y figura en cero puede estar: se vende una
         -- marca y se anota otra. Lo demás en cero, sólo si alguien lo encuentra.
         g.stock = 0 and (need.need_key is null or not exists (
           select 1 from public.stock_movements m
            where m.tenant_id = p_tenant_id and m.product_id = g.id and m.created_at > now() - interval '90 days'
              and m.movement_type <> 'ledger_reconciliation'))
    from goods g
    left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = g.id
    left join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = member.need_key
    left join public.product_categories category on category.id = g.category_id and category.tenant_id = p_tenant_id
   where not coalesce(need.by_eye, false)
     and coalesce(category.full_path, '') !~* '^herramientas( /|$)'
$function$;

-- Los grupos que tocan, en orden. Uno que se contó bien deja de salir.
create or replace function public.stock_count_groups_internal(p_tenant_id uuid, p_now timestamptz)
returns table (place integer, group_key text, label text, products integer, doubtful integer, last_at timestamptz)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with items as materialized (
    select i.*, i.stock < 0 or (i.stock > 0 and i.off_web and coalesce(i.counted_at, '-infinity') < p_now - interval '180 days') as doubtful
      from public.stock_count_items_internal(p_tenant_id) i where not i.idle
  ), grouped as (
    select i.group_key, min(i.label) as label, count(*)::integer as products, (count(*) filter (where i.doubtful))::integer as doubtful,
           bool_or(i.always) as always, max(i.per_month) as per_month,
           sum(i.cost * abs(i.stock)) filter (where i.doubtful) as at_stake, sum(i.cost * greatest(i.stock, 0)) as value,
           min(coalesce(i.counted_at, '-infinity')) as last_at
      from items i group by i.group_key
  ), due as (
    select g.*, case when g.doubtful > 0 and g.always then 1
                     when g.doubtful > 0 then 2
                     when g.always and g.last_at < p_now - interval '60 days' then 3
                     when g.value >= 10000 and g.last_at < p_now - interval '365 days' then 4 end as turn
      from grouped g
  )
  select (row_number() over (order by d.turn, case when d.turn in (1, 3) then d.per_month else 0 end desc,
                                      coalesce(d.at_stake, d.value) desc, d.label))::integer,
         d.group_key, d.label, d.products, d.doubtful, nullif(d.last_at, '-infinity')
    from due d where d.turn is not null
$function$;

-- Las piezas de los trabajos abiertos. `booked`: su factura ya las restó.
create or replace function public.stock_count_jobs_internal(p_tenant_id uuid)
returns table (product_id uuid, jobs jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select item.product_id,
         jsonb_agg(jsonb_strip_nulls(jsonb_build_object('number', job.job_number, 'who', nullif(split_part(btrim(customer.name), ' ', 1), ''),
           'quantity', item.quantity::integer, 'booked', posted.booked)) order by job.created_at, item.id)
    from public.mechanic_jobs job
    left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
    left join public.sales_invoices invoice on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
    left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
    join public.mechanic_job_items item on item.job_id = job.id and item.tenant_id = job.tenant_id and item.item_type = 'product'
    join public.products product on product.id = item.product_id and product.tenant_id = item.tenant_id
    cross join lateral (
      select exists (select 1 from public.stock_movements m
                      where m.tenant_id = job.tenant_id and m.source_document_id = invoice.id and m.product_id = item.product_id) as booked) posted
   where job.tenant_id = p_tenant_id and job.deleted_at is null and coalesce(status.stage, 'taller') <> 'cerrado'
     and item.quantity >= 1 and public.product_counts_job_stock(product.track_stock, product.is_service, product.is_set, product.product_type)
     and case
           -- Terminada y facturada: la pieza está en la bici y la ficha ya lo sabe.
           when posted.booked then coalesce(status.stage, 'taller') <> 'para_retirar'
           when invoice.id is not null then invoice.status in ('draft', 'sent')
           else public.mechanic_job_holds_parts(job.deleted_at, job.invoice_id, status.stage, job.workflow_kind, job.quotation_status,
                  exists (select 1 from public.mechanic_job_approvals approval
                           where approval.tenant_id = job.tenant_id and approval.job_id = job.id and approval.undone_at is null)) end
   group by item.product_id
$function$;

-- ---------------------------------------------------------------------------
-- 3. La hoja para contar, y guardarla
-- ---------------------------------------------------------------------------

create or replace function public.stock_count_v1(p_group text default null)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_due jsonb;
  v_group text := p_group;
  v_label text;
  v_items jsonb;
  v_idle jsonb;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_count_forbidden' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('key', g.group_key, 'label', g.label, 'products', g.products) order by g.place), '[]'::jsonb)
    into v_due from public.stock_count_groups_internal(v_tenant, now()) g;
  v_group := coalesce(v_group, v_due#>>'{0,key}');
  select min(i.label), coalesce(jsonb_agg(line.item order by i.name, i.product_id) filter (where not i.idle), '[]'::jsonb),
         coalesce(jsonb_agg(line.item order by i.name, i.product_id) filter (where i.idle), '[]'::jsonb)
    into v_label, v_items, v_idle
    from public.stock_count_items_internal(v_tenant) i
    left join public.stock_count_jobs_internal(v_tenant) apart on apart.product_id = i.product_id
    cross join lateral (select jsonb_strip_nulls(jsonb_build_object('id', i.product_id, 'name', i.name, 'sku', i.sku, 'image', i.image,
                                 'seen', i.stock, 'counted_at', i.counted_at, 'jobs', apart.jobs)) as item) line
   where i.group_key = v_group;
  return jsonb_build_object(
    'group', case when v_label is not null then jsonb_build_object('key', v_group, 'label', v_label) end,
    'items', v_items,
    'idle', v_idle,
    'next', (select coalesce(jsonb_agg(n.value order by n.ordinality), '[]'::jsonb) from jsonb_array_elements(v_due) with ordinality n
              where n.value->>'key' <> coalesce(v_group, '')));
end;
$function$;

create or replace function public.stock_count_save_v1(p_group text, p_counts jsonb, p_operation_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_key text := nullif(btrim(p_operation_key), '');
  v_line record;
  v_product record;
  v_sent record;
  v_seen integer;
  v_adjusted jsonb;
  v_saved integer := 0;
  v_before integer := 0;
  v_after integer := 0;
  v_changed jsonb := '[]'::jsonb;
  v_moved jsonb := '[]'::jsonb;
  v_gone jsonb := '[]'::jsonb;
  v_back uuid[] := '{}'::uuid[];
  v_shown integer := 0;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_count_forbidden' using errcode = '42501';
  end if;
  if nullif(btrim(p_group), '') is null or coalesce(length(v_key), 0) not between 8 and 180
     or jsonb_typeof(p_counts) is distinct from 'array' or jsonb_array_length(p_counts) not between 1 and 200 then
    raise exception 'stock_count_missing' using errcode = '22023';
  end if;

  for v_line in
    select (entry->>'id')::uuid as id, (entry->>'seen')::integer as seen, (entry->>'count')::integer as counted,
           coalesce((entry->>'apart')::integer, 0) as apart
      from jsonb_array_elements(p_counts) entry order by 1
  loop
    if v_line.id is null or v_line.seen is null or v_line.counted is null or v_line.counted not between 0 and 9999 then
      raise exception 'stock_count_invalid' using errcode = '22023';
    end if;
    select p.id, coalesce(nullif(btrim(p.website_name), ''), p.name) as name, coalesce(p.stock_quantity, p.inventory_qty, 0) as stock,
           not (coalesce(p.is_published, false) and coalesce(p.show_on_website, false))
             and p.web_hidden_reason is distinct from 'not_for_web'
             and coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')) is not null
             and coalesce(p.price, 0) > 0
             and p.price / (1 + case when p.tax_rate > 1 then p.tax_rate / 100 else coalesce(p.tax_rate, 0) end) >= coalesce(p.cost, 0) as sellable
      into v_product
      from public.products p
     where p.tenant_id = v_tenant and p.id = v_line.id and p.is_active and p.merged_into_product_id is null
       and coalesce(p.product_type, 'product') <> 'service' and not coalesce(p.is_set, false)
       and coalesce(p.track_stock, true) and coalesce(p.purchase_treatment, 'inventory') = 'inventory'
       for update;
    -- Se archivó o se unió a otra ficha mientras contaban: lo demás se guarda igual.
    if not found then
      v_gone := v_gone || to_jsonb(v_line.id);
      continue;
    end if;

    -- Este envío pudo haber llegado ya, sin que la respuesta volviera.
    select c.seen, c.counted into v_sent from public.stock_counts c
     where c.tenant_id = v_tenant and c.operation_key = v_key and c.product_id = v_product.id;
    v_seen := coalesce(v_sent.seen, v_product.stock);

    if v_sent.counted is distinct from v_line.counted then
      -- Se vendió o llegó mientras contaban: lo contado ya no dice nada.
      if v_product.stock <> coalesce(v_sent.counted, v_line.seen) then
        v_moved := v_moved || jsonb_build_object('id', v_product.id, 'name', v_product.name, 'seen', v_product.stock);
        continue;
      end if;
      v_adjusted := null;
      if v_line.counted <> v_product.stock then
        v_adjusted := private.apply_inventory_stock_adjustment_v1(v_tenant, v_product.id, abs(v_line.counted - v_product.stock),
          case when v_line.counted > v_product.stock then 'IN' else 'OUT' end, 'count', null, now(), null);
      end if;
      insert into public.stock_counts as c (tenant_id, product_id, group_key, seen, counted, apart, adjustment_id, operation_key)
      values (v_tenant, v_product.id, p_group, v_seen, v_line.counted, v_line.apart, (v_adjusted->>'adjustment_id')::uuid, v_key)
      on conflict (tenant_id, operation_key, product_id) do update
        set counted = excluded.counted, apart = excluded.apart, adjustment_id = coalesce(excluded.adjustment_id, c.adjustment_id), counted_at = excluded.counted_at;
      if v_line.counted > 0 and v_product.sellable then
        v_back := v_back || v_product.id;
      end if;
    end if;

    v_saved := v_saved + 1;
    v_before := v_before + v_seen;
    v_after := v_after + v_line.counted;
    if v_line.counted <> v_seen then
      v_changed := v_changed || jsonb_build_object('id', v_product.id, 'name', v_product.name, 'seen', v_seen, 'count', v_line.counted);
    end if;
  end loop;

  -- Lo que está vuelve a la tienda, si quien cuenta puede cambiarla.
  if cardinality(v_back) > 0 and public.can_edit_tenant_settings(v_tenant) then
    v_shown := (public.catalog_set_web_sale_v2(v_tenant, v_back, true, null)->>'changed')::integer;
  end if;

  return jsonb_build_object('saved', v_saved, 'before', v_before, 'after', v_after, 'changed', v_changed, 'moved', v_moved, 'gone', v_gone, 'shown', v_shown,
    'next', (select coalesce(jsonb_agg(jsonb_build_object('key', g.group_key, 'label', g.label, 'products', g.products) order by g.place), '[]'::jsonb)
               from public.stock_count_groups_internal(v_tenant, now()) g where g.group_key <> p_group));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. En «Hoy», uno por día
-- ---------------------------------------------------------------------------

create or replace function public.agent_today_counts_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with day as (
    select public.tenant_business_date(p_tenant_id, p_now) as d
  )
  select 'stock:count:' || day.d, 'stock_count', 'calm', 'shop', 43::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', due.products, 'shelf', jsonb_build_object('key', due.group_key, 'label', due.label))
    from day
    cross join lateral (select * from public.stock_count_groups_internal(p_tenant_id, p_now) g order by g.place limit 1) due
   where not exists (select 1 from public.company_settings s
                      where s.tenant_id = p_tenant_id and s.key = 'stock_count_daily' and lower(btrim(s.value)) = 'off')
     and not exists (select 1 from public.stock_counts c
                      where c.tenant_id = p_tenant_id and c.counted_at > p_now - interval '2 days'
                        and public.tenant_business_date(p_tenant_id, c.counted_at) = day.d)
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices', 'week', 'apps', 'cash', 'bills', 'month', 'counts'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;

  with rows as (
    select r.item, r.n, r.item#>>'{data,job,id}' as job_id, (r.item->>'rank')::numeric as rank,
           (r.item->>'sort_at')::timestamptz as sort_at,
           array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], r.item->>'grp') as part
      from jsonb_array_elements(v_all) with ordinality r(item, n)
  ), active as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select distinct on (rows.job_id) rows.*
      from rows where rows.job_id is not null and rows.item#>'{data,job}' ? 'stage' order by rows.job_id, rows.n
  ), jobs as (
    -- En su grupo, el trabajo va a la altura de lo que más apura de él.
    select active.n, active.item, active.job_id, active.part,
           coalesce(first.rank, active.rank) as rank, case when first.rank is null then active.sort_at else first.sort_at end as sort_at,
           first.rank is not null as raised
      from active
      left join lateral (
        select task.rank, task.sort_at
          from rows task
         where task.job_id = active.job_id and task.item->>'kind' = 'task' and task.part = active.part and task.rank < active.rank
         order by task.rank, task.sort_at
         limit 1
      ) first on true
  ), steps as (
    select task.n, jobs.n as job_n, task.item,
           jsonb_build_object('grp', jobs.item->'grp', 'rank', case when jobs.sort_at is null then jobs.rank - 0.001 else jobs.rank end,
             'sort_at', jobs.sort_at - interval '1 millisecond') as place
      from rows task
      join jobs on jobs.job_id = task.job_id
     where task.item->>'kind' = 'task' and (jobs.part, jobs.rank) <= (task.part, task.rank)
  ), asks as (
    select ask.n, jobs.n as job_n, ask.item
      from rows ask
      join jobs on jobs.job_id = ask.job_id and jobs.n <> ask.n
     where ask.item->>'kind' = 'ask' and jobs.part <= ask.part
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when up.raised then jsonb_build_object('rank', up.rank, 'sort_at', up.sort_at) else '{}'::jsonb end
           || case when mine.tasks is null and more.asks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data'
                     || jsonb_strip_nulls(jsonb_build_object('tasks', mine.tasks, 'asks', more.asks))) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join jobs up on up.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true
    left join lateral (
      select jsonb_agg(jsonb_build_object('key', a.item->'item_key', 'title', a.item#>'{data,ask,title}') order by a.n) as asks
        from asks a where a.job_n = rows.n) more on true;
  return v_all;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_title_internal(p_kind text, p_data jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}',
    'Flete de ' || (p_data#>>'{freight,supplier}'), p_data#>>'{bill,title}', p_data#>>'{month,title}', p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'price_review' then 'Precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'Programa atrasado'
      when 'cash_count' then 'Contar la caja'
      when 'stock_count' then 'Contar ' || coalesce(lower(p_data#>>'{shelf,label}'), 'la bodega')
      when 'freight_pay' then 'Flete por anotar'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_kind = 'job_reply' and p_data#>>'{said,step}' = 'adjust_quote' then 'Ajustar el presupuesto de ' || coalesce(who, number)
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{missing,sent}' is not null then 'Completar el presupuesto de '
                                 when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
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
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'cash_count' then 'Contar la caja'
      when 'stock_count' then 'Contar en la bodega: ' || lower(p_data#>>'{shelf,label}') || case when many = 1 then ' (1 producto)' else ' (' || many || ' productos)' end
      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
      when 'bill_due' then 'Pagar ' || (p_data#>>'{bill,title}')
      when 'bill_unclear' then (p_data#>>'{bill,title}') || ' no aparece pagado'
      when 'month_review' then (p_data#>>'{month,title}') || ' cerró'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total)
           || coalesce(', quedaría en ' || public.agent_money_internal(case when p_data#>>'{said,step}' = 'adjust_quote' then (p_data#>>'{ask,total_after}')::numeric end)
                       || ' sin ' || (select string_agg(lower(gone->>'name'), ', ') from jsonb_array_elements(p_data#>'{ask,leaves}') gone), '') end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'cash_count' then 'la última ' || public.agent_today_ago_internal((p_data#>>'{cash,last_at}')::timestamptz, p_now, p_zone)
           || ', ' || public.agent_money_internal((p_data#>>'{cash,last}')::numeric) end,
    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
           || ' en efectivo a ' || (p_data#>>'{freight,carrier}') end,
    case when p_kind in ('bill_due', 'bill_unclear') then public.agent_money_internal((p_data#>>'{bill,amount}')::numeric)
           || case when (p_data#>>'{bill,estimated}')::boolean then ' estimado' else '' end
           || case when p_kind = 'bill_due' then ', vence el ' else ', venció el ' end
           || to_char((p_data#>>'{bill,on}')::date, 'DD-MM') end,
    case when p_kind = 'month_review' then case when (p_data#>>'{month,result}')::numeric < 0 then 'faltaron ' else 'quedaron ' end
           || public.agent_money_internal(abs((p_data#>>'{month,result}')::numeric)) || ' después de pagar todo' end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

revoke all on function public.stock_count_items_internal(uuid) from public, anon, authenticated;
revoke all on function public.stock_count_groups_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.stock_count_jobs_internal(uuid) from public, anon, authenticated;
revoke all on function public.agent_today_counts_internal(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.stock_count_v1(text) from public, anon;
revoke all on function public.stock_count_save_v1(text, jsonb, text) from public, anon;
grant execute on function public.stock_count_v1(text) to authenticated, service_role;
grant execute on function public.stock_count_save_v1(text, jsonb, text) to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
