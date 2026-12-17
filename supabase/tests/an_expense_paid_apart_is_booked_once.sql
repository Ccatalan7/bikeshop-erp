-- Un gasto cuyo pago se anotó aparte descuenta la cuenta una sola vez, también
-- después de editarlo (20261218001000).
begin;
select plan(6);

create temp table ids as select
  gen_random_uuid() as tenant, gen_random_uuid() as banco, gen_random_uuid() as gasto, gen_random_uuid() as medio,
  gen_random_uuid() as aparte, gen_random_uuid() as directo;

insert into public.tenants (id, shop_name, owner_email) select tenant, 'Taller de prueba', 'gastos@example.test' from ids;
insert into public.accounts (id, tenant_id, code, name, type, category, is_active)
select banco, tenant, '9911', 'Banco de prueba', 'asset', 'currentAsset', true from ids
union all select gasto, tenant, '9961', 'Gasto de prueba', 'expense', 'operatingExpense', true from ids;
insert into public.payment_methods (id, tenant_id, code, name, account_id)
select medio, tenant, 'prueba', 'Medio de prueba', banco from ids;

create function pg_temp.gasto(p_id uuid, p_numero text, p_estado text) returns void language sql as $$
  insert into public.expenses (id, tenant_id, expense_number, document_type, issue_date, posting_status, payment_status,
                               payment_method_id, payment_account_id, subtotal, total_amount, amount_paid, balance)
  select p_id, tenant, p_numero, 'ticket', '2026-03-10 12:00+00', 'draft', p_estado, medio, banco, 8000, 8000,
         case when p_estado = 'paid' then 8000 else 0 end, case when p_estado = 'paid' then 0 else 8000 end from ids;
  insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, description, quantity, unit_price, total)
  select tenant, p_id, 0, gasto, '9961', 'Gasto de prueba', 'Compra de prueba', 1, 8000, 8000 from ids;
  update public.expenses set posting_status = 'posted' where id = p_id;
$$;
-- Lo que salió de la cuenta por este gasto, en todos sus asientos.
create function pg_temp.salio(p_id uuid) returns numeric language sql as $$
  select coalesce(sum(l.credit_amount - l.debit_amount), 0)
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id, ids
   where l.account_id = ids.banco and e.status = 'posted'
     and (e.source_reference = (select expense_number from public.expenses where id = p_id)
          or e.source_reference in (select id::text from public.expense_payments where expense_id = p_id))
$$;

select pg_temp.gasto(aparte, 'GTO-APARTE', 'pending') from ids;
select is(pg_temp.salio(aparte), 0::numeric, 'pendiente, no salió nada') from ids;
insert into public.expense_payments (tenant_id, expense_id, payment_method_id, payment_account_id, amount, payment_date)
select tenant, aparte, medio, banco, 8000, '2026-03-12 12:00+00' from ids;
select is(pg_temp.salio(aparte), 8000::numeric, 'al pagarlo sale una vez') from ids;

update public.expenses set notes = 'Se corrigió la nota' where id = (select aparte from ids);
select is(pg_temp.salio(aparte), 8000::numeric, 'y editarlo no lo saca otra vez') from ids;
select is(
  (select sum(l.debit_amount - l.credit_amount) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
    join public.accounts a on a.id = l.account_id, ids
    where l.tenant_id = ids.tenant and a.code = '2105' and e.status = 'posted'),
  0::numeric, 'la cuenta por pagar queda en cero');

select pg_temp.gasto(directo, 'GTO-DIRECTO', 'paid') from ids;
select is(pg_temp.salio(directo), 8000::numeric, 'el que nació pagado sale directo de la cuenta') from ids;
update public.expenses set notes = 'Otra nota' where id = (select directo from ids);
select is(pg_temp.salio(directo), 8000::numeric, 'y editarlo tampoco cambia eso') from ids;

select * from finish();
rollback;
