-- Sólo lectura. Una firma ausente o una definición distinta debe fallar.
with esperadas(firma,huella) as (values
  ('public.quick_review_line_internal(public.mechanic_job_items)',
   'de00100f7bc061be1a7ce41e93e0d8a4'),
  ('public.quick_review_quote_internal(uuid,uuid,boolean,text[],text[])',
   '2c49a2898dcdc345cad973c72fd056e7'),
  ('public.quick_review_covered_internal(uuid,uuid,uuid,jsonb,jsonb,boolean,uuid[])',
   'd3642e5366035ee2e2ce322bd18a2cdf'),
  ('public.quick_review_to_quote_v1(uuid,text[],text[],boolean)',
   '82d32c78e8069d310977c31517891387'),
  ('public.quick_review_follow_sheet_internal()',
   '5f324fd936981502401be13435743b43'),
  ('public.save_mechanic_job_lines_v1(text,uuid,jsonb,jsonb,jsonb,jsonb,jsonb,boolean)',
   'cef8f0e7139d29b0e954bcbd8de85c67')
)
select 1 / (case when count(*)=(select count(*) from esperadas)
  and bool_and(md5(p.prosrc)=e.huella)
  and bool_and(not has_function_privilege('anon',p.oid,'execute'))
  and bool_and(case
    when p.proname in ('quick_review_today_v1','quick_review_to_quote_v1')
      then p.prosecdef and has_function_privilege('authenticated',p.oid,'execute')
    when starts_with(p.proname,'quick_review_')
      then not has_function_privilege('authenticated',p.oid,'execute')
    else true end)
  and exists (select from pg_class where oid=to_regclass('public.quick_review_quotes')
    and relrowsecurity and not has_table_privilege('authenticated',oid,'SELECT,INSERT,UPDATE,DELETE'))
  and exists (select from pg_attribute where attrelid='public.mechanic_job_items'::regclass
    and attname='quick_review_origin' and atttypid='jsonb'::regtype and not attisdropped)
  and exists (select from pg_trigger where tgrelid='public.mechanic_job_bikes'::regclass
    and tgfoid=to_regprocedure('public.quick_review_follow_sheet_internal()')
    and tgdeferrable and tginitdeferred and tgenabled='O')
  and (select prosrc like '%quick_review_quotes%' from pg_proc
    where oid=to_regprocedure('public.workshop_backup_policy_internal()'))
  then 1 else 0 end) as quick_review_quote
from esperadas e join pg_proc p on p.oid=to_regprocedure(e.firma);
