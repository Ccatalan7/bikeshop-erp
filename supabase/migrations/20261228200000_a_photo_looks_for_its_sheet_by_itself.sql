-- La ficha de fábrica de una bici fotografiada la busca el servidor, sin que nadie la pida.
--
-- Leer una foto son dos pasos y el segundo lo pedía el celular al recibir el primero. El
-- 2026-12-28, con la tercera bici real, la persona sacó las fotos y guardó el teléfono: lo
-- que se veía en la foto llegó al computador, porque eso termina solo, y la ficha nunca se
-- buscó. Ahora `bike-intake-read` sigue con la búsqueda al terminar de ver.
--
-- Las apps que la piden igual reciben «sigue» (`already_searching`) y la recogen del juego,
-- como hacían con una búsqueda larga. `searching_since` es el apartado: si la función muere a
-- la mitad, a los dos minutos y medio se puede buscar de nuevo.
--
-- Ver supabase/tests/bike_photo_sets.sql y bike-photo-intake-contract.md.
begin;
set local lock_timeout = '5s';

alter table public.bike_photo_sets add column searching_since timestamptz;
comment on column public.bike_photo_sets.searching_since is
  'Desde cuándo se está buscando su ficha de fábrica. Nulo si nadie la busca.';

create or replace function public.bike_photo_read_begin_v1(p_tenant_id uuid, p_set_id uuid, p_stage text)
returns text language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_photo_read_service_only' using errcode = '42501';
  end if;
  if public.bike_camera_mode_internal(p_tenant_id) = 'off' then
    return 'off';
  end if;
  if (select coalesce(sum(s.read_calls), 0) from public.bike_photo_sets s
       where s.tenant_id = p_tenant_id and s.created_at > clock_timestamp() - interval '1 day') >= 150 then
    return 'too_many_readings';
  end if;
  update public.bike_photo_sets s
     set read_calls = s.read_calls + 1, reading_error = null,
         searching_since = case when p_stage = 'lookup' then clock_timestamp() else s.searching_since end
   where s.id = p_set_id and s.tenant_id = p_tenant_id and s.read_calls < 8
     and (p_stage <> 'lookup' or s.searching_since is null
          or s.searching_since < clock_timestamp() - interval '150 seconds');
  return case when found then null
              when exists (select from public.bike_photo_sets s
                            where s.id = p_set_id and s.tenant_id = p_tenant_id and s.read_calls < 8)
                then 'already_searching'
              else 'too_many_readings' end;
end
$$;

create or replace function public.bike_photo_read_finish_v1(
  p_tenant_id uuid, p_set_id uuid, p_stage text, p_files text[], p_reading jsonb, p_error text)
returns boolean language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_photo_read_service_only' using errcode = '42501';
  end if;
  update public.bike_photo_sets s
     set reading = case when p_error is null then p_reading else s.reading end,
         reading_error = left(p_error, 80),
         searching_since = case when p_stage = 'lookup' then null else s.searching_since end,
         reading_status = case when not (s.files <@ p_files) then 'pending'
                               when p_error is not null then 'failed'
                               when p_stage = 'see' and p_reading ->> 'clear' = 'true' then 'seen'
                               else 'done' end
   where s.id = p_set_id and s.tenant_id = p_tenant_id
     and not (s.reading_status = 'done' and (p_stage = 'see' or p_error is not null));
  return found;
end
$$;

commit;
