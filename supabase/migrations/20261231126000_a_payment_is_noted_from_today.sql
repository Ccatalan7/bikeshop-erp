-- Una cuenta y los sueldos de la semana se anotan desde «Hoy».
--
-- «Pagar» llevaba a Nóminas y «Ya se pagó» a «Disponible», a buscarlo entre lo demás. La plata la mueve una
-- persona en su banco o en la caja; aquí sólo queda anotada, con los comandos de siempre:
--
--   - `bill_sheet_v1`: lo que ayuda a decidir una cuenta y su fila no dice. De dónde sale el IVA, cuánto fue
--     la última vez y si hay efectivo esperando ir al banco. Anotarla sigue siendo `settle_bill_v1`.
--   - `wages_sheet_v1`: a quién se le paga una semana guardada, cómo y cuánto, con el adelanto ya
--     descontado. Es la cuenta de «A pagar» en Nóminas (`PayrollAdvanceProjection`).
--   - `wages_paid_v1`: la semana de una vez, o a quien se le pagó, en una sola transacción. Confirma el borrador,
--     aplica cada adelanto y registra cada pago con su día, por `confirm_payroll_vouchers_v1` y
--     `pay_payroll_voucher_v2`. No hay otra forma de pagar una nómina. Cada persona puede traer cómo salió esta vez
--     (`how`) y el número de la transferencia (`ref`): los dice el comprobante.
--   - `wages_unpaid_v1`: el reverso de todo eso (`reverse_payroll_settlement_v1`). La semana queda confirmada y
--     por pagar: un pago que se deshace no se borra, así que no vuelve a borrador.
--
-- Lo que evita un error de plata:
--   - se anota lo que se vio. Si una línea o un adelanto cambió mientras se miraba, no se anota nada;
--   - el mismo toque dos veces es un solo pago, también si la respuesta se perdió;
--   - lo que la cartola ya mostró no se deshace: esa plata salió;
--   - un conteo de caja que lo tenía como faltante queda explicado.
--
-- Interruptor: `company_settings.wages_from_today_mode`. Con `off`, la fila lleva a Nóminas como siempre.
-- Contrato: docs/architecture/hoy-cada-fila.md. Prueba: supabase/tests/a_payment_is_noted_from_today.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231126000_a_payment_is_noted_from_today.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

-- 1. Una cuenta --------------------------------------------------------------------------------------------

create function public.bill_sheet_v1(p_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_key text := nullif(btrim(p_key), '');
  v_today date;
  v_bill record;
  v_vat record;
  v_last jsonb;
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_ahead_forbidden';
  end if;
  v_today := (now() at time zone public.workshop_time_zone_internal(v_tenant))::date;
  select bill.* into v_bill from public.bills_ahead_internal(v_tenant, v_today + 70, now()) bill
   where bill.bill_key = v_key and bill.kind in ('vat', 'monthly', 'planned');
  -- Otro la anotó mientras se miraba: no hay nada que mostrar.
  if not found then return '{}'::jsonb; end if;

  if v_bill.kind = 'vat' then
    -- Con los mismos meses de `bills_ahead_internal`: lo que sobró a favor depende de dónde se parte.
    select vat.debit, vat.credit, vat.carried into v_vat
      from public.vat_months_internal(v_tenant, (date_trunc('month', v_today::timestamp) - interval '6 months')::date,
                                      (date_trunc('month', v_today::timestamp) - interval '1 month')::date, now()) vat
     where vat.month = v_bill.month;
    -- El último pago a Tesorería, como está en el libro.
    select jsonb_build_object('on', entry.entry_date, 'amount', sum(line.debit_amount)::bigint) into v_last
      from public.accounts account
      join public.journal_lines line on line.account_id = account.id and line.tenant_id = account.tenant_id
      join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
     where account.tenant_id = v_tenant and account.code = '2150' and line.debit_amount > 0
       and entry.status = 'posted' and entry.reversal_of_id is null
       and coalesce(entry.source_module, '') <> all (array['sales_invoices', 'sales_credit_notes', 'sales_payments'])
       and not exists (select 1 from public.journal_entries undone
                        where undone.tenant_id = v_tenant and undone.reversal_of_id = entry.id and undone.status = 'posted')
     group by entry.entry_date order by entry.entry_date desc limit 1;
  elsif v_bill.kind = 'monthly' then
    select jsonb_build_object('on', learned.last_on, 'amount', round(learned.amount)::bigint) into v_last
      from public.learned_monthly_bills_internal(v_tenant, now()) learned
     where 'monthly:' || md5(learned.payee) || ':' || to_char(v_bill.month, 'YYYY-MM') = v_key;
  else
    -- Lo anotado a mano: el último gasto parecido de su cuenta, el mismo con que se sabe que ya se pagó.
    select jsonb_build_object('on', (expense.issue_date at time zone public.workshop_time_zone_internal(v_tenant))::date,
                              'amount', round(expense.total_amount)::bigint) into v_last
      from public.expense_lines line
      join public.expenses expense on expense.id = line.expense_id and expense.tenant_id = v_tenant
     where line.tenant_id = v_tenant and line.account_id = v_bill.account_id and expense.posting_status = 'posted'
       and expense.total_amount between v_bill.amount * 0.6 and v_bill.amount * 1.6
       and expense.issue_date < now() and expense.issue_date > now() - interval '400 days'
     order by expense.issue_date desc limit 1;
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'key', v_key,
    'vat', case when v_bill.kind = 'vat' and v_vat.debit is not null then jsonb_build_object(
      'sales', v_vat.debit::bigint, 'purchases', v_vat.credit::bigint, 'carried', nullif(v_vat.carried::bigint, 0)) end,
    'last', v_last,
    'outside', public.funds_now_internal(v_tenant, now())->'outside'));
end;
$function$;

comment on function public.bill_sheet_v1(text) is
  'Lo que ayuda a decidir una cuenta por pagar y su fila de «Hoy» no dice.';

-- 2. A quién se le paga una semana ---------------------------------------------------------------------------

create function public.wages_from_today_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce((select lower(btrim(setting.value)) from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'wages_from_today_mode'), 'on') <> 'off'
$function$;

-- Qué se le debe a cada persona de una semana y qué adelanto se le descuenta. El adelanto vigente ya salió: va
-- al primer sueldo impago que cierra ese día o después, y lo que sobra pasa a la semana siguiente. Es el
-- reparto de `PayrollAdvanceProjection`, adelanto por adelanto, porque así se registra.
create function public.wages_people_internal(p_tenant_id uuid, p_voucher_id uuid)
returns table (line_id uuid, employee_id uuid, name text, total numeric, due numeric, advances jsonb, to_pay numeric,
               method_id uuid, method_code text, method_name text, account_id uuid)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_person record;
  v_week record;
  v_ids uuid[];
  v_left numeric[];
  v_paid_on date[];
  v_room numeric;
  v_take numeric;
  i integer;
begin
  for v_person in
    select line.id, line.employee_id, line.employee_name, line.total_amount, line.payment_method_id, line.payment_method,
           line.payment_account_id, person.preferred_payment_method_id
      from public.payroll_voucher_lines line
      left join public.employees person on person.id = line.employee_id and person.tenant_id = p_tenant_id
     where line.tenant_id = p_tenant_id and line.voucher_id = p_voucher_id and line.is_included and line.total_amount > 0
     order by line.total_amount desc, line.employee_name, line.id
  loop
    line_id := v_person.id; employee_id := v_person.employee_id; name := v_person.employee_name;
    total := round(v_person.total_amount); due := 0; advances := '[]'::jsonb; to_pay := 0;

    select coalesce(array_agg(advance.id order by given.day, advance.paid_at, advance.id), '{}'),
           coalesce(array_agg(round(advance.amount - advance.amount_applied) order by given.day, advance.paid_at, advance.id), '{}'),
           coalesce(array_agg(given.day order by given.day, advance.paid_at, advance.id), '{}')
      into v_ids, v_left, v_paid_on
      from public.employee_advances advance
      cross join lateral (select (advance.paid_at at time zone v_zone)::date as day) given
     where advance.tenant_id = p_tenant_id and advance.employee_id = v_person.employee_id
       and advance.status in ('open', 'partially_applied') and advance.amount > advance.amount_applied;

    -- Las semanas sin pagar de esta persona, de la más vieja a ésta: lo que toma una ya no está para la otra.
    for v_week in
      select line.id, voucher.id as voucher_id, voucher.period_end,
             greatest(round(line.total_amount)
               - coalesce((select sum(payment.amount) from public.expense_payments payment
                            where payment.tenant_id = p_tenant_id and payment.expense_id = line.expense_id), 0)
               - coalesce((select sum(allocation.amount) from public.employee_advance_allocations allocation
                            where allocation.tenant_id = p_tenant_id and allocation.voucher_line_id = line.id), 0)
               - coalesce((select sum(concept.amount) from public.payroll_payment_workspace_concept_dispositions concept
                            where concept.tenant_id = p_tenant_id and concept.voucher_line_id = line.id
                              and concept.disposition = 'included_in_payroll_total'), 0), 0) as owed
        from public.payroll_vouchers voucher
        join public.payroll_voucher_lines line on line.voucher_id = voucher.id and line.tenant_id = p_tenant_id
       where voucher.tenant_id = p_tenant_id and voucher.status in ('draft', 'confirmed', 'partial')
         and line.employee_id = v_person.employee_id and line.is_included and line.total_amount > 0
       order by voucher.period_end, voucher.period_start, voucher.id, line.id
    loop
      v_room := round(v_week.owed);
      if v_week.id = v_person.id then due := v_room; end if;
      for i in 1 .. cardinality(v_ids) loop
        -- Van por fecha: si éste se dio después del cierre, los que siguen también.
        exit when v_room <= 0 or v_paid_on[i] > v_week.period_end;
        v_take := least(v_left[i], v_room);
        if v_take <= 0 then continue; end if;
        v_left[i] := v_left[i] - v_take;
        v_room := v_room - v_take;
        if v_week.id = v_person.id then
          advances := advances || jsonb_build_array(jsonb_build_object('id', v_ids[i], 'amount', v_take::bigint, 'on', v_paid_on[i]));
        end if;
      end loop;
      if v_week.id = v_person.id then
        to_pay := v_room;
        exit;
      end if;
    end loop;

    -- Cómo se le paga: lo de su línea; si quedó sin elegir, lo de su ficha. Una línea dice «transferencia» sin
    -- decir de qué cuenta.
    select method.id, method.code, method.name, method.account_id into method_id, method_code, method_name, account_id
      from public.payment_methods method
     where method.tenant_id = p_tenant_id and method.is_active and method.account_id is not null
       and (method.id = v_person.payment_method_id or method.id = v_person.preferred_payment_method_id or method.code = v_person.payment_method)
     order by (method.id is not distinct from v_person.payment_method_id) desc,
              (method.id is not distinct from v_person.preferred_payment_method_id) desc, method.sort_order, method.id limit 1;
    if not found then method_id := null; method_code := null; method_name := null; account_id := null; end if;
    return next;
  end loop;
end;
$function$;

create function public.wages_sheet_v1(p_voucher_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_week public.payroll_vouchers%rowtype;
begin
  if v_tenant is null or not public.can_manage_tenant_payroll(v_tenant) then
    raise exception using errcode = '42501', message = 'wages_forbidden';
  end if;
  select voucher.* into v_week from public.payroll_vouchers voucher
   where voucher.id = p_voucher_id and voucher.tenant_id = v_tenant and voucher.status <> 'voided';
  if not found then raise exception using errcode = 'P0002', message = 'wages_not_found'; end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'on', public.wages_from_today_on_internal(v_tenant),
    'id', v_week.id, 'number', v_week.voucher_number, 'version', v_week.reconciliation_version, 'status', v_week.status,
    'from', v_week.period_start, 'to', v_week.period_end,
    -- El último día que se trabajó: antes de ése, lo que se entrega es un adelanto.
    'closes', public.payroll_period_operational_close_date(v_tenant, v_week.period_start, v_week.period_end),
    'people', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'line', person.line_id, 'name', person.name, 'total', person.total::bigint, 'due', person.due::bigint,
                        'to_pay', person.to_pay::bigint, 'advances', nullif(person.advances, '[]'::jsonb),
                        'how', person.method_code, 'how_name', person.method_name)))
                 from public.wages_people_internal(v_tenant, v_week.id) person)));
end;
$function$;

comment on function public.wages_sheet_v1(uuid) is
  'A quién se le paga una semana guardada, cómo y cuánto, con el adelanto ya descontado. Sólo quien lleva la contabilidad.';

-- 3. Anotar que se pagó ---------------------------------------------------------------------------------------

create function public.wages_paid_json_internal(p_operation public.payroll_money_operations)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_build_object(
    'key', p_operation.operation_key, 'voucher', p_operation.voucher_id, 'status', voucher.status,
    'amount', coalesce((p_operation.receipt->>'payment_total')::numeric, 0)::bigint,
    'advances', coalesce((p_operation.receipt->>'advance_allocation_total')::numeric, 0)::bigint,
    'people', (select count(distinct moved.line) from (
                 select payment->>'voucher_line_id' as line from jsonb_array_elements(p_operation.receipt->'expense_payments') payment
                 union select allocation->>'voucher_line_id' from jsonb_array_elements(p_operation.receipt->'advance_allocations') allocation) moved),
    'left', coalesce((select sum(person.to_pay) from public.wages_people_internal(p_operation.tenant_id, p_operation.voucher_id) person
                       where voucher.status <> 'paid'), 0)::bigint)
    from public.payroll_vouchers voucher
   where voucher.id = p_operation.voucher_id and voucher.tenant_id = p_operation.tenant_id
$function$;

create function public.wages_paid_v1(p_operation_key text, p_voucher_id uuid, p_version bigint, p_people jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_key text := btrim(coalesce(p_operation_key, ''));
  v_zone text;
  v_today date;
  v_closes date;
  v_done public.payroll_money_operations%rowtype;
  v_week public.payroll_vouchers%rowtype;
  v_version bigint;
  v_person record;
  v_method record;
  v_splits jsonb := '{}'::jsonb;
  v_line jsonb;
  v_at timestamptz;
  v_bank uuid;
  v_count integer := 0;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_payroll(v_tenant) then
    raise exception using errcode = '42501', message = 'wages_forbidden';
  end if;
  if not public.wages_from_today_on_internal(v_tenant) then
    raise exception using errcode = '55000', message = 'wages_off';
  end if;
  if v_key !~ '^[A-Za-z0-9:_-]{8,150}$' or p_voucher_id is null or p_version is null
     or jsonb_typeof(p_people) is distinct from 'array' or jsonb_array_length(p_people) not between 1 and 50
     or exists (select 1 from jsonb_array_elements(p_people) person
                 where jsonb_typeof(person) <> 'object'
                    or coalesce(person->>'line', '') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                    or coalesce(person->>'amount', '') !~ '^[0-9]{1,8}$' or coalesce(person->>'on', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                    or coalesce(person->>'how', 'transfer') not in ('transfer', 'cash') or char_length(coalesce(person->>'ref', '')) > 80)
     or (select count(distinct person->>'line') from jsonb_array_elements(p_people) person) <> jsonb_array_length(p_people) then
    raise exception using errcode = '22023', message = 'wages_invalid';
  end if;

  -- El mismo candado de Nóminas y de la cartola cuando paga un sueldo: de a uno.
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':payroll-settlement', 0));
  select operation.* into v_done from public.payroll_money_operations operation
   where operation.tenant_id = v_tenant and operation.operation_key = v_key;
  if found then
    if v_done.operation_type <> 'manual_payroll_payment' or v_done.voucher_id is distinct from p_voucher_id then
      raise exception using errcode = '23505', message = 'wages_key_reused';
    end if;
    return public.wages_paid_json_internal(v_done) || jsonb_build_object('replayed', true);
  end if;

  select voucher.* into v_week from public.payroll_vouchers voucher
   where voucher.id = p_voucher_id and voucher.tenant_id = v_tenant and voucher.status <> 'voided' for update;
  if not found then raise exception using errcode = 'P0002', message = 'wages_not_found'; end if;
  if v_week.status = 'paid' then
    raise exception using errcode = '55000', message = 'wages_already_paid';
  end if;
  -- No 40001: la app lo reintentaría sola, y esto lo tiene que volver a mirar una persona.
  if v_week.reconciliation_version <> p_version then
    raise exception using errcode = '55000', message = 'wages_changed';
  end if;

  v_zone := public.workshop_time_zone_internal(v_tenant);
  v_today := (now() at time zone v_zone)::date;
  v_closes := public.payroll_period_operational_close_date(v_tenant, v_week.period_start, v_week.period_end);

  for v_person in
    select asked.value->>'line' as line, (asked.value->>'amount')::numeric as amount, (asked.value->>'on')::date as paid_on,
           asked.value->>'how' as how, nullif(btrim(asked.value->>'ref'), '') as ref, person.*
      from jsonb_array_elements(p_people) asked
      left join public.wages_people_internal(v_tenant, v_week.id) person on person.line_id = (asked.value->>'line')::uuid
  loop
    -- Se anota lo que se vio: con otro monto, alguien cambió la semana o un adelanto.
    if v_person.line_id is null or v_person.due <= 0 or v_person.to_pay <> v_person.amount then
      raise exception using errcode = '55000', message = 'wages_changed';
    end if;
    if v_person.paid_on not between v_closes and v_today then
      raise exception using errcode = '22023', message = 'wages_day_invalid';
    end if;
    v_line := coalesce((select jsonb_agg(jsonb_build_object('kind', 'advance', 'advance_id', advance->>'id', 'amount', (advance->>'amount')::numeric))
                          from jsonb_array_elements(v_person.advances) advance), '[]'::jsonb);
    if v_person.to_pay > 0 then
      -- Como siempre se le paga, o como de verdad salió esta vez: a quien se le entrega en efectivo también se le puede
      -- transferir, y el comprobante lo dice.
      select method.id, method.code, method.account_id into v_method
        from public.payment_methods method
       where method.tenant_id = v_tenant and method.is_active and method.account_id is not null
         and case when v_person.how is null then method.id = v_person.method_id else method.code = v_person.how end
       order by (method.id is not distinct from v_person.method_id) desc, method.sort_order, method.id limit 1;
      if v_method.id is null then
        raise exception using errcode = '23514', message = 'wages_method_missing';
      end if;
      -- A mediodía, para que caiga en ese día en cualquier parte.
      v_line := v_line || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'kind', 'payment', 'amount', v_person.to_pay, 'payment_method_id', v_method.id, 'payment_account_id', v_method.account_id, 'reference', v_person.ref,
        'payment_date', to_char(((v_person.paid_on::timestamp + interval '12 hours') at time zone v_zone) at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))));
      if v_method.code = 'transfer' then v_bank := v_method.account_id; end if;
    end if;
    v_splits := v_splits || jsonb_build_object(v_person.line, v_line);
    v_count := v_count + 1;
  end loop;

  v_version := v_week.reconciliation_version;
  if v_week.status = 'draft' then
    perform public.confirm_payroll_vouchers_v1(v_key || ':confirmar',
      jsonb_build_array(jsonb_build_object('voucher_id', v_week.id, 'expected_reconciliation_version', v_version)));
    select voucher.reconciliation_version into v_version from public.payroll_vouchers voucher where voucher.id = v_week.id and voucher.tenant_id = v_tenant;
  end if;
  perform public.pay_payroll_voucher_v2(v_week.id, v_key, v_version, v_splits);

  -- Lo que salió de la caja antes del último conteo queda explicado.
  for v_person in
    select payment->>'voucher_line_id' as line, (payment->>'amount')::numeric as amount, (payment->>'payment_date')::timestamptz as paid_at, line.employee_name
      from public.payroll_money_operations operation
      cross join lateral jsonb_array_elements(operation.receipt->'expense_payments') payment
      join public.payroll_voucher_lines line on line.id = (payment->>'voucher_line_id')::uuid and line.tenant_id = v_tenant
     where operation.tenant_id = v_tenant and operation.operation_key = v_key
       and (payment->>'payment_account_id')::uuid = public.tenant_cash_account_internal(v_tenant)
  loop
    v_at := least(v_person.paid_at, now());
    perform public.explain_cash_count_internal(v_tenant, v_actor, v_at, jsonb_build_object(
      'kind', 'bill', 'title', 'Sueldo de ' || v_person.employee_name, 'amount', -v_person.amount::bigint, 'ok', true));
  end loop;
  -- La cartola puede traerlo ya: que el banco vuelva a mirar.
  if v_bank is not null then perform public.bank_request_look_internal(v_tenant, v_bank, 'operation'); end if;

  select operation.* into v_done from public.payroll_money_operations operation
   where operation.tenant_id = v_tenant and operation.operation_key = v_key;
  return public.wages_paid_json_internal(v_done);
end;
$function$;

comment on function public.wages_paid_v1(text, uuid, bigint, jsonb) is
  'Anota que se pagó una semana de sueldos: la confirma, aplica los adelantos y registra cada pago con su día. No mueve plata.';

-- 4. Deshacerlo -------------------------------------------------------------------------------------------------

create function public.wages_unpaid_v1(p_operation_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_key text := btrim(coalesce(p_operation_key, ''));
  v_done public.payroll_money_operations%rowtype;
  v_moved record;
  v_version bigint;
  v_status text;
  v_undone integer := 0;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_payroll(v_tenant) then
    raise exception using errcode = '42501', message = 'wages_forbidden';
  end if;
  -- El banco no lo concilia mientras se deshace. En este orden: el que usa la cartola cuando paga un sueldo.
  perform public.bank_lock_internal(v_tenant);
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':payroll-settlement', 0));
  select operation.* into v_done from public.payroll_money_operations operation
   where operation.tenant_id = v_tenant and operation.operation_key = v_key and operation.operation_type = 'manual_payroll_payment';
  if not found then raise exception using errcode = 'P0002', message = 'wages_not_found'; end if;

  if exists (select 1 from public.payroll_money_operation_movements moved
              join public.bank_reconciliation_allocations seen on seen.tenant_id = v_tenant
               and seen.target_kind = 'expense_payment' and seen.target_id = moved.expense_payment_id
              where moved.tenant_id = v_tenant and moved.operation_id = v_done.id) then
    raise exception using errcode = '55000', message = 'wages_in_bank';
  end if;

  for v_moved in
    select case when moved.expense_payment_id is not null then 'payment' else 'advance_allocation' end as kind,
           coalesce(moved.expense_payment_id, moved.advance_allocation_id) as id, payment.amount, payment.payment_date,
           payment.payment_account_id, line.employee_name
      from public.payroll_money_operation_movements moved
      left join public.expense_payments payment on payment.id = moved.expense_payment_id and payment.tenant_id = v_tenant
      left join public.employee_advance_allocations allocation on allocation.id = moved.advance_allocation_id and allocation.tenant_id = v_tenant
      left join public.payroll_voucher_lines line on line.tenant_id = v_tenant
       and (line.id = allocation.voucher_line_id or (line.voucher_id = v_done.voucher_id and line.expense_id = payment.expense_id))
     where moved.tenant_id = v_tenant and moved.operation_id = v_done.id
       and not exists (select 1 from public.expense_payments undone where undone.tenant_id = v_tenant and undone.reversal_of_id = moved.expense_payment_id)
       and not exists (select 1 from public.employee_advance_allocations undone where undone.tenant_id = v_tenant and undone.reversal_of_id = moved.advance_allocation_id)
     order by 1 desc, 2
  loop
    select voucher.reconciliation_version into v_version from public.payroll_vouchers voucher
     where voucher.id = v_done.voucher_id and voucher.tenant_id = v_tenant;
    perform public.reverse_payroll_settlement_v1(v_done.voucher_id, v_moved.kind, v_moved.id, 'Se deshizo en «Hoy»',
      'deshacer:' || v_moved.id, v_version);
    if v_moved.kind = 'payment' and v_moved.payment_account_id = public.tenant_cash_account_internal(v_tenant) then
      perform public.explain_cash_count_internal(v_tenant, v_actor, least(v_moved.payment_date, v_done.created_at), jsonb_build_object(
        'kind', 'bill', 'title', 'Sueldo de ' || v_moved.employee_name || ' · deshecho', 'amount', v_moved.amount::bigint, 'ok', true));
    end if;
    v_undone := v_undone + 1;
  end loop;

  select voucher.status into v_status from public.payroll_vouchers voucher where voucher.id = v_done.voucher_id and voucher.tenant_id = v_tenant;
  return jsonb_build_object('key', v_key, 'undone', v_undone, 'status', v_status);
end;
$function$;

comment on function public.wages_unpaid_v1(text) is
  'Deshace lo que anotó `wages_paid_v1` con esa llave: el reverso de cada pago y de cada adelanto. La semana queda por pagar.';

-- 5. Quién puede llamarlas -----------------------------------------------------------------------------------------

revoke all on function public.bill_sheet_v1(text) from public, anon;
revoke all on function public.wages_sheet_v1(uuid) from public, anon;
revoke all on function public.wages_paid_v1(text, uuid, bigint, jsonb) from public, anon;
revoke all on function public.wages_unpaid_v1(text) from public, anon;
grant execute on function public.bill_sheet_v1(text) to authenticated, service_role;
grant execute on function public.wages_sheet_v1(uuid) to authenticated, service_role;
grant execute on function public.wages_paid_v1(text, uuid, bigint, jsonb) to authenticated, service_role;
grant execute on function public.wages_unpaid_v1(text) to authenticated, service_role;
revoke all on function public.wages_from_today_on_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.wages_people_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.wages_paid_json_internal(public.payroll_money_operations) from public, anon, authenticated, service_role;

commit;
