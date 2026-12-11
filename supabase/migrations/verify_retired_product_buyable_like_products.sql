-- Read-back for 20261211214500_retired_product_buyable_like_products.sql.

select 1 / count(*)::integer as retired_read_offers_what_is_bought_today
  from pg_proc p
 where p.oid = 'public.get_public_retired_product_v1(uuid,text)'::regprocedure
   and p.prosecdef
   and has_function_privilege('anon', p.oid, 'execute')
   and pg_get_functiondef(p.oid) like '%p_only_in_stock := false%'
   and pg_get_functiondef(p.oid) like '%limit 12%'
   and pg_get_functiondef(p.oid) like '%order by offered.in_stock desc, offered.place%';

-- The fork the owner found (H616): every fork on the web is bought to order,
-- and the page now offers them.
select r ->> 'hidden' as hidden,
       jsonb_array_length(r -> 'related') as related,
       (select count(*) from jsonb_array_elements(r -> 'related') item
         where (item ->> 'stock_quantity')::numeric > 0) as in_stock
  from (select public.get_public_retired_product_v1(
                 '5443b130-cc28-45af-a420-cd500b288890', 'H616') as r) read;

select 1 / (case when (r ->> 'hidden') = 'true'
                  and jsonb_array_length(r -> 'related') > 0
             then 1 else 0 end) as the_owners_fork_offers_like_forks
  from (select public.get_public_retired_product_v1(
                 '5443b130-cc28-45af-a420-cd500b288890', 'H616') as r) read;
