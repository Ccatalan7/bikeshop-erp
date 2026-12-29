-- Cada cuenta lee lo que su trabajo pide (sigue a 20261226180000).
--
-- Se revisó con la cuenta de quien va a llevar el mesón:
--   - el correo del negocio trae las cartolas del banco: lo leen el administrador, el gerente, el contador y
--     quien tenga `read_mail`. Un cajero ya no lo trae por su rol;
--   - lo que en «Hoy» es del dueño, en un taller que no lo tiene anotado, es de quien lleva la contabilidad;
--   - al contar la caja, una salida al equipo dice «Pago al equipo» a quien no lleva los sueldos: el monto
--     hace falta para cuadrar, a quién se le pagó no;
--   - anotar lo que devuelve un proveedor pide contabilidad, igual que anularlo.
-- Nadie del taller pierde nada hoy: no hay cuentas de cajero.
--
-- Prueba: supabase/tests/each_account_reaches_its_permissions.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261230100000_each_account_reads_what_its_work_needs.sql

begin;

set local lock_timeout = '3s';

-- 1. El correo.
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
               array['admin', 'manager', 'accountant'], 'read_mail'))) then
    raise exception 'mail_forbidden' using errcode = '42501';
  end if;
  return v_tenant;
end;
$$;

-- La función que trae un correo entero o un adjunto pregunta aquí: la regla vive en un solo lugar.
create function public.mail_can_read_v1()
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.mail_require_staff_internal();
  return true;
exception when insufficient_privilege then
  return false;
end;
$$;

revoke all on function public.mail_can_read_v1() from public, anon, authenticated, service_role;
grant execute on function public.mail_can_read_v1() to authenticated;
comment on function public.mail_can_read_v1() is 'Si quien llama puede leer el correo del negocio.';

do $mail$
declare
  v_table text;
  v_mail constant text := 'coalesce(tenant_id = any ((select public.rls_permitted_tenant_ids(array[''admin'', ''manager'', ''accountant''], ''read_mail''))::uuid[]), false)';
begin
  foreach v_table in array array['mail_mailboxes', 'mail_message_links', 'mail_messages', 'mail_senders'] loop
    execute format('alter policy needs_mail on public.%I using (%2$s) with check (%2$s)', v_table, v_mail);
  end loop;
end;
$mail$;

-- 2. A quien no lleva los sueldos, las salidas al equipo sin nombre. Sirve para lo que se movió desde el
--    último conteo y para lo que se explicó en uno.
create function public.cash_rows_for_the_register_internal(p_tenant_id uuid, p_rows jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(
           case when moved.item->>'kind' = 'wage' or exists (
                  select 1 from public.payroll_voucher_lines line
                   where line.tenant_id = p_tenant_id and line.expense_id::text = moved.item->>'expense_id')
                then jsonb_strip_nulls(jsonb_build_object(
                       'entry_id', moved.item->'entry_id', 'at', moved.item->'at', 'date', moved.item->'date',
                       'amount', moved.item->'amount', 'ok', moved.item->'ok', 'late', moved.item->'late',
                       'kind', 'wage', 'title', 'Pago al equipo'))
                else moved.item end order by moved.n), '[]'::jsonb)
    from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) with ordinality moved(item, n)
$$;

revoke all on function public.cash_rows_for_the_register_internal(uuid, jsonb) from public, anon, authenticated, service_role;

-- 3. Una línea en cada función, con el resto como está en producción.
do $patch$
declare
  v_item record;
  v_oid oid;
  v_definition text;
begin
  for v_item in
    select * from (values
      ('account_has_permission_internal', '24548a5615834cecd05902a1a70796f0',
       'p_role in (''manager'', ''accountant'', ''cashier'')', 'p_role in (''manager'', ''accountant'')'),
      ('broadcast_erp_notification_change', 'f264e905a8a5a01cf3cca362b6339fa8',
       'profile.role in (''manager'', ''accountant'', ''cashier'')', 'profile.role in (''manager'', ''accountant'')'),
      ('agent_today_v1', '9ac9d10853a62a8a78b6ca54dae141f5',
       '(n.audience = ''shop'' or v_owner is null or v_owner = v_actor)',
       '(n.audience = ''shop'' or v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))'),
      ('assistant_list_today_v1', '2d707ad5e617d7719a1665b29710f6f0',
       '(n.audience = ''shop'' or v_owner is null or v_owner = v_actor)',
       '(n.audience = ''shop'' or v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))'),
      ('cash_count_context_v1', 'ae59d16cb9fdf906e56e0c8ed59147e7',
       '''movements'', v_moves,',
       '''movements'', case when public.can_manage_tenant_payroll(v_tenant) then v_moves'
         || ' else public.cash_rows_for_the_register_internal(v_tenant, v_moves) end,'),
      ('cash_count_json_internal', '6ce1e79d9439ad11f3ed0dc5e8e87448',
       '''items'', nullif((p_count).items, ''[]''::jsonb),',
       '''items'', nullif(case when auth.uid() is null or public.can_manage_tenant_payroll((p_count).tenant_id) then (p_count).items'
         || ' else public.cash_rows_for_the_register_internal((p_count).tenant_id, (p_count).items) end, ''[]''::jsonb),')
    ) as listed(routine_name, body_md5, before_text, after_text)
  loop
    select routine.oid into strict v_oid
      from pg_proc routine
     where routine.pronamespace = 'public'::regnamespace and routine.proname = v_item.routine_name;
    v_definition := pg_get_functiondef(v_oid);
    continue when position(v_item.after_text in v_definition) > 0 and position(v_item.before_text in v_definition) = 0;
    if (select md5(routine.prosrc) from pg_proc routine where routine.oid = v_oid) <> v_item.body_md5
       or length(v_definition) - length(replace(v_definition, v_item.before_text, '')) <> length(v_item.before_text) then
      raise exception '% changed since it was read: review before patching', v_item.routine_name;
    end if;
    execute replace(v_definition, v_item.before_text, v_item.after_text);
  end loop;
end;
$patch$;

-- 4. Lo que devuelve un proveedor.
do $guard$
declare
  v_oid oid;
  v_definition text;
begin
  select routine.oid into strict v_oid
    from pg_proc routine
   where routine.pronamespace = 'public'::regnamespace and routine.proname = 'create_purchase_supplier_refund';
  v_definition := pg_get_functiondef(v_oid);
  if position('public.require_accounting_internal()' in v_definition) = 0 then
    if (select md5(routine.prosrc) from pg_proc routine where routine.oid = v_oid) <> '6eedf717687859ff3272ebcaec59912b' then
      raise exception 'create_purchase_supplier_refund changed since it was read: review before patching';
    end if;
    execute regexp_replace(v_definition, E'\\nbegin\\n', E'\nbegin\n perform public.require_accounting_internal();\n', 'i');
  end if;
end;
$guard$;

commit;
