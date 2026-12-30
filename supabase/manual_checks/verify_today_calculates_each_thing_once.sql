-- Después de 20261231330000: «Hoy» calcula cada cosa una vez, y contesta con todas sus partes.
select 1 / (case when (select count(*) from unnest(array['bills_ahead_all_internal(uuid,date,timestamptz,text[])', 'stock_cart_rows_internal(uuid,jsonb)']) f
                        cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.' || f, 'execute')) = 0
             then 1 else 0 end) as formas_nuevas_cerradas;
-- Con un `set` propio volverían a llamarse por fila.
select 1 / (case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proconfig is null
                         and p.proname in ('chat_message_class_internal', 'agent_today_message_failed_internal', 'chat_after_hours_is_tap_internal', 'message_said_internal', 'mechanic_job_step_is_wait_code',
                                           'agent_today_streak_key_internal', 'stock_need_whole_packs_internal', 'stock_cart_ali_internal', 'job_line_kind_internal', 'job_sheet_asks_internal',
                                           'job_line_part_internal', 'job_sheet_piece_reason_internal')) = 12
             then 1 else 0 end) as reglas_dentro_de_la_consulta;
select 1 / (case when (select bool_and(strpos(pg_get_functiondef(v.f::regprocedure), v.trae) > 0) from (values
  ('public.agent_today_bills_all_internal(uuid,timestamptz)', 'array[''vat'', ''monthly'', ''planned'']'),
  ('public.job_gaps_internal(uuid,uuid[],boolean)', '2026-12-18 00:00:00-03'),
  ('public.agent_today_work_internal(uuid,uuid,timestamptz)', '(select 1 where chat.waits_answer)'),
  ('public.stock_orders_internal(uuid,jsonb)', 'public.stock_cart_rows_internal(p_tenant_id, p_needs)'),
  ('public.workshop_open_periods_internal(uuid,date,date)', 'tz as materialized'),
  ('public.agent_today_rhythm_internal(uuid,timestamptz)', 'zone as materialized'),
  ('public.service_prices_now_internal(uuid)', 'sold as materialized'),
  ('public.stock_needs_now_internal(uuid)', 'returns) as materialized'),
  ('public.job_parts_display_internal(uuid,uuid[],timestamptz,boolean)', 'force_generic_plan')) v(f, trae))
             then 1 else 0 end) as cuerpos_nuevos;
-- Ninguna parte se cayó, en ningún taller.
select 1 / (case when not exists (
  select 1 from public.tenants tenant
   cross join lateral (select profile.user_id from public.user_profiles profile where profile.tenant_id = tenant.id and profile.is_active order by profile.role = 'admin' desc limit 1) someone
   cross join lateral jsonb_array_elements(public.agent_today_rows_internal(tenant.id, someone.user_id, now())) line
   where line->>'kind' = 'source_down') then 1 else 0 end) as todas_las_partes;
