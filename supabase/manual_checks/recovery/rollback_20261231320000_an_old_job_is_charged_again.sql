-- Vuelve atrás 20261231320000: para cobrar un trabajo, su factura vuelve a tener que decir lo mismo que él, línea por línea, y
-- cada cobro vuelve a escribir la venta con el costo de hoy. Lo ya cobrado queda como está.
-- Para volver sólo a la regla exacta, sin tocar la base: `company_settings.job_charge_exact` = on.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.sync_invoice_items_to_job_workshop_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$  end if;

  select
    coalesce(sum(total_price) filter (
      where public.job_line_cost_bucket(item_type) = 'parts'), 0),
$now$,
$before$  select
    coalesce(sum(total_price) filter (
      where public.job_line_cost_bucket(item_type) = 'parts'), 0),
$before$),
  jsonb_build_array(
$now$  if v_job_id is null then return; end if;
  perform set_config('app.syncing_invoice_to_job', 'true', true);

  if current_setting('app.invoice_lines_stay', true) is distinct from p_invoice_id::text then
  -- Invoice editors do not own workshop bicycle attribution. A non-empty
$now$,
$before$  if v_job_id is null then return; end if;

  -- Invoice editors do not own workshop bicycle attribution. A non-empty
$before$)));

select pg_temp.patch_function('public.handle_sales_invoice_change()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$    -- SYNC: Update linked trabajo with invoice changes. Confirmada, y con las mismas líneas de antes, sólo le llegan el total y el
    -- estado: las suyas dicen más que las de una factura antigua (20261231320000).
    perform set_config('app.invoice_lines_stay',
      case when v_old_posted and NEW.items is not distinct from OLD.items then NEW.id::text else '' end, true);
    perform public.sync_invoice_items_to_job(NEW.id);
    perform set_config('app.invoice_lines_stay', '', true);
$now$,
$before$    -- SYNC: Update linked trabajo with invoice changes
    perform public.sync_invoice_items_to_job(NEW.id);
$before$),
  jsonb_build_array(
$now$    -- DELETE invoice journal entry (using invoice_number as reference)
    delete from public.journal_entries
    where tenant_id = OLD.tenant_id
      and source_module = 'sales_invoices'
$now$,
$before$    -- DELETE invoice journal entry (using invoice_number as reference)
    delete from public.journal_entries
    where source_module = 'sales_invoices'
$before$),
  jsonb_build_array(
$now$      raise notice 'handle_sales_invoice_change: reverting to non-posted, deleting journal entry';
      delete from public.journal_entries
      where tenant_id = OLD.tenant_id
        and source_module = 'sales_invoices'
$now$,
$before$      raise notice 'handle_sales_invoice_change: reverting to non-posted, deleting journal entry';
      delete from public.journal_entries
      where source_module = 'sales_invoices'
$before$),
  jsonb_build_array(
$now$      raise notice 'handle_sales_invoice_change: both posted, recreating journal entry';
      -- Si de la bodega no se movió nada, su costo es el que se anotó al venderla: el de hoy es otro, y separa la 1105 de la bodega.
      perform set_config('app.sale_cost_stays', coalesce((
        select concat_ws(' ', NEW.id, coalesce(sum(line.debit_amount) filter (where line.account_code = '5100'), 0))
          from public.journal_entries entry
          join public.journal_lines line on line.tenant_id = entry.tenant_id and line.entry_id = entry.id
         where entry.tenant_id = OLD.tenant_id and entry.source_module = 'sales_invoices' and entry.source_reference = OLD.invoice_number
           and public.invoice_inventory_signature(OLD.items) is not distinct from public.invoice_inventory_signature(NEW.items)
        having count(*) > 0), ''), true);
      delete from public.journal_entries
      where tenant_id = OLD.tenant_id
        and source_module = 'sales_invoices'
        and source_reference = OLD.invoice_number;
      perform public.create_sales_invoice_journal_entry(NEW);
      perform set_config('app.sale_cost_stays', '', true);
$now$,
$before$      raise notice 'handle_sales_invoice_change: both posted, recreating journal entry';
      delete from public.journal_entries
      where source_module = 'sales_invoices'
        and source_reference = OLD.invoice_number;
      perform public.create_sales_invoice_journal_entry(NEW);
$before$)));

select pg_temp.patch_function('public.create_sales_invoice_journal_entry(public.sales_invoices)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$  -- Rehecho sin mover stock, es el que ya tenía (20261231320000).
  v_total_cost := case when split_part(current_setting('app.sale_cost_stays', true), ' ', 1) = p_invoice.id::text
    then split_part(current_setting('app.sale_cost_stays', true), ' ', 2)::numeric
    else private.sales_invoice_stock_cost_v1(v_tenant_id, p_invoice.id) end;
$now$,
$before$  v_total_cost := private.sales_invoice_stock_cost_v1(v_tenant_id, p_invoice.id);
$before$)));

select pg_temp.patch_function('public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$  -- Sólo si algo de ella cambia: tocarla rehace su asiento con el costo de hoy (20261231320000).
  update public.sales_invoices
     set tax_treatment = case
           when v_existing_paid > 0 then tax_treatment
           else p_tax_treatment
         end,
         status = v_status,
         updated_at = clock_timestamp()
   where id = v_invoice.id
     and (status is distinct from v_status
          or (v_existing_paid <= 0 and tax_treatment is distinct from p_tax_treatment));
$now$,
$before$  update public.sales_invoices
     set tax_treatment = case
           when v_existing_paid > 0 then tax_treatment
           else p_tax_treatment
         end,
         status = v_status,
         updated_at = clock_timestamp()
   where id = v_invoice.id;
$before$)));

select pg_temp.patch_function('public.assert_workshop_payment_snapshot_current(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$  if v_job_snapshot is distinct from v_invoice_snapshot
     and public.mechanic_job_invoice_lock_internal(v_invoice.tenant_id, v_invoice.id) is not null
     and not public.job_charge_exact_internal(v_invoice.tenant_id) then
    -- Confirmada, manda ella: guardar el trabajo ya no la pone al día. Lo que tiene que calzar es cuánto se cobra (R-313).
    v_difference := public.job_invoice_difference_internal(v_invoice.tenant_id, v_invoice.id);
    if v_difference is null or current_setting('app.job_invoice_rules', true) = v_invoice.id::text then return; end if;
    raise exception 'La factura % suma % y el trabajo %, %. No se registró ningún pago: al cobrar desde la factura se elige cuál vale.',
      v_invoice.invoice_number, public.agent_money_internal((v_difference->>'invoice_total')::numeric),
      v_difference->>'job_number', public.agent_money_internal((v_difference->>'job_total')::numeric)
      using errcode = 'check_violation', hint = 'job_invoice_differs', detail = v_difference::text;
  end if;

  if v_job_snapshot is distinct from v_invoice_snapshot then
$now$,
$before$  if v_job_snapshot is distinct from v_invoice_snapshot then
$before$),
  jsonb_build_array(
$now$  v_invoice_snapshot jsonb;
  v_difference jsonb;
begin
$now$,
$before$  v_invoice_snapshot jsonb;
begin
$before$)));

drop function public.charge_job_invoice_v1(uuid, uuid, text, numeric, timestamptz, text, text, text, text, numeric, numeric);
drop function public.job_invoice_difference_internal(uuid, uuid);
drop function public.job_charge_exact_internal(uuid);

notify pgrst, 'reload schema';
commit;
