-- Lectura de 20261223600000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when not exists (select from public.spec_templates t join public.spec_template_fields tf on tf.template_id = t.id join public.spec_definitions d on d.id = tf.spec_definition_id
    where t.tenant_id is null and (t.key, d.key) in (('brake_pad', 'fits_models'), ('stem', 'stem_angle_deg'), ('tire', 'tire_bead_type'), ('rotor', 'rotor_wear_limit_mm'))
      and (tf.store_highlight is not null or t.form_contract->'required_when' ? d.key)) then 1 else 0 end) as lo_opcional_no_se_pide;
select 1 / (case when (select count(*) from public.spec_templates t where t.tenant_id is null and t.key in ('hub', 'wheel')
    and jsonb_array_length(t.form_contract#>'{required_when,cassette_spline_standard,rows,0}') = 2) = 2 then 1 else 0 end) as el_nucleo_es_de_la_trasera;
select 1 / (case when not exists (select from (select tf.store_highlight h, row_number() over (partition by t.id order by tf.store_highlight) n
    from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id where t.tenant_id is null and t.is_active and tf.store_highlight is not null) x where h <> n) then 1 else 0 end) as sin_saltos;
