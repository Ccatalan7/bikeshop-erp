-- Elegir una marca mejor no saca la pieza del carro.
--
-- Cuánto deja una pieza se mira con lo más barato que calza hoy, y cuál conviene se decide después. Con el comprador
-- encendido se miraba con la marca elegida y el precio de venta de la económica: un motor integrado de mejor marca daba cero
-- de ganancia, se iba del carro, y con él el cupón grande que el plan ya había contado.
begin;
set local lock_timeout = '4s';

create function pg_temp.patch_function(p_function regprocedure, p_pairs jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  pair jsonb;
begin
  for pair in select value from jsonb_array_elements(p_pairs) loop
    if (length(v_source) - length(replace(v_source, pair ->> 0, ''))) / nullif(length(pair ->> 0), 0) is distinct from 1 then
      raise exception 'No está una sola vez en %: %', p_function, left(pair ->> 0, 120);
    end if;
    v_source := replace(v_source, pair ->> 0, pair ->> 1);
  end loop;
  execute v_source;
end $$;

-- Cada opción elegida lleva también lo que cuesta la más barata que calza.
select pg_temp.patch_function('public.aliexpress_offers_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  ), current_plan as materialized ($old$,
$new$  ), cheapest as materialized (
    select o.need_key, min(o.unit_cost) as least from options o where o.trusted group by o.need_key
  ), current_plan as materialized ($new$),
  jsonb_build_array(
$old$                       'state', 'ok', 'why', best.why, 'paid',$old$,
$new$                       'state', 'ok', 'least', (select cheapest.least from cheapest where cheapest.need_key = chosen.need_key), 'why', best.why, 'paid',$new$),
  jsonb_build_array(
$old$                jsonb_build_object('counts',true,'fits',true,'brand',best.said -> 'brand','why',best.why))$old$,
$new$                jsonb_build_object('counts',true,'fits',true,'brand',best.said -> 'brand','why',best.why,
                                   'least', (select cheapest.least from cheapest where cheapest.need_key = member.need_key)))$new$)));

select pg_temp.patch_function('public.stock_need_position_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$(select coalesce(public.aliexpress_found_cost_internal(costs.ali), costs.cost) as cost) paid$old$,
$new$(select least(coalesce(public.aliexpress_found_cost_internal(costs.ali), costs.cost),
                                   coalesce(costs.ali ->> 'least', costs.ali #>> '{other,least}')::numeric) as cost) paid$new$)));

commit;
