-- The way back of packs_lo_vasquez_2026_11.category.sql: the three packs
-- return to «Mantenciones» (only those still in «Packs Lo Vásquez») and the
-- category is removed when nothing else is in it.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do $packs$
declare
  v_tenant constant uuid := '5443b130-cc28-45af-a420-cd500b288890';
  v_mantenciones constant uuid := '4e3c16a5-b45b-44a4-9b63-3dae0566dccf';
  v_packs_category constant uuid := 'cdbf163c-f86d-4279-ad19-6b610ce1f2a5';
  v_packs constant uuid[] := array[
    '385df36a-5295-4e91-91da-3a7b73195169',
    '0abd6ce9-3d65-4834-97b1-b51d2a7a928f',
    'eda737ca-84a0-43a9-9dc1-2e2a1e4099f4'
  ]::uuid[];
begin
  update products
     set category_id = v_mantenciones, updated_at = now()
   where tenant_id = v_tenant
     and id = any (v_packs)
     and category_id = v_packs_category;

  delete from product_categories
   where id = v_packs_category and tenant_id = v_tenant
     and not exists (select 1 from products p
                      where p.tenant_id = v_tenant
                        and p.category_id = v_packs_category)
     and not exists (select 1 from product_categories child
                      where child.tenant_id = v_tenant
                        and child.parent_id = v_packs_category);
end
$packs$;

commit;
