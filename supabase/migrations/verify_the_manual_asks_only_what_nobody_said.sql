-- Comprobación de 20261230080000: cada línea se divide por cero si no se cumple.
select 1 / (not exists (
  select 1 from public.tenants t, public.shop_manual_pending_internal(t.id, current_date) p where p.kind <> 'question'))::integer as only_questions;
select 1 / ((select count(*) from public.shop_manual_questions where answered_at is null and dropped_at is null)
  = (select count(*) from public.tenants t, public.shop_manual_pending_internal(t.id, current_date)))::integer as every_open_question;
select 1 / (not exists (
  select 1 from public.shop_manual_entries e
   where e.fact_key = 'se_usa' and e.retired_at is null and e.body ~ ': [0-9]+[.,]'))::integer as whole_units;
select 1 / (not has_function_privilege('authenticated', 'public.shop_manual_pending_internal(uuid, date)', 'execute')
  and not has_function_privilege('authenticated', 'public.shop_manual_facts_internal(uuid, timestamptz)', 'execute'))::integer as still_internal;
