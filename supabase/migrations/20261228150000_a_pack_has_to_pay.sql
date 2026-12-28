-- Un paquete entra si, en promedio, sus unidades pagan.
--
-- Lo que falta se completaba hasta el paquete: doce adaptadores, de a diez, son
-- veinte, y los ocho de más demoran meses en venderse. La regla de siempre vale
-- también aquí, por paquete y no por unidad: entra mientras lo que deja por la
-- probabilidad de vender cada una, promediado, llegue al mismo 0,05. Si algo hace
-- falta se propone al menos uno; el mínimo que puso una persona se completa.
--
-- Sin el precio de hoy no se sabe de a cuántas viene, y nada cambia.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

do $patch$
declare
  v_source text := pg_get_functiondef('public.stock_needs_now_internal(uuid)'::regprocedure);
  v_edit text[];
begin
  foreach v_edit slice 1 in array array[
    ['count(*) filter (where value >= 0.05) as units',
     'count(*) filter (where paid >= 0.05 and filled = size) as units'],
    [E'          from unnest(case when p.enabled and not p.by_eye and p.rhythm <> ''order'' and p.ratio > 0 then\n',
     E'          -- De a paquetes: el valor de cada uno es el promedio de sus unidades.\n'
     '          from (select prob.k, box.size, prob.tail*p.ratio::float8 as value,\n'
     '                       avg(prob.tail*p.ratio::float8) over pack as paid, count(*) over pack as filled\n'
     '                  from (select greatest(case when p.buy #>> ''{ali,state}'' = ''ok'' then (p.buy #>> ''{ali,units}'')::integer end, 1) as size) box\n'
     '                  cross join unnest(case when p.enabled and not p.by_eye and p.rhythm <> ''order'' and p.ratio > 0 then\n'],
    [E'with ordinality as prob(tail,k)\n          cross join lateral (select prob.tail*p.ratio::float8 as value) unit\n',
     E'with ordinality as prob(tail,k)\n                window pack as (partition by (prob.k-1)/box.size)) unit\n'],
    ['when f.reach >= 0.10 or f.floor_units > 0 then greatest(f.floor_units, f.units) else 0 end',
     'when f.reach >= 0.10 or f.floor_units > 0 then greatest(f.floor_units, f.units, 1) else 0 end']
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
