-- La ficha de un producto que otra persona guardó antes se rechaza una vez
-- (2026-12-15).
--
-- El rechazo salía con 40001, que PostgREST 14 toma por un choque pasajero y
-- reintenta sin tope: la app recibía un corte y no el aviso, y la base seguía
-- dando vueltas (docs/development/AGENT_DATABASE_CONTRACT.md, 2026-09-28).
-- Con la guía de tallas (20261215201743) pasa más: guardarla desde una
-- variante mueve la ficha de todas las de esa talla, y otra de ellas puede
-- estar abierta en otra pestaña. Ahora es PT409: la app recibe al tiro «La
-- ficha cambió desde que la abriste. Recarga antes de guardar.»
--
-- Los dos cuerpos son los vivos, con el código cambiado en sus tres rechazos.

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.spec_save_product_with_specs_internal_v2(p_product jsonb, p_is_new boolean, p_template_id uuid, p_contract_version integer, p_values jsonb, p_expected_revision bigint, p_reference_id text, p_operation_key text, p_expected_updated_at timestamp with time zone, p_components jsonb, p_member_profiles jsonb, p_protocol integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare v_tenant uuid := public.user_tenant_id(); v_id uuid; v_product public.products%rowtype;
  v_receipt public.product_spec_save_receipts%rowtype; v_hash text; v_patch jsonb;
  v_keys text[]; v_columns text; v_select text; v_assign text; v_result jsonb; v_set jsonb;
  v_template public.spec_templates%rowtype;
  v_allow text[] := array[
    'name','sku','description','website_description','category_id','supplier_id','supplier_reference','supplier_code',
    'brand_id','brand','model','manufacturer','manufacturer_sku','gtin','barcode','hs_code','country_of_origin',
    'color','size','material','dimensions','price','cost','min_stock_level','max_stock_level','image_url',
    'image_url_optimized','image_fingerprint','image_urls','specifications','tags','warranty_months','lifecycle_status',
    'serialized','lot_tracking','expiration_tracking','expiry_days','lead_time_days','reorder_quantity','warehouse_location',
    'price_currency','cost_currency','tax_rate','is_active','is_published','website_name','website_price',
    'website_image_url','website_image_url_optimized','website_image_urls','website_seo_title','website_seo_description',
    'website_search_terms','website_merchant_title','website_merchant_description','website_merchant_brand',
    'website_merchant_gtin','website_merchant_mpn','website_google_product_category','is_google_merchant',
    'is_whatsapp_catalog','whatsapp_catalog_title','whatsapp_catalog_description','whatsapp_catalog_price',
    'show_on_website','purchase_treatment','product_type','is_service','track_stock','embedding','set_type'
  ];
begin
  if v_tenant is null or auth.uid() is null then raise exception 'Authenticated tenant required' using errcode = '42501'; end if;
  if p_protocol not in (1,2) or p_protocol is null
    or (p_protocol=1 and p_member_profiles is not null)
    or (p_protocol=2 and jsonb_typeof(p_member_profiles) is distinct from 'object') then
    raise exception 'Invalid specification save protocol' using errcode='22023';
  end if;
  if p_is_new is null or jsonb_typeof(p_product) is distinct from 'object'
    or jsonb_typeof(p_values) is distinct from 'object' or nullif(btrim(p_operation_key),'') is null
    or length(p_operation_key) > 180 then raise exception 'Invalid specification save command' using errcode = '22023'; end if;
  if p_product ? 'tenant_id' and nullif(p_product->>'tenant_id','')::uuid is distinct from v_tenant then
    raise exception 'Foreign tenant in product command' using errcode = '42501';
  end if;
  if coalesce((p_product->>'inventory_qty')::numeric,0) <> 0 or coalesce((p_product->>'stock_quantity')::numeric,0) <> 0 then
    raise exception 'El stock requiere un ajuste de inventario' using errcode = '23514';
  end if;
  if exists (select 1 from jsonb_object_keys(p_product) k where not (k = any(v_allow || array[
    'id','tenant_id','created_at','updated_at','inventory_qty','stock_quantity','is_set','parent_set_id',
    'component_label','component_position','expected_updated_at']))) then
    raise exception 'Unsupported product patch field' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':product_spec_save:' || p_operation_key,0));
  v_hash := md5(jsonb_build_object('product',p_product - array['created_at','updated_at','embedding'],
    'new',p_is_new,'template',p_template_id,'version',p_contract_version,'values',p_values,
    'reference',p_reference_id,'components',p_components)::text);
  -- v1 hashes remain byte-identical so existing retries keep their receipt.
  -- The v2 protocol hashes the entire member command before reading a receipt.
  if p_protocol=2 then
    v_hash:=md5(jsonb_build_object('protocol',2,'root_hash',v_hash,'member_profiles',p_member_profiles)::text);
  end if;
  select * into v_receipt from public.product_spec_save_receipts
    where tenant_id = v_tenant and operation_key = p_operation_key;
  if found then
    if v_receipt.request_hash <> v_hash then raise exception 'Este intento ya se guardó con otros datos. Reabre el producto antes de continuar.' using errcode = '23505'; end if;
    return v_receipt.result || jsonb_build_object('replayed',true);
  end if;
  v_id := coalesce(nullif(p_product->>'id','')::uuid,gen_random_uuid());
  if not p_is_new and nullif(p_product->>'id','') is null then raise exception 'Existing product ID required' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':spec_fact:' || v_id::text,0));
  select * into v_product from public.products where id = v_id and tenant_id = v_tenant for update;
  if p_is_new and exists(select 1 from public.products where id = v_id) then
    raise exception 'Product already exists' using errcode = '23505';
  elsif not p_is_new and v_product.id is null then
    raise exception 'Producto no disponible para este tenant' using errcode = '42501';
  elsif not p_is_new and (v_product.spec_revision is distinct from p_expected_revision
    or v_product.updated_at is distinct from p_expected_updated_at) then
    raise exception 'La ficha cambió desde que la abriste. Recarga antes de guardar.' using errcode = 'PT409';
  end if;
  select t.* into v_template from public.spec_templates t where t.id=public.spec_template_resolution_internal_v1(
    v_tenant,case when p_product ? 'category_id' then nullif(p_product->>'category_id','')::uuid else v_product.category_id end,
    v_product.spec_template_id) for share of t;
  if v_template.id is distinct from p_template_id or (p_template_id is not null
    and v_template.contract_version is distinct from p_contract_version) then
    raise exception 'La plantilla cambió. Recarga la ficha antes de guardar.' using errcode = 'PT409';
  end if;
  if p_template_id is null and (p_values <> '{}'::jsonb or p_reference_id is not null) then
    raise exception 'Una ficha necesita su plantilla' using errcode = '23514';
  end if;
  if nullif(btrim(p_product->>'name'),'') is null or nullif(btrim(p_product->>'sku'),'') is null then
    raise exception 'El producto requiere nombre y SKU' using errcode='23514';
  end if;
  if nullif(p_product->>'category_id','') is not null and not exists(
    select 1 from public.product_categories where id=(p_product->>'category_id')::uuid and tenant_id=v_tenant)
    or nullif(p_product->>'supplier_id','') is not null and not exists(
    select 1 from public.suppliers where id=(p_product->>'supplier_id')::uuid and tenant_id=v_tenant)
    or nullif(p_product->>'brand_id','') is not null and not exists(
    select 1 from public.product_brands where id=(p_product->>'brand_id')::uuid and (tenant_id is null or tenant_id=v_tenant)) then
    raise exception 'Foreign product relation' using errcode='42501';
  end if;
  if p_components is not null then
    v_set := public.save_product_set_aggregate(p_product || jsonb_build_object('id',v_id),p_components,p_operation_key);
  else
    if coalesce((p_product->>'is_set')::boolean,false) or v_product.is_set then
      raise exception 'Un juego debe guardarse con sus componentes' using errcode = '23514';
    end if;
    v_patch := (select coalesce(jsonb_object_agg(k,value),'{}'::jsonb) from jsonb_each(p_product) e(k,value) where k = any(v_allow));
    v_keys := array(select jsonb_object_keys(v_patch) order by 1);
    select string_agg(format('%I',k),','),string_agg(format('r.%I',k),','),string_agg(format('%I = r.%I',k,k),',')
      into v_columns,v_select,v_assign from unnest(v_keys) k;
    if p_is_new then
      execute format('insert into public.products(id,tenant_id,%s) select $2,$3,%s from jsonb_populate_record(null::public.products,$1) r',v_columns,v_select)
        using v_patch,v_id,v_tenant;
    else
      execute format('update public.products p set %s,updated_at = clock_timestamp() from jsonb_populate_record(null::public.products,$1) r where p.id = $2 and p.tenant_id = $3',v_assign)
        using v_patch,v_id,v_tenant;
    end if;
  end if;
  update public.products set spec_reference_id = p_reference_id where id = v_id and tenant_id = v_tenant;
  if p_template_id is not null then
    perform public.spec_write_payload_internal_v2(v_id,p_template_id,p_values,p_reference_id);
  end if;
  if p_protocol=2 then
    perform public.spec_apply_member_profiles_internal_v1(v_id,p_member_profiles);
  end if;
  perform public.spec_validate_product_internal_v1(v_id);
  select jsonb_build_object('product',to_jsonb(p),'revision',p.spec_revision,'replayed',false)
    into v_result from public.products p where p.id = v_id and p.tenant_id = v_tenant;
  if v_set is not null then v_result := v_result || jsonb_build_object('set',v_set || jsonb_build_object('parent',v_result->'product')); end if;
  if p_protocol=2 then
    v_result:=v_result||jsonb_build_object('member_profiles',public.get_product_spec_member_profiles_v1(v_id),
      'editor_context',public.get_product_spec_editor_context_v3(v_id,
        (select category_id from public.products where id=v_id)));
  end if;
  insert into public.product_spec_save_receipts(tenant_id,operation_key,request_hash,result)
    values(v_tenant,p_operation_key,v_hash,v_result);
  return v_result;
end $function$;

CREATE OR REPLACE FUNCTION public.spec_apply_member_profiles_internal_v1(p_product_id uuid, p_command jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare entry jsonb; profile public.product_spec_member_profiles%rowtype; binding jsonb; t public.spec_templates%rowtype;
  tenant uuid:=public.user_tenant_id(); profile_id uuid;
begin
 if jsonb_typeof(p_command) is distinct from 'object' or p_command->'schema_version' is distinct from '1'::jsonb
   or jsonb_typeof(p_command->'upserts') is distinct from 'array'
   or jsonb_typeof(p_command->'archive_ids') is distinct from 'array'
   or exists(select 1 from jsonb_object_keys(p_command) k where k not in ('schema_version','upserts','archive_ids'))
   or jsonb_array_length(p_command->'upserts')>200 or jsonb_array_length(p_command->'archive_ids')>200 then
   raise exception 'Comando de perfiles de componentes inválido' using errcode='22023';
 end if;
 if exists(select 1 from jsonb_array_elements(p_command->'upserts') e group by (e->>'id')::uuid having count(*)>1)
   or exists(select 1 from jsonb_array_elements(p_command->'archive_ids') e group by (e#>>'{}')::uuid having count(*)>1) then
   raise exception 'El comando repite una ficha de componente' using errcode='22023';
 end if;
 for entry in select value from jsonb_array_elements(p_command->'archive_ids') loop
   if jsonb_typeof(entry)<>'string' then raise exception 'Identificador de archivo inválido' using errcode='22023'; end if;
   profile_id:=(entry#>>'{}')::uuid;
   select * into profile from public.product_spec_member_profiles where id=profile_id and tenant_id=tenant
     and product_id=p_product_id for update;
   if not found then raise exception 'Ficha de componente no disponible' using errcode='42501'; end if;
   if profile.archived_at is null then
     update public.product_spec_member_profiles set archived_at=now() where id=profile.id;
   end if;
 end loop;
 for entry in select value from jsonb_array_elements(p_command->'upserts') loop
   if jsonb_typeof(entry) is distinct from 'object' or jsonb_typeof(entry->'values') is distinct from 'object'
     or not(entry ?& array['id','collection_definition_id','member_row_id','template_id','contract_version','values'])
     or exists(select 1 from jsonb_object_keys(entry) k where k not in ('id','collection_definition_id',
       'member_row_id','template_id','contract_version','reference_id','manufacturer_sku','values','binding_action'))
     or (entry ? 'binding_action' and coalesce(entry->>'binding_action','') not in ('identify','rebind')) then
     raise exception 'Ficha de componente inválida' using errcode='22023';
   end if;
   profile_id:=(entry->>'id')::uuid;
   binding:=public.spec_member_binding_internal_v1(p_product_id,(entry->>'collection_definition_id')::uuid,
     entry->>'member_row_id',(entry->>'template_id')::uuid);
   select * into t from public.spec_templates where id=(binding->>'template_id')::uuid for share;
   if t.id is distinct from (entry->>'template_id')::uuid
     or t.contract_version is distinct from (entry->>'contract_version')::integer then
     raise exception 'La ficha del componente cambió. Recarga antes de guardar.' using errcode='PT409';
   end if;
   select * into profile from public.product_spec_member_profiles where id=profile_id for update;
   if found then
     if (profile.tenant_id,profile.product_id) is distinct from (tenant,p_product_id) then
       raise exception 'Ficha de componente no disponible' using errcode='42501';
     end if;
     if profile.archived_at is not null or (profile.collection_definition_id,profile.template_id) is distinct from
       ((entry->>'collection_definition_id')::uuid,t.id) then
       raise exception 'Archiva la ficha anterior y crea una para esta pieza' using errcode='23514';
     end if;
     if (profile.member_identity,profile.manufacturer_sku) is distinct from
       (binding->'identity',nullif(btrim(entry->>'manufacturer_sku'),'')) then
       if entry->>'binding_action' is distinct from 'identify' or profile.member_row_id<>entry->>'member_row_id' then
         raise exception 'Confirma la identificación con su fuente o archiva la ficha anterior' using errcode='23514';
       end if;
       update public.product_spec_member_profiles set member_identity=binding->'identity',identity_sources=binding->'sources',
         manufacturer_sku=nullif(btrim(entry->>'manufacturer_sku'),'') where id=profile.id;
     elsif profile.member_row_id<>entry->>'member_row_id' then
       if entry->>'binding_action' is distinct from 'rebind' then
         raise exception 'Elige explícitamente la fila para volver a vincular esta ficha' using errcode='23514';
       end if;
       update public.product_spec_member_profiles set member_row_id=entry->>'member_row_id' where id=profile.id;
     end if;
     if (profile.reference_id,profile.saved_contract_version) is distinct from (entry->>'reference_id',t.contract_version) then
       update public.product_spec_member_profiles set reference_id=entry->>'reference_id',saved_contract_version=t.contract_version
         where id=profile.id;
     end if;
   else
     insert into public.product_spec_member_profiles(id,tenant_id,product_id,collection_definition_id,member_row_id,
       member_identity,identity_sources,manufacturer_sku,template_id,saved_contract_version,reference_id)
     values(profile_id,tenant,p_product_id,(entry->>'collection_definition_id')::uuid,entry->>'member_row_id',
       binding->'identity',binding->'sources',nullif(btrim(entry->>'manufacturer_sku'),''),t.id,t.contract_version,entry->>'reference_id');
   end if;
   perform public.spec_write_scope_payload_internal_v1(p_product_id,t.id,entry->'values',entry->>'reference_id','member:'||profile_id::text);
 end loop;
end $function$;

revoke all on function public.spec_save_product_with_specs_internal_v2(jsonb, boolean, uuid, integer, jsonb, bigint, text, text, timestamptz, jsonb, jsonb, integer)
  from public, anon, authenticated;
revoke all on function public.spec_apply_member_profiles_internal_v1(uuid, jsonb)
  from public, anon, authenticated;

commit;
