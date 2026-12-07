-- B5.3: un solo nombre por estado de factura, y sin el código muerto del
-- disparador viejo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md).
--
-- Las facturas tenían dos nombres para lo mismo: `cancelado` (24, la última
-- el 2026-08-18) y `cancelled` (17); `enviado` (1) y `sent` (4). Para la
-- contabilidad eran iguales (`handle_sales_invoice_change` los trata como no
-- contabilizados), pero cada consulta tenía que acordarse de los dos y varias
-- no lo hacían (`create_sales_invoice_journal_entry`,
-- `assistant_query_workshop_jobs_v3` y `redeem_chat_review` sólo miran
-- `cancelled`). Desde aquí:
--   - un disparador, antes de todos los de la factura, deja el nombre
--     canónico (draft, sent, confirmed, paid, overdue, cancelled) cualquiera
--     sea el que llegue: nunca rechaza, sólo traduce;
--   - los datos viejos se corrigen sin disparar efectos: ambos nombres eran
--     no contabilizados, así que no mueven stock ni asientos;
--   - `handle_mechanic_job_change` pierde las cuatro marcas que calculaba y
--     nunca usaba y las asignaciones a NEW de su paso AFTER, que no hacían
--     nada, y escribe los nombres canónicos. Al cancelar un trabajo ya no
--     anula una factura contabilizada: desde dentro de su disparador, el de
--     la factura se saltaba la devolución de stock y el reverso del asiento
--     (profundidad > 1) y la dejaba anulada con el asiento vivo. En los datos
--     no pasó (ninguna de las 41 anuladas tiene asiento); esa la anula la
--     puerta de Cancelado, con su reverso (B5.2).

create or replace function public.sales_invoice_status_canonical(p_status text)
returns text
language sql
immutable
set search_path = public, pg_temp
as $$
  select case lower(btrim(coalesce(p_status, '')))
    when '' then 'draft'
    when 'borrador' then 'draft'
    when 'enviado' then 'sent'
    when 'enviada' then 'sent'
    when 'issued' then 'sent'
    when 'emitido' then 'sent'
    when 'emitida' then 'sent'
    when 'confirmado' then 'confirmed'
    when 'confirmada' then 'confirmed'
    when 'pagado' then 'paid'
    when 'pagada' then 'paid'
    when 'vencido' then 'overdue'
    when 'vencida' then 'overdue'
    when 'cancelado' then 'cancelled'
    when 'cancelada' then 'cancelled'
    when 'anulado' then 'cancelled'
    when 'anulada' then 'cancelled'
    else lower(btrim(p_status))
  end
$$;

comment on function public.sales_invoice_status_canonical(text) is
  'B5.3: el nombre canónico de un estado de factura (draft, sent, confirmed, paid, overdue, cancelled). Un nombre desconocido queda como llegó, en minúsculas.';

create or replace function public.normalize_sales_invoice_status()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.status := public.sales_invoice_status_canonical(new.status);
  return new;
end;
$$;

revoke all on function public.normalize_sales_invoice_status()
  from public, anon, authenticated;

-- `a00_` corre antes que `a0_online_inventory_reservation_prepare` y
-- `a1_workshop_commitment_prepare`, que ya miran el estado para contabilizar.
drop trigger if exists a00_sales_invoices_status_one_name on public.sales_invoices;
create trigger a00_sales_invoices_status_one_name
  before insert or update of status on public.sales_invoices
  for each row
  execute function public.normalize_sales_invoice_status();

-- Los datos viejos, sin efectos: es sólo el nombre.
alter table public.sales_invoices disable trigger user;
update public.sales_invoices
   set status = public.sales_invoice_status_canonical(status)
 where status is distinct from public.sales_invoice_status_canonical(status);
alter table public.sales_invoices enable trigger user;

-- El disparador viejo del trabajo, sin lo que no hacía nada.
create or replace function public.handle_mechanic_job_change()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_old_status text;
  v_new_status text;
begin
  if pg_trigger_depth() > 1 then
    if TG_OP = 'DELETE' then return OLD; else return NEW; end if;
  end if;

  if TG_OP = 'INSERT' then
    if TG_WHEN = 'BEFORE' then
      if NEW.job_number is null or NEW.job_number = '' then
        NEW.job_number := public.generate_mechanic_job_number();
      end if;
      if NEW.status = 'EN_CURSO' and NEW.started_at is null then NEW.started_at := now(); end if;
      if NEW.status = 'FINALIZADO' and NEW.completed_at is null then NEW.completed_at := now(); end if;
      if NEW.status = 'ENTREGADO' and NEW.delivered_at is null then NEW.delivered_at := now(); end if;
      return NEW;
    end if;
    perform public.log_mechanic_job_timeline(
      NEW.id, 'created', null, NEW.status,
      'Job created: ' || coalesce(NEW.client_request, 'Service request')
    );
    return NEW;

  elsif TG_OP = 'UPDATE' then
    v_old_status := OLD.status;
    v_new_status := NEW.status;
    if v_old_status <> v_new_status then
      perform public.log_mechanic_job_timeline(
        NEW.id, 'status_changed', v_old_status, v_new_status,
        'Status changed from ' || v_old_status || ' to ' || v_new_status
      );
      -- Entregar «envía» un borrador; cancelar anula lo no contabilizado. Una
      -- factura contabilizada se anula con su reverso en la puerta de
      -- Cancelado (B5.2), no desde aquí.
      if NEW.invoice_id is not null then
        if v_new_status = 'ENTREGADO' then
          update public.sales_invoices
             set status = 'sent', updated_at = now()
           where id = NEW.invoice_id
             and tenant_id = NEW.tenant_id
             and status = 'draft';
        elsif v_new_status = 'CANCELADO' then
          update public.sales_invoices
             set status = 'cancelled', updated_at = now()
           where id = NEW.invoice_id
             and tenant_id = NEW.tenant_id
             and status in ('draft', 'sent');
        end if;
      end if;
    end if;

    -- Un vínculo nuevo a una factura trae sus líneas y su estado.
    if NEW.invoice_id is not null and OLD.invoice_id is null then
      perform public.sync_invoice_items_to_job(NEW.invoice_id);
      perform public.sync_invoice_status_to_job(NEW.invoice_id);
    end if;

    if OLD.diagnosis is distinct from NEW.diagnosis and NEW.diagnosis is not null then
      perform public.log_mechanic_job_timeline(NEW.id, 'diagnosis_added', null, null, 'Diagnosis updated');
    end if;
    if OLD.assigned_to is distinct from NEW.assigned_to then
      perform public.log_mechanic_job_timeline(
        NEW.id, 'assigned', OLD.assigned_technician_name, NEW.assigned_technician_name,
        'Technician assigned'
      );
    end if;
    -- La línea «aprobado» del historial la escribe sólo el comando de la
    -- aprobación (B1.2, R-25).
    if OLD.is_invoiced <> NEW.is_invoiced and NEW.is_invoiced then
      perform public.log_mechanic_job_timeline(NEW.id, 'invoiced', null, NEW.invoice_id::text, 'Job invoiced');
    end if;
    return NEW;

  elsif TG_OP = 'DELETE' then
    if OLD.status in ('EN_CURSO', 'FINALIZADO', 'ENTREGADO') then
      perform public.restore_mechanic_job_inventory(OLD.id);
    end if;
    perform public.delete_mechanic_job_journal_entry(OLD.id);
    return OLD;
  end if;
  return NEW;
end;
$function$;
