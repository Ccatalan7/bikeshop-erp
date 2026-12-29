-- Vuelta atrás de 20261230100000_each_account_reads_what_its_work_needs.sql: un cajero vuelve a leer el
-- correo, la caja vuelve a nombrar a quién se le pagó y «Hoy» vuelve a mostrar lo del dueño cuando no hay uno
-- anotado. Antes de correrlo, revisar qué cuentas hay en «Usuarios y roles», y publicar `mail-sync` sin la
-- pregunta `mail_can_read_v1`: si no la encuentra, no abre ningún correo.

begin;

set local lock_timeout = '3s';

do $back$
declare
  v_table text;
  v_item record;
  v_oid oid;
  v_definition text;
  v_mail constant text := 'coalesce(tenant_id = any ((select public.rls_permitted_tenant_ids(array[''admin'', ''manager'', ''accountant'', ''cashier''], ''read_mail''))::uuid[]), false)';
begin
  foreach v_table in array array['mail_mailboxes', 'mail_message_links', 'mail_messages', 'mail_senders'] loop
    execute format('alter policy needs_mail on public.%I using (%2$s) with check (%2$s)', v_table, v_mail);
  end loop;

  for v_item in
    select * from (values
      ('mail_require_staff_internal', 'array[''admin'', ''manager'', ''accountant'']', 'array[''admin'', ''manager'', ''accountant'', ''cashier'']'),
      ('account_has_permission_internal', '(p_permission = ''mail'' and (p_role in (''manager'', ''accountant'')',
       '(p_permission = ''mail'' and (p_role in (''manager'', ''accountant'', ''cashier'')'),
      ('broadcast_erp_notification_change', '(v_permission = ''mail'' and (profile.role in (''manager'', ''accountant'')',
       '(v_permission = ''mail'' and (profile.role in (''manager'', ''accountant'', ''cashier'')'),
      ('agent_today_v1', '(n.audience = ''shop'' or v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))',
       '(n.audience = ''shop'' or v_owner is null or v_owner = v_actor)'),
      ('assistant_list_today_v1', '(n.audience = ''shop'' or v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))',
       '(n.audience = ''shop'' or v_owner is null or v_owner = v_actor)'),
      ('cash_count_context_v1', 'case when public.can_manage_tenant_payroll(v_tenant) then v_moves else public.cash_rows_for_the_register_internal(v_tenant, v_moves) end',
       'v_moves'),
      ('cash_count_json_internal', 'case when auth.uid() is null or public.can_manage_tenant_payroll((p_count).tenant_id) then (p_count).items'
         || ' else public.cash_rows_for_the_register_internal((p_count).tenant_id, (p_count).items) end', '(p_count).items'),
      ('create_purchase_supplier_refund', E' perform public.require_accounting_internal();\n', '')
    ) as listed(routine_name, before_text, after_text)
  loop
    select routine.oid into strict v_oid
      from pg_proc routine
     where routine.pronamespace = 'public'::regnamespace and routine.proname = v_item.routine_name;
    v_definition := pg_get_functiondef(v_oid);
    if position(v_item.before_text in v_definition) = 0 then
      raise exception '% is not as 20261230100000 left it', v_item.routine_name;
    end if;
    execute replace(v_definition, v_item.before_text, v_item.after_text);
  end loop;

  drop function public.cash_rows_for_the_register_internal(uuid, jsonb);
  drop function public.mail_can_read_v1();
end;
$back$;

commit;
