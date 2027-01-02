-- Lo que falta medir se anota donde se ve: cada dato que falta dice su nombre en la ficha de la bici.
-- «Forma de la pastilla» son dos datos, uno por freno, cuando adelante y atrás van en la misma fila.
begin;
set local lock_timeout = '4s';

do $read$
declare
  v_source text := pg_get_functiondef('public.bike_fit_board_v1(uuid,text,jsonb,uuid[])'::regprocedure);
  v_old constant text := $old$ 'ask', f ->> 'ask',$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then raise exception 'La lectura no es la esperada'; end if;
  execute replace(v_source, v_old, $new$ 'missing_facts', case when v_open then (
               select jsonb_agg(jsonb_build_object('label', q.label, 'keys', q.keys) order by q.label) from (
                 select public.fit_fact_label_internal(m #>> '{}') as label,
                        case when m #>> '{}' not like '{side}%' then jsonb_build_array(m #>> '{}')
                             when side is null or twin then jsonb_build_array(replace(m #>> '{}', '{side}', 'front'), replace(m #>> '{}', '{side}', 'rear'))
                             else jsonb_build_array(replace(m #>> '{}', '{side}', side)) end as keys
                   from jsonb_array_elements(f -> 'missing') m) q) end,
             'ask', f ->> 'ask',$new$);
end $read$;

commit;
