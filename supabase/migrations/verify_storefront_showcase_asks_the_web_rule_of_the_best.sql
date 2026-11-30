-- Read-back for 20261130233000_storefront_showcase_asks_the_web_rule_of_the_best.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / count(*)::integer as web_rule_is_asked_of_the_best_only
from pg_proc
where oid = 'public.get_public_showcase_products_v1(uuid,text,uuid[],integer)'::regprocedure
  and prosecdef
  and provolatile = 's'
  and has_function_privilege('anon', oid, 'execute')
  and strpos(pg_get_functiondef(oid), 'candidates as (') > 0
  and strpos(pg_get_functiondef(oid), 'catalog_product_web_block_v1(p, web.policy) is null')
      > strpos(pg_get_functiondef(oid), 'candidates as (');

-- The shop's showcase still answers in full, all of it buyable on the site.
select 1 / count(*)::integer as showcase_answers_in_full
from (
  select count(*) as shown,
         count(*) filter (
           where t.is_active and t.is_published and t.show_on_website
             and t.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
         ) as good
    from public.get_public_showcase_products_v1(
      '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'trending', null, 24) t
) s
where s.shown = 24
  and s.good = 24;
