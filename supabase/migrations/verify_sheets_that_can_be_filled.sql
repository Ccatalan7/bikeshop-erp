-- Lectura de 20261223520000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when (select count(*) from public.spec_templates where is_active and tenant_id is null and form_contract->'rules_version' = '2'::jsonb) = 107
  and (select count(*) from public.spec_templates where is_active and tenant_id is null and form_contract->'rules_version' is distinct from '2'::jsonb) = 0 then 1 else 0 end) as las_107_fichas_con_las_mismas_reglas;
select 1 / (case when (select count(*) from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id where t.is_active) between 700 and 760 then 1 else 0 end) as campos_cortos;
select 1 / (case when (select max(n) from (select count(*) as n from public.spec_template_fields where store_highlight is not null group by template_id) x) <= 9 then 1 else 0 end) as nadie_pide_mas_de_nueve;
select 1 / (case when not exists (select from public.spec_facts f join public.product_spec_bindings_internal_v1 b on b.product_id = f.subject_id and b.tenant_id = f.tenant_id
  where f.subject_type = 'product' and f.subject_scope is null and b.template_id is not null
    and not exists (select from public.spec_template_fields tf where tf.template_id = b.template_id and tf.spec_definition_id = f.spec_definition_id)) then 1 else 0 end) as ningun_dato_quedo_fuera_de_su_ficha;
select 1 / (case when (select count(*) from public.spec_facts_archive) > 1000 then 1 else 0 end) as lo_que_salio_quedo_guardado;
select 1 / (case when (select v.display_label from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
  where d.key = 'frame_mount' and d.tenant_id is null and v.label = 'International Standard') = 'IS (International Standard)' then 1 else 0 end) as el_adaptador_dice_is;
select 1 / (case when (select name from public.spec_templates where key = 'bottom_bracket' and tenant_id is null) = 'Motor'
  and (select name from public.spec_templates where key = 'brake_pad' and tenant_id is null) = 'Pastilla o patín de freno'
  and (select v.display_label from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
        where d.key = 'bearing_application' and d.tenant_id is null and v.label = 'Pedalier') = 'Motor' then 1 else 0 end) as palabras_del_taller;
select 1 / (case when not exists (select from pg_trigger g join pg_class c on c.oid = g.tgrelid
  where c.relnamespace = 'public'::regnamespace and c.relname in ('spec_definitions', 'spec_definition_values', 'spec_templates', 'spec_template_fields', 'spec_facts', 'spec_fact_values')
    and not g.tgisinternal and g.tgenabled = 'D') then 1 else 0 end) as las_guardias_quedaron_puestas;
select 1 / (case when pg_get_functiondef('public.fit_drive_internal(uuid,uuid,uuid,timestamptz)'::regprocedure) like '%sprocket_count%' then 1 else 0 end) as el_motor_cuenta_los_pinones;
select 1 / (case when not has_table_privilege('authenticated', 'public.spec_facts_archive', 'SELECT')
  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%spec_facts_archive%' then 1 else 0 end) as el_archivo_es_privado_y_se_respalda;
