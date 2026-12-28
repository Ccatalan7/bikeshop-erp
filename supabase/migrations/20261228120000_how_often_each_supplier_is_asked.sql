-- Cada cuánto se le compra a cada proveedor, medido y no supuesto.
--
-- «Cuánto pedir» cubre el tiempo hasta la compra siguiente más la demora, y sin
-- que nadie lo decidiera suponía 14 y 7 días para todos. A los proveedores del
-- taller se les compra cada 33 a 64 días: lo propuesto alcanzaba para tres
-- semanas y la compra siguiente llegaba a las siete. Repetido un año de ventas
-- reales con ese ritmo, se dejaba ir un quinto del margen.
--
-- Desde aquí:
--   * el intervalo y la demora salen de las últimas compras de cada proveedor.
--     Lo que decide una persona sigue mandando;
--   * qué pedir y cuánto mira hasta la compra siguiente; el orden mira cerca,
--     dos semanas más la demora. Con un plazo largo para las dos cosas, lo
--     agotado competiría de igual a igual con lo que falta recién en un mes.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- La mitad de las últimas seis compras, entre dos semanas y cuarenta y cinco
-- días: más allá se para plata sin salvar casi ninguna venta. Dos facturas de
-- la misma semana son un solo pedido. Con menos de tres datos no se dice nada.
create function public.stock_supplier_rhythm_internal(p_tenant_id uuid)
returns table(supplier_id uuid, every_days integer, lead_days integer)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  with bought as (
    select i.id, i.supplier_id, (i.date at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day
      from public.purchase_invoices i
     where i.tenant_id = p_tenant_id and i.supplier_id is not null and i.status in ('confirmed', 'received', 'paid')
       and i.date > clock_timestamp() - interval '15 months'
  ), gaps as (
    select d.supplier_id, d.day, d.day - lag(d.day) over (partition by d.supplier_id order by d.day) as days
      from (select distinct bought.supplier_id, bought.day from bought) d
  ), every as (
    select g.supplier_id, percentile_cont(0.5) within group (order by g.days) as days
      from (select gaps.supplier_id, gaps.days, row_number() over (partition by gaps.supplier_id order by gaps.day desc) as turn
              from gaps where gaps.days > 6) g
     where g.turn <= 6 group by g.supplier_id having count(*) >= 3
  ), arrived as (
    select b.supplier_id, (min(r.received_at) at time zone public.workshop_time_zone_internal(p_tenant_id))::date - b.day as days,
           row_number() over (partition by b.supplier_id order by b.day desc) as turn
      from bought b
      join public.purchase_receipts r on r.tenant_id = p_tenant_id and r.purchase_invoice_id = b.id and r.status = 'posted'
     group by b.id, b.supplier_id, b.day
  ), lead as (
    select a.supplier_id, percentile_cont(0.5) within group (order by a.days) as days
      from arrived a where a.turn <= 6 group by a.supplier_id having count(*) >= 3
  )
  select coalesce(every.supplier_id, lead.supplier_id),
         least(greatest(round(every.days), 14), 45)::integer,
         -- La factura es de uno o dos días después del pedido.
         least(greatest(round(lead.days), 7), 45)::integer
    from every full join lead on lead.supplier_id = every.supplier_id
$$;

create function public.patch_function_internal(p_function regprocedure, p_edits jsonb)
returns void language plpgsql
set search_path = pg_catalog, pg_temp as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if cardinality(string_to_array(v_source, v_edit ->> 'old')) <> 2 then
      raise exception 'Revisar %: %', p_function, left(v_edit ->> 'old', 80);
    end if;
    v_source := replace(v_source, v_edit ->> 'old', v_edit ->> 'new');
  end loop;
  execute v_source;
end
$$;

select public.patch_function_internal('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_object('old', E'  ), offers as materialized (\n', 'new',
    E'  ), rhythm as materialized (\n    select r.* from public.stock_supplier_rhythm_internal(p_tenant_id) r\n  ), offers as materialized (\n'),
  jsonb_build_object('old', 'coalesce(c.every_days, 14) as every_days, coalesce(c.lead_days, 7) as lead_days',
    'new', 'coalesce(c.every_days, rhythm.every_days, 30) as every_days, coalesce(c.lead_days, rhythm.lead_days, 7) as lead_days'),
  jsonb_build_object('old', E'c.supplier_id = (buying.buy->>''supplier_id'')::uuid\n',
    'new', E'c.supplier_id = (buying.buy->>''supplier_id'')::uuid\n      left join rhythm on rhythm.supplier_id = (buying.buy->>''supplier_id'')::uuid\n')));

select public.patch_function_internal('public.stock_needs_now_internal(uuid)', jsonb_build_array(
  jsonb_build_object('old', E'  -- La prioridad depende de la primera unidad, la cantidad de la última\n  -- que cruza el umbral. El límite de 60 es del pronóstico ordinario.\n',
    'new', E'  -- Qué pedir y cuánto se mira hasta la compra siguiente. La prioridad\n'
           '  -- (worth) es de la primera unidad mirando sólo dos semanas más la\n'
           '  -- demora: primero lo que se pierde antes. El límite de 60 es del\n'
           '  -- pronóstico ordinario.\n'),
  jsonb_build_object('old', '(p.every_days+p.lead_days)/7.0 as horizon',
    'new', '(p.every_days+p.lead_days)/7.0 as horizon, (least(p.every_days,14)+p.lead_days)/7.0 as near'),
  jsonb_build_object('old', 'select max(value) filter (where k = 1)::numeric as worth, count(*) filter (where value >= 0.05) as units',
    'new', E'select case when p.enabled and not p.by_eye and p.rhythm <> ''order'' and p.ratio > 0 then\n'
           '                 ((public.stock_demand_tails_internal((p.m*p.near)::float8, (p.v*p.near)::float8, floor(p.pos)::int, 1))[1]*p.ratio::float8)::numeric end as worth,\n'
           '               max(value) filter (where k = 1) as reach, count(*) filter (where value >= 0.05) as units'),
  jsonb_build_object('old', 'coalesce(score.worth, 0) end as worth, score.units',
    'new', 'coalesce(score.worth, 0) end as worth, coalesce(score.reach, 0) as reach, score.units'),
  jsonb_build_object('old', 'when f.worth >= 0.10 or f.floor_units > 0',
    'new', 'when f.reach >= 0.10 or f.floor_units > 0'),
  jsonb_build_object('old', 'and f.worth < 0.10 and f.floor_units = 0',
    'new', 'and f.reach < 0.10 and f.floor_units = 0')));

drop function public.patch_function_internal(regprocedure, jsonb);

-- Los 30 y 14 de AliExpress los puso la instalación, no una persona.
delete from public.stock_supplier_cycles where decided_by is null;

comment on table public.stock_supplier_cycles is
  'Cada cuántos días se le pide a un proveedor (every_days) y cuántos demora en llegar (lead_days), dicho por una persona. Sin fila manda lo medido en sus últimas compras (stock_supplier_rhythm_internal) y, sin compras suficientes, 30 y 7.';

revoke all on function public.stock_supplier_rhythm_internal(uuid) from public, anon, authenticated, service_role;

commit;
