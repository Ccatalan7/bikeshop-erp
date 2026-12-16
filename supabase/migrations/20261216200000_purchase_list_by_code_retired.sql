-- La lista de compras por código se retira (2026-12-16).
--
-- `smart_purchase_list` se llenaba sola cada vez que un producto llegaba a su
-- mínimo: 505 pendientes ese día, con cantidades que nadie pidió, y la última
-- anotada por una persona era de febrero. La reemplaza «Lo que no puede faltar»
-- (20261216190000), que mira por necesidad y no por código.
--
-- Lo que costaba: en cada venta, por cada producto bajo su mínimo, un
-- disparador recorría las líneas de todas las compras del taller y las de todas
-- las ventas del mes.
--
-- * Se van los disparadores que la llenaban, los que avisaban sus cambios a la
--   app y las funciones que sólo servían para eso.
-- * La tabla queda, con su historia: unir productos y armar juegos todavía sacan
--   de ahí lo que corresponde.
-- * Ningún stock se mueve distinto: `auto_add_low_stock_to_purchase_list` corría
--   después de guardar, así que su copia de `stock_quantity` a `inventory_qty`
--   nunca tuvo efecto; de eso se encarga `trg_sync_inventory_columns`.

begin;

set local lock_timeout = '5s';

drop trigger if exists trg_auto_add_low_stock on public.products;
drop trigger if exists trg_refresh_parent_set_purchase_list on public.products;
drop trigger if exists trg_refresh_purchase_list_after_set_map_change on public.product_set_components;
drop trigger if exists trg_update_purchase_list_on_status_change on public.purchase_invoices;
drop trigger if exists trg_product_on_order_terms_purchase_list on public.product_on_order_terms;

drop trigger if exists table_changes_broadcast_insert on public.smart_purchase_list;
drop trigger if exists table_changes_broadcast_update on public.smart_purchase_list;
drop trigger if exists table_changes_broadcast_delete on public.smart_purchase_list;

-- Convertir un producto en juego refrescaba la lista en una línea: el resto de
-- su cuerpo queda igual.
do $convert$
declare
  v_function regprocedure := 'private.convert_product_to_set_internal_v1(uuid,uuid,uuid,text,uuid,text,jsonb,timestamp with time zone,text)'::regprocedure;
  v_line text := E'  perform public.refresh_product_set_purchase_list(p_tenant_id, v_set_id);\n';
  v_body text := pg_get_functiondef(v_function);
begin
  if (length(v_body) - length(replace(v_body, v_line, ''))) / length(v_line) <> 1 then
    raise exception 'convert_product_to_set_internal_v1 no es la que se revisó';
  end if;
  execute replace(v_body, v_line, '');
end;
$convert$;

drop function if exists public.auto_add_low_stock_to_purchase_list();
drop function if exists public.auto_update_purchase_list_on_invoice_status();
drop function if exists public.purchase_list_drop_on_order_only_internal_v1();
drop function if exists public.purchase_list_on_order_only_internal_v1(uuid, uuid);
drop function if exists public.refresh_parent_set_after_component_change();
drop function if exists public.refresh_purchase_list_after_set_map_change();
drop function if exists public.refresh_product_set_purchase_list(uuid, uuid);
drop function if exists public.backfill_stock_at_receipt_for_received_items();

comment on table public.smart_purchase_list is
  'Historia de la lista de compras por código, retirada el 2026-12-16 (20261216200000). Nada la llena. La reemplaza stock_needs (20261216190000).';

commit;
