-- B5.1 y B5.2 en sombra: las puertas contables del ciclo del trabajo
-- (docs/architecture/ciclo-del-trabajo-por-etapas.md, etapa 5).
--
-- Al pasar a Terminado, Cancelado o Entregado, el registro del cambio anota
-- qué habría hecho la puerta con la factura del trabajo, sin hacerlo:
--   - Terminado confirma la factura (salen del stock los repuestos y queda el
--     asiento); un presupuesto con el sí se convierte antes; sin el sí, queda
--     para «Revisar»;
--   - Cancelado anula la factura con su reverso;
--   - Entregado deja pagado o escrito lo que se debe.
-- Nada de esto mueve stock, asientos ni facturas: es la medida en sombra,
-- como la regla de las etapas (B4.1). Tiene su interruptor por taller,
-- `company_settings.job_accounting_gates_mode` (off, shadow u on; sin fila,
-- shadow); el modo `on` actuará cuando se ensaye contra los cuadres. El
-- disparador nunca frena un cambio de estado.

alter table public.mechanic_job_status_transitions
  add column if not exists accounting_gate text,
  add column if not exists accounting_gate_action text,
  add column if not exists accounting_gate_invoice_status text,
  add column if not exists accounting_gate_mode text;

comment on column public.mechanic_job_status_transitions.accounting_gate is
  'La puerta contable del destino (B5): terminado, cancelado o entregado. Null = el cambio no pasa por una puerta, o fue antes de B5.';
comment on column public.mechanic_job_status_transitions.accounting_gate_action is
  'Lo que la puerta habría hecho con la factura: confirmar, convertir, crear, revisar_sin_si, ya_confirmada, anular, descartar_borrador, deuda_escrita, revisar_borrador, revisar_sin_factura o nada.';
comment on column public.mechanic_job_status_transitions.accounting_gate_invoice_status is
  'Estado de la factura del trabajo en ese momento (sin_factura si no tenía).';
comment on column public.mechanic_job_status_transitions.accounting_gate_mode is
  'Modo de las puertas contables cuando pasó: off, shadow u on.';

-- El modo de las puertas de un taller. Sin fila o con un valor raro: sombra.
create or replace function public.job_accounting_gates_mode(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case
    when setting.value in ('off', 'shadow', 'on') then setting.value
    else 'shadow'
  end
  from (select 1) as one
  left join public.company_settings setting
    on setting.tenant_id = p_tenant_id
   and setting.key = 'job_accounting_gates_mode'
  limit 1
$$;

comment on function public.job_accounting_gates_mode(uuid) is
  'Interruptor de las puertas contables (B5): off, shadow u on, desde company_settings.job_accounting_gates_mode. Sin fila: shadow.';

revoke all on function public.job_accounting_gates_mode(uuid)
  from public, anon, authenticated;

create or replace function public.job_accounting_gates_mode_v1()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.job_accounting_gates_mode(public.user_tenant_id())
  where public.user_tenant_id() is not null
$$;

revoke all on function public.job_accounting_gates_mode_v1() from public, anon;
grant execute on function public.job_accounting_gates_mode_v1() to authenticated;

create or replace function public.job_accounting_gates_set_mode_v1(p_mode text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'job_accounting_gates_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'shadow', 'on') then
    raise exception 'job_accounting_gates_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (v_tenant_id, 'job_accounting_gates_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value,
         updated_at = excluded.updated_at;
  return p_mode;
end;
$$;

revoke all on function public.job_accounting_gates_set_mode_v1(text) from public, anon;
grant execute on function public.job_accounting_gates_set_mode_v1(text) to authenticated;

-- Lo que haría la puerta del estado [p_to_code] con la factura del trabajo,
-- leyendo el trabajo como está. Los estados de factura todavía tienen dos
-- nombres para lo mismo (B5.3): `cancelled`/`cancelado`, `sent`/`enviado`.
create or replace function public.mechanic_job_accounting_gate_action(
  p_tenant_id uuid,
  p_job_id uuid,
  p_to_code text
)
returns table (gate text, action text, invoice_status text)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_invoice_status text;
  v_balance numeric;
  v_has_approval boolean;
  v_code text := upper(btrim(coalesce(p_to_code, '')));
begin
  if v_code not in ('FINALIZADO', 'CANCELADO', 'ENTREGADO') then
    return;
  end if;

  select job.* into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id;
  if not found then
    return;
  end if;

  if v_job.invoice_id is not null then
    select invoice.status, invoice.balance
      into v_invoice_status, v_balance
      from public.sales_invoices invoice
     where invoice.id = v_job.invoice_id
       and invoice.tenant_id = p_tenant_id;
  end if;
  v_invoice_status := case
    when v_job.invoice_id is null then 'sin_factura'
    when v_invoice_status in ('cancelled', 'cancelado') then 'anulada'
    when v_invoice_status in ('sent', 'enviado', 'confirmed', 'overdue') then 'confirmada'
    when v_invoice_status = 'paid' then 'pagada'
    when v_invoice_status = 'draft' then 'borrador'
    else coalesce(v_invoice_status, 'sin_factura')
  end;

  gate := case v_code
    when 'FINALIZADO' then 'terminado'
    when 'CANCELADO' then 'cancelado'
    else 'entregado'
  end;
  invoice_status := v_invoice_status;

  if gate = 'terminado' then
    v_has_approval := exists (
      select 1
        from public.mechanic_job_approvals approval
       where approval.tenant_id = p_tenant_id
         and approval.job_id = p_job_id
         and approval.undone_at is null
    );
    action := case
      when v_invoice_status = 'borrador' then 'confirmar'
      when v_invoice_status in ('confirmada', 'pagada') then 'ya_confirmada'
      when coalesce(v_job.total_cost, 0) <= 0 then 'nada'
      when v_job.workflow_kind = 'quotation'
           and (v_has_approval or v_job.quotation_status = 'approved') then 'convertir'
      when v_job.workflow_kind = 'quotation' then 'revisar_sin_si'
      when v_invoice_status = 'sin_factura' then 'crear'
      else 'nada'
    end;
  elsif gate = 'cancelado' then
    action := case
      when v_invoice_status in ('confirmada', 'pagada') then 'anular'
      when v_invoice_status = 'borrador' then 'descartar_borrador'
      else 'nada'
    end;
  else
    action := case
      when v_invoice_status = 'pagada' then 'nada'
      when v_invoice_status = 'confirmada' then
        case when coalesce(v_balance, 0) > 0 then 'deuda_escrita' else 'nada' end
      when v_invoice_status = 'borrador' then 'revisar_borrador'
      when v_invoice_status = 'sin_factura' and coalesce(v_job.total_cost, 0) > 0
        then 'revisar_sin_factura'
      else 'nada'
    end;
  end if;
  return next;
end;
$$;

comment on function public.mechanic_job_accounting_gate_action(uuid, uuid, text) is
  'B5 en sombra: qué haría la puerta contable de Terminado, Cancelado o Entregado con la factura del trabajo, sin hacerlo.';

revoke all on function public.mechanic_job_accounting_gate_action(uuid, uuid, text)
  from public, anon, authenticated;

-- La puerta se lee con el trabajo como estaba ANTES del cambio: el
-- disparador viejo `handle_mechanic_job_change` (después de la
-- actualización) ya pasa un borrador entregado a «enviado» y deja la factura
-- de un trabajo cancelado en «cancelado». Un disparador previo deja la
-- lectura en la transacción y el del registro la usa. Ninguno frena nada.
create or replace function public.mechanic_jobs_capture_accounting_gate()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_to_code text;
  v_gate record;
begin
  begin
    if new.status_id is distinct from old.status_id
       or new.status is distinct from old.status then
      select status.code
        into v_to_code
        from public.job_statuses status
       where status.id = new.status_id
         and status.tenant_id = new.tenant_id;
      v_to_code := coalesce(v_to_code, upper(new.status));
      select gate_action.gate, gate_action.action, gate_action.invoice_status
        into v_gate
        from public.mechanic_job_accounting_gate_action(
          new.tenant_id, new.id, v_to_code
        ) as gate_action;
      if v_gate.gate is not null then
        perform set_config(
          'vinabike.accounting_gate_' || replace(new.id::text, '-', ''),
          jsonb_build_object(
            'gate', v_gate.gate,
            'action', v_gate.action,
            'invoice_status', v_gate.invoice_status
          )::text,
          true
        );
      end if;
    end if;
  exception when others then
    null;
  end;
  return new;
end;
$$;

revoke all on function public.mechanic_jobs_capture_accounting_gate()
  from public, anon, authenticated;

drop trigger if exists trg_mechanic_jobs_capture_accounting_gate
  on public.mechanic_jobs;
create trigger trg_mechanic_jobs_capture_accounting_gate
  before update of status, status_id on public.mechanic_jobs
  for each row
  execute function public.mechanic_jobs_capture_accounting_gate();

-- El registro anota la puerta. Corre después de
-- `trg_mechanic_job_status_transitions_freeze_stage` (orden alfabético) y
-- nunca frena el cambio.
create or replace function public.mechanic_job_status_transitions_accounting_gate()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_key text;
  v_captured text;
  v_to_code text;
  v_gate record;
begin
  begin
    -- Sólo un cambio que pasa ahora: una fila restaurada de antes de B5 no se
    -- clasifica con el estado de hoy de su trabajo.
    if new.accounting_gate is null
       and new.to_status_id is not null
       and coalesce(new.occurred_at, clock_timestamp())
           >= clock_timestamp() - interval '5 minutes' then
      v_key := 'vinabike.accounting_gate_' || replace(new.job_id::text, '-', '');
      v_captured := nullif(current_setting(v_key, true), '');
      if v_captured is not null then
        new.accounting_gate := v_captured::jsonb->>'gate';
        new.accounting_gate_action := v_captured::jsonb->>'action';
        new.accounting_gate_invoice_status := v_captured::jsonb->>'invoice_status';
        perform set_config(v_key, '', true);
      else
        -- Sin la lectura previa (un camino que inserta sin cambiar el
        -- trabajo), se lee como está.
        select status.code
          into v_to_code
          from public.job_statuses status
         where status.id = new.to_status_id
           and status.tenant_id = new.tenant_id;
        select gate_action.gate, gate_action.action, gate_action.invoice_status
          into v_gate
          from public.mechanic_job_accounting_gate_action(
            new.tenant_id, new.job_id, v_to_code
          ) as gate_action;
        new.accounting_gate := v_gate.gate;
        new.accounting_gate_action := v_gate.action;
        new.accounting_gate_invoice_status := v_gate.invoice_status;
      end if;
      if new.accounting_gate is not null then
        new.accounting_gate_mode := public.job_accounting_gates_mode(new.tenant_id);
      end if;
    end if;
  exception when others then
    -- Un cambio de estado nunca se frena por la sombra.
    null;
  end;
  return new;
end;
$$;

revoke all on function public.mechanic_job_status_transitions_accounting_gate()
  from public, anon, authenticated;

drop trigger if exists trg_mechanic_job_status_transitions_accounting_gate
  on public.mechanic_job_status_transitions;
create trigger trg_mechanic_job_status_transitions_accounting_gate
  before insert on public.mechanic_job_status_transitions
  for each row
  execute function public.mechanic_job_status_transitions_accounting_gate();
