-- Flujo del trabajo, bloque 4, tramo 4: el abono.
--
-- Hoy recibir dinero antes de terminar un trabajo confirma su factura entera ese
-- día: la venta y el stock salen antes de hacer el trabajo, y el formulario queda
-- cerrado para agregar una pieza. Medido en 120 días: 22 de 220 pagos de trabajos
-- entraron antes de terminar, 10 parciales y 12 por el total, en promedio casi
-- tres días antes.
--
-- Con `company_settings.job_deposits_mode = 'on'` (parte en `off`), lo que se
-- cobra con el trabajo en recepción, con el cliente o en el taller es un abono:
-- * el pago es el mismo registro de siempre (`sales_payments`), con su fecha y su
--   medio: la caja, la cartola, el IVA por medio de pago y los ingresos lo ven el
--   día en que entró;
-- * la factura sigue en borrador, sin venta ni stock, y el trabajo se sigue
--   editando;
-- * su asiento deja el dinero en 2140 «Anticipos de Clientes»: se le debe al
--   cliente hasta terminar;
-- * cuando «Terminar» o «Entregar» confirman la factura, cada abono pasa de
--   anticipos a la cuenta por cobrar con su propio asiento
--   (`sales_payment_applications`) y la factura queda pagada o con su saldo;
-- * si la factura del trabajo vuelve a borrador, sus pagos vuelven a ser abonos;
--   antes se borraban.
--
-- El trabajo:
-- * volver al taller reabre la factura si le queda saldo o si todo lo pagado era
--   abono; la que se cobró completa después de terminar no se toca;
-- * cancelar deja el borrador vivo con su abono (`con_abono`): es lo que dice
--   cuánto hay que devolver, y «Revisar» lo muestra;
-- * «Deshacer» repone lo que había.
--
-- Apagado, cada función hace lo mismo que antes.

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.correct_sales_payment(uuid,timestamp with time zone,text,uuid,numeric,timestamp with time zone,text,text,text)', '215bd7cb05f20c9c30d972de7932e818'),
    ('public.create_sales_payment_journal_entry(sales_payments)', '6b457a40fd7a773e88640bb260ef8967'),
    ('public.delete_sales_payment_journal_entry(uuid)', 'b05b8ddf7305dee8946f8297168cea36'),
    ('public.handle_mechanic_job_change()', '012a56e27dffdd53ebb1b33f33b511df'),
    ('public.handle_sales_invoice_change()', 'ec19546e72a313ae3f597101e11ea463'),
    ('public.mechanic_job_invoice_follow_status_internal(uuid,uuid,text,text,text,text,boolean,boolean,text)', 'ac1433d9c52f4ef465962bfa4f9804f0'),
    ('public.mechanic_job_invoice_lock_internal(uuid,uuid)', 'b6127fb4fce904fb06ce0a3ce4df0c19'),
    ('public.recalculate_sales_invoice_settlement(uuid)', '6f5fa0f2169ae8d4d5bb5cc4acb08539'),
    ('public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamp with time zone,text,text,text)', '01b6c9dc975ac8deb88151ae41ac53ae'),
    ('public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', '76627b9cc5355a5f1784056c4b09e5cf')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Cambió desde que se leyó: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. El interruptor
-- ---------------------------------------------------------------------------

create or replace function public.job_deposits_mode(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case when setting.value = 'on' then 'on' else 'off' end
  from (select 1) as one
  left join public.company_settings setting
    on setting.tenant_id = p_tenant_id
   and setting.key = 'job_deposits_mode'
  limit 1
$$;

comment on function public.job_deposits_mode(uuid) is
  'Interruptor de los abonos de un trabajo (bloque 4 del flujo, tramo 4): off u on, desde company_settings.job_deposits_mode. Sin fila: off.';

revoke all on function public.job_deposits_mode(uuid)
  from public, anon, authenticated;

create or replace function public.job_deposits_mode_v1()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.job_deposits_mode(public.user_tenant_id())
  where public.user_tenant_id() is not null
$$;

revoke all on function public.job_deposits_mode_v1() from public, anon;
grant execute on function public.job_deposits_mode_v1() to authenticated;

create or replace function public.job_deposits_set_mode_v1(p_mode text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'job_deposits_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'on') then
    raise exception 'job_deposits_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (v_tenant_id, 'job_deposits_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value,
         updated_at = excluded.updated_at;
  return p_mode;
end;
$$;

revoke all on function public.job_deposits_set_mode_v1(text) from public, anon;
grant execute on function public.job_deposits_set_mode_v1(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Qué es un abono
-- ---------------------------------------------------------------------------

-- Una factura que todavía no movió stock ni contabilidad: la misma lista de
-- `handle_sales_invoice_change`.
create or replace function public.sales_invoice_is_unposted(p_status text)
returns boolean
language sql
immutable
set search_path = public, pg_temp
as $$
  select lower(btrim(coalesce(p_status, 'draft'))) = any (array[
    'draft', 'borrador',
    'sent', 'enviado', 'enviada', 'issued', 'emitido', 'emitida',
    'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada'
  ])
$$;

comment on function public.sales_invoice_is_unposted(text) is
  'Una factura de venta sin efecto en stock ni en contabilidad: borrador, enviada o anulada.';

-- Lo que entra ahora por la factura de un trabajo, ¿es un abono? Sólo mientras
-- el trabajo no está terminado. Una venta suelta se cobra al venderla.
create or replace function public.sales_payment_is_job_deposit_internal(
  p_tenant_id uuid,
  p_invoice_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.job_deposits_mode(p_tenant_id) = 'on'
    and exists (
      select 1
        from public.sales_invoices invoice
        join public.mechanic_jobs job
          on job.tenant_id = invoice.tenant_id
         and job.invoice_id = invoice.id
         and job.deleted_at is null
        left join public.job_statuses status
          on status.id = job.status_id
         and status.tenant_id = job.tenant_id
       where invoice.id = p_invoice_id
         and invoice.tenant_id = p_tenant_id
         and public.sales_invoice_is_unposted(invoice.status)
         and job.workflow_kind <> 'sale'
         and coalesce(status.stage,
               public.job_status_default_stage(upper(btrim(job.status))))
             in ('recepcion', 'con_cliente', 'taller'))
$$;

comment on function public.sales_payment_is_job_deposit_internal(uuid, uuid) is
  'Con los abonos prendidos: lo que se cobre ahora por esta factura es un abono, porque es la de un trabajo sin terminar y sigue sin confirmar.';

-- Todo lo pagado de la factura eran abonos: entró antes de confirmarla.
create or replace function public.sales_invoice_has_only_deposits_internal(
  p_tenant_id uuid,
  p_invoice_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.job_deposits_mode(p_tenant_id) = 'on'
    and exists (
      select 1 from public.sales_payments payment
       where payment.tenant_id = p_tenant_id
         and payment.invoice_id = p_invoice_id
         and payment.deleted_at is null)
    and not exists (
      select 1 from public.sales_payments payment
       where payment.tenant_id = p_tenant_id
         and payment.invoice_id = p_invoice_id
         and payment.deleted_at is null
         and not exists (
           select 1
             from public.journal_entries entry
             join public.journal_lines line
               on line.entry_id = entry.id
              and line.tenant_id = entry.tenant_id
            where entry.tenant_id = payment.tenant_id
              and entry.source_module = 'sales_payments'
              and entry.source_reference = payment.id::text
              and line.account_code = '2140'
              and line.credit_amount > 0))
$$;

comment on function public.sales_invoice_has_only_deposits_internal(uuid, uuid) is
  'La factura tiene pagos y todos eran abonos: entraron antes de confirmarla.';

-- Al confirmar la factura, cada abono deja de ser un anticipo y la paga: un
-- asiento por abono, con la fecha de la factura y nunca antes de que entrara el
-- dinero (una factura confirmada a mano puede llevar una fecha anterior). Sin
-- abonos no hace nada.
create or replace function public.apply_sales_deposits_internal(
  p_tenant_id uuid,
  p_invoice_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_invoice record;
  v_payment record;
  v_entry_id uuid;
  v_deposit_account uuid;
  v_receivable_account uuid;
  v_text text;
begin
  select invoice.invoice_number, invoice.customer_name, invoice.date
    into v_invoice
    from public.sales_invoices invoice
   where invoice.id = p_invoice_id
     and invoice.tenant_id = p_tenant_id;
  if not found then
    return;
  end if;

  for v_payment in
    select payment.id, payment.amount, payment.date
      from public.sales_payments payment
     where payment.tenant_id = p_tenant_id
       and payment.invoice_id = p_invoice_id
       and payment.deleted_at is null
       and exists (
         select 1
           from public.journal_entries entry
           join public.journal_lines line
             on line.entry_id = entry.id
            and line.tenant_id = entry.tenant_id
          where entry.tenant_id = payment.tenant_id
            and entry.source_module = 'sales_payments'
            and entry.source_reference = payment.id::text
            and line.account_code = '2140'
            and line.credit_amount > 0)
       and not exists (
         select 1
           from public.journal_entries entry
          where entry.tenant_id = payment.tenant_id
            and entry.source_module = 'sales_payment_applications'
            and entry.source_reference = payment.id::text)
     order by payment.date, payment.id
  loop
    v_deposit_account := coalesce(v_deposit_account, public.ensure_account(
      p_tenant_id, '2140', 'Anticipos de Clientes', 'liability', 'currentLiability',
      'Abonos recibidos antes de terminar el trabajo', null));
    v_receivable_account := coalesce(v_receivable_account, public.ensure_account(
      p_tenant_id, '1130', 'Cuentas por Cobrar Comerciales', 'asset', 'currentAsset',
      'Cuentas por cobrar a clientes', null));
    v_entry_id := gen_random_uuid();
    v_text := format('Abono aplicado a la factura %s - %s',
      v_invoice.invoice_number, coalesce(nullif(v_invoice.customer_name, ''), 'Cliente'));

    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type,
      source_module, source_reference, source_document_type, source_document_id,
      status, total_debit, total_credit, created_at, updated_at
    ) values (
      v_entry_id, p_tenant_id,
      public.get_next_document_number(p_tenant_id, 'journal_entry'),
      greatest(coalesce(v_invoice.date, now()), v_payment.date), v_text, 'payment',
      'sales_payment_applications', v_payment.id::text,
      'sales_payment_application', v_payment.id,
      'posted', v_payment.amount, v_payment.amount, now(), now());
    insert into public.journal_lines (
      id, tenant_id, entry_id, account_id, account_code, account_name,
      description, debit_amount, credit_amount, created_at, updated_at
    ) values
      (gen_random_uuid(), p_tenant_id, v_entry_id, v_deposit_account, '2140',
       'Anticipos de Clientes', v_text, v_payment.amount, 0, now(), now()),
      (gen_random_uuid(), p_tenant_id, v_entry_id, v_receivable_account, '1130',
       'Cuentas por Cobrar Comerciales', v_text, 0, v_payment.amount, now(), now());
  end loop;
end;
$$;

comment on function public.apply_sales_deposits_internal(uuid, uuid) is
  'Al confirmar una factura: cada abono pasa de «Anticipos de Clientes» (2140) a la cuenta por cobrar (1130), con un asiento `sales_payment_applications` por pago. La llama `handle_sales_invoice_change`.';

-- Al revés: la factura del trabajo dejó de estar confirmada y lo pagado vuelve a
-- ser un anticipo. Un abono sólo pierde su aplicación; un cobro hecho después de
-- confirmarla rehace su asiento contra la cuenta de anticipos.
create or replace function public.sales_payments_to_deposits_internal(
  p_tenant_id uuid,
  p_invoice_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_payment public.sales_payments%rowtype;
begin
  for v_payment in
    select payment.*
      from public.sales_payments payment
     where payment.tenant_id = p_tenant_id
       and payment.invoice_id = p_invoice_id
       and payment.deleted_at is null
     order by payment.date, payment.id
  loop
    if exists (
         select 1
           from public.journal_entries entry
           join public.journal_lines line
             on line.entry_id = entry.id
            and line.tenant_id = entry.tenant_id
          where entry.tenant_id = p_tenant_id
            and entry.source_module = 'sales_payments'
            and entry.source_reference = v_payment.id::text
            and line.account_code = '2140'
            and line.credit_amount > 0) then
      delete from public.journal_entries
       where tenant_id = p_tenant_id
         and source_module = 'sales_payment_applications'
         and source_reference = v_payment.id::text;
    else
      perform public.delete_sales_payment_journal_entry(v_payment.id);
      perform public.create_sales_payment_journal_entry(v_payment);
    end if;
  end loop;
end;
$$;

comment on function public.sales_payments_to_deposits_internal(uuid, uuid) is
  'La factura de un trabajo vuelve a borrador: sus pagos quedan como abonos, en «Anticipos de Clientes» (2140). La llama `handle_sales_invoice_change`.';

revoke all on function public.sales_invoice_is_unposted(text)
  from public, anon, authenticated;
revoke all on function public.sales_payment_is_job_deposit_internal(uuid, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.sales_invoice_has_only_deposits_internal(uuid, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.apply_sales_deposits_internal(uuid, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.sales_payments_to_deposits_internal(uuid, uuid)
  from public, anon, authenticated, service_role;

-- El candado del trabajo: un borrador con abonos sigue abierto.
CREATE OR REPLACE FUNCTION public.mechanic_job_invoice_lock_internal(p_tenant_id uuid, p_invoice_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select case
    when invoice.id is null then null
    -- Con los abonos prendidos, una factura sin confirmar no la cierra su abono.
    when public.job_deposits_mode(p_tenant_id) = 'on'
         and lower(coalesce(invoice.status, 'draft')) = any (array[
           'draft', 'borrador', 'sent', 'enviado', 'enviada', 'issued',
           'emitido', 'emitida'
         ])
         and not exists (
           select 1
             from public.sales_credit_notes note
            where note.sales_invoice_id = invoice.id
              and note.tenant_id = invoice.tenant_id
              and note.status = 'posted'
         ) then null
    when lower(coalesce(invoice.status, '')) in ('paid', 'pagado', 'pagada')
         or coalesce(invoice.paid_amount, 0) > 0
         or exists (
           select 1
             from public.sales_payments payment
            where payment.invoice_id = invoice.id
              and payment.tenant_id = invoice.tenant_id
              and payment.deleted_at is null
              and coalesce(payment.amount, 0) > 0
         ) then 'paid'
    when lower(coalesce(invoice.status, 'draft')) <> all (array[
           'draft', 'borrador', 'sent', 'enviado', 'enviada', 'issued',
           'emitido', 'emitida', 'cancelled', 'cancelado', 'cancelada',
           'anulado', 'anulada'
         ])
         or exists (
           select 1
             from public.sales_credit_notes note
            where note.sales_invoice_id = invoice.id
              and note.tenant_id = invoice.tenant_id
              and note.status = 'posted'
         ) then 'posted'
  end
  from (select 1) as one
  left join public.sales_invoices invoice
    on invoice.id = p_invoice_id
   and invoice.tenant_id = p_tenant_id
$function$;

-- ---------------------------------------------------------------------------
-- 3. El pago: su asiento, su corrección y el comando de cobro
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_sales_payment_journal_entry(p_payment sales_payments)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_invoice record;
  v_entry_id uuid := gen_random_uuid();
  v_exists boolean;
  v_payment_method record;
  v_cash_account_id uuid;
  v_cash_account_code text;
  v_cash_account_name text;
  v_receivable_account_id uuid;
  v_receivable_account_code text := '1130';
  v_receivable_account_name text := 'Cuentas por Cobrar Comerciales';
  v_description text;
  v_tenant_id uuid;
  v_is_deposit boolean;
begin
  if p_payment.invoice_id is null then
    return;
  end if;

  if p_payment.deleted_at is not null then
    return;
  end if;

  v_tenant_id := p_payment.tenant_id;

  if v_tenant_id is null then
    return;
  end if;

  select exists (
    select 1
    from public.journal_entries
    where source_module = 'sales_payments'
      and source_reference = p_payment.id::text
      and tenant_id = v_tenant_id
  ) into v_exists;

  if v_exists then
    return;
  end if;

  select id, invoice_number, customer_name, total, status
    into v_invoice
    from public.sales_invoices
   where id = p_payment.invoice_id;

  if not found then
    return;
  end if;

  select pm.id, pm.code, pm.name, a.id as account_id, a.code as account_code, a.name as account_name
    into v_payment_method
    from public.payment_methods pm
    join public.accounts a on a.id = pm.account_id
   where pm.id = p_payment.payment_method_id;

  if not found then
    raise exception 'Payment method not found for payment %', p_payment.id;
  end if;

  v_cash_account_id := v_payment_method.account_id;
  v_cash_account_code := v_payment_method.account_code;
  v_cash_account_name := v_payment_method.account_name;

  -- Con la factura de un trabajo todavía sin confirmar no hay una venta que
  -- cobrar: es un abono, y se le debe al cliente hasta terminar (bloque 4 del
  -- flujo, tramo 4). Al confirmarla pasa a la cuenta por cobrar
  -- (`apply_sales_deposits_internal`).
  v_is_deposit := public.sales_invoice_is_unposted(v_invoice.status)
    and exists (
      select 1
        from public.mechanic_jobs job
       where job.tenant_id = v_tenant_id
         and job.invoice_id = p_payment.invoice_id);
  if v_is_deposit then
    v_receivable_account_code := '2140';
    v_receivable_account_name := 'Anticipos de Clientes';
    v_receivable_account_id := public.ensure_account(
      v_tenant_id,
      '2140',
      'Anticipos de Clientes',
      'liability',
      'currentLiability',
      'Abonos recibidos antes de terminar el trabajo',
      null
    );
  else
    v_receivable_account_id := public.ensure_account(
      v_tenant_id,
      '1130',
      'Cuentas por Cobrar Comerciales',
      'asset',
      'currentAsset',
      'Cuentas por cobrar a clientes',
      null
    );
  end if;

  v_description := format(
    case when v_is_deposit then 'Abono factura %s - %s' else 'Pago factura %s - %s' end,
    coalesce(v_invoice.invoice_number, v_invoice.id::text),
    v_payment_method.name
  );

  insert into public.journal_entries (
    id,
    tenant_id,
    entry_number,
    entry_date,
    description,
    type,
    source_module,
    source_reference,
    status,
    total_debit,
    total_credit,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    v_tenant_id,
    public.get_next_document_number(v_tenant_id, 'journal_entry'),
    coalesce(p_payment.date, now()),
    v_description,
    'payment',
    'sales_payments',
    p_payment.id::text,
    'posted',
    p_payment.amount,
    p_payment.amount,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_cash_account_id,
    v_cash_account_code,
    v_cash_account_name,
    format('Cobro a %s', coalesce(v_invoice.customer_name, 'Cliente')),
    p_payment.amount,
    0,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_receivable_account_id,
    v_receivable_account_code,
    v_receivable_account_name,
    format(case when v_is_deposit then 'Anticipo del cliente, factura %s'
                else 'Cancelación factura %s' end,
           coalesce(v_invoice.invoice_number, v_invoice.id::text)),
    0,
    p_payment.amount,
    now(),
    now()
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.delete_sales_payment_journal_entry(p_payment_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_payment_id is null then
    return;
  end if;

  delete from public.journal_entries
   where source_module in ('sales_payments', 'sales_payment_applications')
     and source_reference = p_payment_id::text;
end;
$function$;

CREATE OR REPLACE FUNCTION public.recalculate_sales_invoice_settlement(p_invoice_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare v_invoice public.sales_invoices%rowtype;v_paid numeric;v_credit numeric;v_refunded numeric;v_net_paid numeric;v_effective numeric;v_balance numeric;v_customer_credit numeric;v_status text;v_unpaid_warranty boolean;v_waits_for_job boolean:=false;
begin
 select * into v_invoice from public.sales_invoices where id=p_invoice_id for update;if not found then return;end if;
 select public.clp_round(coalesce(sum(amount),0))into v_paid from public.sales_payments where invoice_id=p_invoice_id and deleted_at is null;
 select public.clp_round(coalesce(sum(total_amount),0))into v_credit from public.sales_credit_notes where sales_invoice_id=p_invoice_id and status='posted';
 select public.clp_round(coalesce(sum(amount),0))into v_refunded from public.sales_customer_refunds where sales_invoice_id=p_invoice_id and status='posted';
 v_net_paid:=greatest(v_paid-v_refunded,0);v_effective:=greatest(public.clp_round(v_invoice.total)-v_credit,0);v_balance:=greatest(v_effective-v_net_paid,0);v_customer_credit:=greatest(v_net_paid-v_effective,0);
 -- El respaldo en $0 de una garantía cubierta no lo paga nadie. Con crédito
 -- 0 >= total 0 quedaba «pagada», y la guardia de garantías lee ese estado
 -- como un pago y rechaza la entrega del trabajo (PG-00749, 2026-12-09).
 v_unpaid_warranty:=v_paid=0 and v_credit=0 and public.clp_round(v_invoice.total)=0 and exists(select 1 from public.mechanic_jobs job where job.tenant_id=v_invoice.tenant_id and job.invoice_id=v_invoice.id and job.job_type='warranty'and job.warranty_outcome='covered');
 -- Un abono no confirma la factura de un trabajo: la confirma terminarlo.
 if lower(v_invoice.status)in('sent','enviado','enviada','issued','emitido','emitida')then
  v_waits_for_job:=public.job_deposits_mode(v_invoice.tenant_id)='on'and exists(select 1 from public.mechanic_jobs job where job.tenant_id=v_invoice.tenant_id and job.invoice_id=v_invoice.id);
 end if;
 if lower(v_invoice.status)in('cancelled','cancelado','cancelada','anulado','anulada')then v_status:=v_invoice.status;
 elsif lower(v_invoice.status)in('draft','borrador')or v_waits_for_job then v_status:=v_invoice.status;
 elsif v_balance=0 and(v_paid>0 or(v_credit>=public.clp_round(v_invoice.total)and not v_unpaid_warranty))then v_status:='paid';elsif v_net_paid>0 then v_status:='confirmed';else v_status:=case when lower(v_invoice.status)in('paid','pagado','pagada')then'confirmed'else v_invoice.status end;end if;
 update public.sales_invoices set paid_amount=v_paid,refunded_amount=v_refunded,credited_amount=v_credit,balance=v_balance,customer_credit_balance=v_customer_credit,status=v_status,updated_at=now()where id=p_invoice_id;
 perform public.sync_invoice_status_to_job(p_invoice_id);
end;$function$;

CREATE OR REPLACE FUNCTION public.register_sales_payment_with_invoice_tax(p_invoice_id uuid, p_payment_method_id uuid, p_idempotency_key text, p_amount numeric, p_date timestamp with time zone, p_reference text, p_notes text, p_tax_treatment text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid;
  v_invoice public.sales_invoices%rowtype;
  v_existing public.sales_payments%rowtype;
  v_payment public.sales_payments%rowtype;
  v_receipt public.sales_payment_command_receipts%rowtype;
  v_key text := btrim(coalesce(p_idempotency_key, ''));
  v_reference text := nullif(btrim(coalesce(p_reference, '')), '');
  v_notes text := nullif(btrim(coalesce(p_notes, '')), '');
  v_amount numeric := public.clp_round(p_amount);
  v_existing_paid numeric := 0;
  v_status text;
  v_payload jsonb;
  v_payload_hash text;
  v_response jsonb;
  v_is_deposit boolean := false;
begin
  if v_actor is null then
    raise exception 'Authenticated payment operator is required'
      using errcode = '42501';
  end if;

  select profile.tenant_id
    into v_tenant
    from public.user_profiles profile
   where profile.user_id = v_actor
     and profile.is_active is true;
  perform public.assert_sales_payment_access(v_tenant);

  if p_tax_treatment not in ('no_tax', 'tax_included') then
    raise exception 'Tratamiento tributario inválido.';
  end if;
  if v_key = '' or length(v_key) > 128 then
    raise exception 'La clave idempotente del pago es obligatoria y admite hasta 128 caracteres.';
  end if;
  if v_amount <= 0 then
    raise exception 'El monto del pago debe ser mayor a cero.';
  end if;
  if p_date is null then
    raise exception 'La fecha del pago es obligatoria.';
  end if;
  if length(coalesce(v_reference, '')) > 512 then
    raise exception 'La referencia del pago admite hasta 512 caracteres.';
  end if;
  if length(coalesce(v_notes, '')) > 4000 then
    raise exception 'Las notas del pago admiten hasta 4000 caracteres.';
  end if;

  v_payload := jsonb_build_object(
    'invoice_id', p_invoice_id,
    'payment_method_id', p_payment_method_id,
    'amount_clp', v_amount,
    'date_epoch', extract(epoch from p_date),
    'reference', v_reference,
    'notes', v_notes,
    'tax_treatment', p_tax_treatment
  );
  v_payload_hash := encode(
    extensions.digest(v_payload::text, 'sha256'),
    'hex'
  );

  perform pg_advisory_xact_lock(
    hashtextextended(v_tenant::text || ':sales-payment:' || v_key, 0)
  );

  select * into v_receipt
    from public.sales_payment_command_receipts receipt
   where receipt.tenant_id = v_tenant
     and receipt.idempotency_key = v_key;
  if found then
    if v_receipt.payload_hash is distinct from v_payload_hash then
      raise exception 'La clave idempotente ya fue usada con otro contenido de pago.'
        using errcode = '23000';
    end if;
    return v_receipt.response_snapshot || jsonb_build_object('replayed', true);
  end if;

  select * into v_existing
    from public.sales_payments payment
   where payment.tenant_id = v_tenant
     and payment.idempotency_key = v_key;
  if found then
    if v_existing.invoice_id is distinct from p_invoice_id
       or v_existing.payment_method_id is distinct from p_payment_method_id
       or public.clp_round(v_existing.amount) is distinct from v_amount
       or v_existing.date is distinct from p_date
       or nullif(btrim(coalesce(v_existing.reference, '')), '')
            is distinct from v_reference
       or nullif(btrim(coalesce(v_existing.notes, '')), '')
            is distinct from v_notes
       or v_existing.tax_treatment is distinct from p_tax_treatment then
      raise exception 'La clave idempotente ya fue usada con otro contenido de pago.'
        using errcode = '23000';
    end if;

    v_response := jsonb_build_object(
      'payment', to_jsonb(v_existing),
      'invoice_id', v_existing.invoice_id,
      'replayed', false
    );
    insert into public.sales_payment_command_receipts(
      tenant_id, idempotency_key, payload_hash, payload_snapshot,
      response_snapshot, invoice_id, payment_id, created_by
    ) values (
      v_tenant, v_key, v_payload_hash, v_payload,
      v_response, v_existing.invoice_id, v_existing.id, v_actor
    );
    return v_response || jsonb_build_object('replayed', true);
  end if;

  select * into v_invoice
    from public.sales_invoices invoice
   where invoice.id = p_invoice_id
     and invoice.tenant_id = v_tenant
   for update;
  if not found then
    raise exception 'Factura no encontrada para el tenant activo.'
      using errcode = '42501';
  end if;

  if lower(v_invoice.status) in (
    'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada'
  ) then
    raise exception 'No se puede pagar una factura anulada.';
  end if;

  if not exists (
    select 1
      from public.payment_methods method
     where method.id = p_payment_method_id
       and method.tenant_id = v_tenant
       and coalesce(method.is_active, true)
  ) then
    raise exception 'Medio de pago no encontrado o inactivo para el tenant activo.';
  end if;

  select public.clp_round(coalesce(sum(payment.amount), 0))
    into v_existing_paid
    from public.sales_payments payment
   where payment.invoice_id = v_invoice.id
     and payment.tenant_id = v_tenant
     and payment.deleted_at is null;

  if v_amount > public.clp_round(
    greatest(v_invoice.total - v_existing_paid, 0)
  ) then
    raise exception 'El pago excede el saldo pendiente de la factura de venta.';
  end if;

  -- Antes de terminar el trabajo lo que entra es un abono: la factura sigue en
  -- borrador, sin venta ni stock, y la confirma «Terminar» o «Entregar».
  v_is_deposit := public.sales_payment_is_job_deposit_internal(v_tenant, v_invoice.id);

  v_status := case
    when v_is_deposit then v_invoice.status
    when lower(v_invoice.status) in (
      'draft', 'borrador', 'sent', 'enviado', 'enviada',
      'issued', 'emitido', 'emitida'
    ) then 'confirmed'
    else v_invoice.status
  end;

  perform set_config('app.inventory_idempotency_key', v_key, true);
  perform set_config('app.payment_tax_command', 'true', true);
  -- The document keeps the classification its first payment gave it: that is
  -- the default the next payment starts from, and what an unpaid balance is
  -- worth. It is no longer the authority over IVA already recognised, which
  -- lives on each payment row.
  update public.sales_invoices
     set tax_treatment = case
           when v_existing_paid > 0 then tax_treatment
           else p_tax_treatment
         end,
         status = v_status,
         updated_at = clock_timestamp()
   where id = v_invoice.id;
  perform set_config('app.payment_tax_command', '', true);

  insert into public.sales_payments (
    tenant_id, invoice_id, invoice_reference, payment_method_id,
    idempotency_key, amount, date, reference, notes, tax_treatment
  ) values (
    v_tenant, v_invoice.id, v_invoice.invoice_number, p_payment_method_id,
    v_key, v_amount, p_date, v_reference, v_notes, p_tax_treatment
  ) returning * into v_payment;

  v_response := jsonb_build_object(
    'payment', to_jsonb(v_payment),
    'invoice_id', v_invoice.id,
    'deposit', v_is_deposit,
    'replayed', false
  );
  insert into public.sales_payment_command_receipts(
    tenant_id, idempotency_key, payload_hash, payload_snapshot,
    response_snapshot, invoice_id, payment_id, created_by
  ) values (
    v_tenant, v_key, v_payload_hash, v_payload,
    v_response, v_invoice.id, v_payment.id, v_actor
  );

  perform set_config('app.inventory_idempotency_key', '', true);
  return v_response;
exception
  when others then
    perform set_config('app.payment_tax_command', '', true);
    perform set_config('app.inventory_idempotency_key', '', true);
    raise;
end;
$function$;

CREATE OR REPLACE FUNCTION public.correct_sales_payment(p_payment_id uuid, p_expected_updated_at timestamp with time zone, p_operation_key text, p_payment_method_id uuid, p_amount numeric, p_date timestamp with time zone, p_reference text, p_notes text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid;
  v_role text;
  v_permissions jsonb := '{}'::jsonb;
  v_active_profile_count integer;
  v_key text := nullif(btrim(p_operation_key), '');
  v_reference text := nullif(btrim(coalesce(p_reference, '')), '');
  v_notes text := nullif(btrim(coalesce(p_notes, '')), '');
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_amount numeric := public.clp_round(p_amount);
  v_payload jsonb;
  v_payload_hash text;
  v_receipt public.sales_payment_edit_events%rowtype;
  v_before public.sales_payments%rowtype;
  v_saved public.sales_payments%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_source text;
  v_source_managed boolean;
  v_financial_changed boolean;
  v_reference_changed boolean;
  v_notes_changed boolean;
  v_prior_journal_count integer;
  v_prior_journal_id uuid;
  v_prior_journal_balanced boolean;
  v_current_journal_count integer;
  v_current_journal_id uuid;
  v_current_journal_balanced boolean;
  v_line_debit numeric;
  v_line_credit numeric;
  v_method_debit_count integer;
  v_receivable_credit_count integer;
  v_trace_operation_id uuid;
  v_stock_movement_count integer;
  v_expected_net numeric;
  v_expected_iva numeric;
  v_event_id uuid := gen_random_uuid();
  v_event_created_at timestamptz := clock_timestamp();
  v_event_snapshot jsonb;
  v_result jsonb;
begin
  select count(*)::integer
    into v_active_profile_count
    from public.user_profiles profile
   where profile.user_id = v_actor
     and profile.is_active is true;

  if v_actor is null or v_active_profile_count <> 1 then
    raise exception 'Exactly one active employee tenant is required'
      using errcode = 'insufficient_privilege';
  end if;

  select profile.tenant_id, profile.role,
         coalesce(profile.permissions, '{}'::jsonb)
    into v_tenant, v_role, v_permissions
    from public.user_profiles profile
   where profile.user_id = v_actor
     and profile.is_active is true;

  perform public.assert_sales_payment_access(v_tenant);

  if v_key is null or length(v_key) > 128 then
    raise exception 'A valid payment correction operation key is required';
  end if;
  if p_payment_id is null or p_expected_updated_at is null then
    raise exception 'Payment id and expected updated_at are required';
  end if;
  if p_payment_method_id is null then
    raise exception 'Payment method is required';
  end if;
  if p_amount is null or v_amount <= 0 then
    raise exception 'Payment amount must be greater than zero';
  end if;
  if p_date is null then
    raise exception 'Payment date is required';
  end if;
  if v_reason is null or length(v_reason) < 3 or length(v_reason) > 1000 then
    raise exception 'A correction reason between 3 and 1000 characters is required';
  end if;
  if length(coalesce(v_reference, '')) > 512 then
    raise exception 'Payment reference allows at most 512 characters';
  end if;
  if length(coalesce(v_notes, '')) > 4000 then
    raise exception 'Payment notes allow at most 4000 characters';
  end if;

  v_payload := jsonb_build_object(
    'payment_id', p_payment_id,
    'expected_updated_at', p_expected_updated_at,
    'payment_method_id', p_payment_method_id,
    'amount_clp', v_amount,
    'date', p_date,
    'reference', v_reference,
    'notes', v_notes,
    'reason', v_reason
  );
  v_payload_hash := encode(
    extensions.digest(v_payload::text, 'sha256'),
    'hex'
  );

  perform pg_advisory_xact_lock(hashtextextended(
    v_tenant::text || ':sales-payment-correction:' || v_key,
    0
  ));

  select * into v_receipt
    from public.sales_payment_edit_events event
   where event.tenant_id = v_tenant
     and event.operation_key = v_key;
  if found then
    if v_receipt.request_hash is distinct from v_payload_hash then
      raise exception 'Payment correction key was already used with different content'
        using errcode = 'integrity_constraint_violation';
    end if;
    return v_receipt.response_snapshot || jsonb_build_object('replayed', true);
  end if;

  select * into v_before
    from public.sales_payments payment
   where payment.id = p_payment_id
     and payment.tenant_id = v_tenant
   for update;
  if not found then
    raise exception 'Payment not found for the active tenant'
      using errcode = 'insufficient_privilege';
  end if;

  if v_before.updated_at is distinct from p_expected_updated_at then
    raise exception 'Payment was modified after this form was loaded'
      using errcode = 'serialization_failure';
  end if;
  if v_before.deleted_at is not null then
    raise exception 'Deleted payments cannot be corrected'
      using errcode = 'check_violation';
  end if;

  select * into v_invoice
    from public.sales_invoices invoice
   where invoice.id = v_before.invoice_id
     and invoice.tenant_id = v_tenant
   for update;
  if not found then
    raise exception 'Payment invoice is missing or belongs to another tenant'
      using errcode = 'foreign_key_violation';
  end if;
  if lower(coalesce(v_invoice.status, '')) in (
    'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada'
  ) then
    raise exception 'Payments on cancelled invoices cannot be corrected'
      using errcode = 'check_violation';
  end if;
  if v_before.tax_treatment not in ('no_tax', 'tax_included') then
    raise exception 'Payment tax classification requires accounting review before correction'
      using errcode = 'check_violation';
  end if;

  v_source := coalesce(nullif(btrim(v_invoice.source), ''), 'manual_sale');
  v_source_managed := v_source in ('pos', 'ecommerce', 'quick_sale')
    or exists (
      select 1
        from public.online_orders orders
       where orders.tenant_id = v_tenant
         and (
           orders.manual_payment_id = v_before.id
           or orders.sales_invoice_id = v_before.invoice_id
         )
    )
    or lower(coalesce(v_before.idempotency_key, ''))
         ~ '^(mercadopago|online_order|provider)[_:]';

  v_financial_changed :=
    p_payment_method_id is distinct from v_before.payment_method_id
    or v_amount is distinct from public.clp_round(v_before.amount)
    or p_date is distinct from v_before.date;
  v_reference_changed := v_reference is distinct from
    nullif(btrim(coalesce(v_before.reference, '')), '');
  v_notes_changed := v_notes is distinct from
    nullif(btrim(coalesce(v_before.notes, '')), '');

  if not v_financial_changed
     and not v_reference_changed
     and not v_notes_changed then
    raise exception 'Payment correction contains no changes'
      using errcode = 'check_violation';
  end if;

  if v_source_managed
     and (v_financial_changed or v_reference_changed) then
    raise exception 'Source-managed payments allow notes-only corrections; use the source correction workflow for financial or reference changes'
      using errcode = 'check_violation';
  end if;

  if v_financial_changed
     and v_role not in ('admin', 'manager', 'accountant')
     and coalesce(v_permissions->'access_accounting', 'false'::jsonb)
           is distinct from 'true'::jsonb then
    raise exception 'Financial payment corrections require accounting authorization'
      using errcode = 'insufficient_privilege';
  end if;

  if not exists (
    select 1
      from public.payment_methods method
     where method.id = p_payment_method_id
       and method.tenant_id = v_tenant
       and (
         p_payment_method_id = v_before.payment_method_id
         or method.is_active is true
       )
  ) then
    raise exception 'Payment method is unavailable for the current tenant'
      using errcode = 'insufficient_privilege';
  end if;

  select count(*)::integer,
         (array_agg(entry.id order by entry.created_at, entry.id))[1],
         coalesce(bool_and(
           public.clp_round(entry.total_debit)
             = public.clp_round(v_before.amount)
           and public.clp_round(entry.total_credit)
             = public.clp_round(v_before.amount)
           and lower(entry.status) = 'posted'
         ), false)
    into v_prior_journal_count, v_prior_journal_id,
         v_prior_journal_balanced
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'sales_payments'
     and entry.source_reference = v_before.id::text;

  if v_prior_journal_count <> 1 or not v_prior_journal_balanced then
    raise exception 'Payment current journal requires accounting review before correction'
      using errcode = 'check_violation';
  end if;

  perform set_config('app.sales_payment_correction_command', 'true', true);
  perform set_config('app.inventory_idempotency_key', v_key, true);
  perform set_config(
    'app.journal_supersession_reason',
    'sales_payment_audited_correction',
    true
  );

  update public.sales_payments payment
     set payment_method_id = p_payment_method_id,
         amount = v_amount,
         date = p_date,
         reference = v_reference,
         notes = v_notes,
         updated_at = clock_timestamp()
   where payment.id = v_before.id
     and payment.tenant_id = v_tenant
  returning * into v_saved;

  if v_saved.tenant_id is distinct from v_before.tenant_id
     or v_saved.invoice_id is distinct from v_before.invoice_id
     or v_saved.idempotency_key is distinct from v_before.idempotency_key
     or v_saved.created_at is distinct from v_before.created_at
     or v_saved.deleted_at is distinct from v_before.deleted_at
     or v_saved.deleted_by is distinct from v_before.deleted_by
     or v_saved.invoice_reference is distinct from coalesce(
       v_before.invoice_reference,
       v_invoice.invoice_number
     )
     or v_saved.tax_treatment is distinct from v_before.tax_treatment then
    raise exception 'Payment identity changed during correction'
      using errcode = 'check_violation';
  end if;

  if v_before.tax_treatment = 'tax_included' then
    v_expected_net := public.clp_round(v_saved.amount / 1.19);
    v_expected_iva := public.clp_round(v_saved.amount) - v_expected_net;
  else
    v_expected_net := public.clp_round(v_saved.amount);
    v_expected_iva := 0;
  end if;
  if public.clp_round(v_saved.net_amount) is distinct from v_expected_net
     or public.clp_round(v_saved.iva_amount) is distinct from v_expected_iva then
    raise exception 'Payment tax mirrors do not reconcile after correction'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer,
         (array_agg(entry.id order by entry.created_at, entry.id))[1],
         coalesce(bool_and(
           public.clp_round(entry.total_debit)
             = public.clp_round(v_saved.amount)
           and public.clp_round(entry.total_credit)
             = public.clp_round(v_saved.amount)
           and lower(entry.status) = 'posted'
         ), false)
    into v_current_journal_count, v_current_journal_id,
         v_current_journal_balanced
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'sales_payments'
     and entry.source_reference = v_saved.id::text;

  if v_current_journal_count <> 1 or not v_current_journal_balanced then
    raise exception 'Payment correction did not leave exactly one balanced current journal'
      using errcode = 'check_violation';
  end if;

  select public.clp_round(coalesce(sum(line.debit_amount), 0)),
         public.clp_round(coalesce(sum(line.credit_amount), 0)),
         count(*) filter (
           where line.account_id = method.account_id
             and public.clp_round(line.debit_amount)
                   = public.clp_round(v_saved.amount)
             and public.clp_round(line.credit_amount) = 0
         )::integer,
         count(*) filter (
           -- Un abono (la factura del trabajo sin confirmar) va a anticipos.
           where line.account_code in ('1130', '2140')
             and public.clp_round(line.credit_amount)
                   = public.clp_round(v_saved.amount)
             and public.clp_round(line.debit_amount) = 0
         )::integer
    into v_line_debit, v_line_credit, v_method_debit_count,
         v_receivable_credit_count
    from public.journal_lines line
    cross join public.payment_methods method
   where line.entry_id = v_current_journal_id
     and line.tenant_id = v_tenant
     and method.id = v_saved.payment_method_id
     and method.tenant_id = v_tenant;

  if v_line_debit is distinct from public.clp_round(v_saved.amount)
     or v_line_credit is distinct from public.clp_round(v_saved.amount)
     or v_method_debit_count <> 1
     or v_receivable_credit_count <> 1 then
    raise exception 'Payment journal lines do not reconcile to cash and accounts receivable'
      using errcode = 'check_violation';
  end if;

  select operation.id into v_trace_operation_id
    from public.inventory_accounting_operations operation
   where operation.tenant_id = v_tenant
     and operation.operation_key = format(
       'sales_payment:%s:update:%s',
       v_saved.id,
       v_key
     )
     and operation.document_type = 'sales_payment'
     and operation.document_id = v_saved.id
     and operation.action = 'update'
     and operation.outcome = 'completed';
  if not found then
    raise exception 'Completed payment correction trace was not recorded'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer into v_stock_movement_count
    from public.stock_movements movement
   where movement.tenant_id = v_tenant
     and movement.operation_id = v_trace_operation_id;
  if v_stock_movement_count <> 0 then
    raise exception 'Payment correction created an inventory movement'
      using errcode = 'check_violation';
  end if;

  if v_financial_changed then
    if v_current_journal_id = v_prior_journal_id then
      raise exception 'Financial payment correction did not supersede its journal'
        using errcode = 'check_violation';
    end if;
    if not exists (
      select 1
        from public.journal_supersession_evidence evidence
       where evidence.tenant_id = v_tenant
         and evidence.journal_entry_id = v_prior_journal_id
         and evidence.operation_id = v_trace_operation_id
         and evidence.source_module = 'sales_payments'
         and evidence.source_reference = v_saved.id::text
         and evidence.captured_reason = 'sales_payment_audited_correction'
    ) then
      raise exception 'Superseded payment journal evidence was not preserved'
        using errcode = 'check_violation';
    end if;
  elsif v_current_journal_id is distinct from v_prior_journal_id then
    raise exception 'Metadata-only payment correction replaced its journal'
      using errcode = 'check_violation';
  end if;

  v_event_snapshot := jsonb_build_object(
    'id', v_event_id,
    'tenant_id', v_tenant,
    'payment_id', v_saved.id,
    'invoice_id', v_saved.invoice_id,
    'operation_key', v_key,
    'reason', v_reason,
    'source', v_source,
    'source_managed', v_source_managed,
    'financial_fields_changed', v_financial_changed,
    'trace_operation_id', v_trace_operation_id,
    'prior_journal_entry_id', v_prior_journal_id,
    'current_journal_entry_id', v_current_journal_id,
    'created_by', v_actor,
    'created_at', v_event_created_at
  );
  v_result := jsonb_build_object(
    'payment', to_jsonb(v_saved),
    'event', v_event_snapshot,
    'replayed', false
  );

  insert into public.sales_payment_edit_events (
    id, tenant_id, payment_id, invoice_id, operation_key,
    request_hash, request_snapshot, reason, source, source_managed,
    financial_fields_changed, before_snapshot, after_snapshot,
    trace_operation_id, prior_journal_entry_id, current_journal_entry_id,
    response_snapshot, created_by, created_at
  ) values (
    v_event_id, v_tenant, v_saved.id, v_saved.invoice_id, v_key,
    v_payload_hash, v_payload, v_reason, v_source, v_source_managed,
    v_financial_changed, to_jsonb(v_before), to_jsonb(v_saved),
    v_trace_operation_id, v_prior_journal_id, v_current_journal_id,
    v_result, v_actor, v_event_created_at
  );

  perform set_config('app.sales_payment_correction_command', '', true);
  perform set_config('app.inventory_idempotency_key', '', true);
  perform set_config('app.journal_supersession_reason', '', true);
  return v_result;
exception
  when others then
    perform set_config('app.sales_payment_correction_command', '', true);
    perform set_config('app.inventory_idempotency_key', '', true);
    perform set_config('app.journal_supersession_reason', '', true);
    raise;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. La factura que se confirma, vuelve a borrador o se cancela con el trabajo
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.handle_sales_invoice_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_non_posted constant text[] := array[
    'draft','borrador',
    'sent','enviado','enviada','issued','emitido','emitida',
    'cancelled','cancelado','cancelada','anulado','anulada'
  ];
  v_old_status text;
  v_new_status text;
  v_old_posted boolean;
  v_new_posted boolean;
begin
  raise notice 'handle_sales_invoice_change: TG_OP=%', TG_OP;

  -- 🔄 CIRCULAR SYNC GUARD: Skip if already syncing in either direction
  if current_setting('app.syncing_job_to_invoice', true) = 'true' or
     current_setting('app.syncing_invoice_to_job', true) = 'true' then
    raise notice 'handle_sales_invoice_change: skipping due to active sync';
    if TG_OP = 'DELETE' then return OLD; end if;
    return NEW;
  end if;

  -- Prevent infinite recursion
  if pg_trigger_depth() > 1 then
    raise notice 'handle_sales_invoice_change: trigger depth > 1, returning';
    if TG_OP = 'DELETE' then
      return OLD;
    else
      return NEW;
    end if;
  end if;

  if TG_OP = 'INSERT' then
    v_new_status := lower(coalesce(NEW.status, 'draft'));
    raise notice 'handle_sales_invoice_change: INSERT invoice %, status %', NEW.id, v_new_status;

    -- Only process if status is "confirmed" or "paid" (NOT "draft" or "sent")
    if not (v_new_status = any (v_non_posted)) then
      raise notice 'handle_sales_invoice_change: INSERT with posted status, consuming inventory';
      perform public.consume_sales_invoice_inventory(NEW);
      perform public.create_sales_invoice_journal_entry(NEW);
    else
      raise notice 'handle_sales_invoice_change: INSERT with non-posted status (%), skipping', v_new_status;
    end if;

    perform public.recalculate_sales_invoice_payments(NEW.id);
    -- SYNC: Update linked trabajo with invoice data
    perform public.sync_invoice_items_to_job(NEW.id);
    perform public.sync_invoice_status_to_job(NEW.id);
    return NEW;

  elsif TG_OP = 'UPDATE' then
    v_old_status := lower(coalesce(OLD.status, 'draft'));
    v_new_status := lower(coalesce(NEW.status, 'draft'));

    raise notice 'handle_sales_invoice_change: UPDATE invoice %, old status %, new status %', NEW.id, v_old_status, v_new_status;

    v_old_posted := not (v_old_status = any (v_non_posted));
    v_new_posted := not (v_new_status = any (v_non_posted));

    -- Handle inventory changes based on status transition
    if v_old_posted and v_new_posted then
      -- A posted document remains the stock owner. If its item snapshot changes,
      -- reverse the previously posted snapshot and apply the new one atomically.
      -- Both helpers use the same invoice reference, so retries remain net-idempotent.
      if public.invoice_inventory_signature(OLD.items)
           is distinct from public.invoice_inventory_signature(NEW.items) then
        raise notice 'handle_sales_invoice_change: posted items changed, replacing inventory snapshot';
        perform public.restore_sales_invoice_inventory(OLD);
        perform public.consume_sales_invoice_inventory(NEW);
      else
        raise notice 'handle_sales_invoice_change: both posted without item changes, no inventory change';
      end if;
    elsif v_old_posted and not v_new_posted then
      -- Changed from posted to non-posted: restore inventory
      raise notice 'handle_sales_invoice_change: changed to non-posted, restore only';
      perform public.restore_sales_invoice_inventory(OLD);
    elsif not v_old_posted and v_new_posted then
      -- Changed from non-posted to posted: consume inventory
      raise notice 'handle_sales_invoice_change: changed to posted, consume';
      perform public.consume_sales_invoice_inventory(NEW);
    else
      -- Both non-posted: no inventory change
      raise notice 'handle_sales_invoice_change: both non-posted, no inventory change';
    end if;

    -- JOURNAL ENTRY HANDLING (DELETE-based reversals, Zoho Books style)
    if v_old_posted and not v_new_posted then
      -- Confirmed/Paid → Draft/Sent: DELETE journal entry
      raise notice 'handle_sales_invoice_change: reverting to non-posted, deleting journal entry';
      delete from public.journal_entries
      where source_module = 'sales_invoices'
        and source_reference = OLD.invoice_number;

      -- Lo pagado de un trabajo queda como abono: el dinero entró y sigue
      -- siendo del cliente (bloque 4 del flujo, tramo 4).
      if public.job_deposits_mode(OLD.tenant_id) = 'on' and exists (
           select 1
             from public.mechanic_jobs job
            where job.tenant_id = OLD.tenant_id
              and job.invoice_id = OLD.id) then
        perform public.sales_payments_to_deposits_internal(OLD.tenant_id, OLD.id);
      else
        -- Soft-delete associated payments
        raise notice 'handle_sales_invoice_change: reverting to non-posted, soft-deleting payments';
        update public.sales_payments
        set deleted_at = now()
        where invoice_id = OLD.id
          and deleted_at is null;
      end if;

    elsif not v_old_posted and v_new_posted then
      -- Draft/Sent → Confirmed: CREATE journal entry
      raise notice 'handle_sales_invoice_change: changing to posted, creating journal entry';
      perform public.create_sales_invoice_journal_entry(NEW);
      -- Los abonos que esperaban pasan a pagar esta factura.
      perform public.apply_sales_deposits_internal(NEW.tenant_id, NEW.id);

    elsif v_old_posted and v_new_posted then
      -- Both posted: delete old, create new (amounts might have changed)
      raise notice 'handle_sales_invoice_change: both posted, recreating journal entry';
      delete from public.journal_entries
      where source_module = 'sales_invoices'
        and source_reference = OLD.invoice_number;
      perform public.create_sales_invoice_journal_entry(NEW);
    else
      -- Both non-posted: no journal entry action
      raise notice 'handle_sales_invoice_change: both non-posted, no journal entry action';
    end if;

    perform public.recalculate_sales_invoice_payments(NEW.id);
    -- SYNC: Update linked trabajo with invoice changes
    perform public.sync_invoice_items_to_job(NEW.id);
    perform public.sync_invoice_status_to_job(NEW.id);
    return NEW;

  elsif TG_OP = 'DELETE' then
    v_old_status := lower(coalesce(OLD.status, 'draft'));
    raise notice '🔵 handle_sales_invoice_change: DELETE invoice %, status %', OLD.id, v_old_status;

    -- If was posted, restore inventory
    if not (v_old_status = any (v_non_posted)) then
      perform public.restore_sales_invoice_inventory(OLD);
    end if;

    -- DELETE invoice journal entry (using invoice_number as reference)
    delete from public.journal_entries
    where source_module = 'sales_invoices'
      and source_reference = OLD.invoice_number;

    -- DELETE all payment journal entries for this invoice
    delete from public.journal_entries
    where source_module in ('sales_payments', 'sales_payment_applications')
      and source_reference in (
        select sp.id::text
          from public.sales_payments sp
         where sp.invoice_id = OLD.id
      );

    raise notice '🔵 handle_sales_invoice_change: DELETE completed, now cascade trigger should fire';
    return OLD;
  end if;

  return NULL;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_mechanic_job_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
             and status in ('draft', 'sent')
             -- Con un abono dentro, el borrador es lo que dice cuánto se le
             -- debe al cliente: queda vivo y «Revisar» lo muestra.
             and not exists (
               select 1
                 from public.sales_payments payment
                where payment.tenant_id = NEW.tenant_id
                  and payment.invoice_id = NEW.invoice_id
                  and payment.deleted_at is null);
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

CREATE OR REPLACE FUNCTION public.mechanic_job_invoice_follow_status_internal(p_tenant_id uuid, p_job_id uuid, p_key text, p_from_code text, p_to_code text, p_invoice_before text, p_recovered boolean DEFAULT false, p_is_undo boolean DEFAULT false, p_undone_result text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_from text := upper(btrim(coalesce(p_from_code, '')));
  v_to text := upper(btrim(coalesce(p_to_code, '')));
  v_invoice public.sales_invoices%rowtype;
  v_lock text;
  v_gate text;
  v_action text;
  v_result text;
  v_error text;
  v_paid boolean;
  v_keeps_deposits boolean;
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
  v_paid := coalesce(v_invoice.paid_amount, 0) > 0
    or exists (
      select 1 from public.sales_payments payment
       where payment.tenant_id = p_tenant_id
         and payment.invoice_id = v_invoice.id
         and payment.deleted_at is null);
  -- Con los abonos prendidos, una factura con pagos también se reabre y ellos
  -- quedan como abonos, salvo la que se cobró completa después de terminar.
  v_keeps_deposits := v_paid
    and public.job_deposits_mode(p_tenant_id) = 'on'
    and (coalesce(v_invoice.balance, 0) > 0
         or public.sales_invoice_has_only_deposits_internal(p_tenant_id, v_invoice.id));

  if p_is_undo then
    -- «Deshacer» la deja como estaba, con su fecha.
    v_gate := 'deshacer';
    if coalesce(p_undone_result, '') in ('reabierta', 'anulada', 'abono_reabierto')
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
    if v_paid and public.sales_invoice_is_unposted(v_invoice.status) then
      -- El borrador con su abono queda vivo: dice cuánto hay que devolver.
      v_result := 'con_abono';
    elsif v_keeps_deposits then
      begin
        update public.sales_invoices invoice
           set status = 'draft'
         where invoice.id = v_invoice.id
           and invoice.tenant_id = p_tenant_id;
        v_result := 'abono_reabierto';
      exception when others then
        v_result := 'error';
        v_error := left(sqlerrm, 300);
      end;
    elsif v_paid then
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
    if public.sales_invoice_is_unposted(v_invoice.status) then
      return null;
    elsif v_paid and not v_keeps_deposits then
      v_result := 'con_pagos';
    elsif v_lock is not null then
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
             and invoice.tenant_id = p_tenant_id;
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
$function$;

comment on function public.mechanic_job_invoice_follow_status_internal(uuid, uuid, text, text, text, text, boolean, boolean, text) is
  'Bloque 4 del flujo: lo que le toca a la factura con un cambio de estado del trabajo. Terminado y Entregado la dejan confirmada, Cancelado la anula (con un abono queda en borrador), volver al taller la reabre y «Deshacer» la repone; una cobrada completa después de terminar no se toca. Nula si no hay nada que hacer. La llama el comando del cambio de estado, después del cambio; nunca lanza.';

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
             and (
               (invoice.status = 'confirmed' and coalesce(invoice.paid_amount, 0) = 0)
               -- Pagada sólo con abonos de antes: vuelven a esperar.
               or (invoice.status in ('confirmed', 'paid')
                   and public.sales_invoice_has_only_deposits_internal(
                     v_tenant_id, invoice.id)));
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
