-- Lo que falta cobrar por un trabajo es el saldo de su factura (20261229233000, R-236): con una
-- nota de crédito o una devolución, las cuatro lecturas dicen lo mismo. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('0ed00000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.k(1), 'Taller inventado', 'saldo@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.k(9), 'authenticated', 'authenticated', 'saldo-admin@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.k(9);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.k(9), pg_temp.k(1), 'admin', '{}', true);
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select pg_temp.k(1), v.name, v.code, v.phase, v.n, false, true
  from (values ('Terminado', 'FINALIZADO', 'complete', 10), ('Cancelado', 'CANCELADO', 'complete', 12)) v(name, code, phase, n)
on conflict (tenant_id, code) do nothing;
create function pg_temp.estado(p_code text) returns uuid language sql stable as $$ select id from public.job_statuses where tenant_id = pg_temp.k(1) and upper(code) = p_code limit 1 $$;

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.k(5), pg_temp.k(1), 'Muestra A', true);
-- Sin notas; con nota y pagada; con nota, abono y devolución; acreditada entera.
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, customer_name, status, date, total, credited_amount, paid_amount, refunded_amount, balance)
select pg_temp.k(20 + v.n), pg_temp.k(1), 'FV-S-' || v.n, pg_temp.k(5), 'Muestra A', 'confirmed', now(), 50000, v.credited, v.paid, v.refunded, v.balance
  from (values (1, 0, 20000, 0, 30000), (2, 10000, 40000, 0, 0), (3, 10000, 30000, 5000, 15000), (4, 50000, 0, 0, 0)) v(n, credited, paid, refunded, balance);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, workflow_kind, intake_kind, status, status_id, priority, total_cost, is_paid, invoice_id, is_invoiced, created_at, status_updated_at, completed_at)
select pg_temp.k(40 + v.n), pg_temp.k(1), 'PG-S-' || v.n, pg_temp.k(5), 'service', 'service', 'bike', v.code, pg_temp.estado(v.code), 'NORMAL', 50000, false,
       case when v.n <= 4 then pg_temp.k(20 + v.n) end, v.n <= 4, now() - interval '3 days', now() - interval '1 day', now() - interval '1 day'
  from (values (1, 'FINALIZADO'), (2, 'FINALIZADO'), (3, 'FINALIZADO'), (4, 'FINALIZADO'), (5, 'CANCELADO'), (6, 'FINALIZADO')) v(n, code);
set local session_replication_role = origin;
insert into public.conversations (id, tenant_id, type, channel, title, status) values (pg_temp.k(60), pg_temp.k(1), 'support', 'whatsapp', 'Muestra A', 'active');
insert into public.conversation_contexts (conversation_id, context_type, context_id, is_primary, tenant_id, added_at)
select pg_temp.k(60), 'customer', pg_temp.k(5), true, pg_temp.k(1), now()
union all select pg_temp.k(60), 'job', pg_temp.k(40 + n), false, pg_temp.k(1), now() from generate_series(1, 6) n;

create function pg_temp.pasos() returns text language sql as $$
  select string_agg(round(f.balance)::text, ' ' order by f.job_id) from public.mechanic_job_step_facts_internal(pg_temp.k(1), (select array_agg(pg_temp.k(40 + n)) from generate_series(1, 6) n)) f $$;
select is(pg_temp.pasos(), '30000 0 15000 0 0 50000', 'el paso siguiente: el saldo de cada factura; un cancelado no debe, y uno sin factura debe su total');

select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.k(9), 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pg_temp.k(9)::text, true);
select is((select string_agg(round(c.total) || '−' || round(c.paid) || '=' || round(c.balance), ' ' order by c.job_id) from public.conversation_jobs_v1(pg_temp.k(60)) c where c.invoice_id is not null),
  '50000−20000=30000 40000−40000=0 40000−25000=15000 0−0=0', 'en el chat: lo cobrado sin la nota, lo recibido sin lo devuelto');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(round(a.billed_total) || '−' || round(a.billed_paid), ' ' order by a.job_id) from public.workshop_active_jobs_internal_v1(pg_temp.k(1)) a where a.job_id in (pg_temp.k(41), pg_temp.k(43))),
  '50000−20000 40000−25000', 'el asistente lee los mismos montos');
select is((public.home_queues_internal(pg_temp.k(1), now()) #>> '{pickup,to_collect}')::numeric, (30000 + 0 + 15000 + 0 + 50000)::numeric, 'y el Inicio cobra lo que de verdad falta');
select * from finish();
rollback;
