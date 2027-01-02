-- Después de 20270102110000.
select 1 / (case when pg_get_functiondef('public.keep_aliexpress_quotes_internal(uuid,jsonb)'::regprocedure) like '%excluded.error is not null or excluded.state = ''ok''%' then 1 else 0 end) as conserva_el_envio;
select 1 / (case when pg_get_functiondef('public.purchase_concept_list_internal(uuid)'::regprocedure) like '%''cost'', nullif(round(coalesce(member.price_net%' then 1 else 0 end) as dice_lo_que_cuesta;
select 1 / (case when not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.purchase_concept_list_internal(uuid)', 'public.keep_aliexpress_quotes_internal(uuid,jsonb)']) f where has_function_privilege(r, f, 'execute')) then 1 else 0 end) as nadie_las_llama;
