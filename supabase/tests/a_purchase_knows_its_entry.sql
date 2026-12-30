-- 20261231410000: dos proveedores traen el mismo folio, y cada compra se queda con su asiento y con los de sus pagos.
begin;

select plan(21);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants(id, shop_name, timezone) values
  ('9d410000-0000-4000-8000-000000000001', 'Taller del folio repetido', 'America/Santiago');

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.suppliers (id, tenant_id, name, is_active, updated_at) values
  ('9d410000-0000-4000-8000-000000000011', '9d410000-0000-4000-8000-000000000001', 'Proveedor del Norte', true, now()),
  ('9d410000-0000-4000-8000-000000000012', '9d410000-0000-4000-8000-000000000001', 'Proveedor del Sur', true, now());

-- Lo que el libro dice de cada compra: de quién es el asiento, por cuánto, y con qué número.
create function pg_temp.libro(p_module text default 'purchase_invoices')
returns table (que text, total numeric, numero text, dia date)
language sql stable
as $$
  select case coalesce(payment.invoice_id, entry.source_document_id)
           when '9d410000-0000-4000-8000-000000000021' then 'norte'
           when '9d410000-0000-4000-8000-000000000022' then 'sur' else 'de nadie' end,
         entry.total_debit, entry.source_reference, entry.entry_date::date
    from public.journal_entries entry
    left join public.purchase_payments payment on payment.id = entry.source_document_id
   where entry.tenant_id = '9d410000-0000-4000-8000-000000000001' and entry.source_module = p_module
$$;

insert into public.purchase_invoices (
  id, tenant_id, invoice_number, supplier_id, supplier_name, status, date,
  subtotal, net_amount, tax, iva_amount, total, paid_amount, balance, items
) values
  ('9d410000-0000-4000-8000-000000000021', '9d410000-0000-4000-8000-000000000001', '4455',
   '9d410000-0000-4000-8000-000000000011', 'Proveedor del Norte', 'confirmed', now(),
   10000, 10000, 1900, 1900, 11900, 0, 11900, '[]'::jsonb);
insert into public.purchase_invoices (
  id, tenant_id, invoice_number, supplier_id, supplier_name, status, date,
  subtotal, net_amount, tax, iva_amount, total, paid_amount, balance, items
) values
  ('9d410000-0000-4000-8000-000000000022', '9d410000-0000-4000-8000-000000000001', '4455',
   '9d410000-0000-4000-8000-000000000012', 'Proveedor del Sur', 'confirmed', now(),
   20000, 20000, 3800, 3800, 23800, 0, 23800, '[]'::jsonb);

select results_eq(
  $$select que, total from pg_temp.libro() order by que$$,
  $$values ('norte', 11900::numeric), ('sur', 23800::numeric)$$,
  'la segunda compra con el mismo folio también queda en el libro');
select is((select count(*)::int from public.journal_entries entry
            where entry.tenant_id = '9d410000-0000-4000-8000-000000000001' and entry.source_module = 'purchase_invoices'
              and entry.source_document_type = 'purchase_invoice' and entry.source_document_id is not null),
  2, 'y cada asiento dice de qué compra es');

update public.purchase_invoices set status = 'draft' where id = '9d410000-0000-4000-8000-000000000021';
select results_eq($$select que, total from pg_temp.libro()$$, $$values ('sur', 23800::numeric)$$,
  'volver una a borrador se lleva sólo el suyo');

update public.purchase_invoices set status = 'confirmed' where id = '9d410000-0000-4000-8000-000000000021';
select results_eq($$select que, total from pg_temp.libro() order by que$$,
  $$values ('norte', 11900::numeric), ('sur', 23800::numeric)$$, 'y al confirmarla vuelve');

update public.purchase_invoices
   set subtotal = 30000, net_amount = 30000, tax = 5700, iva_amount = 5700, total = 35700, balance = 35700
 where id = '9d410000-0000-4000-8000-000000000022';
select results_eq($$select que, total from pg_temp.libro() order by que$$,
  $$values ('norte', 11900::numeric), ('sur', 35700::numeric)$$, 'corregir el monto de una rehace sólo el suyo');

update public.purchase_invoices set date = now() - interval '3 days' where id = '9d410000-0000-4000-8000-000000000021';
select results_eq($$select que, dia from pg_temp.libro() order by que$$,
  $$values ('norte', (now() at time zone 'America/Santiago')::date - 3), ('sur', (now() at time zone 'America/Santiago')::date)$$,
  'corregir la fecha de una mueve sólo el suyo');

-- El número se corrige con la compra ya confirmada.
update public.purchase_invoices set invoice_number = '4466' where id = '9d410000-0000-4000-8000-000000000021';
select results_eq($$select que, numero from pg_temp.libro() order by que$$,
  $$values ('norte', '4466'), ('sur', '4455')$$, 'el asiento sigue al número corregido');
select is((select string_agg(distinct line.description, ' | ') from public.journal_lines line
             join public.journal_entries entry on entry.id = line.entry_id
            where entry.source_document_id = '9d410000-0000-4000-8000-000000000021'),
  'Factura compra 4466 - Proveedor del Norte', 'también en sus líneas');
update public.purchase_invoices
   set subtotal = 12000, net_amount = 12000, tax = 2280, iva_amount = 2280, total = 14280, balance = 14280
 where id = '9d410000-0000-4000-8000-000000000021';
select results_eq($$select que, total from pg_temp.libro() order by que$$,
  $$values ('norte', 14280::numeric), ('sur', 35700::numeric)$$, 'y el cambio que venga después no lo deja dos veces');
update public.purchase_invoices set invoice_number = '4455' where id = '9d410000-0000-4000-8000-000000000021';

-- ───────────── Los pagos ─────────────

insert into public.purchase_payments (id, tenant_id, invoice_id, payment_method_id, idempotency_key, reference, amount, date)
select paid.id, '9d410000-0000-4000-8000-000000000001', paid.invoice_id, method.id, paid.key, paid.key, 5000, now()
  from (values ('9d410000-0000-4000-8000-000000000031'::uuid, '9d410000-0000-4000-8000-000000000021'::uuid, 'folio-norte'),
               ('9d410000-0000-4000-8000-000000000032'::uuid, '9d410000-0000-4000-8000-000000000022'::uuid, 'folio-sur')) paid(id, invoice_id, key)
  cross join lateral (select id from public.payment_methods where tenant_id = '9d410000-0000-4000-8000-000000000001' and code = 'transfer' limit 1) method;

-- Como se anotaban antes de octubre: con el número de la factura. La migración los deja con su pago.
update public.journal_entries set source_reference = '4455'
 where tenant_id = '9d410000-0000-4000-8000-000000000001' and source_module = 'purchase_payments';
select results_eq($$select que, numero from pg_temp.libro('purchase_payments') order by que$$,
  $$values ('norte', '4455'), ('sur', '4455')$$, 'dos pagos por lo mismo, los dos con el folio repetido');

select results_eq($$select is_linked from public.purchase_payment_old_entry_internal('9d410000-0000-4000-8000-000000000001', '9d410000-0000-4000-8000-000000000031', '4455')$$,
  $$values (true)$$, 'cada pago encuentra uno solo: el suyo');

update public.purchase_payments set amount = 6000 where id = '9d410000-0000-4000-8000-000000000031';
select results_eq($$select que, total from pg_temp.libro('purchase_payments') order by que$$,
  $$values ('norte', 6000::numeric), ('sur', 5000::numeric)$$, 'corregir un pago antiguo rehace sólo el suyo');

update public.journal_entries set source_reference = '4455'
 where tenant_id = '9d410000-0000-4000-8000-000000000001' and source_document_id = '9d410000-0000-4000-8000-000000000031';
select public.delete_purchase_invoice_journal_entry('9d410000-0000-4000-8000-000000000001', '9d410000-0000-4000-8000-000000000021', '4455');
select results_eq($$select que, total from pg_temp.libro('purchase_payments')$$, $$values ('sur', 5000::numeric)$$,
  'deshacer una compra no se lleva los pagos de la otra');
select results_eq($$select que, total from pg_temp.libro()$$, $$values ('sur', 35700::numeric)$$, 'ni su asiento');

-- Con el número de la compra corregido, el pago antiguo se sigue encontrando.
update public.purchase_invoices set invoice_number = '4477' where id = '9d410000-0000-4000-8000-000000000022';
select results_eq($$select is_linked from public.purchase_payment_old_entry_internal('9d410000-0000-4000-8000-000000000001', '9d410000-0000-4000-8000-000000000032', '4477')$$,
  $$values (true)$$, 'corregir el número de la compra no pierde el asiento de su pago antiguo');

-- Un asiento antiguo sin documento todavía se encuentra por el número.
update public.journal_entries set source_reference = '4477', source_document_type = null, source_document_id = null
 where tenant_id = '9d410000-0000-4000-8000-000000000001' and source_document_id = '9d410000-0000-4000-8000-000000000032';
select results_eq($$select is_linked from public.purchase_payment_old_entry_internal('9d410000-0000-4000-8000-000000000001', '9d410000-0000-4000-8000-000000000032', '4477')$$,
  $$values (false)$$, 'un pago antiguo sin documento se busca por el número');
select is((select count(*)::int from public.purchase_payment_old_entry_internal('9d410000-0000-4000-8000-000000000001', '9d410000-0000-4000-8000-000000000032', '9999')),
  0, 'y con otro número no hay nada');

-- ───────────── Quién las llama ─────────────

select hasnt_function('public', 'reverse_purchase_invoice_journal_entry', 'las que nadie llamaba no están');
select is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
            and p.proname in ('settle_prepaid_inventory_on_order', 'create_prepaid_purchase_confirmation_entry')),
  0, 'ni las de la compra prepagada');
select is((select string_agg(p.oid::regprocedure::text, ', ' order by 1) from pg_proc p where p.pronamespace = 'public'::regnamespace
            and p.proname in ('create_purchase_invoice_journal_entry', 'delete_purchase_invoice_journal_entry')),
  'create_purchase_invoice_journal_entry(purchase_invoices), delete_purchase_invoice_journal_entry(uuid,uuid,text)',
  'queda una sola forma de crear y una de deshacer');
select is((select string_agg(role || ' ' || name, ', ') from unnest(array['anon', 'authenticated']) role
             cross join unnest(array['public.delete_purchase_invoice_journal_entry(uuid,uuid,text)', 'public.purchase_payment_old_entry_internal(uuid,uuid,text)']) name
            where has_function_privilege(role, name, 'execute')),
  null, 'y no se llaman desde afuera');

select * from finish();
rollback;
