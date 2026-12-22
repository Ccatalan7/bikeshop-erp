-- Sólo lectura, después de 20261223070000. Nadie puede llamar estas funciones.
with fits as (
  select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and (p.proname like 'fit\_%\_internal' or p.proname = 'product_fit_facts_internal')
), said as (
  select public.fit_judge_internal(jsonb_build_object('family', 'chain',
           'drive', jsonb_build_object('rear', jsonb_build_array(jsonb_build_object('v', rear, 'c', 'verified'))),
           'part', jsonb_build_object('speeds', jsonb_build_object('v', jsonb_build_array(speeds), 'c', 'verified'))))->>'verdict' = verdict as good
    from (values (8, '6', 'fits'), (9, '8', 'no'), (7, '1', 'no'), (8, '9', 'unknown'), (12, '12', 'unknown')) cases(rear, speeds, verdict)
)
select 1 / (case when
    (select count(*) from fits) = 16
    and to_regprocedure('public.fit_tube_exam_internal(uuid, timestamptz)') is null
    and not exists (select from fits cross join (values ('anon'), ('authenticated'), ('service_role')) who(role)
                     where has_function_privilege(who.role, fits.oid, 'execute'))
    and (select bool_and(good) from said)
    and not public.workshop_compatibility_checks_enabled()
  then 1 else 0 end) as la_cadena_calcula_en_silencio;
