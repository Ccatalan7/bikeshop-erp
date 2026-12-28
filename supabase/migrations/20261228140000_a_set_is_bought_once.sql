-- Un juego se compra una vez.
--
-- El freno hidráulico, el caliper y otros se compran en juego: una sola opción
-- con el delantero y el trasero. Con el precio de hoy cada lado paga el juego
-- entero, porque medio juego no se vende, y si faltaban los dos se contaban dos.
-- Ahora lo pide el lado al que más le falta; el otro viene adentro.
--
-- Y cuando el juego hoy no se puede comprar, lo que se muestra es lo que costó
-- entero la última vez, no la mitad.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

create or replace function public.stock_need_order_cost_internal(p_buy jsonb, p_units numeric)
returns numeric language sql immutable
set search_path = pg_catalog as $$
  select case
    when coalesce(p_units, 0) <= 0 then 0
    when p_buy #>> '{ali,state}' = 'ok'
      then ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,pack_cost}')::numeric + (p_buy #>> '{ali,shipping_cost}')::numeric
    else p_units * coalesce((p_buy ->> 'cost')::numeric, 0) / coalesce((p_buy #>> '{ali,share}')::numeric, 1) end
$$;

do $patch$
declare
  v_source text := pg_get_functiondef('public.stock_needs_now_internal(uuid)'::regprocedure);
  v_edit text[];
begin
  foreach v_edit slice 1 in array array[
    [E'  )\n  select f.need_key, f.label, f.family,',
     E'  ), rows(need_key, label, family, by_eye, rhythm, chosen, min_units, note, per_month, used_year, last_used_on, have, negatives,\n'
     '          on_site, coming, seen, seen_at, months, state, suggest, topup, buy, worth) as (\n'
     '  select f.need_key, f.label, f.family,'],
    [E'         f.buy, f.worth\n    from facts f\n',
     E'         f.buy, f.worth\n    from facts f\n'
     '  ), sides as (\n'
     '    -- De un juego delantero y trasero lo pide el lado al que más le falta:\n'
     '    -- el otro viene adentro.\n'
     '    select r.*, case when r.buy #>> ''{ali,share}'' is not null and r.buy #>> ''{ali,state}'' = ''ok'' and greatest(r.suggest, r.topup) > 0\n'
     '                     then row_number() over (partition by r.buy #>> ''{ali,item_id}'', r.buy #>> ''{ali,sku_id}'', r.buy #>> ''{ali,share}'' is not null\n'
     '                                             order by (r.suggest > 0) desc, greatest(r.suggest, r.topup) desc, r.worth desc nulls last, r.need_key) end as side\n'
     '      from rows r\n'
     '  )\n'
     '  select s.need_key, s.label, s.family, s.by_eye, s.rhythm, s.chosen, s.min_units, s.note, s.per_month, s.used_year, s.last_used_on, s.have,\n'
     '         s.negatives, s.on_site, s.coming, s.seen, s.seen_at, s.months, s.state,\n'
     '         case when s.side > 1 then 0 else s.suggest end, case when s.side > 1 then 0 else s.topup end, s.buy, s.worth\n'
     '    from sides s\n']
  ] loop
    if cardinality(string_to_array(v_source, v_edit[1])) <> 2 then
      raise exception 'Revisar lo que falta pedir: %', left(v_edit[1], 60);
    end if;
    v_source := replace(v_source, v_edit[1], v_edit[2]);
  end loop;
  execute v_source;
end
$patch$;

commit;
