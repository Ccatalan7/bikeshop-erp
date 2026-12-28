-- «Las cámaras te las descuento» no dice cuánto: el monto sale de la compra, y no es cero.
-- `clp_round` de un nulo da cero, y con eso la deuda quedaba sin monto (visto al leer en
-- sombra los chats reales, 2026-12-28, antes de prender la lectura). Y lo que debe un
-- proveedor avisa a la app cuando cambia, como lo demás.

set lock_timeout = '5s';

do $patch$
declare
  source text := pg_get_functiondef('public.supplier_chat_item_internal(public.supplier_chat_reads,jsonb,boolean)'::regprocedure);
  was text := 'v_amount numeric := public.clp_round(public.tax_number_internal(p_item->>''monto''));';
begin
  if source like '%nullif(public.clp_round(public.tax_number_internal(p_item->>''monto'')), 0)%' then return; end if;
  if cardinality(string_to_array(source, was)) <> 2 then raise exception 'Revisar supplier_chat_item_internal'; end if;
  execute replace(source, was, 'v_amount numeric := nullif(public.clp_round(public.tax_number_internal(p_item->>''monto'')), 0);');
end
$patch$;

drop trigger if exists table_changes_broadcast_insert on public.supplier_dues;
create trigger table_changes_broadcast_insert after insert on public.supplier_dues
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.supplier_dues;
create trigger table_changes_broadcast_update after update on public.supplier_dues
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
