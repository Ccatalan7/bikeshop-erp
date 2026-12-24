-- Un producto encuentra su ficha (2026-12-23).
--
-- La ficha sale de la categoría, y una categoría junta cosas distintas: en «Shifters» había seis manillas que
-- también traen el freno, y en «Válvula Tubeless» dos obuses sueltos. La lectura lo vio en siete de siete. Ahora,
-- si nadie fijó la ficha ni escribió en ella, el producto pasa solo a la que le corresponde y se vuelve a leer.
--
-- Y la manilla izquierda pedía «Piñones»: mueve los platos. Cinco tenían un 3 ahí.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '2min';

-- 1. Izquierda, platos; derecha, piñones; un par, los dos -------------------------------------------------------------

insert into public.spec_template_fields (template_id, spec_definition_id, is_required, section_key, sort_order, visibility_rules, option_rules, constraint_rules, store_label, store_highlight)
select combined.id, d.id, false, 'primary', 25, '[]', '[]', '[]', 'Platos', 3
  from public.spec_templates combined, public.spec_definitions d
 where combined.key = 'brake_shift_combined_control' and combined.tenant_id is null
   and d.key = 'shifter_front_positions' and d.tenant_id is null
on conflict do nothing;

update public.spec_template_fields tf set store_highlight = w.place
  from public.spec_templates t, public.spec_definitions d,
    (values ('shifter_position', 1), ('shifter_indexed_positions', 2), ('shifter_front_positions', 3), ('brake_actuation', 4),
      ('lever_cable_pull', 5), ('shift_actuation_family', 6)) w(key, place)
 where t.id = tf.template_id and t.key = 'brake_shift_combined_control' and t.tenant_id is null
   and d.id = tf.spec_definition_id and d.key = w.key and tf.store_highlight is distinct from w.place;

do $contract$
declare
  t record;
  c jsonb;
  side text;
  field text;
  rule jsonb;
begin
  for t in select id, key, form_contract from public.spec_templates
            where key in ('shifter', 'brake_shift_combined_control') and tenant_id is null loop
    c := t.form_contract;
    if t.key = 'brake_shift_combined_control' then
      c := jsonb_set(c, '{roles,shifter_front_positions}', '"primary"');
      c := jsonb_set(c, '{labels,shifter_front_positions}', '"Platos"');
      c := jsonb_set(c, '{semantic_roles,shifter_front_positions}', '"compatibility"');
    end if;
    for field, side in values ('shifter_front_positions', 'Izquierdo (delantero)'), ('shifter_indexed_positions', 'Derecho (trasero)') loop
      rule := jsonb_build_object('kind', 'when', 'rows', jsonb_build_array(jsonb_build_array(jsonb_build_object(
        'field', 'shifter_position', 'operator', 'in', 'value_type', 'token', 'value', jsonb_build_array(side, 'Par')))));
      c := jsonb_set(jsonb_set(c, array['allowed_when', field], rule), array['required_when', field], rule);
    end loop;
    if c is distinct from t.form_contract then
      update public.spec_templates set form_contract = c, updated_at = now() where id = t.id;
    end if;
  end loop;
end
$contract$;

-- El número que estaba en «Piñones» de una manilla izquierda son sus platos.
do $left$
declare
  one record;
  v_verdict jsonb;
begin
  for one in
    select f.id, f.tenant_id, f.subject_id as product_id, f.value_number,
           not exists (select from public.spec_facts other join public.spec_definitions od on od.id = other.spec_definition_id
             where other.subject_type = 'product' and other.subject_id = f.subject_id and other.subject_scope is null and od.key = 'shifter_front_positions') as empty
      from public.spec_facts f
      join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'shifter_indexed_positions' and d.tenant_id is null
      join public.product_spec_bindings_internal_v1 b on b.product_id = f.subject_id and b.tenant_id = f.tenant_id
      join public.spec_templates t on t.id = b.template_id and t.key in ('shifter', 'brake_shift_combined_control')
     where f.subject_type = 'product' and f.subject_scope is null
       and public.spec_active_product_values_internal_v1(f.subject_id, t.id)->>'shifter_position' = 'Izquierdo (delantero)'
  loop
    perform public.spec_archive_facts_internal_v1(array[one.id], 'La manilla izquierda mueve los platos');
    if one.empty and one.value_number in (2, 3) then
      v_verdict := public.record_product_spec_value_internal(one.tenant_id, null, 'research', one.product_id, 'shifter_front_positions',
        to_jsonb(one.value_number), 'platos-de-la-izquierda', 'Estaba en «Piñones»: la manilla izquierda mueve los platos', null);
      if v_verdict->>'verdict' <> 'recorded' then raise exception 'Revisar %: %', one.product_id, v_verdict; end if;
    end if;
  end loop;
end
$left$;

-- 2. De la clase que se lee, su ficha ---------------------------------------------------------------------------------

create or replace function public.product_sheet_follows_reading_internal(p_tenant uuid, p_product_id uuid, p_family text)
returns boolean
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_template uuid;
begin
  select t.id into v_template from public.spec_templates t where t.key = p_family and t.tenant_id is null and t.is_active;
  if v_template is null or not exists (select from public.product_spec_bindings_internal_v1 b
      where b.product_id = p_product_id and b.tenant_id = p_tenant and b.template_id is distinct from v_template) then
    return false;
  end if;
  -- Si una persona eligió la ficha o escribió en ella, queda la suya y se le avisa.
  if exists (select from public.spec_facts f where f.tenant_id = p_tenant and f.subject_type = 'product' and f.subject_id = p_product_id
      and (f.confirmed or f.source = 'mechanic')) then
    return false;
  end if;
  update public.products set spec_template_id = v_template, updated_at = clock_timestamp()
   where id = p_product_id and tenant_id = p_tenant and spec_template_id is null and spec_reference_id is null;
  if not found then return false; end if;
  perform public.spec_archive_facts_internal_v1(array(
    select f.id from public.spec_facts f
     where f.tenant_id = p_tenant and f.subject_type = 'product' and f.subject_id = p_product_id and f.subject_scope is null
       and not exists (select from public.spec_template_fields tf where tf.template_id = v_template and tf.spec_definition_id = f.spec_definition_id)),
    'El producto pasó a su ficha');
  perform public.spec_validate_product_internal_v1(p_product_id);
  return true;
exception when others then
  raise warning 'product_sheet_read ficha: %', sqlerrm;
  return false;
end
$function$;
revoke all on function public.product_sheet_follows_reading_internal(uuid, uuid, text) from public, anon, authenticated;

do $patch$
declare
  source text := pg_get_functiondef('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)'::regprocedure);
  before_text constant text := '  return jsonb_build_object(''written'', v_written, ''doubts'', cardinality(v_doubts));';
  after_text constant text := '  -- Si es otra clase de pieza, pasa a su ficha y su cambio la vuelve a leer.
  if r.mode = ''fill'' and public.product_sheet_follows_reading_internal(r.tenant_id, r.product_id, p_reading->>''family'') then
    return jsonb_build_object(''written'', v_written, ''doubts'', 0, ''moved'', true);
  end if;
  return jsonb_build_object(''written'', v_written, ''doubts'', cardinality(v_doubts));';
begin
  if position('product_sheet_follows_reading_internal' in source) = 0 then
    if cardinality(string_to_array(source, before_text)) <> 2 then raise exception 'Revisar product_sheet_read_finish_v1'; end if;
    execute replace(source, before_text, after_text);
  end if;
end
$patch$;

commit;
