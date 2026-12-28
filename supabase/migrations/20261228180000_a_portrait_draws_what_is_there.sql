-- La imagen de catálogo dibuja las piezas que la bici trae, y ninguna otra.
--
-- La primera bici que el taller ingresó con foto (2026-12-28), una fija sin frenos, salió
-- con un freno delantero completo. El pedido ya decía «nunca agregues una pieza que la foto
-- no muestra»: quien dibuja completa lo que una bici suele traer. Ahora `bike-portrait`
-- anota antes, con Claude, cómo es cada pieza y cuáles no trae.
--
-- · El boleto dice de qué taller es (para anotar lo que se gasta) y qué acercamientos hay.
-- · Una imagen se puede hacer de nuevo con la misma foto (`redraw_bike_portrait_internal`):
--   la bici ya puede no estar en el taller. Va en otra dirección, porque la anterior quedó
--   guardada en los teléfonos que la vieron, y la reemplaza cuando llega.
--
-- Ver supabase/tests/bike_portraits.sql y bike-photo-intake-contract.md.
begin;
set local lock_timeout = '5s';

alter table public.bike_photo_sets add column portrait_take smallint not null default 1;
comment on column public.bike_photo_sets.portrait_take is
  'Qué vez se dibuja con esta foto. Desde la segunda va en la dirección de la imagen.';

create or replace function public.bike_portrait_path_internal(p_set public.bike_photo_sets)
returns text language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  select p_set.tenant_id || '/' || coalesce(p_set.bike_id, p_set.draft_bike_id) || '/portrait-' || p_set.id
    || case when p_set.portrait_take > 1 then '-' || p_set.portrait_take else '' end || '.jpg'
$$;

create or replace function public.redeem_bike_portrait_v1(p_set_id uuid, p_token text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  mine public.bike_photo_sets%rowtype;
  shelf text;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_portrait_service_only' using errcode = '42501';
  end if;
  update public.bike_photo_sets s set portrait_token_hash = null
   where s.id = p_set_id and s.portrait_status = 'making' and s.portrait_lease_until > clock_timestamp()
     and s.portrait_token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning s.* into mine;
  if not found then
    return null;
  end if;
  shelf := mine.tenant_id || '/bike-intake/' || mine.id || '/';
  return jsonb_build_object(
    'attempt', mine.portrait_attempts,
    'tenant', mine.tenant_id,
    'photo', shelf || 'full.jpg',
    -- Para mirar pieza por pieza lo que se va a dibujar.
    'closeUps', (select coalesce(jsonb_agg(shelf || f || '.jpg' order by f), '[]'::jsonb)
                   from unnest(mine.files) f where f <> 'full'),
    'path', public.bike_portrait_path_internal(mine),
    -- Para que las letras salgan bien escritas: sólo lo que se leyó sin duda en la foto.
    'facts', (select coalesce(jsonb_object_agg(f.key, f.value ->> 'value'), '{}'::jsonb)
                from jsonb_each(coalesce(mine.reading -> 'facts', '{}'::jsonb)) f
               where f.key in ('brand', 'model', 'color', 'fork', 'rear_derailleur', 'crankset', 'tires')
                 and f.value ->> 'confidence' = 'high'));
end
$$;

create function public.redraw_bike_portrait_internal(p_set_id uuid)
returns boolean language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  update public.bike_photo_sets s
     set portrait_take = s.portrait_take + 1, portrait_status = 'queued', portrait_attempts = 0,
         portrait_error = null, portrait_next_at = clock_timestamp()
   where s.id = p_set_id and s.portrait_status in ('done', 'failed') and s.reading ->> 'clear' = 'true';
  if not found then
    return false;
  end if;
  return public.dispatch_bike_portraits(p_set_id) > 0;
end
$$;
revoke all on function public.redraw_bike_portrait_internal(uuid) from public, anon, authenticated, service_role;

commit;
