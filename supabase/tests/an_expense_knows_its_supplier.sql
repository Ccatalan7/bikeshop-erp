-- Un gasto sabe de qué proveedor es (20261218192000): se ata por el nombre sólo al único
-- proveedor que lo lleva y nunca a un trabajador; atarlo no rehace ni renumera el asiento,
-- y el asiento del gasto y el de su pago ganan la misma contraparte. Todo es sintético y se
-- deshace al final.
begin;
select no_plan();
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create temp table ids as select
  gen_random_uuid() as tenant, gen_random_uuid() as otro, gen_random_uuid() as banco, gen_random_uuid() as gasto,
  gen_random_uuid() as sueldo, gen_random_uuid() as medio, gen_random_uuid() as arriendo, gen_random_uuid() as razon,
  gen_random_uuid() as gemelo1, gen_random_uuid() as gemelo2, gen_random_uuid() as trabajador_prov, gen_random_uuid() as ajeno,
  gen_random_uuid() as trabajador;

insert into public.tenants (id, shop_name, owner_email)
select tenant, 'Taller atado', 'atado@example.test' from ids
union all select otro, 'Otro taller', 'otro-atado@example.test' from ids;
insert into public.accounts (id, tenant_id, code, name, type, category, is_active)
select banco, tenant, '9911', 'Banco de prueba', 'asset', 'currentAsset', true from ids
union all select gasto, tenant, '9961', 'Arriendo de prueba', 'expense', 'operatingExpense', true from ids
union all select sueldo, tenant, '9962', 'Salario de prueba', 'expense', 'operatingExpense', true from ids;
insert into public.payment_methods (id, tenant_id, code, name, account_id)
select medio, tenant, 'prueba', 'Medio de prueba', banco from ids;
insert into public.suppliers (id, tenant_id, name, trade_name, legal_name)
select arriendo, tenant, 'Inmobiliaria Prueba Uno', null, null from ids
union all select razon, tenant, 'Luz del Barrio', null, 'Compañía Eléctrica de Prueba SpA' from ids
union all select gemelo1, tenant, 'Servicios Gemelos', null, null from ids
-- El nombre es único por taller; dos proveedores se cruzan por el nombre de fantasía.
union all select gemelo2, tenant, 'Gemelo Dos', 'Servicios Gemelos', null from ids
union all select trabajador_prov, tenant, 'Pedro Prueba', null, null from ids
union all select ajeno, otro, 'Inmobiliaria Prueba Uno', null, null from ids;
insert into public.employees (id, tenant_id, first_name, last_name, salary_account_id)
select trabajador, tenant, 'Pedro Andrés', 'Prueba Soto', sueldo from ids;
-- El ERP le abre al trabajador su propia cuenta de sueldo: ésa es la que cuenta.
update ids set sueldo = (select worker.salary_account_id from public.employees worker where worker.id = ids.trabajador);

-- Un gasto contabilizado y pagado aparte, como los crea la cartola.
create function pg_temp.gasto(p_numero text, p_nombre text, p_cuenta uuid, p_publicar boolean default true) returns uuid
language plpgsql as $$
declare
  v_id uuid := gen_random_uuid();
begin
  insert into public.expenses (id, tenant_id, expense_number, supplier_name, document_type, issue_date, posting_status,
                               payment_status, payment_method_id, payment_account_id, subtotal, total_amount, amount_paid, balance)
  select v_id, tenant, p_numero, p_nombre, 'other', '2026-11-05 12:00+00', 'draft', 'pending', medio, banco,
         500000, 500000, 0, 500000 from ids;
  insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, description,
                                    quantity, unit_price, total)
  select tenant, v_id, 0, p_cuenta, '9961', 'Gasto de prueba', 'Gasto del mes', 1, 500000, 500000 from ids;
  if p_publicar then
    update public.expenses set posting_status = 'posted' where id = v_id;
    insert into public.expense_payments (tenant_id, expense_id, payment_method_id, payment_account_id, amount, payment_date)
    select tenant, v_id, medio, banco, 500000, '2026-11-05 12:00+00' from ids;
  end if;
  return v_id;
end;
$$;
-- Los asientos del gasto y de sus pagos, con sus líneas, montos y número.
create function pg_temp.asientos(p_expense uuid) returns text language sql as $$
  select string_agg(entry.id::text || '#' || entry.entry_number || ':' || line.id::text || '='
                    || line.account_code || '/' || line.debit_amount || '/' || line.credit_amount, ',' order by line.id)
    from public.journal_entries entry
    join public.journal_lines line on line.entry_id = entry.id
    join public.expenses expense on expense.id = p_expense
   where (entry.source_module = 'expenses' and entry.source_reference in (expense.expense_number, expense.id::text))
      or (entry.source_module = 'expense_payments'
          and entry.source_reference in (select payment.id::text from public.expense_payments payment where payment.expense_id = p_expense))
$$;
create function pg_temp.lineas_sin_contraparte(p_expense uuid) returns integer language sql as $$
  select count(*)::integer
    from public.journal_entries entry
    join public.journal_lines line on line.entry_id = entry.id
    join public.expenses expense on expense.id = p_expense
   where line.counterparty_party_id is null
     and ((entry.source_module = 'expenses' and entry.source_reference in (expense.expense_number, expense.id::text))
       or (entry.source_module = 'expense_payments'
           and entry.source_reference in (select payment.id::text from public.expense_payments payment where payment.expense_id = p_expense)))
$$;

-- ---------------------------------------------------------------------------
-- 0. Nada de esto queda al alcance de la app
-- ---------------------------------------------------------------------------

select is((select count(*)::integer
     from (values
       ('public.expense_supplier_name_key_internal(text)'),
       ('public.expense_supplier_match_internal(uuid, text, uuid)'),
       ('public.expense_only_supplier_attached_internal(public.expenses, public.expenses)'),
       ('public.link_expense_supplier_internal(uuid, uuid, uuid, text, uuid)'),
       ('public.link_existing_expense_suppliers_internal(uuid)')) as f(signature)
    cross join (values ('anon'), ('authenticated'), ('service_role')) as r(role_name)
    where has_function_privilege(r.role_name, f.signature, 'execute')), 0,
  'ninguna pieza se llama desde afuera');
select is((select count(*)::integer from unnest(array['anon', 'authenticated']) r
            cross join unnest(array['select', 'insert', 'update', 'delete']) a
            where has_table_privilege(r, 'public.expense_supplier_links', a)), 0, 'ni la tabla de ataduras');

-- ---------------------------------------------------------------------------
-- 1. Qué proveedor es
-- ---------------------------------------------------------------------------

select is(public.expense_supplier_match_internal(tenant, 'Inmobiliaria Prueba Uno', null), arriendo,
  'el único proveedor con ese nombre') from ids;
select is(public.expense_supplier_match_internal(tenant, '  inmobiliaria   PRUEBA uno ', gasto), arriendo,
  'sin importar mayúsculas ni espacios') from ids;
select is(public.expense_supplier_match_internal(tenant, 'Compania Electrica de Prueba SpA', null), razon,
  'ni tildes, y también por la razón social') from ids;
select is(public.expense_supplier_match_internal(tenant, 'Servicios Gemelos', null), null::uuid,
  'dos que se llaman igual (uno por su nombre de fantasía): ninguno') from ids;
select is(public.expense_supplier_match_internal(tenant, 'Pedro Prueba', null), null::uuid,
  'un trabajador con ficha de proveedor sigue siendo un trabajador') from ids;
select is(public.expense_supplier_match_internal(tenant, 'Inmobiliaria Prueba Uno', sueldo), null::uuid,
  'lo que va a la cuenta de sueldo de un trabajador no es de un proveedor') from ids;
select is(public.expense_supplier_match_internal(tenant, '   ', null), null::uuid, 'sin nombre, nada') from ids;
select is(public.expense_supplier_match_internal(otro, 'Inmobiliaria Prueba Uno', null), ajeno,
  'cada taller con los suyos') from ids;

-- ---------------------------------------------------------------------------
-- 2. Atar un gasto contabilizado no toca su contabilidad
-- ---------------------------------------------------------------------------

create temp table g as select pg_temp.gasto('GTO-ATAR-1', 'Inmobiliaria Prueba Uno', gasto) as id from ids;
create temp table antes as select pg_temp.asientos((select id from g)) as huella;
select ok((select huella from antes) is not null and pg_temp.lineas_sin_contraparte((select id from g)) > 0,
  'el gasto y su pago tienen asiento, sin contraparte');

select is(public.link_expense_supplier_internal(tenant, (select id from g), arriendo, 'existing_name', null)->>'linked', 'true',
  'se ata') from ids;
select is((select supplier_id from public.expenses where id = (select id from g)), (select arriendo from ids),
  'el gasto queda con su proveedor');
select is(pg_temp.asientos((select id from g)), (select huella from antes),
  'mismos asientos, mismo número, mismas líneas y montos: nada se rehizo');
select is(pg_temp.lineas_sin_contraparte((select id from g)), 0,
  'el asiento del gasto y el de su pago ganan la contraparte');
select is((select sum(line.credit_amount - line.debit_amount)
             from public.journal_lines line
             join public.journal_entries entry on entry.id = line.entry_id
             join public.suppliers supplier on supplier.party_id = line.counterparty_party_id, ids
            where supplier.id = ids.arriendo and line.account_code = '2105'),
  0::numeric, 'la cuenta por pagar de ese proveedor queda en cero: el gasto ya se pagó');
select is((select reason || '|' || matched_name from public.expense_supplier_links where expense_id = (select id from g)),
  'existing_name|Inmobiliaria Prueba Uno', 'queda anotado por qué');
select ok((select operation.after_snapshot->>'supplier_id' = (select arriendo::text from ids)
                  and operation.before_snapshot->'supplier_id' is null
             from public.inventory_accounting_operations operation
            where operation.document_id = (select id from g) and operation.document_type = 'expense'
            order by operation.started_at desc limit 1),
  'y la traza dice el proveedor de antes y el de después');
select is(public.link_expense_supplier_internal(tenant, (select id from g), razon, 'existing_name', null)->>'reason',
  'already_linked', 'un gasto atado no se vuelve a atar') from ids;

-- El camino de siempre no cambia: editar algo contable sí rehace el asiento.
update public.expenses set notes = 'Se corrigió la nota' where id = (select id from g);
select isnt(pg_temp.asientos((select id from g)), (select huella from antes), 'una edición contable sigue rehaciendo el asiento');
select is(pg_temp.lineas_sin_contraparte((select id from g)), 0, 'y el asiento rehecho conserva la contraparte');

-- ---------------------------------------------------------------------------
-- 3. Hacia atrás: sólo lo que es de un proveedor
-- ---------------------------------------------------------------------------

create temp table viejos as
select pg_temp.gasto('GTO-V-ARRIENDO', 'Inmobiliaria Prueba Uno', gasto) as arriendo_viejo,
       pg_temp.gasto('GTO-V-LUZ', 'Compañía Eléctrica de Prueba SpA', gasto) as luz_vieja,
       pg_temp.gasto('GTO-V-GEMELO', 'Servicios Gemelos', gasto) as gemelo_viejo,
       pg_temp.gasto('GTO-V-PEDRO', 'Pedro Prueba', gasto) as bono_viejo,
       pg_temp.gasto('GTO-V-SUELDO', 'Inmobiliaria Prueba Uno', sueldo) as sueldo_viejo,
       pg_temp.gasto('GTO-V-BORRADOR', 'Inmobiliaria Prueba Uno', gasto, false) as borrador
  from ids;

select is(public.link_existing_expense_suppliers_internal(tenant), 2, 'se atan dos') from ids;
select is((select supplier_id from public.expenses where id = (select arriendo_viejo from viejos)), (select arriendo from ids),
  'el arriendo, a su proveedor');
select is((select supplier_id from public.expenses where id = (select luz_vieja from viejos)), (select razon from ids),
  'la luz, por la razón social');
select is((select count(*)::integer from public.expenses
            where id in (select unnest(array[gemelo_viejo, bono_viejo, sueldo_viejo, borrador]) from viejos)
              and supplier_id is not null), 0,
  'ni el de dos proveedores iguales, ni el del trabajador, ni el sueldo, ni el borrador');
select is(pg_temp.lineas_sin_contraparte((select luz_vieja from viejos)), 0, 'los atados quedan con contraparte en sus dos asientos');
select is(public.link_existing_expense_suppliers_internal(tenant), 0, 'otra pasada no ata nada más') from ids;
select is((select count(*)::integer from public.expenses where tenant_id = (select otro from ids) and supplier_id is not null), 0,
  'y el otro taller no se toca');

select * from finish();
rollback;
