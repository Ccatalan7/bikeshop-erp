-- R-134 · Las lecturas contables preguntan el taller una vez (2026-12-19).
--
-- El gráfico de Inicio tardaba 753 ms en la base y 651 eran preguntar 25.731 veces de qué taller
-- es la persona: `je.tenant_id = user_tenant_id()` llama a la función por cada fila que el filtro
-- mira. Con `= (select public.user_tenant_id())` se calcula una vez por consulta. Es la misma
-- corrección que las políticas ya tienen (R-121); las funciones se habían quedado sin ella.
--
-- Y cuatro sumaban de más. El balance de comprobación y los saldos por tipo y por categoría pegan
-- los asientos con `left join` y las fechas dentro de la unión: un asiento de otro período no se
-- pega, pero su línea se suma igual. Con un mes elegido, el 92 % de las líneas era de otras
-- fechas. Ninguna pantalla las usa hoy. Ahora suman sólo las líneas de un asiento que calza.
-- Prueba: supabase/tests/accounting_reads_ask_the_shop_once.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219051000_accounting_reads_ask_the_shop_once.sql

begin;

set local lock_timeout = '5s';

-- La versión de hoy, o la que deja este archivo: así se puede completar un despliegue a medias.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.calculate_net_income(timestamp with time zone,timestamp with time zone)', '28d9eb1566aa8577c2667d71eacd12ed', 'baf8a1038a39917b6548c4a0cd1f08ae'),
      ('public.get_account_balance(uuid,timestamp with time zone,timestamp with time zone)', 'cd9859a1da0ffb5015e8ebc42c3c61e9', '25a7f92f8ffabe4b548ee8759e708a8d'),
      ('public.get_balance_sheet_data(timestamp with time zone)', 'c4ad0bd9cb9f8200d3d8c1be7d6d432a', 'a5b6fb1add6454a211e41e2f1fe7e179'),
      ('public.get_balances_by_category(text,timestamp with time zone,timestamp with time zone)', '8b8a7f385c25d1385646f79d2e1a85a7', '322818a28ca2aa203c6483b104c53504'),
      ('public.get_balances_by_type(text,timestamp with time zone,timestamp with time zone)', 'c46e52679b0b4203259cffdf0e5db8e8', 'bd02abd36bd99c8cd4d8da8ce2471e7c'),
      ('public.get_cumulative_balance(uuid,timestamp with time zone)', '6c38fcf7bcc6440f43dcd2b90a0d47d2', '2b6122e8adbe54975ec1ed5219541d4f'),
      ('public.get_cumulative_balances_by_type(text,timestamp with time zone)', '850b50de2d6a3b22ca98709055ebf919', 'f9c1e3401c5eb5b695a185a0db500eff'),
      ('public.get_expense_breakdown(timestamp with time zone,timestamp with time zone,integer)', 'ddab86b8375818b02708b9e371cc25f6', 'c724b84f925e203cb116a718b08e6950'),
      ('public.get_expense_period_details(timestamp with time zone,timestamp with time zone,boolean)', '1a9242fabc6de02ac6a2654edae01902', 'b6d702b98b18b52d4a520409cb7e70e4'),
      ('public.get_income_expense_daily_timeseries(timestamp with time zone,timestamp with time zone)', '3d6d0a96fbba62b604ab5d8e030c1fa5', '984341068a42cc75f414d48573e911a5'),
      ('public.get_income_expense_daily_timeseries_internal(timestamp with time zone,timestamp with time zone,boolean)', '1b44cc84a43c493227adc14c1a46318c', '5fa9604c2b1737748ba2b81058618d2c'),
      ('public.get_income_expense_timeseries(integer)', 'b222d20c7dd39b4972a7ba6d433cc4f6', '20dfe4634e033d1c3085b71009409131'),
      ('public.get_income_expense_timeseries_internal(integer,boolean)', 'c02def31cb2872b90c33a3c6f31f5fa8', '1861d8f94778fef95d0ed8b7d89f6a72'),
      ('public.get_income_statement_data(timestamp with time zone,timestamp with time zone)', '0d21f641120d994dd338360321aca556', 'a7d0c6714e1bf0e5185f0629cac17d70'),
      ('public.get_income_statement_data_internal(timestamp with time zone,timestamp with time zone,boolean)', '4b40762d1b58f144617e4e81dce10df5', '1ca1212c1dcbdf24859be02aed17ed8b'),
      ('public.get_trial_balance(timestamp with time zone,timestamp with time zone)', '7aaa4d30274526c599a9e159fa5af9e9', '725ee824c1a1599e2d03b25b07f1b5f1'),
      ('public.verify_accounting_equation(timestamp with time zone)', 'fa2c25061bc4d5737e0b56f7eda79d09', '30c8293b350d1142e3f583ea31f6e099')
    ) expected(fn, body, left_by_this)
   where not exists (
     select 1 from pg_proc p
      where p.oid = expected.fn::regprocedure
        and md5(p.prosrc) in (expected.body, expected.left_by_this));
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

-- Lo que responde cada lectura para quien lleva la contabilidad de cada taller, antes y después.
create function pg_temp.accounting_answers() returns table (shop uuid, what text, answer text)
language plpgsql as $$
#variable_conflict use_column
declare
  v_who record;
  v_month timestamptz;
begin
  for v_who in
    select distinct on (p.tenant_id) p.tenant_id, p.user_id
      from public.user_profiles p
     where p.is_active and p.role in ('admin', 'owner')
       and exists (select 1 from public.journal_entries e where e.tenant_id = p.tenant_id)
     order by p.tenant_id, p.created_at
  loop
    perform set_config('request.jwt.claim.sub', v_who.user_id::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', v_who.user_id, 'role', 'authenticated')::text, true);
    return query
      select v_who.tenant_id, 'months ' || m || ' ' || c,
             (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_income_expense_timeseries_internal(m, c) r)
        from unnest(array[1, 12, 36]) m cross join unnest(array[true, false]) c
      union all
      select v_who.tenant_id, 'days ' || c,
             (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_income_expense_daily_timeseries_internal(now() - interval '45 days', now(), c) r)
        from unnest(array[true, false]) c
      union all
      select v_who.tenant_id, 'equation', (select md5(coalesce(string_agg(r::text, '|'), '')) from public.verify_accounting_equation(now()) r);
    for v_month in select date_trunc('month', now()) - make_interval(months => g) from generate_series(0, 5) g loop
      return query
        select v_who.tenant_id, 'statement ' || c || ' ' || v_month,
               (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_income_statement_data_internal(v_month, v_month + interval '1 month' - interval '1 second', c) r)
          from unnest(array[true, false]) c
        union all
        select v_who.tenant_id, 'details ' || c || ' ' || v_month,
               (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_expense_period_details(v_month, v_month + interval '1 month' - interval '1 second', c) r)
          from unnest(array[true, false]) c
        union all
        select v_who.tenant_id, 'sheet ' || v_month,
               (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_balance_sheet_data(v_month) r)
        union all
        select v_who.tenant_id, 'breakdown ' || v_month,
               (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_expense_breakdown(v_month, v_month + interval '1 month' - interval '1 second', 50) r)
        union all
        select v_who.tenant_id, 'net ' || v_month,
               public.calculate_net_income(v_month, v_month + interval '1 month' - interval '1 second')::text
        union all
        select v_who.tenant_id, 'accounts ' || v_month,
               (select md5(coalesce(string_agg(a.id || ':' || public.get_account_balance(a.id, v_month, v_month + interval '1 month' - interval '1 second')
                                              || ':' || public.get_cumulative_balance(a.id, v_month), '|' order by a.id), ''))
                  from public.accounts a where a.tenant_id = v_who.tenant_id);
    end loop;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '{}', true);
end;
$$;
create temp table answers_before on commit drop as select * from pg_temp.accounting_answers();

CREATE OR REPLACE FUNCTION public.calculate_net_income(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_total_income numeric(14,2) := 0;
  v_total_expense numeric(14,2) := 0;
  v_net_income numeric(14,2) := 0;
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  -- Calculate total income (credit balance for income accounts)
  select coalesce(sum(
    case
      when a.type = 'income' then
        coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0)
      else 0
    end
  ), 0)
  into v_total_income
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and a.type = 'income'
    and jl.tenant_id = (select public.user_tenant_id())
    and je.tenant_id = (select public.user_tenant_id())
    and a.tenant_id = (select public.user_tenant_id());
  
  -- Calculate total expenses (debit balance for expense accounts)
  select coalesce(sum(
    case
      when a.type = 'expense' then
        coalesce(jl.debit_amount, 0) - coalesce(jl.credit_amount, 0)
      else 0
    end
  ), 0)
  into v_total_expense
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and a.type = 'expense'
    and jl.tenant_id = (select public.user_tenant_id())
    and je.tenant_id = (select public.user_tenant_id())
    and a.tenant_id = (select public.user_tenant_id());
  
  -- Net Income = Income - Expenses
  v_net_income := v_total_income - v_total_expense;
  
  return v_net_income;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_account_balance(p_account_id uuid, p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_account record;
  v_total_debit numeric(14,2) := 0;
  v_total_credit numeric(14,2) := 0;
  v_balance numeric(14,2) := 0;
begin
  -- Get account type to determine balance calculation
  select type into v_account
  from accounts
  where id = p_account_id
    and tenant_id = (select public.user_tenant_id());
  
  if not found then
    raise exception 'Account not found: %', p_account_id;
  end if;
  
  -- Sum debits and credits for this account in the period
  select
    coalesce(sum(debit_amount), 0),
    coalesce(sum(credit_amount), 0)
  into v_total_debit, v_total_credit
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  where jl.account_id = p_account_id
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and jl.tenant_id = (select public.user_tenant_id())
    and je.tenant_id = (select public.user_tenant_id());
  
  -- Calculate balance based on account type
  -- Assets and Expenses: Debit increases balance (debit - credit)
  -- Liabilities, Equity, Income: Credit increases balance (credit - debit)
  if v_account.type in ('asset', 'expense') then
    v_balance := v_total_debit - v_total_credit;
  else
    v_balance := v_total_credit - v_total_debit;
  end if;
  
  return v_balance;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_balance_sheet_data(p_as_of_date timestamp with time zone)
 RETURNS TABLE(account_type text, type_label text, category text, category_label text, account_code text, account_name text, amount numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  return query
  select
    a.type as account_type,
    case a.type
      when 'asset' then 'ACTIVOS'
      when 'liability' then 'PASIVOS'
      when 'equity' then 'PATRIMONIO'
      else a.type
    end as type_label,
    a.category,
    case a.category
      when 'currentAsset' then 'Activos Circulantes'
      when 'fixedAsset' then 'Activos Fijos'
      when 'otherAsset' then 'Otros Activos'
      when 'currentLiability' then 'Pasivos Circulantes'
      when 'longTermLiability' then 'Pasivos Largo Plazo'
      when 'capital' then 'Capital'
      when 'retainedEarnings' then 'Utilidades Retenidas'
      else a.category
    end as category_label,
    a.code as account_code,
    a.name as account_name,
    case
      when a.type = 'asset' then
        coalesce(b.total_debit, 0) - coalesce(b.total_credit, 0)
      when a.type in ('liability', 'equity') then
        coalesce(b.total_credit, 0) - coalesce(b.total_debit, 0)
      else 0
    end::numeric(14,2) as amount
  from accounts a
  left join (
    select
      jl.tenant_id,
      jl.account_id,
      coalesce(sum(jl.debit_amount), 0) as total_debit,
      coalesce(sum(jl.credit_amount), 0) as total_credit
    from journal_lines jl
    join journal_entries je
      on je.id = jl.entry_id
     and je.tenant_id = jl.tenant_id
   where jl.tenant_id = (select public.user_tenant_id())
     and je.tenant_id = (select public.user_tenant_id())
     and je.status = 'posted'
     and je.entry_date <= p_as_of_date
   group by jl.tenant_id, jl.account_id
  ) b on b.account_id = a.id and b.tenant_id = a.tenant_id
  where a.type in ('asset', 'liability', 'equity')
    and a.is_active = true
    and a.tenant_id = (select public.user_tenant_id())
  group by a.id, a.code, a.name, a.type, a.category, b.total_debit, b.total_credit
  having (coalesce(b.total_debit, 0) <> 0 
       or coalesce(b.total_credit, 0) <> 0)
  order by 
    case a.type 
      when 'asset' then 1 
      when 'liability' then 2 
      when 'equity' then 3 
      else 4 
    end,
    a.category,
    a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_balances_by_category(p_account_category text, p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS TABLE(account_id uuid, account_code text, account_name text, account_type text, parent_id uuid, debit_total numeric, credit_total numeric, balance numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
begin
  return query
  select
    a.id as account_id,
    a.code as account_code,
    a.name as account_name,
    a.type as account_type,
    a.parent_id,
    coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)::numeric(14,2) as debit_total,
    coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)::numeric(14,2) as credit_total,
    case
      when a.type in ('asset', 'expense') then
        coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)
      else
        coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)
    end::numeric(14,2) as balance
  from accounts a
  left join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = (select public.user_tenant_id())
  left join journal_entries je on je.id = jl.entry_id
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and je.tenant_id = (select public.user_tenant_id())
  where a.category = p_account_category
    and a.is_active = true
    and a.tenant_id = (select public.user_tenant_id())
  group by a.id, a.code, a.name, a.type, a.parent_id
  order by a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_balances_by_type(p_account_type text, p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS TABLE(account_id uuid, account_code text, account_name text, account_category text, parent_id uuid, debit_total numeric, credit_total numeric, balance numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
begin
  return query
  select
    a.id as account_id,
    a.code as account_code,
    a.name as account_name,
    a.category as account_category,
    a.parent_id,
    coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)::numeric(14,2) as debit_total,
    coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)::numeric(14,2) as credit_total,
    case
      -- Assets and Expenses: Debit balance
      when a.type in ('asset', 'expense') then
        coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)
      -- Liabilities, Equity, Income: Credit balance
      else
        coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)
    end::numeric(14,2) as balance
  from accounts a
  left join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = (select public.user_tenant_id())
  left join journal_entries je on je.id = jl.entry_id
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and je.tenant_id = (select public.user_tenant_id())
  where a.type = p_account_type
    and a.is_active = true
    and a.tenant_id = (select public.user_tenant_id())
  group by a.id, a.code, a.name, a.category, a.parent_id, a.type
  order by a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_cumulative_balance(p_account_id uuid, p_as_of_date timestamp with time zone)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_account record;
  v_total_debit numeric(14,2) := 0;
  v_total_credit numeric(14,2) := 0;
  v_balance numeric(14,2) := 0;
begin
  select type into v_account
  from accounts
  where id = p_account_id
    and tenant_id = (select public.user_tenant_id());
  
  if not found then
    raise exception 'Account not found: %', p_account_id;
  end if;
  
  -- Sum all debits and credits up to the date
  select
    coalesce(sum(debit_amount), 0),
    coalesce(sum(credit_amount), 0)
  into v_total_debit, v_total_credit
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  where jl.account_id = p_account_id
    and je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and jl.tenant_id = (select public.user_tenant_id())
    and je.tenant_id = (select public.user_tenant_id());
  
  -- Calculate balance based on account type
  if v_account.type in ('asset', 'expense') then
    v_balance := v_total_debit - v_total_credit;
  else
    v_balance := v_total_credit - v_total_debit;
  end if;
  
  return v_balance;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_cumulative_balances_by_type(p_account_type text, p_as_of_date timestamp with time zone)
 RETURNS TABLE(account_id uuid, account_code text, account_name text, account_category text, parent_id uuid, debit_total numeric, credit_total numeric, balance numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
begin
  return query
  select
    a.id as account_id,
    a.code as account_code,
    a.name as account_name,
    a.category as account_category,
    a.parent_id,
    coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)::numeric(14,2) as debit_total,
    coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)::numeric(14,2) as credit_total,
    case
      when a.type in ('asset', 'expense') then
        coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)
      else
        coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)
    end::numeric(14,2) as balance
  from accounts a
  left join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = (select public.user_tenant_id())
  left join journal_entries je on je.id = jl.entry_id
    and je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and je.tenant_id = (select public.user_tenant_id())
  where a.type = p_account_type
    and a.is_active = true
    and a.tenant_id = (select public.user_tenant_id())
  group by a.id, a.code, a.name, a.category, a.parent_id, a.type
  order by a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_expense_breakdown(p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_limit integer DEFAULT 6)
 RETURNS TABLE(account_id uuid, account_code text, account_name text, amount numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  return query
  select
    a.id,
    a.code,
    a.name,
    coalesce(sum(jl.debit_amount), 0) - coalesce(sum(jl.credit_amount), 0)
      as amount
  from accounts a
  join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = (select public.user_tenant_id())
  join journal_entries je on je.id = jl.entry_id AND je.tenant_id = (select public.user_tenant_id())
  where a.type = 'expense'
    and a.is_active = true
    and a.tenant_id = (select public.user_tenant_id())
    and je.status = 'posted'
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
  group by a.id, a.code, a.name
  having coalesce(sum(jl.debit_amount), 0) - coalesce(sum(jl.credit_amount), 0) <> 0
  order by amount desc
  limit greatest(p_limit, 1);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_expense_period_details(p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_is_cash_flow boolean)
 RETURNS TABLE(id uuid, document_number text, description text, account_name text, amount numeric, transaction_date date, source_type text, account_id uuid, account_code text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  if p_is_cash_flow then
    return query
    select
      movement.id,
      movement.document_number,
      movement.description,
      movement.account_name,
      movement.amount,
      movement.transaction_date,
      movement.source_type,
      movement.account_id,
      movement.account_code
    from (
      -- Supplier payments already own their real cash date.
      select
        payment.id,
        invoice.invoice_number as document_number,
        coalesce(nullif(btrim(supplier.name), ''), 'Proveedor') as description,
        'Pago a Proveedor'::text as account_name,
        payment.amount::numeric(14,2) as amount,
        public.tenant_business_date(
          payment.tenant_id,
          payment.date
        ) as transaction_date,
        'purchase_payment'::text as source_type,
        null::uuid as account_id,
        null::text as account_code
      from public.purchase_payments payment
      left join public.purchase_invoices invoice
        on invoice.id = payment.invoice_id
       and invoice.tenant_id = payment.tenant_id
      left join public.suppliers supplier
        on supplier.id = invoice.supplier_id
       and supplier.tenant_id = payment.tenant_id
      where payment.date >= p_start_date
        and payment.date < p_end_date
        and payment.tenant_id = (select public.user_tenant_id())

      union all

      -- One row per actual operating-expense payment. A split payment remains
      -- two dated movements instead of being collapsed into expenses.paid_at.
      select
        payment.id,
        expense.expense_number,
        coalesce(
          nullif(btrim(expense.supplier_name), ''),
          'Gasto'
        ) as description,
        case
          when line_summary.line_count = 1 then line_summary.account_name
          else 'Varias cuentas'
        end as account_name,
        payment.amount::numeric(14,2) as amount,
        public.tenant_business_date(
          payment.tenant_id,
          payment.payment_date
        ) as transaction_date,
        'expense'::text as source_type,
        case
          when line_summary.line_count = 1 then line_summary.account_id
          else null::uuid
        end as account_id,
        case
          when line_summary.line_count = 1 then line_summary.account_code
          else null::text
        end as account_code
      from public.expense_payments payment
      join public.expenses expense
        on expense.id = payment.expense_id
       and expense.tenant_id = payment.tenant_id
      left join lateral (
        select
          count(*)::integer as line_count,
          (array_agg(account.id order by line.line_index, line.id))[1]
            as account_id,
          (array_agg(account.code order by line.line_index, line.id))[1]
            as account_code,
          (array_agg(account.name order by line.line_index, line.id))[1]
            as account_name
        from public.expense_lines line
        join public.accounts account
          on account.id = line.account_id
         and account.tenant_id = line.tenant_id
         and account.type = 'expense'
        where line.expense_id = expense.id
          and line.tenant_id = expense.tenant_id
      ) line_summary on true
      where payment.payment_date >= p_start_date
        and payment.payment_date < p_end_date
        and payment.tenant_id = (select public.user_tenant_id())
        and expense.posting_status <> 'void'

      union all

      -- An employee advance is cash when it is paid, not when a later payroll
      -- allocation consumes it.
      select
        advance.id,
        coalesce(nullif(btrim(advance.reference), ''), 'Anticipo')
          as document_number,
        concat_ws(
          ' ',
          'Anticipo a',
          nullif(btrim(employee.first_name), ''),
          nullif(btrim(employee.last_name), '')
        ) as description,
        coalesce(advance_account.name, 'Anticipos al Personal')
          as account_name,
        advance.amount::numeric(14,2) as amount,
        public.tenant_business_date(
          advance.tenant_id,
          advance.paid_at
        ) as transaction_date,
        'employee_advance'::text as source_type,
        advance_account.id as account_id,
        coalesce(advance_account.code, '1135') as account_code
      from public.employee_advances advance
      join public.employees employee
        on employee.id = advance.employee_id
       and employee.tenant_id = advance.tenant_id
      left join lateral (
        select account.id, account.code, account.name
        from public.accounts account
        where account.tenant_id = advance.tenant_id
          and account.code = '1135'
        order by account.id
        limit 1
      ) advance_account on true
      where advance.paid_at >= p_start_date
        and advance.paid_at < p_end_date
        and advance.tenant_id = (select public.user_tenant_id())
        and advance.status <> 'voided'

      union all

      -- Preserve genuinely legacy paid expenses that predate both transaction
      -- ledgers. They remain a fallback only and cannot duplicate a payment or
      -- an employee advance allocation.
      select
        expense.id,
        expense.expense_number,
        coalesce(
          nullif(btrim(expense.supplier_name), ''),
          'Gasto'
        ) as description,
        case
          when line_summary.line_count = 1 then line_summary.account_name
          else 'Varias cuentas'
        end as account_name,
        expense.total_amount::numeric(14,2) as amount,
        public.tenant_business_date(
          expense.tenant_id,
          expense.paid_at
        ) as transaction_date,
        'expense'::text as source_type,
        case
          when line_summary.line_count = 1 then line_summary.account_id
          else null::uuid
        end as account_id,
        case
          when line_summary.line_count = 1 then line_summary.account_code
          else null::text
        end as account_code
      from public.expenses expense
      left join lateral (
        select
          count(*)::integer as line_count,
          (array_agg(account.id order by line.line_index, line.id))[1]
            as account_id,
          (array_agg(account.code order by line.line_index, line.id))[1]
            as account_code,
          (array_agg(account.name order by line.line_index, line.id))[1]
            as account_name
        from public.expense_lines line
        join public.accounts account
          on account.id = line.account_id
         and account.tenant_id = line.tenant_id
         and account.type = 'expense'
        where line.expense_id = expense.id
          and line.tenant_id = expense.tenant_id
      ) line_summary on true
      where expense.payment_status = 'paid'
        and expense.paid_at >= p_start_date
        and expense.paid_at < p_end_date
        and expense.tenant_id = (select public.user_tenant_id())
        and expense.posting_status <> 'void'
        and not exists (
          select 1
          from public.expense_payments payment
          where payment.expense_id = expense.id
            and payment.tenant_id = expense.tenant_id
        )
        and not exists (
          select 1
          from public.employee_advance_allocations allocation
          join public.payroll_voucher_lines voucher_line
            on voucher_line.id = allocation.voucher_line_id
           and voucher_line.tenant_id = allocation.tenant_id
          where voucher_line.expense_id = expense.id
            and allocation.tenant_id = expense.tenant_id
        )
    ) movement
    order by
      movement.transaction_date desc,
      movement.amount desc,
      movement.id;
  else
    return query
    select
      entry.id,
      coalesce(entry.source_reference, ''),
      entry.description,
      account.name,
      (
        coalesce(sum(line.debit_amount), 0)
        - coalesce(sum(line.credit_amount), 0)
      )::numeric(14,2),
      entry.entry_date::date,
      'journal_entry'::text,
      account.id,
      account.code
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id
    join public.accounts account on account.id = line.account_id
    where entry.status = 'posted'
      and account.type = 'expense'
      and entry.entry_date >= p_start_date
      and entry.entry_date < p_end_date
      and entry.tenant_id = (select public.user_tenant_id())
      and line.tenant_id = (select public.user_tenant_id())
      and account.tenant_id = (select public.user_tenant_id())
    group by
      entry.id,
      entry.source_reference,
      entry.description,
      account.name,
      entry.entry_date,
      account.id,
      account.code
    having (
      coalesce(sum(line.debit_amount), 0)
      - coalesce(sum(line.credit_amount), 0)
    ) <> 0
    order by entry.entry_date desc, amount desc;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_income_expense_daily_timeseries(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS TABLE(period_start date, period_end date, income numeric, expense numeric)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with day_windows as (
    select
      (date_trunc('day', p_start_date) + make_interval(days => d.day_index))::date as period_start
    from generate_series(0, extract(days from (p_end_date - p_start_date))::integer) as d(day_index)
  )
  select
    dw.period_start::date,
    dw.period_start::date as period_end,
    coalesce(
      (
        select
          sum(coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0))
        from journal_lines jl
        join journal_entries je on je.id = jl.entry_id
        join accounts a on a.id = jl.account_id
        where je.status = 'posted'
          and a.type = 'income'
          and je.entry_date >= dw.period_start
          and je.entry_date < dw.period_start + interval '1 day'
          and je.tenant_id = (select public.user_tenant_id())
          and jl.tenant_id = (select public.user_tenant_id())
          and a.tenant_id = (select public.user_tenant_id())
      ),
      0
    )::numeric(14,2) as income,
    coalesce(
      (
        select
          sum(coalesce(jl.debit_amount, 0) - coalesce(jl.credit_amount, 0))
        from journal_lines jl
        join journal_entries je on je.id = jl.entry_id
        join accounts a on a.id = jl.account_id
        where je.status = 'posted'
          and a.type = 'expense'
          and je.entry_date >= dw.period_start
          and je.entry_date < dw.period_start + interval '1 day'
          and je.tenant_id = (select public.user_tenant_id())
          and jl.tenant_id = (select public.user_tenant_id())
          and a.tenant_id = (select public.user_tenant_id())
      ),
      0
    )::numeric(14,2) as expense
  from day_windows dw
  order by dw.period_start;
$function$;

CREATE OR REPLACE FUNCTION public.get_income_expense_daily_timeseries_internal(p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_is_cash_flow boolean DEFAULT false)
 RETURNS TABLE(period_start date, period_end date, income numeric, expense numeric)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with shop as (
    select coalesce(
      (select nullif(btrim(t.timezone), '')
         from public.tenants t
        where t.id = (select public.user_tenant_id())),
      'America/Santiago'
    ) as zone
  ),
  day_windows as (
    select (date_trunc('day', p_start_date)
      + make_interval(days => d.day_index))::date as period_start
      from generate_series(0, extract(days from (p_end_date-p_start_date))::integer) d(day_index)
  ),
  windows as (
    select dw.period_start,
           dw.period_start::timestamp at time zone shop.zone as starts_at,
           (dw.period_start + 1)::timestamp at time zone shop.zone as ends_at
      from day_windows dw cross join shop
  )
  select w.period_start, w.period_start,
         coalesce(case when p_is_cash_flow then (
           select sum(amount) from public.sales_payments sp
            where sp.date >= w.starts_at and sp.date < w.ends_at
              and sp.tenant_id= (select public.user_tenant_id())
              and sp.deleted_at is null
         ) else (
           select sum(coalesce(jl.credit_amount,0)-coalesce(jl.debit_amount,0))
             from public.journal_lines jl join public.journal_entries je on je.id=jl.entry_id
             join public.accounts a on a.id=jl.account_id
            where je.status='posted' and a.type='income'
              and je.entry_date >= w.period_start and je.entry_date < w.period_start + 1
              and je.tenant_id= (select public.user_tenant_id()) and jl.tenant_id= (select public.user_tenant_id())
              and a.tenant_id= (select public.user_tenant_id())
         ) end,0)::numeric(14,2),
         coalesce(case when p_is_cash_flow then (
           coalesce((select sum(amount) from public.purchase_payments pp
             where pp.date >= w.starts_at and pp.date < w.ends_at
               and pp.tenant_id= (select public.user_tenant_id())),0)
           + coalesce((select sum(amount) from public.expense_payments ep
             where ep.payment_date >= w.starts_at and ep.payment_date < w.ends_at
               and ep.tenant_id= (select public.user_tenant_id())),0)
           + coalesce((select sum(e.total_amount) from public.expenses e
             where e.payment_status='paid'
               and e.paid_at >= w.starts_at and e.paid_at < w.ends_at
               and e.tenant_id= (select public.user_tenant_id())
               and not exists (select 1 from public.expense_payments ep where ep.expense_id=e.id)
               and not exists (
                 select 1
                   from public.employee_advance_allocations aa
                   join public.payroll_voucher_lines l on l.id=aa.voucher_line_id
                  where l.expense_id=e.id
               )),0)
           + coalesce((select sum(amount) from public.employee_advances ea
             where ea.paid_at >= w.starts_at and ea.paid_at < w.ends_at
               and ea.tenant_id= (select public.user_tenant_id()) and ea.status <> 'voided'),0)
         ) else (
           select sum(coalesce(jl.debit_amount,0)-coalesce(jl.credit_amount,0))
             from public.journal_lines jl join public.journal_entries je on je.id=jl.entry_id
             join public.accounts a on a.id=jl.account_id
            where je.status='posted' and a.type='expense'
              and je.entry_date >= w.period_start and je.entry_date < w.period_start + 1
              and je.tenant_id= (select public.user_tenant_id()) and jl.tenant_id= (select public.user_tenant_id())
              and a.tenant_id= (select public.user_tenant_id())
         ) end,0)::numeric(14,2)
    from windows w order by w.period_start;
$function$;

CREATE OR REPLACE FUNCTION public.get_income_expense_timeseries(p_months integer DEFAULT 12)
 RETURNS TABLE(period_start date, period_end date, income numeric, expense numeric)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with month_windows as (
    select
      date_trunc('month', current_timestamp) - make_interval(months => m.month_index) as period_start
    from generate_series(0, greatest(p_months, 1) - 1) as m(month_index)
  )
  select
    mw.period_start::date,
    (mw.period_start + interval '1 month' - interval '1 day')::date as period_end,
    coalesce(
      (
        select
          sum(coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0))
        from journal_lines jl
        join journal_entries je on je.id = jl.entry_id
        join accounts a on a.id = jl.account_id
        where je.status = 'posted'
          and a.type = 'income'
          and je.entry_date >= mw.period_start
          and je.entry_date < mw.period_start + interval '1 month'
          and je.tenant_id = (select public.user_tenant_id())
          and jl.tenant_id = (select public.user_tenant_id())
          and a.tenant_id = (select public.user_tenant_id())
      ),
      0
    )::numeric(14,2) as income,
    coalesce(
      (
        select
          sum(coalesce(jl.debit_amount, 0) - coalesce(jl.credit_amount, 0))
        from journal_lines jl
        join journal_entries je on je.id = jl.entry_id
        join accounts a on a.id = jl.account_id
        where je.status = 'posted'
          and a.type = 'expense'
          and je.entry_date >= mw.period_start
          and je.entry_date < mw.period_start + interval '1 month'
          and je.tenant_id = (select public.user_tenant_id())
          and jl.tenant_id = (select public.user_tenant_id())
          and a.tenant_id = (select public.user_tenant_id())
      ),
      0
    )::numeric(14,2) as expense
  from month_windows mw
  order by mw.period_start;
$function$;

CREATE OR REPLACE FUNCTION public.get_income_expense_timeseries_internal(p_months integer DEFAULT 12, p_is_cash_flow boolean DEFAULT false)
 RETURNS TABLE(period_start date, period_end date, income numeric, expense numeric)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with shop as (
    select coalesce(
      (select nullif(btrim(t.timezone), '')
         from public.tenants t
        where t.id = (select public.user_tenant_id())),
      'America/Santiago'
    ) as zone
  ),
  month_windows as (
    select date_trunc('month', current_timestamp at time zone shop.zone)
      - make_interval(months => m.month_index) as month_start,
           shop.zone
      from shop
      cross join generate_series(0, greatest(p_months, 1) - 1) as m(month_index)
  ),
  windows as (
    select mw.month_start::date as period_start,
           (mw.month_start + interval '1 month')::date as next_start,
           mw.month_start at time zone mw.zone as starts_at,
           (mw.month_start + interval '1 month') at time zone mw.zone as ends_at
      from month_windows mw
  )
  select w.period_start,
         w.next_start - 1,
         coalesce(case when p_is_cash_flow then (
           select sum(amount) from public.sales_payments sp
            where sp.date >= w.starts_at and sp.date < w.ends_at
              and sp.tenant_id = (select public.user_tenant_id())
              and sp.deleted_at is null
         ) else (
           select sum(coalesce(jl.credit_amount,0)-coalesce(jl.debit_amount,0))
             from public.journal_lines jl
             join public.journal_entries je on je.id=jl.entry_id
             join public.accounts a on a.id=jl.account_id
            where je.status='posted' and a.type='income'
              and je.entry_date >= w.period_start and je.entry_date < w.next_start
              and je.tenant_id= (select public.user_tenant_id())
              and jl.tenant_id= (select public.user_tenant_id())
              and a.tenant_id= (select public.user_tenant_id())
         ) end, 0)::numeric(14,2),
         coalesce(case when p_is_cash_flow then (
           coalesce((select sum(amount) from public.purchase_payments pp
             where pp.date >= w.starts_at and pp.date < w.ends_at
               and pp.tenant_id= (select public.user_tenant_id())),0)
           + coalesce((select sum(amount) from public.expense_payments ep
             where ep.payment_date >= w.starts_at and ep.payment_date < w.ends_at
               and ep.tenant_id= (select public.user_tenant_id())),0)
           + coalesce((select sum(e.total_amount) from public.expenses e
             where e.payment_status='paid'
               and e.paid_at >= w.starts_at and e.paid_at < w.ends_at
               and e.tenant_id= (select public.user_tenant_id())
               and not exists (select 1 from public.expense_payments ep where ep.expense_id=e.id)
               and not exists (
                 select 1
                   from public.employee_advance_allocations aa
                   join public.payroll_voucher_lines l on l.id=aa.voucher_line_id
                  where l.expense_id=e.id
               )),0)
           + coalesce((select sum(amount) from public.employee_advances ea
             where ea.paid_at >= w.starts_at and ea.paid_at < w.ends_at
               and ea.tenant_id= (select public.user_tenant_id()) and ea.status <> 'voided'),0)
         ) else (
           select sum(coalesce(jl.debit_amount,0)-coalesce(jl.credit_amount,0))
             from public.journal_lines jl
             join public.journal_entries je on je.id=jl.entry_id
             join public.accounts a on a.id=jl.account_id
            where je.status='posted' and a.type='expense'
              and je.entry_date >= w.period_start and je.entry_date < w.next_start
              and je.tenant_id= (select public.user_tenant_id())
              and jl.tenant_id= (select public.user_tenant_id())
              and a.tenant_id= (select public.user_tenant_id())
         ) end,0)::numeric(14,2)
    from windows w order by w.period_start;
$function$;

CREATE OR REPLACE FUNCTION public.get_income_statement_data(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS TABLE(category text, category_label text, account_code text, account_name text, amount numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  return query
  select
    a.category,
    case a.category
      when 'operatingIncome' then 'Ingresos Operacionales'
      when 'nonOperatingIncome' then 'Ingresos No Operacionales'
      when 'costOfGoodsSold' then 'Costo de Ventas'
      when 'operatingExpense' then 'Gastos Operacionales'
      when 'financialExpense' then 'Gastos Financieros'
      when 'taxExpense' then 'Impuestos'
      else a.category
    end as category_label,
    a.code as account_code,
    a.name as account_name,
    case
      when a.type = 'income' then
        coalesce(sum(jl.credit_amount), 0) - coalesce(sum(jl.debit_amount), 0)
      when a.type = 'expense' then
        coalesce(sum(jl.debit_amount), 0) - coalesce(sum(jl.credit_amount), 0)
      else 0
    end::numeric(14,2) as amount
  from accounts a
  -- CRITICAL FIX: Use INNER JOIN to ensure we only sum lines that actually belong 
  -- to entries within the date range. LEFT JOIN was including all lines regardless of date match.
  join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = (select public.user_tenant_id())
  join journal_entries je on je.id = jl.entry_id
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and je.tenant_id = (select public.user_tenant_id())
  where a.type in ('income', 'expense')
    and a.is_active = true
    and a.tenant_id = (select public.user_tenant_id())
  group by a.id, a.code, a.name, a.type, a.category
  having (coalesce(sum(jl.debit_amount), 0) <> 0 
       or coalesce(sum(jl.credit_amount), 0) <> 0)
  order by a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_income_statement_data_internal(p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_is_cash_flow boolean DEFAULT false)
 RETURNS TABLE(category text, category_label text, account_code text, account_name text, amount numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_is_cash_flow then
    return query
    select 'operatingIncome'::text, 'Ingresos de Efectivo'::text,
           '4000'::text, 'Cobros de Clientes'::text,
           coalesce(sum(sp.amount), 0)::numeric(14,2)
      from public.sales_payments sp
     where sp.date >= p_start_date and sp.date <= p_end_date
       and sp.tenant_id = (select public.user_tenant_id())
    union all
    select 'costOfGoodsSold'::text, 'Egresos de Efectivo - Proveedores'::text,
           '5000'::text, 'Pagos a Proveedores'::text,
           coalesce(sum(pp.amount), 0)::numeric(14,2)
      from public.purchase_payments pp
     where pp.date >= p_start_date and pp.date <= p_end_date
       and pp.tenant_id = (select public.user_tenant_id())
    union all
    select a.category, 'Egresos de Efectivo - Gastos'::text, a.code, a.name,
           coalesce(sum(ep.amount * el.total / nullif(e.total_amount, 0)), 0)::numeric(14,2)
      from public.expense_payments ep
      join public.expenses e on e.id = ep.expense_id
      join public.expense_lines el on el.expense_id = e.id
      join public.accounts a on a.id = el.account_id
     where ep.payment_date >= p_start_date and ep.payment_date <= p_end_date
       and ep.tenant_id = (select public.user_tenant_id())
       and e.posting_status <> 'void' and a.type = 'expense'
     group by a.category, a.code, a.name
    union all
    select a.category, 'Egresos de Efectivo - Gastos'::text, a.code, a.name,
           coalesce(sum(el.total), 0)::numeric(14,2)
      from public.expenses e
      join public.expense_lines el on el.expense_id = e.id
      join public.accounts a on a.id = el.account_id
     where e.payment_status = 'paid'
       and e.paid_at >= p_start_date and e.paid_at <= p_end_date
       and e.tenant_id = (select public.user_tenant_id()) and a.type = 'expense'
       and not exists (select 1 from public.expense_payments ep where ep.expense_id = e.id)
       and not exists (
         select 1
           from public.employee_advance_allocations aa
           join public.payroll_voucher_lines l on l.id = aa.voucher_line_id
          where l.expense_id = e.id
       )
     group by a.category, a.code, a.name
    union all
    select 'operatingExpense'::text, 'Egresos de Efectivo - Gastos'::text,
           '1135'::text, 'Anticipos al Personal'::text,
           coalesce(sum(ea.amount), 0)::numeric(14,2)
      from public.employee_advances ea
     where ea.paid_at >= p_start_date and ea.paid_at <= p_end_date
       and ea.tenant_id = (select public.user_tenant_id()) and ea.status <> 'voided';
  else
    return query
    select a.category,
           case a.category
             when 'operatingIncome' then 'Ingresos Operacionales'
             when 'nonOperatingIncome' then 'Ingresos No Operacionales'
             when 'costOfGoodsSold' then 'Costo de Ventas'
             when 'operatingExpense' then 'Gastos Operacionales'
             when 'financialExpense' then 'Gastos Financieros'
             when 'taxExpense' then 'Impuestos'
             else a.category end,
           a.code, a.name,
           case when a.type = 'income'
             then coalesce(sum(jl.credit_amount), 0) - coalesce(sum(jl.debit_amount), 0)
             when a.type = 'expense'
             then coalesce(sum(jl.debit_amount), 0) - coalesce(sum(jl.credit_amount), 0)
             else 0 end::numeric(14,2)
      from public.accounts a
      join public.journal_lines jl on jl.account_id = a.id
       and jl.tenant_id = (select public.user_tenant_id())
      join public.journal_entries je on je.id = jl.entry_id
       and je.entry_date >= p_start_date and je.entry_date <= p_end_date
       and je.status = 'posted' and je.tenant_id = (select public.user_tenant_id())
     where a.type in ('income', 'expense') and a.is_active = true
       and a.tenant_id = (select public.user_tenant_id())
     group by a.id, a.code, a.name, a.type, a.category
    having coalesce(sum(jl.debit_amount), 0) <> 0
        or coalesce(sum(jl.credit_amount), 0) <> 0
     order by a.code;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_trial_balance(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS TABLE(account_code text, account_name text, account_type text, account_category text, debit_total numeric, credit_total numeric, balance numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  return query
  select
    a.code as account_code,
    a.name as account_name,
    a.type as account_type,
    a.category as account_category,
    coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)::numeric(14,2) as debit_total,
    coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)::numeric(14,2) as credit_total,
    case
      when a.type in ('asset', 'expense') then
        coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0)
      else
        coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0) - coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0)
    end::numeric(14,2) as balance
  from accounts a
  left join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = (select public.user_tenant_id())
  left join journal_entries je on je.id = jl.entry_id
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and je.tenant_id = (select public.user_tenant_id())
  where a.is_active = true
    and a.tenant_id = (select public.user_tenant_id())
  group by a.id, a.code, a.name, a.type, a.category
  having coalesce(sum(jl.debit_amount) filter (where je.id is not null), 0) <> 0 
      or coalesce(sum(jl.credit_amount) filter (where je.id is not null), 0) <> 0
  order by a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.verify_accounting_equation(p_as_of_date timestamp with time zone)
 RETURNS TABLE(is_balanced boolean, total_assets numeric, total_liabilities numeric, total_equity numeric, difference numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_assets numeric(14,2) := 0;
  v_liabilities numeric(14,2) := 0;
  v_equity numeric(14,2) := 0;
  v_diff numeric(14,2) := 0;
  v_is_balanced boolean := false;
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  -- Calculate total assets
  select coalesce(sum(
    coalesce(jl.debit_amount, 0) - coalesce(jl.credit_amount, 0)
  ), 0)
  into v_assets
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and a.type = 'asset'
    and jl.tenant_id = (select public.user_tenant_id())
    and je.tenant_id = (select public.user_tenant_id())
    and a.tenant_id = (select public.user_tenant_id());
  
  -- Calculate total liabilities
  select coalesce(sum(
    coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0)
  ), 0)
  into v_liabilities
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and a.type = 'liability'
    and jl.tenant_id = (select public.user_tenant_id())
    and je.tenant_id = (select public.user_tenant_id())
    and a.tenant_id = (select public.user_tenant_id());
  
  -- Calculate total equity
  select coalesce(sum(
    coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0)
  ), 0)
  into v_equity
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and a.type = 'equity'
    and jl.tenant_id = (select public.user_tenant_id())
    and je.tenant_id = (select public.user_tenant_id())
    and a.tenant_id = (select public.user_tenant_id());
  
  -- Calculate difference (should be near zero)
  v_diff := v_assets - (v_liabilities + v_equity);
  
  -- Consider balanced if difference is less than 1 peso (rounding tolerance)
  v_is_balanced := abs(v_diff) < 1.00;
  
  return query
  select v_is_balanced, v_assets, v_liabilities, v_equity, v_diff;
end;
$function$;

do $check$
declare
  v_different text;
begin
  select string_agg(coalesce(b.what, n.what), ', ') into v_different
    from pg_temp.accounting_answers() n
    full join answers_before b on b.shop = n.shop and b.what = n.what
   where n.answer is distinct from b.answer;
  if v_different is not null then
    raise exception 'R-134: these answers changed: %', v_different;
  end if;
end;
$check$;

commit;
