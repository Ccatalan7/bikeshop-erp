-- La ficha de fábrica que se encuentra al ingresar una bici queda en el catálogo de
-- modelos (dueño, 2026-12-22: «¿todas estas bicicletas que yo vaya agregando van a
-- enriquecer el catálogo que nosotros tenemos, como está planteado en el Master
-- Schema?»). Iban aparte: `bike_catalog` tenía cuatro fichas, de 2025, y la que se
-- buscaba en internet para una bici se perdía con ella.
--
-- · La tabla es de todos los talleres: entra sólo lo que dice la página pública, con su
--   enlace. Nada de la foto, la bici, el cliente ni el taller.
-- · Aprender una ficha y decir que una bici es ésa son dos cosas. Aprende siempre; al
--   juego de fotos la enlaza sólo si la foto prueba la versión y el año.
-- · La primera lectura manda y las siguientes completan. Si dos se contradicen en una
--   medida, queda anotado y esa medida no se sugiere.
-- · Aprender nunca bota una lectura.
--
-- Ver supabase/tests/bike_catalog_learns.sql.
begin;
set local lock_timeout = '5s';

create unique index bike_catalog_one_per_model_year
  on public.bike_catalog (lower(btrim(brand)), lower(btrim(model_name)), model_year);

alter table public.bike_photo_sets
  add column catalog_bike_id uuid references public.bike_catalog(id) on delete set null;
comment on column public.bike_photo_sets.catalog_bike_id is
  'El modelo del catálogo que la foto prueba que es esta bici. Con dudas queda vacío.';
grant select (catalog_bike_id) on public.bike_photo_sets to authenticated;

create function public.bike_catalog_learn_internal(p_page jsonb)
returns uuid language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  facts constant jsonb := p_page -> 'facts';
  v_brand constant text := left(nullif(btrim(facts #>> '{brand,value}'), ''), 100);
  v_name constant text := left(nullif(btrim(p_page ->> 'name'), ''), 100);
  v_year constant integer := substring(facts #>> '{years,value}' from '^\d{4}')::integer;
  v_link constant text := left(nullif(btrim(p_page ->> 'source'), ''), 500);
  speeds constant text[] := regexp_match(facts #>> '{speeds,value}', '^([1-3])x(\d{1,2})$');
  teeth constant text[] := regexp_match(facts #>> '{cassette,value}', '\m(\d{1,2})\s*[-–/]\s*(\d{2})(?!\d)');
  tire constant text := substring(facts #>> '{tires,value}' from '\d{2,3}(?:[.,]\d+)?\s*[x×]\s*\d+(?:[.,]\d+)?');
  -- Lo que se compara al sugerir: una contradicción aquí no se resuelve a dedo.
  measured constant text[] := array['bike_type', 'wheel_size', 'drivetrain_config', 'drivetrain_speeds',
                                    'cassette_range', 'cassette_max_teeth', 'brake_type', 'seatpost_diameter_mm'];
  known public.bike_catalog%rowtype;
  page public.bike_catalog%rowtype;
  before jsonb;
  specs jsonb;
  disputed jsonb;
  item record;
begin
  if v_brand is null or v_name is null or v_year is null or v_link is null then
    return null;
  end if;
  page := jsonb_populate_record(null::public.bike_catalog, jsonb_build_object(
    'bike_type', facts #>> '{type,value}',
    'frame_material', facts #>> '{material,value}',
    'wheel_size', facts #>> '{wheel,value}',
    'drivetrain_config', speeds[1] || 'x' || speeds[2],
    'drivetrain_speeds', speeds[1]::integer * speeds[2]::integer,
    'cassette_range', teeth[1] || '-' || teeth[2],
    'cassette_max_teeth', teeth[2]::integer,
    'crankset_model', facts #>> '{crankset,value}',
    'rear_derailleur_model', facts #>> '{rear_derailleur,value}',
    'brake_type', facts #>> '{brakes,value}',
    'brake_model', facts #>> '{brake_levers,value}',
    'tire_size_front', tire,
    'tire_size_rear', tire,
    'seatpost_diameter_mm', facts #>> '{seatpost_diameter_mm,value}'));
  page.brand := v_brand;
  page.model_name := v_name;
  page.model_year := v_year;

  insert into public.bike_catalog (brand, model_name, model_year, data_source, data_confidence)
  values (v_brand, v_name, v_year, 'web', 0.8)
  on conflict do nothing;
  select * into strict known from public.bike_catalog c
   where lower(btrim(c.brand)) = lower(v_brand) and lower(btrim(c.model_name)) = lower(v_name) and c.model_year = v_year
   for update;

  -- Lo de Bike Index salió de avisos de bicis usadas: la página del modelo lo reemplaza.
  if known.data_source = 'bike_index' then
    specs := jsonb_build_object('before', to_jsonb(known) - 'full_specs_json');
    before := '{}';
  else
    specs := coalesce(known.full_specs_json, '{}');
    before := jsonb_strip_nulls(to_jsonb(known));
  end if;
  disputed := coalesce(specs -> 'disputed', '{}');
  for item in
    select f.key, f.value from jsonb_each(jsonb_strip_nulls(to_jsonb(page))) f
     where before -> f.key is distinct from f.value
       and f.key not in ('brand', 'model_name', 'model_year')
  loop
    if disputed ? item.key or (before ? item.key and not item.key = any (measured)) then
      page := jsonb_populate_record(page, jsonb_build_object(item.key, before -> item.key));
    elsif before ? item.key then
      disputed := disputed || jsonb_build_object(item.key, jsonb_build_array(before -> item.key, item.value));
      page := jsonb_populate_record(page, jsonb_build_object(item.key, null));
    end if;
  end loop;
  -- Lo que esta página no dice y ya se sabía, se queda.
  page := jsonb_populate_record(page, (before - array(select jsonb_object_keys(disputed)))
    - array(select jsonb_object_keys(jsonb_strip_nulls(to_jsonb(page)))));

  update public.bike_catalog c set
    bike_type = page.bike_type, frame_material = page.frame_material, wheel_size = page.wheel_size,
    drivetrain_config = page.drivetrain_config, drivetrain_speeds = page.drivetrain_speeds,
    cassette_range = page.cassette_range, cassette_max_teeth = page.cassette_max_teeth,
    crankset_model = page.crankset_model, rear_derailleur_model = page.rear_derailleur_model,
    brake_type = page.brake_type, brake_model = page.brake_model,
    tire_size_front = page.tire_size_front, tire_size_rear = page.tire_size_rear,
    seatpost_diameter_mm = page.seatpost_diameter_mm,
    data_source = 'web', data_confidence = 0.8, manufacturer_url = coalesce(nullif(before ->> 'manufacturer_url', ''), v_link),
    last_verified_at = clock_timestamp(), updated_at = clock_timestamp(),
    full_specs_json = jsonb_strip_nulls(specs || jsonb_build_object(
      'facts', facts || coalesce(specs -> 'facts', '{}'),
      'sources', (select jsonb_agg(distinct link) from jsonb_array_elements(coalesce(specs -> 'sources', '[]') || to_jsonb(v_link)) link),
      'disputed', nullif(disputed, '{}')))
   where c.id = known.id;
  return known.id;
end
$$;

-- Guarda lo leído como la v1 y, si venía una ficha, la deja en el catálogo. Contesta la
-- lectura como quedó, con esa ficha, o nulo si no se guardó.
create function public.bike_photo_read_finish_v2(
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
    update public.bike_photo_sets s set catalog_bike_id = case when exact then model end
     where s.id = p_set_id and s.tenant_id = p_tenant_id
       and s.catalog_bike_id is distinct from case when exact then model end;
  end if;
  return kept;
end
$$;

revoke all on function public.bike_catalog_learn_internal(jsonb),
  public.bike_photo_read_finish_v2(uuid, uuid, text, text[], jsonb, text, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.bike_photo_read_finish_v2(uuid, uuid, text, text[], jsonb, text, jsonb) to service_role;

notify pgrst, 'reload schema';
commit;
