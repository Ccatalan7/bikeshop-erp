-- Vuelve atrás 20261231236000: lo que falta deja de leerse en las tiendas y lo que una tienda dice que le queda deja de contar. Lo
-- ya leído sigue en `supplier_store_readings` y su precio se sigue usando. Se pierde el registro del día a día.
-- La app nueva sigue andando: no encuentra la función y no vuelve a preguntar.
-- Para apagarla sin desplegar basta `company_settings.supplier_store_daily` con cualquier valor que no sea `on`.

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

drop function public.supplier_store_read_done_v1(uuid, text, jsonb, text, text, text, text);
drop function public.supplier_store_next_read_v1(text, integer);
drop function public.supplier_store_daily_plan_internal(uuid, text);
drop function public.supplier_store_daily_cap_internal(uuid);
drop function public.supplier_store_same_code_internal(text, text);
drop table public.supplier_store_daily_reads;

do $policy$
declare
  v_source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  v_added text := ', ''supplier_store_daily_reads''';
begin
  if cardinality(string_to_array(v_source, v_added)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(v_source, v_added, '');
end
$policy$;

select pg_temp.patch_function('public.stock_prices_known_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($now$round(nullif(p.paid, 0)), p.stock, p.stock_day$now$,
  $before$round(nullif(p.paid, 0)), p.stock, p.file_day$before$),
  jsonb_build_array($now$      left join stores on stores.supplier_id = goods.supplier_id and stores.code = goods.code
      left join shelves on shelves.supplier_id = goods.supplier_id and shelves.code = goods.code$now$,
  $before$      left join stores on stores.supplier_id = goods.supplier_id and stores.code = goods.code$before$),
  jsonb_build_array($now$           coalesce(files.stock, shelves.stock) as stock, case when files.stock is not null then files.day when shelves.stock is not null then shelves.day end as stock_day,
           files.price as file_price, files.day as file_day, stores.price as store_price,$now$,
  $before$           files.stock, files.price as file_price, files.day as file_day, stores.price as store_price,$before$),
  jsonb_build_array($now$  ), shelves as materialized (
    -- Si le queda, según su tienda con la cuenta del taller. Cuántas, sólo cuando lo dice.
    select distinct on (reading.supplier_id, offer.value ->> 'sku') reading.supplier_id, offer.value ->> 'sku' as code,
           (reading.checked_at at time zone zone.name)::date as day,
           case when offer.value ->> 'inStock' = 'false' then 0
                when jsonb_typeof(offer.value -> 'quantity') = 'number' and not (offer.value ->> 'inStock' = 'true' and (offer.value ->> 'quantity')::numeric = 0)
                then (offer.value ->> 'quantity')::numeric::integer end as stock
      from zone
      join public.supplier_store_readings reading on reading.tenant_id = p_tenant_id and reading.status = 'ok'
       and reading.account_session = 'signed_in' and reading.checked_at > clock_timestamp() - interval '3 days'
     cross join lateral jsonb_array_elements(case when jsonb_typeof(reading.offers) = 'array' then reading.offers else '[]'::jsonb end) offer
     where nullif(offer.value ->> 'sku', '') is not null and (jsonb_typeof(offer.value -> 'inStock') = 'boolean' or jsonb_typeof(offer.value -> 'quantity') = 'number')
     order by reading.supplier_id, offer.value ->> 'sku', reading.checked_at desc
  ), known as (
    select goods.product_id, goods.supplier_id, goods.bought_on,$now$,
  $before$  ), known as (
    select goods.product_id, goods.supplier_id, goods.bought_on,$before$)));
comment on column public.stock_need_products.theirs is 'Cuántas dice su archivo que le quedan, y theirs_on, de cuándo es el archivo.';

commit;
