-- Vuelve atrás 20261231239000: la búsqueda en AliExpress deja de mirar lo gastado. `ai_usage_events.task` se queda: desde su versión 5,
-- `aliexpress-search` la escribe, y sin ella su gasto no se anotaría.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.aliexpress_search_list_internal(uuid)', jsonb_build_array(
  jsonb_build_array($now$       order by place
       limit 6) thing
   -- Lo que cabe hoy; lo que un cliente pidió cotizar va igual.
   where thing.asked or thing.place <= (select public.aliexpress_search_room_internal(p_tenant_id))$now$, $before$       order by things.asked desc, done.searched_at is not null, product.cost * things.units desc
       limit 6) thing$before$),
  jsonb_build_array($now$      select things.asked, row_number() over (order by things.asked desc, done.searched_at is not null, product.cost * things.units desc) as place,
             jsonb_strip_nulls($now$, $before$      select things.asked, done.searched_at, product.cost * things.units as stake, jsonb_strip_nulls($before$),
  jsonb_build_array($now$jsonb_agg(thing.data order by thing.place)$now$,
  $before$jsonb_agg(thing.data order by thing.asked desc, thing.searched_at is not null, thing.stake desc)$before$)));

drop function public.aliexpress_search_room_internal(uuid);

commit;
