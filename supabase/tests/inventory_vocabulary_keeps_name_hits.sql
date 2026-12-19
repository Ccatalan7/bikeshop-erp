-- 20261219066000. La familia puede agregar filas. Sin una ficha que diga lo
-- contrario, cada fila que ya se encontraba por nombre tiene que seguir ahí.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.sample_id(n integer) returns uuid language sql immutable as $$
  select ('ea660000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (pg_temp.sample_id(1), 'Prueba de nombres', 'vocab@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.sample_id(2), 'authenticated', 'authenticated', 'words@example.invalid',
   '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id=pg_temp.sample_id(2);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.sample_id(2), pg_temp.sample_id(1), 'admin', '{}', true);

set local session_replication_role = replica;
insert into public.catalog_search_terms (tenant_id, concept, kind, label, terms, phrases)
values (pg_temp.sample_id(1), 'demo', 'part', 'Pieza local', array['muestrita'], array['pieza local']);
insert into public.product_categories (id, tenant_id, name, full_path, level, is_active)
select pg_temp.sample_id(n), pg_temp.sample_id(1), label, label, 0, true
  from (values (10,'Transmisión'), (11,'Mantenciones'), (12,'Armado')) c(n,label);
insert into public.spec_templates (id, tenant_id, key, name, technical_family, form_contract)
values (pg_temp.sample_id(20), pg_temp.sample_id(1), 'demo_other', 'Otra pieza', 'other', '{}');
insert into public.products (id, tenant_id, name, sku, category_id, category_name,
  spec_template_id, price, cost, product_type, is_service, purchase_treatment,
  track_stock, inventory_qty, stock_quantity, min_stock_level, is_active, is_set)
select pg_temp.sample_id(n), c.tenant_id, label, 'VOC-'||n, c.id, c.name,
       case when n=31 then pg_temp.sample_id(20) end, 1200, 0,
       case when service then 'service' else 'product' end, service, 'inventory',
       not service, units, units, 0, true, false
  from (values (31,10,'Pieza',false,1), (32,11,'Servicio',true,0),
               (33,11,'Mantención full',true,0), (34,11,'Mantención de motor',true,0),
               (35,12,'Armado de bicicleta',true,0), (36,12,'Centrado de rueda',true,0)
       ) fixture(n,category_no,label,service,units)
  join public.product_categories c on c.id=pg_temp.sample_id(category_no);

-- Se congela la lista antes de cambiar los dos rótulos de prueba. Cada
-- ampliación del diccionario entra en el recorrido sin editar este archivo.
create temporary table vocabulary on commit drop as
  select unnest(v.terms || v.phrases || v.broader) as term
    from public.catalog_search_terms v
   where v.tenant_id is null or v.tenant_id=pg_temp.sample_id(1)
  union
  select name from public.product_categories where tenant_id=pg_temp.sample_id(1) and is_active
  union
  select name from public.products where tenant_id=pg_temp.sample_id(1) and is_service and is_active;

select ok(exists (select from public.catalog_search_terms where tenant_id is null and kind='part'),
          'la prueba tiene el vocabulario compartido de piezas');
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', pg_temp.sample_id(2), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', pg_temp.sample_id(2)::text, true);

-- Se reutilizan una pieza mal clasificada y un servicio sin ficha, de modo
-- que todas las coincidencias quepan en una página. Así se detecta incluso
-- que otra fila reemplace una de las originales sin bajar el total.
create function pg_temp.keeps_hits(q text) returns text language plpgsql as $$
declare
  old_result jsonb;
  new_result jsonb;
  old_ids text[];
  new_ids text[];
begin
  update public.products
     set name=case when is_service then 'Revisión de ' else 'Repuesto ' end || q
   where tenant_id=pg_temp.sample_id(1) and id in (pg_temp.sample_id(31),pg_temp.sample_id(32));
  set local role authenticated;
  old_result := public.assistant_search_inventory_v8(q,null,'any','[]','[]','relevance','desc',10,'all_matches',null);
  new_result := public.assistant_search_inventory_v9(q,null,'any','[]','[]','relevance','desc',10,'all_matches',null);
  reset role;
  old_ids := array(select item->>'entityId' from jsonb_array_elements(old_result->'items') item);
  new_ids := array(select item->>'entityId' from jsonb_array_elements(new_result->'items') item);
  return ok(old_ids <@ new_ids
            and cardinality(new_ids)=(select count(distinct id) from unnest(new_ids) id)
            and coalesce((new_result#>>'{items,0,matchedCount}')::int,0)
              >= coalesce((old_result#>>'{items,0,matchedCount}')::int,0),
            format('«%s» conserva las filas de v8 (%s) en v9 (%s)', q, cardinality(old_ids), cardinality(new_ids)));
end;
$$;

-- Una sentencia para el barrido completo, no un viaje por palabra.
set local statement_timeout = '5min';
select pg_temp.keeps_hits(term) from vocabulary order by term;
select * from finish();
rollback;
