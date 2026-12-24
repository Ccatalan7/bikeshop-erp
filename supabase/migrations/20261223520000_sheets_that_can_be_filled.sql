-- Fichas técnicas que se pueden llenar (2026-12-23).
--
-- Un cliente preguntó si un adaptador de freno era IS y su ficha no lo decía. El campo existía: era
-- uno de 1.399 repartidos en 107 fichas, con dos o tres campos para el mismo dato, 356 retirados que
-- seguían dentro y tablas donde bastaba una frase. En los 1.594 productos con ficha, dos de cada tres
-- campos estaban vacíos en todos. Una ficha así no se llena ni se lee.
--
-- Cada ficha queda en dos partes: lo que decide la compra o el montaje, que se pide, y lo demás, que
-- se puede anotar. Son 731 campos, uno por dato, con el nombre que se usa en el mesón y sin una opción
-- «desconocido»: lo que no se sabe queda vacío. Un campo sólo aparece donde corresponde (el líquido, en
-- un freno hidráulico). Lo que decide también se ve en la tienda.
--
-- Nada se pierde: lo que no tiene lugar en la ficha nueva pasa a `spec_facts_archive` con su nombre,
-- su valor y su origen.

begin;

set local lock_timeout = '4s';
set local statement_timeout = '15min';

-- 1. Lo que sale de una ficha se guarda ------------------------------------------------------------

create table if not exists public.spec_facts_archive (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null,
  field_key text not null,
  field_label text not null,
  value jsonb not null,
  unit text,
  source text not null,
  confirmed boolean not null default false,
  written_at timestamptz not null,
  archived_at timestamptz not null default now(),
  reason text not null
);

comment on table public.spec_facts_archive is
  'Datos de fichas técnicas que salieron de su ficha: se leen para volver a escribirlos donde corresponda. Nadie los usa para decidir.';

create index if not exists spec_facts_archive_product on public.spec_facts_archive (tenant_id, product_id, field_key);

alter table public.spec_facts_archive enable row level security;
revoke all on public.spec_facts_archive from public, anon, authenticated;
grant select, insert, delete on public.spec_facts_archive to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if source like '%spec_facts_archive%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Datos que salieron de una ficha técnica: quedan para consulta y no participan en la operación.',
       array['spec_facts_archive']),$more$);
end
$policy$;

create or replace function public.spec_archive_facts_internal_v1(p_fact_ids uuid[], p_reason text)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_count integer;
begin
  insert into public.spec_facts_archive
    (tenant_id, product_id, field_key, field_label, value, unit, source, confirmed, written_at, reason)
  select f.tenant_id, f.subject_id, d.key, d.label,
    coalesce(case
      when d.data_type in ('single_select', 'multi_select') then
        (select jsonb_agg(v.label order by fv.position, v.sort_order)
           from public.spec_fact_values fv
           join public.spec_definition_values v on v.id = fv.value_id
          where fv.fact_id = f.id)
      when f.value_json is not null then f.value_json
      when f.value_number is not null then to_jsonb(f.value_number)
      when f.value_boolean is not null then to_jsonb(f.value_boolean)
      else to_jsonb(f.value_text) end, 'null'::jsonb),
    d.unit, f.source, f.confirmed, f.updated_at, p_reason
  from public.spec_facts f
  join public.spec_definitions d on d.id = f.spec_definition_id
  where f.id = any(p_fact_ids) and f.subject_type = 'product';

  delete from public.spec_facts where id = any(p_fact_ids) and subject_type = 'product';
  get diagnostics v_count = row_count;
  return v_count;
end
$function$;

revoke all on function public.spec_archive_facts_internal_v1(uuid[], text) from public, anon, authenticated;

-- 2. Una ficha se escribe en una línea ---------------------------------------------------------------
--
-- `s` es la ficha y `f` sus campos en orden. De cada campo: `k` su clave, `l` cómo se llama en esa
-- ficha, `m` si va arriba, `p` si se pide, `w` cuándo corresponde ([campo, valor, valor…]) y `o` las
-- opciones que ofrece. `x` son los pares que no pueden venir al revés (piñón chico y grande).

create or replace function public.spec_sheets_publish_internal_v1(p_sheets jsonb)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  sheet jsonb;
  v_template uuid;
  v_contract jsonb;
  v_wrong text;
  v_count integer := 0;
begin
  if jsonb_typeof(p_sheets) is distinct from 'array' then
    raise exception 'Las fichas vienen en una lista' using errcode = '22023';
  end if;
  for sheet in select value from jsonb_array_elements(p_sheets) loop
    select id into v_template from public.spec_templates
     where key = sheet->>'s' and tenant_id is null for update;
    if v_template is null then
      raise exception 'No existe la ficha «%»', sheet->>'s' using errcode = '22023';
    end if;

    select string_agg(coalesce(f->>'k', '(sin clave)'), ', ') into v_wrong
      from jsonb_array_elements(sheet->'f') f
     where not exists (select from public.spec_definitions d where d.tenant_id is null and d.key = f->>'k')
        or nullif(btrim(f->>'l'), '') is null;
    if v_wrong is not null then
      raise exception 'La ficha «%» nombra campos que no existen o no tienen nombre: %', sheet->>'s', v_wrong
        using errcode = '22023';
    end if;

    with fields as (
      select f, n, f->>'k' as k, f->>'l' as l,
        coalesce((f->>'m')::boolean, false) as main, coalesce((f->>'p')::boolean, false) as asked,
        case when f ? 'w' then jsonb_build_object('kind', 'when', 'rows', jsonb_build_array(jsonb_build_array(
          jsonb_build_object('field', f#>>'{w,0}',
            'value_type', case when jsonb_typeof(f#>'{w,1}') = 'boolean' then 'boolean' else 'token' end,
            'operator', case when jsonb_array_length(f->'w') > 2 then 'in' else 'eq' end,
            'value', case when jsonb_array_length(f->'w') > 2 then (f->'w') - 0 else f#>'{w,1}' end)))) end as applies
      from jsonb_array_elements(sheet->'f') with ordinality x(f, n)
    ), offered as (
      select x.k, coalesce(x.f->'o', case when known.options <> d.allowed_values then known.options end) as options
      from fields x
      join public.spec_definitions d on d.tenant_id is null and d.key = x.k
      cross join lateral (
        select coalesce(jsonb_agg(v order by n), '[]') as options
          from jsonb_array_elements(d.allowed_values) with ordinality a(v, n)
         where v#>>'{}' !~* '^desconocid') known
      where d.data_type in ('single_select', 'multi_select')
    )
    select jsonb_build_object(
      'rules_version', 2,
      'roles', jsonb_object_agg(k, case when main then 'primary' else 'measurement' end),
      'semantic_roles', jsonb_object_agg(k, case when asked then 'compatibility' else 'intrinsic' end),
      'labels', jsonb_object_agg(k, l),
      'allowed_when', coalesce(jsonb_object_agg(k, applies) filter (where applies is not null), '{}'),
      'required_when', coalesce(jsonb_object_agg(k, coalesce(applies, '{"kind":"always"}')) filter (where asked), '{}'),
      'allowed_options', coalesce((select jsonb_object_agg(k, options) from offered where options is not null), '{}'),
      'prerequisites', '{}'::jsonb)
      || case when sheet ? 'x' then jsonb_build_object('scalar_ordered_pairs', sheet->'x') else '{}'::jsonb end
    into v_contract from fields;

    delete from public.spec_template_fields tf
     using public.spec_definitions d
     where tf.template_id = v_template and d.id = tf.spec_definition_id
       and not exists (select from jsonb_array_elements(sheet->'f') f where f->>'k' = d.key);

    insert into public.spec_template_fields as tf
      (template_id, spec_definition_id, is_required, section_key, sort_order, store_label, store_highlight)
    select v_template, d.id, false,
      -- La tienda agrupa por esto: qué incluye, medidas y características.
      case when d.key ~ '(_included$|^includes_)' or d.key in ('kit_contents', 'pack_quantity', 'sold_as',
             'brake_presentation', 'chain_link_pack_qty', 'plug_count', 'patch_count', 'nipples_included') then 'contents'
           when d.data_type = 'number' and nullif(btrim(d.unit), '') is not null then 'measurement'
           else 'primary' end,
      n::integer * 10, f->>'l',
      case when coalesce((f->>'p')::boolean, false)
        then least(count(*) filter (where coalesce((f->>'p')::boolean, false)) over (order by n), 9) end::smallint
    from jsonb_array_elements(sheet->'f') with ordinality x(f, n)
    join public.spec_definitions d on d.tenant_id is null and d.key = f->>'k'
    on conflict (template_id, spec_definition_id) do update set
      is_required = false, section_key = excluded.section_key, sort_order = excluded.sort_order,
      store_label = excluded.store_label, store_highlight = excluded.store_highlight,
      default_value_json = null, helper_text = null,
      visibility_rules = '[]', option_rules = '[]', constraint_rules = '[]', updated_at = now();

    update public.spec_templates set form_contract = v_contract, updated_at = now() where id = v_template;
    v_count := v_count + 1;
  end loop;
  return v_count;
end
$function$;

comment on function public.spec_sheets_publish_internal_v1(jsonb) is
  'Escribe fichas técnicas desde su forma corta: una línea por ficha, un campo por dato.';
revoke all on function public.spec_sheets_publish_internal_v1(jsonb) from public, anon, authenticated;

-- 3. El motor lee los piñones donde están --------------------------------------------------------------
--
-- La cantidad de piñones de un cassette es un número y tiene su campo; «velocidades» queda para lo que
-- sirve con varias (un cambio, una cadena).

create or replace function public.fit_drive_internal(p_tenant_id uuid, p_bike_id uuid, p_job_id uuid, p_at timestamptz)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  with cogs as (
    select facts, fresh from public.fit_carried_internal(p_tenant_id, p_bike_id, p_job_id, p_at, 'cassette', null)
  ), sheet as (
    select p.technical_profile as sheet, p.technical_profile#>>'{values,drivetrainConfig}' as config
      from public.bike_profiles p where p.tenant_id = p_tenant_id and p.bike_id = p_bike_id
  ), said as (
    select 1 as turn, 'rear' as what, facts->'sprocket_count' as fact from cogs where facts ? 'sprocket_count'
    union all
    -- Un piñón fijo es uno solo.
    select 1, 'rear', facts->'single_cog_teeth' || '{"v": 1}' from cogs where facts ? 'single_cog_teeth' and not facts ? 'sprocket_count'
    union all
    select 1, 'cog_width', facts->'chain_width_family' from cogs where facts ? 'chain_width_family'
    union all
    -- «3x7» son 7 atrás; 21 son las marchas. La cuenta una persona.
    select 2, 'rear', jsonb_build_object('v', case when config = 'singlespeed' then 1 else substring(config from 'x(\d+)$')::numeric end,
             'raw', config, 's', sheet#>>'{sources,drivetrainConfig}',
             'c', case when sheet#>>'{confirmed,drivetrainConfig}' = 'true' then 'verified' else 'declared' end)
      from sheet where config = 'singlespeed' or config ~ '^\d+x\d+$'
  )
  select coalesce(jsonb_object_agg(what, facts), '{}') from (
    select what, jsonb_agg(fact order by turn) as facts from said
     where turn = 1 or not exists (select from cogs where fresh)
     group by what) by_kind
$$;

do $readers$
declare
  source text;
  function_name text;
  before_text text;
  after_text text;
begin
  for function_name, before_text, after_text in values
    -- El ancho de un neumático se anota en milímetros y una sola vez.
    ('public.stock_need_facts_internal(uuid)', '''tire_width_mm'', ''tire_width_in'', ''chain_speeds''', '''tire_width_mm'', ''chain_speeds'''),
    -- La ayuda de un campo es una sola, para el taller y para la tienda.
    ('public.spec_template_editor_internal_v1(uuid,uuid)', '''description'',d.description,',
      '''description'',coalesce(nullif(btrim(d.description),''''),nullif(btrim(d.store_hint),'''')),'),
    -- Lo que la ficha dejó de preguntar tampoco entra por la referencia de un fabricante.
    ('public.spec_write_scope_payload_internal_v1(uuid,uuid,jsonb,text,text)', 'and t.form_contract->''roles''->>d.key = ''legacy'');',
      'and (t.form_contract->''roles''->>d.key = ''legacy'' or not exists (select from public.spec_template_fields f
        where f.template_id = t.id and f.spec_definition_id = d.id)));'),
    ('public.spec_validate_product_internal_v1(uuid)', 'where r.id=v_product.spec_reference_id',
      'where r.id=v_product.spec_reference_id
      and exists (select from public.spec_template_fields f where f.template_id=v_template and f.spec_definition_id::text=k)')
  loop
    source := pg_get_functiondef(function_name::regprocedure);
    if position(after_text in source) > 0 then continue; end if;
    if cardinality(string_to_array(source, before_text)) <> 2 then
      raise exception 'Revisar %', function_name;
    end if;
    execute replace(source, before_text, after_text);
  end loop;
end
$readers$;

-- 4. Las fichas ------------------------------------------------------------------------------------------
--
-- Se escriben juntas y se revisan una vez al final: las guardias fila por fila validarían cada ficha
-- cincuenta veces, y el buscador se rehace entero al terminar.

select pg_advisory_xact_lock(hashtextextended('catalog_search_documents_build', 0));

alter table public.spec_definitions disable trigger catalog_search_documents_forget_all;
alter table public.spec_definitions disable trigger spec_member_definition_metadata_constraint;
alter table public.spec_definition_values disable trigger catalog_search_documents_forget_all;
alter table public.spec_definition_values disable trigger product_spec_option_revision;
alter table public.spec_templates disable trigger catalog_search_documents_forget_all;
alter table public.spec_templates disable trigger spec_coherence_publication_guard;
alter table public.spec_templates disable trigger spec_member_template_metadata_constraint;
alter table public.spec_templates disable trigger spec_template_note_prerequisite_guard;
alter table public.spec_templates disable trigger spec_template_rules_guard;
alter table public.spec_template_fields disable trigger catalog_search_documents_forget_all;
alter table public.spec_template_fields disable trigger product_spec_field_revision;
alter table public.spec_template_fields disable trigger spec_member_field_metadata_constraint;
alter table public.spec_template_fields disable trigger spec_template_field_rules_guard;
alter table public.spec_template_fields disable trigger spec_template_note_prerequisite_guard;
alter table public.spec_facts disable trigger catalog_search_documents_forget;
alter table public.spec_facts disable trigger product_spec_fact_constraint;
alter table public.spec_facts disable trigger product_spec_fact_revision;
alter table public.spec_fact_values disable trigger catalog_search_documents_forget;
alter table public.spec_fact_values disable trigger product_spec_value_constraint;
alter table public.spec_fact_values disable trigger product_spec_value_revision;

insert into public.spec_definitions
  (key, label, data_type, unit, allowed_values, validation_rules, description, group_name)
select key, label, data_type, unit, allowed_values, validation_rules, description, 'specs'
from (values
  ('fits_models', 'Para qué modelos sirve', 'text', null, '[]'::jsonb, '{}'::jsonb,
   'Los modelos que nombra el fabricante o el envase, como vienen escritos.'),
  ('fit_note', 'Ojo al instalar', 'text', null, '[]'::jsonb, '{}'::jsonb,
   'Una condición que cambia si calza: un separador, un reductor, un disco mínimo. Corta y en palabras del taller.'),
  ('adapter_front_rotor_mm', 'Disco adelante', 'number', 'mm', '[]'::jsonb, '{"positive": true}'::jsonb,
   'El disco que queda usando este adaptador en la rueda delantera. En el adaptador suele venir grabado como F.'),
  ('adapter_rear_rotor_mm', 'Disco atrás', 'number', 'mm', '[]'::jsonb, '{"positive": true}'::jsonb,
   'El disco que queda usando este adaptador en la rueda trasera. Suele venir grabado como R.'),
  ('adapter_max_rotor_mm', 'Disco máximo', 'number', 'mm', '[]'::jsonb, '{"positive": true}'::jsonb,
   'El disco más grande que permite el adaptador.'),
  ('rim_brake_family', 'Tipo de freno de llanta', 'single_select', null, '["V-Brake", "Mini V-Brake", "Cantilever", "Herradura de ruta", "U-Brake"]'::jsonb, '{}'::jsonb,
   'Cómo aprieta la llanta: V-Brake y cantilever van en dos postes; la herradura, en un perno al centro.'),
  ('rim_brake_reach_mm', 'Alcance del freno', 'number', 'mm', '[]'::jsonb, '{"positive": true}'::jsonb,
   'Del perno al patín. Decide si llega a la llanta.'),
  ('front_derailleur_tube_mm', 'Para tubo de', 'multi_select', 'mm', '["28.6", "31.8", "34.9"]'::jsonb, '{}'::jsonb,
   'Los tubos de asiento en que se puede apretar, contando los reductores que trae.'),
  ('top_chainring_max_teeth', 'Plato más grande', 'number', 'T', '[]'::jsonb, '{"positive": true, "integer": true}'::jsonb,
   'El plato más grande que admite el desviador.'),
  ('shifter_front_positions', 'Platos que cambia', 'number', null, '[]'::jsonb, '{"positive": true, "integer": true}'::jsonb,
   'En la manilla izquierda o en un par: 2 o 3.'),
  ('required_bottom_bracket', 'Motor que usa', 'text', null, '[]'::jsonb, '{}'::jsonb,
   'El motor que pide el fabricante del volante, con su largo.'),
  ('spindle_designation', 'Marca del eje', 'text', null, '[]'::jsonb, '{}'::jsonb,
   'Lo grabado en el eje: 3P, 5U, 3NN. Dice largo y caja.'),
  ('cogs_text', 'Dientes de cada piñón', 'text', null, '[]'::jsonb, '{}'::jsonb,
   'Del chico al grande: 11-13-15-17-20-23-26-32.'),
  ('valve_part_kind', 'Pieza de válvula', 'single_select', null, '["Obús", "Tapa", "Adaptador", "Extensión", "Sello"]'::jsonb, '{}'::jsonb,
   'Qué pieza es.'),
  ('balls_per_cage', 'Bolitas por canastillo', 'number', null, '[]'::jsonb, '{"positive": true, "integer": true}'::jsonb,
   'Las que trae cada canastillo.'),
  ('tool_use', 'Sirve para', 'text', null, '[]'::jsonb, '{}'::jsonb,
   'Qué trabajo hace y en qué pieza.'),
  ('fits_wheel_sizes', 'Para aro', 'text', null, '[]'::jsonb, '{}'::jsonb,
   'Los aros que nombra el fabricante: «26 a 29».'),
  ('lens_kind', 'Tipo de lente', 'single_select', null, '["Fotocromático", "Polarizado", "Transparente", "Oscuro", "Intercambiable"]'::jsonb, '{}'::jsonb,
   'Sólo lo que dice el envase.')
) as d(key, label, data_type, unit, allowed_values, validation_rules, description)
where not exists (select from public.spec_definitions e where e.tenant_id is null and e.key = d.key);

insert into public.spec_definition_values (spec_definition_id, code, label, sort_order)
select d.id, o.code, o.label, o.sort_order
from (values
  ('rim_brake_family', 'v_brake', 'V-Brake', 0),
  ('rim_brake_family', 'mini_v_brake', 'Mini V-Brake', 1),
  ('rim_brake_family', 'cantilever', 'Cantilever', 2),
  ('rim_brake_family', 'herradura_de_ruta', 'Herradura de ruta', 3),
  ('rim_brake_family', 'u_brake', 'U-Brake', 4),
  ('front_derailleur_tube_mm', 'v_28_6', '28.6', 0),
  ('front_derailleur_tube_mm', 'v_31_8', '31.8', 1),
  ('front_derailleur_tube_mm', 'v_34_9', '34.9', 2),
  ('valve_part_kind', 'obus', 'Obús', 0),
  ('valve_part_kind', 'tapa', 'Tapa', 1),
  ('valve_part_kind', 'adaptador', 'Adaptador', 2),
  ('valve_part_kind', 'extension', 'Extensión', 3),
  ('valve_part_kind', 'sello', 'Sello', 4),
  ('lens_kind', 'fotocromatico', 'Fotocromático', 0),
  ('lens_kind', 'polarizado', 'Polarizado', 1),
  ('lens_kind', 'transparente', 'Transparente', 2),
  ('lens_kind', 'oscuro', 'Oscuro', 3),
  ('lens_kind', 'intercambiable', 'Intercambiable', 4)
) as o(key, code, label, sort_order)
join public.spec_definitions d on d.tenant_id is null and d.key = o.key
on conflict (spec_definition_id, code) do nothing;

-- «IS» es lo que viene grabado y lo que se pregunta.
update public.spec_definition_values v
   set display_label = case v.label when 'International Standard' then 'IS (International Standard)'
                                    when 'Post Mount' then 'Post Mount (PM)' else 'Flat Mount (FM)' end,
       updated_at = now()
  from public.spec_definitions d
 where d.id = v.spec_definition_id and d.tenant_id is null
   and d.key in ('frame_mount', 'caliper_mount', 'caliper_mount_interface', 'brake_mount', 'brake_mount_rear')
   and v.label in ('International Standard', 'Post Mount', 'Flat Mount');

select public.spec_sheets_publish_internal_v1($sheets$[
{"s":"brake_pad","f":[{"k":"braking_surface","l":"Para freno de","m":true,"p":true,"o":["Disco","Llanta"]},{"k":"pad_shape_code","l":"Forma de la pastilla","m":true,"p":true,"w":["braking_surface","Disco"]},{"k":"compound_type","l":"Compuesto","m":true,"p":true,"w":["braking_surface","Disco"]},{"k":"fits_models","l":"Para frenos","m":true,"p":true,"w":["braking_surface","Disco"]},{"k":"rim_pad_stud_type","l":"Fijación del patín","m":true,"p":true,"w":["braking_surface","Llanta"]},{"k":"rim_pad_length_mm","l":"Largo del patín","m":true,"p":true,"w":["braking_surface","Llanta"]},{"k":"rim_pad_construction","l":"Tipo de patín"},{"k":"pack_quantity","l":"Cantidad"},{"k":"pad_spring_included","l":"Trae resorte"},{"k":"pad_finned","l":"Con aletas"},{"k":"brake_position","l":"Freno"},{"k":"rim_material_intended","l":"Para llanta de"}]},
{"s":"brake_mount_adapter","f":[{"k":"frame_mount","l":"Va en un cuadro u horquilla","m":true,"p":true},{"k":"caliper_mount","l":"Recibe un cáliper","m":true,"p":true},{"k":"adapter_front_rotor_mm","l":"Disco adelante","m":true,"p":true},{"k":"adapter_rear_rotor_mm","l":"Disco atrás","m":true,"p":true},{"k":"rotor_from_mm","l":"Montaje original para disco de","m":true,"p":true,"w":["frame_mount","Post Mount","Flat Mount"]},{"k":"bolts_included","l":"Trae pernos"},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"rotor","f":[{"k":"rotor_diameter_mm_value","l":"Diámetro del disco","m":true,"p":true},{"k":"rotor_mount_type","l":"Montaje del disco","m":true,"p":true},{"k":"pad_compound_restriction","l":"Pastillas que admite","m":true,"p":true},{"k":"rotor_nominal_thickness_mm","l":"Espesor nuevo","m":true,"p":true},{"k":"rotor_wear_limit_mm","l":"Espesor mínimo","m":true,"p":true},{"k":"rotor_floating","l":"Disco flotante"},{"k":"rotor_material","l":"Material"},{"k":"brake_position","l":"Freno"}],"x":[["rotor_wear_limit_mm","rotor_nominal_thickness_mm"]]},
{"s":"rotor_mount_adapter","f":[{"k":"hub_interface","l":"Se monta en una maza","m":true,"p":true},{"k":"rotor_mount_out","l":"Recibe un disco de","m":true,"p":true},{"k":"adapter_max_rotor_mm","l":"Disco máximo","m":true,"p":true},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"brake_caliper","f":[{"k":"brake_actuation","l":"Sistema","m":true,"p":true,"o":["Mecánico (cable)","Hidráulico","Híbrido (cable a hidráulico)"]},{"k":"caliper_mount_interface","l":"Montaje del cáliper","m":true,"p":true},{"k":"pad_shape_code","l":"Pastilla que usa","m":true,"p":true},{"k":"cable_pull_required","l":"Para manilla de","m":true,"p":true,"w":["brake_actuation","Mecánico (cable)","Híbrido (cable a hidráulico)"]},{"k":"fluid_type","l":"Líquido","m":true,"p":true,"w":["brake_actuation","Hidráulico"]},{"k":"brake_position","l":"Freno","m":true,"p":true},{"k":"braking_surface","l":"Para freno de","o":["Disco","Llanta"]},{"k":"piston_count_value","l":"Pistones"},{"k":"fits_models","l":"Para qué modelos sirve"},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"brake_lever","f":[{"k":"brake_actuation","l":"Sistema","m":true,"p":true,"o":["Mecánico (cable)","Hidráulico"]},{"k":"lever_cable_pull","l":"Tiro de la piola","m":true,"p":true,"w":["brake_actuation","Mecánico (cable)","Híbrido (cable a hidráulico)"]},{"k":"lever_side","l":"Lado","m":true,"p":true},{"k":"handlebar_clamp_mm","l":"Para manubrio de","m":true,"p":true},{"k":"fluid_type","l":"Líquido","m":true,"p":true,"w":["brake_actuation","Hidráulico"]},{"k":"reach_adjust","l":"Ajuste de distancia"},{"k":"brake_position","l":"Freno"},{"k":"lever_mount_method","l":"Fijación"},{"k":"fits_models","l":"Para qué modelos sirve"}]},
{"s":"hydraulic_disc_brake","f":[{"k":"brake_position","l":"Freno","m":true,"p":true},{"k":"caliper_mount_interface","l":"Montaje del cáliper","m":true,"p":true},{"k":"pad_shape_code","l":"Pastilla que usa","m":true,"p":true},{"k":"fluid_type","l":"Líquido","m":true,"p":true},{"k":"hose_length_mm","l":"Largo de la manguera","m":true,"p":true},{"k":"brake_presentation","l":"Qué incluye","o":["Un freno completo (manilla, manguera y cáliper)","Par delantero y trasero","Cáliper con manguera, sin manilla"]},{"k":"kit_contents","l":"Qué trae"},{"k":"piston_count_value","l":"Pistones"}]},
{"s":"mechanical_disc_brake","f":[{"k":"brake_position","l":"Freno","m":true,"p":true},{"k":"caliper_mount_interface","l":"Montaje del cáliper","m":true,"p":true},{"k":"pad_shape_code","l":"Pastilla que usa","m":true,"p":true},{"k":"cable_pull_required","l":"Para manilla de","m":true,"p":true},{"k":"brake_presentation","l":"Qué incluye","o":["Un freno completo (manilla, cable, funda y cáliper)","Par delantero y trasero","Cáliper sin manilla"]},{"k":"kit_contents","l":"Qué trae"}]},
{"s":"rim_brake","f":[{"k":"rim_brake_family","l":"Tipo de freno","m":true,"p":true},{"k":"brake_position","l":"Freno","m":true,"p":true},{"k":"brake_presentation","l":"Qué incluye","m":true,"p":true,"o":["Un mecanismo (un extremo)","Par de mecanismos","Juego con manillas y cables"]},{"k":"cable_pull_required","l":"Para manilla de","m":true,"p":true},{"k":"rim_brake_reach_mm","l":"Alcance","m":true,"p":true,"w":["rim_brake_family","Herradura de ruta"]},{"k":"kit_contents","l":"Qué trae"},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"brake_fluid","f":[{"k":"fluid_type","l":"Tipo","m":true,"p":true},{"k":"volume_ml","l":"Contenido","m":true,"p":true},{"k":"fits_models","l":"Para frenos","m":true,"p":true}]},
{"s":"hydraulic_fitting","f":[{"k":"fitting_kind","l":"Qué es","m":true,"p":true},{"k":"hose_system_code","l":"Para manguera","m":true,"p":true},{"k":"fits_models","l":"Para frenos","m":true,"p":true},{"k":"brake_fitting_oem_code","l":"Código","m":true,"p":true},{"k":"pack_quantity","l":"Cantidad"},{"k":"hose_outer_diameter_mm","l":"Diámetro de la manguera"}]},
{"s":"hydraulic_hose","f":[{"k":"fits_models","l":"Para frenos","m":true,"p":true},{"k":"hose_length_mm","l":"Largo","m":true,"p":true},{"k":"hose_outer_diameter_mm","l":"Diámetro exterior","m":true,"p":true},{"k":"hose_inner_diameter_mm","l":"Diámetro interior","m":true,"p":true},{"k":"fittings_included","l":"Trae conectores","m":true,"p":true},{"k":"hose_system_code","l":"Sistema de manguera"},{"k":"color","l":"Color"}]},
{"s":"brake_small_part","f":[{"k":"brake_part_kind","l":"Qué es","m":true,"p":true},{"k":"fits_models","l":"Para frenos","m":true,"p":true},{"k":"pack_quantity","l":"Cantidad"},{"k":"material","l":"Material"}]},
{"s":"control_cable","f":[{"k":"cable_purpose","l":"Para","m":true,"p":true},{"k":"cable_head","l":"Cabeza","m":true,"p":true},{"k":"cable_length_mm","l":"Largo","m":true,"p":true},{"k":"cable_diameter_mm","l":"Grosor","m":true,"p":true},{"k":"material","l":"Material","o":["Acero galvanizado","Acero inoxidable","Recubierto (teflón / polímero)","Otro"]},{"k":"pack_quantity","l":"Cantidad"}]},
{"s":"control_housing","f":[{"k":"housing_application","l":"Para","m":true,"p":true},{"k":"housing_outer_diameter_mm","l":"Diámetro","m":true,"p":true},{"k":"housing_length_m","l":"Largo","m":true,"p":true},{"k":"lined","l":"Con teflón","m":true,"p":true},{"k":"housing_construction","l":"Construcción"},{"k":"color","l":"Color"}]},
{"s":"control_small_part","f":[{"k":"control_part_kind","l":"Tipo de pieza","m":true,"p":true},{"k":"fits_cable_diameter_mm","l":"Para piola de","m":true,"p":true},{"k":"fits_housing_diameter_mm","l":"Para funda de","m":true,"p":true},{"k":"noodle_angle_deg","l":"Ángulo","m":true,"p":true,"w":["control_part_kind","Noodle V-brake"]},{"k":"fits_models","l":"Para qué modelos sirve"},{"k":"material","l":"Material","o":["Aluminio","Acero","Plástico / nylon","Goma","Otro"]},{"k":"pack_quantity","l":"Cantidad"},{"k":"color","l":"Color"}]},
{"s":"bmx_cable_detangler","f":[{"k":"steerer_fit","l":"Para dirección de","m":true,"p":true},{"k":"fits_models","l":"Para","m":true,"p":true},{"k":"kit_contents","l":"Qué trae"}]},
{"s":"tube","f":[{"k":"tube_fit_rows","l":"Para neumáticos","m":true,"p":true},{"k":"valve_standard","l":"Válvula","m":true,"p":true},{"k":"valve_length_mm_value","l":"Largo de la válvula","m":true,"p":true},{"k":"wheel_size","l":"Medida en pulgadas"},{"k":"tube_has_sealant","l":"Con líquido antipinchazos"},{"k":"tube_material","l":"Material"},{"k":"valve_core_removable","l":"Obús desmontable"}]},
{"s":"tire","f":[{"k":"bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"tire_width_mm","l":"Ancho","m":true,"p":true},{"k":"tire_use","l":"Uso","m":true,"p":true},{"k":"tire_bead_type","l":"Talón","m":true,"p":true},{"k":"tire_tubeless_ready","l":"Se puede usar sin cámara","m":true,"p":true},{"k":"tire_tpi","l":"TPI"},{"k":"wheel_size","l":"Medida en pulgadas"},{"k":"tire_etrto","l":"Medida ETRTO"},{"k":"tire_weight_g","l":"Peso"},{"k":"tire_max_pressure_psi","l":"Presión máxima"}]},
{"s":"rim","f":[{"k":"bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"spoke_hole_count","l":"Hoyos","m":true,"p":true},{"k":"brake_track","l":"Con pista para freno de llanta","m":true,"p":true},{"k":"rim_internal_width_mm","l":"Ancho interior","m":true,"p":true},{"k":"valve_standard","l":"Hoyo de válvula","m":true,"p":true},{"k":"rim_erd_mm","l":"ERD para calcular rayos","m":true,"p":true},{"k":"rim_wall_type","l":"Pared"},{"k":"rim_tubeless_ready","l":"Tubeless Ready"},{"k":"rim_material","l":"Material"},{"k":"wheel_size","l":"Medida en pulgadas"},{"k":"rim_bead_profile","l":"Borde"},{"k":"rim_eyelet_type","l":"Ojetillos"},{"k":"rim_external_width_mm","l":"Ancho exterior"},{"k":"rim_profile_height_mm","l":"Alto del perfil"},{"k":"rim_asymmetric_offset_mm","l":"Desplazamiento (asimétrica)"}]},
{"s":"hub","f":[{"k":"hub_package_position","l":"Rueda","m":true,"p":true},{"k":"spoke_hole_count","l":"Hoyos","m":true,"p":true},{"k":"hub_axle_mount_kind","l":"Eje","m":true,"p":true},{"k":"hub_old_mm","l":"Ancho entre punteras","m":true,"p":true},{"k":"hub_drive_receiver_kind","l":"Para qué piñón","m":true,"p":true,"w":["hub_package_position","Trasera","Juego (delantera y trasera)","Universal"]},{"k":"cassette_spline_standard","l":"Núcleo","m":true,"p":true,"w":["hub_drive_receiver_kind","Núcleo de cassette"]},{"k":"hub_rotor_mount_present","l":"Para freno de disco","m":true,"p":true},{"k":"rotor_mount_type","l":"Montaje del disco","m":true,"p":true,"w":["hub_rotor_mount_present",true]},{"k":"hub_axle_diameter_mm","l":"Diámetro del eje"},{"k":"hub_spoke_head_interface","l":"Cabeza del rayo"},{"k":"bearing_system","l":"Rodamientos"},{"k":"flange_pcd_left_mm","l":"Círculo de rayos izquierdo (PCD)"},{"k":"flange_pcd_right_mm","l":"Círculo de rayos derecho (PCD)"},{"k":"center_to_flange_left_mm","l":"Centro a ala izquierda"},{"k":"center_to_flange_right_mm","l":"Centro a ala derecha"}]},
{"s":"wheel","f":[{"k":"wheel_position","l":"Rueda","m":true,"p":true},{"k":"bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"hub_old_mm","l":"Ancho entre punteras","m":true,"p":true},{"k":"axle_type","l":"Eje","m":true,"p":true},{"k":"hub_drive_receiver_kind","l":"Para qué piñón","m":true,"p":true,"w":["wheel_position","Trasera","Universal"]},{"k":"cassette_spline_standard","l":"Núcleo","m":true,"p":true,"w":["hub_drive_receiver_kind","Núcleo de cassette"]},{"k":"hub_rotor_mount_present","l":"Para freno de disco","m":true,"p":true},{"k":"rotor_mount_type","l":"Montaje del disco","m":true,"p":true,"w":["hub_rotor_mount_present",true]},{"k":"spoke_hole_count","l":"Hoyos"},{"k":"brake_track","l":"Pista para freno de llanta"},{"k":"rim_tubeless_ready","l":"Tubeless Ready"},{"k":"kit_contents","l":"Qué trae"}]},
{"s":"spoke","f":[{"k":"spoke_length_mm","l":"Largo","m":true,"p":true},{"k":"spoke_gauge_designation","l":"Grosor","m":true,"p":true},{"k":"spoke_head_interface","l":"Cabeza","m":true,"p":true},{"k":"pack_quantity","l":"Rayos por paquete","m":true},{"k":"nipples_included","l":"Trae niples","m":true},{"k":"spoke_thread_standard","l":"Rosca"},{"k":"spoke_finish_declared","l":"Color"},{"k":"spoke_material_declared","l":"Material"}]},
{"s":"spoke_nipple","f":[{"k":"nipple_thread","l":"Para rayo de","m":true,"p":true},{"k":"nipple_length_mm","l":"Largo","m":true,"p":true},{"k":"material","l":"Material","m":true,"o":["Latón","Aluminio","Otro"]},{"k":"pack_quantity","l":"Cantidad"},{"k":"color","l":"Color"}]},
{"s":"hub_axle","f":[{"k":"wheel_position","l":"Rueda","m":true,"p":true,"o":["Delantera","Trasera","Universal"]},{"k":"axle_diameter_thread","l":"Grosor y rosca","m":true,"p":true},{"k":"axle_length_mm","l":"Largo","m":true,"p":true},{"k":"axle_hollow","l":"Hueco (para bloqueo)","m":true,"p":true},{"k":"cones_and_locknuts_included","l":"Trae conos y contratuercas"},{"k":"fits_models","l":"Para qué modelos sirve"}]},
{"s":"hub_small_part","f":[{"k":"hub_part_kind","l":"Qué es","m":true,"p":true},{"k":"axle_diameter_thread","l":"Para eje de","m":true,"p":true},{"k":"wheel_position","l":"Rueda","m":true,"p":true,"o":["Delantera","Trasera","Universal"]},{"k":"fits_models","l":"Para qué modelos sirve"},{"k":"dust_cap_included","l":"Trae guardapolvo"},{"k":"pack_quantity","l":"Cantidad"}]},
{"s":"wheel_retention","f":[{"k":"retention_kind","l":"Tipo","m":true,"p":true},{"k":"wheel_position","l":"Rueda","m":true,"p":true},{"k":"skewer_length_mm","l":"Largo de la aguja","m":true,"p":true,"w":["retention_kind","Aguja cierre rápido"]},{"k":"thru_axle_diameter_mm","l":"Diámetro del eje","m":true,"p":true,"w":["retention_kind","Eje pasante"]},{"k":"thru_axle_length_mm","l":"Largo del eje","m":true,"p":true,"w":["retention_kind","Eje pasante"]},{"k":"thru_axle_thread","l":"Rosca","m":true,"p":true,"w":["retention_kind","Eje pasante"]},{"k":"axle_nut_thread","l":"Rosca","m":true,"p":true,"w":["retention_kind","Tuerca de eje"]},{"k":"pack_quantity","l":"Cantidad"},{"k":"material","l":"Material","o":["Acero","Aluminio","Titanio","Otro"]}]},
{"s":"bearing","f":[{"k":"bearing_application","l":"Para","m":true,"p":true},{"k":"bearing_supply_form","l":"Presentación","m":true,"p":true},{"k":"ball_diameter_in","l":"Bolita","m":true,"p":true,"w":["bearing_supply_form","Bolas sueltas","Canastillo con bolas"]},{"k":"bearing_inner_diameter_mm","l":"Interior","m":true,"p":true,"w":["bearing_supply_form","Cartucho"]},{"k":"bearing_outer_diameter_mm","l":"Exterior","m":true,"p":true,"w":["bearing_supply_form","Cartucho"]},{"k":"bearing_width_mm","l":"Ancho","m":true,"p":true,"w":["bearing_supply_form","Cartucho"]},{"k":"bearing_size_code","l":"Código","m":true,"p":true,"w":["bearing_supply_form","Cartucho"]},{"k":"ball_count_per_pack","l":"Bolitas por bolsa"},{"k":"balls_per_cage","l":"Bolitas por canastillo"}]},
{"s":"tubeless_valve","f":[{"k":"valve_standard","l":"Válvula","m":true,"p":true},{"k":"valve_length_mm_value","l":"Largo","m":true,"p":true},{"k":"valve_base_shape","l":"Base","m":true,"p":true},{"k":"pack_quantity","l":"Válvulas por paquete","m":true},{"k":"valve_core_removable","l":"Obús desmontable"}]},
{"s":"tubeless_tape","f":[{"k":"tape_width_mm","l":"Ancho","m":true,"p":true},{"k":"roll_length_m","l":"Largo del rollo","m":true,"p":true},{"k":"tubeless_tape_application","l":"Cómo se usa"}]},
{"s":"tubeless_consumable","f":[{"k":"consumable_kind","l":"Tipo","m":true,"p":true},{"k":"sealant_volume_ml","l":"Contenido","m":true,"p":true},{"k":"sealant_base","l":"Con o sin látex","m":true,"p":true}]},
{"s":"tubeless_repair","f":[{"k":"plug_size","l":"Tripas","m":true,"p":true},{"k":"plug_count","l":"Cantidad","m":true,"p":true},{"k":"tool_included","l":"Trae herramienta","m":true,"p":true},{"k":"kit_contents","l":"Qué trae"}]},
{"s":"tube_repair","f":[{"k":"repair_kind","l":"Tipo","m":true,"p":true},{"k":"patch_count","l":"Parches","m":true},{"k":"glue_volume_ml","l":"Solución","m":true},{"k":"kit_contents","l":"Qué trae"},{"k":"patch_size_mm","l":"Medida del parche"},{"k":"toluene_free","l":"Sin tolueno"}]},
{"s":"valve_small_part","f":[{"k":"valve_part_kind","l":"Qué es","m":true,"p":true},{"k":"valve_standard","l":"Para válvula","m":true,"p":true},{"k":"valve_length_mm_value","l":"Largo","m":true,"p":true,"w":["valve_part_kind","Extensión"]},{"k":"pack_quantity","l":"Cantidad"},{"k":"color","l":"Color"}]},
{"s":"rim_strip","f":[{"k":"bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"strip_width_mm","l":"Ancho","m":true,"p":true},{"k":"strip_material","l":"Material"},{"k":"pack_quantity","l":"Cantidad"}]},
{"s":"tire_liner","f":[{"k":"bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"tire_width_min_mm","l":"Neumático desde","m":true,"p":true},{"k":"tire_width_max_mm","l":"Neumático hasta","m":true,"p":true},{"k":"pack_quantity","l":"Cantidad"}]},
{"s":"chain","f":[{"k":"chain_speeds","l":"Piñones","m":true,"p":true},{"k":"chain_width_family","l":"Ancho","m":true,"p":true},{"k":"link_count","l":"Eslabones","m":true,"p":true},{"k":"quick_link_included","l":"Trae missing link","m":true},{"k":"chain_profile_family","l":"Sistema","m":true,"p":true},{"k":"drivetrain_mode","l":"Transmisión"},{"k":"fits_models","l":"Para qué modelos sirve"},{"k":"chain_directional","l":"Con sentido de montaje"},{"k":"chain_ebike_rated","l":"Apta para e-bike"},{"k":"chain_outer_width_mm","l":"Ancho exterior"}]},
{"s":"chain_link","f":[{"k":"chain_speeds","l":"Piñones","m":true,"p":true},{"k":"chain_connector_type","l":"Tipo de unión","m":true,"p":true},{"k":"chain_link_reusable","l":"Se puede volver a usar","m":true,"p":true},{"k":"fits_models","l":"Para cadenas","m":true,"p":true},{"k":"chain_link_pack_qty","l":"Cantidad"},{"k":"chain_width_family","l":"Ancho de cadena"},{"k":"chain_connector_directional","l":"Con sentido de montaje"}]},
{"s":"cassette","f":[{"k":"sprocket_count","l":"Piñones","m":true,"p":true},{"k":"smallest_cog_teeth","l":"Piñón chico","m":true,"p":true},{"k":"largest_cog_teeth","l":"Piñón grande","m":true,"p":true},{"k":"cassette_spline_standard","l":"Núcleo","m":true,"p":true},{"k":"shift_technology","l":"Tecnología","m":true,"p":true},{"k":"cogs_text","l":"Dientes de cada piñón"},{"k":"lockring_included","l":"Trae tuerca de cierre"},{"k":"fit_note","l":"Ojo al instalar"},{"k":"published_variant_label","l":"Rango"}],"x":[["smallest_cog_teeth","largest_cog_teeth"]]},
{"s":"freewheel","f":[{"k":"sprocket_count","l":"Piñones","m":true,"p":true},{"k":"smallest_cog_teeth","l":"Piñón chico","m":true,"p":true},{"k":"largest_cog_teeth","l":"Piñón grande","m":true,"p":true},{"k":"freewheel_thread_standard","l":"Rosca","m":true,"p":true},{"k":"chain_width_family","l":"Ancho de cadena"},{"k":"cogs_text","l":"Dientes de cada piñón"},{"k":"remover_tool_standard","l":"Extractor"},{"k":"published_variant_label","l":"Rango"}],"x":[["smallest_cog_teeth","largest_cog_teeth"]]},
{"s":"fixed_cog","f":[{"k":"single_cog_teeth","l":"Dientes","m":true,"p":true},{"k":"cog_thread_standard","l":"Rosca","m":true,"p":true},{"k":"chain_width_family","l":"Para cadena","m":true,"p":true}]},
{"s":"cassette_spacer","f":[{"k":"target_rear_drive_interface","l":"Para núcleo","m":true,"p":true},{"k":"spacer_thickness_mm","l":"Espesor","m":true,"p":true}]},
{"s":"cassette_lockring","f":[{"k":"target_rear_drive_interface","l":"Para núcleo","m":true,"p":true},{"k":"smallest_cog_fit","l":"Para piñón chico de","m":true,"p":true},{"k":"material","l":"Material","o":["Aluminio","Acero","Otro"]}]},
{"s":"rear_derailleur","f":[{"k":"drivetrain_speeds","l":"Piñones","m":true,"p":true},{"k":"rear_derailleur_max_teeth","l":"Piñón más grande","m":true,"p":true},{"k":"shift_actuation_family","l":"Sistema","m":true,"p":true},{"k":"rear_derailleur_mount_type","l":"Fijación","m":true,"p":true},{"k":"derailleur_cage_length","l":"Pata","m":true,"p":true},{"k":"derailleur_clutch","l":"Con clutch","m":true},{"k":"front_chainring_count","l":"Platos"},{"k":"rear_derailleur_total_capacity_teeth","l":"Capacidad total"},{"k":"fits_models","l":"Para qué modelos sirve"},{"k":"fit_note","l":"Ojo al instalar"},{"k":"kit_contents","l":"Qué trae"}]},
{"s":"front_derailleur","f":[{"k":"front_chainring_count","l":"Platos","m":true,"p":true},{"k":"front_derailleur_tube_mm","l":"Para tubo de","m":true,"p":true,"w":["front_derailleur_mount_type","Abrazadera"]},{"k":"front_derailleur_cable_pull","l":"Entrada de la piola","m":true,"p":true},{"k":"front_derailleur_mount_type","l":"Montaje","m":true,"p":true},{"k":"top_chainring_max_teeth","l":"Plato más grande","m":true,"p":true},{"k":"drivetrain_speeds","l":"Piñones"},{"k":"front_derailleur_swing","l":"Movimiento"},{"k":"shift_actuation_family","l":"Sistema"},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"shifter","f":[{"k":"shifter_position","l":"Lado","m":true,"p":true},{"k":"shifter_indexed_positions","l":"Piñones","m":true,"p":true},{"k":"shifter_front_positions","l":"Platos","m":true,"p":true,"w":["shifter_position","Izquierdo (delantero)","Par"]},{"k":"shifter_actuation_mode","l":"Funciona","m":true,"p":true},{"k":"shift_actuation_family","l":"Sistema","m":true,"p":true},{"k":"shifter_control_style","l":"Tipo de manilla","m":true,"p":true},{"k":"handlebar_clamp_mm","l":"Para manubrio de"},{"k":"fits_models","l":"Para qué modelos sirve"}]},
{"s":"crankset","f":[{"k":"chainring_teeth","l":"Platos","m":true,"p":true},{"k":"crank_arm_length_mm","l":"Largo de biela","m":true,"p":true},{"k":"spindle_interface","l":"Se monta en un eje","m":true,"p":true},{"k":"crankset_construction","l":"Tipo de volante","m":true,"p":true},{"k":"required_bottom_bracket","l":"Motor que usa","m":true,"p":true},{"k":"chainring_mounting","l":"Fijación de los platos","m":true,"p":true},{"k":"included_chainring_count","l":"Platos"},{"k":"pedal_thread","l":"Rosca de pedal","o":["9/16","1/2"]},{"k":"bottom_bracket_included","l":"Trae motor"},{"k":"crankset_chain_guard_included","l":"Trae cubrecadena"},{"k":"chainline_mm","l":"Línea de cadena"},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"chainring","f":[{"k":"teeth_count","l":"Dientes","m":true,"p":true},{"k":"chainring_mount_type","l":"Fijación","m":true,"p":true},{"k":"chainring_bcd_mm","l":"Círculo de pernos (BCD)","m":true,"p":true,"w":["chainring_mount_type","BCD 4 pernos","BCD 5 pernos"]},{"k":"narrow_wide","l":"Diente ancho y angosto","m":true,"p":true},{"k":"chain_width_family","l":"Para cadena","m":true,"p":true},{"k":"chainring_position","l":"Posición del plato"},{"k":"chainring_offset_mm","l":"Desplazamiento (offset)"},{"k":"chainring_bolt_pattern_symmetric","l":"Pernos simétricos"},{"k":"fits_models","l":"Para qué modelos sirve"},{"k":"chainring_package_kind","l":"Viene"}]},
{"s":"chainring_guard","f":[{"k":"chainring_bcd_mm","l":"Círculo de pernos (BCD)","m":true,"p":true},{"k":"covers_teeth_max","l":"Cubre un plato de hasta","m":true,"p":true},{"k":"bolt_count","l":"Pernos"},{"k":"material","l":"Material","o":["Aluminio","Plástico","Otro"]}]},
{"s":"chain_guide","f":[{"k":"chain_guide_mount_type","l":"Se monta en","m":true,"p":true},{"k":"chainring_teeth_min","l":"Plato desde","m":true,"p":true},{"k":"chainring_teeth_max","l":"Plato hasta","m":true,"p":true},{"k":"chainline_mm","l":"Línea de cadena"},{"k":"fit_note","l":"Ojo al instalar"}],"x":[["chainring_teeth_min","chainring_teeth_max"]]},
{"s":"crank_arm","f":[{"k":"crank_side","l":"Lado","m":true,"p":true},{"k":"spindle_interface","l":"Se monta en un eje","m":true,"p":true},{"k":"crank_arm_length_mm","l":"Largo","m":true,"p":true},{"k":"pedal_thread","l":"Rosca del pedal","m":true,"p":true,"o":["9/16","1/2"]},{"k":"crank_arm_carries_chainring_mount","l":"Lleva los platos"},{"k":"crank_arm_system_construction","l":"Tipo de volante"}]},
{"s":"bottom_bracket","f":[{"k":"bb_shell_standard","l":"Caja del cuadro","m":true,"p":true},{"k":"bb_shell_width_mm","l":"Ancho de la caja","m":true,"p":true},{"k":"spindle_interface","l":"Punta del eje","m":true,"p":true,"w":["includes_spindle",true]},{"k":"spindle_length_mm","l":"Largo del eje","m":true,"p":true,"w":["includes_spindle",true]},{"k":"spindle_interface_accepted","l":"Recibe un eje","m":true,"p":true,"w":["includes_spindle",false]},{"k":"bb_construction","l":"Tipo","m":true,"p":true},{"k":"includes_spindle","l":"Trae el eje"},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"bottom_bracket_axle","f":[{"k":"spindle_length_mm","l":"Largo","m":true,"p":true},{"k":"spindle_designation","l":"Marca del eje","m":true,"p":true},{"k":"spindle_interface","l":"Punta","m":true,"p":true},{"k":"bb_shell_width_mm","l":"Para caja de","m":true,"p":true},{"k":"bb_construction","l":"Tipo"},{"k":"crank_bolt_thread","l":"Rosca del perno"}]},
{"s":"bottom_bracket_cup","f":[{"k":"bb_shell_standard","l":"Caja del cuadro","m":true,"p":true},{"k":"bb_cup_outer_diameter_mm","l":"Diámetro de la rosca","m":true,"p":true},{"k":"bb_cup_thread_pair","l":"Sentido de la rosca","m":true,"p":true},{"k":"bearing_included","l":"Trae rodamiento","m":true,"p":true},{"k":"bb_construction","l":"Tipo"},{"k":"bb_shell_width_mm","l":"Ancho de la caja"}]},
{"s":"bottom_bracket_bearing","f":[{"k":"bearing_supply_form","l":"Presentación","m":true,"p":true},{"k":"bb_ball_size_in","l":"Bolita","m":true,"p":true,"w":["bearing_supply_form","Bolas sueltas","Canastillo con bolas"]},{"k":"bb_ball_count_per_side","l":"Bolitas por lado","m":true,"p":true,"w":["bearing_supply_form","Bolas sueltas","Canastillo con bolas"]},{"k":"bearing_size_code","l":"Código","m":true,"p":true,"w":["bearing_supply_form","Cartucho"]},{"k":"bearing_inner_diameter_mm","l":"Interior","m":true,"p":true,"w":["bearing_supply_form","Cartucho"]},{"k":"bearing_outer_diameter_mm","l":"Exterior","m":true,"p":true,"w":["bearing_supply_form","Cartucho"]},{"k":"bb_construction","l":"Tipo"}]},
{"s":"pedal","f":[{"k":"pedal_type","l":"Tipo","m":true,"p":true},{"k":"pedal_thread_standard","l":"Rosca","m":true,"p":true},{"k":"cleat_system","l":"Cala","m":true,"p":true,"w":["pedal_type","Automático (clipless)","Mixto"]},{"k":"body_material","l":"Material","m":true},{"k":"sold_as","l":"Se vende por","o":["Par","Unidad izquierda","Unidad derecha","Unidad"]},{"k":"replaceable_pins","l":"Pines reemplazables"},{"k":"reflectors_included","l":"Trae reflectantes"},{"k":"platform_width_mm","l":"Ancho de la plataforma"},{"k":"pedal_intended_rider","l":"Para"}]},
{"s":"pedal_peg","f":[{"k":"peg_axle_fit","l":"Para eje de","m":true,"p":true},{"k":"peg_length_mm","l":"Largo","m":true,"p":true},{"k":"peg_diameter_mm","l":"Diámetro"},{"k":"material","l":"Material","o":["Acero","Aluminio","Plástico","Otro"]},{"k":"pack_quantity","l":"Cantidad"}]},
{"s":"derailleur_hanger","f":[{"k":"hanger_frame_interface","l":"Se monta en","m":true,"p":true},{"k":"fits_models","l":"Para cuadros","m":true,"p":true},{"k":"hanger_model_code","l":"Código","m":true,"p":true},{"k":"hanger_derailleur_interface","l":"Unión con el cambio","m":true,"p":true}]},
{"s":"derailleur_hanger_extender","f":[{"k":"extension_mm","l":"Alarga","m":true,"p":true},{"k":"claimed_max_cog_teeth","l":"Piñón más grande","m":true,"p":true},{"k":"hanger_interface","l":"Unión","m":true,"p":true,"o":["Postiza estándar (M10x1)","Direct mount"]},{"k":"bolts_included","l":"Trae pernos"}]},
{"s":"derailleur_pulley","f":[{"k":"pulley_teeth","l":"Dientes","m":true,"p":true},{"k":"pulley_declared_position","l":"Posición","m":true,"p":true},{"k":"fits_models","l":"Para patas de cambio","m":true,"p":true},{"k":"pulley_width_mm","l":"Ancho","m":true,"p":true},{"k":"pulley_package_kind","l":"Presentación"},{"k":"pulley_bearing_construction","l":"Gira sobre"},{"k":"pulley_bore_diameter_mm","l":"Agujero"}]},
{"s":"drivetrain_kit","f":[{"k":"kit_contents","l":"Qué trae","m":true,"p":true},{"k":"drivetrain_speeds","l":"Piñones","m":true,"p":true},{"k":"shift_actuation_family","l":"Sistema","m":true,"p":true},{"k":"chainring_teeth","l":"Platos","m":true,"p":true},{"k":"crank_arm_length_mm","l":"Largo de biela","m":true,"p":true},{"k":"spindle_interface","l":"Tipo de eje"},{"k":"fits_models","l":"Para qué modelos sirve"}]},
{"s":"headset","f":[{"k":"headset_standard","l":"Tipo","m":true,"p":true},{"k":"steerer_fit","l":"Tubo de la horquilla","m":true,"p":true},{"k":"headset_upper_shis","l":"Taza de arriba (SHIS)","m":true,"p":true},{"k":"headset_lower_shis","l":"Taza de abajo (SHIS)","m":true,"p":true},{"k":"headset_part_scope","l":"Qué incluye","m":true,"p":true},{"k":"bearing_system","l":"Rodamientos","m":true,"p":true},{"k":"crown_race_included","l":"Trae pista de la horquilla"},{"k":"headset_upper_stack_height_mm","l":"Altura de la taza de arriba"},{"k":"fit_note","l":"Ojo al instalar"}]},
{"s":"headset_small_part","f":[{"k":"headset_part_kind","l":"Qué es","m":true,"p":true},{"k":"steerer_fit","l":"Para tubo de","m":true,"p":true},{"k":"carbon_safe","l":"Sirve en carbono","m":true,"p":true},{"k":"steerer_inner_diameter_mm","l":"Interior del tubo"},{"k":"material","l":"Material","o":["Acero","Aluminio","Otro"]}]},
{"s":"spacer","f":[{"k":"spacer_system","l":"Para","m":true,"p":true},{"k":"thickness_mm","l":"Espesor","m":true,"p":true},{"k":"inner_diameter_mm","l":"Diámetro interior","m":true,"p":true},{"k":"outer_diameter_mm","l":"Diámetro exterior","m":true,"p":true},{"k":"pack_quantity","l":"Cantidad"},{"k":"material","l":"Material","o":["Aluminio","Carbono","Policarbonato / plástico","Otro"]},{"k":"color","l":"Color"}]},
{"s":"stem","f":[{"k":"stem_kind","l":"Tipo","m":true,"p":true},{"k":"stem_steerer_clamp_diameter_mm","l":"Para horquilla de","m":true,"p":true,"w":["stem_kind","Ahead (sin rosca)"]},{"k":"quill_diameter_mm","l":"Diámetro del vástago","m":true,"p":true,"w":["stem_kind","De espiga (quill)","Adaptador (quill a ahead)"]},{"k":"bar_clamp_diameter_mm","l":"Para manubrio de","m":true,"p":true},{"k":"stem_length_mm","l":"Largo","m":true,"p":true},{"k":"stem_angle_deg","l":"Ángulo","m":true,"p":true},{"k":"material","l":"Material","o":["Aluminio","Acero","Carbono","Otro"]},{"k":"color","l":"Color"},{"k":"quill_adapter_output_diameter_mm","l":"Diámetro de salida"}]},
{"s":"handlebar","f":[{"k":"bar_style","l":"Tipo","m":true,"p":true},{"k":"bar_clamp_diameter_mm","l":"Para tee de","m":true,"p":true},{"k":"bar_width_mm","l":"Ancho","m":true,"p":true},{"k":"grip_area_diameter_mm","l":"Para manillas de","m":true,"p":true},{"k":"bar_rise_mm","l":"Elevación","m":true,"p":true},{"k":"material","l":"Material","o":["Aluminio","Acero","Carbono","Otro"]},{"k":"color","l":"Color"},{"k":"bar_construction","l":"Construcción"}]},
{"s":"grip","f":[{"k":"grip_attachment","l":"Fijación","m":true,"p":true},{"k":"grip_bar_nominal_diameter_mm","l":"Para manubrio de","m":true,"p":true},{"k":"grip_length_mm","l":"Largo","m":true,"p":true},{"k":"intended_rider","l":"Para"},{"k":"sold_as","l":"Se vende por","o":["Par","Unidad izquierda","Unidad derecha","Unidad"]},{"k":"color","l":"Color"},{"k":"grip_end_plugs_included","l":"Trae tapones"}]},
{"s":"handlebar_covering","f":[{"k":"covering_kind","l":"Tipo","m":true,"p":true},{"k":"length_mm","l":"Largo","m":true,"p":true},{"k":"thickness_mm","l":"Espesor","m":true,"p":true},{"k":"end_plugs_included","l":"Trae tapones","m":true,"p":true},{"k":"material","l":"Material","o":["EVA","Corcho","Gel / PU","Silicona","Otro"]},{"k":"color","l":"Color"},{"k":"pack_quantity","l":"Cantidad"}]},
{"s":"seatpost","f":[{"k":"seatpost_diameter_mm","l":"Diámetro","m":true,"p":true},{"k":"seatpost_length_mm","l":"Largo","m":true,"p":true},{"k":"seatpost_kind","l":"Tipo","m":true,"p":true,"o":["Rígida","Con suspensión","Telescópica (dropper)","Otro"]},{"k":"dropper_travel_mm","l":"Recorrido","m":true,"p":true,"w":["seatpost_kind","Telescópica (dropper)"]},{"k":"material","l":"Material","o":["Aluminio","Acero","Carbono","Otro"]},{"k":"color","l":"Color"}]},
{"s":"seatpost_shim","f":[{"k":"shim_inner_diameter_mm","l":"Para poste de","m":true,"p":true},{"k":"shim_outer_diameter_mm","l":"Para cuadro de","m":true,"p":true},{"k":"seatpost_shim_length_mm","l":"Largo","m":true,"p":true},{"k":"material","l":"Material","o":["Aluminio","Acero","Acero inoxidable","Titanio","Carbono","Plástico","Nylon","Latón","Otro"]}],"x":[["shim_inner_diameter_mm","shim_outer_diameter_mm","lt"]]},
{"s":"seat_clamp","f":[{"k":"seat_tube_outer_diameter_mm","l":"Para tubo de","m":true,"p":true,"w":["clamp_kind","Collarín con perno","Collarín con cierre rápido","Otro"]},{"k":"clamp_kind","l":"Cierre","m":true,"p":true},{"k":"clamp_bolt_length_mm","l":"Largo de la aguja","m":true,"p":true,"w":["clamp_kind","Aguja / palanca de repuesto"]},{"k":"material","l":"Material","o":["Aluminio","Acero","Carbono","Otro"]},{"k":"color","l":"Color"}]},
{"s":"saddle","f":[{"k":"saddle_intended_use","l":"Uso","m":true,"p":true},{"k":"saddle_rail_geometry","l":"Rieles","m":true,"p":true},{"k":"saddle_width_mm","l":"Ancho","m":true,"p":true},{"k":"saddle_cutout","l":"Con canal central","m":true},{"k":"saddle_length_mm","l":"Largo"},{"k":"cover_material","l":"Forro"},{"k":"color","l":"Color"},{"k":"weight_g","l":"Peso"},{"k":"saddle_rail_material","l":"Material de los rieles"}]},
{"s":"saddle_cover","f":[{"k":"fits_saddle_width_max_mm","l":"Para asiento de hasta (ancho)","m":true,"p":true},{"k":"fits_saddle_length_max_mm","l":"Para asiento de hasta (largo)","m":true,"p":true},{"k":"padding","l":"Acolchado","m":true,"o":["Gel","Espuma","Sin relleno (impermeable)","Otro"]},{"k":"fits_saddle_length_min_mm","l":"Para asiento desde (largo)"},{"k":"color","l":"Color"}],"x":[["fits_saddle_length_min_mm","fits_saddle_length_max_mm"]]},
{"s":"fork","f":[{"k":"bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"steerer_fit","l":"Tubo de dirección","m":true,"p":true},{"k":"axle_type","l":"Eje","m":true,"p":true},{"k":"brake_mount","l":"Montaje de freno","m":true,"p":true},{"k":"fork_kind","l":"Tipo","m":true,"p":true},{"k":"travel_mm","l":"Recorrido","m":true,"p":true,"w":["fork_kind","Suspensión (muelle)","Suspensión (aire)"]},{"k":"hub_old_mm","l":"Ancho entre punteras"},{"k":"max_tire_width_mm","l":"Neumático hasta"},{"k":"max_rotor_mm","l":"Disco máximo"},{"k":"steerer_threaded","l":"Con hilo"},{"k":"lockout","l":"Bloqueo"},{"k":"axle_to_crown_mm","l":"Altura eje a corona"},{"k":"fit_note","l":"Ojo al instalar"},{"k":"fork_crown_layout","l":"Coronas"},{"k":"stanchion_diameter_mm","l":"Diámetro de las barras"},{"k":"fork_offset_mm","l":"Avance (offset)"},{"k":"material","l":"Material","o":["Aluminio","Acero","Carbono","Magnesio / mixta","Otro"]},{"k":"color","l":"Color"}]},
{"s":"rear_shock","f":[{"k":"eye_to_eye_mm","l":"Largo entre centros","m":true,"p":true},{"k":"stroke_mm","l":"Carrera","m":true,"p":true},{"k":"shock_mount_kind","l":"Montaje","m":true,"p":true},{"k":"spring_kind","l":"Resorte","m":true,"p":true},{"k":"lockout","l":"Bloqueo"},{"k":"mounting_hardware_included","l":"Trae bujes de montaje"}]},
{"s":"light","f":[{"k":"light_position","l":"Posición","m":true,"p":true},{"k":"power_source","l":"Funciona con","m":true,"p":true},{"k":"charge_connector","l":"Se carga por","m":true,"p":true,"w":["power_source","Recargable USB","Recargable USB (batería extraíble)"]},{"k":"lumens_claimed","l":"Lúmenes","m":true},{"k":"light_mount_kind","l":"Se fija con","m":true,"p":true},{"k":"modes_count","l":"Modos"},{"k":"color","l":"Color"},{"k":"kit_contents","l":"Qué trae"}]},
{"s":"lock","f":[{"k":"lock_kind","l":"Tipo","m":true,"p":true},{"k":"locking_mechanism","l":"Cierre","m":true,"p":true},{"k":"cable_length_mm","l":"Largo","m":true,"p":true},{"k":"cable_diameter_mm","l":"Grosor","m":true,"p":true},{"k":"inner_height_mm","l":"Alto interior","m":true,"p":true,"w":["lock_kind","U-lock","Kit U + cable"]},{"k":"inner_width_mm","l":"Ancho interior","m":true,"p":true,"w":["lock_kind","U-lock","Kit U + cable"]},{"k":"mount_bracket_included","l":"Trae soporte"},{"k":"color","l":"Color"}]},
{"s":"pump","f":[{"k":"pump_kind","l":"Tipo","m":true,"p":true},{"k":"valve_heads_supported","l":"Válvulas","m":true,"p":true},{"k":"max_pressure_psi","l":"Presión máxima","m":true,"p":true},{"k":"gauge","l":"Con manómetro","m":true},{"k":"hose","l":"Con manguera"},{"k":"barrel_material","l":"Material del cuerpo"}]},
{"s":"workshop_tool","f":[{"k":"tool_kind","l":"Tipo","m":true,"p":true},{"k":"tool_use","l":"Sirve para","m":true,"p":true},{"k":"tool_interface","l":"Encaje","m":true,"p":true,"w":["tool_kind","Extractor de biela","Extractor de cassette / rueda libre","Llave de pedalier","Llave de rayos","Llave de pedales","Llave de conos","Punta / bit","Llave de contratuerca (cassette / rotor)","Extractor de cono de dirección","Extractor de obús","Repuesto de herramienta"]},{"k":"chain_tool_speeds","l":"Velocidades de cadena","m":true,"p":true,"w":["tool_kind","Corta cadena"]},{"k":"max_pressure_psi","l":"Presión máxima"},{"k":"pack_quantity","l":"Cantidad"},{"k":"color","l":"Color"},{"k":"volume_ml","l":"Contenido"}]},
{"s":"workshop_chemical","f":[{"k":"chemical_kind","l":"Tipo","m":true,"p":true},{"k":"declared_applications","l":"Se usa en","m":true,"p":true},{"k":"volume_ml","l":"Contenido","m":true},{"k":"not_for","l":"No usar en"},{"k":"weight_g","l":"Peso"},{"k":"container","l":"Envase"},{"k":"biodegradable_claim","l":"Biodegradable"}]},
{"s":"fastener","f":[{"k":"fastener_kind","l":"Tipo","m":true,"p":true},{"k":"thread","l":"Rosca","m":true,"p":true},{"k":"length_mm","l":"Largo","m":true,"p":true},{"k":"declared_purpose","l":"Para","m":true,"p":true},{"k":"head_drive","l":"Llave","m":true,"p":true},{"k":"thread_pitch_mm","l":"Paso"},{"k":"washer_thickness_mm","l":"Espesor de la golilla"},{"k":"material","l":"Material","o":["Acero","Acero inoxidable","Aluminio","Titanio","Otro"]},{"k":"pack_quantity","l":"Cantidad"}]},
{"s":"accessory_mount","f":[{"k":"accessory_mount_kind","l":"Tipo","m":true,"p":true},{"k":"bike_attachment_kind","l":"Se fija en","m":true,"p":true},{"k":"device_width_min_mm","l":"Teléfono desde","m":true,"p":true,"w":["accessory_mount_kind","Soporte de teléfono"]},{"k":"device_width_max_mm","l":"Teléfono hasta","m":true,"p":true,"w":["accessory_mount_kind","Soporte de teléfono"]},{"k":"rotation_360","l":"Gira 360°"},{"k":"bar_diameter_min_mm","l":"Para manubrio desde"},{"k":"bar_diameter_max_mm","l":"Para manubrio hasta"},{"k":"max_load_kg","l":"Carga máxima"},{"k":"material","l":"Material","o":["Aluminio","Plástico","Acero","Otro"]},{"k":"color","l":"Color"}],"x":[["bar_diameter_min_mm","bar_diameter_max_mm"],["device_width_min_mm","device_width_max_mm"]]},
{"s":"bottle_cage","f":[{"k":"cage_mount","l":"Fijación","m":true,"p":true},{"k":"cage_retention_system","l":"Para botella","m":true,"p":true},{"k":"side_entry","l":"Entrada lateral","m":true},{"k":"boss_count","l":"Pernos al cuadro"},{"k":"material","l":"Material","o":["Aluminio","Plástico / nylon","Carbono","Acero","Otro"]},{"k":"color","l":"Color"}]},
{"s":"bottle","f":[{"k":"volume_ml","l":"Contenido","m":true,"p":true},{"k":"bottle_retention_system","l":"Para portabotella","m":true,"p":true},{"k":"insulated","l":"Térmica","m":true},{"k":"material","l":"Material","o":["PE / plástico","Tritan","Acero inoxidable","Aluminio","Otro"]},{"k":"color","l":"Color"}]},
{"s":"audible_signal","f":[{"k":"signal_kind","l":"Tipo","m":true,"p":true},{"k":"mount_diameter_max_mm","l":"Para manubrio de hasta","m":true,"p":true},{"k":"mount_diameter_min_mm","l":"Para manubrio desde"},{"k":"loudness_db_claim","l":"Volumen"},{"k":"power_source","l":"Alimentación","o":["Recargable USB","Pilas AA/AAA","Otra"]},{"k":"color","l":"Color"}],"x":[["mount_diameter_min_mm","mount_diameter_max_mm"]]},
{"s":"fender","f":[{"k":"fender_position","l":"Posición","m":true,"p":true},{"k":"fits_wheel_sizes","l":"Para aro","m":true,"p":true},{"k":"max_tire_width_mm","l":"Neumático hasta","m":true,"p":true},{"k":"fender_mount_kind","l":"Fijación","m":true,"p":true},{"k":"material","l":"Material","o":["Plástico","Aluminio","Otro"]},{"k":"color","l":"Color"}]},
{"s":"rack_basket","f":[{"k":"carrier_kind","l":"Tipo","m":true,"p":true},{"k":"carrier_mount_kind","l":"Se fija en","m":true,"p":true},{"k":"fits_wheel_sizes","l":"Para aro","m":true,"p":true},{"k":"max_load_kg","l":"Carga máxima","m":true,"p":true},{"k":"material","l":"Material","o":["Acero","Aluminio","Plástico","Mimbre","Otro"]},{"k":"color","l":"Color"}]},
{"s":"kickstand","f":[{"k":"kickstand_mount_kind","l":"Fijación","m":true,"p":true},{"k":"mount_hole_spacing_mm","l":"Entre pernos","m":true,"p":true},{"k":"fits_wheel_sizes","l":"Para aro","m":true,"p":true},{"k":"adjustable_length","l":"Se regula","m":true,"p":true},{"k":"length_min_mm","l":"Largo desde"},{"k":"length_max_mm","l":"Largo hasta"},{"k":"kickstand_mount_standard","l":"Montaje"}],"x":[["length_min_mm","length_max_mm"]]},
{"s":"training_wheel","f":[{"k":"fits_wheel_sizes","l":"Para aro","m":true,"p":true},{"k":"axle_nut_thread","l":"Rosca del eje","m":true,"p":true,"o":["3/8\" x 26 tpi","M10 x 1"]},{"k":"max_load_kg","l":"Carga máxima","m":true,"p":true}]},
{"s":"reflector","f":[{"k":"length_m","l":"Largo","m":true,"p":true},{"k":"width_mm","l":"Ancho","m":true,"p":true},{"k":"color","l":"Color","m":true,"p":true}]},
{"s":"bike_bag","f":[{"k":"bag_position","l":"Va en","m":true,"p":true},{"k":"volume_l","l":"Capacidad","m":true,"p":true},{"k":"attachment","l":"Fijación","m":true,"p":true},{"k":"waterproof_claim","l":"Impermeable","m":true,"p":true},{"k":"color","l":"Color"}]},
{"s":"bike_protection","f":[{"k":"bike_protection_kind","l":"Tipo","m":true,"p":true},{"k":"fits_bike_size","l":"Para bici","m":true,"p":true},{"k":"length_mm","l":"Largo"},{"k":"width_mm","l":"Ancho"},{"k":"material","l":"Material","o":["Silicona","PVC / vinilo","Neopreno","Poliéster","Otro"]},{"k":"color","l":"Color"}]},
{"s":"cycle_computer","f":[{"k":"functions_count","l":"Funciones","m":true,"p":true},{"k":"speed_source","l":"Sensor","m":true,"p":true},{"k":"connection","l":"Conexión","m":true,"p":true},{"k":"positioning_source","l":"GPS"},{"k":"phone_link","l":"Se conecta al teléfono"},{"k":"power_source","l":"Alimentación","o":["Pila botón","Recargable USB","Otra"]}]},
{"s":"helmet","f":[{"k":"oem_size_label","l":"Talla","m":true,"p":true},{"k":"head_circumference_min_cm","l":"Cabeza desde","m":true,"p":true},{"k":"head_circumference_max_cm","l":"Cabeza hasta","m":true,"p":true},{"k":"helmet_kind","l":"Uso","m":true,"p":true},{"k":"intended_audience","l":"Para","m":true,"p":true},{"k":"adjustable_fit","l":"Ajuste regulable"},{"k":"visor","l":"Visera"},{"k":"color","l":"Color"}],"x":[["head_circumference_min_cm","head_circumference_max_cm"]]},
{"s":"rider_glove","f":[{"k":"oem_size_label","l":"Talla","m":true,"p":true},{"k":"finger_length","l":"Dedos","m":true,"p":true},{"k":"padding","l":"Acolchado","m":true,"p":true,"o":["Gel","Espuma","Sin acolchado","Otro"]},{"k":"intended_audience","l":"Para","m":true,"p":true},{"k":"glove_intended_use","l":"Uso"},{"k":"gender_fit","l":"Corte"},{"k":"color","l":"Color"}]},
{"s":"rider_apparel","f":[{"k":"garment_kind","l":"Prenda","m":true,"p":true},{"k":"oem_size_label","l":"Talla","m":true,"p":true},{"k":"gender_fit","l":"Corte","m":true,"p":true},{"k":"material","l":"Material","o":["Poliéster","Polar","Algodón","Mezcla","Otro"]},{"k":"color","l":"Color"}]},
{"s":"rider_protection","f":[{"k":"rider_protection_kind","l":"Protege","m":true,"p":true},{"k":"oem_size_label","l":"Talla","m":true,"p":true},{"k":"intended_audience","l":"Para","m":true,"p":true},{"k":"color","l":"Color"}]},
{"s":"rider_bag","f":[{"k":"bag_kind","l":"Tipo","m":true,"p":true},{"k":"volume_l","l":"Capacidad","m":true,"p":true},{"k":"fits_volume_max_l","l":"Para mochila de hasta","m":true,"p":true,"w":["bag_kind","Cubre-mochila"]},{"k":"fits_volume_min_l","l":"Para mochila desde"},{"k":"waterproof_claim","l":"Impermeable"},{"k":"reservoir_included","l":"Trae bolsa de agua"},{"k":"color","l":"Color"}],"x":[["fits_volume_min_l","fits_volume_max_l"]]},
{"s":"eyewear","f":[{"k":"lens_kind","l":"Lente","m":true,"p":true},{"k":"uv_protection_claim","l":"Protección UV","m":true,"p":true},{"k":"interchangeable_lenses","l":"Lentes de recambio"},{"k":"color","l":"Color"}]},
{"s":"consumer_electronics","f":[{"k":"device_kind","l":"Tipo","m":true,"p":true},{"k":"wireless","l":"Inalámbrico","m":true,"p":true},{"k":"connector_a","l":"Conector","m":true,"p":true},{"k":"storage_capacity_gb","l":"Capacidad","m":true,"p":true},{"k":"rated_power_w","l":"Potencia"},{"k":"cable_length_m","l":"Largo del cable"},{"k":"card_format","l":"Tipo de tarjeta"}]},
{"s":"souvenir","f":[{"k":"souvenir_kind","l":"Tipo","m":true,"p":true},{"k":"theme","l":"Diseño","m":true,"p":true},{"k":"sheet_or_piece_count","l":"Piezas"}]},
{"s":"food_beverage","f":[{"k":"food_item_kind","l":"Tipo","m":true,"p":true},{"k":"serving_size","l":"Tamaño","m":true,"p":true},{"k":"temperature","l":"Se sirve"},{"k":"flavor","l":"Sabor"},{"k":"preparation_kind","l":"Preparación"},{"k":"milk_in_recipe","l":"Leche"},{"k":"allergen_note","l":"Alérgenos"}]},
{"s":"frame","f":[{"k":"frame_size_label","l":"Talla","m":true,"p":true},{"k":"rear_bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"rear_axle_type","l":"Eje trasero","m":true,"p":true},{"k":"bb_shell_standard","l":"Caja de motor","m":true,"p":true},{"k":"brake_mount_rear","l":"Freno trasero","m":true,"p":true},{"k":"seatpost_diameter_mm","l":"Poste de asiento","m":true,"p":true},{"k":"frame_geometry_measurements","l":"Geometría"},{"k":"rider_height_min_cm","l":"Estatura desde"},{"k":"rider_height_max_cm","l":"Estatura hasta"},{"k":"headset_upper_shis","l":"Taza de arriba (SHIS)"},{"k":"headset_lower_shis","l":"Taza de abajo (SHIS)"},{"k":"rear_derailleur_hanger_interface","l":"Postiza"},{"k":"max_rotor_rear_mm","l":"Disco máximo atrás"},{"k":"max_tire_width_mm","l":"Neumático hasta"},{"k":"material","l":"Material","o":["Aluminio","Acero","Carbono","Titanio","Otro"]},{"k":"color","l":"Color"}]},
{"s":"bicycle","f":[{"k":"bike_kind","l":"Tipo","m":true,"p":true},{"k":"frame_size_label","l":"Talla","m":true,"p":true},{"k":"front_bead_seat_diameter_mm","l":"Aro","m":true,"p":true},{"k":"rear_speeds","l":"Piñones","m":true,"p":true},{"k":"chainring_count","l":"Platos","m":true,"p":true},{"k":"brake_system_kind","l":"Frenos","m":true,"p":true},{"k":"rider_height_min_cm","l":"Estatura desde"},{"k":"rider_height_max_cm","l":"Estatura hasta"},{"k":"weight_kg","l":"Peso"},{"k":"color","l":"Color"},{"k":"frame_geometry_measurements","l":"Geometría"}]},
{"s":"component_set","f":[{"k":"kit_contents","l":"Qué trae","m":true,"p":true}]},
{"s":"hub_brake","f":[{"k":"hub_brake_kind","l":"Tipo","m":true,"p":true},{"k":"drum_diameter_mm","l":"Tambor","m":true,"p":true},{"k":"axle_fit","l":"Eje","m":true,"p":true},{"k":"brake_actuation","l":"Sistema"}]},
{"s":"brake_shift_combined_control","f":[{"k":"shifter_position","l":"Lado","m":true,"p":true},{"k":"shifter_indexed_positions","l":"Piñones","m":true,"p":true},{"k":"brake_actuation","l":"Freno","m":true,"p":true},{"k":"lever_cable_pull","l":"Tiro de la piola de freno","m":true,"p":true},{"k":"shift_actuation_family","l":"Sistema","m":true,"p":true},{"k":"handlebar_clamp_mm","l":"Para manubrio de"},{"k":"fits_models","l":"Para qué modelos sirve"}]}
]$sheets$::jsonb);

-- Las palabras son las del taller en Chile: motor, patín, piola, bloqueo, bombín (dueño, 2026-12-23). Cambia
-- lo que se lee; la clave, el código y el valor guardado de cada opción quedan iguales.
do $words$
declare
  v_wrong text;
begin
  create temporary table sheet_names (key text primary key, name text not null) on commit drop;
  insert into sheet_names values
    ('audible_signal', 'Campanilla o bocina'),
    ('bmx_cable_detangler', 'Rotor BMX'),
    ('bottle', 'Caramayola'),
    ('bottom_bracket', 'Motor'),
    ('bottom_bracket_axle', 'Eje de motor'),
    ('bottom_bracket_bearing', 'Rodamiento de motor'),
    ('bottom_bracket_cup', 'Cubeta de motor'),
    ('brake_lever', 'Manilla de freno'),
    ('brake_pad', 'Pastilla o patín de freno'),
    ('brake_shift_combined_control', 'Manilla de freno y cambio'),
    ('cassette_lockring', 'Tuerca de cassette (lockring)'),
    ('chain_guide', 'Guía de cadena'),
    ('chain_link', 'Missing link'),
    ('control_cable', 'Piola de freno o cambio'),
    ('control_small_part', 'Pieza de piola o funda'),
    ('crankset', 'Volante'),
    ('cycle_computer', 'Ciclocomputador (velocímetro)'),
    ('derailleur_hanger', 'Postiza'),
    ('derailleur_pulley', 'Roldana de cambio'),
    ('drivetrain_kit', 'Kit de transmisión'),
    ('fastener', 'Perno, tuerca o golilla'),
    ('fixed_cog', 'Piñón fixie'),
    ('freewheel', 'Piñón atornillado (freewheel)'),
    ('front_derailleur', 'Desviador delantero'),
    ('headset', 'Juego de dirección'),
    ('hydraulic_disc_brake', 'Freno de disco hidráulico'),
    ('hydraulic_fitting', 'Fitting hidráulico'),
    ('mechanical_disc_brake', 'Freno de disco mecánico'),
    ('pedal_peg', 'Pedalín (peg)'),
    ('pump', 'Bombín'),
    ('rack_basket', 'Parrilla o canasto'),
    ('rear_derailleur', 'Cambio trasero'),
    ('rim', 'Llanta'),
    ('rim_brake', 'Freno V-brake o herradura'),
    ('rim_strip', 'Cubre cámara'),
    ('rotor', 'Disco de freno'),
    ('saddle_cover', 'Cubre asiento'),
    ('seat_clamp', 'Collarín de asiento'),
    ('shifter', 'Shifter / manilla de cambio'),
    ('spacer', 'Espaciador'),
    ('stem', 'Tee'),
    ('training_wheel', 'Rueda estabilizadora'),
    ('tubeless_consumable', 'Líquido tubeless'),
    ('tubeless_valve', 'Válvula tubeless'),
    ('wheel_retention', 'Bloqueo o eje de rueda')
  ;
  create temporary table option_names (key text, label text, shown text not null, primary key (key, label)) on commit drop;
  insert into option_names values
    ('axle_diameter_thread', 'Hueco 9 mm (cierre rápido delantero)', 'Hueco 9 mm (bloqueo delantero)'),
    ('axle_diameter_thread', 'Hueco 10 mm (cierre rápido trasero)', 'Hueco 10 mm (bloqueo trasero)'),
    ('axle_type', 'Cierre rápido 9 mm (delantero)', 'Bloqueo 9 mm (delantero)'),
    ('axle_type', 'Cierre rápido 10 mm (trasero)', 'Bloqueo 10 mm (trasero)'),
    ('bag_kind', 'Riñonera / bolso de cintura', 'Banano'),
    ('bearing_application', 'Pedalier', 'Motor'),
    ('bike_attachment_kind', 'Base de tapa de potencia', 'Tapa del tee'),
    ('brake_actuation', 'Mecánico (cable)', 'Mecánico (piola)'),
    ('brake_actuation', 'Híbrido (cable a hidráulico)', 'Híbrido (piola a hidráulico)'),
    ('brake_presentation', 'Juego con manillas y cables', 'Juego con manillas y piolas'),
    ('brake_presentation', 'Un freno completo (manilla, cable, funda y cáliper)', 'Un freno completo (manilla, piola, funda y cáliper)'),
    ('cage_mount', 'Dos tornillos del cuadro (estándar)', 'Dos pernos del cuadro (estándar)'),
    ('carrier_mount_kind', 'Tornillos de parrilla del cuadro', 'Pernos de parrilla del cuadro'),
    ('chainring_mounting', 'Otro montaje documentado', 'Otro'),
    ('clamp_kind', 'Collarín con cierre rápido', 'Collarín con bloqueo'),
    ('connection', 'Cableado', 'Con cable'),
    ('container', 'Bidón / bulk', 'Granel'),
    ('control_part_kind', 'Guía de cable', 'Guía de piola'),
    ('control_part_kind', 'Noodle V-brake', 'Noodle (codo de V-brake)'),
    ('crank_arm_system_construction', 'Otra construcción documentada', 'Otra'),
    ('crankset_construction', 'Otra construcción documentada', 'Otra'),
    ('declared_applications', 'Cables', 'Piolas'),
    ('declared_purpose', 'Perno de rotor', 'Perno de disco de freno'),
    ('fender_mount_kind', 'Tornillos de tapabarros del cuadro', 'Pernos de tapabarros del cuadro'),
    ('fork_kind', 'Suspensión (muelle)', 'Suspensión (resorte)'),
    ('hanger_derailleur_interface', 'Enlace direct mount', 'Direct mount'),
    ('hanger_derailleur_interface', 'Otra interfaz OEM documentada', 'Otro del fabricante'),
    ('hanger_frame_interface', 'Interfaz UDH del cuadro', 'UDH'),
    ('hanger_frame_interface', 'Otra interfaz OEM documentada', 'Otro del fabricante'),
    ('housing_application', 'Freno y cambio documentados', 'Freno y cambio'),
    ('hub_axle_mount_kind', 'Cierre rápido', 'Bloqueo (cierre rápido)'),
    ('hub_axle_mount_kind', 'Otra interfaz OEM', 'Otro del fabricante'),
    ('hub_drive_receiver_kind', 'Rosca para piñón (rueda libre)', 'Rosca para piñón atornillado'),
    ('hub_interface', 'Rueda libre roscada 1.37" x 24 tpi', 'Rosca de piñón 1.37" x 24'),
    ('hub_spoke_head_interface', 'Otro anclaje OEM', 'Otro del fabricante'),
    ('kickstand_mount_kind', 'Placa central (tornillo)', 'Placa central (un perno)'),
    ('pulley_bearing_construction', 'Otra construcción OEM', 'Otra'),
    ('pulley_declared_position', 'La fuente no declara la posición', 'Sin indicar'),
    ('pump_kind', 'Inflador CO2', 'Bombín de CO2'),
    ('pump_kind', 'Bomba de suspensión', 'Bombín de suspensión'),
    ('pump_kind', 'Compresor / eléctrica', 'Compresor o eléctrico'),
    ('rear_axle_type', 'Cierre rápido 9 mm (delantero)', 'Bloqueo 9 mm (delantero)'),
    ('rear_axle_type', 'Cierre rápido 10 mm (trasero)', 'Bloqueo 10 mm (trasero)'),
    ('retention_kind', 'Aguja cierre rápido', 'Aguja de bloqueo'),
    ('rider_protection_kind', 'Espinillera', 'Canillera'),
    ('rim_pad_construction', 'Cartucho (porta-goma)', 'Cartucho (goma recambiable)'),
    ('rim_pad_construction', 'Recambio de cartucho', 'Goma de recambio'),
    ('rim_pad_stud_type', 'Espárrago roscado', 'Con tuerca (espárrago)'),
    ('rim_pad_stud_type', 'Poste liso', 'Vástago liso'),
    ('rim_pad_stud_type', 'Perno de ruta', 'Perno (ruta)'),
    ('shifter_control_style', 'Otro estilo documentado', 'Otro'),
    ('souvenir_kind', 'Sticker / pegatina', 'Sticker'),
    ('spacer_system', 'Pedalier (eje 24 mm)', 'Motor (eje 24 mm)'),
    ('spacer_system', 'Pedalier (eje 30 mm / DUB)', 'Motor (eje 30 mm / DUB)'),
    ('spacer_system', 'Dirección (espiga)', 'Dirección (tubo de la horquilla)'),
    ('spoke_head_interface', 'Otro anclaje OEM', 'Otro del fabricante'),
    ('spring_kind', 'Muelle', 'Resorte'),
    ('stem_kind', 'De espiga (quill)', 'De vástago (quill)'),
    ('target_rear_drive_interface', 'Rueda libre roscada 1.37" x 24 tpi', 'Rosca de piñón 1.37" x 24'),
    ('target_rear_drive_interface', 'Rueda libre roscada M30 x 1 (BMX)', 'Rosca de piñón M30 x 1 (BMX)'),
    ('target_rear_drive_interface', 'Piñón fijo roscado 1.37" x 24 tpi + contratuerca 1.29" x 24 tpi izquierda', 'Rosca de piñón fijo 1.37" x 24, con contratuerca izquierda'),
    ('tool_kind', 'Llave de pedalier', 'Llave de motor'),
    ('tool_kind', 'Llave de contratuerca (cassette / rotor)', 'Llave de tuerca (cassette / disco)'),
    ('tool_kind', 'Extractor de cassette / rueda libre', 'Extractor de cassette o piñón'),
    ('tool_kind', 'Guía de cableado interno', 'Guía de piolas internas'),
    ('tool_kind', 'Manómetro / bomba de suspensión', 'Manómetro / bombín de suspensión')
  ;
  create temporary table field_names (key text primary key, label text not null, store_label text) on commit drop;
  insert into field_names values
    ('boss_count', 'Pernos al cuadro', 'Pernos al cuadro'),
    ('cable_diameter_mm', 'Grosor', 'Grosor'),
    ('cable_head', 'Cabeza de la piola', null),
    ('cable_length_m', 'Largo', null),
    ('cable_length_mm', 'Largo', 'Largo'),
    ('cable_pull_required', 'Tiro de piola que necesita', null),
    ('cable_purpose', 'Para qué es la piola', null),
    ('clamp_kind', 'Tipo (perno o bloqueo)', null),
    ('fits_cable_diameter_mm', 'Para piola de', 'Para piola de'),
    ('front_derailleur_cable_pull', 'Entrada de la piola al desviador', 'Entrada de la piola'),
    ('hub_axle_mount_kind', 'Tipo de eje (bloqueo o pasante)', null),
    ('lever_cable_pull', 'Tiro de piola de la manilla', 'Tiro de la piola'),
    ('max_rotor_rear_mm', 'Disco máximo atrás', null),
    ('quill_diameter_mm', 'Diámetro del vástago', 'Diámetro del vástago'),
    ('rim_pad_length_mm', 'Largo del patín', 'Largo del patín'),
    ('rim_pad_stud_type', 'Fijación del patín', 'Fijación del patín'),
    ('rotor_from_mm', 'Montaje original para disco de', null),
    ('spring_kind', 'Resorte (aire o metálico)', null),
    ('steerer_inner_diameter_mm', 'Interior del tubo de la horquilla', null),
    ('stem_kind', 'Tipo de tee', null)
  ;
  create temporary table field_helps (key text primary key, help text not null) on commit drop;
  insert into field_helps values
    ('front_derailleur_mount_type', 'Cómo se fija el desviador delantero.'),
    ('largest_cog_teeth', 'Dientes del piñón más grande.'),
    ('shift_actuation_family', 'Con qué cambio y manilla trabaja. No es la marca: es el tiro de piola.'),
    ('smallest_cog_teeth', 'Dientes del piñón más chico.'),
    ('tire_bead_type', 'Plegable (kevlar): más liviano y se guarda doblado. Alambre: más económico.')
  ;

  select string_agg(what, ', ') into v_wrong from (
    select n.key as what from sheet_names n
     where not exists (select from public.spec_templates t where t.tenant_id is null and t.key = n.key)
    union all
    select o.key || ': ' || o.label from option_names o
     where not exists (select from public.spec_definition_values v
       join public.spec_definitions d on d.id = v.spec_definition_id
      where d.tenant_id is null and v.tenant_id is null and d.key = o.key and v.label = o.label)
    union all
    select k.key from (select key from field_names union select key from field_helps) k
     where not exists (select from public.spec_definitions d where d.tenant_id is null and d.key = k.key)) missing;
  if v_wrong is not null then
    raise exception 'Palabras sin dueño: %', v_wrong using errcode = '22023';
  end if;

  update public.spec_templates t set name = n.name, updated_at = now()
    from sheet_names n where t.tenant_id is null and t.key = n.key and t.name is distinct from n.name;
  update public.spec_definition_values v set display_label = o.shown, updated_at = now()
    from option_names o join public.spec_definitions d on d.tenant_id is null and d.key = o.key
   where v.spec_definition_id = d.id and v.tenant_id is null and v.label = o.label and v.display_label is distinct from o.shown;
  update public.spec_definitions d set label = n.label, store_label = coalesce(n.store_label, d.store_label), updated_at = now()
    from field_names n where d.tenant_id is null and d.key = n.key;
  update public.spec_definitions d set description = h.help, updated_at = now()
    from field_helps h where d.tenant_id is null and d.key = h.key;
end
$words$;

update public.spec_definitions d
   set is_customer_visible = true, updated_at = now()
 where d.tenant_id is null and not d.is_customer_visible
   and exists (select from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id
                where tf.spec_definition_id = d.id and t.form_contract->'roles'->>d.key = 'primary');

-- 5. Los datos que ya estaban ------------------------------------------------------------------------------

do $facts$
declare
  v_ids uuid[];
  v_issues jsonb;
  r record;
begin
  select array_agg(f.id) into v_ids
    from public.spec_facts f
    join public.product_spec_bindings_internal_v1 b on b.product_id = f.subject_id and b.tenant_id = f.tenant_id
   where f.subject_type = 'product' and f.subject_scope is null and b.template_id is not null
     and not exists (select from public.spec_template_fields tf
                      where tf.template_id = b.template_id and tf.spec_definition_id = f.spec_definition_id);
  perform public.spec_archive_facts_internal_v1(v_ids, 'La ficha nueva no tiene este campo');

  select array_agg(distinct f.id) into v_ids
    from public.spec_facts f
    join public.spec_fact_values fv on fv.fact_id = f.id
    join public.spec_definition_values v on v.id = fv.value_id
   where f.subject_type = 'product' and f.subject_scope is null and v.label ~* '^desconocid';
  perform public.spec_archive_facts_internal_v1(v_ids, 'Desconocido no es un dato');

  for r in
    select t.id from public.spec_templates t where t.is_active and t.tenant_id is null
  loop
    perform public.spec_template_rules_validate_internal_v1(r.id);
  end loop;

  -- Un dato que su ficha objeta (un líquido en un freno de piola) queda en el archivo y no en el producto.
  for r in
    select p.id, b.template_id, p.spec_reference_id, p.brand, p.model, p.manufacturer_sku
      from public.products p
      join public.product_spec_bindings_internal_v1 b on b.product_id = p.id
     where b.template_id is not null
       and exists (select from public.spec_facts f where f.subject_type = 'product' and f.subject_id = p.id)
  loop
    v_issues := public.spec_validate_draft_internal_v1(r.template_id,
      public.spec_active_product_values_internal_v1(r.id, r.template_id),
      r.spec_reference_id, r.brand, r.model, r.manufacturer_sku);
    select array_agg(f.id) into v_ids
      from jsonb_array_elements(v_issues) i
      join public.spec_definitions d on d.key = i->>'field'
      join public.spec_facts f on f.spec_definition_id = d.id and f.subject_type = 'product'
       and f.subject_id = r.id and f.subject_scope is null
     where coalesce((i->>'blocking')::boolean, true);
    if v_ids is not null then
      perform public.spec_archive_facts_internal_v1(v_ids, 'Su ficha dice que no corresponde');
      perform public.spec_validate_product_internal_v1(r.id);
    elsif exists (select from jsonb_array_elements(v_issues) i where coalesce((i->>'blocking')::boolean, true)) then
      raise exception 'La ficha del producto % no cuadra: %', r.id, v_issues;
    end if;
  end loop;
end
$facts$;

alter table public.spec_definitions enable trigger catalog_search_documents_forget_all;
alter table public.spec_definitions enable trigger spec_member_definition_metadata_constraint;
alter table public.spec_definition_values enable trigger catalog_search_documents_forget_all;
alter table public.spec_definition_values enable trigger product_spec_option_revision;
alter table public.spec_templates enable trigger catalog_search_documents_forget_all;
alter table public.spec_templates enable trigger spec_coherence_publication_guard;
alter table public.spec_templates enable trigger spec_member_template_metadata_constraint;
alter table public.spec_templates enable trigger spec_template_note_prerequisite_guard;
alter table public.spec_templates enable trigger spec_template_rules_guard;
alter table public.spec_template_fields enable trigger catalog_search_documents_forget_all;
alter table public.spec_template_fields enable trigger product_spec_field_revision;
alter table public.spec_template_fields enable trigger spec_member_field_metadata_constraint;
alter table public.spec_template_fields enable trigger spec_template_field_rules_guard;
alter table public.spec_template_fields enable trigger spec_template_note_prerequisite_guard;
alter table public.spec_facts enable trigger catalog_search_documents_forget;
alter table public.spec_facts enable trigger product_spec_fact_constraint;
alter table public.spec_facts enable trigger product_spec_fact_revision;
alter table public.spec_fact_values enable trigger catalog_search_documents_forget;
alter table public.spec_fact_values enable trigger product_spec_value_constraint;
alter table public.spec_fact_values enable trigger product_spec_value_revision;

-- 6. El buscador lee las fichas nuevas ------------------------------------------------------------------------

select public.catalog_search_documents_reconcile_v1(5000, interval '0');

commit;
