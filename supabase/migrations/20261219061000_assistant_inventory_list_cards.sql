-- Inventario envía los ids que se pueden abrir, incluso en la primera página
-- de una lista más larga. El contrato anterior hacía que al guardar la respuesta
-- se perdieran todas las tarjetas de ese turno. Conservamos el formato antiguo
-- y la validación de cantidad, UUID y unicidad de la página completa.
--
-- Prueba: supabase/tests/assistant_inventory_list_cards.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219061000_assistant_inventory_list_cards.sql
begin;
set local lock_timeout = '5s';

do $cards$
declare
  definition text := pg_get_functiondef('public.assistant_cards_valid_v1(jsonb)'::regprocedure);
  before_sql text := $from$      if v_list_has_more then
        if v_list_ref -> 'entityIds' <> 'null'::jsonb then return false; end if;
      else
        if jsonb_typeof(v_list_ref -> 'entityIds') <> 'array'
           or jsonb_array_length(v_list_ref -> 'entityIds') <> v_list_result_count
          then return false; end if;$from$;
  after_sql text := $to$      -- Una lista parcial antigua podía no traer ids. En las demás, aunque
      -- haya más resultados, se verifican todos los ids de esta página.
      if not (v_list_has_more and v_list_ref -> 'entityIds' = 'null'::jsonb) then
        if jsonb_typeof(v_list_ref -> 'entityIds') <> 'array' then return false; end if;
        if jsonb_array_length(v_list_ref -> 'entityIds') <> v_list_result_count
          then return false; end if;$to$;
begin
  if length(definition) - length(replace(definition, before_sql, '')) = length(before_sql) then
    execute replace(definition, before_sql, after_sql);
  elsif strpos(definition, before_sql) > 0 or strpos(definition, after_sql) = 0 then
    raise exception 'Cambió assistant_cards_valid_v1, revisar el contrato de listas';
  end if;
end;
$cards$;

commit;
