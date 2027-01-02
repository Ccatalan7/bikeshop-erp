-- Lo que tiene que quedar después de 20270102190000.
select 1 / (case when not exists (select from public.spec_templates t join public.spec_template_fields tf on tf.template_id = t.id
   join public.spec_definitions d on d.id = tf.spec_definition_id
  where t.is_active and t.tenant_id is null and tf.store_highlight is not null and d.data_type = 'number'
    and not t.form_contract->'allowed_options' ? d.key and not (d.validation_rules ? 'min' and d.validation_rules ? 'max')) then 1 else 0 end) as lo_que_decide_esta_acotado;
select 1 / (case when (select data_type from public.spec_definitions where key = 'pad_shape_code' and tenant_id is null) = 'single_select'
  and (select data_type from public.spec_definitions where key = 'headset_upper_shis' and tenant_id is null) = 'single_select' then 1 else 0 end) as de_lista;
select 1 / (case when (select count(distinct t.form_contract->'allowed_options'->x.k) from (values ('frame', 'seatpost_diameter_mm'), ('seatpost', 'seatpost_diameter_mm'),
  ('seatpost_shim', 'shim_inner_diameter_mm'), ('seatpost_shim', 'shim_outer_diameter_mm')) x(s, k)
  join public.spec_templates t on t.key = x.s and t.tenant_id is null) = 1 then 1 else 0 end) as la_tija_y_el_cuadro_con_la_misma_lista;
select 1 / (case when not exists (select from public.spec_facts f join public.spec_definitions d on d.id = f.spec_definition_id
   join public.product_spec_bindings_internal_v1 b on b.product_id = f.subject_id join public.spec_templates t on t.id = b.template_id
  where f.subject_type = 'product' and f.value_number is not null and t.form_contract->'allowed_options' ? d.key
    and not t.form_contract->'allowed_options'->d.key ? trim_scale(f.value_number)::text) then 1 else 0 end) as nada_fuera_de_su_lista;
select 1 / (case when not exists (select from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id join public.spec_definitions d on d.id = tf.spec_definition_id
  where t.is_active and t.tenant_id is null and tf.store_highlight is not null and not d.is_customer_visible) then 1 else 0 end) as lo_que_decide_se_ve;
select 1 / (case when not exists (select from pg_trigger where tgname = 'catalog_search_documents_forget_all' and tgenabled <> 'O') then 1 else 0 end) as avisos_encendidos;
