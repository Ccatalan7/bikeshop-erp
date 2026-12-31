-- Las fotos que le faltan a la tienda las saca quien está en el local (R-371).
--
-- Un producto sin foto no se vende en la web. Los que no tienen en internet una foto que calce esperaban desde
-- octubre que las sacara el dueño, que no atiende el local. Quien los tiene a mano es quien atiende, y nunca se
-- le pidió.
--
-- 1. CUÁLES. La misma regla de la tienda (`catalog_product_web_block_v1`): lo que los tiene afuera es la foto.
--    Primero lo que se vende, después lo que más vale.
--
-- 2. DE A POCAS. «Hoy» lo dice en una línea al final, a quien trabaja en el local, hasta tres por día entre
--    todos. No es una fila de la lista: no pesa, no se reparte ni queda en «Hecho hoy», porque que quien la
--    tenía se vaya no es que alguien lo hizo.
--
-- 3. PUESTA. La foto queda en el producto al tiro, y sólo si no tenía. Se puede repetir la que se sacó aquí
--    hoy, diciendo cuál se reemplaza: dos personas con la misma lista no se pisan.
--
-- 4. NO ESTÁ. Lo que la ficha dice tener y no aparece sale de la lista y pasa a «Contar la bodega», hasta que
--    alguien lo cuente.
--
-- Interruptor: `company_settings.store_photos_daily` = cuántas por día. Sin fila, «Hoy» no dice nada; la página
-- (/inventory/photos) se abre igual para quien la busque.
--
-- Contrato: docs/architecture/fotos-de-la-tienda.md
-- Prueba: supabase/tests/whoever_is_there_takes_the_photo.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231610000_whoever_is_there_takes_the_photo.sql

begin;

set local lock_timeout = '3s';

do $guard$
declare
  v_old record;
begin
  for v_old in select * from (values
      ('agent_today_v1', '6e664648fb271d4c4f345752dd0c2ad5'),
      ('stock_count_groups_internal', '65c4b4fcc3c5ea23078f35335fb42f89')) as known(name, body)
  loop
    if (select md5(prosrc) from pg_proc
         where pronamespace = 'public'::regnamespace and proname = v_old.name) is distinct from v_old.body then
      raise exception '% cambió desde que se escribió esta migración', v_old.name;
    end if;
  end loop;
end;
$guard$;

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

-- Qué pasó con cada una ---------------------------------------------------------------------------------------
create table public.store_photo_takes (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  outcome text not null check (outcome in ('photo', 'missing')),
  image_url text,
  taken_by uuid references auth.users(id) on delete set null,
  taken_at timestamptz not null default clock_timestamp(),
  undone_at timestamptz,
  constraint store_photo_takes_photo check ((outcome = 'photo') = (image_url is not null))
);
create index store_photo_takes_day on public.store_photo_takes (tenant_id, taken_at desc);
create index store_photo_takes_product on public.store_photo_takes (product_id, taken_at desc);
create index store_photo_takes_person on public.store_photo_takes (taken_by);
comment on table public.store_photo_takes is
  'Quién sacó la foto que le faltaba a un producto en la tienda, o dijo que no estaba (20261231610000).';
alter table public.store_photo_takes enable row level security;
revoke all on table public.store_photo_takes from public, anon, authenticated, service_role;

create function public.store_photos_daily_internal(p_tenant_id uuid)
returns integer
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select coalesce((select least(btrim(s.value)::integer, 10) from public.company_settings s
                    where s.tenant_id = p_tenant_id and s.key = 'store_photos_daily' and btrim(s.value) ~ '^[1-9][0-9]?$'), 0)
$function$;

-- Desde cuándo es hoy en el taller.
create function public.store_photos_since_internal(p_tenant_id uuid, p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select public.tenant_business_date(p_tenant_id, p_now)::timestamp at time zone public.workshop_time_zone_internal(p_tenant_id)
$function$;

-- 1. Cuáles ---------------------------------------------------------------------------------------------------
create function public.store_photos_waiting_internal(p_tenant_id uuid, p_now timestamptz)
returns table(product_id uuid, name text, sku text, stock integer, price numeric, n bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with policy as materialized (
    select public.catalog_web_policy_v1(p_tenant_id) as rules
  ), bare as (
    select p.id, regexp_replace(btrim(coalesce(nullif(btrim(p.website_name), ''), p.name)), '\s+', ' ', 'g') as name,
           nullif(btrim(p.sku), '') as sku, coalesce(p.stock_quantity, p.inventory_qty, 0) as stock, coalesce(p.website_price, p.price, 0) as price
      from public.products p cross join policy
     where p.tenant_id = p_tenant_id and p.is_active and coalesce(p.stock_quantity, p.inventory_qty, 0) > 0
       and nullif(btrim(p.image_url), '') is null
       -- La regla de la tienda: es la foto lo que lo tiene afuera.
       and public.catalog_product_web_block_v1(p, policy.rules) = 'missing_image'
  )
  select bare.id, bare.name, bare.sku, bare.stock, bare.price,
         row_number() over (order by sold.units desc, bare.stock * bare.price desc, bare.name, bare.id)
    from bare
    cross join lateral (
      select coalesce(sum(-move.quantity), 0) as units from public.stock_movements move
       where move.tenant_id = p_tenant_id and move.product_id = bare.id and move.movement_type in ('sale', 'sales_invoice')
         and move.created_at > p_now - interval '365 days') sold
   where not exists (
      select 1 from public.store_photo_takes take
       where take.product_id = bare.id and take.outcome = 'missing' and take.undone_at is null
         -- Contada después, está: se vuelve a pedir.
         and take.taken_at > coalesce((select max(shelf.counted_at) from public.stock_counts shelf where shelf.product_id = bare.id), '-infinity'))
$function$;

-- 2. De a pocas -----------------------------------------------------------------------------------------------
create function public.store_photos_today_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_left integer := public.store_photos_daily_internal(p_tenant_id);
  v_waiting integer;
begin
  if v_left = 0 or not public.shop_regular_internal(p_tenant_id, p_actor, p_now, 1) then
    return '{}'::jsonb;
  end if;
  v_left := v_left - (select count(*) from public.store_photo_takes take
                       where take.tenant_id = p_tenant_id and take.undone_at is null
                         and take.taken_at >= public.store_photos_since_internal(p_tenant_id, p_now));
  if v_left <= 0 then
    return '{}'::jsonb;
  end if;
  select count(*) into v_waiting from public.store_photos_waiting_internal(p_tenant_id, p_now);
  if v_waiting = 0 then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('photos', jsonb_build_object('left', least(v_left, v_waiting), 'waiting', v_waiting));
exception when others then
  -- La lista sale igual.
  raise warning 'store_photos_today: % %', sqlstate, sqlerrm;
  return '{}'::jsonb;
end;
$function$;

select pg_temp.patch_function('public.agent_today_v1()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$      || public.agent_today_closing_internal(v_tenant, v_day, v_now, v_rows);$a$,
    $b$      -- Las fotos que le faltan a la tienda (20261231610000).
      || public.store_photos_today_internal(v_tenant, v_actor, v_now)
      || public.agent_today_closing_internal(v_tenant, v_day, v_now, v_rows);$b$)));

-- La página: las que tocan, las de hoy y cuántas quedan.
create function public.store_photos_v1(p_more boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_owner uuid;
  v_now timestamptz := now();
  v_dose integer;
  v_done integer;
  v_taken jsonb;
  v_waiting integer;
  v_items jsonb;
begin
  if v_tenant is null or auth.uid() is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception 'store_photos_forbidden' using errcode = '42501';
  end if;
  v_dose := coalesce(nullif(public.store_photos_daily_internal(v_tenant), 0), 3);
  v_owner := public.agent_today_owner_internal(v_tenant);

  with today as (
    select take.id, take.product_id, take.outcome, take.taken_at from public.store_photo_takes take
     where take.tenant_id = v_tenant and take.undone_at is null and take.taken_at >= public.store_photos_since_internal(v_tenant, v_now)
  ), states as (
    select s.product_id, s.state from public.catalog_web_states_internal_v1(v_tenant, array(select distinct today.product_id from today)) s
  )
  select count(*), coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', p.id,
             'name', regexp_replace(btrim(coalesce(nullif(btrim(p.website_name), ''), p.name)), '\s+', ' ', 'g'),
             'sku', nullif(btrim(p.sku), ''), 'price', coalesce(p.website_price, p.price, 0),
             'outcome', today.outcome, 'at', today.taken_at, 'state', case when today.outcome = 'photo' then states.state end,
             'image', case when today.outcome = 'photo' then coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')) end))
           order by today.taken_at), '[]'::jsonb)
    into v_done, v_taken
    from today
    join public.products p on p.id = today.product_id
    left join states on states.product_id = today.product_id;

  select count(*), coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', w.product_id, 'name', w.name, 'sku', w.sku, 'stock', w.stock, 'price', w.price))
                                      order by w.n) filter (where w.n <= case when p_more then v_dose else v_dose - v_done end), '[]'::jsonb)
    into v_waiting, v_items
    from public.store_photos_waiting_internal(v_tenant, v_now) w;

  return jsonb_build_object('items', v_items, 'taken', v_taken, 'waiting', v_waiting,
    -- Las del local las saca quien manda: a él se le ofrecen, a nadie se le piden.
    'shop', auth.uid() = v_owner or (v_owner is null and public.can_manage_tenant_accounting(v_tenant)));
end;
$function$;

-- 3. Puesta ---------------------------------------------------------------------------------------------------
create function public.store_photo_save_v1(p_product_id uuid, p_image_url text, p_image_url_optimized text default null,
                                           p_fingerprint jsonb default null, p_replaces text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_now timestamptz := clock_timestamp();
  v_product public.products%rowtype;
  v_has text;
  v_take uuid;
  v_address text;
begin
  if v_tenant is null or auth.uid() is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception 'store_photos_forbidden' using errcode = '42501';
  end if;
  -- La subió la app a la carpeta del taller. Otra dirección no entra.
  v_address := '^https?://[^/?#]+/storage/v1/object/public/vinabike-assets/inventory/products/%s/' || v_tenant || '/[A-Za-z0-9._-]+$';
  if p_image_url is null or p_image_url !~ replace(v_address, '%s', 'main')
     or (p_image_url_optimized is not null and p_image_url_optimized !~ replace(v_address, '%s', 'optimized')) then
    raise exception 'store_photo_bad_address' using errcode = '22023';
  end if;

  select * into v_product from public.products p where p.id = p_product_id and p.tenant_id = v_tenant for update;
  if not found then
    raise exception 'store_photo_no_product' using errcode = '22023';
  end if;

  v_has := coalesce(nullif(btrim(v_product.image_url), ''), nullif(btrim(v_product.image_url_optimized), ''), nullif(btrim(v_product.website_image_url), ''),
                    nullif(btrim(v_product.website_image_url_optimized), ''), v_product.website_image_urls[1], v_product.image_urls[1]);
  -- Con la misma dirección es el mismo envío, que llegó dos veces.
  if v_has is not null and v_has <> p_image_url then
    if p_replaces in (v_product.image_url, v_product.image_url_optimized) then
      select take.id into v_take from public.store_photo_takes take
       where take.product_id = v_product.id and take.outcome = 'photo' and take.undone_at is null and take.image_url = v_product.image_url
         and take.taken_at >= public.store_photos_since_internal(v_tenant, v_now)
       order by take.taken_at desc limit 1;
    end if;
    if v_take is null then
      return jsonb_build_object('id', v_product.id, 'saved', false, 'image', coalesce(nullif(btrim(v_product.image_url_optimized), ''), v_has));
    end if;
  end if;

  if v_has is distinct from p_image_url then
    update public.products p
       set image_url = p_image_url, image_url_optimized = p_image_url_optimized, image_fingerprint = p_fingerprint, updated_at = v_now
     where p.id = v_product.id;
    if v_take is null then
      insert into public.store_photo_takes (tenant_id, product_id, outcome, image_url, taken_by, taken_at)
      values (v_tenant, v_product.id, 'photo', p_image_url, auth.uid(), v_now);
    else
      update public.store_photo_takes take set image_url = p_image_url, taken_by = auth.uid(), taken_at = v_now where take.id = v_take;
    end if;
    -- Apareció.
    update public.store_photo_takes take set undone_at = v_now
     where take.product_id = v_product.id and take.outcome = 'missing' and take.undone_at is null;
  end if;

  return jsonb_build_object('id', v_product.id, 'saved', true, 'image', coalesce(p_image_url_optimized, p_image_url),
    'state', (select s.state from public.catalog_web_states_internal_v1(v_tenant, array[v_product.id]) s));
end;
$function$;

-- 4. No está --------------------------------------------------------------------------------------------------
create function public.store_photo_missing_v1(p_product_id uuid, p_missing boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_now timestamptz := clock_timestamp();
begin
  if v_tenant is null or auth.uid() is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception 'store_photos_forbidden' using errcode = '42501';
  end if;
  -- Con el producto tomado, dos toques no lo anotan dos veces.
  perform 1 from public.products p where p.id = p_product_id and p.tenant_id = v_tenant for update;
  if not found then
    raise exception 'store_photo_no_product' using errcode = '22023';
  end if;
  if p_missing then
    insert into public.store_photo_takes (tenant_id, product_id, outcome, taken_by, taken_at)
    select v_tenant, p_product_id, 'missing', auth.uid(), v_now
     where not exists (select 1 from public.store_photo_takes take
                        where take.product_id = p_product_id and take.outcome = 'missing' and take.undone_at is null
                          and take.taken_at >= public.store_photos_since_internal(v_tenant, v_now));
  else
    update public.store_photo_takes take set undone_at = v_now
     where take.product_id = p_product_id and take.outcome = 'missing' and take.undone_at is null;
  end if;
  return jsonb_build_object('id', p_product_id, 'missing', p_missing);
end;
$function$;

select pg_temp.patch_function('public.stock_count_groups_internal(uuid, timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$and line.created_at > coalesce(i.counted_at, '-infinity')) as doubtful$a$,
    $b$and line.created_at > coalesce(i.counted_at, '-infinity'))
           -- Alguien la buscó para sacarle la foto y no estaba (20261231610000).
           or exists (select from public.store_photo_takes take
                       where take.product_id = i.product_id and take.outcome = 'missing' and take.undone_at is null
                         and take.taken_at > coalesce(i.counted_at, '-infinity')) as doubtful$b$)));

-- Recuperar un trabajo no la toca: es del catálogo.
select pg_temp.patch_function('public.workshop_backup_policy_internal()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'screen_opens', 'product_images',$a$, $b$'screen_opens', 'product_images', 'store_photo_takes',$b$)));

revoke all on function public.store_photos_daily_internal(uuid),
  public.store_photos_since_internal(uuid, timestamptz),
  public.store_photos_waiting_internal(uuid, timestamptz),
  public.store_photos_today_internal(uuid, uuid, timestamptz),
  public.store_photos_v1(boolean),
  public.store_photo_save_v1(uuid, text, text, jsonb, text),
  public.store_photo_missing_v1(uuid, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.store_photos_v1(boolean), public.store_photo_save_v1(uuid, text, text, jsonb, text),
  public.store_photo_missing_v1(uuid, boolean) to authenticated;

commit;
