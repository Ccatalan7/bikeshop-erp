-- Read-back for 20261130240000_storefront_showcase_sells_on_order_as_the_cart.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / count(*)::integer as showcase_asks_the_cart_rule
from pg_proc
where oid = 'public.get_public_showcase_products_v1(uuid,text,uuid[],integer)'::regprocedure
  and prosecdef
  and provolatile = 's'
  and has_function_privilege('anon', oid, 'execute')
  and strpos(pg_get_functiondef(oid), 'product_on_order_offer_internal_v1') > 0
  and strpos(pg_get_functiondef(oid), 'coalesce(terms.is_active, false))') = 0
  -- The web rule is still asked of the best candidates only (20261130233000).
  and strpos(pg_get_functiondef(oid), 'catalog_product_web_block_v1(p, web.policy) is null')
      > strpos(pg_get_functiondef(oid), 'candidates as (');

-- The shop's showcase still answers in full.
select 1 / count(*)::integer as showcase_answers_in_full
from (
  select count(*) as shown
    from public.get_public_showcase_products_v1(
      '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'trending', null, 24) t
) s
where s.shown = 24;

-- Nothing it shows without stock is only quoted: every sold-out product it
-- shows, in the whole list and in «Bicicletas», the cart sells on order now.
select 1 / (count(*) = 0)::integer as nothing_shown_is_only_quoted
from (
  select t.id
    from public.get_public_showcase_products_v1(
      '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'trending', null, 48) t
   where coalesce(t.track_stock, true) and coalesce(t.stock_quantity, 0) <= 0
  union all
  select t.id
    from public.get_public_showcase_products_v1(
      '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'trending',
      array['29f464d8-8290-5d99-8782-efc8aae20c60'::uuid], 48) t
   where coalesce(t.track_stock, true) and coalesce(t.stock_quantity, 0) <= 0
) sold_out
where sold_out.id not in (
  select offer.product_id
    from public.product_on_order_offer_internal_v1(
      '5443b130-cc28-45af-a420-cd500b288890'::uuid, null) offer
);
