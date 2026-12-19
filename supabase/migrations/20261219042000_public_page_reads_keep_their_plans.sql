-- R-132 · Lo que la tienda pide en cada visita guarda su plan (2026-12-19).
--
-- PostgreSQL 17 no guarda el plan de una función `language sql` que no puede embeber (la que lleva
-- `SET` o es `security definer`): lo arma en la primera llamada de cada consulta y lo olvida al
-- terminar (https://www.postgresql.org/message-id/E1u02Tn-002Kp0-0Q@gemulon.postgresql.org; la
-- versión 18 sí lo guarda). La ficha, su ficha técnica, seis de sus ayudantes y las tres de las
-- ofertas de lo agotado se planificaban enteras en cada visita. La misma consulta en
-- `language plpgsql` guarda el plan por conexión. Los cuerpos no cambian, salvo tres cosas:
--
-- - **Lo que va con un neumático o una cámara se lee junto:** la ficha pedía un listado por cada
--   uno. Sin nada que vaya con él, no se pide.
-- - **Los ajustes del sitio se leen una vez** en las ofertas: `policy` se embebía y se leía una vez
--   por producto.
-- - **`brand_rows` sale en orden de id.** No tenía orden: dependía del plan. La tienda la vuelve un
--   mapa por id.
--
-- Medido en producción sin `explain`, con `20261219040000` y `20261219041000`: la ficha 34,6 → 13,4
-- ms; la ficha técnica 11,8 → 7,8; las ofertas de 13 productos 6,0 → 0,9. La ficha entera de los
-- 1.889 productos, sus ofertas y las 404 retiradas salen idénticas, salvo el orden de las marcas.
-- Lo que queda de la ficha técnica es su validación, campo por campo.
-- Pruebas: `public_storefront_page_reads.sql`, `customer_quote_sold_out_offer.sql`,
-- `catalog_on_order_listings.sql` y `public_reads_keep_their_plans.sql`.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219042000_public_page_reads_keep_their_plans.sql

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.spec_payload_display_internal_v1(jsonb)', 'a2d6612142b40864414ffa136b979360'),
      ('public.spec_product_scope_payload_internal_v1(uuid,text)', '64d974955e3d8e57fd4a35ae6c124fae'),
      ('public.spec_coherence_fields_internal_v1(uuid)', '787345ab31dd0615276535607e5e52f8'),
      ('public.spec_coherence_pairs_internal_v1(jsonb,jsonb)', '09ac1bf9389a915c49ca0115cf354d9a'),
      ('public.spec_option_display_internal_v1(uuid,text,uuid)', '51df6c1db5895e65b49fe77dc4f68be3'),
      ('public.spec_template_resolution_internal_v1(uuid,uuid,uuid)', '0537d24b480a455a85899c7bdf745fe1'),
      ('public.get_public_product_technical_specs(uuid,uuid)', '991ad98c0dbf9e9f2c7149ff35fe53db'),
      ('public.product_on_order_offer_internal_v1(uuid,uuid[])', '2e96feec48ef3e8dfb386c6c350be463'),
      ('public.customer_quote_sold_out_modes_internal(uuid,uuid[])', '9212a9de22dacd38058a59346170109d'),
      ('public.get_public_sold_out_offers_v1(uuid,uuid[])', 'bf4e40ce2dfb2345884cd9bacc8a717e'),
      ('public.get_public_product_page_v2(uuid,text,uuid,boolean)', 'fff3af07a751ed00281ba728a48b7226')
    ) expected(fn, body)
   where (select md5(p.prosrc) from pg_proc p where p.oid = expected.fn::regprocedure)
         is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

-- Lo que responden hoy, para comparar al final con los datos reales.
create temp table page_before on commit drop as
  with sample as (
    (select p.tenant_id, p.id, p.sku from public.products p
      where p.is_active and p.is_published and p.show_on_website
      order by p.id limit 60)
    union all
    -- Neumáticos y cámaras: los que tienen algo que va con ellos.
    (select distinct on (p.id) p.tenant_id, p.id, p.sku
       from public.products p
       join public.spec_facts f on f.tenant_id = p.tenant_id and f.subject_type = 'product' and f.subject_id = p.id
       join public.spec_definitions d on d.id = f.spec_definition_id and d.key in ('tube_fit_rows', 'tire_width_mm')
      where p.is_active and p.is_published and p.show_on_website
      order by p.id desc limit 20)
  )
  select sample.tenant_id, sample.id,
         public.get_public_product_page_v2(p_tenant_id := sample.tenant_id, p_product_id := sample.id, p_group_models := true) as page,
         public.get_public_sold_out_offers_v1(sample.tenant_id, array[sample.id]) as offers
    from sample;

CREATE OR REPLACE FUNCTION public.spec_payload_display_internal_v1(p_values jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
  select coalesce(jsonb_object_agg(d.key,
    case d.data_type when 'number' then e.value->'number'
      when 'boolean' then e.value->'boolean'
      when 'single_select' then to_jsonb((select v.label from public.spec_definition_values v
        where v.spec_definition_id = d.id and v.id::text = e.value->'value_ids'->>0))
      when 'multi_select' then coalesce((select jsonb_agg(v.label order by a.ordinality)
        from jsonb_array_elements_text(e.value->'value_ids') with ordinality a(id, ordinality)
        join public.spec_definition_values v on v.id::text = a.id and v.spec_definition_id = d.id), '[]'::jsonb)
      when 'json' then case when d.validation_rules ? 'rows_schema' then e.value->'rows' else e.value->'text' end
      else e.value->'text' end), '{}'::jsonb)
  from jsonb_each(p_values) e join public.spec_definitions d on d.id::text = e.key
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.spec_product_scope_payload_internal_v1(p_product_id uuid, p_scope text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
  select coalesce(jsonb_object_agg(f.spec_definition_id::text,
    case d.data_type when 'number' then jsonb_build_object('number',f.value_number)
      when 'boolean' then jsonb_build_object('boolean',f.value_boolean)
      when 'single_select' then jsonb_build_object('value_ids',coalesce(v.ids,'[]'::jsonb))
      when 'multi_select' then jsonb_build_object('value_ids',coalesce(v.ids,'[]'::jsonb))
      when 'json' then case when d.validation_rules ? 'rows_schema' then jsonb_build_object('rows',f.value_json) else jsonb_build_object('text',f.value_text) end
      else jsonb_build_object('text',f.value_text) end), '{}'::jsonb)
  from public.spec_facts f join public.spec_definitions d on d.id = f.spec_definition_id
  left join lateral (select jsonb_agg(fv.value_id order by fv.position) ids
    from public.spec_fact_values fv where fv.fact_id = f.id) v on true
  where f.subject_type = 'product' and f.subject_id = p_product_id
    and f.subject_scope is not distinct from p_scope
    and f.tenant_id=(select tenant_id from public.products where id=p_product_id)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.spec_coherence_fields_internal_v1(p_template_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
 select coalesce(jsonb_object_agg(d.key,jsonb_build_object('data_type',d.data_type,'unit',d.unit,
   'schema',d.validation_rules->'rows_schema','validation_rules',d.validation_rules)),'{}')
 from public.spec_template_fields f join public.spec_definitions d on d.id=f.spec_definition_id
 join public.spec_templates t on t.id=f.template_id
 where f.template_id=p_template_id and coalesce(t.form_contract->'roles'->>d.key,'primary')<>'legacy'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.spec_coherence_pairs_internal_v1(p_contract jsonb, p_fields jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
 -- A single evaluator owns legacy and declared pairs; existing metadata is not rewritten.
 select coalesce(jsonb_agg(pair order by position),'[]') from (
   select pair,min(position) position from (
     select pair,position from jsonb_array_elements(coalesce(p_contract->'scalar_ordered_pairs','[]')) with ordinality x(pair,position)
     union all select pair,100000+position from jsonb_array_elements(
       '[["smallest_cog_teeth","largest_cog_teeth"],["tube_width_min_mm","tube_width_max_mm"],["tube_width_min_in","tube_width_max_in"],["bearing_inner_diameter_mm","bearing_outer_diameter_mm"]]'::jsonb)
       with ordinality x(pair,position)
     where p_fields->(pair->>0)->>'data_type'='number' and p_fields->(pair->>1)->>'data_type'='number'
       and (p_fields->(pair->>0)->'unit') is not distinct from (p_fields->(pair->>1)->'unit')
       and not exists(select 1 from jsonb_array_elements(coalesce(p_contract->'scalar_ordered_pairs','[]')) declared
         where declared->0=pair->0 and declared->1=pair->1)
   ) candidates group by pair
 ) unique_pairs
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.spec_option_display_internal_v1(p_definition_id uuid, p_label text, p_tenant_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
  select coalesce((
    select v.display_label
      from public.spec_definition_values v
     where v.spec_definition_id = p_definition_id
       and v.label = p_label
       and (v.tenant_id is null or v.tenant_id = p_tenant_id)
       and v.display_label is not null
     order by v.tenant_id nulls last
     limit 1), p_label)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.spec_template_resolution_internal_v1(p_tenant_id uuid, p_category_id uuid, p_explicit_template_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  return (
 select t.id from public.spec_templates t
 where t.is_active and (t.tenant_id is null or t.tenant_id=p_tenant_id)
   and t.id=case when p_explicit_template_id is not null then p_explicit_template_id
     else (select m.template_id from public.category_tech_mappings m
       where m.tenant_id=p_tenant_id and m.category_id=p_category_id and m.status='active') end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_product_technical_specs(p_tenant_id uuid, p_product_id uuid)
 RETURNS TABLE(section_key text, section_sort_order integer, field_sort_order integer, spec_key text, spec_label text, display_value text, unit text, data_type text, spec_hint text, highlight_rank integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
begin
  return query
  with visible as (
    select p.id,p.brand,p.model,p.manufacturer_sku,p.spec_reference_id,t.id template_id,t.form_contract
    from public.products p
    join public.product_spec_bindings_internal_v1 b on b.product_id=p.id
    join public.spec_templates t on t.id=b.template_id and t.is_active and (t.tenant_id is null or t.tenant_id=p.tenant_id)
    where p.id=p_product_id and p.tenant_id=p_tenant_id and coalesce(p.is_active,true)
      and coalesce(p.is_published,false) and coalesce(p.show_on_website,false)
  ), facts as materialized (
    select p.*,public.spec_active_product_values_internal_v1(p.id,p.template_id) vals from visible p
  ), assessed as materialized (select p.*,public.spec_validate_draft_internal_v1(p.template_id,p.vals,p.spec_reference_id,p.brand,p.model,p.manufacturer_sku) issues from facts p
  ), fields as (
    select f.section_key,f.sort_order,d.id definition_id,d.key,
      coalesce(nullif(btrim(f.store_label),''),nullif(btrim(d.store_label),''),p.form_contract->'labels'->>d.key,d.label) label,
      nullif(btrim(d.store_hint),'') hint,f.store_highlight,d.store_view,
      d.unit,d.data_type,d.validation_rules,p.form_contract,p.vals,p.vals->d.key val,min(f.sort_order) over(partition by f.section_key) section_order
    from assessed p join public.spec_template_fields f on f.template_id=p.template_id
    join public.spec_definitions d on d.id=f.spec_definition_id and d.is_customer_visible
    where coalesce(p.form_contract->'roles'->>d.key,'primary') <> 'legacy'
      and public.spec_rule_known_internal_v1(p.vals->d.key)
      -- El origen de un dato no decide si se publica (dueño, 2026-10-01): una
      -- deducción se muestra como cualquier otro dato y la mano la corrige.
      and not exists(select 1 from jsonb_array_elements(p.issues) i where coalesce((i->>'blocking')::boolean,true) and i->>'field' in ('',d.key))
  ), shown as (
    select f.*,case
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
  order by s.section_order,s.sort_order,s.label;
end;
$function$;

CREATE OR REPLACE FUNCTION public.product_on_order_offer_internal_v1(p_tenant_id uuid, p_product_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS TABLE(product_id uuid, supplier_id uuid, lead_days_min smallint, lead_days_max smallint, max_quantity integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
begin
  return query
  with terms as (
    select t.product_id,
           t.supplier_id,
           t.lead_days_min,
           t.lead_days_max,
           coalesce(p.website_price, p.price, 0) as price,
           nullif(btrim(coalesce(p.supplier_code, '')), '') as supplier_code,
           array_remove(array[
             nullif(btrim(coalesce(p.barcode, '')), ''),
             nullif(btrim(coalesce(p.supplier_code, '')), ''),
             nullif(btrim(coalesce(p.sku, '')), '')
           ], null) as codes
      from public.product_on_order_terms t
      join public.products p
        on p.id = t.product_id
       and p.tenant_id = t.tenant_id
     where t.tenant_id = p_tenant_id
       and t.is_active
       and t.supplier_id is not null
       and (p_product_ids is null or t.product_id = any (p_product_ids))
  ), sized as (
    select terms.*,
           feed.id as feed_id,
           feed.last_ok_at,
           feed.max_source_age_hours,
           feed.source_written_at,
           item.stock as supplier_stock,
           coalesce(pending.quantity, 0) as pending,
           case
             when terms.price <= 50000 then 5
             when terms.price <= 200000 then 3
             else 2
           end as per_order,
           -- Lo que se le deja al proveedor (20261124230000): 5 en lo de hasta
           -- $200.000, que otros talleres le compran todos los días; 1 en lo
           -- caro (horquillas, ruedas), que el distribuidor tiene de a 1 a 8
           -- y se vende de a una.
           -- Un proveedor que corta su stock en un tope («10 o más») lleva su
           -- propia reserva: 5 de 10 no es la mitad de lo que tiene
           -- (20261214220000).
           coalesce(
             feed.reserve_units,
             case
               when terms.price <= 200000 then 5
               else 1
             end
           )::integer as reserve
      from terms
      left join lateral (
        select f.id, f.last_ok_at, f.reserve_units, f.max_source_age_hours,
               f.source_written_at
          from public.supplier_catalog_feeds f
         where f.tenant_id = p_tenant_id
           and f.supplier_id = terms.supplier_id
           and f.enabled
         order by f.last_ok_at desc nulls last
         limit 1
      ) feed on true
      left join lateral (
        -- El producto en la lectura del proveedor: por su código del
        -- proveedor y, si no, por un código de barras (los del local llevan
        -- el código de barras en el SKU o en el código del proveedor).
        select fi.stock
          from public.supplier_catalog_feed_items fi
         where fi.tenant_id = p_tenant_id
           and fi.supplier_id = terms.supplier_id
           and fi.feed_id = feed.id
           and fi.is_listed
           and (
             fi.supplier_sku = terms.supplier_code
             or (fi.barcode = any (terms.codes) and fi.barcode not in ('', '0'))
           )
         order by (fi.supplier_sku = terms.supplier_code) desc nulls last,
                  fi.stock desc
         limit 1
      ) item on feed.id is not null
      left join lateral (
        -- Lo vendido que todavía no llega: la lectura del proveedor recién lo
        -- descuenta cuando se le compra. Mientras el pedido al proveedor no
        -- sale cuenta siempre; enviado, 2 días más; sin pedido todavía (un
        -- pago que no llega), 2 días desde la venta (20261122010000).
        select sum(i.quantity)::integer as quantity
          from public.online_order_items i
          join public.online_orders o
            on o.id = i.order_id
           and o.tenant_id = i.tenant_id
          left join public.customer_quote_purchase_orders po
            on po.online_order_id = o.id
           and po.tenant_id = o.tenant_id
           and po.supplier_id = i.on_order_supplier_id
          left join public.purchase_invoices pi
            on pi.id = po.purchase_invoice_id
           and pi.tenant_id = po.tenant_id
         where i.tenant_id = p_tenant_id
           and i.product_id = terms.product_id
           and i.fulfillment = 'on_order'
           and i.arrived_at is null
           and o.status <> 'cancelled'
           and case
                 when pi.id is null then o.created_at > clock_timestamp() - interval '2 days'
                 when pi.status = 'draft' then true
                 when pi.status = 'cancelled' then false
                 else coalesce(pi.sent_date, pi.updated_at) > clock_timestamp() - interval '2 days'
               end
      ) pending on true
  )
  select sized.product_id,
         sized.supplier_id,
         sized.lead_days_min,
         sized.lead_days_max,
         (case
            when sized.feed_id is null then sized.per_order
            else least(sized.per_order, sized.supplier_stock - sized.reserve - sized.pending)
          end)::integer as max_quantity
    from sized
   where sized.feed_id is null
      or (
        sized.last_ok_at > clock_timestamp() - interval '3 hours'
        -- El archivo que dice su hora también vence (20261214220000).
        and (
          sized.max_source_age_hours is null
          or sized.source_written_at
               > clock_timestamp() - make_interval(hours => sized.max_source_age_hours)
        )
        and sized.supplier_stock is not null
        and sized.supplier_stock - sized.reserve - sized.pending >= 1
      );
end;
$function$;

CREATE OR REPLACE FUNCTION public.customer_quote_sold_out_modes_internal(p_tenant_id uuid, p_product_ids uuid[])
 RETURNS TABLE(product_id uuid, mode text, lead_days_min smallint, lead_days_max smallint, max_quantity integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
begin
  return query
  with ids as (
    select distinct id
      from unnest(coalesce(p_product_ids, array[]::uuid[])) id
     where id is not null
  ), offer as (
    select o.*
      from public.product_on_order_offer_internal_v1(
             p_tenant_id,
             (select coalesce(array_agg(ids.id), array[]::uuid[]) from ids)
           ) o
  )
  select ids.id,
         case
           when offer.product_id is not null then 'on_order'
           when t.quote_when_sold_out = false then 'none'
           -- «Se vende a pedido» que hoy no se puede vender así (el proveedor
           -- no lo tiene o no hay lectura fresca): se cotiza.
           when t.is_active then 'quote'
           when t.quote_when_sold_out then 'quote'
           when p.brand_id is not null and exists (
             select 1 from public.customer_quote_sold_out_brands b
              where b.tenant_id = p_tenant_id and b.brand_id = p.brand_id
           ) then 'quote'
           else 'none'
         end,
         offer.lead_days_min,
         offer.lead_days_max,
         offer.max_quantity
    from ids
    left join public.products p
      on p.id = ids.id
     and p.tenant_id = p_tenant_id
    left join public.product_on_order_terms t
      on t.product_id = ids.id
     and t.tenant_id = p_tenant_id
    left join offer
      on offer.product_id = ids.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_sold_out_offers_v1(p_tenant_id uuid, p_product_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
  with policy as materialized (
    select public.catalog_web_policy_v1(p_tenant_id) as v
  ), goods as (
    select p.id
      from public.products p
      cross join policy
     where p.tenant_id = p_tenant_id
       and p.id = any ((coalesce(p_product_ids, array[]::uuid[]))[1:200])
       and coalesce(p.product_type, 'product') <> 'service'
       and public.catalog_product_web_block_v1(p, policy.v) is null
  ), modes as (
    select m.*
      from public.customer_quote_sold_out_modes_internal(
             p_tenant_id,
             (select coalesce(array_agg(goods.id), array[]::uuid[]) from goods)
           ) m
  )
  select coalesce(jsonb_object_agg(m.product_id::text,
    case when m.mode = 'on_order'
      then jsonb_build_object(
             'mode', 'on_order',
             'leadDaysMin', m.lead_days_min,
             'leadDaysMax', m.lead_days_max,
             -- Cuánto se puede comprar con plazo en una compra
             -- (20261120210000).
             'maxQuantity', m.max_quantity)
      else jsonb_build_object('mode', m.mode)
    end), '{}'::jsonb)
    from modes m
   where m.mode <> 'none'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_product_page_v2(p_tenant_id uuid, p_sku text DEFAULT NULL::text, p_product_id uuid DEFAULT NULL::uuid, p_group_models boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
  with base as (
    select to_jsonb(product) - 'cost' - 'total_count' as row,
           product.id,
           product.category_id,
           product.brand_id
      from public.get_public_products(
             p_tenant_id := p_tenant_id,
             p_product_ids := case
               when p_product_id is not null then array[p_product_id]
             end,
             p_sku := case when p_product_id is null then p_sku end,
             p_only_in_stock := false,
             p_limit := 1
           ) product
     -- Without a SKU or an id the listing would return any product.
     where p_product_id is not null or nullif(btrim(p_sku), '') is not null
     limit 1
  ),
  picked as (
    -- 20261121020000: what replaces it, then what goes with it
    -- (get_public_related_v2), instead of the category's first 48 in stock.
    select pick.product_id, pick.place
      from base
      cross join lateral public.get_public_related_v2(p_tenant_id, base.id, 9) pick
  ),
  related as (
    select to_jsonb(item) - 'cost' - 'total_count' as row,
           item.id,
           item.brand_id,
           picked.place as position
      from picked
      join public.get_public_products(
             p_tenant_id := p_tenant_id,
             -- With the page's own id the list is never empty (an empty
             -- list would read the whole catalog).
             p_product_ids := array(select picked.product_id from picked)
                              || array(select base.id from base),
             p_only_in_stock := false,
             p_limit := 25
           ) item on item.id = picked.product_id
  ),
  pool_models as (
    -- 20261120230000: con p_group_models, el modelo de cada relacionado para
    -- su tarjeta. Sin el parámetro no se lee nada y no hay modelos.
    select found.product_id, found.model_id, found.model_name,
           found.variant_count, found.axes, found.price_min, found.price_max
      from public.get_public_product_models_v1(
             p_tenant_id,
             case when coalesce(p_group_models, false) then
               array(select related.id from related) || array(select base.id from base)
             else '{}'::uuid[] end
           ) found
  ),
  fit_picks as materialized (
    select fit.kind, fit.product_id, fit.fit_position
      from base
      cross join lateral public.get_public_product_fits_v1(
             p_tenant_id, base.id, 6) fit
  ),
  fits as (
    -- What goes with the product: the tubes that fit a tyre, the tyres a
    -- tube fits (20261024020000), cheapest first. Read together, and only
    -- when there are some (R-132): it asked the listing once for each.
    select to_jsonb(item) - 'cost' - 'total_count' as row,
           item.id,
           item.brand_id,
           fit_picks.kind,
           fit_picks.fit_position as position
      from (
        select array_agg(fit_picks.product_id) as ids
          from fit_picks
        having count(*) > 0
      ) asked
      cross join lateral public.get_public_products(
             p_tenant_id := p_tenant_id,
             p_product_ids := asked.ids,
             p_only_in_stock := true,
             p_limit := 24
           ) item
      join fit_picks on fit_picks.product_id = item.id
  ),
  website as (
    select p.id, to_jsonb(fields) as fields
      from public.products p
      cross join lateral (
        select p.is_set, p.set_type, p.parent_set_id, p.component_label,
               p.component_position, p.website_name, p.website_price,
               p.website_price_mode, p.website_description, p.website_seo_title,
               p.website_seo_description, p.website_search_terms,
               p.website_merchant_title, p.website_merchant_description,
               p.website_merchant_brand, p.website_merchant_gtin,
               p.website_merchant_mpn, p.website_google_product_category,
               p.website_image_url, p.website_image_url_optimized,
               p.website_image_urls, p.price_currency
      ) fields
     where p.tenant_id = p_tenant_id
       and p.id in (
         select id from base
         union all select id from related
         union all select id from fits
       )
  )
  select jsonb_build_object(
    'product', base.row || coalesce(
      (select website.fields from website where website.id = base.id),
      '{}'::jsonb),
    -- Raw rows of this store's or global brands: the client decides with
    -- canonicalPublicProductBrandNames, the rule the Flutter store applies.
    'brand_rows', coalesce((
      select jsonb_agg(to_jsonb(brand) order by brand.id)
        from (
          select b.id, b.name, b.tenant_id, b.is_active
            from public.product_brands b
           where b.is_active
             and (b.tenant_id = p_tenant_id or b.tenant_id is null)
             and b.id in (
               select base.brand_id
               union
               select related.brand_id from related
               union
               select fits.brand_id from fits
             )
        ) brand
    ), '[]'::jsonb),
    'specs', coalesce((
      select jsonb_agg(to_jsonb(spec))
        from public.get_public_product_technical_specs(p_tenant_id, base.id) spec
    ), '[]'::jsonb),
    'related', coalesce((
      select jsonb_agg(
               related.row
                 || coalesce(website.fields, '{}'::jsonb)
                 -- Con p_group_models, el modelo del relacionado para su
                 -- tarjeta («2 colores · 3 tallas», «Desde $X»).
                 || coalesce((
                      select jsonb_build_object(
                               'model_id', model.model_id,
                               'model_name', model.model_name,
                               'model_summary', jsonb_build_object(
                                 'variants', model.variant_count,
                                 'axes', model.axes,
                                 'priceMin', model.price_min,
                                 'priceMax', model.price_max))
                        from pool_models model
                       where model.product_id = related.id), '{}'::jsonb)
               order by related.position)
        from related
        left join website on website.id = related.id
    ), '[]'::jsonb),
    'fits', coalesce((
      select jsonb_build_object(
               'kind', min(fits.kind),
               'items', jsonb_agg(
                 fits.row || coalesce(website.fields, '{}'::jsonb)
                 order by fits.position))
        from fits
        left join website on website.id = fits.id
    ), '{}'::jsonb)
  )
  -- El modelo de la ficha con sus variantes, sólo si la tienda lo pide.
  || case
       when coalesce(p_group_models, false) then jsonb_build_object(
         'model', public.get_public_product_model_v1(p_tenant_id, base.id))
       else '{}'::jsonb
     end
    from base
  );
end;
$function$;

-- La muestra responde lo mismo. Las marcas se comparan sin su orden, que antes no tenían.
do $check$
declare
  v_different integer;
  function_rows constant text := 'brand_rows';
begin
  select count(*) into v_different
    from page_before b
    cross join lateral (
      select public.get_public_product_page_v2(p_tenant_id := b.tenant_id, p_product_id := b.id, p_group_models := true) as page,
             public.get_public_sold_out_offers_v1(b.tenant_id, array[b.id]) as offers
    ) now_
   where (b.page - function_rows) is distinct from (now_.page - function_rows)
      or (select jsonb_agg(e order by e ->> 'id') from jsonb_array_elements(b.page -> function_rows) e)
         is distinct from
         (select jsonb_agg(e order by e ->> 'id') from jsonb_array_elements(now_.page -> function_rows) e)
      or b.offers is distinct from now_.offers;
  if v_different > 0 then
    raise exception 'R-132: % product pages changed', v_different;
  end if;
end;
$check$;

commit;
