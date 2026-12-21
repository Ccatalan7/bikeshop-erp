-- Sólo lectura. Una firma ausente o una definición distinta debe fallar.
with esperadas(firma,huella) as (values
  ('public.quick_review_progress_internal(text,jsonb)',
   'e8b4b1a8167662d98b3466202c919cd0'),
  ('public.quick_review_sent_internal(public.mechanic_jobs)',
   '049bcc64168b170e3f13ec593584a432'),
  ('public.quick_review_today_v1()',
   '657a9bbaebd41ec82256e30ef9311fdd')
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
  then 1 else 0 end) as quick_review_tasks
from esperadas e join pg_proc p on p.oid=to_regprocedure(e.firma);
