-- El asistente lee por qué no se pide algo que se vendió mucho en una fecha (2026-12-20).
--
-- Le preguntaron por las luces después de Lo Vásquez. Leía el ritmo sin el evento, pero
-- nada le decía que había ventas apartadas ni que el stock estaba repartido en varios
-- modelos: miró uno solo, lo vio justo y recomendó comprar lo que sobraba.
begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_def text := pg_get_functiondef('public.assistant_list_stock_needs_v1(text, text, integer)'::regprocedure);
  v_have constant text := $a$when r.have <= 0 then 'no queda' when r.have = 1 then 'queda 1' else 'quedan ' || r.have end,$a$;
  v_rate constant text := $a$case when r.per_month > 0 then 'se van ' || replace(trim_scale(round(r.per_month, 2))::text, '.', ',') || ' al mes' end,$a$;
  v_new_have constant text := $b$when r.have <= 0 then 'no queda' when r.have = 1 then 'queda 1' else 'quedan ' || r.have || coalesce((
                    select ' entre ' || count(*) || ' modelos' from public.stock_need_products m
                      join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                     where m.tenant_id = v_tenant and m.need_key = r.need_key
                       and coalesce(p.stock_quantity, p.inventory_qty, 0) > 0 having count(*) > 1), '') end,$b$;
  v_new_rate constant text := $b$(select case
                       when r.per_month > 0 then 'se van ' || replace(trim_scale(round(r.per_month, 2))::text, '.', ',') || ' al mes'
                         || case when e.names is not null and s.raw_weekly_mean > s.weekly_mean * 1.2
                                 then ' (' || replace(trim_scale(round(s.raw_weekly_mean * 4.345, 2))::text, '.', ',') || ' contando ' || e.names || ')' else '' end
                       when e.names is not null then 'sólo se vende en ' || e.names end
                  from public.stock_needs s
                  cross join lateral (
                    select string_agg(distinct w->>'event', ', ') as names from jsonb_array_elements(s.week_history) w
                     where v_forecast and w ? 'event' and (w->>'units')::numeric > 0) e
                 where s.tenant_id = v_tenant and s.need_key = r.need_key),$b$;
begin
  -- Aplicada de nuevo, no hay nada que cambiar.
  if position(v_new_rate in v_def) > 0 then return; end if;
  if position(v_have in v_def) = 0 or position(v_rate in v_def) = 0 then
    raise exception 'assistant_list_stock_needs_v1 no tiene el texto esperado';
  end if;
  execute replace(replace(v_def, v_have, v_new_have), v_rate, v_new_rate);
end;
$patch$;

commit;
