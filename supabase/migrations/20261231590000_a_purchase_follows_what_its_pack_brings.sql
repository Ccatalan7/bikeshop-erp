-- Una compra que se ingresó contando paquetes se corrige entera (R-370).
--
-- En AliExpress un paquete trae «4 pares» o «2 piezas». Si al ingresar la compra el paquete quedó como una
-- unidad, el stock nace corto y cada una cuesta lo del paquete entero. Con la compra ya pagada y recibida
-- eso no se podía corregir: la línea guarda de qué paquete salió (20260812040000), ese origen no se edita, y
-- la base rechaza una línea que no calza con él.
--
-- La corrección usa lo que ya existía para la próxima compra: se guarda una resolución nueva que reemplaza a la
-- anterior, con su motivo. Lo que faltaba es que la compra ya ingresada pudiera seguirla. Nada se borra: la
-- resolución de antes queda reemplazada y dice lo que decía.
--   1. El origen de una compra ingresada sólo puede pasar a la resolución vigente que reemplazó a la suya.
--   2. `private.correct_purchase_pack_v1` lo hace todo o nada: la resolución, la línea y la recepción de las que
--      faltaban, con la fecha en que llegó la caja. Lo pagado no cambia: son más unidades por los mismos pesos.
--      Lo ya vendido a costo de paquete lo devuelve a la bodega el cierre de la madrugada.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231590000_a_purchase_follows_what_its_pack_brings.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

-- 1. Lo que puede cambiar en un origen guardado -----------------------------------------------------------------

create or replace function public.guard_supplier_resolution_evidence_mutation()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_guard text := coalesce(
    current_setting('app.supplier_resolution_write_guard', true),
    ''
  );
  v_expected text := txid_current()::text;
begin
  if tg_table_name = 'supplier_variant_resolution_revisions' then
    if tg_op = 'UPDATE'
       and v_guard = v_expected
       and old.state = 'active'
       and new.state = 'superseded'
       and (to_jsonb(new) - 'state') = (to_jsonb(old) - 'state') then
      return new;
    end if;
  end if;

  if tg_table_name = 'purchase_invoice_source_resolutions' then
    if tg_op = 'UPDATE'
       and v_guard = v_expected
       and old.purchase_invoice_id is null
       and old.bound_at is null
       and new.purchase_invoice_id is not null
       and new.bound_at is not null
       and (to_jsonb(new) - array['purchase_invoice_id', 'bound_at'])
         = (to_jsonb(old) - array['purchase_invoice_id', 'bound_at']) then
      return new;
    end if;
    -- Una compra ingresada sigue la corrección de su resolución: la vigente de esa misma variante, posterior a la
    -- que tenía. Lo que dijo el proveedor (título, paquete, cantidad, pesos) no se toca.
    if tg_op = 'UPDATE'
       and v_guard = v_expected
       and old.purchase_invoice_id is not null
       and (to_jsonb(new) - array['supplier_resolution_revision_id', 'edge_set_hash'])
         = (to_jsonb(old) - array['supplier_resolution_revision_id', 'edge_set_hash'])
       and exists (
         select 1
           from public.supplier_variant_resolution_revisions prior
           join public.supplier_variant_resolution_revisions current_one
             on current_one.tenant_id = prior.tenant_id
            and current_one.supplier_id = prior.supplier_id
            and current_one.listing_id = prior.listing_id
            and current_one.variant_key = prior.variant_key
            and current_one.option_evidence_hash = prior.option_evidence_hash
            and current_one.revision_number > prior.revision_number
          where prior.tenant_id = old.tenant_id
            and prior.id = old.supplier_resolution_revision_id
            and current_one.id = new.supplier_resolution_revision_id
            and current_one.state = 'active'
            and current_one.edge_set_hash = new.edge_set_hash
       ) then
      return new;
    end if;
  end if;

  if tg_table_name = 'purchase_invoice_source_components' then
    -- El producto y sus pesos son los mismos; cambia cuántas trae el paquete, y sólo a lo que dice esa resolución.
    if tg_op = 'UPDATE'
       and v_guard = v_expected
       and (to_jsonb(new) - array['revision_edge_id', 'catalog_units_per_purchase', 'resolved_quantity', 'component_role'])
         = (to_jsonb(old) - array['revision_edge_id', 'catalog_units_per_purchase', 'resolved_quantity', 'component_role'])
       and exists (
         select 1
           from public.purchase_invoice_source_resolutions source
           join public.supplier_variant_resolution_edges edge
             on edge.tenant_id = source.tenant_id
            and edge.revision_id = source.supplier_resolution_revision_id
          where source.tenant_id = new.tenant_id
            and source.id = new.source_resolution_id
            and source.purchase_invoice_id is not null
            and edge.id = new.revision_edge_id
            and edge.edge_ordinal = new.edge_ordinal
            and edge.product_id = new.product_id
            and edge.allocation_ratio = new.allocation_ratio
            and edge.component_role = new.component_role
            and edge.catalog_units_per_purchase = new.catalog_units_per_purchase
            and new.resolved_quantity = source.source_purchase_quantity * edge.catalog_units_per_purchase
       ) then
      return new;
    end if;
  end if;

  raise exception '% rows are append-only evidence', tg_table_name
    using errcode = '55000';
end;
$$;

revoke all on function public.guard_supplier_resolution_evidence_mutation()
  from public, anon, authenticated, service_role;

-- 2. La corrección ----------------------------------------------------------------------------------------------

-- `p_lines`: [{"line_index": 0, "units_per_pack": 4}]. Sólo hacia arriba: si el paquete traía menos, sobra stock y
-- eso se corrige anulando la recepción. Repetirla no hace nada: la línea ya dice lo que trae.
create or replace function private.correct_purchase_pack_v1(
  p_tenant_id uuid, p_actor_id uuid, p_purchase_invoice_id uuid, p_lines jsonb, p_reason text, p_operation_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set lock_timeout to '3s'
as $$
declare
  v_claims text := coalesce(current_setting('request.jwt.claims', true), '');
  v_sub text := coalesce(current_setting('request.jwt.claim.sub', true), '');
  v_reason text := nullif(btrim(p_reason), '');
  v_key text := nullif(btrim(p_operation_key), '');
  v_invoice public.purchase_invoices%rowtype;
  v_items jsonb;
  v_item jsonb;
  v_line record;
  v_line_key text;
  v_source public.purchase_invoice_source_resolutions%rowtype;
  v_component public.purchase_invoice_source_components%rowtype;
  v_latest public.supplier_variant_resolution_revisions%rowtype;
  v_edge public.supplier_variant_resolution_edges%rowtype;
  v_revision_id uuid;
  v_quantity numeric;
  v_box record;
  v_received jsonb := '[]'::jsonb;
  v_told jsonb := '[]'::jsonb;
  v_receipts jsonb := '[]'::jsonb;
begin
  if p_tenant_id is null or p_actor_id is null or p_purchase_invoice_id is null or v_reason is null or v_key is null
     or length(v_reason) > 1000 or length(v_key) > 120
     or p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 100 then
    raise exception 'purchase_pack_invalid' using errcode = '22023';
  end if;
  if not exists (select 1 from public.user_profiles profile
                  where profile.user_id = p_actor_id and profile.tenant_id = p_tenant_id and profile.is_active) then
    raise exception 'purchase_pack_not_allowed' using errcode = '42501';
  end if;

  select * into v_invoice from public.purchase_invoices invoice
   where invoice.id = p_purchase_invoice_id and invoice.tenant_id = p_tenant_id
   for update;
  if not found then
    raise exception 'purchase_pack_not_found' using errcode = 'P0002';
  end if;
  if v_invoice.status not in ('confirmed', 'paid') then
    raise exception 'purchase_pack_not_entered' using errcode = '55000';
  end if;
  v_items := v_invoice.items;

  -- Los comandos de siempre piden una cuenta del taller. Un permiso prestado no firma el cambio.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_actor_id, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_actor_id::text, true);

  for v_line in
    select (asked.value ->> 'line_index')::integer as place, (asked.value ->> 'units_per_pack')::integer as units
      from jsonb_array_elements(p_lines) asked
     order by 1
  loop
    v_item := case when v_line.place >= 0 then v_items -> v_line.place end;
    if v_item is null or v_line.units is null or v_line.units not between 1 and 1000000 then
      raise exception 'purchase_pack_invalid' using errcode = '22023';
    end if;

    select * into v_source from public.purchase_invoice_source_resolutions source
     where source.tenant_id = p_tenant_id and source.purchase_invoice_id = v_invoice.id
       and source.id::text = v_item ->> 'supplier_resolution_application_id'
     for update;
    if not found then
      raise exception 'purchase_pack_unknown' using errcode = '22023';
    end if;
    if (select count(*) from public.purchase_invoice_source_components part
         where part.tenant_id = p_tenant_id and part.source_resolution_id = v_source.id) <> 1 then
      raise exception 'purchase_pack_of_several' using errcode = '22023';
    end if;
    select * into strict v_component from public.purchase_invoice_source_components part
     where part.tenant_id = p_tenant_id and part.source_resolution_id = v_source.id
     for update;
    continue when v_line.units = v_component.catalog_units_per_purchase;
    if v_line.units < v_component.catalog_units_per_purchase then
      raise exception 'purchase_pack_brings_less' using errcode = '22023';
    end if;

    -- La resolución que usará la próxima compra. Si ya la corrigieron igual, sirve la misma.
    select * into strict v_latest from public.supplier_variant_resolution_revisions revision
     where revision.tenant_id = p_tenant_id and revision.supplier_id = v_invoice.supplier_id
       and revision.listing_id = v_source.supplier_listing_id and revision.variant_key = v_source.supplier_variant_key
     order by revision.revision_number desc
     limit 1;
    if v_latest.state = 'active' and (v_latest.resolution_kind = 'composite' or exists (
         select 1 from public.supplier_variant_resolution_edges edge
          where edge.tenant_id = p_tenant_id and edge.revision_id = v_latest.id and edge.product_id <> v_component.product_id)) then
      raise exception 'purchase_pack_is_another_product' using errcode = '55000';
    end if;
    v_revision_id := (
      select edge.revision_id from public.supplier_variant_resolution_edges edge
       where v_latest.state = 'active' and edge.tenant_id = p_tenant_id and edge.revision_id = v_latest.id
         and edge.catalog_units_per_purchase = v_line.units);
    if v_revision_id is null then
      v_revision_id := (public.remember_supplier_variant_resolution(
        p_operation_id => md5(v_key || ':' || v_source.id::text)::uuid,
        p_supplier_id => v_invoice.supplier_id,
        p_item_id => v_source.supplier_listing_id,
        p_product_url => null,
        p_variant_key => v_source.supplier_variant_key,
        p_option_evidence_hash => v_source.option_evidence_hash,
        p_option_pack_count => v_source.raw_pack_count,
        p_option_unit_class => v_source.option_unit_class,
        p_pack_evidence_conflict => v_source.pack_evidence_conflict,
        p_action => 'activate',
        p_resolution_kind => 'homogeneous',
        p_edges => jsonb_build_array(jsonb_build_object(
          'edge_ordinal', v_component.edge_ordinal, 'product_id', v_component.product_id,
          'catalog_units_per_purchase', v_line.units, 'allocation_ratio', v_component.allocation_ratio,
          'component_role', 'homogeneous')),
        p_expected_prior_revision_id => v_latest.id,
        p_correction_reason => v_reason,
        p_decision_source => 'administrative_correction',
        p_decision_evidence => jsonb_build_object(
          'actor_note', v_reason, 'purchase_invoice_id', v_invoice.id, 'source_line_key', v_source.source_line_key,
          'source_purchase_quantity', v_source.source_purchase_quantity,
          'units_before', v_component.catalog_units_per_purchase, 'units_after', v_line.units)
      ) ->> 'id')::uuid;
    end if;
    select * into strict v_edge from public.supplier_variant_resolution_edges edge
     where edge.tenant_id = p_tenant_id and edge.revision_id = v_revision_id and edge.edge_ordinal = v_component.edge_ordinal;

    -- La compra sigue esa resolución.
    v_quantity := v_source.source_purchase_quantity * v_edge.catalog_units_per_purchase;
    perform set_config('app.supplier_resolution_write_guard', txid_current()::text, true);
    update public.purchase_invoice_source_resolutions source
       set supplier_resolution_revision_id = revision.id, edge_set_hash = revision.edge_set_hash
      from public.supplier_variant_resolution_revisions revision
     where source.tenant_id = p_tenant_id and source.id = v_source.id
       and revision.tenant_id = p_tenant_id and revision.id = v_revision_id;
    update public.purchase_invoice_source_components part
       set revision_edge_id = v_edge.id, catalog_units_per_purchase = v_edge.catalog_units_per_purchase,
           resolved_quantity = v_quantity, component_role = v_edge.component_role
     where part.tenant_id = p_tenant_id and part.id = v_component.id;
    perform set_config('app.supplier_resolution_write_guard', '', true);

    -- Lo que ya se recibió de esta línea, caja por caja. La clave es la de `create_purchase_goods_receipt`.
    v_line_key := coalesce(nullif(v_item ->> 'line_id', ''), nullif(v_item ->> 'id', ''),
      md5(v_invoice.id::text || ':' || v_line.place::text || ':' || coalesce(v_item ->> 'product_id', '')));
    if exists (
      select 1 from public.purchase_receipt_lines got join public.purchase_receipts receipt on receipt.id = got.receipt_id
       where got.tenant_id = p_tenant_id and got.purchase_invoice_id = v_invoice.id and got.source_line_key = v_line_key
         and receipt.status = 'posted' and got.accepted_quantity % v_component.catalog_units_per_purchase <> 0) then
      raise exception 'purchase_pack_half_received' using errcode = '55000';
    end if;
    v_received := v_received || coalesce((
      select jsonb_agg(jsonb_build_object('receipt', receipt.id, 'place', v_line.place,
               'units', got.accepted_quantity / v_component.catalog_units_per_purchase * (v_line.units - v_component.catalog_units_per_purchase)))
        from public.purchase_receipt_lines got join public.purchase_receipts receipt on receipt.id = got.receipt_id
       where got.tenant_id = p_tenant_id and got.purchase_invoice_id = v_invoice.id and got.source_line_key = v_line_key
         and receipt.status = 'posted' and got.accepted_quantity > 0), '[]'::jsonb);

    -- Los mismos pesos, repartidos entre las que de verdad venían.
    v_items := jsonb_set(v_items, array[v_line.place::text], v_item || jsonb_build_object(
      'quantity', trim_scale(v_quantity),
      'unit_cost', trim_scale(round((v_item ->> 'quantity')::numeric * (v_item ->> 'unit_cost')::numeric / v_quantity, 10)),
      'catalog_units_per_purchase', v_edge.catalog_units_per_purchase,
      'supplier_resolution_revision_id', v_revision_id,
      'supplier_resolution_component_role', v_edge.component_role));
    v_told := v_told || jsonb_build_object(
      'line_index', v_line.place, 'product_id', v_component.product_id, 'packs', trim_scale(v_source.source_purchase_quantity),
      'units_per_pack_before', v_component.catalog_units_per_purchase, 'units_per_pack', v_edge.catalog_units_per_purchase,
      'quantity_before', trim_scale(v_component.resolved_quantity), 'quantity', trim_scale(v_quantity),
      'revision_id', v_revision_id);
  end loop;

  if v_told <> '[]'::jsonb then
    update public.purchase_invoices invoice set items = v_items
     where invoice.id = v_invoice.id and invoice.tenant_id = p_tenant_id;
  end if;

  -- Cada caja recibe lo suyo, con su fecha: la compra ya está escrita con las unidades que venían.
  for v_box in
    select receipt.receipt_number, receipt.received_at, receipt.location_label, receipt.delivery_reference,
           jsonb_agg(jsonb_build_object('line_index', missing.place, 'accepted_quantity', missing.units) order by missing.place) as lines
      from jsonb_to_recordset(v_received) missing(receipt uuid, place integer, units integer)
      join public.purchase_receipts receipt on receipt.id = missing.receipt and receipt.tenant_id = p_tenant_id
     group by receipt.id
     order by receipt.received_at, receipt.receipt_number
  loop
    v_receipts := v_receipts || jsonb_build_object('completes', v_box.receipt_number, 'receipt',
      public.create_purchase_goods_receipt(v_invoice.id, v_box.lines, v_box.received_at, v_box.delivery_reference,
        v_box.location_label, v_reason, v_key || ':' || v_box.receipt_number) ->> 'receipt_number');
  end loop;

  perform set_config('request.jwt.claims', v_claims, true);
  perform set_config('request.jwt.claim.sub', v_sub, true);
  return jsonb_build_object('purchase_invoice_id', v_invoice.id, 'lines', v_told, 'receipts', v_receipts);
end;
$$;

revoke all on function private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text)
  from public, anon, authenticated, service_role;

comment on function private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text) is
  'Corrige una compra ya ingresada que contó paquetes como unidades: guarda la resolución corregida, sube la cantidad de la línea por los mismos pesos y recibe lo que faltaba con la fecha de su caja. Todo o nada; repetirla no hace nada.';

commit;
