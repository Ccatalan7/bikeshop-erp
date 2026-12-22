-- Una función nunca se queda sin modelo cuando el suyo se retira.
--
-- El vigilante no vuelve a probar un modelo que no pasó. Está bien mientras el
-- que se usa siga; pero si ése se retiraba y los nuevos habían sido
-- descartados, no quedaba ninguno que poner y la función se apagaba ese día.
-- Desde el 2026-12-22 las respuestas fuera de horario están en ese caso: Opus
-- 5.6 no pasó y siguen con Opus 5.5.
--
-- Recuperación: el cuerpo anterior está en 20261222070000.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- El modelo nuevo de cada función. Uno que no pasó su examen no se vuelve a
-- probar, salvo que el que se usa esté por apagarse o ya no conteste: ahí el
-- último que no pasó es mejor que ninguno. Sin esto, una función que descartó
-- a los nuevos se quedaba sin modelo el día que se retiraba el suyo.
create or replace function public.claude_model_candidates_internal()
returns table (route text, model text, candidate text, priced boolean, listed boolean, retires_at timestamptz)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with catalog as (
    select item.id, item.line, item.lifecycle, item.created_at, item.retires_at
      from public.claude_model_watch watch
      cross join lateral jsonb_to_recordset(watch.catalog)
        as item (id text, line text, lifecycle text, created_at timestamptz, retires_at timestamptz)
     where watch.singleton
  ), used as (
    select route.route, route.model, route.line, route.rejected, own.id is not null as listed, own.created_at, own.retires_at,
           coalesce(own.retires_at < statement_timestamp() + interval '7 days',
                    own.id is null and public.claude_model_is_failing_internal(route.route, route.model, statement_timestamp() - interval '1 day') is not null,
                    false) as leaving
      from public.claude_model_routes route
      left join catalog own on own.id = route.model
     where route.follows is null
  )
  select used.route, used.model, newer.id,
         exists (select 1 from public.claude_model_prices known where known.model = newer.id),
         used.listed, used.retires_at
    from used
    left join lateral (
      select offered.id
        from catalog offered
        cross join lateral (select exists (select 1 from jsonb_array_elements(used.rejected) bad where bad.value ->> 'model' = offered.id) as failed) past
       where offered.line = used.line and offered.lifecycle = 'active' and offered.id <> used.model
         and (not used.listed or offered.created_at > used.created_at)
         and (used.leaving or not past.failed)
       order by past.failed, offered.created_at desc limit 1) newer on true;
$$;

commit;
