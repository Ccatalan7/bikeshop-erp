-- Lo que falta comprar se lee en la tienda de su proveedor una vez al día (R-301).
--
-- El precio que mostraba una tienda con la cuenta del taller se sabía sólo cuando alguien la buscaba. Al medirlo, la mayor parte
-- de lo que la lista propone es de tiendas así y sin archivo propio, y ninguna de esas cosas se había leído por su código: se
-- decidía con la última compra o con la ficha.
--
-- La base decide qué se lee, cuándo y cuánto; el computador abierto en el taller obedece. Pregunta cuando nadie lo usa
-- (`supplier_store_next_read_v1`), lee una cosa en su navegador sin ventana y la anota (`supplier_store_read_done_v1`).
--   * Sólo lo que la lista propone, de tiendas con la cuenta del taller. No la que manda su archivo, ni AliExpress, que se lee
--     por su vía oficial.
--   * De a una, con una pausa, alternando tiendas, una vez al día cada cosa y hasta veinte por tienda.
--   * Con el taller cerrado, o abierto y sin que nadie toque el computador hace diez minutos.
--   * Con la sesión que haya en ese computador: nunca se inicia una. Si la tienda la pide, ese computador no le pregunta más
--     ese día. Si muestra una verificación o contesta que son muchas preguntas, no le pregunta ninguno: descansa un día, tres y
--     después una semana.
--   * Lo leído entra por la misma puerta que lo que lee el asistente, así que `stock_costs_internal` lo usa sin saber de esto.
--     Un tropiezo queda sólo en este registro: no hace descansar al asistente.
--
-- Parte apagada. `company_settings.supplier_store_daily` = `on` la prende; `supplier_store_daily_cap`, cuántas por tienda.
--
-- De paso, si la tienda dice que no le queda, cuenta igual que un archivo que dice cero.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Lo que falta se lee en su tienda».
-- Prueba: supabase/tests/the_stores_are_read_once_a_day.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231236000_the_stores_are_read_once_a_day.sql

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

-- ---------------------------------------------------------------------------
-- 1. El registro: qué se leyó, qué decía antes y qué cambió.

create table public.supplier_store_daily_reads (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  supplier_id uuid not null,
  product_id uuid not null references public.products(id) on delete cascade,
  need_key text not null,
  code text not null check (char_length(code) between 2 and 80),
  device text not null check (char_length(device) between 8 and 64),
  started_by uuid not null,
  started_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz,
  outcome text check (outcome in ('read', 'not_there', 'sign_in', 'blocked', 'down', 'unreachable', 'unreadable', 'left')),
  price numeric check (price > 0),
  price_note text,
  in_stock boolean,
  quantity integer check (quantity >= 0),
  price_before numeric,
  cost_before numeric,
  cost_from_before text,
  cost_on_before date,
  cost_now numeric,
  cost_from_now text,
  check ((outcome is null) = (finished_at is null)),
  foreign key (tenant_id, supplier_id) references public.suppliers(tenant_id, id) on delete cascade
);
create index supplier_store_daily_reads_day_idx on public.supplier_store_daily_reads (tenant_id, day desc, supplier_id, started_at desc);
create index supplier_store_daily_reads_product_idx on public.supplier_store_daily_reads (product_id, started_at desc);
alter table public.supplier_store_daily_reads enable row level security;
revoke all on table public.supplier_store_daily_reads from public, anon, authenticated;
comment on table public.supplier_store_daily_reads is
  'La lectura diaria de lo que falta en la tienda de su proveedor: qué se leyó, desde qué computador, cómo terminó y qué cambió. Una fila por cosa y por intento.';
comment on column public.supplier_store_daily_reads.outcome is
  'read: su precio o su stock. not_there: la tienda no lo muestra. sign_in: pide entrar. blocked: verificación o límite. down: caída. unreachable: no abre desde ese computador. unreadable: no se entendió. left: alguien volvió al computador.';
comment on column public.supplier_store_daily_reads.price_before is 'Lo que mostraba esa tienda la vez anterior, con la misma base que price.';
comment on column public.supplier_store_daily_reads.cost_before is 'El costo con que decidía la lista antes de esta lectura; cost_now, con ella (stock_prices_known_internal).';

do $policy$
declare
  v_source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  v_anchor text := '''stock_fact_notes''';
begin
  if v_source like '%supplier_store_daily_reads%' then return; end if;
  if cardinality(string_to_array(v_source, v_anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(v_source, v_anchor, v_anchor || ', ''supplier_store_daily_reads''');
end
$policy$;

-- ---------------------------------------------------------------------------
-- 2. Qué toca leer hoy, y qué tienda no se toca.

create function public.supplier_store_daily_cap_internal(p_tenant_id uuid)
returns integer
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select least(greatest(coalesce((select substring(setting.value from '^\s*(\d{1,3})\s*$')::integer from public.company_settings setting
                                   where setting.tenant_id = p_tenant_id and setting.key = 'supplier_store_daily_cap'), 20), 1), 60)
$$;

create function public.supplier_store_daily_plan_internal(p_tenant_id uuid, p_device text default null)
returns table (supplier_id uuid, supplier text, website text, browser_method text, product_id uuid, product text, need_key text, label text, code text,
               done text, waits text, turn integer)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with clock as materialized (
    select public.tenant_business_date(p_tenant_id, clock_timestamp()) as today, public.supplier_store_daily_cap_internal(p_tenant_id) as cap
  ), stores as materialized (
    -- Donde el taller compra con cuenta. La que manda su archivo ya dijo su precio, y AliExpress se lee por su vía oficial.
    select supplier.id, supplier.name, btrim(supplier.website) as website, source.browser_method
      from public.suppliers supplier
      left join public.supplier_store_sources source on source.tenant_id = p_tenant_id and source.supplier_id = supplier.id
     where supplier.tenant_id = p_tenant_id and coalesce(supplier.is_active, true) and nullif(btrim(supplier.website), '') is not null
       and not public.stock_cart_ali_internal(supplier.website, supplier.name)
       and exists (select 1 from public.supplier_credentials credential
                    where credential.tenant_id = p_tenant_id and credential.supplier_id = supplier.id and credential.credential_kind = 'portal_password')
       and not exists (select 1 from public.supplier_catalog_feeds feed
                        where feed.tenant_id = p_tenant_id and feed.supplier_id = supplier.id and feed.enabled)
  ), wanted as materialized (
    select distinct on (product.id) product.id as product_id, product.name as product, btrim(product.supplier_code) as code,
           stores.id as supplier_id, need.need_key, need.label, need.loses, need.worth
      from public.stock_needs_now_internal(p_tenant_id) need
      join stores on stores.id = (need.buy ->> 'supplier_id')::uuid
      join public.products product on product.id = (need.buy ->> 'product_id')::uuid and product.tenant_id = p_tenant_id
     where need.suggest > 0 and char_length(btrim(product.supplier_code)) between 2 and 80
     order by product.id, need.loses desc nulls last, need.need_key
  ), past as materialized (
    select read.* from public.supplier_store_daily_reads read cross join clock
     where read.tenant_id = p_tenant_id and read.day > clock.today - 30
  ), today as materialized (
    select past.supplier_id, count(*) filter (where past.outcome is distinct from 'left' and past.outcome is distinct from 'unreachable') as pages,
           (array_agg(past.outcome order by past.started_at desc) filter (where past.outcome in ('blocked', 'down')))[1] as refused,
           -- Dos seguidas que no se entienden, sin haber leído ninguna hoy, o cuatro: cambió la página. Con una ya leída, el silencio
           -- de su buscador suele ser que no la tiene.
           (array_agg(past.outcome order by past.started_at desc) filter (where past.outcome <> 'left'))[1:case when bool_or(past.outcome = 'read') then 4 else 2 end]
             = array_fill('unreadable'::text, array[case when bool_or(past.outcome = 'read') then 4 else 2 end]) as lost,
           -- La sesión y la red son de cada computador: otro puede tenerlas.
           (array_agg(past.outcome order by past.started_at desc) filter (where past.outcome in ('sign_in', 'unreachable') and past.device = p_device))[1] as not_from_here
      from past cross join clock where past.day = clock.today
     group by past.supplier_id
  ), resting as materialized (
    -- Cada verificación seguida hace descansar más a la tienda: un día, tres, una semana.
    select blocked.supplier_id, max(blocked.day) + (array[1, 3, 7])[least(count(distinct blocked.day), 3)] as until
      from past blocked
     where blocked.outcome = 'blocked'
       and not exists (select 1 from past good where good.supplier_id = blocked.supplier_id and good.outcome = 'read' and good.started_at > blocked.started_at)
     group by blocked.supplier_id
  )
  select wanted.supplier_id, stores.name, stores.website, stores.browser_method, wanted.product_id, wanted.product, wanted.need_key, wanted.label, wanted.code,
         mine.done,
         case when today.refused is not null then today.refused when resting.until > clock.today then 'blocked' when today.lost then 'unreadable'
              when today.not_from_here is not null then today.not_from_here when today.pages >= clock.cap then 'cap' end,
         -- Primero la tienda a la que menos se le ha preguntado hoy; dentro de ella, lo que más pierde si no se pide. Lo que no se pudo
         -- leer los días anteriores va al final: si no, las mismas dos frenarían a la tienda todos los días.
         (row_number() over (order by coalesce(today.pages, 0), before.missed, wanted.loses desc nulls last, wanted.worth desc nulls last, wanted.label, wanted.product_id))::integer
    from clock
   cross join wanted
    join stores on stores.id = wanted.supplier_id
    left join today on today.supplier_id = wanted.supplier_id
    left join resting on resting.supplier_id = wanted.supplier_id
    left join lateral (
      -- Una lectura que se soltó porque alguien volvió se intenta otra vez, no más.
      select coalesce(max(past.outcome) filter (where past.outcome not in ('left', 'sign_in', 'unreachable')),
                      case when count(*) filter (where past.outcome = 'left') >= 2 then 'left' end) as done
        from past where past.product_id = wanted.product_id and past.supplier_id = wanted.supplier_id and past.day = clock.today) mine on true
   cross join lateral (
      select count(*) as missed
        from past where past.product_id = wanted.product_id and past.supplier_id = wanted.supplier_id and past.day < clock.today and past.outcome = 'unreadable'
         and not exists (select 1 from past good where good.product_id = past.product_id and good.supplier_id = past.supplier_id and good.outcome = 'read' and good.started_at > past.started_at)
     ) before
$$;
comment on function public.supplier_store_daily_plan_internal(uuid, text) is
  'Lo que la lista propone hoy de tiendas con la cuenta del taller: qué ya se leyó (done), qué tienda no se toca y por qué (waits), y el orden (turn).';

-- ---------------------------------------------------------------------------
-- 3. El computador pregunta qué leer.

create function public.supplier_store_next_read_v1(p_device text, p_idle_seconds integer)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '8000ms'
as $$
declare
  c_pause constant interval := interval '90 seconds';
  v_now timestamptz := clock_timestamp();
  v_authority record;
  v_today date;
  v_quiet integer;
  v_last record;
  v_next record;
  v_id uuid;
begin
  select authority.tenant_id, authority.actor_user_id into strict v_authority
    from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;
  if char_length(coalesce(p_device, '')) not between 8 and 64 or coalesce(p_idle_seconds, -1) < 0 then
    raise exception 'supplier_store_read_invalid' using errcode = '22023';
  end if;

  if not exists (select 1 from public.company_settings setting
                  where setting.tenant_id = v_authority.tenant_id and setting.key = 'supplier_store_daily' and setting.value = 'on') then
    return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'read', null, 'wait', 21600);
  end if;

  -- Tranquilo: con el taller abierto, diez minutos sin que nadie toque el computador; cerrado, dos.
  v_today := public.tenant_business_date(v_authority.tenant_id, v_now);
  v_quiet := case when exists (select 1 from public.workshop_open_periods_internal(v_authority.tenant_id, v_today, v_today) open
                                where v_now between open.opens_at and open.closes_at) then 600 else 120 end;
  if p_idle_seconds < v_quiet then
    return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'read', null, 'wait', greatest(v_quiet - p_idle_seconds, 60));
  end if;

  -- De a una para todo el taller, aunque haya dos computadores abiertos.
  perform pg_advisory_xact_lock(hashtextextended('supplier_store_daily:' || v_authority.tenant_id, 0));
  update public.supplier_store_daily_reads read set outcome = 'left', finished_at = v_now
   where read.tenant_id = v_authority.tenant_id and read.outcome is null and read.started_at < v_now - interval '4 minutes';
  select read.started_at, read.outcome into v_last from public.supplier_store_daily_reads read
   where read.tenant_id = v_authority.tenant_id order by read.started_at desc limit 1;
  if v_last.started_at is not null and (v_last.outcome is null or v_last.started_at > v_now - c_pause) then
    return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'read', null,
      'wait', case when v_last.outcome is null then 120 else ceil(extract(epoch from v_last.started_at + c_pause - v_now)) + 5 end);
  end if;

  select plan.* into v_next from public.supplier_store_daily_plan_internal(v_authority.tenant_id, p_device) plan
   where plan.done is null and plan.waits is null order by plan.turn limit 1;
  if v_next.product_id is null then
    -- Nada más por hoy. La lista cambia con lo que se vende: se vuelve a mirar en unas horas, o mañana.
    return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'read', null, 'wait', 10800);
  end if;

  insert into public.supplier_store_daily_reads (tenant_id, day, supplier_id, product_id, need_key, code, device, started_by, started_at,
                                                 cost_before, cost_from_before, cost_on_before)
  select v_authority.tenant_id, v_today, v_next.supplier_id, v_next.product_id, v_next.need_key, v_next.code, p_device, v_authority.actor_user_id, v_now,
         member.price_net, member.price_from, member.price_on
    from public.products product
    -- De lo que nunca se compró, la lista toma a quién lo vende de la ficha.
    left join public.stock_need_products member
      on member.tenant_id = v_authority.tenant_id and member.product_id = product.id and coalesce(member.supplier_id, product.supplier_id) = v_next.supplier_id
   where product.id = v_next.product_id and product.tenant_id = v_authority.tenant_id
  returning id into v_id;

  return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'wait', null, 'read', jsonb_build_object(
    'readId', v_id, 'supplierId', v_next.supplier_id, 'supplierName', v_next.supplier, 'website', v_next.website,
    'browserMethod', v_next.browser_method, 'code', v_next.code, 'productName', v_next.product));
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Y dice qué leyó.

create function public.supplier_store_read_done_v1(
  p_read_id uuid,
  p_status text,
  p_offers jsonb default '[]',
  p_origin text default null,
  p_browser_method text default null,
  p_account_session text default null,
  p_reader_version text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '8000ms'
as $$
declare
  v_authority record;
  v_read public.supplier_store_daily_reads%rowtype;
  v_outcome text;
  v_offer jsonb;
  v_offers jsonb;
  v_before numeric;
  v_cost numeric;
  v_from text;
begin
  select authority.tenant_id, authority.actor_user_id into strict v_authority
    from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;
  select * into v_read from public.supplier_store_daily_reads read
   where read.id = p_read_id and read.tenant_id = v_authority.tenant_id and read.started_by = v_authority.actor_user_id for update;
  if v_read.id is null then
    raise exception 'supplier_store_read_invalid' using errcode = '22023';
  end if;
  -- Un reintento de la app no anota dos veces.
  if v_read.outcome is not null then
    return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'outcome', v_read.outcome, 'wait', 90);
  end if;
  if p_offers is null or jsonb_typeof(p_offers) <> 'array' then
    raise exception 'supplier_store_offers_invalid' using errcode = '22023';
  end if;

  -- El código, escrito como en la ficha: con él lo busca el costo.
  select jsonb_agg(case when public.supplier_store_same_code_internal(offer.value ->> 'sku', v_read.code)
                        then jsonb_set(offer.value, '{sku}', to_jsonb(v_read.code)) else offer.value end order by offer.ordinality),
         (jsonb_agg(offer.value order by offer.ordinality) filter (where public.supplier_store_same_code_internal(offer.value ->> 'sku', v_read.code))) -> 0
    into v_offers, v_offer from jsonb_array_elements(p_offers) with ordinality offer;

  v_outcome := case p_status when 'left' then 'left' when 'login_required' then 'sign_in' when 'blocked' then 'blocked' when 'site_down' then 'down'
                             when 'unreachable' then 'unreachable' when 'unreadable' then 'unreadable'
                             -- Sin la cuenta es el precio del público: no sirve.
                             when 'ok' then case when p_account_session is distinct from 'signed_in' then 'sign_in' when v_offer is not null then 'read' else 'unreadable' end
                             when 'no_matches' then case when p_account_session is distinct from 'signed_in' then 'sign_in' else 'not_there' end end;
  if v_outcome is null then
    raise exception 'supplier_store_read_invalid' using errcode = '22023';
  end if;

  if v_outcome in ('read', 'not_there') then
    select (offer.value ->> 'price')::numeric into v_before
      from public.supplier_store_readings reading
     cross join lateral jsonb_array_elements(reading.offers) offer
     where reading.tenant_id = v_authority.tenant_id and reading.supplier_id = v_read.supplier_id and reading.status = 'ok' and reading.account_session = 'signed_in'
       and offer.value ->> 'sku' = v_read.code and jsonb_typeof(offer.value -> 'price') = 'number'
     order by reading.checked_at desc limit 1;
    perform public.assistant_record_supplier_store_reading_v1(
      p_supplier_id => v_read.supplier_id, p_query => v_read.code, p_method => 'erp_browser', p_status => p_status, p_offers => coalesce(v_offers, '[]'::jsonb),
      p_origin => p_origin, p_run_id => null, p_read_by => 'erp_browser', p_browser_method => p_browser_method, p_request_id => v_read.id,
      p_account_session => p_account_session, p_reader_version => p_reader_version);
    select known.price, known.source into v_cost, v_from
      from public.stock_prices_known_internal(v_authority.tenant_id,
             jsonb_build_array(jsonb_build_object('product_id', v_read.product_id, 'supplier_id', v_read.supplier_id))) known;
  end if;

  update public.supplier_store_daily_reads read
     set outcome = v_outcome, finished_at = clock_timestamp(),
         price = case when v_outcome = 'read' and jsonb_typeof(v_offer -> 'price') = 'number' then nullif((v_offer ->> 'price')::numeric, 0) end,
         price_note = case when v_outcome = 'read' then left(v_offer ->> 'priceNote', 40) end,
         in_stock = case when v_outcome = 'read' and jsonb_typeof(v_offer -> 'inStock') = 'boolean' then (v_offer ->> 'inStock')::boolean end,
         quantity = case when v_outcome = 'read' and jsonb_typeof(v_offer -> 'quantity') = 'number' then (v_offer ->> 'quantity')::numeric::integer end,
         price_before = v_before,
         cost_now = v_cost, cost_from_now = v_from
   where read.id = v_read.id;

  -- Entre una página y la otra, de minuto y medio a dos y medio. Si alguien volvió, se le deja un rato.
  return jsonb_build_object('authorityTenantId', v_authority.tenant_id, 'outcome', v_outcome,
                            'wait', case when v_outcome = 'left' then 600 else 90 + floor(random() * 60)::integer end);
end;
$$;

-- «ABC-12», «abc-12 » y «ABC 12» no son lo mismo para la base y sí para quien escribe el código a mano.
create function public.supplier_store_same_code_internal(p_theirs text, p_ours text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select coalesce(nullif(regexp_replace(lower(p_theirs), '\s+', '', 'g'), '') = regexp_replace(lower(p_ours), '\s+', '', 'g'), false)
$$;

revoke all on function public.supplier_store_daily_cap_internal(uuid), public.supplier_store_daily_plan_internal(uuid, text),
                       public.supplier_store_same_code_internal(text, text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_store_next_read_v1(text, integer), public.supplier_store_read_done_v1(uuid, text, jsonb, text, text, text, text)
  from public, anon, service_role;
grant execute on function public.supplier_store_next_read_v1(text, integer), public.supplier_store_read_done_v1(uuid, text, jsonb, text, text, text, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Lo que la tienda dice que le queda cuenta como lo que dice un archivo.

select pg_temp.patch_function('public.stock_prices_known_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($old$  ), known as (
    select goods.product_id, goods.supplier_id, goods.bought_on,$old$,
  $new$  ), shelves as materialized (
    -- Si le queda, según su tienda con la cuenta del taller. Cuántas, sólo cuando lo dice.
    select distinct on (reading.supplier_id, offer.value ->> 'sku') reading.supplier_id, offer.value ->> 'sku' as code,
           (reading.checked_at at time zone zone.name)::date as day,
           case when offer.value ->> 'inStock' = 'false' then 0
                when jsonb_typeof(offer.value -> 'quantity') = 'number' and not (offer.value ->> 'inStock' = 'true' and (offer.value ->> 'quantity')::numeric = 0)
                then (offer.value ->> 'quantity')::numeric::integer end as stock
      from zone
      join public.supplier_store_readings reading on reading.tenant_id = p_tenant_id and reading.status = 'ok'
       and reading.account_session = 'signed_in' and reading.checked_at > clock_timestamp() - interval '3 days'
     cross join lateral jsonb_array_elements(case when jsonb_typeof(reading.offers) = 'array' then reading.offers else '[]'::jsonb end) offer
     where nullif(offer.value ->> 'sku', '') is not null and (jsonb_typeof(offer.value -> 'inStock') = 'boolean' or jsonb_typeof(offer.value -> 'quantity') = 'number')
     order by reading.supplier_id, offer.value ->> 'sku', reading.checked_at desc
  ), known as (
    select goods.product_id, goods.supplier_id, goods.bought_on,$new$),
  jsonb_build_array($old$           files.stock, files.price as file_price, files.day as file_day, stores.price as store_price,$old$,
  $new$           coalesce(files.stock, shelves.stock) as stock, case when files.stock is not null then files.day when shelves.stock is not null then shelves.day end as stock_day,
           files.price as file_price, files.day as file_day, stores.price as store_price,$new$),
  jsonb_build_array($old$      left join stores on stores.supplier_id = goods.supplier_id and stores.code = goods.code$old$,
  $new$      left join stores on stores.supplier_id = goods.supplier_id and stores.code = goods.code
      left join shelves on shelves.supplier_id = goods.supplier_id and shelves.code = goods.code$new$),
  jsonb_build_array($old$round(nullif(p.paid, 0)), p.stock, p.file_day$old$, $new$round(nullif(p.paid, 0)), p.stock, p.stock_day$new$)));
comment on column public.stock_need_products.theirs is 'Cuántas dice su archivo, o su tienda con la cuenta del taller, que le quedan; theirs_on, de cuándo es.';

commit;
