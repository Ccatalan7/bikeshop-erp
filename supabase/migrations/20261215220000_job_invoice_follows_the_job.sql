-- Flujo del trabajo, bloque 4, tramos 2 y 3: la factura sigue al trabajo.
--
-- Desde el tramo 1 (20261215070000) «Terminar» deja la factura confirmada, con
-- su stock y su asiento. Faltaba lo que pasa cuando el trabajo no termina ahí.
-- Medido en 120 días: 58 de 211 entregas no pasaron por Terminado, 16 trabajos
-- volvieron desde Terminado o Entregado y 24 se cancelaron.
--
-- Con las puertas contables en `on` (`company_settings.job_accounting_gates_mode`):
-- * **Entregado** hace lo mismo que Terminado: factura lo aprobado y confirma el
--   borrador. Si venía de «Retiro sin servicio» no factura nada. Una aprobación
--   que llega con el trabajo ya entregado también deja la factura.
-- * **Cancelado** anula la factura confirmada sin pagos, con su reverso de stock y
--   asiento (el borrador ya lo anulaba el cambio de estado).
-- * **Volver** desde Terminado o Entregado, a cualquier estado menos Contactar,
--   deja la factura sin pagos en borrador, con su mismo número: el trabajo se
--   corrige en su formulario y el próximo «Terminar» la confirma de nuevo.
-- * **Salir de Cancelado** recupera como borrador la factura que se anuló con él;
--   antes el trabajo seguía, se terminaba y quedaba sin factura viva.
-- * **«Deshacer»** repone la factura como estaba, con su fecha.
--
-- Una factura con pagos, o con nota de crédito, no se toca: el cambio pasa igual
-- y el registro del cambio lo dice (`con_pagos`, `con_correcciones`). Ninguna
-- puerta frena el cambio de estado.
--
-- La respuesta del cambio lleva el trabajo como quedó después de su factura: la
-- app la usa para pintar la fila y para el próximo guardado.
--
-- La anulación tiene un solo dueño: `void_sales_invoice_internal` es el cuerpo de
-- `void_sales_invoice` sin la sesión ni el permiso, que siguen en el comando de
-- Ventas. Quien cancela el trabajo no necesita permiso para anular facturas, y
-- Ventas sigue sin anular una factura que es de un trabajo.

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', '98f0701e4d2183d3629350504b01e2ae'),
    ('public.mechanic_job_invoice_at_finish_internal(uuid,uuid,text)', 'd8830a391153457fdf9dc9e5e2a13add'),
    ('public.mechanic_job_invoice_late_approval_internal(uuid,uuid,text)', '2218c82e19fdc4662d2e0a2b03fd8413'),
    ('public.void_sales_invoice(uuid,text,text)', '99d4528f4a5617fd87ba73680467cace'),
    ('public.handle_mechanic_job_change()', '012a56e27dffdd53ebb1b33f33b511df')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Cambió desde que se leyó: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. La anulación de una factura, con un solo dueño
-- ---------------------------------------------------------------------------

-- El cuerpo de `void_sales_invoice` tal cual estaba. Lo que cambia: la sesión y
-- el permiso los mira quien la llama, y `p_job_id` es el trabajo que la pide.
create or replace function public.void_sales_invoice_internal(
  p_tenant_id uuid,
  p_actor_id uuid,
  p_invoice_id uuid,
  p_reason text,
  p_idempotency_key text,
  p_job_id uuid default null,
  p_source_channel text default 'sales_invoice_discard'
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := p_tenant_id;
  v_actor_id uuid := p_actor_id;
  v_invoice public.sales_invoices%rowtype;
  v_after public.sales_invoices%rowtype;
  v_parent_operation_id uuid := gen_random_uuid();
  v_child_operation_id uuid;
  v_child_operation_key text;
  v_reason text := nullif(btrim(p_reason), '');
  v_idempotency_key text := nullif(btrim(p_idempotency_key), '');
  v_status text;
  v_active_payments integer := 0;
  v_linked_jobs integer := 0;
  v_posted_credit_notes integer := 0;
  v_posted_returns integer := 0;
  v_stock_line_count integer := 0;
  v_stock_movement_count_before integer := 0;
  v_stock_movement_count_after integer := 0;
  v_stock_net_errors integer := 0;
  v_stock_column_drift integer := 0;
  v_invoice_journals_before integer := 0;
  v_invoice_journals_after integer := 0;
  v_journal_reversal_checkpoints integer := 0;
begin
  if v_reason is null then
    raise exception 'Debes indicar por qué se descarta la factura.'
      using errcode = '22023';
  end if;
  if v_idempotency_key is null then
    raise exception 'La operación de descarte requiere una clave de reintento.'
      using errcode = '22023';
  end if;

  select *
    into v_invoice
    from public.sales_invoices invoice
   where invoice.id = p_invoice_id
     and invoice.tenant_id = v_tenant_id
   for update;

  if not found then
    raise exception 'La factura no existe en este negocio.'
      using errcode = 'P0002';
  end if;

  v_status := lower(coalesce(v_invoice.status, 'draft'));

  if v_status in ('cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada') then
    if v_invoice.void_idempotency_key = v_idempotency_key then
      return jsonb_build_object(
        'invoice_id', v_invoice.id,
        'invoice_number', v_invoice.invoice_number,
        'status', v_invoice.status,
        'operation_id', v_invoice.void_operation_id,
        'replayed', true
      );
    end if;
    raise exception 'La factura ya está anulada.'
      using errcode = '23514';
  end if;

  if v_status in ('draft', 'borrador') then
    raise exception 'Los borradores se eliminan con la acción Eliminar borrador.'
      using errcode = '23514';
  end if;

  if v_status in ('paid', 'pagado', 'pagada') then
    raise exception 'Una factura pagada representa dinero recibido. Usa devolución o nota de crédito, no Descartar factura.'
      using errcode = '23514';
  end if;

  if v_status not in (
    'sent', 'enviado', 'enviada', 'issued', 'emitido', 'emitida',
    'confirmed', 'confirmado', 'confirmada',
    'overdue', 'vencido', 'vencida'
  ) then
    raise exception 'El estado actual de la factura no admite el descarte seguro.'
      using errcode = '23514';
  end if;

  select count(*)::integer
    into v_linked_jobs
    from public.mechanic_jobs job
   where job.tenant_id = v_tenant_id
     and job.invoice_id = v_invoice.id
     and job.id is distinct from p_job_id
     and job.deleted_at is null;
  if v_linked_jobs <> 0 then
    raise exception 'Esta factura pertenece a un trabajo de taller. Administra la anulación desde el trabajo para no separar sus datos.'
      using errcode = '23514';
  end if;

  select count(*)::integer
    into v_active_payments
    from public.sales_payments payment
   where payment.tenant_id = v_tenant_id
     and payment.invoice_id = v_invoice.id
     and payment.deleted_at is null;
  if v_active_payments <> 0 then
    raise exception 'La factura tiene pagos activos. Revierte primero esos pagos o usa la corrección posterior a la venta.'
      using errcode = '23514';
  end if;

  select count(*)::integer
    into v_posted_credit_notes
    from public.sales_credit_notes note
   where note.tenant_id = v_tenant_id
     and note.sales_invoice_id = v_invoice.id
     and note.status = 'posted';
  select count(*)::integer
    into v_posted_returns
    from public.sales_returns returned
   where returned.tenant_id = v_tenant_id
     and returned.sales_invoice_id = v_invoice.id
     and returned.status = 'posted';
  if v_posted_credit_notes <> 0 or v_posted_returns <> 0 then
    raise exception 'La factura ya tiene devoluciones o notas de crédito contabilizadas. Anula primero esas correcciones.'
      using errcode = '23514';
  end if;

  select count(*)::integer
    into v_stock_line_count
    from jsonb_array_elements(coalesce(v_invoice.items, '[]'::jsonb)) item
    join public.products product
      on product.id = nullif(item->>'product_id', '')::uuid
     and product.tenant_id = v_tenant_id
   where not coalesce((item->>'is_service')::boolean, false)
     and coalesce(nullif(item->>'purchase_treatment', ''), 'inventory') <> 'workshop_consumable'
     and coalesce(product.track_stock, true)
     and not coalesce(product.is_service, false)
     and coalesce(nullif(item->>'quantity', '')::numeric, 0) > 0;

  select count(*)::integer
    into v_stock_movement_count_before
    from public.stock_movements movement
   where movement.tenant_id = v_tenant_id
     and movement.reference = 'sales_invoice:' || v_invoice.id::text;

  if v_status in (
      'confirmed', 'confirmado', 'confirmada',
      'overdue', 'vencido', 'vencida'
    ) and v_stock_line_count > 0 and v_stock_movement_count_before = 0 then
    raise exception 'La factura tiene productos inventariables pero no posee una huella de salida verificable. No se aplicó ningún cambio.'
      using errcode = '23514';
  end if;

  select count(*)::integer
    into v_stock_column_drift
    from public.products product
   where product.tenant_id = v_tenant_id
     and product.id in (
       select movement.product_id
         from public.stock_movements movement
        where movement.tenant_id = v_tenant_id
          and movement.reference = 'sales_invoice:' || v_invoice.id::text
     )
     and coalesce(product.inventory_qty, 0)
         <> coalesce(product.stock_quantity, 0);
  if v_stock_column_drift <> 0 then
    raise exception 'El stock actual tiene columnas en desacuerdo. No se aplicó ningún cambio.'
      using errcode = '23514';
  end if;

  if v_status in (
      'confirmed', 'confirmado', 'confirmada',
      'overdue', 'vencido', 'vencida'
    ) then
    select count(*)::integer
      into v_stock_net_errors
      from (
        select movement.product_id
          from public.stock_movements movement
         where movement.tenant_id = v_tenant_id
           and movement.reference = 'sales_invoice:' || v_invoice.id::text
         group by movement.product_id
        having round(sum(movement.quantity), 2) >= 0
      ) broken;
    if v_stock_net_errors <> 0 then
      raise exception 'La huella de inventario de la factura ya está compensada o es inconsistente. No se aplicó ningún cambio.'
        using errcode = '23514';
    end if;
  end if;

  select count(*)::integer
    into v_invoice_journals_before
    from public.journal_entries entry
   where entry.tenant_id = v_tenant_id
     and entry.source_module = 'sales_invoices'
     and entry.source_reference = v_invoice.invoice_number;

  if v_status in (
      'confirmed', 'confirmado', 'confirmada',
      'overdue', 'vencido', 'vencida'
    ) and v_invoice_journals_before <> 1 then
    raise exception 'La factura no tiene exactamente un asiento contable verificable. No se aplicó ningún cambio.'
      using errcode = '23514';
  end if;
  if v_status in (
      'sent', 'enviado', 'enviada', 'issued', 'emitido', 'emitida'
    ) and v_invoice_journals_before <> 0 then
    raise exception 'La factura enviada posee un asiento inesperado. No se aplicó ningún cambio.'
      using errcode = '23514';
  end if;

  insert into public.inventory_accounting_operations (
    id,
    tenant_id,
    operation_key,
    source_channel,
    action,
    document_type,
    document_id,
    actor_id,
    executor,
    old_status,
    new_status,
    before_snapshot,
    context
  ) values (
    v_parent_operation_id,
    v_tenant_id,
    format('sales_invoice_void:%s:%s', v_invoice.id, v_idempotency_key),
    p_source_channel,
    'void',
    'sales_invoice',
    v_invoice.id,
    v_actor_id,
    'database_command',
    v_invoice.status,
    'cancelled',
    public.inventory_trace_document_snapshot(to_jsonb(v_invoice)),
    jsonb_strip_nulls(jsonb_build_object('job_id', p_job_id))
    || jsonb_build_object(
      'reason', v_reason,
      'invoice_number', v_invoice.invoice_number,
      'active_payments_before', v_active_payments,
      'stock_movements_before', v_stock_movement_count_before,
      'invoice_journals_before', v_invoice_journals_before
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_parent_operation_id,
    'accepted',
    'started',
    'sales_invoice',
    v_invoice.id,
    jsonb_build_object(
      'command', 'void_sales_invoice',
      'reason', v_reason,
      'old_status', v_invoice.status,
      'new_status', 'cancelled'
    )
  );

  perform public.set_inventory_accounting_trace_context(jsonb_build_object(
    'operation_id', v_parent_operation_id,
    'source_document_type', 'sales_invoice',
    'source_document_id', v_invoice.id,
    'source_channel', p_source_channel
  ));
  perform set_config('app.inventory_idempotency_key', v_idempotency_key, true);

  update public.sales_invoices
     set status = 'cancelled',
         void_operation_id = v_parent_operation_id,
         void_idempotency_key = v_idempotency_key,
         voided_at = clock_timestamp(),
         voided_by = v_actor_id,
         void_reason = v_reason,
         updated_at = clock_timestamp()
   where id = v_invoice.id
     and tenant_id = v_tenant_id;

  v_child_operation_key := format(
    'sales_invoice:%s:update:%s',
    v_invoice.id,
    v_idempotency_key
  );
  select operation.id
    into v_child_operation_id
    from public.inventory_accounting_operations operation
   where operation.tenant_id = v_tenant_id
     and operation.operation_key = v_child_operation_key
     and operation.document_type = 'sales_invoice'
     and operation.document_id = v_invoice.id
     and operation.outcome = 'completed';
  if v_child_operation_id is null then
    raise exception 'La anulación no produjo una huella hija completa. Toda la operación fue revertida.'
      using errcode = '23514';
  end if;

  update public.inventory_accounting_operations
     set context = context || jsonb_build_object(
       'parent_operation_id', v_parent_operation_id,
       'command_action', 'void',
       'command_reason', v_reason
     )
   where id = v_child_operation_id
     and tenant_id = v_tenant_id;

  select *
    into v_after
    from public.sales_invoices invoice
   where invoice.id = v_invoice.id
     and invoice.tenant_id = v_tenant_id;

  select count(*)::integer
    into v_stock_movement_count_after
    from public.stock_movements movement
   where movement.tenant_id = v_tenant_id
     and movement.reference = 'sales_invoice:' || v_invoice.id::text;

  select count(*)::integer
    into v_stock_net_errors
    from (
      select movement.product_id
        from public.stock_movements movement
       where movement.tenant_id = v_tenant_id
         and movement.reference = 'sales_invoice:' || v_invoice.id::text
       group by movement.product_id
      having round(sum(movement.quantity), 2) <> 0
    ) broken;

  select count(*)::integer
    into v_stock_column_drift
    from public.products product
   where product.tenant_id = v_tenant_id
     and product.id in (
       select movement.product_id
         from public.stock_movements movement
        where movement.tenant_id = v_tenant_id
          and movement.reference = 'sales_invoice:' || v_invoice.id::text
     )
     and coalesce(product.inventory_qty, 0)
         <> coalesce(product.stock_quantity, 0);

  select count(*)::integer
    into v_invoice_journals_after
    from public.journal_entries entry
   where entry.tenant_id = v_tenant_id
     and entry.source_module = 'sales_invoices'
     and entry.source_reference = v_invoice.invoice_number;

  select count(*)::integer
    into v_journal_reversal_checkpoints
    from public.inventory_accounting_checkpoints checkpoint
   where checkpoint.operation_id = v_child_operation_id
     and checkpoint.phase = 'journal_reversed'
     and checkpoint.outcome = 'completed';

  if lower(v_after.status) <> 'cancelled'
     or v_stock_net_errors <> 0
     or v_stock_column_drift <> 0
     or v_invoice_journals_after <> 0
     or (v_invoice_journals_before > 0 and v_journal_reversal_checkpoints = 0) then
    raise exception 'Falló la verificación final de inventario o contabilidad. Toda la operación fue revertida.'
      using errcode = '23514';
  end if;

  perform public.append_inventory_accounting_checkpoint(
    v_parent_operation_id,
    'source_snapshotted',
    'completed',
    'sales_invoice',
    v_invoice.id,
    jsonb_build_object(
      'before', public.inventory_trace_document_snapshot(to_jsonb(v_invoice)),
      'after', public.inventory_trace_document_snapshot(to_jsonb(v_after)),
      'child_operation_id', v_child_operation_id
    )
  );
  perform public.append_inventory_accounting_checkpoint(
    v_parent_operation_id,
    'inventory_applied',
    'completed',
    'sales_invoice',
    v_invoice.id,
    jsonb_build_object(
      'child_operation_id', v_child_operation_id,
      'movement_count_before', v_stock_movement_count_before,
      'movement_count_after', v_stock_movement_count_after,
      'net_movement_errors', v_stock_net_errors,
      'stock_column_drift', v_stock_column_drift
    )
  );
  perform public.append_inventory_accounting_checkpoint(
    v_parent_operation_id,
    'journal_reversed',
    'completed',
    'sales_invoice',
    v_invoice.id,
    jsonb_build_object(
      'child_operation_id', v_child_operation_id,
      'journals_before', v_invoice_journals_before,
      'journals_after', v_invoice_journals_after,
      'archive_checkpoints', v_journal_reversal_checkpoints
    )
  );

  update public.inventory_accounting_operations
     set after_snapshot = public.inventory_trace_document_snapshot(to_jsonb(v_after)),
         context = context || jsonb_build_object(
           'child_operation_id', v_child_operation_id,
           'stock_movements_after', v_stock_movement_count_after,
           'invoice_journals_after', v_invoice_journals_after
         )
   where id = v_parent_operation_id
     and tenant_id = v_tenant_id;

  perform public.complete_inventory_accounting_operation(
    v_parent_operation_id,
    v_tenant_id,
    jsonb_build_object(
      'invoice_id', v_invoice.id,
      'invoice_number', v_invoice.invoice_number,
      'status', v_after.status,
      'reason', v_reason,
      'child_operation_id', v_child_operation_id,
      'stock_movements_added',
        v_stock_movement_count_after - v_stock_movement_count_before
    )
  );

  perform public.set_inventory_accounting_trace_context('{}'::jsonb);
  perform set_config('app.inventory_idempotency_key', '', true);

  return jsonb_build_object(
    'invoice_id', v_invoice.id,
    'invoice_number', v_invoice.invoice_number,
    'status', v_after.status,
    'operation_id', v_parent_operation_id,
    'child_operation_id', v_child_operation_id,
    'stock_movements_added',
      v_stock_movement_count_after - v_stock_movement_count_before,
    'replayed', false
  );
exception
  when others then
    perform public.set_inventory_accounting_trace_context('{}'::jsonb);
    perform set_config('app.inventory_idempotency_key', '', true);
    raise;
end;
$function$;

comment on function public.void_sales_invoice_internal(uuid, uuid, uuid, text, text, uuid, text) is
  'Anula una factura confirmada sin pagos, con su reverso de stock y asiento, y verifica que no quede nada. La llaman `void_sales_invoice` (Ventas, con permiso) y la puerta de Cancelado del trabajo.';

revoke all on function public.void_sales_invoice_internal(uuid, uuid, uuid, text, text, uuid, text)
  from public, anon, authenticated, service_role;

-- El comando de Ventas: la sesión, el motivo y el permiso.
CREATE OR REPLACE FUNCTION public.void_sales_invoice(p_invoice_id uuid, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_actor_id uuid := auth.uid();
  v_reason text := nullif(btrim(p_reason), '');
  v_idempotency_key text := nullif(btrim(p_idempotency_key), '');
begin
  if v_actor_id is null or v_tenant_id is null then
    raise exception 'Se requiere una sesión de empleado autenticada.'
      using errcode = '42501';
  end if;

  if v_reason is null then
    raise exception 'Debes indicar por qué se descarta la factura.'
      using errcode = '22023';
  end if;
  if v_idempotency_key is null then
    raise exception 'La operación de descarte requiere una clave de reintento.'
      using errcode = '22023';
  end if;

  if not exists (
    select 1
      from public.user_profiles profile
     where profile.user_id = v_actor_id
       and profile.tenant_id = v_tenant_id
       and coalesce(profile.is_active, false)
       and (
         profile.role in ('admin', 'manager')
         or lower(coalesce(profile.permissions->>'delete_invoices', 'false')) = 'true'
       )
  ) then
    raise exception 'No tienes permiso para descartar facturas.'
      using errcode = '42501';
  end if;

  return public.void_sales_invoice_internal(
    v_tenant_id, v_actor_id, p_invoice_id, v_reason, v_idempotency_key);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 2. La puerta: qué le toca a la factura con cada cambio de estado
-- ---------------------------------------------------------------------------

-- Al salir de Cancelado: la factura que se anuló con el trabajo vuelve a ser un
-- borrador con su número. Su anulación queda en el registro de operaciones.
create or replace function public.mechanic_job_invoice_recover_internal(
  p_tenant_id uuid,
  p_job_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  update public.sales_invoices invoice
     set status = 'draft',
         void_operation_id = null,
         void_idempotency_key = null,
         voided_at = null,
         voided_by = null,
         void_reason = null
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id
     and job.deleted_at is null
     and invoice.id = job.invoice_id
     and invoice.tenant_id = job.tenant_id
     and lower(invoice.status) in (
       'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada');
  return found;
exception when others then
  -- Sin recuperarla el trabajo sale de Cancelado igual.
  return false;
end;
$$;

comment on function public.mechanic_job_invoice_recover_internal(uuid, uuid) is
  'Bloque 4 del flujo: la factura anulada con su trabajo vuelve a borrador cuando el trabajo sale de Cancelado. La llama el comando del cambio de estado.';

revoke all on function public.mechanic_job_invoice_recover_internal(uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function public.mechanic_job_invoice_follow_status_internal(
  p_tenant_id uuid,
  p_job_id uuid,
  p_key text,
  p_from_code text,
  p_to_code text,
  p_invoice_before text,
  p_recovered boolean default false,
  p_is_undo boolean default false,
  p_undone_result text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_from text := upper(btrim(coalesce(p_from_code, '')));
  v_to text := upper(btrim(coalesce(p_to_code, '')));
  v_invoice public.sales_invoices%rowtype;
  v_lock text;
  v_gate text;
  v_action text;
  v_result text;
  v_error text;
begin
  -- Terminado y Entregado dejan la factura confirmada. Quien se la lleva desde
  -- «Retiro sin servicio» no tiene un servicio que pagar.
  if not p_is_undo
     and (v_to = 'FINALIZADO'
          or (v_to = 'ENTREGADO' and v_from <> 'RETIRO_SIN_SERVICIO')) then
    return public.mechanic_job_invoice_at_finish_internal(
      p_tenant_id, p_job_id, p_key);
  end if;

  select invoice.* into v_invoice
    from public.mechanic_jobs job
    join public.sales_invoices invoice
      on invoice.id = job.invoice_id
     and invoice.tenant_id = job.tenant_id
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id
     and job.deleted_at is null;
  if not found then
    return null;
  end if;
  -- `paid`: tiene pagos; `posted`: confirmada, o con nota de crédito.
  v_lock := public.mechanic_job_invoice_lock_internal(p_tenant_id, v_invoice.id);

  if p_is_undo then
    -- «Deshacer» la deja como estaba, con su fecha.
    v_gate := 'deshacer';
    if coalesce(p_undone_result, '') in ('reabierta', 'anulada')
       and v_lock is null and v_invoice.status in ('draft', 'sent') then
      -- `sent`: al volver a Entregado, el cambio de estado «envía» el borrador.
      v_action := 'reponer';
      begin
        update public.sales_invoices invoice
           set status = 'confirmed'
         where invoice.id = v_invoice.id
           and invoice.tenant_id = p_tenant_id;
        v_result := 'repuesta';
      exception when others then
        v_result := 'borrador';
        v_error := left(sqlerrm, 300);
      end;
    elsif p_recovered then
      v_action := 'recuperar';
      v_result := 'recuperada';
    else
      return null;
    end if;

  elsif v_to = 'CANCELADO' then
    v_gate := 'cancelado';
    v_action := 'anular';
    if v_lock = 'paid' then
      v_result := 'con_pagos';
    elsif v_lock = 'posted' then
      begin
        perform public.void_sales_invoice_internal(
          p_tenant_id, auth.uid(), v_invoice.id, 'Trabajo cancelado',
          p_key || ':cancelado', p_job_id, 'mechanic_job_cancel');
        v_result := 'anulada';
      exception when others then
        v_result := 'error';
        v_error := left(sqlerrm, 300);
      end;
    elsif v_invoice.status = 'cancelled'
          and coalesce(p_invoice_before, '') in (
            'draft', 'borrador', 'sent', 'enviado', 'enviada') then
      -- El borrador lo anuló el cambio de estado (`handle_mechanic_job_change`).
      v_action := 'descartar_borrador';
      v_result := 'descartada';
    else
      return null;
    end if;

  elsif v_from in ('FINALIZADO', 'ENTREGADO') and v_to <> 'CONTACTAR' then
    v_gate := 'volver';
    v_action := 'reabrir';
    if v_lock = 'paid' then
      v_result := 'con_pagos';
    elsif v_lock = 'posted' then
      if exists (
           select 1 from public.sales_credit_notes note
            where note.tenant_id = p_tenant_id
              and note.sales_invoice_id = v_invoice.id
              and note.status = 'posted')
         or exists (
           select 1 from public.sales_returns returned
            where returned.tenant_id = p_tenant_id
              and returned.sales_invoice_id = v_invoice.id
              and returned.status = 'posted') then
        v_result := 'con_correcciones';
      else
        begin
          -- Lo mismo que «Volver a borrador» en Ventas: se va su asiento, vuelve
          -- el stock y el número queda.
          update public.sales_invoices invoice
             set status = 'draft'
           where invoice.id = v_invoice.id
             and invoice.tenant_id = p_tenant_id
             and coalesce(invoice.paid_amount, 0) = 0;
          v_result := 'reabierta';
        exception when others then
          v_result := 'error';
          v_error := left(sqlerrm, 300);
        end;
      end if;
    else
      return null;
    end if;

  elsif p_recovered then
    v_gate := 'volver';
    v_action := 'recuperar';
    v_result := 'recuperada';

  else
    return null;
  end if;

  return jsonb_build_object(
    'gate', v_gate, 'action', v_action, 'result', v_result,
    'invoice_id', v_invoice.id, 'error', v_error);
end;
$$;

comment on function public.mechanic_job_invoice_follow_status_internal(uuid, uuid, text, text, text, text, boolean, boolean, text) is
  'Bloque 4 del flujo: lo que le toca a la factura con un cambio de estado del trabajo. Terminado y Entregado la dejan confirmada, Cancelado la anula, volver al taller la reabre y «Deshacer» la repone; una factura con pagos no se toca. Nula si no hay nada que hacer. La llama el comando del cambio de estado, después del cambio; nunca lanza.';

revoke all on function public.mechanic_job_invoice_follow_status_internal(uuid, uuid, text, text, text, text, boolean, boolean, text)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. La aprobación que llega con el trabajo ya entregado
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.mechanic_job_invoice_late_approval_internal(p_tenant_id uuid, p_job_id uuid, p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
  v_role text := current_setting('request.jwt.claim.role', true);
  v_by_customer boolean;
  v_result jsonb;
begin
  if public.job_accounting_gates_mode(p_tenant_id) <> 'on'
     or not exists (
       select 1
         from public.mechanic_jobs job
         join public.job_statuses status
           on status.id = job.status_id
          and status.tenant_id = job.tenant_id
        where job.id = p_job_id
          and job.tenant_id = p_tenant_id
          and job.deleted_at is null
          and job.invoice_id is null
          and upper(btrim(status.code)) in ('FINALIZADO', 'ENTREGADO')) then
    return null;
  end if;

  -- Quien aprueba desde el portal es el cliente, con su propia sesión, y la
  -- factura es del taller: mientras se hace, la sesión es la del servicio.
  v_by_customer := auth.uid() is not null
    and public.user_tenant_id() is distinct from p_tenant_id;
  if v_by_customer then
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claim.role', '', true);
  end if;
  begin
    v_result := public.mechanic_job_invoice_at_finish_internal(
      p_tenant_id, p_job_id, p_key || ':si-con-el-trabajo-terminado');
  exception when others then
    -- La puerta no lanza; si algo se escapa, la aprobación sigue igual.
    v_result := jsonb_build_object('result', 'error', 'error', left(sqlerrm, 300));
  end;
  if v_by_customer then
    perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    perform set_config('request.jwt.claim.role', coalesce(v_role, ''), true);
  end if;
  return v_result;
end;
$function$;

comment on function public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text) is
  'Bloque 4 del flujo: la factura de un trabajo ya terminado o entregado cuya aprobación llega después, por cualquier canal. Nula si no corresponde. La llama el comando que registra la aprobación, al final; nunca un disparador.';

-- ---------------------------------------------------------------------------
-- 4. El cambio de estado
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.transition_mechanic_job_status_v2(p_job_id uuid, p_status_id uuid, p_operation_key text, p_reason_code text DEFAULT NULL::text, p_reason_note text DEFAULT NULL::text, p_undoes_transition_id uuid DEFAULT NULL::uuid, p_step text DEFAULT NULL::text, p_approval_channel text DEFAULT NULL::text, p_seen_status_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_key text := btrim(coalesce(p_operation_key, ''));
  v_reason_code text := nullif(btrim(coalesce(p_reason_code, '')), '');
  v_reason_note text := nullif(left(btrim(coalesce(p_reason_note, '')), 500), '');
  v_step text := nullif(btrim(coalesce(p_step, '')), '');
  v_channel text := nullif(lower(btrim(coalesce(p_approval_channel, ''))), '');
  v_applied boolean;
  v_undo public.mechanic_job_status_transitions%rowtype;
  v_latest_id uuid;
  v_job public.mechanic_jobs%rowtype;
  v_approval_id uuid;
  v_response jsonb;
  v_transition_id uuid;
  v_next jsonb;
  v_gate jsonb;
  v_from_code text;
  v_to_code text;
  v_invoice_before text;
  v_gates_on boolean;
  v_recovered boolean := false;
  v_job_now jsonb;
begin
  if v_reason_code is not null and v_reason_code not in (
    'trabajo_pendiente', 'fallo_prueba', 'pedido_cliente', 'reclamo',
    'no_aprobo', 'duplicado', 'error', 'otro'
  ) then
    raise exception 'job_status_reason_invalid' using errcode = '22023';
  end if;
  -- Un paso que esta base no conoce no frena el cambio de estado.
  if v_step !~ '^[a-z_]{3,40}$' then
    v_step := null;
  end if;

  -- Una llave ya aplicada devuelve su recibo: no vuelve a mirar, a anotar ni
  -- a deshacer nada.
  select exists (
    select 1 from public.mechanic_job_status_transition_events event
    where event.tenant_id = v_tenant_id
      and event.operation_key = v_key
  ) into v_applied;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = v_tenant_id
     and job.deleted_at is null;

  if p_undoes_transition_id is not null and not v_applied then
    select t.* into v_undo
      from public.mechanic_job_status_transitions t
     where t.id = p_undoes_transition_id
       and t.tenant_id = v_tenant_id
       and t.job_id = p_job_id;
    select t.id into v_latest_id
      from public.mechanic_job_status_transitions t
     where t.tenant_id = v_tenant_id
       and t.job_id = p_job_id
     order by t.occurred_at desc, t.created_at desc
     limit 1;
    if v_undo.id is null
       or v_undo.id is distinct from v_latest_id
       or v_undo.from_status_id is distinct from p_status_id
       or v_undo.occurred_at < clock_timestamp() - interval '10 minutes' then
      raise exception 'job_status_undo_expired'
        using errcode = 'P0001',
              hint = 'Ya pasó otro cambio o más de diez minutos.';
    end if;
  end if;

  -- El botón dice qué sigue desde lo que la persona está viendo. Si otro
  -- equipo ya llevó el trabajo a otra parte, ese paso ya no es el que sigue.
  if v_step is not null and not v_applied
     and v_job.id is not null
     and p_seen_status_id is not null
     and v_job.status_id is distinct from p_seen_status_id
     and v_job.status_id is distinct from p_status_id then
    raise exception 'job_status_moved'
      using errcode = 'P0001', hint = 'El trabajo ya cambió de estado.';
  end if;

  -- De dónde viene, a dónde va y cómo está la factura antes de moverlo: de
  -- eso sale lo que le toca a la factura (bloque 4 del flujo).
  if not v_applied and v_job.id is not null then
    v_gates_on := public.job_accounting_gates_mode(v_tenant_id) = 'on';
    select upper(btrim(status.code)) into v_from_code
      from public.job_statuses status
     where status.id = v_job.status_id
       and status.tenant_id = v_tenant_id;
    v_from_code := coalesce(v_from_code, upper(btrim(v_job.status)));
    select upper(btrim(status.code)) into v_to_code
      from public.job_statuses status
     where status.id = p_status_id
       and status.tenant_id = v_tenant_id;
    select lower(btrim(invoice.status)) into v_invoice_before
      from public.sales_invoices invoice
     where invoice.id = v_job.invoice_id
       and invoice.tenant_id = v_tenant_id;
  end if;

  perform set_config('vinabike.job_status_reason_code', coalesce(v_reason_code, ''), true);
  perform set_config('vinabike.job_status_reason_note', coalesce(v_reason_note, ''), true);
  perform set_config('vinabike.job_status_undo_of', coalesce(p_undoes_transition_id::text, ''), true);
  perform set_config('vinabike.job_step', coalesce(v_step, ''), true);
  perform set_config('vinabike.job_step_source', case when v_step is null then '' else 'boton' end, true);
  perform set_config('vinabike.job_step_approval', '', true);
  begin
    if not v_applied and v_job.id is not null then
      if v_undo.id is not null then
        -- Lo que nació con el cambio se va con él.
        -- La factura que confirmó «Terminar» vuelve a borrador si no tiene
        -- pagos: su asiento se borra y el stock vuelve (bloque 4, tramo 1).
        if v_undo.accounting_gate_result in ('facturada', 'confirmada')
           and v_undo.accounting_gate_invoice_id is not null then
          update public.sales_invoices invoice
             set status = 'draft'
           where invoice.id = v_undo.accounting_gate_invoice_id
             and invoice.tenant_id = v_tenant_id
             and invoice.status = 'confirmed'
             and coalesce(invoice.paid_amount, 0) = 0;
        end if;
        if v_undo.step_approval_id is not null then
          perform public.undo_mechanic_job_approval_internal(
            v_undo.step_approval_id, 'Se deshizo el cambio de estado', auth.uid());
        end if;
        if v_undo.step = 'decline' and v_job.quotation_status = 'rejected' then
          perform public.transition_mechanic_job_quotation(
            p_job_id, 'pending', 'Se deshizo «No aceptó»',
            md5(v_key || ':deshacer')::uuid);
        end if;
      elsif v_step is not null then
        -- Antes de anotar el sí o el no: después, el plan ya es otro.
        perform public.mechanic_job_remember_plan_internal(v_tenant_id, p_job_id);
        if v_channel is not null and not exists (
          select 1 from public.mechanic_job_approvals approval
          where approval.tenant_id = v_tenant_id
            and approval.job_id = p_job_id
            and approval.undone_at is null) then
          v_approval_id := (public.register_mechanic_job_approval_v1(
            p_job_id, v_channel, null, v_key || ':aprobacion') ->> 'approval_id')::uuid;
          perform set_config('vinabike.job_step_approval', coalesce(v_approval_id::text, ''), true);
        end if;
        if v_step = 'decline'
           and v_job.workflow_kind = 'quotation'
           and v_job.job_type = 'quotation'
           and coalesce(v_job.quotation_status, 'pending') <> 'rejected' then
          perform public.transition_mechanic_job_quotation(
            p_job_id, 'rejected',
            coalesce(v_reason_note, 'El cliente no aceptó el presupuesto'),
            md5(v_key || ':no-acepto')::uuid);
        end if;
      end if;
    end if;
    -- Al salir de Cancelado, la factura que se anuló con él vuelve a ser un
    -- borrador antes del cambio: lo que sigue la encuentra viva.
    if not v_applied and v_job.id is not null
       and v_from_code = 'CANCELADO' and v_to_code is distinct from 'CANCELADO'
       and (v_gates_on or v_undo.accounting_gate_result in ('anulada', 'descartada')) then
      v_recovered := public.mechanic_job_invoice_recover_internal(v_tenant_id, p_job_id);
    end if;
    v_response := public.transition_mechanic_job_status(p_job_id, p_status_id, p_operation_key);
  exception when others then
    perform set_config('vinabike.job_status_reason_code', '', true);
    perform set_config('vinabike.job_status_reason_note', '', true);
    perform set_config('vinabike.job_status_undo_of', '', true);
    perform set_config('vinabike.job_step', '', true);
    perform set_config('vinabike.job_step_source', '', true);
    perform set_config('vinabike.job_step_approval', '', true);
    perform set_config('vinabike.next_step_' || replace(p_job_id::text, '-', ''), '', true);
    raise;
  end;
  perform set_config('vinabike.job_status_reason_code', '', true);
  perform set_config('vinabike.job_status_reason_note', '', true);
  perform set_config('vinabike.job_status_undo_of', '', true);
  perform set_config('vinabike.job_step', '', true);
  perform set_config('vinabike.job_step_source', '', true);
  perform set_config('vinabike.job_step_approval', '', true);
  perform set_config('vinabike.next_step_' || replace(p_job_id::text, '-', ''), '', true);

  -- Bloque 4 del flujo: con las puertas contables en `on`, la factura sigue
  -- al trabajo (Terminado y Entregado la dejan confirmada, Cancelado la
  -- anula, volver al taller la reabre) y «Deshacer» la repone. Corre aquí,
  -- en el comando, y no en un disparador: la factura sólo mueve stock y
  -- asiento fuera de otro disparador (`handle_sales_invoice_change`). Nunca
  -- frena el cambio.
  if not v_applied and v_job.id is not null
     and (v_gates_on or v_undo.id is not null) then
    v_gate := public.mechanic_job_invoice_follow_status_internal(
      v_tenant_id, p_job_id, v_key, v_from_code, v_to_code, v_invoice_before,
      v_recovered, v_undo.id is not null, v_undo.accounting_gate_result);
  end if;

  -- La fila del registro de este cambio, para poder deshacerlo: la última
  -- del trabajo hacia ese estado, de los últimos diez minutos (también si
  -- la respuesta es la repetición de una llave ya aplicada).
  select t.id into v_transition_id
    from public.mechanic_job_status_transitions t
   where t.tenant_id = v_tenant_id
     and t.job_id = p_job_id
     and t.to_status_id = p_status_id
     and t.occurred_at > clock_timestamp() - interval '10 minutes'
   order by t.occurred_at desc, t.created_at desc
   limit 1;

  if v_gate is not null and v_transition_id is not null then
    update public.mechanic_job_status_transitions t
       set accounting_gate = coalesce(t.accounting_gate, v_gate->>'gate'),
           accounting_gate_action = coalesce(t.accounting_gate_action, v_gate->>'action'),
           accounting_gate_mode = coalesce(t.accounting_gate_mode, 'on'),
           accounting_gate_result = v_gate->>'result',
           accounting_gate_error = v_gate->>'error',
           accounting_gate_invoice_id = nullif(v_gate->>'invoice_id', '')::uuid
     where t.id = v_transition_id
       and t.tenant_id = v_tenant_id;
  end if;

  -- La factura pudo cambiar el trabajo (su documento, su tipo, su total): la
  -- respuesta lleva el trabajo como quedó, no como estaba antes de ella.
  if v_gate is not null then
    select to_jsonb(job) into v_job_now
      from public.mechanic_jobs job
     where job.id = p_job_id
       and job.tenant_id = v_tenant_id;
    v_response := v_response || jsonb_build_object('job', v_job_now)
      || case when jsonb_typeof(v_response->'response_snapshot') = 'object'
           then jsonb_build_object('response_snapshot',
             (v_response->'response_snapshot') || jsonb_build_object('job', v_job_now))
           else '{}'::jsonb end;
  end if;

  -- Lo que sigue ahora va en la misma respuesta: el botón cambia sin otro
  -- viaje. Si no se pudo leer, la app lo pide aparte.
  begin
    v_next := public.mechanic_job_next_steps_v1(array[p_job_id]);
  exception when others then
    v_next := null;
  end;

  return v_response
    || jsonb_build_object('transition_id', v_transition_id)
    || case when v_gate is null then '{}'::jsonb
            else jsonb_build_object('invoice', v_gate) end
    || case when v_next is null then '{}'::jsonb
            else jsonb_build_object('next_steps', v_next) end;
end;
$function$;

commit;
