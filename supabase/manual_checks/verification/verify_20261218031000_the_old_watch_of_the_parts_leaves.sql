-- La sombra de la espera por repuesto ya no está (20261218031000).
select 1/(case when not exists (select 1 from pg_trigger where not tgisinternal and tgname ~ '^zz_.*parts_wait') then 1 else 0 end) as ningun_guardado_la_mira;
select 1/(case when not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and (p.proname ~ 'parts_wait_shadow$' or p.proname in ('mechanic_job_parts_wait_evaluate_internal', 'job_parts_wait_skip_internal')))
  then 1 else 0 end) as ni_quedan_sus_funciones;
-- El interruptor y el registro de esperas los usa el seguimiento nuevo.
select 1/(case when to_regprocedure('public.job_parts_wait_mode(uuid)') is not null and to_regclass('public.mechanic_job_parts_waits') is not null then 1 else 0 end) as quedan_el_interruptor_y_el_registro;
