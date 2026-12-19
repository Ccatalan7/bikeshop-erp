-- Vuelve 20261219053000_the_search_keeps_its_sheet_plan.sql a como estaba.
begin;

set local lock_timeout = '5s';

create or replace function public.spec_product_field_definition_internal_v1(
  p_tenant_id uuid, p_product_id uuid, p_field_key text)
returns uuid
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
 select case when count(distinct d.id)=1 then (array_agg(distinct d.id))[1] end
 from public.product_spec_bindings_internal_v1 b
 join public.spec_templates t on t.id=b.template_id
 join public.spec_template_fields f on f.template_id=t.id
 join public.spec_definitions d on d.id=f.spec_definition_id
 where b.tenant_id=p_tenant_id and b.product_id=p_product_id and d.key=p_field_key
   and (d.tenant_id is null or d.tenant_id=b.tenant_id)
   and coalesce(t.form_contract->'roles'->>d.key,'primary')<>'legacy'
$function$;

create or replace function public.spec_product_field_is_active_internal_v1(
  p_tenant_id uuid, p_product_id uuid, p_field_key text)
returns boolean
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
 select public.spec_product_field_definition_internal_v1(p_tenant_id,p_product_id,p_field_key) is not null
$function$;

commit;
