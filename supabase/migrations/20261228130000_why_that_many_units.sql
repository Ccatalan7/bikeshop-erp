-- Por qué esa cantidad.
--
-- Al preguntarle por 18 cadenas, el asistente sacó bien que en 52 días se van
-- unas 15 con 9 en el estante, y no pudo decir qué es el resto. Es la reserva:
-- cada unidad de más entra mientras lo que deja por la probabilidad de venderla
-- pague tenerla parada. Se lo dice el mismo renglón, con lo que se va en ese
-- tiempo.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

do $patch$
declare
  v_source text := pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure);
  v_edit text[];
begin
  foreach v_edit slice 1 in array array[
    ['select p.need_key, p.every_days, p.lead_days',
     'select p.need_key, p.every_days, p.lead_days, round(p.m * (p.every_days + p.lead_days) / 7.0) as uses'],
    ['|| c.lead_days || '' de demora'' from cycles c',
     '|| c.lead_days || '' de demora'' || case when c.uses >= 1 and r.have + r.coming + r.on_site + r.units > c.uses
                        then '': en ese tiempo se va'' || case when c.uses = 1 then '' una'' else ''n unas '' || c.uses end
                             || '', y lo demás es reserva por si se vende más de lo normal'' else '''' end from cycles c']
  ] loop
    if cardinality(string_to_array(v_source, v_edit[1])) <> 2 then
      raise exception 'Revisar lo que lee el asistente: %', left(v_edit[1], 60);
    end if;
    v_source := replace(v_source, v_edit[1], v_edit[2]);
  end loop;
  execute v_source;
end
$patch$;

commit;
