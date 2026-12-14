-- El sitio que no abre desde el equipo de quien pregunta lo lee otro equipo
-- del taller (2026-12-14, R-81).
--
-- Comercial Ciclo, a quien más cámaras le compra el taller, sólo contesta
-- desde Chile: abre desde 9 de 10 equipos en Chile y desde ninguno de 5
-- fuera. El dueño pregunta desde fuera y no va a pagar una VPN; el ERP del
-- taller está abierto día y noche en Chile. Ahora, cuando el navegador del
-- ERP de quien pregunta no alcanza un sitio, el gateway deja aquí el pedido,
-- las apps de la misma tienda lo reciben por el tema de cambios que ya
-- escuchan (`table-changes:<tenant_id>`, sólo el id) y lo toma una, la que sí
-- alcanza el sitio. Lee como siempre, con la sesión de ese equipo, y la
-- lectura vuelve por la base a quien preguntó.
--
--  - Un pedido nombra un proveedor de la tienda y una búsqueda. Nunca una
--    dirección: el sitio sale de la ficha, igual que en el equipo propio.
--  - Lo toma un solo equipo. Uno que no alcanza el sitio no lo toma.
--  - Quien preguntó recibe sólo la lectura del equipo que lo tomó.
--
-- De paso, una lectura «ilegible» deja una muestra de la página (su armazón,
-- sin campos ni guiones): la página de un portal con clave sólo se ve desde
-- el equipo que entra, y sin la muestra no hay cómo arreglar el lector.

begin;

create table public.supplier_store_read_requests (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null,
  query text not null check (char_length(query) between 2 and 120),
  requested_by uuid not null,
  run_id uuid,
  created_at timestamptz not null default clock_timestamp(),
  claim_until timestamptz not null,
  claimed_by uuid,
  claimed_at timestamptz,
  check ((claimed_by is null) = (claimed_at is null)),
  foreign key (tenant_id, supplier_id)
    references public.suppliers(tenant_id, id) on delete cascade
);

comment on table public.supplier_store_read_requests is
  'Pedidos de leer la tienda de un proveedor desde otro equipo de la tienda, '
  'cuando su sitio no abre desde el de quien pregunta. Viven un día.';

create index supplier_store_read_requests_recent_idx
  on public.supplier_store_read_requests (tenant_id, created_at desc);

alter table public.supplier_store_read_requests enable row level security;
revoke all on public.supplier_store_read_requests from public, anon, authenticated;
grant select on public.supplier_store_read_requests to authenticated;
create policy supplier_store_read_requests_tenant_read
  on public.supplier_store_read_requests for select to authenticated
  using (tenant_id = public.user_tenant_id());

-- El aviso a las apps abiertas: sólo el id, por el tema de la tienda.
create trigger table_changes_broadcast_insert after insert on public.supplier_store_read_requests
  referencing new table as changed_rows for each statement
  execute function public.broadcast_table_changes();

-- La muestra de la última página que el navegador no entendió, por proveedor.
alter table public.supplier_store_sources
  add column if not exists unreadable_page jsonb
    check (
      unreadable_page is null
      or (jsonb_typeof(unreadable_page) = 'object' and octet_length(unreadable_page::text) <= 16384)
    ),
  add column if not exists unreadable_page_at timestamptz;

comment on column public.supplier_store_sources.unreadable_page is
  'Armazón de la última página de resultados que el lector no entendió: '
  'ruta, título y etiquetas con textos cortos. Sin campos ni guiones.';

-- ---------------------------------------------------------------------------
-- La cuenta del taller con un proveedor: si existe y si vale la pena intentar
-- el ingreso. La misma regla de `assistant_supplier_stock_v1`; una prueba
-- compara las dos respuestas.
-- ---------------------------------------------------------------------------
create or replace function public.supplier_account_state_internal_v1(
  p_tenant_id uuid,
  p_supplier_id uuid
)
returns table (has_account boolean, sign_in_may_be_tried boolean)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select
    account.has_account,
    account.has_account and not coalesce(
      source.account_sign_in_failed_at > clock_timestamp() - interval '6 hours'
      and account.changed_at <= source.account_sign_in_failed_at,
      false
    )
  from (
    select count(*) > 0 as has_account, max(credential.updated_at) as changed_at
    from public.supplier_credentials credential
    where credential.tenant_id = p_tenant_id
      and credential.supplier_id = p_supplier_id
      and credential.credential_kind = 'portal_password'
  ) account
  left join public.supplier_store_sources source
    on source.tenant_id = p_tenant_id and source.supplier_id = p_supplier_id
$$;

revoke all on function public.supplier_account_state_internal_v1(uuid, uuid)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. Pedirlo
-- ---------------------------------------------------------------------------
create or replace function public.assistant_request_supplier_read_v1(
  p_supplier_id uuid,
  p_query text,
  p_run_id uuid default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '3000ms'
as $$
declare
  v_authority record;
  v_id uuid;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if p_supplier_id is null
    or char_length(btrim(coalesce(p_query, ''))) not between 2 and 120
  then
    raise exception 'supplier_read_request_invalid' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.suppliers supplier
    where supplier.tenant_id = v_authority.tenant_id
      and supplier.id = p_supplier_id
      and coalesce(supplier.is_active, true)
      and nullif(btrim(supplier.website), '') is not null
  ) then
    raise exception 'supplier_not_found' using errcode = '42501';
  end if;

  -- Un pedido viejo no le sirve a nadie: la lectura quedó en su tabla.
  delete from public.supplier_store_read_requests request
  where request.tenant_id = v_authority.tenant_id
    and request.created_at < clock_timestamp() - interval '1 day';

  -- Un freno: cada pedido abre un navegador en otro equipo.
  if (
    select count(*) from public.supplier_store_read_requests request
    where request.tenant_id = v_authority.tenant_id
      and request.created_at > clock_timestamp() - interval '10 minutes'
  ) >= 40 then
    return jsonb_build_object(
      'authorityTenantId', v_authority.tenant_id, 'requestId', null
    );
  end if;

  insert into public.supplier_store_read_requests (
    tenant_id, supplier_id, query, requested_by, run_id, claim_until
  ) values (
    v_authority.tenant_id, p_supplier_id, btrim(p_query),
    v_authority.actor_user_id, p_run_id, clock_timestamp() + interval '30 seconds'
  )
  returning id into v_id;

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id, 'requestId', v_id
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Verlo y tomarlo. Sin `p_claim` dice qué hay que leer, para que el equipo
-- compruebe si alcanza el sitio; con `p_claim` lo toma, y sólo uno lo
-- consigue. Sin id, el pedido abierto más antiguo: lo que pregunta un equipo
-- que vuelve de un corte.
-- ---------------------------------------------------------------------------
create or replace function public.assistant_supplier_read_request_v1(
  p_request_id uuid default null,
  p_claim boolean default false
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '3000ms'
as $$
declare
  v_authority record;
  v_id uuid := p_request_id;
  v_request jsonb;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if v_id is null then
    if coalesce(p_claim, false) then
      raise exception 'supplier_read_request_invalid' using errcode = '22023';
    end if;
    select request.id into v_id
    from public.supplier_store_read_requests request
    where request.tenant_id = v_authority.tenant_id
      and request.claimed_at is null
      and request.claim_until > clock_timestamp()
    order by request.created_at
    limit 1;
  end if;

  if coalesce(p_claim, false) then
    update public.supplier_store_read_requests request
    set claimed_by = v_authority.actor_user_id, claimed_at = clock_timestamp()
    where request.id = v_id
      and request.tenant_id = v_authority.tenant_id
      and request.claimed_at is null
      and request.claim_until > clock_timestamp();
    if not found then
      return jsonb_build_object(
        'authorityTenantId', v_authority.tenant_id, 'request', null
      );
    end if;
  end if;

  select jsonb_build_object(
    'requestId', request.id,
    'supplierId', supplier.id,
    'supplierName', supplier.name,
    'website', nullif(btrim(supplier.website), ''),
    'browserMethod', source.browser_method,
    'query', request.query,
    'hasAccount', account.has_account,
    'accountSignInMayBeTried', account.sign_in_may_be_tried
  )
  into v_request
  from public.supplier_store_read_requests request
  join public.suppliers supplier
    on supplier.tenant_id = request.tenant_id and supplier.id = request.supplier_id
  left join public.supplier_store_sources source
    on source.tenant_id = supplier.tenant_id and source.supplier_id = supplier.id
  cross join lateral public.supplier_account_state_internal_v1(
    supplier.tenant_id, supplier.id
  ) account
  where request.id = v_id
    and request.tenant_id = v_authority.tenant_id
    and (
      coalesce(p_claim, false)
      or (request.claimed_at is null and request.claim_until > clock_timestamp())
    );

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id, 'request', v_request
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Recogerlo. Lo que el equipo propio anotó, como siempre; y en un pedido a
-- otro equipo, sólo la lectura del que lo tomó, del proveedor pedido.
-- ---------------------------------------------------------------------------
create or replace function public.assistant_supplier_browser_readings_v1(
  p_request_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '2000ms'
as $$
declare
  v_authority record;
  v_request public.supplier_store_read_requests%rowtype;
  v_elsewhere boolean;
  v_items jsonb;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if p_request_id is null then
    raise exception 'supplier_browser_request_invalid' using errcode = '22023';
  end if;

  select * into v_request
  from public.supplier_store_read_requests request
  where request.id = p_request_id
    and request.tenant_id = v_authority.tenant_id
    and request.requested_by = v_authority.actor_user_id;
  v_elsewhere := found;

  select coalesce(jsonb_agg(item order by item ->> 'checkedAt'), '[]'::jsonb)
  into v_items
  from (
    select distinct on (reading.supplier_id) jsonb_build_object(
      'entityId', reading.supplier_id,
      'method', reading.method,
      'browserMethod', reading.browser_method,
      'status', reading.status,
      'accountSession', reading.account_session,
      'offers', reading.offers,
      'checkedAt', reading.checked_at
    ) as item
    from public.supplier_store_readings reading
    where reading.request_id = p_request_id
      and reading.tenant_id = v_authority.tenant_id
      and reading.read_by = 'erp_browser'
      and case
        when v_elsewhere then reading.created_by = v_request.claimed_by
          and reading.supplier_id = v_request.supplier_id
        else reading.created_by = v_authority.actor_user_id
      end
    order by reading.supplier_id, reading.checked_at desc
  ) latest;

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id,
    'items', v_items
  ) || case
    when v_elsewhere then jsonb_build_object('claimed', v_request.claimed_at is not null)
    else '{}'::jsonb
  end;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. La muestra de una página que no se entendió.
-- ---------------------------------------------------------------------------
create or replace function public.assistant_note_unreadable_supplier_page_v1(
  p_supplier_id uuid,
  p_page jsonb
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '3000ms'
as $$
declare
  v_authority record;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if p_page is null or jsonb_typeof(p_page) <> 'object'
    or octet_length(p_page::text) > 16384
  then
    raise exception 'supplier_unreadable_page_invalid' using errcode = '22023';
  end if;

  -- Sólo donde ya hay una lectura anotada: la muestra explica esa falla.
  update public.supplier_store_sources source
  set unreadable_page = p_page, unreadable_page_at = clock_timestamp()
  where source.tenant_id = v_authority.tenant_id
    and source.supplier_id = p_supplier_id;

  return jsonb_build_object('recorded', found);
end;
$$;

revoke all on function public.assistant_request_supplier_read_v1(uuid, text, uuid) from public, anon;
grant execute on function public.assistant_request_supplier_read_v1(uuid, text, uuid) to authenticated;
revoke all on function public.assistant_supplier_read_request_v1(uuid, boolean) from public, anon;
grant execute on function public.assistant_supplier_read_request_v1(uuid, boolean) to authenticated;
revoke all on function public.assistant_supplier_browser_readings_v1(uuid) from public, anon;
grant execute on function public.assistant_supplier_browser_readings_v1(uuid) to authenticated;
revoke all on function public.assistant_note_unreadable_supplier_page_v1(uuid, jsonb) from public, anon;
grant execute on function public.assistant_note_unreadable_supplier_page_v1(uuid, jsonb) to authenticated;

commit;
