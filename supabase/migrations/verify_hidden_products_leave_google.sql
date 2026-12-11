-- Read-back for 20261211201500_hidden_products_leave_google.sql.
-- Each assertion divides by zero when its invariant is missing; the select
-- before it prints the state the operator needs to read the failure.

select attname, format_type(atttypid, atttypmod) as type
  from pg_attribute
 where attrelid = 'public.products'::regclass
   and attname in ('web_hidden_at', 'web_hidden_reason')
   and not attisdropped
 order by attname;

select 1 / count(*)::integer as hiding_columns_and_their_check
  from pg_constraint c
 where c.conrelid = 'public.products'::regclass
   and c.conname = 'products_web_hidden_reason_check'
   and pg_get_constraintdef(c.oid) like '%stock_wrong%not_for_web%'
   and (select count(*) from pg_attribute
         where attrelid = 'public.products'::regclass
           and attname in ('web_hidden_at', 'web_hidden_reason')
           and not attisdropped) = 2;

select t.tgname, t.tgenabled, pg_get_triggerdef(t.oid) as definition
  from pg_trigger t
 where t.tgrelid = 'public.products'::regclass
   and t.tgname = 'zzz_products_web_hidden_track';

-- Before, on update of the visibility switches (and the consumable guard's
-- columns), last of the BEFORE triggers by name.
select 1 / count(*)::integer as hiding_trigger_runs_last
  from pg_trigger t
 where t.tgrelid = 'public.products'::regclass
   and t.tgname = 'zzz_products_web_hidden_track'
   and t.tgenabled = 'O'
   and t.tgfoid = 'private.product_web_hidden_track()'::regprocedure
   and pg_get_triggerdef(t.oid) like 'CREATE TRIGGER zzz_products_web_hidden_track BEFORE UPDATE OF is_active, is_published, show_on_website, product_type, purchase_treatment, web_hidden_at, web_hidden_reason ON public.products FOR EACH ROW%'
   and not exists (
         select 1
           from pg_trigger other
          where other.tgrelid = 'public.products'::regclass
            and not other.tgisinternal
            and other.tgtype & 2 = 2
            and other.tgname > t.tgname);

select 1 / count(*)::integer as retired_product_read_is_public
  from pg_proc p
 where p.oid = 'public.get_public_retired_product_v1(uuid,text)'::regprocedure
   and p.prosecdef
   and has_function_privilege('anon', p.oid, 'execute')
   and has_function_privilege('authenticated', p.oid, 'execute')
   and has_function_privilege('service_role', p.oid, 'execute');

select 1 / count(*)::integer as retired_urls_only_for_the_build
  from pg_proc p
 where p.oid = 'public.get_retired_product_urls_v1(uuid)'::regprocedure
   and p.prosecdef
   and has_function_privilege('service_role', p.oid, 'execute')
   and not has_function_privilege('anon', p.oid, 'execute')
   and not has_function_privilege('authenticated', p.oid, 'execute');

select 1 / (case when count(*) = 2 then 1 else 0 end) as helpers_are_private
  from pg_proc p
 where p.oid in ('private.url_path_segment_decode_v1(text)'::regprocedure,
                 'private.product_web_hidden_track()'::regprocedure)
   and not has_function_privilege('anon', p.oid, 'execute')
   and not has_function_privilege('authenticated', p.oid, 'execute');

select 1 / (case when private.url_path_segment_decode_v1('RDM37%20SD') = 'RDM37 SD'
                  and private.url_path_segment_decode_v1('%FF') is null
             then 1 else 0 end) as a_space_in_a_sku_is_decoded;

-- With the store's real data: a product hidden on purpose says so and
-- offers like products in stock; Google's pages of hidden products are
-- product pages, never a category.
select p.sku,
       public.get_public_retired_product_v1(p.tenant_id, p.sku) ->> 'hidden' as hidden,
       jsonb_array_length(public.get_public_retired_product_v1(p.tenant_id, p.sku) -> 'related') as related
  from public.products p
 where p.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and p.is_active
   and not (p.is_published and coalesce(p.show_on_website, false))
   and p.product_type = 'product'
   and not p.is_service
   and p.stock_quantity > 0
   and nullif(btrim(p.sku), '') is not null
 order by p.updated_at desc
 limit 5;

-- A `having` would drop the row and pass in silence: the count goes in the
-- case, and the division bites when it is not five.
select 1 / (case when count(*) filter (
                        where hidden.read ->> 'hidden' = 'true'
                          and jsonb_typeof(hidden.read -> 'related') = 'array') = 5
             then 1 else 0 end) as a_hidden_product_says_so
  from (
    select public.get_public_retired_product_v1(p.tenant_id, p.sku) as read
      from public.products p
     where p.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
       and p.is_active
       and not (p.is_published and coalesce(p.show_on_website, false))
       and p.product_type = 'product'
       and not p.is_service
       and nullif(btrim(p.sku), '') is not null
     order by p.updated_at desc
     limit 5
  ) hidden;

select count(*) as retired_urls,
       min(retired.lastmod) as oldest,
       max(retired.lastmod) as newest
  from public.get_retired_product_urls_v1('5443b130-cc28-45af-a420-cd500b288890') retired;

select 1 / (case when count(*) > 0
                  and bool_and(retired.url ~ '^https://[^/]+/productos/[^/?#]+/[^/?#]+$')
                  and not bool_or(retired.url ~ '/productos/categoria/')
                  and bool_and(retired.lastmod is not null)
             then 1 else 0 end) as retired_urls_are_product_pages
  from public.get_retired_product_urls_v1('5443b130-cc28-45af-a420-cd500b288890') retired;
