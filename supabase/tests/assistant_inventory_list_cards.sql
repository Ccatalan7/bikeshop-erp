-- 20261219061000. Es el mismo validador del cierre y del CHECK en mensajes.
begin;
select plan(11);

create function pg_temp.inventory_page(patch jsonb) returns jsonb
language sql immutable as $$
  select jsonb_build_object(
    'kind', 'inventory', 'destination', 'inventory_products',
    'title', 'Los primeros 2', 'chips', jsonb_build_array('Todos'),
    'listRef', '{
      "kind":"inventory", "query":"pedal", "availability":"any",
      "resultCount":2, "hasMore":true, "autoOpen":true,
      "entityIds":["a6100000-0000-4000-8000-000000000001","a6100000-0000-4000-8000-000000000002"]
    }'::jsonb || patch
  )
$$;

select ok(public.assistant_cards_valid_v1(jsonb_build_array(
  pg_temp.inventory_page('{}'),
  '{"kind":"task","title":"Revisar","destination":"tasks","chips":[]}'::jsonb
)), 'una primera página con ids no invalida las demás tarjetas al cerrar');

select is(public.assistant_cards_valid_v1(jsonb_build_array(pg_temp.inventory_page(patch))),
          expected, reason)
from (values
  ('{"hasMore":false}'::jsonb, true, 'lista completa'),
  ('{"entityIds":null}', true, 'se puede releer la lista parcial antigua'),
  ('{"entityIds":null,"hasMore":false}', false, 'una lista completa requiere ids'),
  ('{"entityIds":[],"resultCount":0,"hasMore":false}', true, 'vacía verificada'),
  ('{"resultCount":3}', false, 'el conteo es de esta página'),
  ('{"entityIds":{}}', false, 'el tipo de ids también se comprueba en una página parcial'),
  ('{"entityIds":["a6100000-0000-4000-8000-000000000001","A6100000-0000-4000-8000-000000000001"]}',
    false, 'no se repiten ids, tampoco cambiando mayúsculas'),
  ('{"entityIds":["a6100000-0000-4000-8000-000000000001","otro"]}',
    false, 'cada id debe ser un UUID válido'),
  ('{"resultCount":11}', false, 'no se eleva el límite de página'),
  ('{"spokenSubject":"pedal"}', false, 'los campos de uso interno no se guardan')
) as examples(patch, expected, reason);

select * from finish();
rollback;
