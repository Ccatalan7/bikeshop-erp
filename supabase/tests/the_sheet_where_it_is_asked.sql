-- La ficha se lee donde se pregunta (20261223510000): la tienda sigue viendo lo
-- mismo, y quien atiende ve además lo que decide y todavía falta.
begin;
select plan(11);
insert into public.tenants(id,shop_name) values ('99c51000-0000-4000-8000-000000000001','Ficha a la vista'),('99c51000-0000-4000-8000-000000000002','Otro taller');
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('99c51000-0000-4000-8000-000000000091','authenticated','authenticated','ficha@example.invalid','',now(),'{"account_type":"erp_owner"}','{}',now(),now()),
 ('99c51000-0000-4000-8000-000000000092','authenticated','authenticated','ficha-otro@example.invalid','',now(),'{"account_type":"erp_owner"}','{}',now(),now());
delete from public.user_profiles where user_id in ('99c51000-0000-4000-8000-000000000091','99c51000-0000-4000-8000-000000000092');
insert into public.user_profiles(user_id,tenant_id,role,is_active) values
 ('99c51000-0000-4000-8000-000000000091','99c51000-0000-4000-8000-000000000001','admin',true),
 ('99c51000-0000-4000-8000-000000000092','99c51000-0000-4000-8000-000000000002','admin',true);
select set_config('request.jwt.claims','{"sub":"99c51000-0000-4000-8000-000000000091","role":"authenticated"}',true);
insert into public.product_categories(id,tenant_id,name,full_path) values
 ('99c51000-0000-4000-8000-000000000010','99c51000-0000-4000-8000-000000000001','Cadenas','Cadenas'),
 ('99c51000-0000-4000-8000-000000000011','99c51000-0000-4000-8000-000000000001','Varios','Varios');
insert into public.category_tech_mappings(tenant_id,category_id,technical_family,template_id,status)
select '99c51000-0000-4000-8000-000000000001','99c51000-0000-4000-8000-000000000010','chain',id,'active'
from public.spec_templates where key='chain' and tenant_id is null;
insert into public.products(id,tenant_id,name,sku,price,cost,category_id,is_active,is_published,show_on_website) values
 ('99c51000-0000-4000-8000-000000000020','99c51000-0000-4000-8000-000000000001','Cadena de prueba','FICHA-1',9990,4000,'99c51000-0000-4000-8000-000000000010',true,true,true),
 ('99c51000-0000-4000-8000-000000000021','99c51000-0000-4000-8000-000000000001','Cosa sin ficha','FICHA-2',990,400,'99c51000-0000-4000-8000-000000000011',true,true,true);
insert into public.spec_facts(tenant_id,subject_type,subject_id,spec_definition_id,value_number,source,confirmed)
select '99c51000-0000-4000-8000-000000000001','product','99c51000-0000-4000-8000-000000000020',id,116,'research',false
from public.spec_definitions where key='link_count' and tenant_id is null;

set local role authenticated;
create temporary table ficha as select public.product_sheet_v1('99c51000-0000-4000-8000-000000000020') as j;
select is((select j->>'family_name' from ficha),(select 'Cadena'),'the sheet says what kind of part it is');
select is((select r->>'display_value' from ficha, jsonb_array_elements(j->'rows') r where r->>'spec_key'='link_count'),'116','what is written is there');
select ok(exists(select 1 from ficha, jsonb_array_elements(j->'rows') r where r->>'spec_key'='chain_speeds' and r->'display_value'='null'::jsonb and r->'highlight_rank'<>'null'::jsonb),
  'what decides and is missing is said, without a value');
select ok(not exists(select 1 from ficha, jsonb_array_elements(j->'rows') r where r->'display_value'='null'::jsonb and r->'highlight_rank'='null'::jsonb),
  'what does not decide is not asked for');
select is((select jsonb_array_length(public.product_sheet_v1('99c51000-0000-4000-8000-000000000021')->'rows')),0,'a product without a sheet has no rows');
select ok(not exists(select 1 from public.get_public_product_technical_specs('99c51000-0000-4000-8000-000000000001','99c51000-0000-4000-8000-000000000020') where display_value is null),
  'the store never shows what is missing');
select is((select count(*)::integer from public.get_public_product_technical_specs('99c51000-0000-4000-8000-000000000001','99c51000-0000-4000-8000-000000000020')),1,
  'and it still shows what is written');
reset role;

select set_config('request.jwt.claims','{"sub":"99c51000-0000-4000-8000-000000000092","role":"authenticated"}',true);
set local role authenticated;
select is(public.product_sheet_v1('99c51000-0000-4000-8000-000000000020'),null,'another shop reads nothing');
reset role;
select ok(not has_function_privilege('anon','public.product_sheet_v1(uuid)','EXECUTE'),'a visitor does not read the shop''s sheet');
select ok(not has_function_privilege('authenticated','public.product_sheet_rows_internal_v1(uuid,uuid,boolean)','EXECUTE'),'the single reader stays inside');
select ok(has_function_privilege('anon','public.get_public_product_technical_specs(uuid,uuid)','EXECUTE'),'the store keeps its reader');
select * from finish();
rollback;
