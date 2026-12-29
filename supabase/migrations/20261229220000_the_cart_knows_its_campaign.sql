-- El carro muestra la campaña que ya está contada en su total, y ninguna otra: con las fechas
-- de una lejana daría un «sin cupón» que no corresponde. Hasta aquí las tres semanas estaban
-- escritas sólo dentro de la cuenta del descuento. Desde ahora las dice una función, y la leen
-- la cuenta y la pantalla.

create function public.aliexpress_sale_counted_internal(p_day date)
returns setof public.aliexpress_sales
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select s.* from public.aliexpress_sale_internal(p_day) s where s.starts_on <= p_day + 21
$function$;
revoke all on function public.aliexpress_sale_counted_internal(date) from public, anon, authenticated, service_role;

create function public.patch_function_internal(p_function regprocedure, p_from text, p_to text)
returns void language plpgsql
set search_path to 'pg_catalog', 'public'
as $function$
declare v_def text := pg_get_functiondef(p_function);
begin
  if array_length(string_to_array(v_def, p_from), 1) is distinct from 2 then
    raise exception 'Revisar %: cambió lo que se iba a reemplazar', p_function;
  end if;
  execute replace(v_def, p_from, p_to);
end
$function$;

select public.patch_function_internal('public.aliexpress_discount_internal(uuid)',
$a$(select sale.off from public.aliexpress_sale_internal(shop.today) sale
                                                  where sale.starts_on <= shop.today + 21)$a$,
$b$(select sale.off from public.aliexpress_sale_counted_internal(shop.today) sale)$b$);

select public.patch_function_internal('public.aliexpress_connection_v1()',
$a$    'sale', public.aliexpress_sale_json_internal((clock_timestamp() at time zone public.workshop_time_zone_internal(v_tenant_id))::date),$a$,
$b$    'sale', (select public.aliexpress_sale_json_internal(shop.today)
               from (select (clock_timestamp() at time zone public.workshop_time_zone_internal(v_tenant_id))::date as today) shop
              where exists (select from public.aliexpress_sale_counted_internal(shop.today))),$b$);

drop function public.patch_function_internal(regprocedure, text, text);
