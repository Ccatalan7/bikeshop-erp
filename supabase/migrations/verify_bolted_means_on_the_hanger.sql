-- Lectura de 20261223590000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when (select v.reading_terms @> array['apernado', 'apernar'] from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
    where d.key = 'rear_derailleur_mount_type' and d.tenant_id is null and v.tenant_id is null and v.code = 'pata_postiza_estandar')
  and (select not v.reading_terms && array['apernado', 'apernar'] from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
    where d.key = 'rear_derailleur_mount_type' and d.tenant_id is null and v.tenant_id is null and v.code = 'con_una_claw') then 1 else 0 end) as apernar_es_a_la_postiza;
