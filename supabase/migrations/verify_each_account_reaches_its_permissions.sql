-- Verifica 20261226180000_each_account_reaches_its_permissions.sql. Cada consulta divide por la
-- comparación: lo que falte falla con «division by zero», nunca devuelve cero filas.

-- Las políticas que se suman, todas restrictivas y sólo para cuentas con sesión.
select 1 / (count(*) filter (where p.polname = 'needs_accounting') = 39
            and count(*) filter (where p.polname = 'needs_mail') = 4
            and count(*) filter (where p.polname = 'needs_users') = 1
            and count(*) filter (where p.polname in ('insert_needs_settings', 'update_needs_settings', 'delete_needs_settings')) = 36
            and count(*) filter (where p.polname = 'files_of_the_work') = 1
            and count(*) filter (where p.polname = 'delete_needs_permission') = 1
            and count(*) filter (where p.polname = 'notice_follows_its_screen') = 1
            and bool_and(not p.polpermissive)
            and bool_and(p.polroles = array[(select oid from pg_roles where rolname = 'authenticated')])
           )::integer as every_table_asks_its_permission
  from pg_policy p join pg_class c on c.oid = p.polrelid
 where c.relnamespace = 'public'::regnamespace
   and p.polname in ('needs_accounting', 'needs_mail', 'needs_users', 'insert_needs_settings', 'update_needs_settings',
                     'delete_needs_settings', 'files_of_the_work', 'delete_needs_permission', 'notice_follows_its_screen');

select 1 / (count(*) = 1)::integer as the_stored_files_too
  from pg_policy p
 where p.polrelid = 'storage.objects'::regclass and p.polname = 'vinabike_files_of_the_work_read' and not p.polpermissive;

-- Diecisiete funciones preguntan el permiso en su primera línea, y confirmar un pago web también.
select 1 / (count(*) = 17)::integer as every_function_asks_first
  from pg_proc routine
 where routine.pronamespace = 'public'::regnamespace
   and routine.prosrc ~ '\mbegin\s+perform public\.require_(accounting|settings|register)_internal\(\);';

-- El Inicio entrega por su envoltorio; las piezas internas no se llaman desde afuera.
select 1 / (has_function_privilege('authenticated', 'public.get_strategic_dashboard_metrics(timestamptz, timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.get_strategic_dashboard_metrics(timestamptz, timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.strategic_dashboard_metrics_internal(timestamptz, timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.require_accounting_internal()', 'execute')
            and not has_function_privilege('authenticated', 'public.require_settings_internal()', 'execute')
            and not has_function_privilege('authenticated', 'public.require_register_internal()', 'execute')
            and not has_function_privilege('authenticated', 'public.mail_require_staff_internal()', 'execute')
            and has_function_privilege('authenticated', 'public.rls_permitted_tenant_ids(text[], text)', 'execute')
            and not has_function_privilege('anon', 'public.rls_permitted_tenant_ids(text[], text)', 'execute')
            and has_function_privilege('authenticated', 'public.erp_notice_permission_internal(text)', 'execute')
           )::integer as who_calls_what;

select 1 / ((select prosrc like '%rls_permitted_tenant_ids%' from pg_proc where oid = 'public.mail_require_staff_internal()'::regprocedure)
            and (select prosrc like '%erp_notice_permission_internal%' from pg_proc where oid = 'public.broadcast_erp_notification_change()'::regprocedure)
            and (select prosrc like '%require_accounting_internal%' from pg_proc where oid = 'public.confirm_online_order_payment(uuid, text, timestamptz)'::regprocedure)
            and (select prosrc like '%''freight_pay''%' from pg_proc where oid = 'public.agent_today_v1()'::regprocedure)
           )::integer as mail_notices_and_today_follow_the_permission;

select 1 / (count(*) = 1)::integer as prices_ask_for_theirs
  from pg_trigger t
 where t.tgrelid = 'public.products'::regclass and t.tgname = 'product_price_needs_permission' and t.tgenabled = 'O';

-- Los avisos que ya hay, repartidos: ninguno de la plata queda para todos.
select 1 / (count(*) filter (where public.erp_notice_permission_internal(n.route) is null
                               and n.type in ('expense_recorded', 'expense_deleted', 'sales_payment_received', 'day_closed')) = 0
            and count(*) filter (where public.erp_notice_permission_internal(n.route) is null and n.type = 'mechanic_job_created') > 0
           )::integer as notices_are_sorted
  from public.erp_notifications n
 where n.tenant_id = '5443b130-cc28-45af-a420-cd500b288890';
