-- Vuelta atrás de 20261219061000_assistant_inventory_list_cards.sql.
-- El formato anterior no puede representar una lista parcial con ids. Si ya
-- se guardó alguna, aborta sin cambiar el historial ni dejar inválido su CHECK.
begin;
set local lock_timeout = '5s';
lock table public.assistant_messages in share mode;

do $cards$
declare
  definition text := pg_get_functiondef('public.assistant_cards_valid_v1(jsonb)'::regprocedure);
  before_sql text := $from$      -- Una lista parcial antigua podía no traer ids. En las demás, aunque
      -- haya más resultados, se verifican todos los ids de esta página.
      if not (v_list_has_more and v_list_ref -> 'entityIds' = 'null'::jsonb) then
        if jsonb_typeof(v_list_ref -> 'entityIds') <> 'array' then return false; end if;
        if jsonb_array_length(v_list_ref -> 'entityIds') <> v_list_result_count
          then return false; end if;$from$;
  after_sql text := $to$      if v_list_has_more then
        if v_list_ref -> 'entityIds' <> 'null'::jsonb then return false; end if;
      else
        if jsonb_typeof(v_list_ref -> 'entityIds') <> 'array'
           or jsonb_array_length(v_list_ref -> 'entityIds') <> v_list_result_count
          then return false; end if;$to$;
begin
  if length(definition) - length(replace(definition, before_sql, '')) = length(before_sql) then
    execute replace(definition, before_sql, after_sql);
  elsif strpos(definition, before_sql) > 0 or strpos(definition, after_sql) = 0 then
    raise exception 'Cambió assistant_cards_valid_v1, revisar el contrato de listas';
  end if;
  if exists (
    select 1 from public.assistant_messages
     where cards <> '[]'::jsonb and not public.assistant_cards_valid_v1(cards)
  ) then
    raise exception 'El historial ya usa el formato nuevo, se conserva el validador compatible';
  end if;
end;
$cards$;

commit;
