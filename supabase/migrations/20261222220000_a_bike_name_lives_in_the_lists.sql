-- La marca y el modelo de una bici son los de las listas del taller (dueño, 2026-12-22:
-- «¿todas estas bicicletas que yo vaya agregando van a enriquecer el catálogo?»). Una
-- bici leída en la foto con un modelo que no estaba quedaba sólo con el texto, y 280 de
-- las 590 bicis no tenían su enlace aunque su marca y su modelo sí estaban.
--
-- · Va en la base: vale para el formulario, la ficha, el celular y el asistente.
-- · Reconoce el nombre escrito distinto: mayúsculas, tildes, espacios y signos.
-- · Lo que no está se agrega. Lo que alguien borró de la lista no vuelve solo.
--
-- Además queda anotado cuándo terminó de leerse una foto: lo que se encuentra después
-- de guardar la bici se ofrece al abrirla.
--
-- Ver supabase/tests/bike_name_in_lists.sql.
begin;
set local lock_timeout = '5s';

create function public.bike_name_key_internal(p_name text)
returns text language sql immutable parallel safe set search_path = pg_catalog, public, pg_temp as $$
  select regexp_replace(public.search_text_fold(p_name), '[^a-z0-9]+', '', 'g')
$$;

create function public.bike_name_in_lists_internal()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if new.tenant_id is null then
    return new;
  end if;
  if new.brand_id is null and public.bike_name_key_internal(new.brand) <> '' then
    -- Al borrar una marca de la lista, sus bicis pierden el enlace: no se repone.
    if tg_op = 'UPDATE' and old.brand_id is not null and new.brand is not distinct from old.brand then
      return new;
    end if;
    select b.id into new.brand_id from public.bike_brands b
     where b.tenant_id = new.tenant_id
       and public.bike_name_key_internal(b.name) = public.bike_name_key_internal(new.brand)
     order by b.name = new.brand desc, b.is_active desc, b.created_at
     limit 1;
    if new.brand_id is null then
      insert into public.bike_brands (tenant_id, name) values (new.tenant_id, btrim(new.brand))
      on conflict (tenant_id, name) do update set name = excluded.name
      returning id into new.brand_id;
    end if;
  end if;
  if new.brand_id is not null and new.model_id is null and public.bike_name_key_internal(new.model) <> '' then
    if tg_op = 'UPDATE' and old.model_id is not null and new.model is not distinct from old.model
       and new.brand_id is not distinct from old.brand_id then
      return new;
    end if;
    select m.id into new.model_id from public.bike_models m
     where m.tenant_id = new.tenant_id and m.brand_id = new.brand_id
       and public.bike_name_key_internal(m.name) = public.bike_name_key_internal(new.model)
     order by m.name = new.model desc, m.is_active desc, m.created_at
     limit 1;
    if new.model_id is null then
      insert into public.bike_models (tenant_id, brand_id, name) values (new.tenant_id, new.brand_id, btrim(new.model))
      on conflict (tenant_id, brand_id, name) do update set name = excluded.name
      returning id into new.model_id;
    end if;
  end if;
  return new;
end
$$;

create trigger trg_bike_name_in_lists_insert before insert on public.bikes
  for each row when ((new.brand_id is null or new.model_id is null)
    and not public.workshop_restore_effect_suppressed('public.bikes'::regclass, 'trg_bike_name_in_lists_insert'::name))
  execute function public.bike_name_in_lists_internal();
create trigger trg_bike_name_in_lists_update before update of brand, model, brand_id, model_id on public.bikes
  for each row when (new.brand_id is null or new.model_id is null)
  execute function public.bike_name_in_lists_internal();

revoke all on function public.bike_name_key_internal(text), public.bike_name_in_lists_internal()
  from public, anon, authenticated, service_role;

-- Cuándo terminó la lectura.
alter table public.bike_photo_sets add column reading_at timestamptz;
comment on column public.bike_photo_sets.reading_at is
  'Cuándo quedó la última lectura. Si es después de guardar la bici, lo leído aún no está en ella.';
grant select (reading_at) on public.bike_photo_sets to authenticated;

create or replace function public.bike_photo_read_finish_v2(
  p_tenant_id uuid, p_set_id uuid, p_stage text, p_files text[], p_reading jsonb, p_error text, p_page jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  kept jsonb := p_reading;
  model uuid;
  exact constant boolean := coalesce((p_page ->> 'exact')::boolean, false);
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_photo_read_service_only' using errcode = '42501';
  end if;
  if p_error is null and jsonb_typeof(p_page) = 'object' then
    begin
      model := public.bike_catalog_learn_internal(p_page);
    exception when others then
      raise warning 'bike catalog: % %', sqlstate, sqlerrm;
    end;
    if model is not null then
      select p_reading || jsonb_build_object('modelSheet', jsonb_build_object(
               'id', c.id, 'brand', c.brand, 'name', c.model_name, 'year', c.model_year, 'exact', exact))
        into kept from public.bike_catalog c where c.id = model;
    end if;
  end if;
  if not public.bike_photo_read_finish_v1(p_tenant_id, p_set_id, p_stage, p_files, kept, p_error) then
    return null;
  end if;
  if p_error is null then
    update public.bike_photo_sets s
       set catalog_bike_id = case when exact then model end, reading_at = clock_timestamp()
     where s.id = p_set_id and s.tenant_id = p_tenant_id;
  end if;
  return kept;
end
$$;

commit;
