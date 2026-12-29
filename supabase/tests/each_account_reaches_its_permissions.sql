begin;
select no_plan();

-- Cada cuenta llega hasta donde dicen sus permisos (20261226180000). Un mecánico trabaja con todo lo
-- del taller y no abre contabilidad, compras, correo, ajustes ni lo que se paga al equipo. Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('ace10000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Permisos', 'duenio-permisos@example.invalid', 'America/Santiago', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(u.n), 'authenticated', 'authenticated', 'persona' || u.n || '-permisos@example.invalid', '', now(),
       '{"account_type": "erp_staff"}', '{}', now(), now()
  from (values (11), (12), (13), (14), (15), (16)) u(n);
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 16) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{"access_pos": true}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{"access_accounting": true}', true),
  (pg_temp.id(14), pg_temp.id(1), 'mechanic', '{"edit_settings": true, "edit_prices": true, "delete_invoices": true}', true),
  (pg_temp.id(15), pg_temp.id(1), 'cashier', '{"access_pos": true}', true),
  (pg_temp.id(16), pg_temp.id(1), 'cashier', '{"access_pos": true, "read_mail": true}', true);

create function pg_temp.as_user(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{}' else json_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.id(p_n)::text, ''), true);
$$;

-- Corre una sentencia como esa persona y dice qué pasó: cuántas filas tocó o el error.
create function pg_temp.attempt(p_who integer, p_sql text) returns text language plpgsql as $$
declare v_rows bigint; v_state text; v_message text;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  begin
    execute p_sql;
    get diagnostics v_rows = row_count;
    reset role;
    perform pg_temp.as_user(null);
    return v_rows::text;
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_message = message_text;
    reset role;
    perform pg_temp.as_user(null);
    return v_state || case when v_message like '%\_access\_required' or v_message = 'mail_forbidden' then ' ' || v_message else '' end;
  end;
end $$;

insert into public.accounts (id, tenant_id, code, name, type) values (pg_temp.id(21), pg_temp.id(1), '9901', 'Cuenta de prueba', 'asset');
insert into public.mail_mailboxes (id, tenant_id, address, provider, is_active)
values (pg_temp.id(22), pg_temp.id(1), 'correo-permisos@example.invalid', 'gmail', true);
insert into public.customers (id, tenant_id, name) values (pg_temp.id(23), pg_temp.id(1), 'Test Permisos');
insert into public.products (id, tenant_id, name, sku, price) values (pg_temp.id(24), pg_temp.id(1), 'Cámara de prueba', 'PERM-24', 5000);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'prueba_permisos', 'uno');

-- 1. Lo que un mecánico no abre, y quién sí.
select is(pg_temp.attempt(11, 'select 1 from public.accounts where id = pg_temp.id(21)'), '1', 'el administrador ve las cuentas');
select is(pg_temp.attempt(12, 'select 1 from public.accounts'), '0', 'el mecánico no ve ninguna');
select is(pg_temp.attempt(13, 'select 1 from public.accounts where id = pg_temp.id(21)'), '1', 'con «Acceso contable», un mecánico la ve');
select is(pg_temp.attempt(12, $$insert into public.expenses (tenant_id, expense_number) values (pg_temp.id(1), 'PERM-1')$$), '42501', 'ni anota un gasto');
select is(pg_temp.attempt(12, 'select 1 from public.mail_mailboxes'), '0', 'el correo del negocio tampoco');
select is(pg_temp.attempt(15, 'select 1 from public.mail_mailboxes'), '0', 'ni un cajero por su rol: ahí llegan las cartolas (20261230100000)');
select is(pg_temp.attempt(16, 'select 1 from public.mail_mailboxes'), '1', 'con el permiso de correo, sí');

-- Toda tabla de estas familias pide su permiso: una nueva no queda afuera por olvido.
select is((select string_agg(c.relname, ', ' order by c.relname)
             from pg_class c
            where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
              and (c.relname ~ '^(journal_|expense|purchase_(invoice|payment|credit|supplier_refund)|supplier_accounting_|inventory_accounting_|bank_|payroll_)'
                   or c.relname in ('accounts', 'cash_counts', 'f29_declarations', 'received_tax_documents', 'external_parties',
                                    'contracts', 'mail_messages', 'mail_mailboxes', 'mail_senders', 'mail_message_links'))
              and exists (select 1 from pg_policy p where p.polrelid = c.oid and p.polpermissive and p.polcmd in ('r', '*')
                             and pg_get_expr(p.polqual, p.polrelid) !~ 'rls_(accounting|payroll|hr)')
              and not exists (select 1 from pg_policy p where p.polrelid = c.oid and not p.polpermissive
                                 and p.polname in ('needs_accounting', 'needs_purchases', 'needs_mail', 'needs_users'))),
  null, 'toda tabla de contabilidad, compras, nómina y correo pide su permiso');

-- 2. Los ajustes se leen y no se cambian. El cambio avisa, no se pierde callado.
select is(pg_temp.attempt(12, $$select 1 from public.company_settings where key = 'prueba_permisos'$$), '1', 'el mecánico lee un ajuste');
select is(pg_temp.attempt(12, $$update public.company_settings set value = 'dos' where key = 'prueba_permisos'$$), '42501', 'y no lo cambia');
select is(pg_temp.attempt(12, $$insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'otro_permisos', 'x')$$), '42501', 'ni agrega uno');
select is(pg_temp.attempt(12, $$delete from public.company_settings where key = 'prueba_permisos'$$), '0', 'ni lo borra');
select is(pg_temp.attempt(14, $$update public.company_settings set value = 'dos' where key = 'prueba_permisos'$$), '1', 'con «Editar configuración», sí');
select is(pg_temp.attempt(12, $$insert into public.company_bank_accounts (tenant_id) values (pg_temp.id(1))$$), '42501', 'la cuenta del banco del negocio no la toca');

-- 3. Las funciones: sin el permiso, 42501; con él, llegan a su propia revisión.
create temp table guarded (routine text primary key, call text not null, answer text not null, reader integer not null);
insert into guarded values
  ('save_expense_aggregate', $$select public.save_expense_aggregate('k', null, null, '{}')$$, 'purchases_access_required', 13),
  ('rebuild_expense_journal_entry', $$select public.rebuild_expense_journal_entry(gen_random_uuid())$$, 'purchases_access_required', 13),
  ('get_expense_aggregate_save_operation', $$select public.get_expense_aggregate_save_operation('k')$$, 'purchases_access_required', 13),
  ('confirm_online_order_payment', $$select public.confirm_online_order_payment(gen_random_uuid(), 'x', now())$$, 'accounting_access_required', 13),
  ('day_close_v1', $$select public.day_close_v1(null)$$, 'accounting_access_required', 13),
  ('void_purchase_goods_receipt', $$select public.void_purchase_goods_receipt(gen_random_uuid(), 'x', 'k')$$, 'purchases_access_required', 13),
  ('create_purchase_supplier_return', $$select public.create_purchase_supplier_return(gen_random_uuid(), '[]', now(), 'x', null, null, 'k')$$, 'purchases_access_required', 13),
  ('void_purchase_supplier_return', $$select public.void_purchase_supplier_return(gen_random_uuid(), 'x', 'k')$$, 'purchases_access_required', 13),
  ('void_purchase_credit_note', $$select public.void_purchase_credit_note(gen_random_uuid(), 'x', 'k')$$, 'accounting_access_required', 13),
  ('create_purchase_supplier_refund', $$select public.create_purchase_supplier_refund(gen_random_uuid(), now(), gen_random_uuid(), 1, 'x', 'x', 'k')$$, 'accounting_access_required', 13),
  ('void_purchase_supplier_refund', $$select public.void_purchase_supplier_refund(gen_random_uuid(), 'x', 'k')$$, 'accounting_access_required', 13),
  ('void_purchase_receipt_documented_loss', $$select public.void_purchase_receipt_documented_loss(gen_random_uuid(), 'x', 'k')$$, 'accounting_access_required', 13),
  ('void_sales_return_quarantine_resolution', $$select public.void_sales_return_quarantine_resolution(gen_random_uuid(), 'x', 'k')$$, 'accounting_access_required', 13),
  ('save_online_shipping_zones', $$select public.save_online_shipping_zones('[]')$$, 'settings_access_required', 14),
  ('save_online_shipping_bike_categories_v1', $$select public.save_online_shipping_bike_categories_v1('{}')$$, 'settings_access_required', 14),
  ('set_online_order_test_flag', $$select public.set_online_order_test_flag(gen_random_uuid(), true, 1, 'k')$$, 'settings_access_required', 14),
  ('mail_inbox_v2', $$select public.mail_inbox_v2(null, null, null, 10, null, null)$$, 'mail_forbidden', 16),
  ('mail_counts_v2', $$select public.mail_counts_v2(null)$$, 'mail_forbidden', 16),
  ('mail_recipient_directory_v1', $$select public.mail_recipient_directory_v1()$$, 'mail_forbidden', 16);

select is((select string_agg(routine, ', ' order by routine) from guarded where pg_temp.attempt(12, call) <> '42501 ' || answer), null,
  'ninguna de estas funciones atiende a quien no tiene el permiso');
select is((select string_agg(routine, ', ' order by routine) from guarded where pg_temp.attempt(reader, call) like '42501 %'), null,
  'y todas atienden a quien lo tiene');
select is((select string_agg(routine, ', ' order by routine) from guarded where pg_temp.attempt(11, call) like '42501 %'), null,
  'al administrador también');

-- Lo mismo responde a la función que trae un correo entero o un adjunto (`mail-sync`).
create function pg_temp.reads_mail(p_who integer) returns boolean language plpgsql as $$
declare v boolean;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  v := public.mail_can_read_v1();
  reset role;
  perform pg_temp.as_user(null);
  return v;
end $$;
select is((select array_agg(pg_temp.reads_mail(n) order by n) from generate_series(11, 16) n), array[true, false, false, false, false, true],
  'el administrador y quien tiene el permiso de correo; «Acceso contable» solo no lo abre');

-- La caja del mostrador es de quien cobra; el mecánico 14 no tiene ese permiso.
select is(pg_temp.attempt(12, 'select public.list_cash_counts_v1(1)'), '1', 'quien cobra ve la caja');
select is(pg_temp.attempt(15, 'select public.list_cash_counts_v1(1)'), '1', 'un cajero también');
select is(pg_temp.attempt(14, 'select public.list_cash_counts_v1(1)'), '42501 register_access_required', 'quien no cobra, no');
select is(pg_temp.attempt(14, $$select public.record_freight_expense_v1('k')$$), '42501 register_access_required', 'ni anota el flete que se paga con ella');
-- Y la caja que llega de un proveedor la ingresa cualquiera del taller (20261209…, «quien no anota pagos ingresa igual»).
select isnt(pg_temp.attempt(14, $$select public.create_purchase_goods_receipt(gen_random_uuid(), '[]', now(), null, null, null, 'k')$$), '42501 accounting_access_required', 'recibir una caja no pide contabilidad');

-- Ésta atrapa sus errores y los devuelve en la respuesta.
create function pg_temp.save_setting(p_who integer) returns text language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  v := public.upsert_company_setting(pg_temp.id(1), 'prueba_permisos_' || p_who, 'v')::jsonb;
  reset role;
  perform pg_temp.as_user(null);
  return coalesce(v ->> 'error', 'guardado');
end $$;
select is(pg_temp.save_setting(12), 'settings_access_required', 'un ajuste por función tampoco');
select is(pg_temp.save_setting(14), 'guardado', 'con el permiso, se guarda');
select is((select string_agg(key, ', ') from public.company_settings where key like 'prueba\_permisos\_%'), 'prueba_permisos_14', 'y sólo ése quedó');

-- Sin una persona detrás (el servidor, un reloj) no hay permiso que mirar.
select lives_ok('select public.require_accounting_internal(), public.require_settings_internal(), public.require_register_internal()', 'el servidor no se topa con el permiso');
select ok((select bool_and(not has_function_privilege(role_name, routine, 'execute'))
             from unnest(array['anon', 'authenticated']) role_name,
                  unnest(array['public.require_accounting_internal()', 'public.require_settings_internal()', 'public.require_register_internal()',
                               'public.strategic_dashboard_metrics_internal(timestamptz, timestamptz)',
                               'public.mail_require_staff_internal()', 'public.product_price_needs_permission()',
                               'public.broadcast_erp_notification_change()']) routine),
  'las piezas internas no se llaman desde afuera');

-- 4. El Inicio: las mismas cifras del taller, sin lo que se paga a los mecánicos.
create function pg_temp.home_keys(p_who integer) returns text[] language plpgsql as $$
declare v text[];
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  select array_agg(key order by key) into v
    from jsonb_object_keys(public.get_strategic_dashboard_metrics(now() - interval '7 days', now()) -> 'value') key;
  reset role;
  perform pg_temp.as_user(null);
  return v;
end $$;
select ok(pg_temp.home_keys(11) @> array['paidMechanicCost', 'mechanicCostUsed', 'laborContribution'], 'el administrador ve el costo de los mecánicos');
select is((select array_agg(k order by k) from unnest(pg_temp.home_keys(11)) k where not k = any (pg_temp.home_keys(12))),
  array['attendanceEstimatedMechanicCost', 'laborContribution', 'laborContributionRate', 'mechanicCostSource',
        'mechanicCostUsed', 'paidMechanicCost', 'pendingMechanicCost'],
  'al mecánico le faltan esas siete cifras y ninguna otra');

-- Lo que en «Hoy» es del dueño, en un taller que no lo tiene anotado, es de quien lleva la contabilidad.
insert into public.month_closings (tenant_id, month, figures)
values (pg_temp.id(1), (date_trunc('month', now() at time zone 'America/Santiago') - interval '1 month')::date, '{"result": 123456}');
create function pg_temp.today_kinds(p_who integer) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  select string_agg(distinct item->>'kind', ', ' order by item->>'kind') into v
    from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'audience' = 'owner';
  reset role;
  perform pg_temp.as_user(null);
  return v;
end $$;
select is(pg_temp.today_kinds(12), null, 'el mecánico no recibe cómo cerró el mes');
select is(pg_temp.today_kinds(15), null, 'el cajero tampoco');
select is(pg_temp.today_kinds(13), 'month_review', 'quien lleva la contabilidad, sí');

-- 5. Un aviso lo ve quien puede abrir la pantalla a la que lleva.
insert into public.erp_notifications (id, tenant_id, type, title, route, recipient_user_id) values
  (pg_temp.id(31), pg_temp.id(1), 'mechanic_job_created', 'Trabajo', '/taller/pegas?job=x', null),
  (pg_temp.id(32), pg_temp.id(1), 'expense_recorded', 'Gasto', '/accounting/expenses/x', null),
  (pg_temp.id(33), pg_temp.id(1), 'sales_payment_received', 'Pago', '/sales/payments', null),
  (pg_temp.id(34), pg_temp.id(1), 'business_hours_differs', 'Horario', '/settings/business-hours', null),
  (pg_temp.id(35), pg_temp.id(1), 'meta_instagram_comment', 'Comentario', '/chat', null),
  (pg_temp.id(36), pg_temp.id(1), 'smart_task_assigned', 'Tarea', null, pg_temp.id(12)),
  (pg_temp.id(37), pg_temp.id(1), 'day_closed', 'Cierre', '/accounting/cash/day-close?day=x', pg_temp.id(12)),
  (pg_temp.id(38), pg_temp.id(1), 'smart_task_assigned', 'Tarea ajena', null, pg_temp.id(11));
create function pg_temp.notices(p_who integer) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  select string_agg(title, ', ' order by title) into v from public.erp_notifications;
  reset role;
  perform pg_temp.as_user(null);
  return v;
end $$;
select is(pg_temp.notices(12), 'Cierre, Comentario, Tarea, Trabajo', 'el mecánico: los del taller, los chats y los suyos');
select is(pg_temp.notices(13), 'Comentario, Gasto, Pago, Trabajo', 'con contabilidad, además los de la plata');
select is(pg_temp.notices(11), 'Comentario, Gasto, Horario, Pago, Tarea ajena, Trabajo', 'el administrador, todos los del taller');
select is(pg_temp.attempt(12, 'update public.erp_notifications set read_at = now()'), '4', 'y marca leídos sólo los que ve');

select results_eq(
  $$select route, public.erp_notice_permission_internal(route) from (values
      ('/accounting'), ('/accounting/expenses/x'), ('/purchases?x=1'), ('/hr/payroll'), ('/hr/planning'), ('/settings/users'),
      ('/settings/meta'), ('/website/orders?order=x'), ('/website'), ('/purchases/box/x'), ('/mail/bandeja'), ('/taller/claude'), ('/taller/pegas/x'),
      ('/sales/invoices/x'), ('/sales/payments'), ('/reportes/x'), (null)) r(route)$$,
  $$values ('/accounting', 'accounting'), ('/accounting/expenses/x', 'accounting'), ('/purchases?x=1', 'purchases'), ('/hr/payroll', 'accounting'),
      ('/hr/planning', 'users'), ('/settings/users', 'users'), ('/settings/meta', 'settings'), ('/website/orders?order=x', null),
      ('/website', 'settings'), ('/purchases/box/x', null), ('/mail/bandeja', 'mail'), ('/taller/claude', 'settings'), ('/taller/pegas/x', null),
      ('/sales/invoices/x', null), ('/sales/payments', 'accounting'), ('/reportes/x', null), (null, null)$$,
  'cada pantalla dice su permiso');

-- 6. Precios y facturas: los dos permisos dicen lo que hacen.
select is(pg_temp.attempt(12, 'update public.products set price = 6000 where id = pg_temp.id(24)'), '42501 price_access_required', 'el mecánico no cambia un precio');
select is(pg_temp.attempt(12, $$update public.products set name = 'Cámara 29', price = 5000 where id = pg_temp.id(24)$$), '1', 'pero sí el nombre, aunque la app mande el precio igual');
select is(pg_temp.attempt(14, 'update public.products set price = 6000 where id = pg_temp.id(24)'), '1', 'con «Editar precios», sí');
select is(pg_temp.attempt(12, $$insert into public.products (tenant_id, name, sku, price) values (pg_temp.id(1), 'Nuevo', 'PERM-25', 900)$$), '1', 'y un producto nuevo trae su precio');
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status) values (pg_temp.id(41), pg_temp.id(1), 'PERM-41', pg_temp.id(23), 'draft');
select is(pg_temp.attempt(12, 'delete from public.sales_invoices where id = pg_temp.id(41)'), '0', 'no elimina una factura');
select is(pg_temp.attempt(12, 'select 1 from public.sales_invoices where id = pg_temp.id(41)'), '1', 'que sí puede mirar');

-- 7. Los archivos: los del trabajo y los propios.
insert into public.app_files (tenant_id, file_name, storage_path, context_type, uploaded_by) values
  (pg_temp.id(1), 'foto del trabajo', 'a/1', 'job', pg_temp.id(11)),
  (pg_temp.id(1), 'del cliente', 'a/2', 'customer', pg_temp.id(11)),
  (pg_temp.id(1), 'del proveedor', 'a/3', 'supplier', pg_temp.id(11)),
  (pg_temp.id(1), 'subido por el mecánico', 'a/4', 'browser', pg_temp.id(12)),
  (pg_temp.id(1), 'suelto', 'a/5', null, null);
select is(pg_temp.attempt(12, 'select 1 from public.app_files'), '3', 'el mecánico ve los del trabajo, los del cliente y el suyo');
select is(pg_temp.attempt(11, 'select 1 from public.app_files'), '5', 'el administrador, todos');

-- 8. Y lo de todos los días sigue igual.
select is(pg_temp.attempt(12, $$insert into public.customers (tenant_id, name) values (pg_temp.id(1), 'Test Nuevo')$$), '1', 'el mecánico crea un cliente');
select is(pg_temp.attempt(12, $$update public.customers set phone = '+56900000000' where id = pg_temp.id(23)$$), '1', 'y lo corrige');
select is(pg_temp.attempt(12, $$select 1 from public.payment_methods$$) !~ '^42501', true, 'lee los medios de pago para cobrar');

select * from finish();
rollback;
