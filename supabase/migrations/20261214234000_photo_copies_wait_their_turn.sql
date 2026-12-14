-- Las copias de fotos hacen fila, se reintentan y dejan su versión liviana
-- (2026-12-14).
--
-- Desde `20261205084500` una foto de producto guardada con la dirección de
-- otro servidor se copia al nuestro. Cada foto llamaba a la función en el
-- momento de guardar, todas a la vez. Al publicar 17 fichas con 61 fotos
-- grandes, el servidor de funciones cortó 48 por falta de recursos (código
-- 546) antes de que pudieran decir cómo terminaron: quedaron «copiando» para
-- siempre, con la dirección ajena a la vista del cliente, porque sólo el
-- próximo guardado de cada producto la volvía a pedir.
--
-- Tres causas, tres arreglos:
--
-- 1. Cada foto gastaba hasta 1,4 s de procesador, y el límite son 2: se leía
--    entera (17 megapíxeles) para achicarla. La función la lee ahora a la
--    escala que necesita: 0,24 s y la misma imagen. Va en
--    `product-photo-copy`, no aquí.
-- 2. Salían todas juntas. Ahora un pedido se anota y espera su turno: dos a
--    la vez. La que termina llama a la que sigue. La misma foto en varios
--    productos (las tallas de un modelo) se baja una sola vez y se pone en
--    todos.
-- 3. Nadie las reintentaba. La pasada de cada minuto (`product_photos`,
--    20261204100000) recoge la que quedó cortada, y la que falló porque el
--    otro servidor no respondió espera 5 minutos, 30, 2 horas y 12. Al
--    tercer corte la función guarda la original sin achicarla: ninguna foto
--    se queda con la dirección ajena por ser pesada.
--
-- Y la versión liviana no se anotaba cuando la ficha venía sin ella: la
-- tienda bajaba la original (3,5 MB) en cada tarjeta. Ahora la copia de la
-- foto principal llena también esa columna.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Lo que se reemplaza está como se leyó en producción el 2026-12-14.
do $guard$
declare
  v_changed text;
begin
  if public.work_workers_internal() is distinct from array[
       'catalog_search', 'chat_after_hours', 'mail_states', 'mercadopago',
       'problem_reports_cloud', 'storefront_publication', 'supplier_orders',
       'transactional_email', 'whatsapp_outbox', 'workshop_notices'] then
    raise exception 'La pasada de cada minuto cambió desde que se leyó (%)',
      public.work_workers_internal();
  end if;
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('private.request_product_photo_copy_v1(uuid,uuid,text)', '10785776d3fc15c72bf0c8720a351059'),
    ('private.product_photo_urls_v1(public.products)', '11392b977ffa9af94721a0b8a396c478'),
    ('public.redeem_product_photo_copy_v1(uuid,text)', '9e6449cc0d645efc6080e37f2f362501'),
    ('public.finish_product_photo_copy_v1(uuid,text,text,text,text)', '5f83402ebad109dca61f592c128c1972'),
    ('public.work_run_internal(text)', '5cf1d59e37631d73fa88ec957c65aede'),
    ('public.work_next_due_internal(text,timestamptz)', '88711c5a3f2bf972e72ac7779b99d591')
  ) as expected(signature, body)
  join pg_proc p on p.oid = expected.signature::regprocedure
  where md5(p.prosrc) <> expected.body;
  if v_changed is not null then
    raise exception 'Cambió desde que se leyó: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. La fila
-- ---------------------------------------------------------------------------

alter table private.product_photo_copies
  add column if not exists retry_at timestamptz;
alter table private.product_photo_copies
  alter column attempts set default 0;

comment on column private.product_photo_copies.attempts is
  'Veces que esta copia salió a la función desde que se pidió.';
comment on column private.product_photo_copies.lease_until is
  'Salió a la función: hasta cuándo se la espera. Vacío: está en la fila o terminó.';
comment on column private.product_photo_copies.retry_at is
  'En la fila, pero no antes de esta hora: el otro servidor no respondió.';

create index if not exists product_photo_copies_open_idx
  on private.product_photo_copies (tenant_id, source_url)
  where status in ('pending', 'copying');

-- Las fotos de un producto, cada una una vez y la principal primero: en ese
-- orden se piden, y la principal es la que ve el cliente.
create or replace function private.product_photo_urls_v1(p_product public.products)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(photo.url order by photo.place), '{}'::text[])
  from (
    select listed.url, min(listed.place) as place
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
    ) with ordinality as listed(url, place)
    where listed.url is not null
    group by listed.url
  ) photo;
$$;

-- Cuántas pueden salir ahora.
create or replace function private.product_photo_copy_slots_v1()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(2 - count(*)::integer, 0)
  from private.product_photo_copies job
  where job.status in ('pending', 'copying')
    and job.lease_until > clock_timestamp();
$$;

-- A quién le toca: una por foto, porque su copia sirve a todos los productos
-- del taller que la tienen. Si esa foto ya salió, ninguna.
create or replace function private.product_photo_copies_in_line_v1()
returns table (job_id uuid, ready_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select distinct on (job.tenant_id, job.source_url)
         job.id, coalesce(job.retry_at, job.requested_at)
  from private.product_photo_copies job
  where job.status = 'pending'
    and job.lease_until is null
    and not exists (
      select 1
      from private.product_photo_copies sent
      where sent.tenant_id = job.tenant_id
        and sent.source_url = job.source_url
        and sent.status in ('pending', 'copying')
        and sent.lease_until is not null
    )
  order by job.tenant_id, job.source_url, coalesce(job.retry_at, job.requested_at), job.id;
$$;

-- Saca de la fila lo que cabe. La llaman quien pide una copia, la copia que
-- termina y la pasada de cada minuto.
create or replace function private.dispatch_product_photo_copies_v1()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_job record;
  v_token text;
  v_lost integer := 0;
  v_sent integer := 0;
begin
  -- La función se cortó antes de decir cómo terminó: vuelve a la fila.
  with lost as (
    select job.id
    from private.product_photo_copies job
    where job.status in ('pending', 'copying')
      and job.lease_until <= clock_timestamp()
    for update skip locked
  )
  update private.product_photo_copies job
  set status = case when job.attempts >= 5 then 'failed' else 'pending' end,
      error_code = 'interrupted',
      token_hash = null,
      lease_until = null,
      retry_at = null,
      finished_at = case when job.attempts >= 5 then clock_timestamp() end
  from lost
  where job.id = lost.id;
  get diagnostics v_lost = row_count;

  for v_job in
    select job.id
    from private.product_photo_copies_in_line_v1() line
    join private.product_photo_copies job on job.id = line.job_id
    where line.ready_at <= clock_timestamp()
    order by line.ready_at, job.id
    limit private.product_photo_copy_slots_v1()
    for update of job skip locked
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    update private.product_photo_copies job
    set attempts = job.attempts + 1,
        token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
        lease_until = clock_timestamp() + interval '3 minutes',
        retry_at = null
    where job.id = v_job.id
      and job.status = 'pending'
      and job.lease_until is null;
    continue when not found;

    begin
      perform net.http_post(
        url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/product-photo-copy',
        headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
        body := jsonb_build_object('job_id', v_job.id, 'token', v_token),
        timeout_milliseconds := 60000
      );
      v_sent := v_sent + 1;
    exception
      when others then
        -- Copiar una foto nunca impide guardar el producto: sigue en la fila.
        update private.product_photo_copies job
        set token_hash = null,
            lease_until = null,
            retry_at = clock_timestamp() + interval '5 minutes'
        where job.id = v_job.id;
    end;
  end loop;

  return jsonb_build_object('sent', v_sent, 'lost', v_lost);
end;
$$;

-- Anota la copia y saca lo que quepa. Devuelve false si esa foto ya está
-- pedida o si falló hace menos de una hora.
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
  v_job_id uuid;
begin
  if p_tenant_id is null or p_product_id is null
     or not private.product_photo_is_foreign_v1(p_source_url)
     or length(p_source_url) > 2048 then
    return false;
  end if;

  insert into private.product_photo_copies as job (
    tenant_id, product_id, source_url, attempts
  ) values (
    p_tenant_id, p_product_id, p_source_url, 0
  )
  on conflict (product_id, source_url) do update
    set status = 'pending',
        attempts = 0,
        token_hash = null,
        lease_until = null,
        retry_at = null,
        copied_url = null,
        copied_optimized_url = null,
        error_code = null,
        requested_at = clock_timestamp(),
        finished_at = null
    where job.tenant_id = excluded.tenant_id
      and (
        -- Copiada antes y vuelta a escribir (un formulario abierto con la
        -- dirección vieja): se copia de nuevo.
        job.status = 'done'
        or (job.status = 'failed'
            and job.finished_at <= clock_timestamp() - interval '1 hour')
      )
  returning job.id into v_job_id;

  if v_job_id is null then
    return false;
  end if;

  perform private.dispatch_product_photo_copies_v1();
  return true;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Poner la copia donde estaba la dirección ajena
-- ---------------------------------------------------------------------------

create or replace function private.place_product_photo_copy_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_source_url text,
  p_copied_url text,
  p_copied_optimized_url text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.products product
  set image_url = case when product.image_url = p_source_url
                    then p_copied_url else product.image_url end,
      -- La liviana va también cuando la ficha venía sin ella: sin esa
      -- dirección la tienda baja la original.
      image_url_optimized = case
        when product.image_url_optimized = p_source_url
          or (product.image_url = p_source_url
              and nullif(btrim(product.image_url_optimized), '') is null)
          then p_copied_optimized_url
        else product.image_url_optimized end,
      website_image_url = case when product.website_image_url = p_source_url
                            then p_copied_url else product.website_image_url end,
      website_image_url_optimized = case
        when product.website_image_url_optimized = p_source_url
          or (product.website_image_url = p_source_url
              and nullif(btrim(product.website_image_url_optimized), '') is null)
          then p_copied_optimized_url
        else product.website_image_url_optimized end,
      image_urls = array_replace(product.image_urls, p_source_url, p_copied_url),
      additional_images = array_replace(product.additional_images, p_source_url, p_copied_url),
      website_image_urls = array_replace(product.website_image_urls, p_source_url, p_copied_url),
      image_source_url = case
        when p_source_url in (product.image_url, product.image_url_optimized)
          then p_source_url
        else product.image_source_url
      end
  where product.id = p_product_id
    and product.tenant_id = p_tenant_id
    and p_source_url = any (private.product_photo_urls_v1(product));
  return found;
end;
$$;

-- La función canjea el boleto: recibe qué foto copiar y en qué intento va.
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
    -- La foto cambió mientras tanto: no hay nada que copiar, y sigue otra.
    update private.product_photo_copies
    set status = 'done',
        error_code = 'no_longer_used',
        token_hash = null,
        lease_until = null,
        finished_at = clock_timestamp()
    where id = v_job.id;
    perform private.dispatch_product_photo_copies_v1();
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
    'source_url', v_job.source_url,
    'attempts', v_job.attempts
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
  v_waits constant interval[] := array['5 minutes', '30 minutes', '2 hours', '12 hours']::interval[];
  v_error text;
  v_main text;
  v_optimized text;
  v_replaced boolean := false;
  v_placed boolean;
  v_other record;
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
    v_error := left(coalesce(nullif(btrim(p_error_code), ''), 'no_copy'), 60);
    if v_job.attempts between 1 and 4
       and (v_error in ('unreachable', 'storage_failed')
            or v_error ~ '^http_(408|425|429|5[0-9][0-9])$') then
      -- El otro servidor (o el nuestro) no respondió: más tarde.
      update private.product_photo_copies
      set status = 'pending',
          error_code = v_error,
          token_hash = null,
          lease_until = null,
          retry_at = clock_timestamp() + v_waits[v_job.attempts]
      where id = v_job.id;
      perform private.dispatch_product_photo_copies_v1();
      return jsonb_build_object('status', 'waiting');
    end if;

    -- No hay nada que esperar de esa dirección: tampoco para los demás
    -- productos que la tienen.
    update private.product_photo_copies job
    set status = 'failed',
        error_code = v_error,
        token_hash = null,
        lease_until = null,
        retry_at = null,
        finished_at = clock_timestamp()
    where job.id = v_job.id
       or (job.tenant_id = v_job.tenant_id
           and job.source_url = v_job.source_url
           and job.status = 'pending'
           and job.lease_until is null);
    perform private.dispatch_product_photo_copies_v1();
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

  -- El producto que la pidió y los que esperaban la misma foto. Por orden de
  -- producto: dos copias que terminan a la vez no se traban entre sí.
  for v_other in
    select job.id, job.product_id
    from private.product_photo_copies job
    where job.id = v_job.id
       or (job.tenant_id = v_job.tenant_id
           and job.source_url = v_job.source_url
           and job.status = 'pending'
           and job.lease_until is null)
    order by job.product_id
    for update
  loop
    v_placed := private.place_product_photo_copy_v1(
      v_job.tenant_id, v_other.product_id, v_job.source_url, v_main, v_optimized);
    update private.product_photo_copies
    set status = 'done',
        error_code = case when not v_placed then 'no_longer_used' end,
        copied_url = v_main,
        copied_optimized_url = v_optimized,
        token_hash = null,
        lease_until = null,
        retry_at = null,
        finished_at = clock_timestamp()
    where id = v_other.id;
    if v_other.id = v_job.id then
      v_replaced := v_placed;
    end if;
  end loop;

  perform private.dispatch_product_photo_copies_v1();
  return jsonb_build_object('status', 'done', 'replaced', v_replaced);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. La pasada de cada minuto: quien recoge lo que quedó a medias
-- ---------------------------------------------------------------------------

create or replace function public.product_photos_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
  select min(due.at)
  from (
    -- La que salió y no ha vuelto: cuando se acabe su plazo.
    select job.lease_until as at
    from private.product_photo_copies job
    where job.status in ('pending', 'copying')
      and job.lease_until is not null
    union all
    -- La que espera: cuando le toque, si hay lugar. Sin lugar, la que
    -- termina la llama.
    select line.ready_at
    from private.product_photo_copies_in_line_v1() line
    where private.product_photo_copy_slots_v1() > 0
  ) due;
$$;

create or replace function public.work_workers_internal()
returns text[]
language sql
immutable
set search_path = pg_catalog
as $$
  select array[
    'catalog_search',
    'chat_after_hours',
    'mail_states',
    'mercadopago',
    'problem_reports_cloud',
    'product_photos',
    'storefront_publication',
    'supplier_orders',
    'transactional_email',
    'whatsapp_outbox',
    'workshop_notices'
  ];
$$;

create or replace function public.work_run_internal(p_worker text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return jsonb_build_object('rebuilt', public.catalog_search_documents_refresh_v1());
    when 'chat_after_hours' then
      return public.chat_after_hours_run_v1();
    when 'mail_states' then
      return public.mail_states_settle_v1();
    when 'mercadopago' then
      return jsonb_build_object('request_id', public.invoke_mercadopago_preference_worker());
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_run_v1();
    when 'product_photos' then
      return private.dispatch_product_photo_copies_v1();
    when 'storefront_publication' then
      return jsonb_build_object('request_id', private.invoke_storefront_publication_dispatcher());
    when 'supplier_orders' then
      return public.process_supplier_order_dispatches_v1();
    when 'transactional_email' then
      return jsonb_build_object('request_id', public.invoke_transactional_email_worker());
    when 'whatsapp_outbox' then
      -- Recovery first, as in the job this replaces: what it puts back in
      -- the queue leaves in the same call.
      perform public.recover_whatsapp_outbox_v1();
      return jsonb_build_object('dispatched', public.dispatch_whatsapp_outbox_v1());
    when 'workshop_notices' then
      return public.process_workshop_customer_notices_v1();
    else
      return jsonb_build_object('unknown_worker', p_worker);
  end case;
end;
$$;

create or replace function public.work_next_due_internal(p_worker text, p_now timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return public.catalog_search_next_due_internal(p_now);
    when 'chat_after_hours' then
      return public.chat_after_hours_next_due_internal(p_now);
    when 'mail_states' then
      return public.mail_states_next_due_internal(p_now);
    when 'mercadopago' then
      return public.mercadopago_next_due_internal(p_now);
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_next_due_internal(p_now);
    when 'product_photos' then
      return public.product_photos_next_due_internal(p_now);
    when 'storefront_publication' then
      return public.storefront_publication_next_due_internal(p_now);
    when 'supplier_orders' then
      return public.supplier_orders_next_due_internal(p_now);
    when 'transactional_email' then
      return public.transactional_email_next_due_internal(p_now);
    when 'whatsapp_outbox' then
      return public.whatsapp_outbox_next_due_internal(p_now);
    when 'workshop_notices' then
      return public.workshop_notices_next_due_internal(p_now);
    else
      return null;
  end case;
end;
$$;

-- Quién avisa: la copia que entra a la fila, nueva, vuelta a pedir o en
-- espera. La que sale y no vuelve la encuentra el reloj del trabajador.
drop trigger if exists work_wake_photo_copies on private.product_photo_copies;
create trigger work_wake_photo_copies
  after insert or update of status on private.product_photo_copies
  for each row when (new.status = 'pending' and new.lease_until is null)
  execute function public.work_wake_from_row('product_photos');

do $$
declare
  v_function text;
begin
  foreach v_function in array array[
    'private.product_photo_urls_v1(public.products)',
    'private.product_photo_copy_slots_v1()',
    'private.product_photo_copies_in_line_v1()',
    'private.dispatch_product_photo_copies_v1()',
    'private.request_product_photo_copy_v1(uuid, uuid, text)',
    'private.place_product_photo_copy_v1(uuid, uuid, text, text, text)',
    'public.redeem_product_photo_copy_v1(uuid, text)',
    'public.finish_product_photo_copy_v1(uuid, text, text, text, text)',
    'public.product_photos_next_due_internal(timestamptz)',
    'public.work_workers_internal()',
    'public.work_run_internal(text)',
    'public.work_next_due_internal(text, timestamptz)'
  ]
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', v_function);
  end loop;
end;
$$;
grant execute on function public.redeem_product_photo_copy_v1(uuid, text) to service_role;
grant execute on function public.finish_product_photo_copy_v1(uuid, text, text, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 4. Lo que ya está copiado
-- ---------------------------------------------------------------------------

-- Lo que estaba pedido cuenta sus intentos desde aquí.
update private.product_photo_copies
set attempts = 0
where status in ('pending', 'copying');

-- La versión liviana que se hizo y no se anotó.
update public.products product
set image_url_optimized = job.copied_optimized_url
from private.product_photo_copies job
where job.product_id = product.id
  and job.tenant_id = product.tenant_id
  and job.status = 'done'
  and job.copied_url = product.image_url
  and job.copied_optimized_url is not null
  and nullif(btrim(product.image_url_optimized), '') is null;

insert into public.work_wakeups (worker, source) values ('product_photos', 'install');

commit;
