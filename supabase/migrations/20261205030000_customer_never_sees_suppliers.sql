-- Lo que un cliente ve de un producto no nombra a quien se lo vendió a la
-- tienda (2026-12-04).
--
-- El coworker vio en la vitrina del inicio una luz con su proveedor escrito
-- como marca, y el dueño: «ese tipo de inconsistencias no pueden ocurrir…
-- el cliente no puede saber» de qué tienda o importadora viene un producto.
-- Ese día, medido: 123 productos tenían de marca el nombre de un proveedor
-- (114 por la fila de marca), 65 lo llevaban en el nombre (34 en la web) y 7
-- en el nombre web; ese nombre sale también en presupuestos, pedidos,
-- Merchant, el catálogo de WhatsApp y la búsqueda de la tienda.
--
-- La raíz: la regla vivía en el código de cada pantalla (una lista fija de
-- cinco palabras), y la vitrina, hecha después, dibujaba la marca sin
-- pasar por ella. Ahora vive en la base, al guardar el producto, para
-- todos sus caminos, y sale de la tabla de proveedores: ningún nombre de
-- proveedor se escribe en este repositorio, que es público.
--
-- La regla: al guardar un producto se quitan de sus textos para el cliente
-- (nombre, nombre web, descripciones, títulos y textos de Google y Merchant,
-- catálogo de WhatsApp, modelo, términos de búsqueda, etiquetas) el nombre y
-- los otros nombres de cada proveedor que le ha vendido productos a la
-- tienda, con y sin espacios, con o sin tildes, y las tiendas en línea
-- conocidas; y una marca, un fabricante o una marca para Merchant que son
-- sólo eso quedan vacíos. Del nombre se deduce también su palabra propia
-- cuando lo demás es de tienda («X Bikes», «Bicicletas X», «X Imports»),
-- salvo que esa palabra sea una marca del catálogo: «X Chile» no se acorta,
-- porque así se llaman los representantes de las marcas.
--
-- No se toca a un proveedor cuyo nombre es también la marca de lo que vende
-- (`is_also_brand`, el interruptor de su ficha en el ERP). Un nombre de
-- producto que es sólo un proveedor no se puede escribir: se pide nombrar el
-- producto. Cuando cambia el nombre, los otros nombres o el interruptor de un
-- proveedor, se limpia al tiro lo que ya lo nombraba.

set local lock_timeout = '5s';

alter table public.suppliers
  add column if not exists is_also_brand boolean not null default false;

comment on column public.suppliers.is_also_brand is
  'El nombre del proveedor es también la marca de lo que vende, y puede '
  'mostrarse al cliente. Si no, su nombre nunca llega al cliente: se quita '
  'de los textos de cada producto al guardarlo (2026-12-04).';

-- `authenticated` lee `suppliers` columna por columna: la nueva también.
grant select (is_also_brand) on public.suppliers to authenticated;

-- Lo que un producto tenía antes de que la regla lo limpiara, por si hay que
-- volver.
create table if not exists private.products_supplier_text_archive_20261205 (
  product_id uuid not null,
  tenant_id uuid not null,
  name text,
  website_name text,
  description text,
  website_description text,
  website_seo_title text,
  website_seo_description text,
  website_merchant_title text,
  website_merchant_description text,
  website_merchant_brand text,
  whatsapp_catalog_title text,
  whatsapp_catalog_description text,
  brand text,
  brand_id uuid,
  manufacturer text,
  model text,
  website_search_terms text[],
  tags text[],
  archived_at timestamptz not null default now()
);

revoke all on table private.products_supplier_text_archive_20261205 from public;

-- Las palabras que un cliente no debe leer, como una expresión regular de
-- palabras enteras. Son los proveedores con productos (y el de este
-- producto), salvo los que son también marca, y las tiendas en línea
-- conocidas. Sólo cuentan los proveedores con productos: los de servicios
-- (luz, banco, correo) tienen nombres de palabras comunes. Nunca se expone:
-- el esquema `private` no lo sirve la API.
create or replace function private.supplier_words_v1(
  p_tenant_id uuid,
  p_extra_supplier_id uuid default null
)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  with sup as (
    -- The supplier's name and the others it is known by (`aliases`, the
    -- names its invoices use), without accents.
    select known.is_name,
           regexp_replace(
             btrim(translate(lower(known.name), 'áéíóúüñÁÉÍÓÚÜÑ', 'aeiouunaeiouun')),
             '\s+', ' ', 'g') as n
    from public.suppliers s
    cross join lateral (
      select s.name as name, true as is_name
      union all
      select alias, false from unnest(coalesce(s.aliases, '{}'::text[])) alias
    ) known
    where s.tenant_id = p_tenant_id
      and not s.is_also_brand
      and (s.id = p_extra_supplier_id
           or exists (
             select 1 from public.products p
             where p.tenant_id = p_tenant_id and p.supplier_id = s.id))
  ),
  brands as (
    select regexp_replace(
             btrim(translate(lower(b.name), 'áéíóúüñÁÉÍÓÚÜÑ', 'aeiouunaeiouun')),
             '\s+', ' ', 'g') as n
    from public.product_brands b
    where b.tenant_id = p_tenant_id or b.tenant_id is null
  ),
  variants as (
    select n as w from sup where length(n) >= 3
    union
    select replace(n, ' ', '') from sup where n like '% %'
    union
    -- «X Bikes», «Bicicletas X»: X alone, unless X is a brand of the catalog.
    select c.core
    from (
      select n,
             regexp_replace(n,
               '^(bicicletas|bicicleta|bikes|bike|cycles|cycle|store|imports|import|comercial)\s+'
               '|\s+(bicicletas|bicicleta|bikes|bike|cycles|cycle|store|imports|import)$',
               '', 'g') as core
      from sup
      where is_name
    ) c
    where c.core <> c.n
      and c.core ~ '^[a-z0-9]{3,}$'
      and not exists (select 1 from brands b where b.n = c.core)
    union
    select unnest(array['aliexpress', 'ali express', 'alibaba', 'mercado libre',
                        'mercadolibre', 'temu', 'shein', 'amazon'])
  ),
  patterns as (
    -- Each word as a pattern: its symbols escaped, any accent of its vowels
    -- and «ñ» accepted, and any run of spaces where it has one.
    select w, replace(accents.p, ' ', '\s+') as p
    from variants,
    lateral (
      select regexp_replace(regexp_replace(regexp_replace(regexp_replace(
             regexp_replace(regexp_replace(
               regexp_replace(w, '([.^$*+?()\[\]{}|\\-])', '\\\1', 'g'),
               'a', '[aáÁ]', 'g'), 'e', '[eéÉ]', 'g'), 'i', '[iíÍ]', 'g'),
               'o', '[oóÓ]', 'g'), 'u', '[uúüÚÜ]', 'g'), 'n', '[nñÑ]', 'g') as p
    ) accents
  )
  select '\m(' || string_agg(p, '|' order by length(w) desc, w) || ')\M'
  from patterns
$$;

-- [p_text] without the words of [p_rx], and without what their removal
-- leaves behind (empty brackets, doubled spaces, a separator at an end). A
-- text without those words comes back exactly as it was; one that was only
-- those words, as null.
create or replace function private.without_supplier_words_v1(
  p_text text,
  p_rx text
)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v text;
begin
  if p_text is null or p_rx is null or p_text !~* p_rx then
    return p_text;
  end if;
  v := regexp_replace(p_text, p_rx, '', 'gi');
  v := regexp_replace(v, '\(\s*\)|\[\s*\]', '', 'g');
  v := regexp_replace(v, '[ \t]{2,}', ' ', 'g');
  v := regexp_replace(v, '[ \t]+([,.;:)\]])', '\1', 'g');
  v := regexp_replace(v, '^[\s,;:/–—-]+|[\s,;:/–—-]+$', '', 'g');
  v := btrim(v);
  return case when v ~ '[[:alnum:]]' then v end;
end
$$;

-- A brand, maker or Merchant brand that is only a supplier is no brand.
create or replace function private.without_supplier_brand_v1(
  p_text text,
  p_rx text
)
returns text
language sql
immutable
set search_path = ''
as $$
  select private.without_supplier_words_v1(p_text, p_rx)
$$;

create or replace function private.keep_suppliers_private_v1()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rx text;
  cleaned text;
  brand_row_name text;
begin
  -- Nothing a customer reads changed and nobody asked to clean again: what
  -- was saved is already clean, because a change of a supplier cleans what
  -- names it (`clean_supplier_words_v1`). A save of the whole row, a stock
  -- or price change, costs nothing here.
  if tg_op = 'UPDATE'
     and coalesce(current_setting('vinabike.clean_supplier_words', true), '')
         <> 'on'
     and new.supplier_id is not distinct from old.supplier_id
     and (new.name, new.website_name, new.description, new.website_description,
          new.website_seo_title, new.website_seo_description,
          new.website_merchant_title, new.website_merchant_description,
          new.website_merchant_brand, new.whatsapp_catalog_title,
          new.whatsapp_catalog_description, new.brand, new.brand_id,
          new.manufacturer, new.model, new.website_search_terms, new.tags)
         is not distinct from
         (old.name, old.website_name, old.description, old.website_description,
          old.website_seo_title, old.website_seo_description,
          old.website_merchant_title, old.website_merchant_description,
          old.website_merchant_brand, old.whatsapp_catalog_title,
          old.whatsapp_catalog_description, old.brand, old.brand_id,
          old.manufacturer, old.model, old.website_search_terms, old.tags)
  then
    return new;
  end if;

  rx := private.supplier_words_v1(new.tenant_id, new.supplier_id);
  if rx is null then
    return new;
  end if;

  cleaned := private.without_supplier_words_v1(new.name, rx);
  if cleaned is null and new.name is not null then
    -- Typed now: the product needs a name of its own. Already there (the
    -- cleanup of what existed): it stays until someone names it.
    if tg_op = 'INSERT' or new.name is distinct from old.name then
      raise exception using
        errcode = 'check_violation',
        message = 'El nombre de este producto es sólo el de un proveedor: '
                  'escribe qué es. El cliente nunca ve de dónde se compra.';
    end if;
  else
    new.name := cleaned;
  end if;

  new.website_name := private.without_supplier_words_v1(new.website_name, rx);
  new.description := private.without_supplier_words_v1(new.description, rx);
  new.website_description :=
    private.without_supplier_words_v1(new.website_description, rx);
  new.website_seo_title :=
    private.without_supplier_words_v1(new.website_seo_title, rx);
  new.website_seo_description :=
    private.without_supplier_words_v1(new.website_seo_description, rx);
  new.website_merchant_title :=
    private.without_supplier_words_v1(new.website_merchant_title, rx);
  new.website_merchant_description :=
    private.without_supplier_words_v1(new.website_merchant_description, rx);
  new.whatsapp_catalog_title :=
    private.without_supplier_words_v1(new.whatsapp_catalog_title, rx);
  new.whatsapp_catalog_description :=
    private.without_supplier_words_v1(new.whatsapp_catalog_description, rx);
  new.model := private.without_supplier_words_v1(new.model, rx);
  new.brand := private.without_supplier_brand_v1(new.brand, rx);
  new.manufacturer := private.without_supplier_brand_v1(new.manufacturer, rx);
  new.website_merchant_brand :=
    private.without_supplier_brand_v1(new.website_merchant_brand, rx);

  if new.brand_id is not null then
    select b.name into brand_row_name
    from public.product_brands b
    where b.id = new.brand_id;
    if brand_row_name is not null
       and private.without_supplier_brand_v1(brand_row_name, rx) is null then
      new.brand_id := null;
    end if;
  end if;

  if new.website_search_terms is not null then
    new.website_search_terms := array(
      select c
      from unnest(new.website_search_terms) with ordinality as t(term, i),
           lateral (select private.without_supplier_words_v1(t.term, rx) as c) x
      where x.c is not null
      order by t.i);
  end if;
  if new.tags is not null then
    new.tags := array(
      select c
      from unnest(new.tags) with ordinality as t(tag, i),
           lateral (select private.without_supplier_words_v1(t.tag, rx) as c) x
      where x.c is not null
      order by t.i);
  end if;
  return new;
end
$$;

drop trigger if exists trg_products_keep_suppliers_private on public.products;
create trigger trg_products_keep_suppliers_private
before insert or update of name, website_name, description, website_description,
  website_seo_title, website_seo_description, website_merchant_title,
  website_merchant_description, website_merchant_brand, whatsapp_catalog_title,
  whatsapp_catalog_description, brand, brand_id, manufacturer, model,
  website_search_terms, tags, supplier_id
on public.products
for each row execute function private.keep_suppliers_private_v1();

-- Cleans every product of [p_tenant_id] that names a supplier today, and
-- says how many. A supplier's change calls it; so does the cleanup of what
-- existed, once the suppliers that are also brands are marked.
create or replace function private.clean_supplier_words_v1(p_tenant_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  rx text := private.supplier_words_v1(p_tenant_id);
  v_count integer := 0;
begin
  if rx is null then
    return 0;
  end if;
  perform set_config('vinabike.clean_supplier_words', 'on', true);
  update public.products p
  set name = p.name
  where p.tenant_id = p_tenant_id
    and concat_ws(' ', p.name, p.website_name, p.description,
          p.website_description, p.website_seo_title, p.website_seo_description,
          p.website_merchant_title, p.website_merchant_description,
          p.website_merchant_brand, p.whatsapp_catalog_title,
          p.whatsapp_catalog_description, p.brand, p.manufacturer, p.model,
          array_to_string(p.website_search_terms, ' '),
          array_to_string(p.tags, ' '),
          (select b.name from public.product_brands b where b.id = p.brand_id))
        ~* rx;
  get diagnostics v_count = row_count;
  perform set_config('vinabike.clean_supplier_words', '', true);
  return v_count;
end
$$;

-- A supplier renamed, given other names or no longer counted as a brand: the
-- products that already name it are cleaned at once, not at their next save.
create or replace function private.reclean_products_for_suppliers_v1()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.name is not distinct from old.name
     and new.aliases is not distinct from old.aliases
     and new.is_also_brand is not distinct from old.is_also_brand then
    return null;
  end if;
  perform private.clean_supplier_words_v1(new.tenant_id);
  return null;
end
$$;

drop trigger if exists trg_suppliers_keep_names_private on public.suppliers;
create trigger trg_suppliers_keep_names_private
after update of name, aliases, is_also_brand on public.suppliers
for each row execute function private.reclean_products_for_suppliers_v1();

-- The switch of the supplier's profile. Any active member, like the other
-- narrow supplier commands; the table stays closed to the client.
create or replace function public.update_supplier_is_also_brand(
  p_tenant_id uuid,
  p_supplier_id uuid,
  p_is_also_brand boolean
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_row public.suppliers%rowtype;
begin
  if v_role <> 'service_role'
     and not public.is_active_tenant_member(p_tenant_id) then
    raise exception 'Active tenant membership required'
      using errcode = '42501';
  end if;
  if p_is_also_brand is null then
    raise exception 'is_also_brand is required' using errcode = '22004';
  end if;

  update public.suppliers
     set is_also_brand = p_is_also_brand,
         updated_at = now()
   where tenant_id = p_tenant_id
     and id = p_supplier_id
  returning * into v_row;

  if not found then
    raise exception 'Supplier not found in tenant' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'is_also_brand', v_row.is_also_brand
  );
end;
$function$;

revoke all on function public.update_supplier_is_also_brand(uuid, uuid, boolean)
  from public, anon;
grant execute on function public.update_supplier_is_also_brand(uuid, uuid, boolean)
  to authenticated, service_role;

-- The profile reads the switch with everything else (one read per profile).
-- Definition as read with pg_get_viewdef on 2026-12-04 (equal to
-- 20260917160000) plus `supplier.is_also_brand`, at the end: `create or
-- replace view` only takes new columns there, and does not keep
-- `security_invoker` unless it is written again.
create or replace view public.supplier_profile_read_model
with (security_invoker = true) as
 WITH tenant_business_dates AS MATERIALIZED (
         SELECT date_supplier.tenant_id,
            tenant_business_date(date_supplier.tenant_id) AS effective_business_date
           FROM suppliers date_supplier
          WHERE COALESCE(auth.jwt() ->> 'role'::text, auth.role(), ''::text) = 'service_role'::text OR COALESCE(auth.jwt() ->> 'role'::text, auth.role(), ''::text) = ''::text AND (SESSION_USER = ANY (ARRAY['postgres'::name, 'supabase_admin'::name])) OR is_active_tenant_member(date_supplier.tenant_id)
          GROUP BY date_supplier.tenant_id
        )
 SELECT supplier.tenant_id,
    supplier.id AS supplier_id,
    business_date.effective_business_date,
    supplier.party_id,
    COALESCE(party.party_kind, 'other'::text) AS party_kind,
    COALESCE(party.display_name, supplier.name) AS display_name,
    COALESCE(party.legal_name, supplier.legal_name) AS legal_name,
    COALESCE(party.trade_name, supplier.trade_name) AS trade_name,
    party.country_code,
    party.notes AS party_notes,
    COALESCE(party.metadata, '{}'::jsonb) AS party_metadata,
    identifier.identifier_id AS tax_identifier_id,
    identifier.tax_identifier,
    identifier.tax_country_code,
    supplier.is_active,
    supplier.email,
    supplier.phone,
    supplier.website,
    supplier.contact_person,
    supplier.address,
    supplier.city,
    supplier.region,
    supplier.comuna,
    supplier.type AS legacy_type,
    supplier.payment_terms,
    supplier.notes,
    supplier.aliases,
    supplier.default_tax_treatment,
    has_supplier_portal_credential(supplier.tenant_id, supplier.id) AS has_portal_credential,
    relationship_summary.service_relationship_summary,
    COALESCE(roles.items, '[]'::jsonb) AS relationship_roles,
    COALESCE(capabilities.items, '[]'::jsonb) AS relationship_capabilities,
    COALESCE(tags.items, '[]'::jsonb) AS relationship_tags,
    COALESCE(engagements.active_count, 0::bigint) AS active_engagement_count,
    COALESCE(policies.active_count, 0::bigint) AS active_policy_count,
    COALESCE(activity.recognized_document_count, 0::bigint) AS recognized_document_count,
    COALESCE(data_issues.pending_count, 0::bigint) AS validation_issue_count,
    COALESCE(data_issues.items, '[]'::jsonb) AS validation_incidents,
        CASE
            WHEN COALESCE(data_issues.pending_count, 0::bigint) > 0 THEN 'partial'::text
            ELSE 'known'::text
        END AS data_completeness_status,
        CASE
            WHEN COALESCE(activity.recognized_document_count, 0::bigint) = 0 THEN 'not_applicable'::text
            WHEN (COALESCE(roles.confirmed_count, 0::bigint) + COALESCE(capabilities.confirmed_count, 0::bigint) + COALESCE(tags.confirmed_count, 0::bigint)) = 0 THEN 'unclassified'::text
            ELSE 'classified'::text
        END AS classification_status,
        CASE
            WHEN COALESCE(activity.recognized_document_count, 0::bigint) = 0 THEN 'not_applicable'::text
            WHEN COALESCE(policies.active_count, 0::bigint) = 0 THEN 'missing_policy'::text
            ELSE 'configured'::text
        END AS accounting_policy_status,
    supplier.created_at,
    supplier.updated_at,
    has_supplier_credential_reference(supplier.tenant_id, supplier.id) AS has_credential_reference,
    supplier.image_url,
    supplier.is_also_brand
   FROM suppliers supplier
     JOIN tenant_business_dates business_date ON business_date.tenant_id = supplier.tenant_id
     LEFT JOIN external_parties party ON party.tenant_id = supplier.tenant_id AND party.id = supplier.party_id
     LEFT JOIN LATERAL ( SELECT id.id AS identifier_id,
            COALESCE(id.display_value, id.normalized_value) AS tax_identifier,
            id.country_code AS tax_country_code
           FROM external_party_identifiers id
          WHERE id.tenant_id = supplier.tenant_id AND id.party_id = supplier.party_id AND id.identifier_kind = 'tax_id'::text AND id.valid_from <= business_date.effective_business_date AND (id.valid_to IS NULL OR id.valid_to >= business_date.effective_business_date)
          ORDER BY id.is_primary DESC, id.valid_from DESC, id.id
         LIMIT 1) identifier ON true
     LEFT JOIN LATERAL ( SELECT jsonb_agg(jsonb_build_object('id', role.id, 'definition_id', definition.id, 'code', role.role_code, 'label', definition.label, 'valid_from', role.valid_from, 'valid_to', role.valid_to, 'source', role.assignment_source, 'metadata', role.metadata) ORDER BY role.role_code) AS items,
            count(*) AS confirmed_count
           FROM supplier_relationship_roles role
             JOIN supplier_role_definitions definition ON definition.tenant_id = role.tenant_id AND definition.code = role.role_code
          WHERE role.tenant_id = supplier.tenant_id AND role.supplier_id = supplier.id AND role.assignment_source <> 'observed'::text AND role.valid_from <= business_date.effective_business_date AND (role.valid_to IS NULL OR role.valid_to >= business_date.effective_business_date)) roles ON true
     LEFT JOIN LATERAL ( SELECT jsonb_agg(jsonb_build_object('id', capability.id, 'definition_id', definition.id, 'code', capability.capability_code, 'label', definition.label, 'valid_from', capability.valid_from, 'valid_to', capability.valid_to, 'source', capability.assignment_source, 'metadata', capability.metadata) ORDER BY capability.capability_code) AS items,
            count(*) AS confirmed_count
           FROM supplier_relationship_capabilities capability
             JOIN supplier_capability_definitions definition ON definition.tenant_id = capability.tenant_id AND definition.code = capability.capability_code
          WHERE capability.tenant_id = supplier.tenant_id AND capability.supplier_id = supplier.id AND capability.assignment_source <> 'observed'::text AND capability.valid_from <= business_date.effective_business_date AND (capability.valid_to IS NULL OR capability.valid_to >= business_date.effective_business_date)) capabilities ON true
     LEFT JOIN LATERAL ( SELECT jsonb_agg(jsonb_build_object('id', tag.id, 'definition_id', definition.id, 'code', tag.tag_code, 'label', definition.label, 'valid_from', tag.valid_from, 'valid_to', tag.valid_to, 'source', tag.assignment_source, 'metadata', tag.metadata) ORDER BY definition.label, tag.tag_code) AS items,
            count(*) AS confirmed_count
           FROM supplier_relationship_tags tag
             JOIN supplier_tag_definitions definition ON definition.tenant_id = tag.tenant_id AND definition.code = tag.tag_code
          WHERE tag.tenant_id = supplier.tenant_id AND tag.supplier_id = supplier.id AND tag.assignment_source <> 'observed'::text AND tag.valid_from <= business_date.effective_business_date AND (tag.valid_to IS NULL OR tag.valid_to >= business_date.effective_business_date)) tags ON true
     LEFT JOIN LATERAL ( SELECT
                CASE
                    WHEN summary.relationship_count = 0 THEN NULL::text
                    WHEN summary.relationship_count = 1 THEN summary.first_label
                    ELSE ((summary.first_label || ' y '::text) || ((summary.relationship_count - 1)::text)) || ' más'::text
                END AS service_relationship_summary
           FROM ( SELECT count(*)::integer AS relationship_count,
                    (array_agg(engagement.name ||
                        CASE
                            WHEN site.id IS NULL THEN ''::text
                            ELSE ' · '::text || site.name
                        END ORDER BY engagement.name, engagement.id))[1] AS first_label
                   FROM supplier_engagements engagement
                     LEFT JOIN business_sites site ON site.tenant_id = engagement.tenant_id AND site.id = engagement.site_id
                  WHERE engagement.tenant_id = supplier.tenant_id AND engagement.supplier_id = supplier.id AND engagement.status = 'active'::text AND (engagement.starts_on IS NULL OR engagement.starts_on <= business_date.effective_business_date) AND (engagement.ends_on IS NULL OR engagement.ends_on >= business_date.effective_business_date) AND (EXISTS ( SELECT 1
                           FROM supplier_engagement_versions version
                          WHERE version.tenant_id = engagement.tenant_id AND version.engagement_id = engagement.id AND version.effective_from <= business_date.effective_business_date AND (version.effective_to IS NULL OR version.effective_to >= business_date.effective_business_date)))) summary) relationship_summary ON true
     LEFT JOIN LATERAL ( SELECT count(*) AS active_count
           FROM supplier_engagements engagement
          WHERE engagement.tenant_id = supplier.tenant_id AND engagement.supplier_id = supplier.id AND engagement.status = 'active'::text AND (engagement.starts_on IS NULL OR engagement.starts_on <= business_date.effective_business_date) AND (engagement.ends_on IS NULL OR engagement.ends_on >= business_date.effective_business_date) AND (EXISTS ( SELECT 1
                   FROM supplier_engagement_versions version
                  WHERE version.tenant_id = engagement.tenant_id AND version.engagement_id = engagement.id AND version.effective_from <= business_date.effective_business_date AND (version.effective_to IS NULL OR version.effective_to >= business_date.effective_business_date)))) engagements ON true
     LEFT JOIN LATERAL ( SELECT count(*) AS active_count
           FROM supplier_accounting_policies policy
          WHERE policy.tenant_id = supplier.tenant_id AND policy.supplier_id = supplier.id AND policy.status = 'active'::text AND (EXISTS ( SELECT 1
                   FROM supplier_accounting_policy_versions version
                  WHERE version.tenant_id = policy.tenant_id AND version.policy_id = policy.id AND version.effective_from <= business_date.effective_business_date AND (version.effective_to IS NULL OR version.effective_to >= business_date.effective_business_date)))) policies ON true
     LEFT JOIN LATERAL ( SELECT (( SELECT count(*) AS count
                   FROM purchase_invoices invoice
                  WHERE invoice.tenant_id = supplier.tenant_id AND invoice.supplier_id = supplier.id AND (invoice.status = ANY (ARRAY['confirmed'::text, 'received'::text, 'paid'::text])))) + (( SELECT count(*) AS count
                   FROM expenses expense
                  WHERE expense.tenant_id = supplier.tenant_id AND expense.supplier_id = supplier.id AND expense.posting_status = 'posted'::text)) AS recognized_document_count) activity ON true
     LEFT JOIN LATERAL ( SELECT count(*) AS pending_count,
            jsonb_agg(jsonb_build_object('code', candidate.issue_code, 'severity', candidate.severity, 'scope_type', candidate.scope_type, 'scope_id', COALESCE(candidate.scope_id, candidate.supplier_id), 'related_code', candidate.related_code, 'field_key', candidate.field_key, 'display_reason', candidate.display_reason, 'source', candidate.issue_source, 'status', candidate.status) ORDER BY candidate.severity DESC, candidate.issue_code, candidate.id) AS items
           FROM supplier_data_quality_candidates candidate
          WHERE candidate.tenant_id = supplier.tenant_id AND candidate.supplier_id = supplier.id AND candidate.status = 'pending'::text) data_issues ON true;

-- What each product says today, before anything is cleaned: marking which
-- suppliers are also brands (a data change, after this) cleans what exists.
with words as (
  select t.id as tenant_id, private.supplier_words_v1(t.id) as rx
  from public.tenants t
)
insert into private.products_supplier_text_archive_20261205 (
  product_id, tenant_id, name, website_name, description, website_description,
  website_seo_title, website_seo_description, website_merchant_title,
  website_merchant_description, website_merchant_brand, whatsapp_catalog_title,
  whatsapp_catalog_description, brand, brand_id, manufacturer, model,
  website_search_terms, tags)
select p.id, p.tenant_id, p.name, p.website_name, p.description,
  p.website_description, p.website_seo_title, p.website_seo_description,
  p.website_merchant_title, p.website_merchant_description,
  p.website_merchant_brand, p.whatsapp_catalog_title,
  p.whatsapp_catalog_description, p.brand, p.brand_id, p.manufacturer, p.model,
  p.website_search_terms, p.tags
from public.products p
join words w on w.tenant_id = p.tenant_id and w.rx is not null
where concat_ws(' ', p.name, p.website_name, p.description,
        p.website_description, p.website_seo_title, p.website_seo_description,
        p.website_merchant_title, p.website_merchant_description,
        p.website_merchant_brand, p.whatsapp_catalog_title,
        p.whatsapp_catalog_description, p.brand, p.manufacturer, p.model,
        array_to_string(p.website_search_terms, ' '),
        array_to_string(p.tags, ' '),
        (select b.name from public.product_brands b where b.id = p.brand_id))
      ~* w.rx
  and not exists (
    select 1 from private.products_supplier_text_archive_20261205 a
    where a.product_id = p.id);

revoke all on function private.supplier_words_v1(uuid, uuid) from public, anon, authenticated;
revoke all on function private.without_supplier_words_v1(text, text) from public, anon, authenticated;
revoke all on function private.without_supplier_brand_v1(text, text) from public, anon, authenticated;
revoke all on function private.keep_suppliers_private_v1() from public, anon, authenticated;
revoke all on function private.clean_supplier_words_v1(uuid) from public, anon, authenticated;
revoke all on function private.reclean_products_for_suppliers_v1() from public, anon, authenticated;
