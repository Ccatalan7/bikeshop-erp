-- Un trabajo antiguo se puede volver a cobrar (R-313).
--
-- Para recibir un pago, la base exigía que la factura y su trabajo dijeran lo mismo, hasta el código del producto y el lado de
-- la bici. Sirve mientras la factura está abierta: guardar el trabajo la pone al día. Confirmada, guardar ya no la cambia, y el
-- aviso («guarda o recarga el trabajo») mandaba a hacer algo que no arregla nada. Medido el 30-12-2026: de los 629 trabajos con la
-- factura pagada, 197 —de noviembre de 2025 a julio de 2026, ninguno posterior— no se podrían volver a cobrar si se les deshace un
-- pago. En 195 se cobra lo mismo, peso a peso; en 2, la factura no había restado el descuento.
--
-- 1. CON LA FACTURA CONFIRMADA, LO QUE TIENE QUE CALZAR ES CUÁNTO SE COBRA. Ella manda desde que se confirma, y el trabajo ya no
--    la cambia. Abierta, sigue como estaba. `company_settings.job_charge_exact` = on vuelve a lo anterior sin publicar.
--
-- 2. SI NO SUMAN LO MISMO, SE ELIGE AHÍ MISMO. El cobro se niega diciendo las dos cifras (`hint` job_invoice_differs, con el detalle)
--    y `charge_job_invoice_v1` cobra con la que la persona elige: la de la factura, tal como está, o la del trabajo, que primero
--    la pone al día. Esto último, sólo si las líneas dicen lo mismo y lo que cambia es el total: con otras líneas se mueve stock,
--    y eso se corrige en la factura, como siempre.
--
-- 3. COBRAR NO VUELVE A ESCRIBIR LA VENTA. Cada cobro de una factura confirmada la reescribía aunque nada cambiara, y con ella su
--    asiento, con el costo de hoy: 535 de las 1.188 ventas en pie quedarían con otro costo en un mes que ya pasó. Ahora la
--    toca sólo si cambia su IVA o su estado.
--
-- 4. Y SI SE TOCA, CONSERVA SU COSTO. Se paga con otro medio, cambia el IVA y el asiento se rehace: si de la bodega no se movió
--    nada, el costo es el que se anotó al venderla. Lo que ese costo cambió después ya lo llevó al costo de ventas el cierre de la
--    noche (20261214130000): con el de hoy se contaba dos veces hasta el cierre siguiente, que lo devolvía en otro mes. Con esos
--    trabajos, 14 ventas separaban así la cuenta 1105 de la bodega.
--
-- 5. LAS LÍNEAS DEL TRABAJO SE QUEDAN. Al cambiar de estado o de IVA, la factura le volvía a escribir las líneas al trabajo, y las
--    antiguas dicen menos que él. Medido con esos 197: a 71 les cambiaba el nombre de alguna, a 68 les botaba una línea y hacía
--    otra, y 7 perdían el producto. Le siguen llegando el total y el estado; las líneas, sólo si en la factura cambiaron.
--
-- De paso, al rehacer un asiento se borra el del mismo taller: se buscaba sólo por el número de la factura.
--
-- Contrato: docs/architecture/trabajos-del-taller.md, «Cobrar con la factura confirmada».
-- Prueba: supabase/tests/an_old_job_is_charged_again.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231320000_an_old_job_is_charged_again.sql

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

-- 1. Cuándo se cobra lo mismo ------------------------------------------------------------------------------------------------
create function public.job_charge_exact_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select exists (select 1 from public.company_settings setting
                  where setting.tenant_id = p_tenant_id and setting.key = 'job_charge_exact' and lower(btrim(setting.value)) = 'on')
$$;

create function public.job_invoice_difference_internal(p_tenant_id uuid, p_invoice_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with pair as (
    select invoice.id, invoice.invoice_number, public.clp_round(invoice.total) as invoice_total, public.clp_round(invoice.paid_amount) as paid,
           job.id as job_id, job.job_number, public.workshop_job_commercial_snapshot(job.id) as job_says,
           public.workshop_invoice_commercial_snapshot(invoice.id) as invoice_says
      from public.sales_invoices invoice
      join public.mechanic_jobs job on job.tenant_id = p_tenant_id and job.invoice_id = invoice.id and job.deleted_at is null
     where invoice.tenant_id = p_tenant_id and invoice.id = p_invoice_id
  ), said as (
    select pair.*, public.clp_round((pair.job_says->>'total')::numeric) as job_total from pair
  ), charged as (
    -- Qué producto, cuánto y por cuánta plata: lo que mueve stock y total. Ni nombres ni datos del taller.
    select side, jsonb_agg(jsonb_build_array(product, quantity, amount) order by product, quantity, amount) as lines
      from (select side, line->>'product_id' as product, (line->>'quantity')::numeric as quantity,
                   public.clp_round((line->>'line_total')::numeric) as amount
              from said, lateral (values ('job', said.job_says->'items'), ('invoice', said.invoice_says->'items')) source(side, items),
                   lateral jsonb_array_elements(source.items) line) seen
     group by side
  )
  select jsonb_build_object('invoice_id', said.id, 'invoice_number', said.invoice_number, 'invoice_total', said.invoice_total,
           'job_id', said.job_id, 'job_number', said.job_number, 'job_total', said.job_total, 'paid', said.paid,
           'can_update', said.job_total > said.paid
             and (select lines from charged where side = 'job') is not distinct from (select lines from charged where side = 'invoice')
             and not exists (select 1 from public.sales_credit_notes note
                              where note.tenant_id = p_tenant_id and note.sales_invoice_id = said.id and note.status = 'posted'))
    from said
   where said.job_total <> said.invoice_total
$$;

comment on function public.job_invoice_difference_internal(uuid, uuid) is
  'Cuánto dice la factura y cuánto suma su trabajo, si no es lo mismo; nulo si se cobra igual (20261231320000).';

select pg_temp.patch_function('public.assert_workshop_payment_snapshot_current(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_invoice_snapshot jsonb;
begin
$old$,
$new$  v_invoice_snapshot jsonb;
  v_difference jsonb;
begin
$new$),
  jsonb_build_array(
$old$  if v_job_snapshot is distinct from v_invoice_snapshot then
$old$,
$new$  if v_job_snapshot is distinct from v_invoice_snapshot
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
$new$)));

-- 3. Cobrar no vuelve a escribir la venta --------------------------------------------------------------------------------------
select pg_temp.patch_function('public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  update public.sales_invoices
     set tax_treatment = case
           when v_existing_paid > 0 then tax_treatment
           else p_tax_treatment
         end,
         status = v_status,
         updated_at = clock_timestamp()
   where id = v_invoice.id;
$old$,
$new$  -- Sólo si algo de ella cambia: tocarla rehace su asiento con el costo de hoy (20261231320000).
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
$new$)));

-- 4. La venta conserva el costo con que se anotó, si de la bodega no se movió nada --------------------------------------------------
select pg_temp.patch_function('public.create_sales_invoice_journal_entry(public.sales_invoices)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_total_cost := private.sales_invoice_stock_cost_v1(v_tenant_id, p_invoice.id);
$old$,
$new$  -- Rehecho sin mover stock, es el que ya tenía (20261231320000).
  v_total_cost := case when split_part(current_setting('app.sale_cost_stays', true), ' ', 1) = p_invoice.id::text
    then split_part(current_setting('app.sale_cost_stays', true), ' ', 2)::numeric
    else private.sales_invoice_stock_cost_v1(v_tenant_id, p_invoice.id) end;
$new$)));

select pg_temp.patch_function('public.handle_sales_invoice_change()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$      raise notice 'handle_sales_invoice_change: both posted, recreating journal entry';
      delete from public.journal_entries
      where source_module = 'sales_invoices'
        and source_reference = OLD.invoice_number;
      perform public.create_sales_invoice_journal_entry(NEW);
$old$,
$new$      raise notice 'handle_sales_invoice_change: both posted, recreating journal entry';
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
$new$),
  jsonb_build_array(
$old$      raise notice 'handle_sales_invoice_change: reverting to non-posted, deleting journal entry';
      delete from public.journal_entries
      where source_module = 'sales_invoices'
$old$,
$new$      raise notice 'handle_sales_invoice_change: reverting to non-posted, deleting journal entry';
      delete from public.journal_entries
      where tenant_id = OLD.tenant_id
        and source_module = 'sales_invoices'
$new$),
  jsonb_build_array(
$old$    -- DELETE invoice journal entry (using invoice_number as reference)
    delete from public.journal_entries
    where source_module = 'sales_invoices'
$old$,
$new$    -- DELETE invoice journal entry (using invoice_number as reference)
    delete from public.journal_entries
    where tenant_id = OLD.tenant_id
      and source_module = 'sales_invoices'
$new$),
  jsonb_build_array(
$old$    -- SYNC: Update linked trabajo with invoice changes
    perform public.sync_invoice_items_to_job(NEW.id);
$old$,
$new$    -- SYNC: Update linked trabajo with invoice changes. Confirmada, y con las mismas líneas de antes, sólo le llegan el total y el
    -- estado: las suyas dicen más que las de una factura antigua (20261231320000).
    perform set_config('app.invoice_lines_stay',
      case when v_old_posted and NEW.items is not distinct from OLD.items then NEW.id::text else '' end, true);
    perform public.sync_invoice_items_to_job(NEW.id);
    perform set_config('app.invoice_lines_stay', '', true);
$new$)));

-- 5. Las líneas del trabajo cambian sólo si cambiaron en la factura ---------------------------------------------------------------
select pg_temp.patch_function('public.sync_invoice_items_to_job_workshop_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  if v_job_id is null then return; end if;

  -- Invoice editors do not own workshop bicycle attribution. A non-empty
$old$,
$new$  if v_job_id is null then return; end if;
  perform set_config('app.syncing_invoice_to_job', 'true', true);

  if current_setting('app.invoice_lines_stay', true) is distinct from p_invoice_id::text then
  -- Invoice editors do not own workshop bicycle attribution. A non-empty
$new$),
  jsonb_build_array(
$old$  select
    coalesce(sum(total_price) filter (
      where public.job_line_cost_bucket(item_type) = 'parts'), 0),
$old$,
$new$  end if;

  select
    coalesce(sum(total_price) filter (
      where public.job_line_cost_bucket(item_type) = 'parts'), 0),
$new$)));

-- 2. Cuando no suman lo mismo, se elige -------------------------------------------------------------------------------------------
create function public.charge_job_invoice_v1(
  p_invoice_id uuid,
  p_payment_method_id uuid,
  p_idempotency_key text,
  p_amount numeric,
  p_date timestamptz,
  p_reference text,
  p_notes text,
  p_tax_treatment text,
  p_total_from text,
  p_seen_invoice_total numeric,
  p_seen_job_total numeric
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_key text := btrim(coalesce(p_idempotency_key, ''));
  v_difference jsonb;
  v_result jsonb;
begin
  perform public.assert_sales_payment_access(v_tenant);
  if p_total_from is null or p_total_from not in ('invoice', 'job') then
    raise exception 'Falta decir con qué total se cobra.' using errcode = '22023';
  end if;

  -- La misma llave que el cobro: un reintento devuelve lo ya cobrado sin volver a mirar la factura.
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':sales-payment:' || v_key, 0));
  if not exists (select 1 from public.sales_payment_command_receipts receipt
                  where receipt.tenant_id = v_tenant and receipt.idempotency_key = v_key) then
    -- Primero la factura y después el trabajo, como todo cobro.
    perform 1 from public.sales_invoices invoice where invoice.tenant_id = v_tenant and invoice.id = p_invoice_id for update;
    perform 1 from public.mechanic_jobs job
      where job.tenant_id = v_tenant and job.invoice_id = p_invoice_id and job.deleted_at is null order by job.id for update;
    v_difference := public.job_invoice_difference_internal(v_tenant, p_invoice_id);

    if v_difference is not null
       and ((v_difference->>'invoice_total')::numeric is distinct from p_seen_invoice_total
            or (v_difference->>'job_total')::numeric is distinct from p_seen_job_total) then
      raise exception 'La factura % suma % y el trabajo %, %. Cambiaron mientras se cobraba; no se registró ningún pago.',
        v_difference->>'invoice_number', public.agent_money_internal((v_difference->>'invoice_total')::numeric),
        v_difference->>'job_number', public.agent_money_internal((v_difference->>'job_total')::numeric)
        using errcode = 'check_violation', hint = 'job_invoice_differs', detail = v_difference::text;
    end if;

    if p_total_from = 'job' and v_difference is not null then
      if not (v_difference->>'can_update')::boolean then
        raise exception 'La factura % se corrige en su editor: sus líneas no son las del trabajo, o ya tiene una nota de crédito o más pagado que ese total.',
          v_difference->>'invoice_number' using errcode = 'check_violation', hint = 'job_invoice_needs_editor';
      end if;
      -- Mismas líneas, así que el stock no se mueve. Su asiento se rehace con el total nuevo.
      update public.sales_invoices invoice
         set subtotal = (v_difference->>'job_total')::numeric,
             total = (v_difference->>'job_total')::numeric,
             discount_amount = job.discount_amount,
             updated_at = clock_timestamp()
        from public.mechanic_jobs job
       where invoice.tenant_id = v_tenant and invoice.id = p_invoice_id
         and job.tenant_id = v_tenant and job.id = (v_difference->>'job_id')::uuid;
    end if;
  end if;

  perform set_config('app.job_invoice_rules', p_invoice_id::text, true);
  v_result := public.register_sales_payment_with_invoice_tax(p_invoice_id, p_payment_method_id, p_idempotency_key, p_amount, p_date,
    p_reference, p_notes, p_tax_treatment);
  perform set_config('app.job_invoice_rules', '', true);
  return v_result;
end;
$$;

comment on function public.charge_job_invoice_v1(uuid, uuid, text, numeric, timestamptz, text, text, text, text, numeric, numeric) is
  'Cobra la factura de un trabajo que no suma lo mismo, con el total que la persona eligió: el de la factura o el del trabajo (20261231320000).';

revoke all on function public.job_charge_exact_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_invoice_difference_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.charge_job_invoice_v1(uuid, uuid, text, numeric, timestamptz, text, text, text, text, numeric, numeric)
  from public, anon, authenticated, service_role;
grant execute on function public.charge_job_invoice_v1(uuid, uuid, text, numeric, timestamptz, text, text, text, text, numeric, numeric) to authenticated;

notify pgrst, 'reload schema';
commit;
