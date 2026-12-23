-- Sólo lectura, después de 20261223120000: un solo dueño del precio y los cuatro que lo usan, y lo que
-- se ofrece hoy está en la bodega, es de la misma familia y no baja del catálogo.
with inner_ones(name) as (values ('same_part_options_internal'), ('line_same_part_internal'), ('job_quote_swaps_internal'), ('job_quote_swaps_ok_internal'), ('job_quote_lines_with_internal')),
shop(id) as (values ('5443b130-cc28-45af-a420-cd500b288890'::uuid)),
offered as (
  select item.product_id as was, one.* from shop
    join lateral (select i.id, i.product_id from public.mechanic_job_items i where i.tenant_id = shop.id and i.product_id is not null order by i.created_at desc limit 40) item on true
   cross join lateral public.same_part_options_internal(shop.id, item.id) one)
select 1 / (case when
    (select count(*) from pg_proc p join inner_ones on inner_ones.name = p.proname where p.pronamespace = 'public'::regnamespace) = 5
    and not exists (select from pg_proc p join inner_ones on inner_ones.name = p.proname cross join (values ('anon'), ('authenticated'), ('service_role')) who(role)
                     where p.pronamespace = 'public'::regnamespace and has_function_privilege(who.role, p.oid, 'execute'))
    and strpos(pg_get_functiondef('public.job_quote_text_internal(mechanic_jobs,text,jsonb)'::regprocedure), 'job_quote_lines_with_internal(') > 0
    and strpos(pg_get_functiondef('public.job_quote_adjust_v1(uuid,uuid,jsonb)'::regprocedure), 'line_same_part_internal(') > 0
    and strpos(pg_get_functiondef('public.job_quote_kinds_internal(uuid,uuid,numeric)'::regprocedure), '''other_parts''') > 0
    and strpos(pg_get_functiondef('public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)'::regprocedure), 'job_quote_swaps_ok_internal(') > 0
    and not exists (
      select from offered cross join shop
        left join public.products p on p.id = offered.product_id and p.tenant_id = shop.id
        left join public.stock_need_products mine on mine.tenant_id = shop.id and mine.product_id = offered.was
        left join public.stock_need_products other on other.tenant_id = shop.id and other.product_id = offered.product_id
       where p.id is null or coalesce(p.inventory_qty, 0) < 1 or offered.price < round(p.price) or mine.need_key is distinct from other.need_key)
  then 1 else 0 end) as el_mismo_repuesto;
