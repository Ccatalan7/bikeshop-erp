-- La búsqueda automática en AliExpress tiene su propio tope (R-316).
--
-- Encuentra dónde está lo que falta comprar, y cada cosa cuesta entre 3 y 6 centavos de dólar en Claude. El 2026-12-30 buscó 17 de una
-- vez cuando al mes le quedaba poco, y el registro del gasto no decía qué tarea había sido: hubo que preguntar.
--
--   - `ai_usage_events.task`: qué tarea hizo la llamada. La escribe `aliexpress-search` desde su versión 5; las demás, cuando se toquen.
--   - `aliexpress_search_room_internal`: cuántas cosas caben en la vuelta que sigue. Ninguna si quedan menos de US$5 del mes, sea del tope
--     de la Consola o del crédito (`private.ai_credit_standing`, la misma cuenta que muestra el asistente). Si no, las que caben en
--     US$0,50 al día: `company_settings.aliexpress_search_daily_usd` lo cambia y `0` la deja sin buscar.
--   - Lo mira la lista de lo que se busca, que es la única puerta. Lo que no cabe queda para otro día, primero lo que nunca se buscó.
--   - Lo que un cliente pidió cotizar en la web se busca igual: hay alguien esperando.
--
-- Contrato: docs/architecture/aliexpress-connection-contract.md «Lo mismo en otra tienda».
-- Prueba: supabase/tests/the_search_has_its_own_budget.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231239000_the_search_has_its_own_budget.sql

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

alter table public.ai_usage_events
  add column if not exists task text check (task ~ '^[a-z][a-z0-9_]{2,40}$');
comment on column public.ai_usage_events.task is
  'Qué tarea del ERP hizo la llamada, como aliexpress_search. Nulo en las que todavía no lo dicen.';

create function public.aliexpress_search_room_internal(p_tenant_id uuid)
returns integer
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select case
           when least((month.facts #>> '{workspaceCap,remainingMicrousd}')::bigint, (month.facts ->> 'remainingMicrousd')::bigint) < 5000000 then 0
           -- Se vuelve a mirar antes de cada vuelta, con lo que de verdad se gastó en la anterior.
           else least(ceil(greatest(day.allowed - day.spent, 0) / 50000), 6)::integer end
    from (select private.ai_credit_standing(p_tenant_id) as facts) month
   cross join (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
   cross join lateral (
     select coalesce((select setting.value::numeric from public.company_settings setting
                       where setting.tenant_id = p_tenant_id and setting.key = 'aliexpress_search_daily_usd'
                         and setting.value ~ '^[0-9]{1,4}([.][0-9]{1,4})?$'), 0.5) * 1000000 as allowed,
            (select coalesce(sum(event.cost_microusd), 0) from public.ai_usage_events event
              where event.tenant_id = p_tenant_id and event.task = 'aliexpress_search'
                and event.created_at >= date_trunc('day', clock_timestamp() at time zone zone.name) at time zone zone.name) as spent) day
$$;
comment on function public.aliexpress_search_room_internal(uuid) is
  'Cuántas cosas se pueden buscar en AliExpress en la vuelta que sigue, de 0 a 6, según lo gastado hoy y lo que queda del mes.';

select pg_temp.patch_function('public.aliexpress_search_list_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$jsonb_agg(thing.data order by thing.asked desc, thing.searched_at is not null, thing.stake desc)$old$,
  $new$jsonb_agg(thing.data order by thing.place)$new$),
  jsonb_build_array($old$      select things.asked, done.searched_at, product.cost * things.units as stake, jsonb_strip_nulls($old$,
  $new$      select things.asked, row_number() over (order by things.asked desc, done.searched_at is not null, product.cost * things.units desc) as place,
             jsonb_strip_nulls($new$),
  jsonb_build_array($old$       order by things.asked desc, done.searched_at is not null, product.cost * things.units desc
       limit 6) thing$old$, $new$       order by place
       limit 6) thing
   -- Lo que cabe hoy; lo que un cliente pidió cotizar va igual.
   where thing.asked or thing.place <= (select public.aliexpress_search_room_internal(p_tenant_id))$new$)));

revoke all on function public.aliexpress_search_room_internal(uuid) from public, anon, authenticated, service_role;

commit;
