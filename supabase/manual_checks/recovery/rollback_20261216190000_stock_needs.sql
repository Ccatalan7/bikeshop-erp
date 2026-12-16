-- Vuelta atrás de «Lo que no puede faltar» (20261216190000). Una app con la
-- página nueva avisa que no pudo cargarla; «Hoy» sigue con sus otras fuentes.
--
-- Lo que decidió o vio una persona se borra sólo si nadie alcanzó a usarlo.
-- Con datos, esas tablas se quedan; lo calculado se va igual.
begin;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_stock_needs';
end;
$$;

create or replace function public.agent_today_title_internal(p_kind text, p_data jsonb)
returns text
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}', p_data#>>'{web,number}', p_kind), 160)
$function$;

create or replace function public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks'] loop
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
  return v_all;
end;
$function$;

create or replace function public.supplier_incoming_products_internal(p_tenant_id uuid)
returns table (product_id uuid, coming numeric, on_site numeric)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with orders as (
    select so.id, so.origin, so.purchase_invoice_id,
           coalesce(bool_or(e.kind = 'delivered'), false) as delivered
      from public.supplier_orders so
      left join public.supplier_order_events e on e.order_id = so.id
     where so.tenant_id = p_tenant_id and so.closed_at is null
     group by so.id
    having not coalesce(bool_or(e.kind = 'received'), false)
       and (so.origin = 'erp' or so.ordered_at >= now() - interval '30 days'
            or coalesce(bool_or(e.kind in ('invoiced', 'shipped', 'out_for_delivery', 'delivered', 'registered')), false))
  ), lines as (
    select o.delivered, l.product_id, l.quantity
      from orders o
      join public.supplier_order_lines l on l.order_id = o.id and l.product_id is not null
    union all
    select o.delivered, pil.product_id, pil.quantity
      from orders o
      join public.purchase_invoice_lines pil
        on o.origin = 'erp' and pil.tenant_id = p_tenant_id and pil.purchase_invoice_id = o.purchase_invoice_id
       and pil.product_id is not null and pil.quantity > 0
  )
  select l.product_id, coalesce(sum(l.quantity) filter (where not l.delivered), 0),
         coalesce(sum(l.quantity) filter (where l.delivered), 0)
    from lines l
   group by l.product_id
$function$;

drop function if exists public.agent_today_stock_internal(uuid, uuid, timestamptz);
drop function if exists public.stock_needs_v1();
drop function if exists public.stock_need_decide_v1(text, text, integer, text);
drop function if exists public.stock_need_check_v1(text, text);
drop function if exists public.stock_need_ask_v1(uuid, jsonb, uuid);
drop function if exists public.stock_need_ask_cancel_v1(uuid[]);
drop function if exists public.stock_needs_now_internal(uuid);
drop function if exists public.refresh_stock_needs_all_internal();
drop function if exists public.refresh_stock_needs_internal(uuid);
drop function if exists public.supplier_incoming_lines_internal(uuid);
drop function if exists public.stock_need_asks_open_internal(uuid);
drop function if exists public.stock_need_facts_internal(uuid);
drop function if exists public.stock_need_text_family_internal(text);
drop function if exists public.stock_need_internal(text, text, jsonb);
drop function if exists public.stock_need_fold_internal(text);
drop table if exists public.stock_need_runs, public.stock_need_products, public.stock_needs;
do $$
declare
  v_table text;
  v_used boolean;
begin
  foreach v_table in array array['stock_need_checks', 'stock_need_choices', 'stock_need_asks'] loop
    if to_regclass('public.' || v_table) is null then continue; end if;
    execute format('select exists (select 1 from public.%I)', v_table) into v_used;
    if v_used then
      raise notice 'public.% tiene datos: se conserva', v_table;
    else
      execute format('drop table public.%I', v_table);
    end if;
  end loop;
end;
$$;
delete from public.agent_today_items where kind in ('stock_check', 'stock_short', 'stock_buy');
commit;
