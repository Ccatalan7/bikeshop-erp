-- The three «Packs Lo Vásquez» out of «Mantenciones», into their own
-- category «Servicio / Packs Lo Vásquez» (2026-11-30).
--
-- They were made as copies of M001 «Mantención Básica», its category
-- included (packs_lo_vasquez_2026_11.items.sql), and /servicios shows every
-- service of «Mantenciones» as a plan: the three packs, which last until the
-- night of the 7th of December, sat among the shop's permanent plans. The
-- owner: «porque mierda pusiste todos los planes juntos? si lo de lo vasquez
-- va a ser un rato nomás. pon los de lo vasquez en un segundo tab».
--
-- A category of the catalog, as «Inventario › Categorías» makes it: a group
-- of the services list (not a page: `show_on_website` false, like its
-- siblings), first among them. Run with VINABIKE_DB_WRITE_CONFIRM=production
-- through scripts/db/query.sh --write; the way back is
-- packs_lo_vasquez_2026_11.category_rollback.sql. Each pack moves only from
-- «Mantenciones»: one someone already moved elsewhere is left alone.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do $packs$
declare
  v_tenant constant uuid := '5443b130-cc28-45af-a420-cd500b288890';
  v_service constant uuid := '266b99d3-f0b4-4deb-b156-c192ec024ee0';
  v_mantenciones constant uuid := '4e3c16a5-b45b-44a4-9b63-3dae0566dccf';
  v_packs_category constant uuid := 'cdbf163c-f86d-4279-ad19-6b610ce1f2a5';
  v_packs constant uuid[] := array[
    '385df36a-5295-4e91-91da-3a7b73195169',
    '0abd6ce9-3d65-4834-97b1-b51d2a7a928f',
    'eda737ca-84a0-43a9-9dc1-2e2a1e4099f4'
  ]::uuid[];
  v_rows integer;
begin
  perform 1 from product_categories
   where id = v_service and tenant_id = v_tenant
     and parent_id is null and name = 'Servicio';
  if not found then
    raise exception 'The category «Servicio» is not as it was reviewed: nothing written';
  end if;

  insert into product_categories
    (id, tenant_id, name, level, full_path, parent_id, is_active,
     show_on_website, sort_order, description)
  values
    (v_packs_category, v_tenant, 'Packs Lo Vásquez', 1,
     'Servicio / Packs Lo Vásquez', v_service, true, false, 0,
     'Tu bici lista para la noche del 7 al 8 de diciembre.')
  on conflict (id) do nothing;

  perform 1 from product_categories
   where id = v_packs_category and tenant_id = v_tenant
     and parent_id = v_service;
  if not found then
    raise exception 'The packs category is not under «Servicio»: nothing written';
  end if;

  update products
     set category_id = v_packs_category, updated_at = now()
   where tenant_id = v_tenant
     and id = any (v_packs)
     and category_id = v_mantenciones;
  get diagnostics v_rows = row_count;
  raise notice 'Packs moved out of «Mantenciones»: %', v_rows;
end
$packs$;

commit;

select p.sku, p.name, c.full_path
  from products p
  join product_categories c on c.id = p.category_id and c.tenant_id = p.tenant_id
 where p.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
   and p.id in ('385df36a-5295-4e91-91da-3a7b73195169',
                '0abd6ce9-3d65-4834-97b1-b51d2a7a928f',
                'eda737ca-84a0-43a9-9dc1-2e2a1e4099f4')
 order by p.sku;
