-- Template for test/unit/sales_invoice_page_parity_test.dart. Offline only.
begin;
select plan(2);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create temporary table parity_queries(query jsonb not null, expected jsonb not null);
copy parity_queries from stdin with (format csv, delimiter E'\t', quote E'\x01');
-- @cases
\.
grant select on parity_queries to authenticated;

create function pg_temp.key(p_number int) returns uuid language sql immutable
as $$ select ('ad650000-0000-4000-8000-' || lpad(p_number::text, 12, '0'))::uuid $$;

-- Do not run posting or status normalization on deliberately synthetic rows.
set local session_replication_role = replica;
insert into public.tenants(id, shop_name, owner_email, timezone, is_active)
values (pg_temp.key(1), 'Prueba A', 'invoice-a@example.invalid', 'America/Santiago', true),
       (pg_temp.key(2), 'Prueba B', 'invoice-b@example.invalid', 'America/Santiago', true);
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.key(91), 'authenticated', 'authenticated', 'invoice-page@example.invalid',
        '', now(), '{"account_type":"erp_staff"}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active)
values (pg_temp.key(91), pg_temp.key(1), 'admin', '{}', true);
insert into public.sales_invoices(
  id, tenant_id, invoice_number, customer_name, customer_rut, source, date,
  due_date, status, total, balance
)
select * from jsonb_to_recordset($fixture$
-- @fixture
$fixture$::jsonb) as r(id uuid, tenant_id uuid, invoice_number text,
  customer_name text, customer_rut text, source text, date timestamptz,
  due_date timestamptz, status text, total numeric, balance numeric);
insert into public.sales_invoices(id, tenant_id, invoice_number, status, total, balance)
values (pg_temp.key(201), pg_temp.key(2), 'FV-7201', 'confirmed', 23, 23);
set local session_replication_role = origin;

create function pg_temp.check_invoice_pages() returns int language plpgsql as $$
declare
  c record;
  n int := 0;
  a jsonb;
  result jsonb;
begin
  for c in select * from parity_queries loop
    a := public.sales_invoice_page_v1(c.query);
    result := jsonb_build_object(
      'page', a->'page', 'total', a->'total',
      'receivable', a->'receivable', 'overdue', a->'overdue',
      'due_in_30_days', a->'due_in_30_days', 'overdue_count', a->'overdue_count',
      'rows', (select coalesce(jsonb_agg(jsonb_build_array(
          r.value->'id', r.value->'tenant_id', r.value->'invoice_number',
          r.value->'customer_name', r.value->'customer_rut', r.value->'source',
          extract(epoch from (r.value->>'date')::timestamptz) * 1000000,
          extract(epoch from (r.value->>'due_date')::timestamptz) * 1000000,
          r.value->'status', r.value->'total', r.value->'balance'
        ) order by r.ordinality), '[]'::jsonb)
        from jsonb_array_elements(a->'rows') with ordinality r)
    );
    if result is distinct from c.expected or a->>'tenant_id' is distinct from pg_temp.key(1)::text then
      raise exception 'Diferencia en el pedido %: %', n + 1, c.query
        using detail = format('Dart %s · SQL %s', c.expected, result);
    end if;
    n := n + 1;
  end loop;
  return n;
end;
$$;

select set_config('request.jwt.claims',
  jsonb_build_object('sub', pg_temp.key(91), 'role', 'authenticated')::text, true),
  set_config('request.jwt.claim.sub', pg_temp.key(91)::text, true);
set local role authenticated;
select is(public.user_tenant_id(), pg_temp.key(1), 'lee como el usuario del taller');
select is(pg_temp.check_invoice_pages(),
-- @count
, 'las páginas y cabeceras de Dart coinciden fila por fila con PostgreSQL');
reset role;
select * from finish();
rollback;
