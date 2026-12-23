-- «Tengo $60.000»: en «Ajustar presupuesto», hasta dónde alcanza (2026-12-22, R-179).
--
-- Contrato: BIKE_WORKSHOP_MASTER_SCHEMA.md §7.6. El asistente ya lo contestaba
-- (`job_quote_kinds_v1`); la hoja no. Cada línea dice ahora en qué lugar entra (`place`), y la
-- pantalla va sumando hasta el tope: es la misma cuenta, sin otra ida a la base por cada cifra que
-- se escribe. El orden tiene un solo dueño, `quote_work_order_internal`.
--
-- Mismo interruptor: `company_settings` `quote_kinds` = `on`. Ver
-- supabase/tests/three_quotes_from_one_diagnosis.sql.
begin;
set local lock_timeout = '5s';

-- Cuando no alcanza para todo: primero lo que pidió y lo que no espera; de eso, lo peligroso; y a
-- igualdad, lo que gasta otra pieza si se deja.
create function public.quote_work_order_internal(p_asked boolean, p_need text, p_safety boolean, p_part text)
returns integer[] language sql immutable set search_path = pg_catalog, pg_temp as $$
  select array[case when p_asked or p_need = 'vital' then 0 else 1 end, array_position(array['vital', 'soon', 'later'], p_need), case when p_safety then 0 else 1 end,
    coalesce(array_position(array['brakes', 'headset', 'tires', 'chain', 'sprockets', 'hubs', 'bottom_bracket', 'truing', 'shifting', 'suspension', 'chainrings', 'cleaning'], p_part), 99)]
$$;
revoke all on function public.quote_work_order_internal(boolean, text, boolean, text) from public, anon, authenticated, service_role;

do $patch$
declare
  change record;
  source text;
begin
  for change in select * from (values
    ('public.job_quote_kinds_internal(uuid,uuid,numeric)', $a$row_number() over (order by not (x.asked or x.need = 'vital'), array_position(array['vital', 'soon', 'later'], x.need), not x.safety,
                     -- Primero lo que gasta otra pieza si se deja.
                     array_position(array['brakes', 'headset', 'tires', 'chain', 'sprockets', 'hubs', 'bottom_bracket', 'truing', 'shifting', 'suspension', 'chainrings', 'cleaning'], x.part) nulls last, x.ord) as n$a$,
     $b$row_number() over (order by public.quote_work_order_internal(x.asked, x.need, x.safety, x.part), x.ord) as n$b$),
    ('public.job_quote_adjust_v1(uuid,uuid,jsonb)', $a$jsonb_strip_nulls(jsonb_build_object('kind', needs.kind))$a$, $b$jsonb_strip_nulls(jsonb_build_object('kind', needs.kind, 'place', needs.place))$b$),
    ('public.job_quote_adjust_v1(uuid,uuid,jsonb)', $a$select works.item_id, case when works.asked$a$,
     $b$select works.item_id, row_number() over (order by public.quote_work_order_internal(works.asked, works.need, works.safety, works.part), works.ord) as place, case when works.asked$b$)
  ) as changes(fn, anchor, replacement) loop
    source := pg_get_functiondef(change.fn::regprocedure);
    if cardinality(string_to_array(source, change.anchor)) <> 2 then
      raise exception 'Revisar la definición actual de %', change.fn;
    end if;
    execute replace(source, change.anchor, change.replacement);
  end loop;
end
$patch$;

notify pgrst, 'reload schema';
commit;
