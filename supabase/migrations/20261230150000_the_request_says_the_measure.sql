-- La medida que escribió el cliente también cuenta (2026-12-29).
--
-- A «Cambio de cadena 10 velocidades» el ERP le ponía ≈ $16.000, lo que cuesta la de 6 a 8,
-- que es la que más se pone; ésa se cobró a $45.000. El precio salía de la ficha de la bici y
-- de lo que se ha puesto, y si la ficha no dice cuántas velocidades tiene, daba lo mismo que
-- el pedido lo dijera.
--
--   * Lo que se ofrece es lo que pidió: las velocidades de una transmisión y el aro de una
--     rueda mandan sobre lo anotado en la bici, que puede estar cambiando.
--   * Sin un producto de esa medida no se dice ningún precio: se elige.
--   * Una cadena sin ficha se mira por su nombre, como los demás repuestos.
--
-- Viaja en lo que se busca (`search`: «cadena 10»), así que las opciones y «Buscar otro»
-- parten de la misma medida, sin tocar la app.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $patch$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if cardinality(string_to_array(v_source, v_edit ->> 0)) <> 2 then
      raise exception 'Revisar %: %', p_function, left(v_edit ->> 0, 90);
    end if;
    v_source := replace(v_source, v_edit ->> 0, v_edit ->> 1);
  end loop;
  execute v_source;
end
$patch$;

create function public.asked_measure_internal(p_key text, p_said text)
returns text
language sql immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select case
    when p_key in ('chain:chain', 'sprockets:sprockets', 'shifter:shifting', 'derailleur:shifting')
      then coalesce((regexp_match(p_said, '\m([5-9]|1[0-3]) ?-?(?:v|vel|veloc\w*|pasos|speeds?)\M'))[1],
                    (regexp_match(p_said, '\m[1-3]x([5-9]|1[0-3])\M'))[1])
    when p_key in ('tube:tubes', 'tire:tires')
      -- El punto de «27.5» ya cortó el pedido.
      then (select case size when '27' then '27.5' when '28' then '700' else size end
              from (select (regexp_match(p_said, '(?<![$\d])(12|14|16|18|20|24|26|27|28|29|700)(?!\d)'))[1] as size) one) end
$function$;
comment on function public.asked_measure_internal(text, text) is
  'La medida que dice un pedido: velocidades de la transmisión o aro de una rueda.';
revoke all on function public.asked_measure_internal(text, text) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid, text)', jsonb_build_array(
  jsonb_build_array($a$when each.key = 'pads:brakes' then 'pastilla freno' else each.search end, each.part,$a$,
                    $b$when each.key = 'pads:brakes' then 'pastilla freno'
                else concat_ws(' ', each.search, case when each.reason = 'Cambio pedido' then public.asked_measure_internal(each.key, told.said) end) end, each.part,$b$)));

select pg_temp.patch_function('public.job_part_options_internal(uuid, text, text, uuid, text, numeric, uuid, boolean)', jsonb_build_array(
  jsonb_build_array($a$  ), bike as (
    select jsonb_build_object($a$, $b$  ), told as (
    -- La medida del pedido, al final de lo que se busca: «cadena 10», «camara 26».
    select case when p_key in ('chain:chain', 'sprockets:sprockets', 'shifter:shifting', 'derailleur:shifting')
                then (regexp_match(p_search, ' (\d{1,2})$'))[1]::integer end as speeds,
           case when p_key in ('tube:tubes', 'tire:tires') then (regexp_match(p_search, ' (\d{2}(?:\.5)?|700)$'))[1] end as wheel
  ), bike as (
    select jsonb_build_object($b$),
  jsonb_build_array($a$             'speeds', coalesce((regexp_match($a$, $b$             'speeds', coalesce(told.speeds, (regexp_match($b$),
  jsonb_build_array($a$'wheel', (regexp_match(replace(bike.wheel_size, ',', '.'), '(12|16|18|20|24|26|27\.5|28|29|650|700)'))[1]) as said
      from tenant
      join public.bikes bike on$a$,
                    $b$'wheel', coalesce(told.wheel, (regexp_match(replace(bike.wheel_size, ',', '.'), '(12|16|18|20|24|26|27\.5|28|29|650|700)'))[1])) as said
      from tenant
      cross join told
      left join public.bikes bike on$b$),
  jsonb_build_array($a$    select family.name, public.fit_bike_internal(p_tenant_id, family.name, p_bike_id, case when p_side in ('front', 'rear') then p_side end, p_job_id, now()) as facts
      from family where$a$,
                    $b$    select family.name, case when family.name = 'chain' and told.speeds is not null
             then facts.of || jsonb_build_object('drive', coalesce(facts.of->'drive', '{}'::jsonb)
                    || jsonb_build_object('rear', jsonb_build_array(jsonb_build_object('c', 'declared', 's', 'request', 'v', told.speeds))))
             else facts.of end as facts
      from family cross join told
      cross join lateral (select public.fit_bike_internal(p_tenant_id, family.name, p_bike_id, case when p_side in ('front', 'rear') then p_side end, p_job_id, now()) as of) facts
     where$b$),
  jsonb_build_array($a$when exists (select from known) then (judged.answer->>'agrees')::boolean$a$,
                    $b$when exists (select from known) then coalesce((judged.answer->>'agrees')::boolean,
                  case when judged.answer is null or judged.answer->'checks' @> '[{"says": "missing", "who": "part"}]'
                       then public.job_option_fits_internal(p_key, found.name, (select bike.said from bike)) end)$b$)));

commit;
