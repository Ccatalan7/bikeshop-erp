-- Sólo lectura, después de 20261223080000. Queda apagado: nada cambia hasta escribir `fit_families`.
with inner_ones(name) as (
  values ('fit_tire_widths_internal'), ('fit_families_on_internal'), ('job_part_options_internal'),
         ('quick_review_chosen_internal'), ('quick_review_with_parts_internal'), ('quick_review_quote_internal')
), asked(name) as (
  values ('job_part_options_v1'), ('say_bike_drivetrain_v1'), ('job_diagnosis_gap_options_v1'), ('quick_review_to_quote_v1')
), found as (
  select p.oid, p.proname::text as name, inner_ones.name is not null as closed
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    left join inner_ones on inner_ones.name = p.proname left join asked on asked.name = p.proname
   where n.nspname = 'public' and coalesce(inner_ones.name, asked.name) is not null
), said as (
  select (public.fit_judge_internal(jsonb_build_object('family', 'chain',
           'drive', jsonb_build_object('rear', jsonb_build_array(jsonb_build_object('v', 7, 'c', bike))),
           'part', jsonb_build_object('speeds', jsonb_build_object('v', jsonb_build_array(6), 'c', part))))->>'offer')::boolean = offer as good
    from (values ('verified', 'verified', true), ('verified', 'declared', true), ('suggested', 'verified', false)) cases(bike, part, offer)
)
select 1 / (case when
    -- Una sola versión de cada una: la anterior, sin el repuesto elegido, ya no está.
    (select count(*) from found) = 10 and (select count(distinct name) from found) = 10
    and not exists (select from found cross join (values ('anon'), ('authenticated'), ('service_role')) who(role)
                     where has_function_privilege(who.role, found.oid, 'execute') is distinct from (not found.closed and who.role = 'authenticated'))
    and (select bool_and(good) from said)
    and exists (select from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'quick_review_quotes'
                   and c.column_name = 'chosen' and c.is_nullable = 'NO')
    and public.fit_families_on_internal('5443b130-cc28-45af-a420-cd500b288890') = '{}'
    and not public.workshop_compatibility_checks_enabled()
  then 1 else 0 end) as el_repuesto_que_calza;
