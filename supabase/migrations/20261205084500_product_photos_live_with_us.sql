-- Las fotos de producto viven en nuestro almacenamiento (2026-12-05).
--
-- Una foto guardada con la dirección de otro servidor llega así al cliente:
-- quien la abre ve de qué tienda se compró, se carga desde ese servidor y se
-- pierde el día que ese servidor la borra. Pasaba al crear productos desde la
-- lectura de una factura: el ERP guardaba la foto de la factura con su
-- dirección original, y en su versión chica (220 px), que se ve borrosa en la
-- tarjeta grande de la tienda. Ninguna pantalla lo mostraba: 25 productos
-- quedaron así entre mayo y noviembre.
--
-- Desde aquí la base revisa cada foto de producto al guardarse, la escriba
-- quien la escriba (el ERP, el asistente, una importación o una función). Si
-- viene de otro servidor, anota una copia en `private.product_photo_copies` y
-- llama a la función `product-photo-copy` con un boleto de un solo uso. La
-- función baja la foto (la original, sin el sufijo de tamaño del CDN), la sube
-- a `vinabike-assets` con su versión optimizada y devuelve las dos
-- direcciones; `finish_product_photo_copy_v1` las pone donde estaba la
-- dirección ajena, en todas las columnas que la tenían.
--
-- La dirección original de la foto principal queda en
-- `products.image_source_url`. Ningún cliente la lee (la tienda lee columna
-- por columna y ésta no se le concede); el buscador de duplicados del ERP la
-- usa para reconocer el mismo producto en la próxima factura.
--
-- Sin reloj: la copia sale cuando el producto se guarda. Si falla (el otro
-- servidor no responde), el próximo guardado la vuelve a pedir, como mucho
-- una vez por hora para la misma foto.

alter table public.products
  add column if not exists image_source_url text;

comment on column public.products.image_source_url is
  'Dirección original de la foto principal cuando llegó desde otro servidor y '
  'la base la copió a vinabike-assets. Sólo para reconocer el producto en la '
  'próxima factura; nunca la lee un cliente ni la escribe la app.';

create table if not exists private.product_photo_copies (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  source_url text not null check (length(source_url) between 8 and 2048),
  status text not null default 'pending'
    check (status in ('pending', 'copying', 'done', 'failed')),
  attempts integer not null default 1,
  token_hash text,
  lease_until timestamptz,
  copied_url text,
  copied_optimized_url text,
  error_code text,
  requested_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz,
  unique (product_id, source_url)
);

comment on table private.product_photo_copies is
  'Una fila por foto ajena de un producto: cuándo se pidió copiarla, el '
  'boleto de un solo uso (sólo su hash) y cómo terminó.';

create index if not exists product_photo_copies_tenant_status_idx
  on private.product_photo_copies (tenant_id, status);

alter table private.product_photo_copies enable row level security;
revoke all on table private.product_photo_copies from public, anon, authenticated;

-- Nuestros servidores. Todo lo demás es ajeno.
create or replace function private.product_photo_is_foreign_v1(p_url text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    p_url ~* '^https?://'
      and lower(substring(p_url from '^[A-Za-z]+://([^/:?#]+)')) not in (
        'xzdvtzdqjeyqxnkqprtf.supabase.co',
        'vinabike.cl',
        'www.vinabike.cl',
        'project-vinabike.web.app',
        'project-vinabike.firebaseapp.com'
      ),
    false
  );
$$;

-- Toda foto que el producto muestra, en cualquiera de sus columnas.
create or replace function private.product_photo_urls_v1(p_product public.products)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array(
    select distinct u
    from unnest(
      array[
        p_product.image_url,
        p_product.image_url_optimized,
        p_product.website_image_url,
        p_product.website_image_url_optimized
      ]
      || coalesce(p_product.image_urls, '{}'::text[])
      || coalesce(p_product.additional_images, '{}'::text[])
      || coalesce(p_product.website_image_urls, '{}'::text[])
    ) as u
    where u is not null
  );
$$;

-- Anota la copia y llama a la función. Devuelve false si ya hay una en
-- camino o si la misma foto falló hace menos de una hora.
create or replace function private.request_product_photo_copy_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_source_url text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_token text := encode(extensions.gen_random_bytes(32), 'hex');
  v_job_id uuid;
begin
  if p_tenant_id is null or p_product_id is null
     or not private.product_photo_is_foreign_v1(p_source_url)
     or length(p_source_url) > 2048 then
    return false;
  end if;

  insert into private.product_photo_copies as job (
    tenant_id, product_id, source_url, token_hash, lease_until
  ) values (
    p_tenant_id,
    p_product_id,
    p_source_url,
    encode(extensions.digest(v_token, 'sha256'), 'hex'),
    clock_timestamp() + interval '3 minutes'
  )
  on conflict (product_id, source_url) do update
    set status = 'pending',
        attempts = job.attempts + 1,
        token_hash = excluded.token_hash,
        lease_until = excluded.lease_until,
        copied_url = null,
        copied_optimized_url = null,
        error_code = null,
        requested_at = clock_timestamp(),
        finished_at = null
    where job.tenant_id = excluded.tenant_id
      and (
        (job.status in ('pending', 'copying') and job.lease_until <= clock_timestamp())
        -- Copiada antes y vuelta a escribir (un formulario abierto con la
        -- dirección vieja): se copia de nuevo.
        or job.status = 'done'
        or (job.status = 'failed'
            and job.finished_at <= clock_timestamp() - interval '1 hour')
      )
  returning job.id into v_job_id;

  if v_job_id is null then
    return false;
  end if;

  begin
    perform net.http_post(
      url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/product-photo-copy',
      headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
      body := jsonb_build_object('job_id', v_job_id, 'token', v_token),
      timeout_milliseconds := 60000
    );
  exception
    when others then
      -- Copiar una foto nunca impide guardar el producto: la copia queda
      -- pendiente y el próximo guardado la vuelve a pedir.
      return false;
  end;
  return true;
end;
$$;

create or replace function private.copy_foreign_product_photos_v1()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
begin
  foreach v_url in array private.product_photo_urls_v1(new) loop
    if private.product_photo_is_foreign_v1(v_url) then
      perform private.request_product_photo_copy_v1(new.tenant_id, new.id, v_url);
    end if;
  end loop;
  return null;
end;
$$;

drop trigger if exists trg_products_copy_foreign_photos on public.products;
create trigger trg_products_copy_foreign_photos
  after insert or update of
    image_url, image_url_optimized, image_urls, additional_images,
    website_image_url, website_image_url_optimized, website_image_urls
  on public.products
  for each row
  execute function private.copy_foreign_product_photos_v1();

-- Para lo que ya estaba guardado: pide la copia de cada foto ajena del taller.
create or replace function private.copy_foreign_product_photos_for_tenant_v1(
  p_tenant_id uuid
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select product.id, product.tenant_id, photo.url
    from public.products product
    cross join lateral unnest(private.product_photo_urls_v1(product)) as photo(url)
    where product.tenant_id = p_tenant_id
      and private.product_photo_is_foreign_v1(photo.url)
    order by product.id, photo.url
  loop
    if private.request_product_photo_copy_v1(v_row.tenant_id, v_row.id, v_row.url) then
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- La función canjea el boleto: recibe qué foto copiar y nada más.
create or replace function public.redeem_product_photo_copy_v1(
  p_job_id uuid,
  p_token text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_job private.product_photo_copies;
  v_in_use boolean;
begin
  if p_job_id is null or p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    return null;
  end if;

  select job.* into v_job
  from private.product_photo_copies job
  where job.id = p_job_id
    and job.status = 'pending'
    and job.token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
    and job.lease_until > clock_timestamp()
  for update;
  if not found then
    return null;
  end if;

  select v_job.source_url = any (private.product_photo_urls_v1(product))
    into v_in_use
  from public.products product
  where product.id = v_job.product_id
    and product.tenant_id = v_job.tenant_id;

  if not coalesce(v_in_use, false) then
    -- La foto cambió mientras tanto: no hay nada que copiar.
    update private.product_photo_copies
    set status = 'done',
        error_code = 'no_longer_used',
        token_hash = null,
        lease_until = null,
        finished_at = clock_timestamp()
    where id = v_job.id;
    return null;
  end if;

  update private.product_photo_copies
  set status = 'copying',
      lease_until = clock_timestamp() + interval '3 minutes'
  where id = v_job.id;

  return jsonb_build_object(
    'job_id', v_job.id,
    'tenant_id', v_job.tenant_id,
    'product_id', v_job.product_id,
    'source_url', v_job.source_url
  );
end;
$$;

-- La función devuelve las direcciones nuevas (o por qué no pudo). Sólo se
-- aceptan direcciones de `vinabike-assets` en la carpeta del taller.
create or replace function public.finish_product_photo_copy_v1(
  p_job_id uuid,
  p_token text,
  p_copied_url text,
  p_copied_optimized_url text,
  p_error_code text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_job private.product_photo_copies;
  v_prefix constant text :=
    'https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/object/public/vinabike-assets/inventory/products/';
  v_main text;
  v_optimized text;
  v_replaced integer := 0;
begin
  if p_job_id is null or p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    return null;
  end if;

  select job.* into v_job
  from private.product_photo_copies job
  where job.id = p_job_id
    and job.status = 'copying'
    and job.token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
  for update;
  if not found then
    return null;
  end if;

  if p_error_code is not null or nullif(btrim(coalesce(p_copied_url, '')), '') is null then
    update private.product_photo_copies
    set status = 'failed',
        error_code = left(coalesce(nullif(btrim(p_error_code), ''), 'no_copy'), 60),
        token_hash = null,
        lease_until = null,
        finished_at = clock_timestamp()
    where id = v_job.id;
    return jsonb_build_object('status', 'failed');
  end if;

  v_main := btrim(p_copied_url);
  v_optimized := coalesce(nullif(btrim(coalesce(p_copied_optimized_url, '')), ''), v_main);
  if left(v_main, length(v_prefix)) <> v_prefix
     or left(v_optimized, length(v_prefix)) <> v_prefix
     or position('/' || v_job.tenant_id::text || '/' in v_main) = 0
     or position('/' || v_job.tenant_id::text || '/' in v_optimized) = 0 then
    raise exception 'La copia de una foto vive en vinabike-assets, en la carpeta del taller'
      using errcode = '22023';
  end if;

  update public.products product
  set image_url = case when product.image_url = v_job.source_url
                    then v_main else product.image_url end,
      image_url_optimized = case when product.image_url_optimized = v_job.source_url
                              then v_optimized else product.image_url_optimized end,
      website_image_url = case when product.website_image_url = v_job.source_url
                            then v_main else product.website_image_url end,
      website_image_url_optimized = case when product.website_image_url_optimized = v_job.source_url
                                      then v_optimized else product.website_image_url_optimized end,
      image_urls = array_replace(product.image_urls, v_job.source_url, v_main),
      additional_images = array_replace(product.additional_images, v_job.source_url, v_main),
      website_image_urls = array_replace(product.website_image_urls, v_job.source_url, v_main),
      image_source_url = case
        when v_job.source_url in (product.image_url, product.image_url_optimized)
          then v_job.source_url
        else product.image_source_url
      end
  where product.id = v_job.product_id
    and product.tenant_id = v_job.tenant_id
    and v_job.source_url = any (private.product_photo_urls_v1(product));
  get diagnostics v_replaced = row_count;

  update private.product_photo_copies
  set status = 'done',
      error_code = case when v_replaced = 0 then 'no_longer_used' end,
      copied_url = v_main,
      copied_optimized_url = v_optimized,
      token_hash = null,
      lease_until = null,
      finished_at = clock_timestamp()
  where id = v_job.id;

  return jsonb_build_object('status', 'done', 'replaced', v_replaced > 0);
end;
$$;

revoke all on function private.product_photo_is_foreign_v1(text) from public, anon, authenticated;
revoke all on function private.product_photo_urls_v1(public.products) from public, anon, authenticated;
revoke all on function private.request_product_photo_copy_v1(uuid, uuid, text) from public, anon, authenticated;
revoke all on function private.copy_foreign_product_photos_v1() from public, anon, authenticated;
revoke all on function private.copy_foreign_product_photos_for_tenant_v1(uuid) from public, anon, authenticated;
revoke all on function public.redeem_product_photo_copy_v1(uuid, text) from public, anon, authenticated;
revoke all on function public.finish_product_photo_copy_v1(uuid, text, text, text, text) from public, anon, authenticated;
grant execute on function public.redeem_product_photo_copy_v1(uuid, text) to service_role;
grant execute on function public.finish_product_photo_copy_v1(uuid, text, text, text, text) to service_role;

comment on function public.redeem_product_photo_copy_v1(uuid, text) is
  'Sólo la función product-photo-copy: canjea el boleto de un solo uso por la foto ajena que hay que copiar. Null si el boleto no sirve o la foto ya no se usa.';
comment on function public.finish_product_photo_copy_v1(uuid, text, text, text, text) is
  'Sólo la función product-photo-copy: pone la copia de vinabike-assets donde estaba la dirección ajena, en todas las columnas del producto, o anota por qué no se pudo.';

-- Lo que ya estaba guardado: se pide la copia de cada foto ajena, taller por
-- taller. Las llamadas salen cuando esta migración se confirma.
do $$
declare
  v_tenant record;
begin
  for v_tenant in
    select distinct product.tenant_id
    from public.products product
    where exists (
      select 1
      from unnest(private.product_photo_urls_v1(product)) as photo(url)
      where private.product_photo_is_foreign_v1(photo.url)
    )
  loop
    perform private.copy_foreign_product_photos_for_tenant_v1(v_tenant.tenant_id);
  end loop;
end;
$$;
