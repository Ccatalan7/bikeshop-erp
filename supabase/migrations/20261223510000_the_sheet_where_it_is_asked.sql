-- La ficha técnica se lee donde se pregunta (2026-12-23).
--
-- Quien atiende preguntó si un adaptador de freno era IS. El dueño abrió el
-- producto y no había nada. Dos causas: el dato estaba vacío, y el panel del
-- producto y la venta rápida leían `products.specifications`, una columna
-- vacía en los 1.815 productos activos. La ficha de verdad vive en
-- `spec_facts` (1.594 productos) y sólo la mostraban la tienda y el editor.
--
-- Hay un solo lector, `product_sheet_rows_internal_v1`: la tienda lo llama como
-- siempre y el taller, además, ve lo que decide y todavía falta.

begin;

set local lock_timeout = '5s';

create or replace function public.product_sheet_rows_internal_v1(p_tenant_id uuid, p_product_id uuid, p_staff boolean)
 RETURNS TABLE(section_key text, section_sort_order integer, field_sort_order integer, spec_key text, spec_label text, display_value text, unit text, data_type text, spec_hint text, highlight_rank integer)
 language plpgsql
 stable
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
#variable_conflict use_column
begin
  return query
  with visible as (
    select p.id,p.brand,p.model,p.manufacturer_sku,p.spec_reference_id,t.id template_id,t.form_contract
    from public.products p
    join public.product_spec_bindings_internal_v1 b on b.product_id=p.id
    join public.spec_templates t on t.id=b.template_id and t.is_active and (t.tenant_id is null or t.tenant_id=p.tenant_id)
    where p.id=p_product_id and p.tenant_id=p_tenant_id
      and (p_staff or (coalesce(p.is_active,true)
        and coalesce(p.is_published,false) and coalesce(p.show_on_website,false)))
  ), facts as materialized (
    select p.*,public.spec_active_product_values_internal_v1(p.id,p.template_id) vals from visible p
  ), assessed as materialized (
    -- Lo que una regla objeta no se publica. En el taller se ve igual: quien
    -- atiende tiene que saber lo que está anotado.
    select p.*,case when p_staff then '[]'::jsonb else public.spec_validate_draft_internal_v1(p.template_id,p.vals,p.spec_reference_id,p.brand,p.model,p.manufacturer_sku) end issues from facts p
  ), fields as (
    select f.section_key,f.sort_order,d.id definition_id,d.key,
      coalesce(nullif(btrim(f.store_label),''),nullif(btrim(d.store_label),''),p.form_contract->'labels'->>d.key,d.label) label,
      nullif(btrim(d.store_hint),'') hint,f.store_highlight,d.store_view,
      d.unit,d.data_type,d.validation_rules,p.form_contract,p.vals,p.vals->d.key val,min(f.sort_order) over(partition by f.section_key) section_order
    from assessed p join public.spec_template_fields f on f.template_id=p.template_id
    join public.spec_definitions d on d.id=f.spec_definition_id
      and (d.is_customer_visible or (p_staff and f.store_highlight is not null))
    where coalesce(p.form_contract->'roles'->>d.key,'primary') <> 'legacy'
      and (public.spec_rule_known_internal_v1(p.vals->d.key)
        -- Lo que decide y falta también se dice, mientras no se sepa que no
        -- aplica a esta pieza.
        or (p_staff and f.store_highlight is not null and public.spec_template_condition_internal_v1(
          coalesce(p.form_contract->'allowed_when'->d.key,'{"kind":"always"}'::jsonb),p.vals) is not false))
      -- El origen de un dato no decide si se publica (dueño, 2026-10-01): una
      -- deducción se muestra como cualquier otro dato y la mano la corrige.
      and not exists(select 1 from jsonb_array_elements(p.issues) i where coalesce((i->>'blocking')::boolean,true) and i->>'field' in ('',d.key))
  ), shown as (
    select f.*,case
      when not public.spec_rule_known_internal_v1(f.val) then null
      when f.data_type='json' and f.validation_rules ? 'rows_schema' and f.store_view is not null then public.spec_rows_store_display_internal_v1(f.store_view,f.validation_rules->'rows_schema',public.spec_coherence_display_rows_internal_v1(f.val,public.spec_coherence_labels_internal_v1(f.key,f.form_contract,f.vals)))
      when f.data_type='json' and f.validation_rules ? 'rows_schema' then public.spec_rows_display_internal_v1(f.validation_rules->'rows_schema',public.spec_coherence_display_rows_internal_v1(f.val,public.spec_coherence_labels_internal_v1(f.key,f.form_contract,f.vals)))
      when jsonb_typeof(f.val)='array' then (select string_agg(public.spec_option_display_internal_v1(f.definition_id,e,p_tenant_id),', ' order by n) from jsonb_array_elements_text(f.val) with ordinality a(e,n))
      when jsonb_typeof(f.val)='boolean' then case when f.val='true'::jsonb then 'Sí' else 'No' end
      when f.data_type='single_select' then public.spec_option_display_internal_v1(f.definition_id,f.val#>>'{}',p_tenant_id)
      else f.val#>>'{}' end display_value
    from fields f
  )
  select s.section_key,dense_rank() over(order by s.section_order,s.section_key)::integer,
    s.sort_order,s.key,s.label,s.display_value,s.unit,s.data_type,s.hint,s.store_highlight::integer
  from shown s where nullif(btrim(s.display_value),'') is not null
    or (p_staff and s.store_highlight is not null)
  order by s.section_order,s.sort_order,s.label;
end;
$function$;

revoke all on function public.product_sheet_rows_internal_v1(uuid, uuid, boolean) from public, anon, authenticated;

create or replace function public.get_public_product_technical_specs(p_tenant_id uuid, p_product_id uuid)
 RETURNS TABLE(section_key text, section_sort_order integer, field_sort_order integer, spec_key text, spec_label text, display_value text, unit text, data_type text, spec_hint text, highlight_rank integer)
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  return query select * from public.product_sheet_rows_internal_v1(p_tenant_id, p_product_id, false);
end;
$function$;

-- La ficha de un producto para quien atiende: su clase, lo que decide si calza
-- (`highlight_rank`, con `display_value` nulo cuando falta) y lo demás.
create or replace function public.product_sheet_v1(p_product_id uuid)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'family', t.key,
    'family_name', t.name,
    'rows', coalesce((
      select jsonb_agg(to_jsonb(r) order by r.section_sort_order, r.field_sort_order, r.spec_label)
      from public.product_sheet_rows_internal_v1(p.tenant_id, p.id, true) r), '[]'::jsonb))
  from public.products p
  left join public.product_spec_bindings_internal_v1 b on b.product_id = p.id
  left join public.spec_templates t on t.id = b.template_id and t.is_active
  where p.id = p_product_id and p.tenant_id = public.user_tenant_id() and auth.uid() is not null
$function$;

revoke all on function public.product_sheet_v1(uuid) from public, anon;
grant execute on function public.product_sheet_v1(uuid) to authenticated, service_role;

commit;
