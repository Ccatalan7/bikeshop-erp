-- «Compras y gastos»: comprar y anotar un gasto sin llevar la contabilidad.
--
-- Desde 20261226180000 una cuenta tenía todo o no podía comprar: compras y gastos quedaron detrás del
-- acceso contable, que también abre banco, sueldos y resultado. Quien lleva el mesón pide a los proveedores,
-- ingresa lo que llega y anota el flete o el repuesto que compró al frente; para eso no necesita lo otro.
--
-- El permiso es `access_purchases`. Lo tienen siempre el administrador, el gerente, el contador y quien tenga
-- acceso contable; a los demás se les da en «Usuarios y roles». Hoy no lo tiene nadie más, así que al
-- aplicarse no cambia nada.
--
-- Qué abre:
--   - las compras enteras: el pedido, la factura, lo que llegó, su pago y a quién se le compra;
--   - los gastos que esa persona anotó, y el flete de una compra aunque lo haya anotado otra. Los corrige sólo
--     quien los anotó. Los demás gastos, los sueldos entre ellos, no;
--   - cuánto queda para comprar en la semana, sin de dónde sale (`purchase_budget_v1`);
--   - en «Hoy», «Pedir a …»; en la campana, los avisos de compras.
-- Qué sigue pidiendo contabilidad: asientos, banco, caja histórica, sueldos, impuestos, cierres, las notas de
-- crédito y lo que devuelve un proveedor.
--
-- De paso: un pedido de la web lo prepara cualquiera del taller (confirmar su pago sigue pidiendo
-- contabilidad), y Claude puede ayudarle a un cajero con el trabajo del taller igual que a un mecánico.
--
-- Prueba: supabase/tests/who_buys_does_not_need_the_books.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261230110000_who_buys_does_not_need_the_books.sql

begin;

set local lock_timeout = '3s';

-- 1. Quién compra. Para políticas: se calcula una vez por consulta.
create function public.rls_purchase_tenant_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(profile.tenant_id), '{}'::uuid[])
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
   where profile.user_id = auth.uid()
     and profile.is_active is true
     and (profile.role in ('admin', 'manager', 'accountant')
          or profile.permissions @> '{"access_accounting": true}'::jsonb
          or profile.permissions @> '{"access_purchases": true}'::jsonb)
$$;

revoke all on function public.rls_purchase_tenant_ids() from public, anon, authenticated, service_role;
grant execute on function public.rls_purchase_tenant_ids() to authenticated;
comment on function public.rls_purchase_tenant_ids() is
  'Talleres activos donde quien llama compra: lleva la contabilidad o tiene «Compras y gastos».';

create function public.require_purchases_internal()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is not null and not (v_tenant = any (public.rls_purchase_tenant_ids())) then
    raise exception 'purchases_access_required' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.require_purchases_internal() from public, anon, authenticated, service_role;

-- Un gasto: con contabilidad, cualquiera; con compras, el que esa persona anotó. Sin una persona detrás (el
-- servidor, un reloj) no hay permiso que mirar.
create function public.require_expense_internal(p_expense_id uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or public.can_manage_tenant_accounting(v_tenant) then
    return;
  end if;
  perform public.require_purchases_internal();
  if exists (select 1 from public.expenses expense
              where expense.id = p_expense_id and expense.created_by is distinct from auth.uid()) then
    raise exception 'expense_of_another_person' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.require_expense_internal(uuid) from public, anon, authenticated, service_role;

-- Los gastos que son de una compra: su flete. Va por función para que la política de `expenses` no dependa de
-- la de `expense_links`, que depende de ella.
create function public.rls_purchase_expense_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(distinct link.expense_id), '{}'::uuid[])
    from public.expense_links link
   where link.purchase_invoice_id is not null
     and link.tenant_id = any (public.rls_purchase_tenant_ids())
$$;

revoke all on function public.rls_purchase_expense_ids() from public, anon, authenticated, service_role;
grant execute on function public.rls_purchase_expense_ids() to authenticated;
comment on function public.rls_purchase_expense_ids() is
  'Gastos atados a una compra, de los talleres donde quien llama compra. Para políticas: se calcula una vez por consulta.';

-- 2. Las tablas.
do $reach$
declare
  v_table text;
  v_accounting constant text := 'coalesce(tenant_id = any ((select public.rls_accounting_tenant_ids())::uuid[]), false)';
  v_purchases constant text := 'coalesce(tenant_id = any ((select public.rls_purchase_tenant_ids())::uuid[]), false)';
  v_mail constant text := 'coalesce(tenant_id = any ((select public.rls_permitted_tenant_ids(array[''admin'', ''manager'', ''accountant''], ''read_mail''))::uuid[]), false)';
  v_users constant text := 'coalesce(tenant_id = (select public.rls_hr_tenant_id()), false)';
  v_settings constant text := 'coalesce(tenant_id = any ((select public.rls_settings_tenant_ids())::uuid[]), false)';
  v_notice text;
begin
  -- Las compras, con lo que compone su saldo. Una nota de crédito o una devolución se lee; anotarla pide
  -- contabilidad en su función.
  foreach v_table in array array[
    'external_parties', 'external_party_identifiers', 'purchase_credit_note_control_settings',
    'purchase_credit_note_lines', 'purchase_credit_notes', 'purchase_invoice_lines',
    'purchase_invoice_source_components', 'purchase_invoice_source_resolutions', 'purchase_invoices',
    'purchase_payment_edit_events', 'purchase_payments', 'purchase_supplier_refund_control_settings',
    'purchase_supplier_refunds', 'received_tax_documents'
  ] loop
    execute format('alter policy needs_accounting on public.%I rename to needs_purchases', v_table);
    execute format('alter policy needs_purchases on public.%I using (%2$s) with check (%2$s)', v_table, v_purchases);
  end loop;

  -- Lo que un gasto necesita para anotarse se lee; cambiarlo pide contabilidad. Son nombres y códigos, sin saldos.
  foreach v_table in array array['accounts', 'expense_categories', 'expense_templates'] loop
    execute format('alter policy needs_accounting on public.%I rename to needs_purchases', v_table);
    execute format('alter policy needs_purchases on public.%I using (%s) with check (%s)', v_table, v_purchases, v_accounting);
    execute format('create policy delete_needs_accounting on public.%I as restrictive for delete to authenticated using (%s)', v_table, v_accounting);
  end loop;

  -- Los gastos: los propios y los de una compra. Se escriben sólo los propios.
  execute 'alter policy needs_accounting on public.expenses rename to needs_purchases';
  execute format(
    'alter policy needs_purchases on public.expenses using (%1$s or (%2$s and (created_by = (select auth.uid())'
    || ' or id = any ((select public.rls_purchase_expense_ids())::uuid[])))) with check (%1$s or (%2$s and created_by = (select auth.uid())))',
    v_accounting, v_purchases);
  execute format('create policy delete_needs_own on public.expenses as restrictive for delete to authenticated using (%s or created_by = (select auth.uid()))',
    v_accounting);
  foreach v_table in array array['expense_lines', 'expense_payments', 'expense_attachments', 'expense_links'] loop
    execute format('alter policy needs_accounting on public.%I rename to needs_purchases', v_table);
    execute format(
      'alter policy needs_purchases on public.%I using (%2$s or (%3$s and expense_id in (select expense.id from public.expenses expense)))'
      || ' with check (%2$s or (%3$s and expense_id in (select expense.id from public.expenses expense where expense.created_by = (select auth.uid()))))',
      v_table, v_accounting, v_purchases);
    execute format(
      'create policy delete_needs_own on public.%I as restrictive for delete to authenticated using (%s'
      || ' or expense_id in (select expense.id from public.expenses expense where expense.created_by = (select auth.uid())))',
      v_table, v_accounting);
  end loop;

  -- La factura o el catálogo que mandó un proveedor.
  execute format('alter policy files_of_the_work on public.app_files using (%1$s) with check (%1$s)',
    'uploaded_by = (select auth.uid()) or context_type in (''customer'', ''job'') or ' || v_accounting
    || ' or (context_type = ''supplier'' and ' || v_purchases || ')');

  v_notice := 'coalesce(recipient_user_id = (select auth.uid()), false) or case public.erp_notice_permission_internal(route)'
    || ' when ''accounting'' then ' || v_accounting
    || ' when ''purchases'' then ' || v_purchases
    || ' when ''users'' then ' || v_users
    || ' when ''settings'' then ' || v_settings
    || ' when ''mail'' then ' || v_mail
    || ' else true end';
  execute format('alter policy notice_follows_its_screen on public.erp_notifications using (%1$s) with check (%1$s)', v_notice);
end;
$reach$;

-- 3. A qué permiso pertenece la pantalla de un aviso. Un pedido de la web es trabajo del taller.
create or replace function public.erp_notice_permission_internal(p_route text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_route ~ '^/(purchases/box|website/orders)([/?]|$)' then null
    when p_route ~ '^/purchases([/?]|$)' then 'purchases'
    when p_route ~ '^/(accounting|tax-reports|hr/payroll|sales/payments|sales/reports)([/?]|$)' then 'accounting'
    when p_route ~ '^/(hr|settings/users)([/?]|$)' then 'users'
    when p_route ~ '^/(settings|website|taller/claude)([/?]|$)' then 'settings'
    when p_route ~ '^/mail([/?]|$)' then 'mail'
  end
$$;

-- 4. Una línea en cada función, con el resto como está en producción.
do $patch$
declare
  v_item record;
  v_oid oid;
  v_definition text;
  v_accounting constant text := '  perform public.require_accounting_internal();';
begin
  for v_item in
    select * from (values
      ('account_has_permission_internal', null,
       '    or (p_permission = ''users'' and',
       E'    or (p_permission = ''purchases'' and (p_role in (''manager'', ''accountant'') or p_permissions @> ''{"access_accounting": true}'' or p_permissions @> ''{"access_purchases": true}''))\n'
       '    or (p_permission = ''users'' and'),
      ('broadcast_erp_notification_change', null,
       '            or (v_permission = ''users'' and',
       E'            or (v_permission = ''purchases'' and (profile.role in (''manager'', ''accountant'') or profile.permissions @> ''{"access_accounting": true}'' or profile.permissions @> ''{"access_purchases": true}''))\n'
       '            or (v_permission = ''users'' and'),
      ('agent_today_kind_reaches_me_internal', '9b5fec006f36f870af15fea22694e066',
       '      or (p_kind in (''cash_count'', ''freight_pay'')',
       E'      or (p_kind = ''stock_buy'' and p_tenant = any (public.rls_purchase_tenant_ids()))\n'
       '      or (p_kind in (''cash_count'', ''freight_pay'')'),
      ('assistant_capabilities_internal_v2', '151d323e0b8fab80cd937a52b97cfbf5',
       E'     or v_permissions @> ''{"access_accounting":true}''::jsonb then\n    v_capabilities := array_append(v_capabilities, ''ai.read.purchases'');',
       E'     or v_permissions @> ''{"access_accounting":true}''::jsonb\n     or v_permissions @> ''{"access_purchases":true}''::jsonb then\n    v_capabilities := array_append(v_capabilities, ''ai.read.purchases'');'),
      ('assistant_capabilities_internal_v2', null,
       'p_profile_role in (''owner'', ''admin'', ''manager'', ''mechanic'')',
       'p_profile_role in (''owner'', ''admin'', ''manager'', ''mechanic'', ''cashier'')'),
      ('expense_entry_check_v1', '0334ebb55929cbd9c3aeed8217fc910f',
       'any (public.rls_accounting_tenant_ids())', 'any (public.rls_purchase_tenant_ids())'),
      -- «Ya está anotado»: si lo anotó otra persona se dice igual, sin ofrecer abrirlo. De un sueldo, nada.
      ('expense_entry_check_v1', null,
       '''noted'', case when v_noted.id is not null then jsonb_build_object(',
       '''noted'', case when v_noted.id is not null and (public.can_manage_tenant_accounting(v_tenant)'
       || ' or not exists (select 1 from public.payroll_voucher_lines line where line.expense_id = v_noted.id)) then jsonb_build_object('
       || E'\n      ''opens'', public.can_manage_tenant_accounting(v_tenant) or v_noted.created_by is not distinct from auth.uid()'
       || ' or v_noted.id = any (public.rls_purchase_expense_ids()),'),
      ('save_expense_aggregate', '7b1bc8b6ca4dba76179fa39d22ae14aa', v_accounting, '  perform public.require_expense_internal(p_expense_id);'),
      ('rebuild_expense_journal_entry', '604610b1c57ef432a5a4b7e3e3716633', v_accounting, '  perform public.require_expense_internal(p_expense_id);'),
      ('get_expense_aggregate_save_operation', 'c72b0164f3982e5800b3cc03b2eca804', v_accounting, '  perform public.require_purchases_internal();'),
      ('void_purchase_goods_receipt', null, v_accounting, '  perform public.require_purchases_internal();'),
      ('create_purchase_supplier_return', null, v_accounting, '  perform public.require_purchases_internal();'),
      ('void_purchase_supplier_return', null, v_accounting, '  perform public.require_purchases_internal();'),
      ('global_search_records_v1', 'c19682c3b3d396f44d9a25881a235dc4',
       E'  if v_stock is null and (not v_doc_state or v_payable)\n     and (p_kinds is null or ''purchase'' = any(p_kinds))',
       E'  if p_tenant_id = any (public.rls_purchase_tenant_ids())\n     and v_stock is null and (not v_doc_state or v_payable)\n     and (p_kinds is null or ''purchase'' = any(p_kinds))')
    ) as listed(routine_name, body_md5, before_text, after_text)
  loop
    select routine.oid into strict v_oid
      from pg_proc routine
     where routine.pronamespace = 'public'::regnamespace and routine.proname = v_item.routine_name;
    v_definition := pg_get_functiondef(v_oid);
    if v_item.body_md5 is not null
       and (select md5(routine.prosrc) from pg_proc routine where routine.oid = v_oid) <> v_item.body_md5
       or length(v_definition) - length(replace(v_definition, v_item.before_text, '')) <> length(v_item.before_text) then
      raise exception '% changed since it was read: review before patching', v_item.routine_name;
    end if;
    execute replace(v_definition, v_item.before_text, v_item.after_text);
  end loop;

  -- Anotar una nota de crédito o dar algo por perdido mueve plata: contabilidad, igual que anularlo.
  for v_item in
    select * from (values
      ('create_purchase_credit_note', '8abc54fee36f05a76d97eb32099b8cad'),
      ('resolve_purchase_receipt_with_credit_note', 'e05c6d45ba343984da066a13b3a5f4dd'),
      ('resolve_purchase_receipt_with_documented_loss', '30c983bdf2df23453eb33bfa5128a2a5')
    ) as listed(routine_name, body_md5)
  loop
    select routine.oid into strict v_oid
      from pg_proc routine
     where routine.pronamespace = 'public'::regnamespace and routine.proname = v_item.routine_name;
    v_definition := pg_get_functiondef(v_oid);
    if (select md5(routine.prosrc) from pg_proc routine where routine.oid = v_oid) <> v_item.body_md5 then
      raise exception '% changed since it was read: review before patching', v_item.routine_name;
    end if;
    execute regexp_replace(v_definition, E'\\n[ \\t]*begin\\M', E'\nbegin\n  perform public.require_accounting_internal();\n ', 'i');
  end loop;
end;
$patch$;

-- 5. Cuánto queda para comprar. Con contabilidad, la cuenta entera de siempre; con compras, lo de la semana y
--    hasta cuánto puede llegar un pedido, ya descontado lo que viene por pagar y lo que hay que dejar guardado.
--    Más de tres semanas en un solo pedido lo decide quien lleva la cuenta: el tope no pasa de ahí y tampoco
--    deja leer cuánto hay.
create function public.purchase_budget_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_ahead jsonb;
  v_budget bigint;
  v_spare bigint;
begin
  if v_tenant is null or auth.uid() is null or not (v_tenant = any (public.rls_purchase_tenant_ids())) then
    raise exception using errcode = '42501', message = 'purchase_budget_forbidden';
  end if;
  v_ahead := public.cash_ahead_internal(v_tenant, 6, clock_timestamp());
  if public.can_manage_tenant_accounting(v_tenant) then
    return v_ahead;
  end if;
  v_budget := coalesce((v_ahead->>'budget')::bigint, 0);
  select min((week.item->>'balance')::bigint) - coalesce((v_ahead->>'cushion')::bigint, 0) into v_spare
    from jsonb_array_elements(v_ahead->'weeks') week(item);
  return jsonb_build_object(
    'only_budget', true,
    'today', v_ahead->'today',
    'budget', v_budget,
    'weeks', jsonb_build_array(jsonb_build_object(
      'from', v_ahead#>'{weeks,0,from}', 'to', v_ahead#>'{weeks,0,to}',
      'balance', greatest(least(coalesce(v_spare, 0), 3 * v_budget), 0))));
end;
$$;

revoke all on function public.purchase_budget_v1() from public, anon, authenticated, service_role;
grant execute on function public.purchase_budget_v1() to authenticated;
comment on function public.purchase_budget_v1() is
  'Cuánto queda para comprar. Sin acceso contable no trae plata, sueldos ni pagos: lo de la semana y hasta cuánto puede llegar un pedido.';

commit;
