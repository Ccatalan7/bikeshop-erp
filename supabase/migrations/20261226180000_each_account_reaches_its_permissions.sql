-- Cada cuenta llega hasta donde dicen sus permisos (dueño, 2026-12-26: «restringir todo lo que
-- es más sensible… igual no quiero limitarlo tanto porque quiero que pueda usarla para trabajar
-- también»).
--
-- La primera cuenta de un mecánico. Los permisos son los ocho de «Usuarios y roles»; aquí la base
-- los aplica en todo lo que les toca, y la app esconde lo mismo (`lib/shared/access/`):
--   - contabilidad («Acceso contable»): cuentas, asientos, gastos, caja, impuestos, compras y sus
--     pagos;
--   - ajustes («Editar configuración»): datos de la empresa, medios de pago, canales y sitio;
--   - correo del negocio: quienes ya reciben su resumen (administrador, gerente, contador, cajero);
--   - «Editar precios» y «Eliminar facturas» dicen lo que hacen;
--   - un aviso lo ve quien puede abrir la pantalla a la que lleva.
-- El trabajo del taller no pide nada nuevo: trabajos, bicicletas, clientes, chats, inventario,
-- ventas, tareas y la caja que llega de un proveedor siguen siendo de todo el equipo. Los disparadores que asientan una venta o mueven
-- stock son SECURITY DEFINER, así que un mecánico termina, entrega y cobra como siempre.
--
-- Cómo: una política restrictiva se suma a la que ya filtra por taller. No se reescribe ninguna.
-- Prueba: supabase/tests/each_account_reaches_its_permissions.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261226180000_each_account_reaches_its_permissions.sql

begin;

set local lock_timeout = '2s';

-- 1. Preguntas que se hacen una vez por consulta.

-- Los talleres donde la cuenta tiene uno de estos roles o este permiso.
create or replace function public.rls_permitted_tenant_ids(p_roles text[], p_permission text)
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
     and (profile.role = any (p_roles)
          or profile.permissions @> jsonb_build_object(p_permission, true))
$$;

revoke all on function public.rls_permitted_tenant_ids(text[], text) from public, anon, authenticated, service_role;
grant execute on function public.rls_permitted_tenant_ids(text[], text) to authenticated;

comment on function public.rls_permitted_tenant_ids(text[], text) is
  'Talleres activos donde quien llama tiene uno de estos roles o este permiso. Para políticas: se calcula una vez por consulta.';

-- 2. Para las funciones: a una persona del taller, le exige el permiso. Sin persona (el servidor, un
--    reloj, un disparador) no hay permiso que mirar, y a quien no es del taller lo rechaza la función
--    misma, como siempre.
create or replace function public.require_accounting_internal()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is not null and not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'accounting_access_required' using errcode = '42501';
  end if;
end;
$$;

create or replace function public.require_settings_internal()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is not null and not public.can_edit_tenant_settings(v_tenant) then
    raise exception 'settings_access_required' using errcode = '42501';
  end if;
end;
$$;

-- La caja del mostrador: la abre quien cobra, igual que `record_cash_count_v1`.
create or replace function public.require_register_internal()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is not null
     and not public.can_manage_tenant_accounting(v_tenant)
     and not (v_tenant = any (public.rls_permitted_tenant_ids(array['cashier'], 'access_pos'))) then
    raise exception 'register_access_required' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.require_accounting_internal() from public, anon, authenticated, service_role;
revoke all on function public.require_settings_internal() from public, anon, authenticated, service_role;
revoke all on function public.require_register_internal() from public, anon, authenticated, service_role;

-- Funciones que sólo pedían ser del taller. El permiso se pregunta en la primera línea.
do $guard$
declare
  v_item record;
  v_routine oid;
  v_found integer;
  v_definition text;
  v_patched text;
begin
  for v_item in
    select * from (values
      ('save_expense_aggregate', 'require_accounting_internal'),
      ('rebuild_expense_journal_entry', 'require_accounting_internal'),
      ('get_expense_aggregate_save_operation', 'require_accounting_internal'),
      ('record_freight_expense_v1', 'require_register_internal'),
      ('list_cash_counts_v1', 'require_register_internal'),
      ('day_close_v1', 'require_accounting_internal'),
      ('void_purchase_goods_receipt', 'require_accounting_internal'),
      ('create_purchase_supplier_return', 'require_accounting_internal'),
      ('void_purchase_supplier_return', 'require_accounting_internal'),
      ('void_purchase_credit_note', 'require_accounting_internal'),
      ('void_purchase_supplier_refund', 'require_accounting_internal'),
      ('void_purchase_receipt_documented_loss', 'require_accounting_internal'),
      ('void_sales_return_quarantine_resolution', 'require_accounting_internal'),
      ('upsert_company_setting', 'require_settings_internal'),
      ('save_online_shipping_zones', 'require_settings_internal'),
      ('save_online_shipping_bike_categories_v1', 'require_settings_internal'),
      ('set_online_order_test_flag', 'require_settings_internal')
    ) as listed(routine_name, guard_name)
  loop
    select count(*), min(routine.oid::bigint)::oid
      into v_found, v_routine
      from pg_proc routine
     where routine.pronamespace = 'public'::regnamespace
       and routine.proname = v_item.routine_name;
    if v_found <> 1 then
      raise exception 'Expected exactly one public.%, found %', v_item.routine_name, v_found;
    end if;
    v_definition := pg_get_functiondef(v_routine);
    continue when position('public.' || v_item.guard_name || '()' in v_definition) > 0;
    -- El primer «begin» a comienzo de línea abre el cuerpo.
    v_patched := regexp_replace(
      v_definition,
      E'\\n[ \\t]*begin\\M',
      E'\nbegin\n  perform public.' || v_item.guard_name || E'();\n ',
      'i');
    if v_patched = v_definition then
      raise exception 'public.% changed shape, review before patching', v_item.routine_name;
    end if;
    execute v_patched;
  end loop;
end;
$guard$;

-- Dar por pagado un pedido de la web: es `language sql`, así que el permiso va en una consulta antes.
do $order$
declare
  v_definition text := pg_get_functiondef('public.confirm_online_order_payment(uuid, text, timestamptz)'::regprocedure);
  v_line constant text := '  select public.online_transfer_payment_internal(public.user_tenant_id()';
begin
  if position('require_accounting_internal' in v_definition) = 0 then
    if (length(v_definition) - length(replace(v_definition, v_line, ''))) <> length(v_line) then
      raise exception 'confirm_online_order_payment changed shape, review before patching';
    end if;
    execute replace(v_definition, v_line, E'  select public.require_accounting_internal();\n' || v_line);
  end if;
end;
$order$;

-- Toda la bandeja del correo pasa por aquí.
create or replace function public.mail_require_staff_internal()
returns uuid
language plpgsql
stable
security definer
set search_path = 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null
     or not (v_tenant = any (public.rls_permitted_tenant_ids(
               array['admin', 'manager', 'accountant', 'cashier'], 'read_mail'))) then
    raise exception 'mail_forbidden' using errcode = '42501';
  end if;
  return v_tenant;
end;
$$;

-- 3. El Inicio: las cifras del taller son de todos; lo que se paga a los mecánicos es de la nómina.
alter function public.get_strategic_dashboard_metrics(timestamptz, timestamptz)
  rename to strategic_dashboard_metrics_internal;
revoke all on function public.strategic_dashboard_metrics_internal(timestamptz, timestamptz)
  from public, anon, authenticated, service_role;

create function public.get_strategic_dashboard_metrics(p_start_date timestamptz, p_end_date timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_metrics jsonb := public.strategic_dashboard_metrics_internal(p_start_date, p_end_date);
begin
  if public.can_manage_tenant_accounting(public.user_tenant_id()) then
    return v_metrics;
  end if;
  return jsonb_set(v_metrics, '{value}', (v_metrics -> 'value') - array[
    'paidMechanicCost', 'pendingMechanicCost', 'attendanceEstimatedMechanicCost',
    'mechanicCostSource', 'mechanicCostUsed', 'laborContribution', 'laborContributionRate']);
end;
$$;

revoke all on function public.get_strategic_dashboard_metrics(timestamptz, timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function public.get_strategic_dashboard_metrics(timestamptz, timestamptz)
  to authenticated, service_role;
comment on function public.get_strategic_dashboard_metrics(timestamptz, timestamptz) is
  'Métricas del taller y del inventario para el Inicio. Sin acceso contable, sin lo que se paga a los mecánicos.';

-- 4. «Hoy»: contar la caja y el flete por pagar, a quien cobra; comprar y confirmar una transferencia,
--    a quien tiene acceso contable. La caja que llega la ingresa cualquiera del taller, como siempre.
--    Sólo se filtra lo que se entrega: lo que se vio hoy y lo que quedó hecho se anota igual.
do $today$
declare
  v_definition text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
  v_line constant text := '         and (n.audience = ''shop'' or v_owner is null or v_owner = v_actor)), ''[]''::jsonb),';
  v_next constant text := '         and (n.audience = ''shop'' or v_owner is null or v_owner = v_actor)
         and (n.kind not in (''stock_buy'', ''web_transfer'', ''cash_count'', ''freight_pay'')
              or (select public.can_manage_tenant_accounting(v_tenant))
              or (n.kind in (''cash_count'', ''freight_pay'')
                  and (select v_tenant = any (public.rls_permitted_tenant_ids(array[''cashier''], ''access_pos'')))))), ''[]''::jsonb),';
begin
  if position('''freight_pay''' in v_definition) = 0 then
    if (length(v_definition) - length(replace(v_definition, v_line, ''))) <> length(v_line) then
      raise exception 'agent_today_v1 changed shape, review before patching';
    end if;
    execute replace(v_definition, v_line, v_next);
  end if;
end;
$today$;

-- 5. Los avisos. Qué permiso pide uno lo dice la pantalla a la que lleva; null: es de todos.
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

revoke all on function public.erp_notice_permission_internal(text) from public, anon, authenticated, service_role;
grant execute on function public.erp_notice_permission_internal(text) to authenticated;

-- En vivo, un aviso con permiso va al canal propio de cada cuenta que lo tiene. La app ya escucha el
-- suyo y el de todos, así que no cambia nada en los equipos.
create or replace function public.broadcast_erp_notification_change()
returns trigger
language plpgsql
security definer
set search_path = 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_record jsonb;
  v_recipient text;
  v_permission text;
  v_reader text;
begin
  -- jsonb access keeps the function valid on fixtures that predate the
  -- recipient_user_id column (the local baseline does).
  v_record := to_jsonb(new);
  if nullif(v_record ->> 'tenant_id', '') is null then
    return new;
  end if;
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then
    -- Public-only validation clones omit the managed realtime schema.
    return new;
  end if;
  v_recipient := nullif(v_record ->> 'recipient_user_id', '');
  v_permission := public.erp_notice_permission_internal(v_record ->> 'route');

  for v_reader in
    select coalesce(v_recipient, 'all') where v_recipient is not null or v_permission is null
    union all
    select profile.user_id::text
      from public.user_profiles profile
     where v_recipient is null
       and v_permission is not null
       and profile.tenant_id = (v_record ->> 'tenant_id')::uuid
       and profile.is_active is true
       and (profile.role = 'admin'
            or (v_permission = 'accounting' and (profile.role in ('manager', 'accountant') or profile.permissions @> '{"access_accounting": true}'))
            or (v_permission = 'users' and (profile.role = 'manager' or profile.permissions @> '{"manage_users": true}'))
            or (v_permission = 'settings' and profile.permissions @> '{"edit_settings": true}')
            or (v_permission = 'mail' and (profile.role in ('manager', 'accountant', 'cashier') or profile.permissions @> '{"read_mail": true}')))
  loop
    perform realtime.send(
      jsonb_build_object(
        'event_id', gen_random_uuid()::text,
        'operation', lower(tg_op),
        'record', v_record
      ),
      'changed',
      'erp-notifications:' || (v_record ->> 'tenant_id') || ':' || v_reader,
      true
    );
  end loop;
  return new;
end;
$$;

revoke all on function public.broadcast_erp_notification_change() from public, anon, authenticated, service_role;

-- 6. «Editar precios». Un producto nuevo trae su precio; cambiar uno que ya existe pide el permiso.
create or replace function public.product_price_needs_permission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is not null
     and not (new.tenant_id = any (public.rls_permitted_tenant_ids(array['admin', 'manager'], 'edit_prices'))) then
    raise exception 'price_access_required' using errcode = '42501';
  end if;
  return new;
end;
$$;

revoke all on function public.product_price_needs_permission() from public, anon, authenticated, service_role;

-- 7. Las tablas. En una sola sentencia: cada una queda tomada sólo mientras se crean sus políticas.
do $reach$
declare
  v_table text;
  v_accounting constant text := 'coalesce(tenant_id = any ((select public.rls_accounting_tenant_ids())::uuid[]), false)';
  v_settings constant text := 'coalesce(tenant_id = any ((select public.rls_settings_tenant_ids())::uuid[]), false)';
  v_mail constant text := 'coalesce(tenant_id = any ((select public.rls_permitted_tenant_ids(array[''admin'', ''manager'', ''accountant'', ''cashier''], ''read_mail''))::uuid[]), false)';
  v_users constant text := 'coalesce(tenant_id = (select public.rls_hr_tenant_id()), false)';
begin
  -- Leer y escribir pide acceso contable.
  foreach v_table in array array[
    'accounting_source_identity_backfill_rows', 'accounting_source_identity_backfill_runs', 'accounts',
    'analytics_snapshots', 'cash_counts', 'expense_aggregate_save_operations', 'expense_attachments',
    'expense_categories', 'expense_lines', 'expense_links', 'expense_payments', 'expense_templates', 'expenses',
    'external_parties', 'external_party_identifiers', 'f29_declarations', 'inventory_accounting_checkpoints',
    'inventory_accounting_operations', 'journal_entries', 'journal_lines', 'journal_supersession_evidence',
    'purchase_credit_note_control_settings', 'purchase_credit_note_lines', 'purchase_credit_notes',
    'purchase_invoice_lines', 'purchase_invoice_source_components', 'purchase_invoice_source_resolutions',
    'purchase_invoices', 'purchase_payment_edit_events', 'purchase_payments',
    'purchase_supplier_refund_control_settings', 'purchase_supplier_refunds', 'received_tax_documents',
    'supplier_accounting_evidence', 'supplier_accounting_policies', 'supplier_accounting_policy_versions',
    'supplier_accounting_rules', 'workshop_financial_backfill_rows', 'workshop_financial_backfill_runs'
  ] loop
    execute format(
      'create policy needs_accounting on public.%I as restrictive for all to authenticated using (%s) with check (%s)',
      v_table, v_accounting, v_accounting);
  end loop;

  foreach v_table in array array['mail_mailboxes', 'mail_message_links', 'mail_messages', 'mail_senders'] loop
    execute format(
      'create policy needs_mail on public.%I as restrictive for all to authenticated using (%s) with check (%s)',
      v_table, v_mail, v_mail);
  end loop;

  execute format(
    'create policy needs_users on public.contracts as restrictive for all to authenticated using (%s) with check (%s)',
    v_users, v_users);

  -- Se lee para trabajar; cambiarlo pide ajustes. El cambio rechazado avisa (`with check`), no se
  -- pierde callado.
  foreach v_table in array array[
    'backup_schedules', 'companies', 'company_bank_accounts', 'company_settings', 'featured_products',
    'online_shipping_rate_tiers', 'payment_methods', 'reset_configurations', 'website_backups',
    'website_banners', 'website_content', 'whatsapp_channels'
  ] loop
    execute format('create policy insert_needs_settings on public.%I as restrictive for insert to authenticated with check (%s)', v_table, v_settings);
    execute format('create policy update_needs_settings on public.%I as restrictive for update to authenticated using (true) with check (%s)', v_table, v_settings);
    execute format('create policy delete_needs_settings on public.%I as restrictive for delete to authenticated using (%s)', v_table, v_settings);
  end loop;

  -- Archivos: los de un cliente o un trabajo y los que uno subió; el resto, con acceso contable.
  execute format(
    'create policy files_of_the_work on public.app_files as restrictive for all to authenticated using (%1$s) with check (%1$s)',
    'uploaded_by = (select auth.uid()) or context_type in (''customer'', ''job'') or ' || v_accounting);
  execute
    'create policy vinabike_files_of_the_work_read on storage.objects as restrictive for select to authenticated using ('
    || 'bucket_id <> ''vinabike-files'' or split_part(name, ''/'', 2) = ''bike-intake'' or owner_id = (select auth.uid())::text'
    || ' or cardinality((select public.rls_accounting_tenant_ids())::uuid[]) > 0'
    || ' or exists (select 1 from public.app_files file where file.storage_bucket = objects.bucket_id and file.storage_path = objects.name))';

  execute 'create policy delete_needs_permission on public.sales_invoices as restrictive for delete to authenticated using ('
    || 'coalesce(tenant_id = any ((select public.rls_permitted_tenant_ids(array[''admin'', ''manager''], ''delete_invoices''))::uuid[]), false))';

  execute format(
    'create policy notice_follows_its_screen on public.erp_notifications as restrictive for all to authenticated using (%1$s) with check (%1$s)',
    'coalesce(recipient_user_id = (select auth.uid()), false) or case public.erp_notice_permission_internal(route)'
    || ' when ''accounting'' then ' || v_accounting
    || ' when ''users'' then ' || v_users
    || ' when ''settings'' then ' || v_settings
    || ' when ''mail'' then ' || v_mail
    || ' else true end');

  execute 'create trigger product_price_needs_permission before update of price, website_price on public.products'
    || ' for each row when (new.price is distinct from old.price or new.website_price is distinct from old.website_price)'
    || ' execute function public.product_price_needs_permission()';
end;
$reach$;

commit;
