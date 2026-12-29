-- Una compra chica se revisa sola al anotarla (2026-12-29).
--
-- El formulario partía siempre en «Suministros de Oficina» (el completo, en
-- «Gastos Varios»), y ahí quedaban los repuestos comprados en otro local: siete
-- desde que tienen su cuenta, la 5102, y ninguno en ella. Y no avisaba de un
-- gasto que ya estaba: el 21-dic se anotaron a mano dos fletes que el ERP había
-- anotado solo cuatro días antes, y estuvieron dobles una semana.
--
-- La cuenta sigue siendo la de `cash_purchase_account_internal`, que ya usa el
-- conteo de la caja.

begin;

-- ¿El texto nombra un repuesto? Se mira trozo por trozo («cadena 9v + limpia
-- cadena»): lo que limpia o saca una pieza no es la pieza.
create or replace function public.expense_names_a_part_internal(p_text text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select exists (
    select 1
      from regexp_split_to_table(
             regexp_replace(left(coalesce(p_text, ''), 600), '\s+(\d+\s*x|x\s*\d+)\s', ', ', 'gi'),
             '\s*[\n+,;·]\s*|\s+y\s+', 'i') piece(words)
      cross join lateral (select public.stock_need_fold_internal(piece.words) as t) f
     where f.t !~ '\m(llaves?|extractor(es)?|brocas?|limpia\w*|desengras\w*|grasas?|aceites?|lubricantes?|herramientas?|panos?|guantes?|corta\w*|saca\w*|prensa\w*|usb|red|hdmi|computador|celular|almuerzo|colacion|sueldo|pagar)\M'
       -- «Luz» a secas es la cuenta de la electricidad.
       and (coalesce(public.stock_need_text_family_internal(piece.words), 'Luces') <> 'Luces'
         or f.t ~ '\m(juego (de )?direccion|rayos?|niples?|nipples?|herraduras?|manetas?|shifters?|noodles?|horquillas?|manubrios?|asientos? de bici\w*|sillin(es)?|bielas?|postizas?|pata (de )?cambio|cable (de )?(freno|fr|cambio)s?|cables (fr|cambios?|frenos?)|llanta|camara \d|disco rotor|tubeless|luces|luz (led|delantera|trasera))\M'))
$function$;

revoke all on function public.expense_names_a_part_internal(text) from public, anon, authenticated;

-- El gasto que ya está: con el mismo número de documento y el mismo monto, o
-- del mismo proveedor, por el mismo monto y a no más de dos días. Dos números
-- de documento distintos son dos gastos.
create or replace function public.expense_already_noted_internal(
  p_tenant_id uuid, p_supplier_id uuid, p_supplier_name text, p_total numeric,
  p_issued_on date, p_document_number text, p_expense_id uuid)
returns uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with asked as (
    select public.expense_supplier_name_key_internal(p_supplier_name) as name_key,
           ltrim(regexp_replace(upper(coalesce(p_document_number, '')), '[^A-Z0-9]', '', 'g'), '0') as doc
  ), near as (
    select expense.id, expense.created_at,
           abs((expense.issue_date at time zone 'America/Santiago')::date - p_issued_on) as days,
           ltrim(regexp_replace(upper(coalesce(expense.document_number, '')), '[^A-Z0-9]', '', 'g'), '0') as doc,
           (p_supplier_id is not null and expense.supplier_id = p_supplier_id)
             or public.expense_supplier_name_key_internal(expense.supplier_name) = asked.name_key as same_supplier
      from public.expenses expense, asked
     where expense.tenant_id = p_tenant_id
       and expense.id is distinct from p_expense_id
       and expense.posting_status = 'posted'
       and p_total > 0
       and round(expense.total_amount) = round(p_total)
  )
  select near.id
    from near, asked
   where (asked.doc ~ '\d{3}' and near.doc = asked.doc)
      or (near.same_supplier and near.days <= 2
          and not (asked.doc ~ '\d{3}' and near.doc ~ '\d{3}' and near.doc <> asked.doc))
   order by (near.doc = asked.doc) desc, near.days, near.created_at desc
   limit 1
$function$;

revoke all on function public.expense_already_noted_internal(uuid, uuid, text, numeric, date, text, uuid)
  from public, anon, authenticated;

-- Lo que el formulario pregunta mientras se escribe: a qué cuenta va, si el
-- texto o el proveedor lo dicen, y si ese gasto ya está.
create or replace function public.expense_entry_check_v1(
  p_text text, p_supplier_id uuid, p_supplier_name text, p_total numeric,
  p_issued_on date, p_document_number text, p_expense_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
set statement_timeout to '3s'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_account public.accounts%rowtype;
  v_noted public.expenses%rowtype;
begin
  if v_tenant is null or not v_tenant = any (public.rls_accounting_tenant_ids()) then
    raise exception using errcode = '42501', message = 'expense_entry_forbidden';
  end if;

  -- El proveedor lo dice cuando ya se le compraron repuestos en el último año.
  if public.expense_names_a_part_internal(p_text)
     or exists (
       select 1
         from public.expenses expense
         join public.expense_lines line on line.expense_id = expense.id and line.tenant_id = v_tenant
        where expense.tenant_id = v_tenant and expense.posting_status = 'posted'
          and expense.issue_date > now() - interval '1 year'
          and line.account_code = '5102'
          and ((p_supplier_id is not null and expense.supplier_id = p_supplier_id)
            or public.expense_supplier_name_key_internal(expense.supplier_name)
               = public.expense_supplier_name_key_internal(p_supplier_name))
          and not exists (
            select 1 from public.employees worker
             where worker.tenant_id = v_tenant
               and public.expense_supplier_name_key_internal(worker.first_name || ' ' || worker.last_name)
                   = public.expense_supplier_name_key_internal(expense.supplier_name)))
  then
    v_account := public.cash_purchase_account_internal(v_tenant, 'part');
  end if;

  select expense.* into v_noted
    from public.expenses expense
   where expense.id = public.expense_already_noted_internal(
           v_tenant, p_supplier_id, p_supplier_name, p_total, p_issued_on, p_document_number, p_expense_id);

  return jsonb_build_object(
    'v', 1,
    'account_id', v_account.id,
    'noted', case when v_noted.id is not null then jsonb_build_object(
      'id', v_noted.id,
      'number', v_noted.expense_number,
      'total', round(v_noted.total_amount)::bigint,
      'issued_on', (v_noted.issue_date at time zone 'America/Santiago')::date,
      'supplier', nullif(btrim(v_noted.supplier_name), ''),
      'text', nullif(left(btrim(split_part(coalesce(v_noted.notes, ''), chr(10), 1)), 80), '')) end);
end;
$function$;

revoke all on function public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)
  from public, anon;
grant execute on function public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)
  to authenticated;

comment on function public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid) is
  'Lo que un gasto en curso dice por sí solo: account_id si nombra un repuesto o se le compró a otro taller (cuenta 5102), y noted si ese gasto ya está anotado. No guarda nada.';

-- La categoría de esa cuenta: sin ella, la cuenta quedaba con la de oficina.
select public.ensure_expense_category(
         account.tenant_id, 'Repuestos de otros talleres',
         'Repuestos comprados en otro taller o local, sin factura de compra', account.id)
  from public.accounts account
 where account.code = '5102' and account.type = 'expense' and account.is_active
   and not exists (
     select 1 from public.expense_categories category
      where category.tenant_id = account.tenant_id and category.default_account_id = account.id);

commit;
