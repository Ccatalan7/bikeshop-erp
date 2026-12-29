-- Vuelta atrás de 20261230110000_who_buys_does_not_need_the_books.sql: compras y gastos vuelven a pedir
-- acceso contable. Una cuenta con «Compras y gastos» deja de abrirlos; lo que anotó queda. La app que pregunta
-- `purchase_budget_v1` deja de mostrar cuánto queda para comprar y sigue funcionando.

begin;

set local lock_timeout = '3s';

do $back$
declare
  v_table text;
  v_item record;
  v_oid oid;
  v_definition text;
  v_accounting constant text := 'coalesce(tenant_id = any ((select public.rls_accounting_tenant_ids())::uuid[]), false)';
  v_mail constant text := 'coalesce(tenant_id = any ((select public.rls_permitted_tenant_ids(array[''admin'', ''manager'', ''accountant''], ''read_mail''))::uuid[]), false)';
  v_users constant text := 'coalesce(tenant_id = (select public.rls_hr_tenant_id()), false)';
  v_settings constant text := 'coalesce(tenant_id = any ((select public.rls_settings_tenant_ids())::uuid[]), false)';
begin
  for v_table in
    select c.relname from pg_policy p join pg_class c on c.oid = p.polrelid
     where c.relnamespace = 'public'::regnamespace and p.polname = 'needs_purchases'
  loop
    execute format('alter policy needs_purchases on public.%I rename to needs_accounting', v_table);
    execute format('alter policy needs_accounting on public.%I using (%2$s) with check (%2$s)', v_table, v_accounting);
  end loop;
  for v_item in
    select c.relname, p.polname from pg_policy p join pg_class c on c.oid = p.polrelid
     where c.relnamespace = 'public'::regnamespace and p.polname in ('delete_needs_own', 'delete_needs_accounting')
  loop
    execute format('drop policy %I on public.%I', v_item.polname, v_item.relname);
  end loop;
  execute format('alter policy files_of_the_work on public.app_files using (%1$s) with check (%1$s)',
    'uploaded_by = (select auth.uid()) or context_type in (''customer'', ''job'') or ' || v_accounting);
  execute format('alter policy notice_follows_its_screen on public.erp_notifications using (%1$s) with check (%1$s)',
    'coalesce(recipient_user_id = (select auth.uid()), false) or case public.erp_notice_permission_internal(route)'
    || ' when ''accounting'' then ' || v_accounting
    || ' when ''users'' then ' || v_users
    || ' when ''settings'' then ' || v_settings
    || ' when ''mail'' then ' || v_mail
    || ' else true end');

  for v_item in
    select * from (values
      ('account_has_permission_internal',
       E'    or (p_permission = ''purchases'' and (p_role in (''manager'', ''accountant'') or p_permissions @> ''{"access_accounting": true}'' or p_permissions @> ''{"access_purchases": true}''))\n', ''),
      ('broadcast_erp_notification_change',
       E'            or (v_permission = ''purchases'' and (profile.role in (''manager'', ''accountant'') or profile.permissions @> ''{"access_accounting": true}'' or profile.permissions @> ''{"access_purchases": true}''))\n', ''),
      ('agent_today_kind_reaches_me_internal', E'      or (p_kind = ''stock_buy'' and p_tenant = any (public.rls_purchase_tenant_ids()))\n', ''),
      ('assistant_capabilities_internal_v2', E'\n     or v_permissions @> ''{"access_purchases":true}''::jsonb', ''),
      ('assistant_capabilities_internal_v2', ', ''mechanic'', ''cashier'')', ', ''mechanic'')'),
      ('expense_entry_check_v1', 'public.rls_purchase_tenant_ids()', 'public.rls_accounting_tenant_ids()'),
      ('expense_entry_check_v1',
       ' and (public.can_manage_tenant_accounting(v_tenant)'
       || ' or not exists (select 1 from public.payroll_voucher_lines line where line.expense_id = v_noted.id)) then jsonb_build_object('
       || E'\n      ''opens'', public.can_manage_tenant_accounting(v_tenant) or v_noted.created_by is not distinct from auth.uid()'
       || ' or v_noted.id = any (public.rls_purchase_expense_ids()),', ' then jsonb_build_object('),
      ('save_expense_aggregate', 'public.require_expense_internal(p_expense_id)', 'public.require_accounting_internal()'),
      ('rebuild_expense_journal_entry', 'public.require_expense_internal(p_expense_id)', 'public.require_accounting_internal()'),
      ('get_expense_aggregate_save_operation', 'public.require_purchases_internal()', 'public.require_accounting_internal()'),
      ('void_purchase_goods_receipt', 'public.require_purchases_internal()', 'public.require_accounting_internal()'),
      ('create_purchase_supplier_return', 'public.require_purchases_internal()', 'public.require_accounting_internal()'),
      ('void_purchase_supplier_return', 'public.require_purchases_internal()', 'public.require_accounting_internal()'),
      ('global_search_records_v1', E'p_tenant_id = any (public.rls_purchase_tenant_ids())\n     and ', '')
    ) as listed(routine_name, before_text, after_text)
  loop
    select routine.oid into strict v_oid
      from pg_proc routine
     where routine.pronamespace = 'public'::regnamespace and routine.proname = v_item.routine_name;
    v_definition := pg_get_functiondef(v_oid);
    if position(v_item.before_text in v_definition) = 0 then
      raise exception '% is not as 20261230110000 left it', v_item.routine_name;
    end if;
    execute replace(v_definition, v_item.before_text, v_item.after_text);
  end loop;
end;
$back$;

create or replace function public.erp_notice_permission_internal(p_route text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_route ~ '^/purchases/box([/?]|$)' then null
    when p_route ~ '^/(accounting|tax-reports|purchases|hr/payroll|sales/payments|sales/reports|website/orders)([/?]|$)' then 'accounting'
    when p_route ~ '^/(hr|settings/users)([/?]|$)' then 'users'
    when p_route ~ '^/(settings|website|taller/claude)([/?]|$)' then 'settings'
    when p_route ~ '^/mail([/?]|$)' then 'mail'
  end
$$;

drop function public.purchase_budget_v1();
drop function public.require_expense_internal(uuid);
drop function public.require_purchases_internal();
drop function public.rls_purchase_expense_ids();
drop function public.rls_purchase_tenant_ids();

commit;

-- Las notas de crédito, las pérdidas documentadas y lo que devuelve un proveedor siguen pidiendo contabilidad.
