-- Una búsqueda de cámaras cubre ficha y nombre antes de ordenar o paginar.
-- Una fila de tube_fit_rows vincula el diámetro y ambos límites. No combinar filas.
-- Prueba en supabase/tests/tube_sizes_use_the_sheet.sql
-- Recuperación en supabase/manual_checks/recovery/rollback_20261219063000_tube_sizes_use_the_sheet.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- La misma lectura para la consulta y la rotulación. Distingue un eje
-- 12x142 de una medida de cubierta y «autosellante» de la válvula auto.
create or replace function public.assistant_tube_measure_internal_v1(p_text text)
returns jsonb language plpgsql stable
set search_path = pg_catalog, public, pg_temp
as $measure$
declare
  s text := replace(lower(unaccent(translate(coalesce(p_text,''),'×–','x-'))), ',', '.');
  wheel_pattern constant text := '\m(700\s*c?|650\s*b|29|28|27\.5|26|24|20|18|16|14|12)\s*"?\s*x\s*(\d{1,3}(?:\.\d+)?)\s*c?(?:\s*[/\-]\s*(\d{1,3}(?:\.\d+)?)\s*c?)?(?:mm)?(?![0-9a-z])';
  iso_pattern constant text := '(?<!-)\m(\d{2,3})(?:\s*/\s*(\d{2,3}))?\s*-\s*(\d{3})\M';
  rim_pattern constant text := '\m(700\s*c?|650\s*b|29|28|27\.5|26|24|20|18|16|14|12)\M(?!\s*mm)';
  valve_pattern constant text := '\m(presta|frances[ao]|fina|vf|fv|schrader|shrader|americana|auto|va|av|dunlop|woods|dv)\M';
  stem_pattern constant text := '\m([1-9]\d{1,2})\s*mm\M';
  m text[];
  wheel text;
  bsd integer;
  lo numeric;
  hi numeric;
  valve text;
  stem numeric;
  rest text;
begin
  -- La fracción antigua no identifica el mismo aro que un ancho decimal.
  -- Conservarla completa para buscar el rótulo, sin atribuirle un BSD.
  if s ~ 'x\s*\d+\s+\d+\s*/\s*\d+' then
    return jsonb_build_object('tube', false, 'rest', s);
  end if;
  s := regexp_replace(s,'\mv\s*/\s*(a|f)\M','v\1','g');
  m := regexp_match(s, wheel_pattern);
  if m is not null then
    wheel := regexp_replace(m[1],'\s','','g');
    lo := m[2]::numeric;
    hi := coalesce(m[3],m[2])::numeric;
    s := regexp_replace(s, wheel_pattern, ' ');
    if wheel !~ '^(700|650)' then
      if lo >= 7 or hi >= 7 then
        return jsonb_build_object('tube',false,'rest',s);
      end if;
      if m[2] like '%.%' then
        bsd := case wheel when '26' then 559 when '24' then 507
                          when '20' then 406 when '16' then 305 end;
      end if;
      lo := lo * 25.4;
      hi := hi * 25.4;
    end if;
  else
    m := regexp_match(s, iso_pattern);
    if m is not null and m[3]::int between 200 and 700 then
      lo := m[1]::numeric;
      hi := coalesce(m[2],m[1])::numeric;
      bsd := m[3]::integer;
      s := regexp_replace(s, iso_pattern, ' ');
    else
      wheel := regexp_replace((regexp_match(s, rim_pattern))[1],'\s','','g');
      s := regexp_replace(s,rim_pattern,' ');
    end if;
  end if;
  bsd := coalesce(bsd,(public.iso_bsd_candidates_for_wheel_size(wheel))[1]);
  if lo is not null and (lo < 10 or hi > 155 or hi < lo) then
    return jsonb_build_object('tube',false,'rest',s);
  end if;
  -- «Qué cámara va para ...» contiene el verbo, no la abreviatura VA.
  if p_text !~ '\mVA\M' and s !~ '\m(valvula|valv)\s+va\M|\mva\s*\d{2,3}\s*mm\M'
      and lower(p_text) !~ '\mv\s*/\s*a\M' then
    s := regexp_replace(s,'\mva\M',' ','g');
  end if;
  valve := (regexp_match(s,valve_pattern))[1];
  if valve is not null then
    valve := case when valve in ('presta','francesa','frances','fina','vf','fv') then 'presta'
                  when valve in ('dunlop','woods','dv') then 'dunlop' else 'schrader' end;
  end if;
  stem := (regexp_match(s,stem_pattern))[1]::numeric;
  if stem is null then
    stem := (regexp_match(s, valve_pattern || '\s*(?:de\s+)?(\d{2,3})\M'))[2]::numeric;
  end if;
  rest := regexp_replace(s, valve_pattern || '(?:\s*(?:de\s+)?\d{2,3}\s*(?:mm)?)?', ' ', 'g');
  rest := regexp_replace(rest, stem_pattern, ' ', 'g');
  rest := regexp_replace(rest, '\m(camaras?|inner tubes?|neumaticos?|cubiertas?|valvulas?|aro|etrto|mm|de|del|para|con|la|las|el|los|una?|en|por)\M', ' ', 'g');
  return jsonb_strip_nulls(jsonb_build_object('wheel',wheel,'bsd',bsd,'lo',lo,'hi',hi,
    'valve',valve,'stem',stem,'rest',nullif(btrim(public.assistant_normalize_query_internal_v1(rest)),''),
    'tube',s ~ '\m(camaras?|inner tubes?)\M'));
end;
$measure$;

-- Decide qué prueba cada dato. La ficha vigente manda si contradice el
-- nombre. La rotulación sólo puede completar datos que faltan.
create or replace function public.assistant_tube_match_internal_v1(
  p_need jsonb, p_label text, p_sheet jsonb)
returns jsonb language plpgsql stable
set search_path = pg_catalog, public, pg_temp
as $match$
declare
  label jsonb := public.assistant_tube_measure_internal_v1(p_label);
  size_row jsonb;
  d numeric;
  lo numeric;
  hi numeric;
  wanted integer := (p_need->>'bsd')::integer;
  width_lo numeric := (p_need->>'lo')::numeric;
  width_hi numeric := (p_need->>'hi')::numeric;
  known boolean := false;
  covered boolean := false;
  fallback boolean := false;
  uncertain boolean := false;
  detail text;
  valve text := public.assistant_tube_measure_internal_v1(p_sheet->>'valve_standard')->>'valve';
  stem text := p_sheet->>'valve_length_mm_value';
begin
  if wanted is not null then
    for size_row in
      select r->'values' from jsonb_array_elements(
        case when jsonb_typeof(p_sheet#>'{tube_fit_rows,rows}') = 'array'
             then p_sheet#>'{tube_fit_rows,rows}' else '[]'::jsonb end) r
    loop
      if not coalesce(size_row->>'bead_seat_diameter_mm' ~ '^[0-9]{3}(\.0+)?$'
          and size_row->>'width_min_mm' ~ '^[0-9]{1,3}(\.[0-9]+)?$'
          and size_row->>'width_max_mm' ~ '^[0-9]{1,3}(\.[0-9]+)?$',false) then continue; end if;
      d := (size_row->>'bead_seat_diameter_mm')::numeric;
      lo := (size_row->>'width_min_mm')::numeric;
      hi := (size_row->>'width_max_mm')::numeric;
      if hi < lo or lo <= 0 then continue; end if;
      known := true;
      if d = wanted and (width_lo is null or (lo <= width_lo and width_hi <= hi)) then
        covered := true;
        detail := format('Ficha: BSD %s, ancho %s–%s mm',d,lo,hi);
        exit;
      end if;
    end loop;
    if known and not covered then return null; end if;
  end if;

  if not covered and (wanted is not null or p_need ? 'wheel') then
    if wanted is not null and label ? 'bsd' then
      if (label->>'bsd')::integer <> wanted then return null; end if;
    elsif p_need ? 'wheel' and label ? 'wheel' then
      if label->>'wheel' <> p_need->>'wheel' then return null; end if;
    else
      uncertain := true;
    end if;
    if width_lo is not null then
      if not (label ? 'lo') then uncertain := true;
      elsif (label->>'lo')::numeric > width_lo or (label->>'hi')::numeric < width_hi then
        return null;
      end if;
    end if;
    fallback := true;
  end if;

  if p_need ? 'valve' then
    if valve is null then fallback := true; end if;
    if coalesce(valve,label->>'valve') is null then uncertain := true;
    elsif coalesce(valve,label->>'valve') <> p_need->>'valve' then return null; end if;
  end if;
  if p_need ? 'stem' then
    if stem is null then fallback := true; end if;
    if coalesce(stem,label->>'stem') is null then uncertain := true;
    elsif coalesce(stem,label->>'stem')::numeric <> (p_need->>'stem')::numeric then return null; end if;
  end if;
  return jsonb_build_object(
    'source',case when uncertain then 'unverified' when fallback then 'identity_fallback' else 'product_spec' end,
    'detail',concat_ws(' · ', detail,
      case when valve is not null then 'Válvula en ficha: ' || valve
           when label ? 'valve' then 'Válvula en nombre: ' || (label->>'valve') end,
      case when stem is not null then 'Largo en ficha: ' || stem || ' mm'
           when label ? 'stem' then 'Largo en nombre: ' || (label->>'stem') || ' mm' end));
end;
$match$;
revoke all on function public.assistant_tube_measure_internal_v1(text),
  public.assistant_tube_match_internal_v1(jsonb,text,jsonb) from public, anon, authenticated, service_role;

-- Conserva en la RPC nueva la validación, el stock disponible, la demanda,
-- los filtros operativos, la valoración, el orden y el sobre de v7. El resto
-- del inventario sigue pasando por v7. La fuente queda fijada al cuerpo
-- revisado, en vez de volver a implementar la contabilidad del inventario.
do $install$
declare
  original regprocedure := 'public.assistant_search_inventory_v7(text,text,text,jsonb,jsonb,text,text,integer,text)'::regprocedure;
  body text;
  start_at int;
  end_at int;
begin
  select prosrc into strict body from pg_proc where oid = original;
  if md5(body) <> '885b21b16e9eb5195daaee380c68fcb8' then
    raise exception 'Cambió assistant_search_inventory_v7. Revisar la búsqueda antes de instalar v8';
  end if;
  body := replace(body, '  v_authority record;', $part$
  v_need jsonb;
  v_text jsonb;
  v_context jsonb;
  v_fit jsonb;
  zeroes constant jsonb := '{"count":0,"inStock":0,"units":0,"untracked":0}';
  v_authority record;$part$);
  body := replace(body, '  if v_category is not null and not exists (', $part$
  v_text := public.assistant_tube_measure_internal_v1(p_query);
  -- Si el modelo abrevió «cámara …» a la medida o a la categoría, aún
  -- tenemos la pregunta del operador. Nunca convertir un código de pieza
  -- ni una consulta explícita de otra familia en una búsqueda de cámaras.
  v_context := public.assistant_tube_measure_internal_v1(left(p_request, 1024));
  if v_text->>'tube' = 'true' or v_category ~ '\mcamaras?\M'
     or (v_category is null and not coalesce(v_query ~ '\m(neumaticos?|cubiertas?|llantas?|ruedas?)\M',false)
         and ((v_context->>'tube' = 'true' and
               (v_query is null or v_text ?| array['wheel','bsd','valve','stem'])) or
           (v_text ? 'bsd' and v_text ? 'lo' and not (v_text ? 'rest')
            and not coalesce(lower(unaccent(p_request)) ~ '\m(neumaticos?|cubiertas?|llantas?|ruedas?)\M',false)))) then
    v_need := v_text - 'rest' - 'tube';
    if not (v_need ?| array['wheel','bsd']) or
       (not (v_need ? 'lo') and v_context ? 'lo' and v_need->>'bsd' = v_context->>'bsd') then
      v_need := (v_context - 'rest' - 'tube') || v_need;
    elsif v_context->>'tube' = 'true'
       and (v_context->>'bsd' is null or v_context->>'bsd'=v_need->>'bsd')
       and (v_context->>'lo' is null or v_context->'lo'=v_need->'lo') then
      v_need := (v_context - array['rest','tube','wheel','bsd','lo','hi']) || v_need;
    end if;
  end if;
  if not coalesce(v_need ?| array['wheel','bsd','valve','stem'],false) then
    return public.assistant_search_inventory_v7(p_query,p_category,p_availability,p_technical_predicates,
      p_operational_predicates,p_sort_field,p_sort_direction,p_limit,p_selection_mode);
  end if;
  if v_category ~ '^camaras?$' then v_category := null; end if;
  if v_category is not null and not exists ($part$);

  -- Sólo se infiere texto residual (marca, modelo). No dejar que la escalera
  -- de relajación de v7 elimine la medida, ni exigirla como token literal.
  start_at := strpos(body, '  -- El operador escribe una frase');
  end_at := strpos(body, '  for v_operational_predicate in');
  body := overlay(body placing $part$
  if v_dropped_predicates > 0 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := v_text->>'rest';
  if v_query is not null then
    -- La traducción consume las palabras que convirtió en filtros. Aplicar
    -- también esos filtros (p. ej. material), sin perder la familia ni
    -- duplicar un campo que el modelo ya pidió expresamente.
    v_inferred := public.assistant_infer_technical_predicates_internal_v1(
      v_authority.tenant_id, 'camaras ' || v_query);
    select p_technical_predicates || coalesce(jsonb_agg(predicate),'[]'::jsonb)
      into p_technical_predicates
      from jsonb_array_elements(v_inferred->'predicates') predicate
     where not (predicate->>'field'=any(v_fields))
       and exists (
         select 1 from public.spec_templates t
         join public.spec_template_fields tf on tf.template_id=t.id
         join public.spec_definitions d on d.id=tf.spec_definition_id
         where t.is_active and t.technical_family='tube' and d.key=predicate->>'field'
           and (t.tenant_id is null or t.tenant_id=v_authority.tenant_id)
           and (tf.tenant_id is null or tf.tenant_id=v_authority.tenant_id)
           and (d.tenant_id is null or d.tenant_id=v_authority.tenant_id)
           and coalesce(t.form_contract->'roles'->>d.key,'primary') <> 'legacy');
    v_query := nullif(v_inferred->>'residual','');
  end if;
$part$ from start_at for end_at-start_at);

  start_at := strpos(body, '  -- Si la combinación completa');
  end_at := strpos(body, '    with recursive selected_category');
  body := overlay(body placing '' from start_at for end_at-start_at);
  body := replace(body, 'mapping.technical_family, product.name', 'mapping.technical_family, mapping.template_id, product.name');
  start_at := strpos(body, '    ), scoped as materialized (');
  end_at := strpos(body, '      cross join lateral (' || chr(10) || '        select coalesce(bool_and(source.value');
  body := overlay(body placing $part$
        and not coalesce(product.is_service,false)
        and (mapping.technical_family = 'tube' or (
          mapping.technical_family is null and
          (unaccent(lower(product.name)) ~ '\m(camaras?|inner tubes?)\M'
           or unaccent(lower(coalesce(product.category_name,product.category))) ~ '^(camaras?|inner tubes?)$'
           or product.category_id in (
             select c.id from public.product_categories c
              where c.tenant_id = v_authority.tenant_id
                and unaccent(lower(c.name)) ~ '^(camaras?|inner tubes?)$'))
        ))
    ), definitions as materialized (
      -- La vinculación activa se resuelve una vez por plantilla, como en la
      -- traducción general. Un campo legacy o ambiguo no prueba compatibilidad.
      select t.id template_id, d.key, (array_agg(distinct d.id))[1] definition_id
      from public.spec_templates t
      join public.spec_template_fields tf on tf.template_id = t.id
      join public.spec_definitions d on d.id = tf.spec_definition_id
      where t.is_active and (t.tenant_id is null or t.tenant_id = v_authority.tenant_id)
        and (tf.tenant_id is null or tf.tenant_id = v_authority.tenant_id)
        and (d.tenant_id is null or d.tenant_id = v_authority.tenant_id)
        and coalesce(t.form_contract->'roles'->>d.key,'primary') <> 'legacy'
        and d.key in ('tube_fit_rows','valve_standard','valve_length_mm_value')
      group by t.id, d.key having count(distinct d.id)=1
    ), sheets as materialized (
      select p.entity_id, jsonb_object_agg(d.key,case d.key
        when 'tube_fit_rows' then f.value_json
        when 'valve_length_mm_value' then to_jsonb(f.value_number)
        else to_jsonb(coalesce((
          select v.label from public.spec_fact_values fv
          join public.spec_definition_values v on v.id=fv.value_id
            and v.spec_definition_id=d.definition_id and v.is_active
            and (v.tenant_id is null or v.tenant_id = v_authority.tenant_id)
          where fv.fact_id=f.id order by fv.position limit 1), f.value_text)) end) facts
      from product_surfaces p
      join definitions d on d.template_id=p.template_id
      join public.spec_facts f on f.tenant_id=v_authority.tenant_id and f.subject_type='product'
        and f.subject_id=p.entity_id and f.subject_scope is null and f.spec_definition_id=d.definition_id
      group by p.entity_id
    ), assessed as materialized (
      select p.*, public.assistant_tube_match_internal_v1(v_need,p.name,s.facts) as fit
      from product_surfaces p left join sheets s on s.entity_id=p.entity_id
    ), scoped as materialized (
      select product.*, case
        when product.fit->>'source'='unverified' then 'unverified'
        when predicate_state.technical_match='identity_fallback' then 'identity_fallback'
        else product.fit->>'source' end technical_match
      from assessed product
$part$ from start_at for end_at-start_at);
  body := replace(body, 'where predicate_state.predicates_match',
    'where product.fit is not null and predicate_state.predicates_match');

  -- Las tres poblaciones se calculan después de los filtros y antes del
  -- límite. Las dudosas no participan en precios, existencias ni tarjetas.
  body := replace(body, '    ), numbered as (', $part$
    ), populations as (
      select technical_match, jsonb_build_object(
        'count',count(*),
        'inStock',count(*) filter(where tracks_inventory and available_stock > 0),
        'units',coalesce(sum(available_stock) filter(where tracks_inventory and available_stock > 0),0),
        'untracked',count(*) filter(where not tracks_inventory)
      ) totals
      from matched group by technical_match
    ), numbered as ($part$);
  body := replace(body, '      from matched' || chr(10) || '    )',
    '      from matched where technical_match <> ''unverified''' || chr(10) || '    )');
  body := replace(body, 'row_number() over (order by', $part$row_number() over (order by
          case when p_sort_field='relevance' then tracks_inventory and available_stock>0 end desc nulls last,
          case when p_sort_field='relevance' then technical_match='product_spec' end desc nulls last,$part$);
  body := replace(body, $mark$'technicalSpecs', ($mark$,
    $part$'technicalSpecs', concat_ws(' · ',nullif(fit->>'detail',''), ($part$);
  body := replace(body, $mark$) spec
      ),
        'matchedCount'$mark$, $part$) spec
      )),
        'matchedCount'$part$);

  body := left(body, strpos(body, '      coalesce(max(matched_count), 0)')-1) || $part$
      coalesce(max(matched_count),0),
      jsonb_build_object(
        'requested',v_need,
        'sheet',coalesce((select totals from populations where technical_match='product_spec'),zeroes),
        'nameOnly',coalesce((select totals from populations where technical_match='identity_fallback'),zeroes),
        'unverified',coalesce((select totals from populations where technical_match='unverified'),zeroes),
        'examples',array(select public.assistant_truncate_utf8_internal_v1(name,160)
          from matched where technical_match='unverified' and tracks_inventory and available_stock>0
          order by name,entity_id limit 3))
    into v_items,v_total,v_fit
    from numbered;
  return public.assistant_tool_envelope_internal_v1(v_authority.tenant_id,v_items,
    p_selection_mode='all_matches' and v_total>p_limit) || jsonb_build_object('tubeFit',v_fit);
end;
$part$;
  execute $ddl$create or replace function public.assistant_search_inventory_v8(
    p_query text, p_category text, p_availability text, p_technical_predicates jsonb,
    p_operational_predicates jsonb, p_sort_field text, p_sort_direction text,
    p_limit integer, p_selection_mode text, p_request text default null)
    returns jsonb language plpgsql stable security definer
    set search_path = pg_catalog,public,pg_temp set statement_timeout='4500ms' as $ddl$ || quote_literal(body);
end
$install$;
revoke all on function public.assistant_search_inventory_v8(text,text,text,jsonb,jsonb,text,text,integer,text,text)
  from public, anon, authenticated, service_role;
grant execute on function public.assistant_search_inventory_v8(text,text,text,jsonb,jsonb,text,text,integer,text,text)
  to authenticated;
commit;
