-- Cada comprobación devuelve 1 o corta por división por cero. Sólo lectura.
with sample as (
  select '{
    "kind":"inventory", "title":"Los primeros 2", "destination":"inventory_products", "chips":[],
    "listRef":{"kind":"inventory","query":"pedal","availability":"any",
      "hasMore":true,"autoOpen":false,"resultCount":2,
      "entityIds":["a6100000-0000-4000-8000-000000000001","a6100000-0000-4000-8000-000000000002"]}
  }'::jsonb as card
)
select
  1 / public.assistant_cards_valid_v1(jsonb_build_array(card))::integer as pagina_con_ids,
  1 / public.assistant_cards_valid_v1(jsonb_build_array(
    jsonb_set(card, '{listRef,entityIds}', 'null'::jsonb)))::integer as pagina_antigua,
  1 / (not public.assistant_cards_valid_v1(jsonb_build_array(
    jsonb_set(card, '{listRef,hasMore}', 'false'::jsonb)
      #- '{listRef,entityIds,1}')))::integer as rechaza_completa_inconsistente,
  1 / (not public.assistant_cards_valid_v1(jsonb_build_array(
    jsonb_set(card, '{listRef,entityIds,1}', card #> '{listRef,entityIds,0}'))))::integer
    as rechaza_duplicados
from sample;
