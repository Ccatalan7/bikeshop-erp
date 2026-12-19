-- R-138 · Los datos dicen qué son (2026-12-19).
--
-- El asistente ya consulta la base por su cuenta. A «¿cuántos presupuestos faltan?» contestó mal con
-- las consultas bien escritas: contó dos trabajos de prueba, que las pantallas esconden con una regla
-- que sólo conocía la app, y tomó por enviados los que nadie había mandado. De las 28 tablas
-- principales, 24 no decían para qué son.
--
-- Se arregla donde sirve para toda pregunta, y para quien venga después:
--   1. La tabla de trabajos, como dato: una fila por trabajo activo con lo que le falta, con la misma
--      regla de la pantalla (`workshop_active_jobs_internal_v1`).
--   2. Los trabajos de prueba, para dejarlos afuera al contar.
--   3. Qué es cada tabla principal y cada columna que confunde, comprobado con los datos: cuál es el
--      stock, qué lleva IVA, qué signo tiene una salida, qué estados cuentan. Una explicación que ya
--      existía no se toca.
--
-- Prueba: supabase/tests/ai_assistant_business_snapshot.sql y the_assistant_reads_the_shop.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219056000_the_data_says_what_it_is.sql

begin;

set local lock_timeout = '5s';

-- 1. La tabla de trabajos, como dato ---------------------------------------------------------
create or replace function public.workshop_board_v1()
returns table (
  job_id uuid, job_number text, kind text, customer text, bikes text, request text,
  status text, stage text, technician text, arrived_at timestamptz, promised_for timestamptz,
  next_step text, needs_diagnosis boolean, needs_quote boolean, quote_not_sent boolean,
  quote_changed_since_sent boolean, waiting_approval boolean, waiting_part boolean,
  total numeric, last_sent_total numeric, last_sent_at timestamptz,
  billed numeric, paid numeric, balance numeric)
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
#variable_conflict use_column
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'Active workshop staff required' using errcode = '42501';
  end if;
  return query
  with active as materialized (
    select a.* from public.workshop_active_jobs_internal_v1(v_tenant) a
  ), plan as materialized (
    select p.job_id, p.plan, p.plan -> 'steps' -> 0 ->> 'code' as code,
           coalesce((p.plan ->> 'total')::numeric, 0) as total,
           (p.plan ->> 'quote_total')::numeric as sent_total,
           (p.plan ->> 'quote_sent_at')::timestamptz as sent_at,
           coalesce((p.plan ->> 'needs_approval')::boolean, false) as needs_approval
      from public.mechanic_job_step_plans_internal(v_tenant, (select array_agg(active.job_id) from active)) p
  )
  select j.id, j.job_number,
         case when j.workflow_kind = 'warranty' then 'garantía'
              when j.workflow_kind = 'sale' then 'venta suelta'
              when j.workflow_kind = 'quotation' and coalesce(j.intake_kind, '') <> 'bike' then 'cotización'
              when j.workflow_kind = 'quotation' then 'presupuesto'
              else 'trabajo' end,
         customer.name,
         (select string_agg(nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''), ', ' order by link.order_index)
            from public.mechanic_job_bikes link
            join public.bikes bike on bike.id = link.bike_id and bike.tenant_id = link.tenant_id
           where link.job_id = j.id and link.tenant_id = v_tenant),
         j.client_request, coalesce(status.name, j.status), status.stage, j.assigned_technician_name,
         j.arrival_date, j.deadline,
         case plan.code
           when 'diagnose' then 'diagnosticar'
           when 'send_quote' then 'enviar el presupuesto'
           when 'resend_quote' then 'reenviar el presupuesto'
           when 'approve' then 'que el cliente apruebe'
           when 'approve_phone' then 'que el cliente apruebe'
           when 'approve_change' then 'que el cliente apruebe el cambio'
           when 'ask_change' then 'preguntarle el cambio al cliente'
           when 'notify_change' then 'avisarle el cambio al cliente'
           when 'start' then 'comenzar'
           when 'finish' then 'terminar'
           when 'collect' then 'cobrar'
           when 'deliver' then 'entregar'
           when 'resume' then 'seguir: está en pausa'
           when 'part_arrived' then 'que llegue el repuesto'
           when 'contacted' then 'contactar al cliente'
           when 'picked_up' then 'que la retiren'
           when 'release' then 'que la retiren'
           else plan.code end,
         coalesce(plan.code = 'diagnose', false),
         plan.total < 1 and coalesce(status.stage, 'recepcion') in ('recepcion', 'con_cliente', 'taller')
           and j.workflow_kind <> 'warranty',
         plan.needs_approval and plan.sent_at is null,
         plan.needs_approval and plan.sent_at is not null and abs(coalesce(plan.sent_total, 0) - plan.total) >= 1,
         plan.needs_approval and plan.sent_at is not null and abs(coalesce(plan.sent_total, 0) - plan.total) < 1,
         upper(coalesce(status.code, '')) = 'ESPERANDO_REPUESTOS',
         plan.total, plan.sent_total, plan.sent_at,
         active.billed_total, active.billed_paid, greatest(active.billed_total - active.billed_paid, 0)
    from active
    join public.mechanic_jobs j on j.id = active.job_id and j.tenant_id = v_tenant
    left join plan on plan.job_id = active.job_id
    left join public.job_statuses status on status.id = j.status_id and status.tenant_id = v_tenant
    left join public.customers customer on customer.id = j.customer_id and customer.tenant_id = v_tenant
   order by j.arrival_date desc;
end;
$$;
revoke all on function public.workshop_board_v1() from public, anon;
grant execute on function public.workshop_board_v1() to authenticated;
comment on function public.workshop_board_v1() is
  'La tabla «Trabajos activos» tal como se ve en la pantalla: una fila por trabajo, presupuesto o cotización vigente, sin los de prueba, con su cliente, su estado y lo que le falta. Para contar diagnósticos, presupuestos, aprobaciones, repuestos, cobros o entregas pendientes del taller. needs_diagnosis: falta diagnosticar. needs_quote: todavía no tiene presupuesto armado. quote_not_sent: armado y nunca enviado. quote_changed_since_sent: cambió después de enviarlo y hay que reenviarlo. waiting_approval: enviado, esperando al cliente. balance: lo que falta cobrar.';

-- 2. Los de prueba ---------------------------------------------------------------------------
create or replace function public.workshop_test_jobs_v1()
returns table (job_id uuid, job_number text)
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
#variable_conflict use_column
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'Active workshop staff required' using errcode = '42501';
  end if;
  return query
  select j.id, j.job_number
    from public.mechanic_jobs j
    left join public.customers customer on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
    left join public.bikes bike on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
   where j.tenant_id = v_tenant
     and public.mechanic_job_is_test_fixture_internal(j.job_number, j.client_request, j.diagnosis,
           j.work_performed, j.notes, customer.name, bike.brand, bike.model, bike.year, bike.serial_number);
end;
$$;
revoke all on function public.workshop_test_jobs_v1() from public, anon;
grant execute on function public.workshop_test_jobs_v1() to authenticated;
comment on function public.workshop_test_jobs_v1() is
  'Los trabajos de prueba, los que ninguna pantalla muestra. Al contar o sumar trabajos desde mechanic_jobs se dejan afuera: where id not in (select job_id from workshop_test_jobs_v1()).';

comment on function public.mechanic_job_next_steps_v1(uuid[]) is
  'Los pasos que siguen en cada trabajo, para los botones de la pantalla. Incluye los de prueba y no trae número ni cliente: para contar lo que falta en el taller, workshop_board_v1(). jobs[].steps[0].code es el paso que sigue y los demás son alternativas. Sin quote_sent_at, el presupuesto nunca se envió. Con mode distinto de «on» la lista viene vacía y no significa cero.';

-- 3. Qué es cada cosa ------------------------------------------------------------------------
do $explain$
declare
  v_row record;
  v_relation regclass;
  v_attnum smallint;
begin
  for v_row in
    select * from (values
      ('mechanic_jobs', null, 'Los trabajos del taller (PG-…), también los presupuestos y cotizaciones. Los que están en la pantalla hoy, con lo que les falta: workshop_board_v1(). Al contar historia se dejan afuera los borrados (deleted_at), los de prueba (workshop_test_jobs_v1()) y, si se cuenta trabajo hecho, los cancelados.'),
      ('mechanic_jobs', 'status_id', 'El estado: job_statuses trae su nombre y su etapa. La columna status repite el código.'),
      ('mechanic_jobs', 'workflow_kind', 'quotation = todavía es un presupuesto (o una cotización, si intake_kind no es bike); service = trabajo; warranty = garantía; sale = venta suelta.'),
      ('mechanic_jobs', 'arrival_date', 'Cuándo entró al taller.'),
      ('mechanic_jobs', 'completed_at', 'Cuándo se terminó.'),
      ('mechanic_jobs', 'delivered_at', 'Cuándo se entregó al cliente. Vacío: no se ha entregado.'),
      ('mechanic_jobs', 'client_request', 'Lo que pidió el cliente al dejarla.'),
      ('mechanic_jobs', 'total_cost', 'La suma de sus líneas, a precio de venta: lo presupuestado. No es un costo.'),
      ('mechanic_job_items', null, 'Las líneas de cada trabajo: repuestos y servicios. item_type: product, service, o adhoc si se escribió a mano.'),
      ('mechanic_job_items', 'unit_price', 'Precio de venta de la unidad.'),
      ('mechanic_job_bikes', null, 'Las bicicletas de cada trabajo; puede haber varias.'),
      ('mechanic_job_bikes', 'diagnosis_sheet_data', 'La ficha del diagnóstico de esa bicicleta. Vacía: no se ha llenado.'),
      ('job_statuses', null, 'Los estados del taller. stage los agrupa: recepcion, con_cliente, taller, para_retirar y cerrado.'),
      ('mechanic_job_status_transitions', null, 'Cada cambio de estado de un trabajo, con su hora y quién lo hizo: de aquí salen los tiempos.'),
      ('products', null, 'El catálogo: productos y servicios (product_type). Los vigentes tienen is_active y merged_into_product_id vacío.'),
      ('products', 'inventory_qty', 'El stock en la tienda. stock_quantity es el mismo número.'),
      ('products', 'price', 'Precio de venta al público.'),
      ('products', 'cost', 'Costo unitario neto, sin IVA: el promedio de lo pagado.'),
      ('products', 'purchase_treatment', 'inventory = se compra para vender; workshop_consumable = insumo que se gasta en el taller.'),
      ('products', 'min_stock_level', 'Mínimo puesto a mano, casi siempre vacío. Lo que de verdad falta lo calcula stock_needs_v1().'),
      ('product_categories', null, 'El árbol de categorías. full_path trae la ruta completa.'),
      ('product_brands', null, 'Las marcas de los productos.'),
      ('purchase_invoices', null, 'Las compras a proveedores. Son compras hechas las que están en received, paid o confirmed; draft es un pedido en preparación y cancelled no cuenta. date es la fecha del documento, subtotal es neto y total lleva IVA.'),
      ('purchase_invoice_lines', null, 'Lo comprado, línea por línea. Valen las de una compra hecha (purchase_invoices.status). line_kind item es un producto; adjustment, un ajuste del documento.'),
      ('purchase_invoice_lines', 'line_nature', 'Para qué se compró: inventory, para vender; workshop_consumable, insumo del taller.'),
      ('purchase_invoice_lines', 'quantity', 'Unidades compradas de ese producto. Un juego, caja o bolsa cuenta como 1: cuántas piezas trae lo dice su nombre.'),
      ('purchase_invoice_lines', 'net_amount', 'Neto de la línea, sin IVA y con su descuento.'),
      ('purchase_invoice_lines', 'total_amount', 'La línea con IVA.'),
      ('purchase_payments', null, 'Lo pagado a proveedores. Valen las filas con deleted_at vacío.'),
      ('suppliers', null, 'Los proveedores de productos y de gastos.'),
      ('sales_invoices', null, 'Las ventas: del taller, del mesón, de la caja y de la web (source). Cuentan en confirmed, sent o paid; draft no es una venta y cancelled está anulada. Lo que falta cobrar es total - paid_amount.'),
      ('sales_invoices', 'items', 'Las líneas de la venta, en una lista: product_id, product_name, quantity, unit_price, line_total, cost e is_service. Se abren con jsonb_array_elements(items).'),
      ('sales_invoices', 'total', 'Total con IVA cuando lo lleva (iva_amount); net_amount es el neto.'),
      ('sales_payments', null, 'Lo cobrado, pago por pago; date es cuándo entró la plata. Valen las filas con deleted_at vacío.'),
      ('customers', null, 'Los clientes.'),
      ('bikes', null, 'Las bicicletas de los clientes. Las que se venden están en products.'),
      ('expenses', null, 'Los gastos: arriendo, cuentas, sueldos, fletes y otros. Cuentan con posting_status posted; total_amount lleva el impuesto.'),
      ('expense_lines', null, 'El detalle de cada gasto, con su cuenta contable.'),
      ('expense_categories', null, 'Las categorías de gasto.'),
      ('expense_payments', null, 'Lo pagado de cada gasto. Una fila con reversal_of_id deshace otra.'),
      ('accounts', null, 'El plan de cuentas.'),
      ('journal_entries', null, 'Los asientos contables; source_document_type y source_document_id dicen de qué documento salió cada uno. Cuentan con status posted.'),
      ('journal_lines', null, 'Las líneas de cada asiento: debit_amount es el debe y credit_amount el haber. La fecha está en journal_entries.entry_date.'),
      ('stock_movements', null, 'Cada entrada y salida de la bodega, con el documento que la causó.'),
      ('stock_movements', 'quantity', 'En las salidas viene negativa o positiva según la época: el signo lo da type (IN u OUT), así que se usa abs(quantity).'),
      ('employees', null, 'Los trabajadores.'),
      ('attendances', null, 'Las marcas de entrada y salida de cada trabajador.'),
      ('smart_tasks', null, 'Las tareas del equipo, con lo que las originó (linked_…).')
    ) said(relation, field, text)
  loop
    v_relation := to_regclass('public.' || quote_ident(v_row.relation));
    if v_relation is null then continue; end if;
    if v_row.field is null then
      if obj_description(v_relation, 'pg_class') is null then
        execute format('comment on table public.%I is %L', v_row.relation, v_row.text);
      end if;
    else
      select a.attnum into v_attnum from pg_attribute a
       where a.attrelid = v_relation and a.attname = v_row.field and not a.attisdropped;
      if found and col_description(v_relation, v_attnum) is null then
        execute format('comment on column public.%I.%I is %L', v_row.relation, v_row.field, v_row.text);
      end if;
    end if;
  end loop;
end;
$explain$;

commit;
