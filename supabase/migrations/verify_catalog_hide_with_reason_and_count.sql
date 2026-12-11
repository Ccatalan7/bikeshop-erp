-- Read-back for 20261211233000_catalog_hide_with_reason_and_count.sql.

select 1 / (case when count(*) = 1 then 1 else 0 end) as hiding_keeps_its_reason
  from pg_proc p
 where p.oid = 'public.catalog_set_web_sale_v2(uuid,uuid[],boolean,text)'::regprocedure
   and p.prosecdef
   and has_function_privilege('authenticated', p.oid, 'execute')
   and not has_function_privilege('anon', p.oid, 'execute')
   and pg_get_functiondef(p.oid) like '%web_hidden_reason = v_reason%';

select 1 / (case when count(*) = 1 then 1 else 0 end) as v1_is_v2_without_a_reason
  from pg_proc p
 where p.oid = 'public.catalog_set_web_sale_v1(uuid,uuid[],boolean)'::regprocedure
   and pg_get_functiondef(p.oid) like '%catalog_set_web_sale_v2(p_tenant_id, p_product_ids, p_on, null)%';

select 1 / (case when count(*) = 1 then 1 else 0 end) as a_count_goes_through_the_canonical_adjustment
  from pg_proc p
 where p.oid = 'public.catalog_correct_stock_v1(uuid,jsonb,boolean)'::regprocedure
   and p.prosecdef
   and has_function_privilege('authenticated', p.oid, 'execute')
   and not has_function_privilege('anon', p.oid, 'execute')
   and pg_get_functiondef(p.oid) like '%apply_inventory_stock_adjustment(%'
   and pg_get_functiondef(p.oid) like '%''catalog_web''%'
   and pg_get_functiondef(p.oid) like '%v_stock <> v_line.seen%';

select 1 / (case when count(*) = 1 then 1 else 0 end) as the_adjustment_accepts_the_catalog
  from pg_proc p
 where p.oid = 'public.apply_inventory_stock_adjustment(uuid,integer,text,text,text,timestamp with time zone,text)'::regprocedure
   and pg_get_functiondef(p.oid) like '%''manual_service'', ''catalog_web'')%'
   and pg_get_functiondef(p.oid) like '%Catálogo de la tienda%';

select 1 / (case when count(*) = 1 then 1 else 0 end) as hidden_details_read
  from pg_proc p
 where p.oid = 'public.catalog_hidden_details_v1(uuid)'::regprocedure
   and p.prosecdef
   and has_function_privilege('authenticated', p.oid, 'execute')
   and not has_function_privilege('anon', p.oid, 'execute');

-- Nothing was hidden, counted or reasoned by the migration itself.
select count(*) filter (where web_hidden_reason is not null) as with_reason,
       count(*) filter (where web_hidden_at is not null) as hidden_since_the_trigger
  from public.products
 where tenant_id = '5443b130-cc28-45af-a420-cd500b288890';

select count(*) as catalog_counts
  from public.stock_adjustments
 where tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   and adjustment_origin = 'catalog_web';
