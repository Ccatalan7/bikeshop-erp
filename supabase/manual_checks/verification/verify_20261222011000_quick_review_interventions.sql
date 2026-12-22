-- Sólo lectura. Una firma ausente o una definición distinta debe fallar.
with esperadas(firma,huella) as (values
  ('public.quick_review_on_internal(uuid)',
   '65be2d0869e742bd3ba3fdce4ada7ccc'),
  ('public.quick_review_check_service_internal()',
   '85b6c512f16317a532eec1b1593c97b7'),
  ('public.quick_review_sheet_internal(jsonb,boolean)',
   'c67627442bcd078a18f898f66481cb65'),
  ('public.job_sheet_asks_internal(jsonb,boolean)',
   '6d4dfa4938b177e25d14675212ff6346'),
  ('public.job_quote_proposal_internal(uuid,uuid,text,jsonb)',
   '98c18cb5fb7d6e25b73555ceb5f3b8c5'),
  ('public.job_quote_shadow_score_internal(uuid,uuid,text,jsonb,jsonb,jsonb)',
   'fa061d3dcdc53c0d8efc29ed176cf4f8')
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
  and exists (select from pg_policies
    where schemaname='public' and tablename='quick_review_interventions'
      and policyname='edit_review_services' and roles='{authenticated}'
      and qual like '%rls_settings_tenant_ids()%' and with_check like '%rls_settings_tenant_ids()%'
      and qual like '%user_tenant_id()%' and with_check like '%user_tenant_id()%')
  and exists (select from pg_trigger t join pg_class c on c.oid=t.tgrelid
    where c.oid=to_regclass('public.quick_review_interventions') and c.relrowsecurity
      and t.tgfoid=to_regprocedure('public.quick_review_check_service_internal()') and t.tgenabled='O')
  and (select prosrc like '%quick_review_interventions%' from pg_proc
    where oid=to_regprocedure('public.workshop_backup_policy_internal()'))
  then 1 else 0 end) as quick_review_interventions
from esperadas e join pg_proc p on p.oid=to_regprocedure(e.firma);
