-- «Comprados juntos» de la tienda usa la regla única de venta.
--
-- Inspección nocturna del 2026-12-18. `catalog_related_signals_refresh_v1`
-- traía su propia lista de estados: contaba las facturas enviadas, que no son
-- venta (20261218040000), y no conocía «vencida» ni `voided_at`. El guardia de
-- deploy_invariants.sql no la vio porque su lista no nombra borrador ni
-- anulada. Sólo cambian esas dos líneas; el resto es el cuerpo de
-- 20261121020000.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.catalog_related_signals_refresh_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_pairs integer := 0;
  v_workshop integer := 0;
  v_products integer := 0;
begin
  if p_tenant_id is null then
    raise exception 'catalog_related_signals_refresh_v1: tenant required';
  end if;
  perform pg_advisory_xact_lock(
    hashtextextended('catalog_related_signals:' || p_tenant_id::text, 0));

  delete from public.catalog_part_affinity where tenant_id = p_tenant_id;

  -- Each paid sale once, with the kinds of part it carried (services out).
  insert into public.catalog_part_affinity (
    tenant_id, part, other_part, together, part_tickets, strength, lift, source)
  with lines as (
    select distinct invoice.id as ticket, (item->>'product_id')::uuid as product_id
      from public.sales_invoices invoice
      cross join lateral jsonb_array_elements(coalesce(invoice.items, '[]'::jsonb)) item
     where invoice.tenant_id = p_tenant_id
       and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)
       and invoice.date >= now() - interval '24 months'
       and not coalesce((item->>'is_service')::boolean, false)
       and item->>'product_id' ~ '^[0-9a-fA-F-]{36}$'
  ),
  typed as (
    select distinct lines.ticket, part
      from lines
      join public.catalog_search_documents document
        on document.tenant_id = p_tenant_id
       and document.product_id = lines.product_id
      cross join lateral unnest(coalesce(document.own_parts, '{}'::text[])) part
  ),
  part_tickets as (
    select typed.part, count(*)::numeric as tickets from typed group by typed.part
  ),
  total as (
    select greatest(count(distinct typed.ticket), 1)::numeric as tickets from typed
  )
  select p_tenant_id,
         one.part,
         other.part,
         count(*)::integer,
         first.tickets::integer,
         round(least(1, count(*) / first.tickets), 4),
         round(count(*) * total.tickets / (first.tickets * second.tickets), 3),
         'ventas'
    from typed one
    join typed other on other.ticket = one.ticket and other.part <> one.part
    join part_tickets first on first.part = one.part
    join part_tickets second on second.part = other.part
    cross join total
   group by one.part, other.part, first.tickets, second.tickets, total.tickets
  having count(*) >= 3;
  get diagnostics v_pairs = row_count;

  -- Workshop pairs: what goes with a part where the shop's sales do not say
  -- it yet. They never lower what the sales say.
  insert into public.catalog_part_affinity (
    tenant_id, part, other_part, together, part_tickets, strength, lift, source, workshop)
  select p_tenant_id, pair.part, pair.other_part, 0, 0, 0.15, null, 'taller', true
    from (values
      ('rodillera', 'codera'), ('rodillera', 'casco'), ('rodillera', 'guante'),
      ('codera', 'rodillera'), ('codera', 'casco'), ('codera', 'guante'),
      ('casco', 'guante'), ('casco', 'lentes'), ('casco', 'luz'),
      ('guante', 'casco'), ('guante', 'lentes'),
      ('lentes', 'casco'), ('lentes', 'guante'),
      ('camara', 'parche'), ('camara', 'desmontador'), ('camara', 'inflador'),
      ('camara', 'neumatico'),
      ('neumatico', 'camara'), ('neumatico', 'desmontador'), ('neumatico', 'inflador'),
      ('parche', 'camara'), ('parche', 'desmontador'), ('parche', 'inflador'),
      ('desmontador', 'parche'), ('desmontador', 'camara'),
      ('inflador', 'camara'), ('inflador', 'parche'),
      ('cadena', 'cassette'), ('cadena', 'lubricante'), ('cadena', 'cortacadena'),
      ('cadena', 'eslabon'),
      ('cassette', 'cadena'), ('cassette', 'lubricante'),
      ('lubricante', 'cadena'), ('lubricante', 'desengrasante'),
      ('desengrasante', 'lubricante'), ('desengrasante', 'cepillo'),
      ('pastilla', 'disco'), ('disco', 'pastilla'), ('disco', 'adaptador'),
      ('asiento', 'tija'), ('tija', 'asiento'), ('tija', 'abrazadera'),
      ('puno', 'manubrio'), ('manubrio', 'puno'),
      ('manubrio', 'cinta_manubrio'), ('cinta_manubrio', 'manubrio'),
      ('pedal', 'cala'), ('cala', 'pedal'),
      ('caramayola', 'portacaramayola'), ('portacaramayola', 'caramayola'),
      ('llanta', 'cinta_llanta'), ('cinta_llanta', 'llanta'),
      ('llanta', 'rayo'), ('rayo', 'niple'),
      ('candado', 'luz'), ('luz', 'candado'),
      ('cambio', 'pata_de_cambio'), ('pata_de_cambio', 'cambio'),
      ('cambio', 'shifter'), ('shifter', 'cambio'),
      ('piola', 'funda'), ('funda', 'piola'),
      ('guia_cadena', 'plato'), ('plato', 'guia_cadena')
    ) as pair(part, other_part)
  on conflict (tenant_id, part, other_part) do update
     set strength = greatest(catalog_part_affinity.strength, excluded.strength),
         source = case
           when catalog_part_affinity.strength >= excluded.strength
             then catalog_part_affinity.source
           else excluded.source
         end,
         workshop = true,
         refreshed_at = now();
  get diagnostics v_workshop = row_count;

  delete from public.catalog_product_popularity where tenant_id = p_tenant_id;
  insert into public.catalog_product_popularity (tenant_id, product_id, tickets)
  select p_tenant_id, sold.product_id, count(distinct sold.ticket)::integer
    from (
      select invoice.id as ticket, (item->>'product_id')::uuid as product_id
        from public.sales_invoices invoice
        cross join lateral jsonb_array_elements(coalesce(invoice.items, '[]'::jsonb)) item
       where invoice.tenant_id = p_tenant_id
         and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)
         and invoice.date >= now() - interval '12 months'
         and item->>'product_id' ~ '^[0-9a-fA-F-]{36}$'
    ) sold
    join public.products product
      on product.tenant_id = p_tenant_id
     and product.id = sold.product_id
   group by sold.product_id;
  get diagnostics v_products = row_count;

  return jsonb_build_object(
    'pairs', v_pairs, 'workshop_pairs', v_workshop, 'products', v_products);
end;
$$;

comment on function public.catalog_related_signals_refresh_v1(uuid) is
  'Rebuilds catalog_part_affinity and catalog_product_popularity for one tenant from its paid sales (24 and 12 months) and the workshop pairs.';

revoke all on function public.catalog_related_signals_refresh_v1(uuid)
  from public, anon, authenticated, service_role;


commit;
