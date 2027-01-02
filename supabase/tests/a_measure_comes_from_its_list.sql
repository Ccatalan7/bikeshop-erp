-- 20270102180000. Una medida se elige de su lista, y los dos lados de una unión usan la misma.
begin;
select no_plan();

-- Las fichas de verdad --------------------------------------------------------------
create temporary view asked as
  select t.key as sheet, d.key as field, d.data_type, d.validation_rules as rules, t.form_contract->'allowed_options'->d.key as list
    from public.spec_templates t
    join public.spec_template_fields tf on tf.template_id = t.id
    join public.spec_definitions d on d.id = tf.spec_definition_id
   where t.is_active and t.tenant_id is null and t.form_contract->'semantic_roles'->>d.key = 'compatibility';
select is((select string_agg(sheet || '.' || field, ', ' order by sheet, field) from asked
            where data_type = 'number' and list is null and not rules ?& array['min', 'max']), null,
  'ningún número que decide se escribe a mano sin lista ni límites');
create temporary table measured as select sheet, field, list from asked where data_type = 'number' and list is not null;
select is((select string_agg(sheet || '.' || field, ', ') from measured
            where list <> (select jsonb_agg(v order by (v#>>'{}')::numeric) from jsonb_array_elements(list) v)), null, 'las medidas van de menor a mayor');
select ok((select bool_and(l.list <@ b.list) from asked l cross join (select list from asked where sheet = 'rim' and field = 'bead_seat_diameter_mm') b
            where l.field = 'bead_seat_diameter_mm') and (select rules#>'{cells,bead_seat_diameter_mm,one_of}' from asked where sheet = 'tube' and field = 'tube_fit_rows')
          = (select list from asked where sheet = 'rim' and field = 'bead_seat_diameter_mm'),
  'llanta, neumático, rueda y cámara dicen el diámetro de la misma lista');
select is((select count(*)::integer from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
            where d.key = 'bead_seat_diameter_mm' and v.label = '622' and v.display_label = '622 · aro 29 y 700C'), 1, 'y 622 se lee como aro 29');
select ok((select list @> '["Cuadrado JIS de perfil bajo"]' or list is null from asked where sheet = 'bottom_bracket' and field = 'spindle_interface')
      and exists (select from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
                   where d.key = 'spindle_interface' and v.label = 'Cuadrado JIS de perfil bajo'), 'están los tres ejes cuadrados');

-- Lo que se escribe ---------------------------------------------------------------------
create function pg_temp.i(n integer) returns uuid language sql immutable as $$ select ('9f270180-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email) values (pg_temp.i(1), 'Taller Medida', 'medida@example.invalid');
insert into public.products (id, tenant_id, name, sku, price, spec_template_id)
select pg_temp.i(n), pg_temp.i(1), name, 'ME-' || n, 5000, (select id from public.spec_templates where key = sheet and tenant_id is null and is_active)
  from (values (10, 'Llanta', 'rim'), (11, 'Neumático', 'tire'), (12, 'Cámara', 'tube'), (13, 'Rayo', 'spoke'), (14, 'Maza', 'hub'), (15, 'Volante', 'crankset'),
               (16, 'Motor integrado', 'bottom_bracket')) p(n, name, sheet);
create function pg_temp.says(product integer, field text, made jsonb) returns text language sql as $$
  select concat_ws(' ', x->>'verdict', x->>'reason', x->>'details') from public.record_product_spec_value_internal(
    pg_temp.i(1), null, 'research', pg_temp.i(product), field, made, 'prueba', 'prueba', 'prueba') x $$;
create function pg_temp.row(bsd text, lo text, hi text) returns jsonb language sql immutable as $$
  select jsonb_build_object('schema_version', 1, 'rows', jsonb_build_array(jsonb_build_object('id', 'a', 'sources', '[]'::jsonb,
    'values', jsonb_build_object('bead_seat_diameter_mm', bsd, 'width_min_mm', lo, 'width_max_mm', hi)))) $$;

select matches(pg_temp.says(10, 'bead_seat_diameter_mm', '600'), 'rejected.*no existe esa medida', 'una llanta de 600 no existe');
select is(pg_temp.says(10, 'bead_seat_diameter_mm', '622'), 'recorded', 'una de 622 sí');
select matches(pg_temp.says(12, 'tube_fit_rows', pg_temp.row('276', '40', '50')), 'rejected.*Diámetro.*no existe esa medida', 'ni una cámara de 27,6');
select matches(pg_temp.says(12, 'tube_fit_rows', pg_temp.row('559', '4', '50')), 'rejected.*va de 15 a 125', 'ni un ancho de 4 mm');
select is(pg_temp.says(12, 'tube_fit_rows', pg_temp.row('584', '40', '56')), 'recorded', 'la de 27,5 sí');
select matches(pg_temp.says(11, 'tire_etrto', '"27.5x2.10"'), 'rejected.*Se escribe como 54-622', 'el costado tiene una forma');
select is(pg_temp.says(11, 'tire_etrto', '"54-584"'), 'recorded', 'y así se escribe');
select matches(pg_temp.says(13, 'spoke_length_mm', '29'), 'rejected.*Va de 70 a 320 mm', 'un rayo de 29 mm no existe');
select is(pg_temp.says(14, 'hub_old_mm', '135.0'), 'recorded', '135.0 es la misma medida que 135');
select is(pg_temp.says(13, 'spoke_gauge_designation', '"14g"'), 'recorded', 'lo que era texto se elige');
select is((select v.label from public.spec_facts f join public.spec_fact_values w on w.fact_id = f.id join public.spec_definition_values v on v.id = w.value_id
            where f.subject_id = pg_temp.i(13)), '14G', 'y queda con su nombre');
select is(pg_temp.says(15, 'spindle_interface', '"Cuadrado JIS"'), 'recorded', 'un volante cuadrado');
select is(pg_temp.says(15, 'required_spindle_length_mm', '122.5'), 'recorded', 'dice qué largo de eje pide');
select is(pg_temp.says(16, 'includes_spindle', 'false'), 'recorded', 'un motor sin eje');
select is(pg_temp.says(16, 'bb_shell_widths_mm', '["68", "73"]'), 'recorded', 'entra en las dos cajas');
select matches(pg_temp.says(16, 'bb_shell_width_mm', '68'), 'rejected', 'y no dice una sola');

-- La lectura automática ve la lista -----------------------------------------------------------
select ok((select jsonb_path_query_first(x->'fields', '$[*] ? (@.field == "bead_seat_diameter_mm")')->'options' ? '622'
             from public.product_sheet_read_input_internal(pg_temp.i(10), true) x), 'quien lee un nombre elige de la misma lista');
select is((select jsonb_path_query_first(x->'fields', '$[*] ? (@.field == "tire_etrto")')->>'written_like'
             from public.product_sheet_read_input_internal(pg_temp.i(11), true) x), '54-622', 'y sabe cómo se escribe');

-- Cambiar un campo ------------------------------------------------------------------------------
select throws_like($$ select public.spec_definitions_adjust_internal_v1('[{"k": "no_existe"}]') $$, '%No existe el campo%', 'un campo que no existe se dice');
select throws_like($$ select public.spec_definitions_adjust_internal_v1('[{"k": "tire_etrto", "rules": {"pattern": "^x$"}}]') $$, '%su propia forma%', 'la forma calza con su ejemplo');
select throws_like($$ select public.spec_definitions_adjust_internal_v1('[{"k": "spoke_length_mm", "rules": {"min": 500}}]') $$, '%al revés%', 'los límites van en orden');
select lives_ok($$ select public.spec_definitions_adjust_internal_v1('[{"k": "prueba_color", "new": {"label": "Color de prueba", "type": "text"}}]') $$, 'un campo nuevo');
select lives_ok($$ select public.spec_sheets_adjust_internal_v1('[{"s": "spoke", "in": [{"k": "prueba_color", "l": "Color de prueba"}]}]') $$, 'entra a su ficha');
select is(pg_temp.says(13, 'prueba_color', '"verde agua"'), 'recorded', 'y se llena');
select throws_like($$ select public.spec_definitions_adjust_internal_v1('[{"k": "prueba_color", "options": [{"v": "Verde"}, {"v": "Azul"}], "list": {"multi": false, "is": {}}}]') $$,
  '%sin traducción: verde agua%', 'un dato sin traducción frena el cambio');
select is((select data_type from public.spec_definitions where key = 'prueba_color'), 'text', 'y el campo sigue como estaba');
select is(public.spec_definitions_adjust_internal_v1('[{"k": "prueba_color", "options": [{"v": "Verde"}, {"v": "Azul"}], "list": {"multi": true, "is": {"verde agua": ["Verde", "Azul"]}}}]'),
  '{"fields": 1, "moved": 1}'::jsonb, 'con su traducción pasa a lista');
select is((select string_agg(v.label, '+' order by w.position) from public.spec_facts f join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'prueba_color'
             join public.spec_fact_values w on w.fact_id = f.id join public.spec_definition_values v on v.id = w.value_id), 'Verde+Azul', 'con todo lo que decía');
select ok((select e.fingerprint = public.spec_fact_fingerprint_internal_v1(f.tenant_id, f.id) from public.spec_facts f
             join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'prueba_color' join public.spec_fact_expert_fills e on e.fact_id = f.id),
  'y sigue siendo de quien lo llenó: otra investigación todavía lo puede corregir');
select is(public.spec_sheets_adjust_internal_v1('[{"s": "spoke", "why": "prueba", "out": ["prueba_color"]}]'), '{"sheets": 1, "archived": 1}'::jsonb, 'lo que sale de una ficha se archiva');
select is((select value from public.spec_facts_archive where product_id = pg_temp.i(13) and field_key = 'prueba_color'), '["Verde", "Azul"]'::jsonb, 'con su valor');
select throws_like($$ select public.spec_sheets_adjust_internal_v1('[{"s": "spoke", "out": ["rim_erd_mm"]}]') $$, '%no tiene%', 'sacar lo que no está se dice');
select throws_like($$ select public.spec_sheets_adjust_internal_v1('[{"s": "hub", "decides": ["a","b","c","d","e","f","g","h","i"]}]') $$, '%no tiene%', 'ni decide lo que no está');
select is((select count(*)::integer from public.spec_templates t cross join lateral jsonb_each(t.form_contract->'required_when') r
            where r.value->>'kind' = 'when' and r.value is distinct from t.form_contract->'allowed_when'->r.key), 0, 'lo que no corresponde no se pide');
select ok((select max(n) <= 8 from (select count(*) as n from public.spec_template_fields where store_highlight is not null group by template_id) x), 'ninguna ficha pide más de ocho');

-- Publicar una ficha entera no le quita la lista a sus números.
select lives_ok($$ select public.spec_sheets_publish_internal_v1('[{"s": "rim", "f": [{"k": "bead_seat_diameter_mm", "l": "Aro", "m": true, "p": true}]}]') $$, 'una ficha se publica');
select ok((select form_contract->'allowed_options'->'bead_seat_diameter_mm' ? '622' from public.spec_templates where key = 'rim' and tenant_id is null), 'y conserva su lista');

select ok(not has_function_privilege('authenticated', 'public.spec_definitions_adjust_internal_v1(jsonb)', 'execute')
      and not has_function_privilege('authenticated', 'public.spec_sheets_adjust_internal_v1(jsonb)', 'execute')
      and not has_function_privilege('anon', 'public.spec_cells_problem_internal_v1(jsonb,jsonb)', 'execute'), 'sólo el servidor cambia las fichas');

select * from finish();
rollback;
