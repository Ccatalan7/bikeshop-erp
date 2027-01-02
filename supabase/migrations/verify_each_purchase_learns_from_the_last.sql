select 1/(case when exists (select 1 from pg_attribute where attrelid = 'public.aliexpress_reads'::regclass and attname = 'plan_memory' and atttypid = 'jsonb'::regtype and attnotnull and not attisdropped) then 1 else 0 end);

select 1/(case when (select count(*) = 29 and bool_and(
         p.prosecdef
         and 'search_path=pg_catalog, public, pg_temp' = any(p.proconfig)
         and not has_function_privilege('anon', p.oid, 'execute')
         and not has_function_privilege('authenticated', p.oid, 'execute')
         and not has_function_privilege('service_role', p.oid, 'execute'))
    from pg_proc p
   where p.oid in ('public.purchase_live_lessons_internal(uuid)'::regprocedure,
                   'public.purchase_basis_internal(uuid, date, jsonb)'::regprocedure,
                   'public.purchase_picks_basis_internal(uuid, text, jsonb, numeric, boolean)'::regprocedure,
                   'public.purchase_brands_sold_internal(uuid, text)'::regprocedure,
                   'public.aliexpress_offers_internal(uuid)'::regprocedure,
                   'public.keep_aliexpress_quotes_internal(uuid, jsonb)'::regprocedure,
                   'public.aliexpress_reading_list_internal(uuid, boolean)'::regprocedure,
                   'public.stock_orders_internal(uuid, jsonb, timestamptz)'::regprocedure,
                   'public.purchase_buyable_internal(uuid, text)'::regprocedure,
                   'public.aliexpress_paid_internal(uuid)'::regprocedure,
                   'public.purchase_options_internal(uuid, text)'::regprocedure,
                   'public.purchase_option_json_internal(public.aliexpress_quotes, integer, jsonb, numeric, boolean, jsonb)'::regprocedure,
                   'public.purchase_concept_list_internal(uuid)'::regprocedure,
                   'public.purchase_brief_internal(uuid, timestamptz)'::regprocedure,
                   'public.ask_purchase_plan_internal(uuid)'::regprocedure,
                   'public.purchase_time_internal(text)'::regprocedure,
                   'public.purchase_paid_lines_internal(uuid)'::regprocedure,
                   'public.purchase_receipts_internal(uuid)'::regprocedure,
                   'public.purchase_lines_internal(uuid)'::regprocedure,
                   'public.purchase_results_internal(uuid)'::regprocedure,
                   'public.purchase_monthly_internal(uuid)'::regprocedure,
                   'public.purchase_campaign_weight_internal(date)'::regprocedure,
                   'public.purchase_track_internal(uuid, boolean)'::regprocedure,
                   'public.purchase_worry_internal(numeric, integer, numeric, bigint, numeric, numeric, bigint)'::regprocedure,
                   'public.purchase_ranked_internal(uuid, text, jsonb)'::regprocedure,
                   'public.purchase_quoted_internal(uuid, text, jsonb, jsonb)'::regprocedure,
                   'public.purchase_evidence_internal(text, jsonb)'::regprocedure,
                   'public.purchase_proof_internal(jsonb, text, jsonb, text)'::regprocedure,
                   'public.purchase_words_internal(text)'::regprocedure)) then 1 else 0 end);

select 1/(case when (select count(*) = 3 and bool_and(
         p.prosecdef
         and 'search_path=pg_catalog, public, pg_temp' = any(p.proconfig)
         and not has_function_privilege('anon', p.oid, 'execute')
         and not has_function_privilege('authenticated', p.oid, 'execute')
         and has_function_privilege('service_role', p.oid, 'execute'))
    from pg_proc p
   where p.oid in ('public.save_purchase_plan(uuid, uuid, jsonb, text, text)'::regprocedure,
                   'public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text)'::regprocedure,
                   'public.redeem_purchase_plan(uuid, text)'::regprocedure)) then 1 else 0 end);

select 1/(case when (select count(*) = 3 and bool_and(
         p.prosecdef
         and 'search_path=pg_catalog, public, pg_temp' = any(p.proconfig)
         and not has_function_privilege('anon', p.oid, 'execute')
         and has_function_privilege('authenticated', p.oid, 'execute')
         and not has_function_privilege('service_role', p.oid, 'execute'))
    from pg_proc p
   where p.oid in ('public.purchase_option_say_v1(text, text, text, text)'::regprocedure,
                   'public.note_aliexpress_checkout_v1(jsonb)'::regprocedure,
                   'public.purchase_card_v1(text)'::regprocedure)) then 1 else 0 end);

select 1/(case when public.purchase_time_internal('2026-09-28T12:00:15.980-07:00[America/Los_Angeles]') = '2026-09-28 19:00:15.980+00'::timestamptz then 1 else 0 end);

select 1/(case when public.purchase_campaign_weight_internal(current_date) between 0 and 1 then 1 else 0 end);

select 1/(case when public.purchase_worry_internal(4.8,100,4.8,1,3,3,1) > public.purchase_worry_internal(4.8,100,4.8,1,3,3,0) then 1 else 0 end);

select 1/(case when public.purchase_proof_internal('{"options":[{"need":"disco","id":"1:1","variant":"180 mm"}]}', 'disco',
  '{"options":["1:1"],"results":[],"searches":[]}', 'Disco de 180') is not null then 1 else 0 end);

select 1/(case when public.purchase_proof_internal('{"options":[{"need":"disco","id":"1:1","variant":"180 mm"}]}', 'disco',
  '{"options":["1:1"],"results":[],"searches":[]}', 'Disco de 80') is null then 1 else 0 end);

select 1/(case when public.purchase_picks_basis_internal(null,'a','{"picks":[],"totals":{"pay":1500}}',1499,false)
  <> public.purchase_picks_basis_internal(null,'a','{"picks":[],"totals":{"pay":1500}}',1500,false) then 1 else 0 end);

select 1/(case when public.purchase_campaign_weight_internal(current_date) =
  (select (1 + count(*) filter (where started))::numeric / (2 + count(*))
     from (select bool_or(s.state = 'seen') as started from public.aliexpress_sales s
            where s.country = 'CL' and s.starts_on < current_date group by s.starts_on having max(s.ends_on) < current_date) d)
  then 1 else 0 end);
