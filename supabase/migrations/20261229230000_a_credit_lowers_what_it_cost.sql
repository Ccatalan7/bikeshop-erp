-- Una nota de crédito de compra baja lo que costó lo comprado (R-237).
--
-- La nota rebajaba la cuenta Inventarios y nadie le avisaba al costo promedio: la bodega seguía
-- valiendo lo de antes y las dos se separaban por el monto de la nota. Se vio con la primera que
-- el sistema registró solo (20261229050000): $271 de una compra de octubre.
--
-- Desde aquí la compra entra a la tarjeta por lo que se pagó de verdad, igual que con su
-- descuento global:
--   * sin unidades (un precio mal cobrado), baja lo que costó cada una;
--   * con unidades que nunca llegaron, las que quedan cuestan lo mismo.
-- Lo ya vendido a costo viejo lo lleva al costo de ventas el cierre de la madrugada, como en
-- cualquier compra que cambia después. Y la comparación documento por documento mira la compra
-- junto con sus notas: es un solo costo.
--
-- Al ensayarlo apareció otra: lo que se igualó al poner en marcha la tarjeta (12-dic) entró al
-- promedio de ese día, y cambia si cambia una compra anterior. Es sólo costo y el cierre no lo
-- tomaba: habría quedado como una diferencia sin explicar.
--
-- Volver atrás: las definiciones de 20261214130000 y rehacer las tarjetas de esos productos.

create or replace function private.purchase_movement_unit_cost_v1(
  p_tenant_id uuid,
  p_movement_id uuid,
  p_movement_type text,
  p_product_id uuid,
  p_document_id uuid
)
returns numeric
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_invoice_id uuid;
  v_line_product_id uuid;
  v_line_index integer;
  v_quantity numeric;
  v_cost numeric;
  v_credit_net numeric;
  v_credit_units numeric;
begin
  if p_movement_type in ('purchase_receipt', 'purchase_receipt_component') then
    select receipt_line.purchase_invoice_id,
           receipt_line.product_id,
           receipt_line.source_line_index,
           invoice_line.quantity,
           coalesce(
             invoice_line.net_amount / nullif(invoice_line.quantity, 0),
             receipt_line.unit_cost
           )
      into v_invoice_id, v_line_product_id, v_line_index, v_quantity, v_cost
      from public.purchase_receipt_line_movements line_movement
      join public.purchase_receipt_lines receipt_line
        on receipt_line.tenant_id = line_movement.tenant_id
       and receipt_line.id = line_movement.receipt_line_id
      left join public.purchase_invoice_lines invoice_line
        on invoice_line.tenant_id = receipt_line.tenant_id
       and invoice_line.purchase_invoice_id = receipt_line.purchase_invoice_id
       and invoice_line.source_line_index = receipt_line.source_line_index
       and invoice_line.product_id = receipt_line.product_id
       and invoice_line.quantity > 0
     where line_movement.tenant_id = p_tenant_id
       and line_movement.stock_movement_id = p_movement_id
     limit 1;
  elsif p_movement_type in (
    'purchase_invoice', 'purchase_invoice_reversal',
    'purchase_invoice_set_component_repair'
  ) then
    v_invoice_id := p_document_id;
    v_line_product_id := p_product_id;
    select sum(line.quantity), sum(line.net_amount) / nullif(sum(line.quantity), 0)
      into v_quantity, v_cost
      from public.purchase_invoice_lines line
     where line.tenant_id = p_tenant_id
       and line.purchase_invoice_id = v_invoice_id
       and line.product_id = p_product_id
       and line.quantity > 0;
    if v_cost is null then
      select line.product_id, sum(line.quantity), sum(line.net_amount) / nullif(sum(line.quantity), 0)
        into v_line_product_id, v_quantity, v_cost
        from public.purchase_invoice_lines line
       where line.tenant_id = p_tenant_id
         and line.purchase_invoice_id = v_invoice_id
         and line.quantity > 0
         and private.product_set_piece_cost_v1(
               p_tenant_id, line.product_id, p_product_id, 1
             ) is not null
       group by line.product_id
       limit 1;
    end if;
  end if;
  if v_cost is null then
    return null;
  end if;

  v_cost := v_cost * private.purchase_invoice_cost_factor_v1(p_tenant_id, v_invoice_id);

  -- Lo que el proveedor acreditó por esa línea. Lo devuelto a mano sale de la bodega con su
  -- propio movimiento (`supplier_return`) y aquí no cuenta.
  select coalesce(sum(credit.net_amount), 0), coalesce(sum(credit.credited_quantity), 0)
    into v_credit_net, v_credit_units
    from public.purchase_credit_note_lines credit
    join public.purchase_credit_notes note
      on note.tenant_id = credit.tenant_id
     and note.id = credit.purchase_credit_note_id
     and note.status = 'posted'
   where credit.tenant_id = p_tenant_id
     and credit.purchase_invoice_id = v_invoice_id
     and credit.disposition = 'financial_only'
     and credit.purchase_treatment = 'inventory'
     and credit.product_id = v_line_product_id
     and (v_line_index is null or credit.source_line_index = v_line_index);
  if v_credit_net > 0 and v_quantity > v_credit_units then
    v_cost := greatest((v_cost * v_quantity - v_credit_net) / (v_quantity - v_credit_units), 0);
  end if;

  if v_line_product_id is distinct from p_product_id then
    v_cost := coalesce(
      private.product_set_piece_cost_v1(p_tenant_id, v_line_product_id, p_product_id, v_cost),
      v_cost
    );
  end if;
  return v_cost;
end;
$$;

-- La tarjeta se rehace cuando la nota entra y cuando se anula, igual que con las líneas de una
-- compra: la misma función, que sólo toca los productos cuyo costo cambió.
create trigger zz_product_cost_ledger_purchase_credit
  after insert on public.purchase_credit_note_lines
  referencing new table as purchase_changed_rows
  for each statement
  execute function private.product_cost_ledger_follow_purchases_v1();
create trigger zz_product_cost_ledger_purchase_credit_void
  after update on public.purchase_credit_notes
  referencing new table as purchase_changed_rows
  for each statement
  execute function private.product_cost_ledger_follow_purchases_v1();

-- La compra y sus notas son un solo costo en la comparación.
do $patch$
declare
  v_def text := pg_get_functiondef('private.inventory_account_gaps_v1(uuid)'::regprocedure);
  pair text[];
begin
  foreach pair slice 1 in array array[
    ['    select coalesce(entry.source_document_type, ''journal_entry'') as document_type,
           coalesce(entry.source_document_id, entry.id) as document_id,',
     '    select case when credit.id is null then coalesce(entry.source_document_type, ''journal_entry'')
                else ''purchase_invoice'' end as document_type,
           coalesce(credit.purchase_invoice_id, entry.source_document_id, entry.id) as document_id,'],
    ['       and entry.tenant_id = line.tenant_id
     where line.tenant_id = p_tenant_id
       and line.account_code = ''1105''',
     '       and entry.tenant_id = line.tenant_id
      left join public.purchase_credit_notes credit
        on entry.source_document_type = ''purchase_credit_note''
       and credit.tenant_id = entry.tenant_id
       and credit.id = entry.source_document_id
     where line.tenant_id = p_tenant_id
       and line.account_code = ''1105'''],
    ['           when compared.document_type in (''cost_change'', ''cost_rounding'') then true',
     '           when compared.document_type in (''cost_change'', ''cost_rounding'') then true
           -- Lo que se igualó al poner en marcha la tarjeta: sus unidades no cambian. Ya resuelto,
           -- sólo se puede mover su costo, cuando cambia el de una compra anterior.
           when compared.document_type = ''inventory_regularization''
                and compared.settled_value <> 0
             then true']]
  loop
    if cardinality(string_to_array(v_def, pair[1])) <> 2 then
      raise exception 'Revisar la comparación de la bodega: %', left(pair[1], 60);
    end if;
    v_def := replace(v_def, pair[1], pair[2]);
  end loop;
  execute v_def;
end
$patch$;

-- Lo que ya estaba resuelto para una nota pasa a su compra.
with moved as (
  delete from public.inventory_cost_settlements settlement
   where settlement.document_type = 'purchase_credit_note'
  returning settlement.*
)
insert into public.inventory_cost_settlements (tenant_id, document_type, document_id, settled_value, journal_entry_id, settled_at)
select moved.tenant_id, 'purchase_invoice', note.purchase_invoice_id, sum(moved.settled_value), null, max(moved.settled_at)
  from moved
  join public.purchase_credit_notes note on note.tenant_id = moved.tenant_id and note.id = moved.document_id
 group by moved.tenant_id, note.purchase_invoice_id
on conflict (tenant_id, document_type, document_id) do update
  set settled_value = inventory_cost_settlements.settled_value + excluded.settled_value;

-- Las que ya estaban: se rehace la tarjeta de sus productos.
do $rebuild$
declare
  v_group record;
begin
  for v_group in
    select credit.tenant_id, array_agg(distinct credit.product_id) as product_ids
      from public.purchase_credit_note_lines credit
      join public.purchase_credit_notes note
        on note.tenant_id = credit.tenant_id and note.id = credit.purchase_credit_note_id and note.status = 'posted'
     where credit.disposition = 'financial_only' and credit.purchase_treatment = 'inventory' and credit.product_id is not null
     group by credit.tenant_id
  loop
    perform private.product_cost_ledger_rebuild_v1(v_group.tenant_id, v_group.product_ids, true);
  end loop;
end
$rebuild$;
