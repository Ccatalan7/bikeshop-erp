-- Read-back for 20261211223000_retired_product_category_with_something_for_sale.sql.

select 1 / count(*)::integer as retired_read_links_a_category_with_something_for_sale
  from pg_proc p
 where p.oid = 'public.get_public_retired_product_v1(uuid,text)'::regprocedure
   and p.prosecdef
   and has_function_privilege('anon', p.oid, 'execute')
   and pg_get_functiondef(p.oid) like '%get_public_products_faceted_v2%'
   and pg_get_functiondef(p.oid) like '%''categoryId'', v_category,%'
   and pg_get_functiondef(p.oid) like '%p_only_in_stock := false%';

-- With the store's data: each hidden product shown by Google links to its
-- own category or to one above it, never to a category below or elsewhere.
select left(p.name, 50) as product,
       own.name as own_category,
       linked.name as linked_category
  from public.products p
  left join public.product_categories own on own.id = p.category_id
  left join public.product_categories linked
    on linked.id = (public.get_public_retired_product_v1(p.tenant_id, p.sku) ->> 'categoryId')::uuid
 where p.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and p.sku in ('H616', 'AE0305', '2000000266053')
 order by p.sku;

-- The fork the owner found: Horquillas lists forks bought to order, so the
-- page links to it.
select 1 / (case when public.get_public_retired_product_v1(
                        '5443b130-cc28-45af-a420-cd500b288890', 'H616') ->> 'categoryId'
                      = (select p.category_id::text
                           from public.products p
                          where p.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                            and p.sku = 'H616')
             then 1 else 0 end) as the_owners_fork_links_its_category;
