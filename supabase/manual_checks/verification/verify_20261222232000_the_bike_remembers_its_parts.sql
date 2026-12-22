-- Sólo lectura, después de 20261222232000.
with parts as materialized (
  select tenant.id as tenant_id, part.*
    from public.tenants tenant
    cross join lateral public.bike_parts_internal(tenant.id, array(select bike.id from public.bikes bike where bike.tenant_id = tenant.id)) part
), conditions as materialized (
  select condition.*
    from public.tenants tenant
    cross join lateral public.bike_condition_internal(tenant.id, array(select bike.id from public.bikes bike where bike.tenant_id = tenant.id)) condition
)
select 1 / (case when
    has_function_privilege('authenticated', 'public.bike_memory_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.bike_memory_v1(uuid)', 'execute')
    and not exists (
      select from pg_proc p where p.pronamespace = 'public'::regnamespace
         and p.proname in ('bike_system_internal', 'bike_part_of_family_internal', 'bike_jobs_internal', 'bike_parts_internal',
           'bike_note_internal', 'bike_findings_internal', 'bike_condition_internal', 'bike_looks_internal')
         and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute')))
    -- Las piezas de verdad: ninguna pastilla es disco, y ninguna bici tiene más de lo que cabe.
    and (select count(*) from parts where gone_by is null) > 500
    and not exists (select from parts where slot_key = 'rotor' and name ~* '^pastilla')
    and not exists (select from parts where gone_by is null group by bike_id, slot_key having count(*) > 2)
    and not exists (select from conditions where (status = 'ok') <> (note is null) or note ~ 'Servicio guiado')
  then 1 else 0 end) as la_memoria_se_calcula,
  (select count(*) from parts where gone_by is null) as piezas_puestas,
  (select count(distinct bike_id) from conditions) as bicis_con_estado;
