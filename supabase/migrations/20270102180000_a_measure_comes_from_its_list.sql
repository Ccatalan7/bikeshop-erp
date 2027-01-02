-- Una medida se elige de su lista.
--
-- Hasta hoy, de 403 datos que deciden si algo calza, 176 se escribían a mano: se
-- podía guardar una cámara aro 27,6 o una llanta de 600. Lo que falta no son más
-- campos sino que los dos lados de una unión hablen igual: la llanta, el neumático
-- y la cámara dicen el mismo diámetro, tomado de la misma lista.
--
--   · un número puede tener lista en su ficha (form_contract.allowed_options) o
--     límites en su campo (validation_rules.min y max);
--   · un texto que es una medida tiene una forma (validation_rules.pattern y example);
--   · una celda de una tabla, lo mismo (validation_rules.cells);
--   · un texto que eran cinco respuestas pasa a ser una lista, con cada dato en uso
--     traducido: si alguno no tiene traducción, no se hace nada.

begin;

set local lock_timeout = '4s';
set local statement_timeout = '10min';

-- 1. Las reglas aceptan una lista de números ---------------------------------
do $patch$
declare
  v_def text;
  v_new text;
begin
  v_def := pg_get_functiondef('public.spec_template_rules_validate_internal_v1(uuid)'::regprocedure);
  v_new := replace(v_def,
    $old$       if dtype='boolean' then choices:='["true","false"]'; end if;
       if dtype not in$old$,
    $new$       if dtype='boolean' then choices:='["true","false"]'; end if;
       if dtype='number' then
         -- Cada medida, escrita de una sola manera: 27.5, nunca 27,5 ni 27.50.
         if exists(select 1 from jsonb_array_elements(e.value) v where jsonb_typeof(v)<>'string'
             or v#>>'{}' !~ '^(0|[1-9][0-9]*)([.][0-9]*[1-9])?$') or jsonb_array_length(e.value)=0
           or jsonb_array_length(e.value)<>(select count(distinct v) from jsonb_array_elements(e.value) v) then
           raise exception 'Las medidas de una lista se escriben como número y una sola vez: %',e.key using errcode='23514';
         end if;
         continue;
       end if;
       if dtype not in$new$);
  if v_new = v_def then raise exception 'No se encontró dónde aceptar medidas'; end if;
  execute v_new;

  v_def := pg_get_functiondef('public.spec_validate_draft_internal_v1(uuid,jsonb,text,text,text,text)'::regprocedure);
  v_new := replace(v_def,
    $old$          v_message := 'El valor está fuera del rango declarado para este campo.';$old$,
    $new$          v_message := 'Va de ' || replace(v_field.validation_rules->>'min','.',',') || ' a '
            || replace(v_field.validation_rules->>'max','.',',') || coalesce(' ' || nullif(btrim(v_field.unit),''),'') || '.';
          v_message := coalesce(v_message,'El valor está fuera del rango declarado para este campo.');$new$);
  if v_new = v_def then raise exception 'No se encontró el rango'; end if;
  v_def := v_new;
  v_new := replace(v_def,
    $old$    elsif v_field.data_type='json' and v_field.validation_rules ? 'rows_schema' then
      begin
        perform public.spec_rows_validate_internal_v1(v_field.validation_rules->'rows_schema',v_value);$old$,
    $new$    elsif v_field.data_type='text' and v_field.validation_rules ? 'pattern' then
      if (v_value#>>'{}') !~ (v_field.validation_rules->>'pattern') then
        v_message := 'Se escribe como ' || (v_field.validation_rules->>'example') || '.';
      end if;
    elsif v_field.data_type='json' and v_field.validation_rules ? 'rows_schema' then
      begin
        perform public.spec_rows_validate_internal_v1(v_field.validation_rules->'rows_schema',v_value);
        v_message := public.spec_cells_problem_internal_v1(v_field.validation_rules,v_value);$new$);
  if v_new = v_def then raise exception 'No se encontraron las tablas'; end if;
  v_def := v_new;
  v_new := replace(v_def,
    $old$    if v_allowed is not null and not ((case when v_contract->'rules_version'='2'::jsonb then$old$,
    $new$    if v_allowed is not null and v_field.data_type='number' then
      -- La lista de un número se compara como número: 135 y 135.0 son la misma medida.
      if v_message is null and not (trim_scale(public.spec_rule_normalize_internal_v1(v_value)::numeric)::text = any(v_allowed)) then
        v_message := 'no existe esa medida. Se elige de la lista.';
      end if;
    elsif v_allowed is not null and not ((case when v_contract->'rules_version'='2'::jsonb then$new$);
  if v_new = v_def then raise exception 'No se encontró la lista'; end if;
  execute v_new;

  -- Publicar una ficha entera no le quita la lista a sus números.
  v_def := pg_get_functiondef('public.spec_sheets_publish_internal_v1(jsonb)'::regprocedure);
  v_new := replace(v_def,
    $old$      where d.data_type in ('single_select', 'multi_select')
    )$old$,
    $new$      where d.data_type in ('single_select', 'multi_select')
      union all
      select x.k, coalesce(x.f->'o', (select t.form_contract->'allowed_options'->x.k from public.spec_templates t where t.id = v_template))
      from fields x
      join public.spec_definitions d on d.tenant_id is null and d.key = x.k and d.data_type = 'number'
    )$new$);
  if v_new = v_def then raise exception 'No se encontró la publicación'; end if;
  execute v_new;

  -- La lectura automática también ve la lista y la forma.
  v_def := pg_get_functiondef('public.product_sheet_read_input_internal(uuid,boolean)'::regprocedure);
  v_new := replace(v_def,
    $old$              and (not product.contract->'allowed_options' ? d.key or product.contract->'allowed_options'->d.key ? v.label)) end,$old$,
    $new$              and (not product.contract->'allowed_options' ? d.key or product.contract->'allowed_options'->d.key ? v.label))
          when d.data_type = 'number' then product.contract->'allowed_options'->d.key end,
        'range', case when d.data_type = 'number' and not product.contract->'allowed_options' ? d.key and d.validation_rules ?& array['min', 'max']
          then jsonb_build_array(d.validation_rules->'min', d.validation_rules->'max') end,
        'written_like', case when d.data_type = 'text' then d.validation_rules->'example' end,$new$);
  if v_new = v_def then raise exception 'No se encontró la lectura'; end if;
  execute v_new;
end $patch$;

-- 2. Una celda de una tabla también tiene su lista o sus límites --------------
create or replace function public.spec_cells_problem_internal_v1(p_rules jsonb, p_value jsonb)
returns text language sql immutable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select c.col->>'label' || ' ' || replace(cell.v, '.', ',') || ': '
         || case when rule.v ? 'one_of' then 'no existe esa medida. Se elige de la lista.'
            else 'va de ' || (rule.v->>'min') || ' a ' || (rule.v->>'max') || '.' end
    from jsonb_each(coalesce(p_rules->'cells', '{}')) rule(k, v)
    join jsonb_array_elements(p_rules->'rows_schema'->'columns') c(col) on c.col->>'key' = rule.k
   cross join jsonb_array_elements(case when jsonb_typeof(p_value->'rows') = 'array' then p_value->'rows' else '[]' end) r(row)
   cross join lateral (select r.row->'values'->>rule.k as v) cell
   where cell.v ~ '^[0-9]+([.][0-9]+)?$'
     and case when rule.v ? 'one_of' then not rule.v->'one_of' ? trim_scale(cell.v::numeric)::text
         else cell.v::numeric < (rule.v->>'min')::numeric or cell.v::numeric > (rule.v->>'max')::numeric end
   limit 1
$$;
revoke all on function public.spec_cells_problem_internal_v1(jsonb, jsonb) from public, anon, authenticated;

-- 3. Cambiar un campo del vocabulario ------------------------------------------
-- [{"k": campo, "new": {"label", "type", "unit", "help"}, "rules": {…; null quita},
--   "options": [{"v": valor, "d": cómo se lee, "r": [cómo lo dice un nombre]}],
--   "list": {"multi": bool, "is": {"texto de hoy": ["valor", …]}}}]
create or replace function public.spec_definitions_adjust_internal_v1(p_fields jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  item jsonb;
  opt jsonb;
  v_def public.spec_definitions%rowtype;
  v_code text;
  v_wrong text;
  v_rules jsonb;
  v_facts jsonb;
  v_moved integer := 0;
  v_fields integer := 0;
  fact record;
begin
  for item in select value from jsonb_array_elements(p_fields) loop
    select * into v_def from public.spec_definitions where key = item->>'k' and tenant_id is null for update;
    if not found then
      if not item ? 'new' then
        raise exception 'No existe el campo «%»', item->>'k' using errcode = '22023';
      end if;
      insert into public.spec_definitions (key, label, description, data_type, unit, is_compatibility_relevant)
      values (item->>'k', item#>>'{new,label}', item#>>'{new,help}', item#>>'{new,type}', item#>>'{new,unit}', true)
      returning * into v_def;
    end if;

    for opt in select value from jsonb_array_elements(coalesce(item->'options', '[]')) loop
      update public.spec_definition_values v set
        display_label = case when opt ? 'd' then nullif(btrim(opt->>'d'), '') else v.display_label end,
        reading_terms = case when opt ? 'r' then array(select distinct x from unnest(v.reading_terms || array(select jsonb_array_elements_text(opt->'r'))) x)
                        else v.reading_terms end,
        is_active = true, updated_at = now()
       where v.spec_definition_id = v_def.id and v.tenant_id is null and v.label = opt->>'v';
      if not found then
        v_code := btrim(regexp_replace(translate(lower(opt->>'v'), 'áéíóúüñ', 'aeiouun'), '[^a-z0-9]+', '_', 'g'), '_');
        v_code := left(case when v_code ~ '^[a-z]' then v_code else 'v_' || v_code end, 58);
        while exists (select from public.spec_definition_values v where v.spec_definition_id = v_def.id and v.code = v_code) loop
          v_code := v_code || '_b';
        end loop;
        insert into public.spec_definition_values (spec_definition_id, code, label, display_label, reading_terms, sort_order)
        values (v_def.id, v_code, opt->>'v', nullif(btrim(opt->>'d'), ''),
          array(select jsonb_array_elements_text(coalesce(opt->'r', '[]'))),
          coalesce((select max(v.sort_order) from public.spec_definition_values v where v.spec_definition_id = v_def.id), 0) + 10);
      end if;
    end loop;

    if item ? 'list' and v_def.data_type = 'text' then
      -- Ningún dato en uso se pierde: el que no tiene traducción frena el cambio entero.
      select string_agg(distinct coalesce(f.value_text, '(vacío)'), ' | ') into v_wrong
        from public.spec_facts f
       where f.spec_definition_id = v_def.id
         and not exists (select from public.spec_definition_values v where v.spec_definition_id = v_def.id and v.tenant_id is null
                          and v.label = any (case when item#>'{list,is}' ? f.value_text
                                             then array(select jsonb_array_elements_text(item#>'{list,is}'->f.value_text)) else array[f.value_text] end));
      if v_wrong is not null then
        raise exception 'El campo «%» tiene datos sin traducción: %', v_def.key, v_wrong using errcode = '23514';
      end if;
      select jsonb_agg(jsonb_build_object('id', f.id, 'tenant', f.tenant_id, 'said', f.value_text, 'same', exists (
               select from public.spec_fact_expert_fills e where e.fact_id = f.id
                  and e.fingerprint = public.spec_fact_fingerprint_internal_v1(f.tenant_id, f.id)))) into v_facts
        from public.spec_facts f where f.spec_definition_id = v_def.id;
      update public.spec_definitions set data_type = case when (item#>>'{list,multi}')::boolean then 'multi_select' else 'single_select' end,
        updated_at = now() where id = v_def.id returning * into v_def;
      for fact in select * from jsonb_to_recordset(coalesce(v_facts, '[]')) as x(id uuid, tenant uuid, said text, same boolean) loop
        update public.spec_facts set value_text = null where id = fact.id;
        insert into public.spec_fact_values (fact_id, value_id, position)
        select fact.id, v.id, (said.n - 1)::integer
          from jsonb_array_elements_text(coalesce(item#>'{list,is}'->fact.said, jsonb_build_array(fact.said))) with ordinality said(label, n)
          join public.spec_definition_values v on v.spec_definition_id = v_def.id and v.tenant_id is null and v.label = said.label;
        if fact.same then
          update public.spec_fact_expert_fills set fingerprint = public.spec_fact_fingerprint_internal_v1(fact.tenant, fact.id) where fact_id = fact.id;
        end if;
        v_moved := v_moved + 1;
      end loop;
    end if;

    v_rules := jsonb_strip_nulls(v_def.validation_rules || coalesce(item->'rules', '{}'));
    if v_rules ? 'pattern' and not coalesce((v_rules->>'example') ~ (v_rules->>'pattern'), false) then
      raise exception 'El ejemplo de «%» no tiene su propia forma', v_def.key using errcode = '22023';
    end if;
    if (v_rules->>'min')::numeric >= (v_rules->>'max')::numeric then
      raise exception 'Los límites de «%» están al revés', v_def.key using errcode = '22023';
    end if;
    update public.spec_definitions d set validation_rules = v_rules,
      allowed_values = case when d.data_type in ('single_select', 'multi_select') then
        (select jsonb_agg(v.label order by v.sort_order, v.label) from public.spec_definition_values v
          where v.spec_definition_id = d.id and v.tenant_id is null and v.is_active) else d.allowed_values end,
      updated_at = now()
     where d.id = v_def.id;
    v_fields := v_fields + 1;
  end loop;
  return jsonb_build_object('fields', v_fields, 'moved', v_moved);
end $$;
revoke all on function public.spec_definitions_adjust_internal_v1(jsonb) from public, anon, authenticated;

-- 4. Cambiar una ficha sin reescribirla --------------------------------------------
-- [{"s": ficha, "why": por qué, "out": [campo], "in": [{"k": campo, "l": rótulo, "w": condición}],
--   "lists": {campo: [medida]}, "add": {campo: [opción]}, "drop": {campo: [opción]}, "say": {campo: rótulo}, "decides": [campo]}]
create or replace function public.spec_sheets_adjust_internal_v1(p_sheets jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  sheet jsonb;
  c jsonb;
  part record;
  v_template uuid;
  v_wrong text;
  v_bucket text;
  v_decides text[];
  v_optional text[];
  v_main integer;
  v_archived integer := 0;
  v_count integer := 0;
  v_options jsonb;
begin
  for sheet in select value from jsonb_array_elements(p_sheets) loop
    select id, form_contract into v_template, c from public.spec_templates
     where key = sheet->>'s' and tenant_id is null for update;
    if v_template is null then
      raise exception 'No existe la ficha «%»', sheet->>'s' using errcode = '22023';
    end if;
    -- Lo que ya decidía sin exigirse, sigue sin exigirse.
    v_optional := array(select r.key from jsonb_each_text(c->'semantic_roles') r
                         where r.value = 'compatibility' and not c->'required_when' ? r.key);

    for part in select value as k from jsonb_array_elements_text(coalesce(sheet->'out', '[]')) loop
      v_archived := v_archived + public.spec_archive_facts_internal_v1(array(
        select f.id from public.spec_facts f
          join public.spec_definitions d on d.id = f.spec_definition_id and d.tenant_id is null and d.key = part.k
          join public.product_spec_bindings_internal_v1 b on b.product_id = f.subject_id and b.template_id = v_template
         where f.subject_type = 'product'), coalesce(sheet->>'why', 'El campo salió de la ficha'));
      delete from public.spec_template_fields tf using public.spec_definitions d
       where tf.template_id = v_template and d.id = tf.spec_definition_id and d.key = part.k and d.tenant_id is null;
      if not found then
        raise exception 'La ficha «%» no tiene «%»', sheet->>'s', part.k using errcode = '22023';
      end if;
      foreach v_bucket in array array['roles', 'semantic_roles', 'labels', 'allowed_when', 'required_when', 'allowed_options'] loop
        c := c #- array[v_bucket, part.k];
      end loop;
    end loop;

    for part in select value as f, value->>'k' as k from jsonb_array_elements(coalesce(sheet->'in', '[]')) loop
      insert into public.spec_template_fields (template_id, spec_definition_id, is_required, section_key, sort_order, store_label)
      select v_template, d.id, false,
             case when d.data_type = 'number' and nullif(btrim(d.unit), '') is not null then 'measurement' else 'primary' end, 9990, part.f->>'l'
        from public.spec_definitions d where d.tenant_id is null and d.key = part.k
      on conflict (template_id, spec_definition_id) do update set store_label = excluded.store_label, updated_at = now();
      if not found then
        raise exception 'No existe el campo «%»', part.k using errcode = '22023';
      end if;
      c := jsonb_set(jsonb_set(jsonb_set(c, array['roles', part.k], '"measurement"'), array['semantic_roles', part.k], '"intrinsic"'),
                     array['labels', part.k], part.f->'l');
      if part.f ? 'w' then c := jsonb_set(c, array['allowed_when', part.k], part.f->'w'); end if;
    end loop;

    for part in select key as k, value as v from jsonb_each(coalesce(sheet->'say', '{}')) loop
      c := jsonb_set(c, array['labels', part.k], part.v);
      update public.spec_template_fields tf set store_label = part.v#>>'{}', updated_at = now()
        from public.spec_definitions d where tf.template_id = v_template and d.id = tf.spec_definition_id and d.key = part.k;
    end loop;

    select string_agg(k, ', ') into v_wrong from (
      select jsonb_object_keys(coalesce(sheet->'lists', '{}') || coalesce(sheet->'add', '{}') || coalesce(sheet->'drop', '{}')) as k
      union select jsonb_array_elements_text(coalesce(sheet->'decides', '[]'))) named
     where not c->'roles' ? k;
    if v_wrong is not null then
      raise exception 'La ficha «%» no tiene: %', sheet->>'s', v_wrong using errcode = '22023';
    end if;

    for part in select key as k, value as v from jsonb_each(coalesce(sheet->'lists', '{}')) loop
      c := jsonb_set(c, array['allowed_options', part.k],
        (select jsonb_agg(trim_scale((x#>>'{}')::numeric)::text order by (x#>>'{}')::numeric) from jsonb_array_elements(part.v) x));
    end loop;
    for part in select k, coalesce(sheet->'add'->k, '[]') as more, coalesce(sheet->'drop'->k, '[]') as less
                  from (select jsonb_object_keys(coalesce(sheet->'add', '{}') || coalesce(sheet->'drop', '{}')) as k) named loop
      select coalesce(c->'allowed_options'->part.k, d.allowed_values) into v_options
        from public.spec_definitions d where d.tenant_id is null and d.key = part.k;
      v_options := (select jsonb_agg(o.v order by o.n) from (
        select v, min(n) as n from (select value#>>'{}' as v, ordinality as n from jsonb_array_elements(v_options) with ordinality
                                    union all select value#>>'{}', 900 + ordinality from jsonb_array_elements(part.more) with ordinality) u
         where v !~* '^desconocid' and not part.less ? v group by v) o);
      c := jsonb_set(c, array['allowed_options', part.k], v_options);
    end loop;

    if sheet ? 'decides' then
      v_decides := array(select jsonb_array_elements_text(sheet->'decides'));
      if cardinality(v_decides) > 8 then
        raise exception 'La ficha «%» pide más de ocho datos', sheet->>'s' using errcode = '22023';
      end if;
      -- Lo principal sigue siendo principal mientras quepa en ocho.
      v_main := cardinality(v_decides);
      for part in select d.key as k, tf.id, row_number() over (order by array_position(v_decides, d.key) nulls last, tf.sort_order) as n
                    from public.spec_template_fields tf join public.spec_definitions d on d.id = tf.spec_definition_id
                   where tf.template_id = v_template order by 3 loop
        if part.k = any (v_decides) then
          c := jsonb_set(jsonb_set(c, array['roles', part.k], '"primary"'), array['semantic_roles', part.k], '"compatibility"');
          c := case when part.k = any (v_optional) then c #- array['required_when', part.k]
               else jsonb_set(c, array['required_when', part.k], coalesce(c->'allowed_when'->part.k, '{"kind": "always"}')) end;
        else
          if c->'roles'->>part.k = 'primary' then
            v_main := v_main + 1;
            if v_main > 8 then c := jsonb_set(c, array['roles', part.k], '"measurement"'); end if;
          end if;
          c := jsonb_set(c, array['semantic_roles', part.k], '"intrinsic"') #- array['required_when', part.k];
        end if;
        update public.spec_template_fields set sort_order = part.n * 10, updated_at = now(),
          store_highlight = array_position(v_decides, part.k)::smallint where id = part.id;
      end loop;
    end if;

    update public.spec_templates set form_contract = c, updated_at = now() where id = v_template;
    v_count := v_count + 1;
  end loop;
  return jsonb_build_object('sheets', v_count, 'archived', v_archived);
end $$;
revoke all on function public.spec_sheets_adjust_internal_v1(jsonb) from public, anon, authenticated;

-- El buscador se vuelve a armar una vez al final, no con cada opción.
alter table public.spec_definitions disable trigger catalog_search_documents_forget_all;
alter table public.spec_definition_values disable trigger catalog_search_documents_forget_all;
alter table public.spec_templates disable trigger catalog_search_documents_forget_all;
alter table public.spec_template_fields disable trigger catalog_search_documents_forget_all;

-- 5. Un número se guarda de una sola manera: 135, no 135.0 ---------------------
do $$
declare
  fact record;
  v_same boolean;
begin
  for fact in select id, tenant_id from public.spec_facts where value_number::text <> trim_scale(value_number)::text loop
    v_same := exists (select from public.spec_fact_expert_fills e where e.fact_id = fact.id
                        and e.fingerprint = public.spec_fact_fingerprint_internal_v1(fact.tenant_id, fact.id));
    update public.spec_facts set value_number = trim_scale(value_number) where id = fact.id;
    if v_same then
      update public.spec_fact_expert_fills set fingerprint = public.spec_fact_fingerprint_internal_v1(fact.tenant_id, fact.id) where fact_id = fact.id;
    end if;
  end loop;
end $$;

-- 6. Ruedas y transmisión ----------------------------------------------------------
select public.spec_definitions_adjust_internal_v1($campos$[
  {"k": "axle_diameter_thread", "options": [{"v": "3/8\" x 24 tpi", "d": "3/8″ × 24 hilos por pulgada", "r": ["3/8 x 24 tpi", "3/8-24"]}, {"v": "5/16\" x 24 tpi", "d": "5/16″ × 24 hilos por pulgada", "r": ["5/16 x 24 tpi", "5/16-24"]}]},
  {"k": "axle_fit", "options": [{"v": "8 mm", "r": ["8mm"]}, {"v": "9 mm", "r": ["9mm"]}, {"v": "3/8\"", "r": ["3/8\""]}, {"v": "10 mm", "r": ["10mm"]}, {"v": "12 mm", "r": ["12mm"]}, {"v": "14 mm", "r": ["14mm"]}], "list": {"multi": false, "is": {}}},
  {"k": "axle_length_mm", "rules": {"min": 70, "max": 230}},
  {"k": "axle_nut_thread", "options": [{"v": "3/8\" x 24 tpi", "d": "3/8″ × 24 hilos por pulgada", "r": ["3/8 x 24 tpi", "3/8-24"]}, {"v": "5/16\" x 24 tpi", "d": "5/16″ × 24 hilos por pulgada", "r": ["5/16 x 24 tpi", "5/16-24"]}, {"v": "M9 x 1", "d": "M9 × 1 mm", "r": ["M9x1", "M9x1.0"]}]},
  {"k": "bb_shell_standard", "options": [{"v": "BSA / Caja inglesa 34,8 mm (1.37\") x 24", "d": "Inglesa BSA (con hilo)"}, {"v": "Americano 51,5 mm", "d": "Americana de 51,5 mm (sin hilo)"}, {"v": "BB86 / BB92 41 mm", "d": "BB86 / BB92 (a presión, 41 mm)"}]},
  {"k": "bb_shell_widths_mm", "new": {"label": "Anchos de caja admitidos (motor sin eje)", "type": "multi_select", "help": "Las cubetas integradas sirven en más de un ancho: con separadores, la misma entra en 68 y en 73."}, "options": [{"v": "68", "d": "68 mm"}, {"v": "73", "d": "73 mm"}, {"v": "70", "d": "70 mm"}, {"v": "83", "d": "83 mm"}, {"v": "86.5", "d": "86,5 mm"}, {"v": "89.5", "d": "89,5 mm"}, {"v": "92", "d": "92 mm"}, {"v": "100", "d": "100 mm"}]},
  {"k": "bead_seat_diameter_mm", "options": [{"v": "152", "d": "152 · aro 10"}, {"v": "203", "d": "203 · aro 12"}, {"v": "254", "d": "254 · aro 14"}, {"v": "305", "d": "305 · aro 16"}, {"v": "317", "d": "317 · aro 16 poco común"}, {"v": "349", "d": "349 · aro 16 angosto"}, {"v": "355", "d": "355 · aro 18"}, {"v": "406", "d": "406 · aro 20"}, {"v": "451", "d": "451 · aro 20 angosto"}, {"v": "457", "d": "457 · aro 22"}, {"v": "507", "d": "507 · aro 24"}, {"v": "520", "d": "520 · aro 24 de ruta"}, {"v": "540", "d": "540 · aro 24 angosto"}, {"v": "559", "d": "559 · aro 26"}, {"v": "571", "d": "571 · 650C"}, {"v": "584", "d": "584 · aro 27,5 y 650B"}, {"v": "590", "d": "590 · 26 × 1 3/8"}, {"v": "622", "d": "622 · aro 29 y 700C"}, {"v": "630", "d": "630 · aro 27"}, {"v": "635", "d": "635 · 28 × 1 1/2"}]},
  {"k": "bolt_count", "rules": {"min": 3, "max": 5, "integer": true}},
  {"k": "chain_guide_mount_type", "options": [{"v": "BB mount", "d": "Al motor"}, {"v": "Seat tube", "d": "Al tubo de asiento"}]},
  {"k": "chain_profile_family", "options": [{"v": "Universal 5-8v", "d": "Uso general (5 a 8 v)"}, {"v": "Universal 9-11v", "d": "Uso general (9 a 11 v)"}, {"v": "Single speed / BMX", "d": "Una velocidad / BMX"}]},
  {"k": "chainring_teeth", "rules": {"pattern": "^[2-6][0-9](/[2-6][0-9]){0,2}$", "example": "42/34/24"}},
  {"k": "cogs_text", "rules": {"pattern": "^([1-9][0-9]?)(-[1-9][0-9]){0,12}$", "example": "11-13-15-17-20-23-26-34"}},
  {"k": "drum_diameter_mm", "rules": {"min": 60, "max": 110, "integer": true}},
  {"k": "fits_wheel_sizes", "options": [{"v": "12\""}, {"v": "14\""}, {"v": "16\""}, {"v": "18\""}, {"v": "20\""}, {"v": "22\""}, {"v": "24\""}, {"v": "26\""}, {"v": "27\""}, {"v": "27.5\""}, {"v": "28\""}, {"v": "29\""}, {"v": "700c"}, {"v": "650b"}], "list": {"multi": true, "is": {"12 a 20": ["12\"", "14\"", "16\"", "18\"", "20\""], "22 a 26": ["22\"", "24\"", "26\""], "24 a 29": ["24\"", "26\"", "27.5\"", "29\"", "700c"], "16": ["16\""], "26": ["26\""], "700C": ["700c"]}}},
  {"k": "freewheel_thread_standard", "options": [{"v": "1.37\" x 24 tpi (ISO)", "d": "Estándar (1,37″ × 24)"}]},
  {"k": "front_derailleur_cable_pull", "options": [{"v": "Tiro arriba (top pull)", "d": "Por arriba (top pull)"}, {"v": "Tiro abajo (down pull)", "d": "Por abajo (down pull)"}, {"v": "Doble tiro (dual pull)", "d": "Por arriba o por abajo (dual pull)"}]},
  {"k": "glue_volume_ml", "rules": {"min": 1, "max": 250}},
  {"k": "hanger_frame_interface", "options": [{"v": "Con uña / claw sobre el eje", "d": "Con pata, sobre el eje"}, {"v": "Puntera con anclaje propio del cuadro", "d": "Propia de ese cuadro"}]},
  {"k": "included_chainring_count", "rules": {"min": 0, "max": 3, "integer": true}},
  {"k": "length_m", "rules": {"min": 0.1, "max": 100}},
  {"k": "lever_cable_pull", "options": [{"v": "Tiro largo (V-brake / disco mecánico tiro largo)", "d": "Tiro largo (V-brake y disco mecánico MTB)"}, {"v": "Tiro corto (ruta / cantilever / caliper)", "d": "Tiro corto (ruta, cantilever y herradura)"}]},
  {"k": "max_load_kg", "rules": {"min": 0.1, "max": 120}},
  {"k": "max_pressure_psi", "rules": {"min": 10, "max": 400}},
  {"k": "max_tire_width_mm", "rules": {"min": 15, "max": 125}},
  {"k": "nipple_thread", "options": [{"v": "14G", "d": "14G (rayo de 2 mm)"}, {"v": "15G (1.8 mm)", "d": "15G (rayo de 1,8 mm)"}, {"v": "13G", "d": "13G (rayo de 2,3 mm)"}]},
  {"k": "pack_quantity", "rules": {"min": 1, "max": 500, "integer": true}},
  {"k": "patch_count", "rules": {"min": 1, "max": 200, "integer": true}},
  {"k": "pedal_intended_rider", "options": [{"v": "Niño", "r": ["infantil"]}, {"v": "Adulto"}, {"v": "Urbano / paseo", "r": ["city", "paseo", "urbano"]}, {"v": "MTB"}, {"v": "BMX"}, {"v": "Descenso", "r": ["dh", "downhill"]}, {"v": "Ruta"}], "list": {"multi": true, "is": {"Adulto, uso urbano": ["Adulto", "Urbano / paseo"], "MTB, adulto": ["Adulto", "MTB"], "Adulto, MTB": ["Adulto", "MTB"], "BMX o descenso": ["BMX", "Descenso"], "MTB y BMX": ["MTB", "BMX"], "Uso urbano": ["Urbano / paseo"], "MTB, ruta y BMX de carrera": ["MTB", "BMX", "Ruta"]}}},
  {"k": "pedal_thread", "options": [{"v": "9/16", "d": "9/16″ (la de adulto)"}, {"v": "1/2", "d": "1/2″ (niño y biela de una pieza)"}]},
  {"k": "pedal_thread_standard", "options": [{"v": "9/16\" x 20 TPI", "d": "9/16″ (la de adulto)"}, {"v": "1/2\" x 20 TPI", "d": "1/2″ (niño y biela de una pieza)"}]},
  {"k": "peg_length_mm", "rules": {"min": 50, "max": 160}},
  {"k": "platform_width_mm", "rules": {"min": 40, "max": 150}},
  {"k": "plug_count", "rules": {"min": 1, "max": 100, "integer": true}},
  {"k": "rear_derailleur_mount_type", "options": [{"v": "Pata/postiza estándar", "d": "Para apernar (a la postiza)"}, {"v": "Con uña / claw", "d": "Con pata (trae su uña)"}]},
  {"k": "rear_derailleur_total_capacity_teeth", "rules": {"min": 10, "max": 55, "integer": true}},
  {"k": "required_spindle_length_mm", "new": {"label": "Largo de eje que pide (mm)", "type": "number", "unit": "mm", "help": "El largo del eje de motor que pide el fabricante del volante: un FC-TY301 usa 122,5."}},
  {"k": "rim_bead_profile", "options": [{"v": "Con gancho (hooked)", "d": "Con gancho"}]},
  {"k": "rim_erd_mm", "rules": {"min": 120, "max": 650}},
  {"k": "rim_external_width_mm", "rules": {"min": 12, "max": 100}},
  {"k": "rim_internal_width_mm", "rules": {"min": 10, "max": 85}},
  {"k": "rim_profile_height_mm", "rules": {"min": 8, "max": 100}},
  {"k": "roll_length_m", "rules": {"min": 0.5, "max": 100}},
  {"k": "sealant_volume_ml", "rules": {"min": 10, "max": 5000}},
  {"k": "shift_actuation_family", "options": [{"v": "Friccion / universal", "d": "Fricción (sin pasos)"}, {"v": "Shimano SIS 6-9v", "d": "Shimano SIS (6 a 9 v)"}, {"v": "Shimano Dynasys 10v", "d": "Shimano Dyna-Sys (10 v)"}, {"v": "Shimano Dynasys 11/12v", "d": "Shimano Dyna-Sys (11 y 12 v)"}]},
  {"k": "shifter_front_positions", "rules": {"min": 2, "max": 3, "integer": true}},
  {"k": "skewer_length_mm", "rules": {"min": 70, "max": 230}},
  {"k": "spindle_designation", "options": [{"v": "3R", "r": ["3-R"]}, {"v": "5U", "r": ["5-U"]}, {"v": "3P", "r": ["3-P"]}, {"v": "3H", "r": ["3-H"]}, {"v": "3N", "r": ["3-N"]}, {"v": "3S", "r": ["3-S"]}, {"v": "3U", "r": ["3-U"]}], "list": {"multi": false, "is": {}}},
  {"k": "spindle_interface", "options": [{"v": "Cuadrado JIS", "d": "Cuadrado JIS (Shimano y la mayoría)"}, {"v": "Cuadrado ISO", "d": "Cuadrado ISO (Campagnolo y europeos antiguos)"}, {"v": "Hollowtech / 24mm", "d": "Integrado de 24 mm (Hollowtech)"}, {"v": "SRAM GXP 24/22", "d": "SRAM GXP (24 y 22 mm)"}, {"v": "SRAM DUB 28.99mm", "d": "SRAM DUB (28,99 mm)"}, {"v": "Cuadrado JIS de perfil bajo", "d": "Cuadrado JIS corto (Dura-Ace antiguo)", "r": ["jis perfil bajo", "low profile jis"]}]},
  {"k": "spindle_interface_accepted", "options": [{"v": "Hollowtech / 24mm", "d": "Integrado de 24 mm (Hollowtech)"}, {"v": "SRAM GXP 24/22", "d": "SRAM GXP (24 y 22 mm)"}, {"v": "SRAM DUB 28.99mm", "d": "SRAM DUB (28,99 mm)"}]},
  {"k": "spoke_finish_declared", "options": [{"v": "Negro", "r": ["negro"]}, {"v": "Cromado", "r": ["cromado"]}, {"v": "Plateado", "r": ["plateado"]}, {"v": "Natural", "r": ["natural"]}, {"v": "Galvanizado", "r": ["galvanizado"]}, {"v": "Dorado", "r": ["dorado"]}], "list": {"multi": false, "is": {}}},
  {"k": "spoke_gauge_designation", "options": [{"v": "14G", "r": ["14 G", "14g"]}, {"v": "15G", "r": ["15 G", "15g"]}, {"v": "13G", "r": ["13 G", "13g"]}, {"v": "12G", "r": ["12 G", "12g"]}, {"v": "16G", "r": ["16 G", "16g"]}, {"v": "14/15/14G", "r": ["14/15/14 G", "14/15/14g"]}], "list": {"multi": false, "is": {}}},
  {"k": "spoke_length_mm", "rules": {"min": 70, "max": 320}},
  {"k": "spoke_material_declared", "options": [{"v": "Acero inoxidable", "r": ["inoxidable"]}, {"v": "Acero", "r": ["steel"]}, {"v": "Acero galvanizado", "r": ["galvanizado"]}, {"v": "Aluminio", "r": ["aluminium"]}, {"v": "Titanio", "r": ["titanium"]}], "list": {"multi": false, "is": {}}},
  {"k": "spoke_thread_standard", "options": [{"v": "2 mm x 56 TPI", "d": "2 mm × 56 TPI (confirmar norma)", "r": ["2 mm × 56 TPI"]}, {"v": "FG 2.3", "r": ["FG 2,3"]}, {"v": "FG 2", "r": ["FG2"]}, {"v": "FG 2.6", "r": ["FG 2,6"]}, {"v": "BC 2", "r": ["BC2"]}, {"v": "BC 1.8", "r": ["BC 1,8"]}], "list": {"multi": false, "is": {}}},
  {"k": "thru_axle_length_mm", "rules": {"min": 85, "max": 230}},
  {"k": "tire_etrto", "rules": {"pattern": "^[1-9][0-9]{1,2}(/[1-9][0-9]{1,2})?-(152|203|254|305|317|349|355|406|451|457|507|520|540|559|571|584|590|622|630|635)$", "example": "54-622"}},
  {"k": "tire_max_pressure_psi", "rules": {"min": 5, "max": 200}},
  {"k": "tire_weight_g", "rules": {"min": 80, "max": 3000}},
  {"k": "tire_width_max_mm", "rules": {"min": 15, "max": 125}},
  {"k": "tire_width_min_mm", "rules": {"min": 15, "max": 125}},
  {"k": "tire_width_mm", "rules": {"min": 15, "max": 125}},
  {"k": "tube_fit_rows", "rules": {"cells": {"bead_seat_diameter_mm": {"one_of": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "reads": {"152": "152 · aro 10", "203": "203 · aro 12", "254": "254 · aro 14", "305": "305 · aro 16", "317": "317 · aro 16 poco común", "349": "349 · aro 16 angosto", "355": "355 · aro 18", "406": "406 · aro 20", "451": "451 · aro 20 angosto", "457": "457 · aro 22", "507": "507 · aro 24", "520": "520 · aro 24 de ruta", "540": "540 · aro 24 angosto", "559": "559 · aro 26", "571": "571 · 650C", "584": "584 · aro 27,5 y 650B", "590": "590 · 26 × 1 3/8", "622": "622 · aro 29 y 700C", "630": "630 · aro 27", "635": "635 · 28 × 1 1/2"}}, "width_min_mm": {"min": 15, "max": 125}, "width_max_mm": {"min": 15, "max": 125}}}},
  {"k": "valve_heads_supported", "options": [{"v": "Presta (francesa)", "d": "Francesa (Presta)"}, {"v": "Schrader (americana / auto)", "d": "Auto (Schrader)"}, {"v": "Dunlop (inglesa)", "d": "Inglesa (Dunlop)"}]},
  {"k": "valve_standard", "options": [{"v": "Auto (Schrader / americana)", "d": "Auto (Schrader)"}, {"v": "Dunlop (inglesa)", "d": "Inglesa (Dunlop)"}]},
  {"k": "wheel_size", "options": [{"v": "14\"", "r": ["14″", "aro 14"]}, {"v": "18\"", "r": ["18″", "aro 18"]}, {"v": "22\"", "r": ["22″", "aro 22"]}, {"v": "27\"", "r": ["27″", "aro 27"]}, {"v": "28\"", "r": ["28″", "aro 28"]}, {"v": "650c", "r": ["650 c"]}]},
  {"k": "width_mm", "rules": {"min": 1, "max": 600}}
]$campos$::jsonb) as campos;

select public.spec_sheets_adjust_internal_v1($fichas$[
  {"s": "bottom_bracket", "lists": {"bb_shell_width_mm": ["68", "70", "73", "83", "86.5", "89.5", "92", "100"], "spindle_length_mm": ["103", "107", "108", "109", "109.5", "110", "110.5", "111", "113", "113.5", "115", "116", "117.5", "118", "118.5", "119", "120", "121", "122", "122.5", "123", "124", "124.5", "125", "125.5", "126", "127", "127.5", "128", "131"]}, "drop": {"spindle_interface_accepted": ["Cuadrado JIS", "Cuadrado ISO", "Con chaveta", "ISIS", "Octalink", "Powerspline"]}, "in": [{"k": "bb_shell_widths_mm", "l": "Anchos de caja", "w": {"kind": "when", "rows": [[{"field": "includes_spindle", "value": false, "operator": "eq", "value_type": "boolean"}]]}}, {"k": "bb_shell_width_mm", "l": "Ancho de la caja", "w": {"kind": "when", "rows": [[{"field": "includes_spindle", "value": true, "operator": "eq", "value_type": "boolean"}]]}}], "decides": ["bb_shell_standard", "includes_spindle", "bb_shell_width_mm", "bb_shell_widths_mm", "spindle_interface", "spindle_length_mm", "spindle_interface_accepted"]},
  {"s": "bottom_bracket_axle", "lists": {"bb_shell_width_mm": ["68", "70", "73", "83", "86.5", "89.5", "92", "100"], "spindle_length_mm": ["103", "107", "108", "109", "109.5", "110", "110.5", "111", "113", "113.5", "115", "116", "117.5", "118", "118.5", "119", "120", "121", "122", "122.5", "123", "124", "124.5", "125", "125.5", "126", "127", "127.5", "128", "131"]}, "out": ["crank_bolt_thread"], "decides": ["spindle_designation", "spindle_interface", "spindle_length_mm", "bb_shell_width_mm"]},
  {"s": "bottom_bracket_bearing", "lists": {"bb_ball_count_per_side": ["7", "8", "9", "10", "11", "12", "13"]}, "out": ["bearing_size_code", "bearing_inner_diameter_mm", "bearing_outer_diameter_mm"], "decides": ["bb_ball_size_in", "bb_ball_count_per_side"]},
  {"s": "bottom_bracket_cup", "lists": {"bb_cup_outer_diameter_mm": ["34.8", "35", "36", "37", "41.2", "51.5"]}, "out": ["bb_shell_width_mm"], "decides": ["bb_shell_standard", "bb_cup_thread_pair", "bb_cup_outer_diameter_mm"]},
  {"s": "brake_shift_combined_control", "lists": {"shifter_indexed_positions": ["5", "6", "7", "8", "9", "10", "11", "12", "13"], "handlebar_clamp_mm": ["22.2", "23.5", "23.8", "24", "24.2"]}, "drop": {"shift_actuation_family": ["Otro"]}, "decides": ["shifter_position", "shifter_indexed_positions", "shifter_front_positions", "shift_actuation_family", "brake_actuation", "lever_cable_pull", "handlebar_clamp_mm"]},
  {"s": "cassette", "lists": {"sprocket_count": ["1", "5", "6", "7", "8", "9", "10", "11", "12", "13"], "smallest_cog_teeth": ["9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22"], "largest_cog_teeth": ["14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29", "30", "32", "34", "36", "38", "40", "42", "44", "46", "48", "50", "51", "52"]}, "drop": {"shift_technology": ["Otro"]}, "decides": ["cassette_spline_standard", "sprocket_count", "smallest_cog_teeth", "largest_cog_teeth", "shift_technology"]},
  {"s": "cassette_lockring", "drop": {"target_rear_drive_interface": ["Rueda libre roscada 1.37\" x 24 tpi", "Rueda libre roscada M30 x 1 (BMX)", "Piñón fijo roscado 1.37\" x 24 tpi + contratuerca 1.29\" x 24 tpi izquierda", "Contrapedal"]}, "out": ["material"], "decides": ["target_rear_drive_interface", "smallest_cog_fit"]},
  {"s": "cassette_spacer", "lists": {"spacer_thickness_mm": ["0.5", "1", "1.5", "1.85", "2", "2.5", "3", "4.5"]}, "drop": {"target_rear_drive_interface": ["Rueda libre roscada 1.37\" x 24 tpi", "Rueda libre roscada M30 x 1 (BMX)", "Piñón fijo roscado 1.37\" x 24 tpi + contratuerca 1.29\" x 24 tpi izquierda", "Contrapedal"]}},
  {"s": "chain", "lists": {"link_count": ["80", "84", "86", "88", "90", "92", "94", "96", "98", "100", "102", "104", "106", "108", "110", "112", "114", "116", "118", "120", "122", "124", "126", "128", "130", "132", "134", "136", "138", "140"], "chain_outer_width_mm": ["5.2", "5.25", "5.3", "5.6", "5.62", "5.65", "5.88", "5.95", "6.6", "6.7", "7.1", "7.3", "7.8", "8.6"]}, "drop": {"chain_profile_family": ["Otro", "KMC compatible"]}, "decides": ["chain_speeds", "chain_profile_family", "chain_width_family", "link_count"]},
  {"s": "chain_guide", "lists": {"chainring_teeth_min": ["24", "26", "28", "30", "32", "34", "36", "38", "40", "42", "44", "46", "48", "50", "52"], "chainring_teeth_max": ["24", "26", "28", "30", "32", "34", "36", "38", "40", "42", "44", "46", "48", "50", "52"]}, "drop": {"chain_guide_mount_type": ["Otro"]}, "out": ["chainline_mm"], "decides": ["chain_guide_mount_type", "chainring_teeth_min", "chainring_teeth_max"]},
  {"s": "chain_link", "lists": {"chain_link_pack_qty": ["1", "2", "3", "4", "5", "6", "8", "10", "12", "20", "25", "50", "100"]}, "drop": {"chain_connector_type": ["Otro"]}, "decides": ["chain_speeds", "chain_width_family", "chain_connector_type"]},
  {"s": "chainring", "lists": {"teeth_count": ["20", "22", "24", "25", "26", "27", "28", "30", "32", "33", "34", "35", "36", "37", "38", "39", "40", "41", "42", "43", "44", "45", "46", "47", "48", "49", "50", "52", "53", "54"], "chainring_bcd_mm": ["58", "64", "68", "74", "76", "80", "88", "94", "96", "104", "107", "110", "120", "130", "135"]}, "out": ["chainring_offset_mm"], "decides": ["chainring_package_kind", "teeth_count", "chainring_mount_type", "chainring_bcd_mm", "chainring_bolt_pattern_symmetric", "narrow_wide", "chain_width_family"]},
  {"s": "chainring_guard", "lists": {"chainring_bcd_mm": ["58", "64", "68", "74", "76", "80", "88", "94", "96", "104", "107", "110", "120", "130", "135"], "covers_teeth_max": ["32", "34", "36", "38", "40", "42", "44", "46", "48", "50", "52"]}, "out": ["material"], "decides": ["chainring_bcd_mm", "bolt_count", "covers_teeth_max"]},
  {"s": "crank_arm", "lists": {"crank_arm_length_mm": ["89", "100", "102", "110", "114.3", "115", "120", "125", "127", "130", "135", "140", "145", "150", "152", "152.4", "155", "160", "162.5", "165", "167.5", "170", "172.5", "175", "177.5", "180"]}, "decides": ["crank_side", "spindle_interface", "crank_arm_length_mm", "pedal_thread", "crank_arm_system_construction"]},
  {"s": "crankset", "lists": {"crank_arm_length_mm": ["89", "100", "102", "110", "114.3", "115", "120", "125", "127", "130", "135", "140", "145", "150", "152", "152.4", "155", "160", "162.5", "165", "167.5", "170", "172.5", "175", "177.5", "180"], "chainline_mm": ["42", "43.5", "44", "45", "46", "47", "47.5", "48", "48.8", "49", "49.5", "50", "51", "51.8", "52", "53", "54", "55", "56.5"], "required_spindle_length_mm": ["103", "107", "108", "109", "109.5", "110", "110.5", "111", "113", "113.5", "115", "116", "117.5", "118", "118.5", "119", "120", "121", "122", "122.5", "123", "124", "124.5", "125", "125.5", "126", "127", "127.5", "128", "131"]}, "decides": ["chainring_teeth", "spindle_interface", "required_spindle_length_mm", "crank_arm_length_mm", "chainring_mounting", "pedal_thread"], "in": [{"k": "required_spindle_length_mm", "l": "Largo de eje que pide", "w": {"kind": "when", "rows": [[{"field": "spindle_interface", "value": ["Cuadrado JIS", "Cuadrado ISO", "Cuadrado JIS de perfil bajo", "Octalink", "ISIS"], "operator": "in", "value_type": "token"}]]}}]},
  {"s": "derailleur_hanger", "decides": ["hanger_model_code", "hanger_frame_interface", "fits_models"]},
  {"s": "derailleur_hanger_extender", "lists": {"claimed_max_cog_teeth": ["36", "40", "42", "46", "48", "50", "52"]}, "out": ["extension_mm"], "decides": ["hanger_interface", "claimed_max_cog_teeth"]},
  {"s": "derailleur_pulley", "lists": {"pulley_teeth": ["10", "11", "12", "13", "14", "15", "16", "17", "18"]}, "out": ["pulley_width_mm", "pulley_bore_diameter_mm"], "decides": ["pulley_teeth", "pulley_package_kind"]},
  {"s": "drivetrain_kit", "lists": {"crank_arm_length_mm": ["89", "100", "102", "110", "114.3", "115", "120", "125", "127", "130", "135", "140", "145", "150", "152", "152.4", "155", "160", "162.5", "165", "167.5", "170", "172.5", "175", "177.5", "180"]}, "drop": {"shift_actuation_family": ["Otro"]}, "decides": ["kit_contents", "drivetrain_speeds", "shift_actuation_family"]},
  {"s": "fixed_cog", "lists": {"single_cog_teeth": ["12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22"]}, "decides": ["cog_thread_standard", "chain_width_family", "single_cog_teeth"]},
  {"s": "freewheel", "lists": {"sprocket_count": ["1", "5", "6", "7", "8", "9", "10", "11", "12", "13"], "smallest_cog_teeth": ["9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22"], "largest_cog_teeth": ["14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29", "30", "32", "34", "36", "38", "40", "42", "44", "46", "48", "50", "51", "52"]}, "drop": {"freewheel_thread_standard": ["Francés 34.7 x 1", "Italiano 35 x 24"]}, "decides": ["freewheel_thread_standard", "sprocket_count", "smallest_cog_teeth", "largest_cog_teeth", "chain_width_family"]},
  {"s": "front_derailleur", "lists": {"top_chainring_max_teeth": ["32", "34", "36", "38", "39", "40", "42", "44", "46", "48", "50", "52", "53", "54", "55"]}, "drop": {"shift_actuation_family": ["Otro"], "front_derailleur_mount_type": ["Otro"]}, "decides": ["front_chainring_count", "front_derailleur_mount_type", "front_derailleur_tube_mm", "front_derailleur_cable_pull", "top_chainring_max_teeth"]},
  {"s": "hub", "lists": {"spoke_hole_count": ["16", "18", "20", "24", "28", "32", "36", "40", "48"], "hub_old_mm": ["74", "100", "110", "120", "126", "130", "135", "141", "142", "148", "150", "157"], "hub_axle_diameter_mm": ["8", "9", "9.5", "10", "12", "14", "15", "20"]}, "decides": ["hub_package_position", "spoke_hole_count", "hub_axle_mount_kind", "hub_axle_diameter_mm", "hub_old_mm", "hub_drive_receiver_kind", "cassette_spline_standard", "rotor_mount_type"]},
  {"s": "hub_axle", "out": ["fits_models"], "decides": ["wheel_position", "axle_diameter_thread", "axle_length_mm", "axle_hollow"], "add": {"axle_diameter_thread": ["3/8\" x 24 tpi", "5/16\" x 24 tpi"]}},
  {"s": "hub_small_part", "out": ["fits_models"], "decides": ["hub_part_kind", "wheel_position", "axle_diameter_thread"], "add": {"axle_diameter_thread": ["3/8\" x 24 tpi", "5/16\" x 24 tpi"]}},
  {"s": "pedal", "drop": {"pedal_thread_standard": ["1\" x 24 TPI (Shimano Dyna Drive)", "M14 x 1.25", "Otro"]}, "decides": ["pedal_thread_standard", "pedal_type", "cleat_system"]},
  {"s": "pedal_peg", "out": ["peg_diameter_mm"], "decides": ["peg_axle_fit", "peg_length_mm"]},
  {"s": "rear_derailleur", "lists": {"rear_derailleur_max_teeth": ["25", "26", "27", "28", "29", "30", "32", "34", "36", "38", "40", "42", "44", "46", "48", "50", "51", "52"]}, "drop": {"shift_actuation_family": ["Otro"], "rear_derailleur_mount_type": ["Extensor de pata", "Otro"], "derailleur_cage_length": ["Otro"]}, "decides": ["rear_derailleur_mount_type", "drivetrain_speeds", "shift_actuation_family", "rear_derailleur_max_teeth", "front_chainring_count", "rear_derailleur_total_capacity_teeth"]},
  {"s": "reflector", "decides": ["color", "length_m", "width_mm"]},
  {"s": "rim", "lists": {"bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "spoke_hole_count": ["16", "18", "20", "24", "28", "32", "36", "40", "48"]}, "drop": {"valve_standard": ["Otra"]}, "decides": ["bead_seat_diameter_mm", "spoke_hole_count", "brake_track", "valve_standard", "rim_internal_width_mm", "rim_bead_profile", "rim_tubeless_ready", "rim_wall_type"]},
  {"s": "rim_strip", "lists": {"bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "strip_width_mm": ["12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "30", "32", "35", "40"]}},
  {"s": "shifter", "lists": {"shifter_indexed_positions": ["5", "6", "7", "8", "9", "10", "11", "12", "13"], "handlebar_clamp_mm": ["22.2", "23.5", "23.8", "24", "24.2"]}, "drop": {"shift_actuation_family": ["Otro"]}, "decides": ["shifter_position", "shifter_actuation_mode", "shifter_indexed_positions", "shifter_front_positions", "shift_actuation_family", "handlebar_clamp_mm"]},
  {"s": "spoke", "decides": ["spoke_length_mm", "spoke_head_interface", "spoke_gauge_designation"]},
  {"s": "spoke_nipple", "lists": {"nipple_length_mm": ["10", "12", "13", "14", "14.5", "15", "16", "18", "20"]}},
  {"s": "tire", "lists": {"bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "tire_tpi": ["20", "22", "24", "26", "27", "30", "33", "50", "60", "66", "67", "72", "90", "120", "127", "180", "220", "240", "300", "320"]}, "decides": ["bead_seat_diameter_mm", "tire_etrto", "tire_width_mm", "tire_tubeless_ready", "tire_use"]},
  {"s": "tire_liner", "lists": {"bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"]}},
  {"s": "tube", "lists": {"valve_length_mm_value": ["20", "25", "30", "32", "33", "34", "35", "36", "38", "40", "42", "44", "45", "48", "50", "52", "55", "60", "65", "70", "75", "80", "90", "100"]}, "drop": {"valve_standard": ["Otra"]}},
  {"s": "tube_repair", "in": [{"k": "pack_quantity", "l": "Unidades", "w": {"kind": "when", "rows": [[{"field": "repair_kind", "value": "Pegamento / solución", "operator": "eq", "value_type": "token"}]]}}], "decides": ["repair_kind", "pack_quantity"]},
  {"s": "tubeless_consumable", "decides": ["consumable_kind", "sealant_volume_ml"]},
  {"s": "tubeless_repair", "decides": ["plug_size", "plug_count"]},
  {"s": "tubeless_tape", "lists": {"tape_width_mm": ["15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29", "30", "31", "32", "33", "34", "35", "36", "38", "40", "45", "50"]}, "out": ["tubeless_tape_application"], "decides": ["tape_width_mm", "roll_length_m"]},
  {"s": "tubeless_valve", "lists": {"valve_length_mm_value": ["20", "25", "30", "32", "33", "34", "35", "36", "38", "40", "42", "44", "45", "48", "50", "52", "55", "60", "65", "70", "75", "80", "90", "100"]}, "drop": {"valve_standard": ["Otra"]}, "decides": ["valve_standard", "valve_length_mm_value"]},
  {"s": "valve_small_part", "lists": {"valve_length_mm_value": ["20", "25", "30", "32", "33", "34", "35", "36", "38", "40", "42", "44", "45", "48", "50", "52", "55", "60", "65", "70", "75", "80", "90", "100"]}, "drop": {"valve_standard": ["Otra"]}},
  {"s": "wheel", "lists": {"bead_seat_diameter_mm": ["152", "203", "254", "305", "317", "349", "355", "406", "451", "457", "507", "520", "540", "559", "571", "584", "590", "622", "630", "635"], "spoke_hole_count": ["16", "18", "20", "24", "28", "32", "36", "40", "48"], "hub_old_mm": ["74", "100", "110", "120", "126", "130", "135", "141", "142", "148", "150", "157"]}, "decides": ["wheel_position", "bead_seat_diameter_mm", "axle_type", "hub_old_mm", "hub_drive_receiver_kind", "cassette_spline_standard", "hub_rotor_mount_present", "rotor_mount_type"]},
  {"s": "wheel_retention", "out": ["thru_axle_diameter_mm"], "decides": ["retention_kind", "wheel_position", "skewer_length_mm", "thru_axle_thread", "thru_axle_length_mm", "axle_nut_thread"], "add": {"axle_nut_thread": ["3/8\" x 24 tpi", "5/16\" x 24 tpi", "M9 x 1"]}}
]$fichas$::jsonb) as fichas;

-- Todo lo cambiado se revisa aquí: si una ficha quedó mal armada, no se guarda nada.
set constraints all immediate;
alter table public.spec_definitions enable trigger catalog_search_documents_forget_all;
alter table public.spec_definition_values enable trigger catalog_search_documents_forget_all;
alter table public.spec_templates enable trigger catalog_search_documents_forget_all;
alter table public.spec_template_fields enable trigger catalog_search_documents_forget_all;
update public.spec_definitions set updated_at = now() where key = 'bead_seat_diameter_mm' and tenant_id is null;

commit;
