-- Lectura después de aplicar 20261225110000_the_site_is_checked_too.sql.
select 1/(case when pg_get_constraintdef(oid) like '%website%' then 1 else 0 end) as la_pagina_web_es_un_lugar
  from pg_constraint where conname = 'business_hours_places_place';
select 1/(case when pg_get_functiondef('public.finish_business_hours_sync(uuid,jsonb)'::regprocedure) like '%next_look_at%'
  and pg_get_functiondef('public.dispatch_business_hours_sync(uuid)'::regprocedure) like '%next_look_at%'
  and pg_get_functiondef('public.redeem_business_hours_sync(uuid,text)'::regprocedure) like '%site_url%' then 1 else 0 end) as se_mira_de_nuevo;
select 1/(case when has_function_privilege('authenticated', 'public.business_hours_board_v1()', 'execute')
  and not has_function_privilege('authenticated', 'public.business_hours_note_place(uuid,text,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.finish_business_hours_sync(uuid,jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.dispatch_business_hours_sync(uuid)', 'execute') then 1 else 0 end) as permisos;
