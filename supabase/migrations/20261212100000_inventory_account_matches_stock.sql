-- La cuenta Inventarios (1105) queda igual a la bodega (R-73, 2026-12-12).
--
-- Medido el 2026-12-12: 1105 estaba en negativo. El stock inicial (las cargas
-- `initial` de stock_movements, casi todas de noviembre de 2025) nunca entró a
-- la cuenta, mientras las salidas de esos mismos productos sí la descontaban:
-- ventas, pasos a consumible del taller y conteos. Además, en parte de los
-- productos la tarjeta de costo (20261212000000) no terminaba en el stock de
-- su ficha: la ficha cambió alguna vez sin su movimiento, o un movimiento
-- antiguo quedó con el signo cambiado.
--
-- El dueño, 2026-12-12: «no tenemos contador… toda esta weá la hacemos para
-- nosotros nomás, para registros internos… tú decides qué es lo mejor». Lo
-- que se hace, en una sola operación de inventario por taller:
--
--   1. Un movimiento `ledger_reconciliation` por cada producto cuya tarjeta no
--      termina en el stock de su ficha. Lleva la tarjeta del stock que dice su
--      historia al de la ficha, sin tocar la ficha, y la tarjeta lo valoriza
--      a su costo promedio. Manda la ficha porque es el stock con el que el
--      taller vende y cuenta.
--   2. Un asiento de apertura (`opening_balance`): el inventario inicial, a su
--      costo de partida, entra a 1105 contra Utilidades Retenidas (3201). Es
--      mercadería que existía antes de los libros, no una ganancia del año.
--   3. Un asiento de ajuste por lo que queda entre 1105 y la bodega a costo
--      promedio ponderado: contra Diferencias de Inventario (6198) si sobra en
--      1105, o Ajustes Positivos de Inventario (4203) si falta. Son
--      diferencias de costo (cada venta y paso a consumible salió con el
--      último costo anotado, no con el promedio) y de conteo.
--
-- Desde aquí 1105 sigue a la tarjeta: cada compra entra a su costo y cada
-- salida sale al promedio, igual en el libro y en la tarjeta.
--
-- Una sola vez por taller: si ya hay una operación `inventory_regularization`,
-- no se repite. Volver atrás: el reverso de los dos asientos y un movimiento
-- `ledger_reconciliation` opuesto por cada uno de éstos.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '300s';

do $$
declare
  v_tenant record;
  v_inventory public.accounts%rowtype;
  v_retained public.accounts%rowtype;
  v_loss public.accounts%rowtype;
  v_gain public.accounts%rowtype;
  v_balance_before numeric;
  v_opening numeric;
  v_opening_loads integer;
  v_stock_value numeric;
  v_difference numeric;
  v_reconciled integer := 0;
  v_still_apart integer;
  v_regularization_id uuid;
  v_operation_id uuid;
  v_entry_id uuid;
  v_entry_number text;
  v_today date := (now() at time zone 'America/Santiago')::date;
  v_now timestamptz := clock_timestamp();
  v_description text;
  v_entries jsonb;
begin
  for v_tenant in
    select distinct ledger.tenant_id
      from public.product_cost_ledger ledger
     order by ledger.tenant_id
  loop
    if exists (
      select 1
        from public.inventory_accounting_operations operation
       where operation.tenant_id = v_tenant.tenant_id
         and operation.document_type = 'inventory_regularization'
    ) then
      continue;
    end if;

    select * into v_inventory from public.accounts
     where tenant_id = v_tenant.tenant_id and code = '1105';
    select * into v_retained from public.accounts
     where tenant_id = v_tenant.tenant_id and code = '3201';
    select * into v_loss from public.accounts
     where tenant_id = v_tenant.tenant_id and code = '6198';
    select * into v_gain from public.accounts
     where tenant_id = v_tenant.tenant_id and code = '4203';
    if v_inventory.id is null or v_retained.id is null
       or v_loss.id is null or v_gain.id is null then
      raise notice 'Taller % sin las cuentas 1105, 3201, 6198 o 4203: no se regulariza',
        v_tenant.tenant_id;
      continue;
    end if;

    select coalesce(sum(line.debit_amount - line.credit_amount), 0)
      into v_balance_before
      from public.journal_lines line
      join public.journal_entries entry
        on entry.id = line.entry_id
       and entry.tenant_id = line.tenant_id
     where line.tenant_id = v_tenant.tenant_id
       and line.account_code = '1105'
       and entry.status = 'posted';

    select coalesce(round(sum(abs(movement.quantity)
                              * coalesce(opening.unit_cost, product.cost, 0)), 0), 0),
           count(*)
      into v_opening, v_opening_loads
      from public.stock_movements movement
      join public.products product
        on product.id = movement.product_id
       and product.tenant_id = movement.tenant_id
      left join public.product_cost_openings opening
        on opening.product_id = movement.product_id
     where movement.tenant_id = v_tenant.tenant_id
       and movement.movement_type = 'initial';

    v_regularization_id := gen_random_uuid();
    insert into public.inventory_accounting_operations (
      tenant_id, operation_key, source_channel, action, document_type,
      document_id, actor_id, executor, before_snapshot, context
    ) values (
      v_tenant.tenant_id,
      'inventory_regularization:' || v_regularization_id::text,
      'migration',
      'regularize_inventory_account',
      'inventory_regularization',
      v_regularization_id,
      null,
      'migration',
      jsonb_build_object(
        'account_1105', v_balance_before,
        'opening_value', v_opening,
        'opening_loads', v_opening_loads
      ),
      jsonb_build_object(
        'migration', '20261212100000_inventory_account_matches_stock',
        'reason', 'R-73: 1105 igual a la bodega a costo promedio ponderado'
      )
    )
    returning id into v_operation_id;

    perform set_config('app.inventory_operation_id', v_operation_id::text, true);
    perform set_config('app.inventory_source_document_type', 'inventory_regularization', true);
    perform set_config('app.inventory_source_document_id', v_regularization_id::text, true);
    perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
    perform public.append_inventory_accounting_checkpoint(
      v_operation_id, 'accepted', 'started', 'inventory_regularization',
      v_regularization_id, jsonb_build_object('action', 'regularize_inventory_account')
    );

    -- 1. La tarjeta termina en el stock de la ficha. Un grupo unido se
    --    compara entero (la tarjeta lleva el stock del grupo) y el movimiento
    --    va a la ficha que quedó.
    with last_row as (
      select distinct on (ledger.root_product_id)
             ledger.root_product_id, ledger.stock_after
        from public.product_cost_ledger ledger
       where ledger.tenant_id = v_tenant.tenant_id
       order by ledger.root_product_id, ledger.seq desc
    ), members as (
      -- La ficha que quedó va siempre en su grupo, aunque no tenga
      -- movimientos propios: su stock llegó por el traspaso de la unión,
      -- que la tarjeta no cuenta.
      select ledger.root_product_id,
             array_agg(distinct ledger.product_id) || ledger.root_product_id as ids
        from public.product_cost_ledger ledger
       where ledger.tenant_id = v_tenant.tenant_id
       group by ledger.root_product_id
    ), apart as (
      select last_row.root_product_id,
             root.stock_quantity as root_stock,
             (select coalesce(sum(product.stock_quantity), 0)
                from public.products product
               where product.tenant_id = v_tenant.tenant_id
                 and product.id = any(members.ids)) - last_row.stock_after as difference
        from last_row
        join members using (root_product_id)
        join public.products root
          on root.id = last_row.root_product_id
         and root.tenant_id = v_tenant.tenant_id
    )
    insert into public.stock_movements (
      tenant_id, product_id, type, movement_type, quantity, reference, notes,
      date, created_at, updated_at, operation_id, source_document_type,
      source_document_id, created_by, stock_before, stock_after
    )
    select v_tenant.tenant_id,
           apart.root_product_id,
           case when apart.difference > 0 then 'IN' else 'OUT' end,
           'ledger_reconciliation',
           apart.difference,
           'inventory_regularization:' || v_regularization_id::text,
           'La tarjeta de costo termina en el stock de la ficha (cambió sin su movimiento)',
           v_now, v_now, v_now,
           v_operation_id,
           'inventory_regularization',
           v_regularization_id,
           null,
           coalesce(apart.root_stock, 0) - apart.difference,
           coalesce(apart.root_stock, 0)
      from apart
     where apart.difference <> 0;
    get diagnostics v_reconciled = row_count;

    -- La tarjeta se rehízo sola con el movimiento (zz_product_cost_ledger_*).
    with last_row as (
      select distinct on (ledger.root_product_id)
             ledger.root_product_id, ledger.stock_after
        from public.product_cost_ledger ledger
       where ledger.tenant_id = v_tenant.tenant_id
       order by ledger.root_product_id, ledger.seq desc
    ), members as (
      -- La ficha que quedó va siempre en su grupo, aunque no tenga
      -- movimientos propios: su stock llegó por el traspaso de la unión,
      -- que la tarjeta no cuenta.
      select ledger.root_product_id,
             array_agg(distinct ledger.product_id) || ledger.root_product_id as ids
        from public.product_cost_ledger ledger
       where ledger.tenant_id = v_tenant.tenant_id
       group by ledger.root_product_id
    )
    select count(*)
      into v_still_apart
      from last_row
      join members using (root_product_id)
     where last_row.stock_after <> (
       select coalesce(sum(product.stock_quantity), 0)
         from public.products product
        where product.tenant_id = v_tenant.tenant_id
          and product.id = any(members.ids)
     );
    if v_still_apart > 0 then
      raise exception 'La tarjeta de % productos sigue sin terminar en su ficha', v_still_apart;
    end if;

    select coalesce(round(sum(last_row.value_after), 2), 0)
      into v_stock_value
      from (
        select distinct on (ledger.root_product_id) ledger.value_after
          from public.product_cost_ledger ledger
         where ledger.tenant_id = v_tenant.tenant_id
         order by ledger.root_product_id, ledger.seq desc
      ) last_row;

    v_entries := '[]'::jsonb;

    -- 2. El inventario inicial entra a la cuenta.
    if v_opening > 0 then
      v_entry_id := gen_random_uuid();
      v_entry_number := public.get_next_document_number(v_tenant.tenant_id, 'journal_entry');
      v_description := format(
        'Inventario inicial que nunca entró a la cuenta: %s cargas de stock inicial a su costo de partida',
        v_opening_loads
      );
      insert into public.journal_entries (
        id, tenant_id, entry_number, entry_date, description, type, entry_type,
        source_module, source_reference, source_document_type, source_document_id,
        status, total_debit, total_credit, operation_id, notes, created_at, updated_at
      ) values (
        v_entry_id, v_tenant.tenant_id, v_entry_number, v_today, v_description,
        'adjustment', 'opening_balance', 'inventory_regularization',
        v_regularization_id::text, 'inventory_regularization', v_regularization_id,
        'posted', v_opening, v_opening, v_operation_id,
        'R-73: la mercadería que existía antes de los libros entra contra Utilidades Retenidas.',
        v_now, v_now
      );
      insert into public.journal_lines (
        id, entry_id, account_id, tenant_id, account_code, account_name,
        description, debit_amount, credit_amount, created_at, updated_at
      ) values
        (gen_random_uuid(), v_entry_id, v_inventory.id, v_tenant.tenant_id,
         v_inventory.code, v_inventory.name, v_description, v_opening, 0, v_now, v_now),
        (gen_random_uuid(), v_entry_id, v_retained.id, v_tenant.tenant_id,
         v_retained.code, v_retained.name, v_description, 0, v_opening, v_now, v_now);
      v_entries := v_entries || jsonb_build_object(
        'id', v_entry_id, 'number', v_entry_number, 'kind', 'opening_balance',
        'amount', v_opening
      );
    end if;

    -- 3. Lo que queda entre la cuenta y la bodega a costo promedio.
    v_difference := round(v_stock_value - (v_balance_before + v_opening), 2);
    if abs(v_difference) >= 1 then
      v_entry_id := gen_random_uuid();
      v_entry_number := public.get_next_document_number(v_tenant.tenant_id, 'journal_entry');
      v_description := case
        when v_difference < 0 then
          'La cuenta 1105 queda igual a la bodega a costo promedio ponderado: sobraba por diferencias de costo y de conteo'
        else
          'La cuenta 1105 queda igual a la bodega a costo promedio ponderado: faltaba por diferencias de costo y de conteo'
      end;
      insert into public.journal_entries (
        id, tenant_id, entry_number, entry_date, description, type, entry_type,
        source_module, source_reference, source_document_type, source_document_id,
        status, total_debit, total_credit, operation_id, notes, created_at, updated_at
      ) values (
        v_entry_id, v_tenant.tenant_id, v_entry_number, v_today, v_description,
        'adjustment', 'adjustment', 'inventory_regularization',
        v_regularization_id::text, 'inventory_regularization', v_regularization_id,
        'posted', abs(v_difference), abs(v_difference), v_operation_id,
        format('R-73: %s productos con su tarjeta llevada al stock de la ficha.', v_reconciled),
        v_now, v_now
      );
      if v_difference < 0 then
        insert into public.journal_lines (
          id, entry_id, account_id, tenant_id, account_code, account_name,
          description, debit_amount, credit_amount, created_at, updated_at
        ) values
          (gen_random_uuid(), v_entry_id, v_loss.id, v_tenant.tenant_id,
           v_loss.code, v_loss.name, v_description, abs(v_difference), 0, v_now, v_now),
          (gen_random_uuid(), v_entry_id, v_inventory.id, v_tenant.tenant_id,
           v_inventory.code, v_inventory.name, v_description, 0, abs(v_difference), v_now, v_now);
      else
        insert into public.journal_lines (
          id, entry_id, account_id, tenant_id, account_code, account_name,
          description, debit_amount, credit_amount, created_at, updated_at
        ) values
          (gen_random_uuid(), v_entry_id, v_inventory.id, v_tenant.tenant_id,
           v_inventory.code, v_inventory.name, v_description, v_difference, 0, v_now, v_now),
          (gen_random_uuid(), v_entry_id, v_gain.id, v_tenant.tenant_id,
           v_gain.code, v_gain.name, v_description, 0, v_difference, v_now, v_now);
      end if;
      v_entries := v_entries || jsonb_build_object(
        'id', v_entry_id, 'number', v_entry_number, 'kind', 'adjustment',
        'amount', v_difference
      );
    end if;

    update public.inventory_accounting_operations
       set after_snapshot = jsonb_build_object(
             'account_1105', v_balance_before + v_opening + v_difference,
             'stock_value', v_stock_value,
             'reconciled_products', v_reconciled,
             'difference', v_difference,
             'entries', v_entries
           )
     where id = v_operation_id;

    perform public.complete_inventory_accounting_operation(
      v_operation_id,
      v_tenant.tenant_id,
      jsonb_build_object(
        'reconciled_products', v_reconciled,
        'entries', v_entries
      )
    );

    perform set_config('app.inventory_operation_id', '', true);
    perform set_config('app.inventory_source_document_type', '', true);
    perform set_config('app.inventory_source_document_id', '', true);
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
  end loop;
end
$$;

commit;
