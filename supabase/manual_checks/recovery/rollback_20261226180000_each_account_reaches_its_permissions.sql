-- Vuelta atrás de 20261226180000_each_account_reaches_its_permissions.sql: saca las políticas que se
-- sumaron, el disparador de precios y las preguntas de permiso de las funciones. Las políticas que
-- filtran por taller nunca se tocaron. Con esto, una cuenta que no es de administrador vuelve a llegar
-- a contabilidad, compras, correo y ajustes: antes de correrlo, apagar esas cuentas en «Usuarios y roles».

begin;

set local lock_timeout = '2s';

do $back$
declare
  v_policy record;
  v_routine record;
begin
  drop trigger if exists product_price_needs_permission on public.products;
  drop function if exists public.product_price_needs_permission();

  for v_policy in
    select c.oid::regclass as relation, p.polname
      from pg_policy p join pg_class c on c.oid = p.polrelid
     where not p.polpermissive
       and (c.relnamespace = 'public'::regnamespace
            and p.polname in ('needs_accounting', 'needs_mail', 'needs_users', 'insert_needs_settings', 'update_needs_settings',
                              'delete_needs_settings', 'files_of_the_work', 'delete_needs_permission', 'notice_follows_its_screen')
            or c.oid = 'storage.objects'::regclass and p.polname = 'vinabike_files_of_the_work_read')
  loop
    execute format('drop policy %I on %s', v_policy.polname, v_policy.relation);
  end loop;

  for v_routine in
    select routine.oid
      from pg_proc routine
     where routine.pronamespace = 'public'::regnamespace
       and routine.prosrc ~ '\mbegin\s+perform public\.require_(accounting|settings|register)_internal\(\);'
  loop
    execute regexp_replace(pg_get_functiondef(v_routine.oid),
      '\n  perform public\.require_(accounting|settings|register)_internal\(\);', '');
  end loop;

  execute replace(pg_get_functiondef('public.confirm_online_order_payment(uuid, text, timestamptz)'::regprocedure),
    E'  select public.require_accounting_internal();\n', '');

  drop function if exists public.get_strategic_dashboard_metrics(timestamptz, timestamptz);
  alter function public.strategic_dashboard_metrics_internal(timestamptz, timestamptz) rename to get_strategic_dashboard_metrics;
  grant execute on function public.get_strategic_dashboard_metrics(timestamptz, timestamptz) to authenticated, service_role;
end;
$back$;

-- `mail_require_staff_internal`, `broadcast_erp_notification_change` y `agent_today_v1` siguen
-- respondiendo igual a una cuenta de administrador y quedan como están.

commit;
