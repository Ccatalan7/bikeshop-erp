-- R-35 (20261207237000): una llave con taller nunca borra el taller.
-- Datos sintéticos, con rollback.
begin;
select plan(10);

select is(
  (
    select string_agg(format('%s.%s', c.conrelid::regclass, c.conname), ', ' order by 1)
      from pg_constraint c
     where c.contype = 'f'
       and c.connamespace = 'public'::regnamespace
       and c.confdeltype in ('n', 'd')
       and array_length(c.conkey, 1) > 1
       and exists (
         select 1
           from pg_attribute a
          where a.attrelid = c.conrelid
            and a.attnum = any (c.conkey)
            and a.attname = 'tenant_id'
            and (c.confdelsetcols is null or a.attnum = any (c.confdelsetcols))
       )
  ),
  null,
  'no composite key with the tenant clears it on delete. If not: ON DELETE SET NULL (<the other column>) or RESTRICT'
);

-- R-130 (2026-12-18): tampoco una llave de una columna, ni al cambiar la fila apuntada.
select is(
  (
    select string_agg(format('%s.%s', c.conrelid::regclass, c.conname), ', ' order by 1)
      from pg_constraint c
      join pg_attribute a
        on a.attrelid = c.conrelid and a.attnum = any (c.conkey) and a.attname = 'tenant_id'
     where c.contype = 'f'
       and c.connamespace = 'public'::regnamespace
       and (c.confupdtype in ('n', 'd')
            or (c.confdeltype in ('n', 'd')
                and (c.confdelsetcols is null or a.attnum = any (c.confdelsetcols))))
  ),
  null,
  'no key that carries the tenant clears it, on delete or on update, single-column or composite'
);

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('5e350000-0000-4000-8000-000000000001', 'Llaves con taller', 'llaves@example.invalid', 'America/Santiago');
-- Seeding a tenant set the session's user before 20261207235000 (R-30).
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Una categoría pierde su cuenta, no su taller.
insert into public.accounts (id, tenant_id, code, name, type, category) values
  ('5e350000-0000-4000-8000-000000000011', '5e350000-0000-4000-8000-000000000001',
   '6299-R35', 'Cuenta que se borra', 'expense', 'operatingExpense');
insert into public.expense_categories (id, tenant_id, name, default_account_id) values
  ('5e350000-0000-4000-8000-000000000021', '5e350000-0000-4000-8000-000000000001',
   'Categoría R-35', '5e350000-0000-4000-8000-000000000011');
delete from public.accounts
 where tenant_id = '5e350000-0000-4000-8000-000000000001'
   and id = '5e350000-0000-4000-8000-000000000011';

select is(
  (select tenant_id from public.expense_categories where id = '5e350000-0000-4000-8000-000000000021'),
  '5e350000-0000-4000-8000-000000000001'::uuid,
  'deleting a category''s default account keeps the category in its tenant'
);
select is(
  (select default_account_id from public.expense_categories where id = '5e350000-0000-4000-8000-000000000021'),
  null::uuid,
  'deleting a category''s default account clears only the account'
);
select throws_ok(
  $$insert into public.expense_categories (id, tenant_id, name)
    values ('5e350000-0000-4000-8000-000000000022', null, 'Sin taller')$$,
  '23514',
  null,
  'a new category cannot be left without a tenant'
);

-- Un estado con trabajos no se borra; uno sin trabajos, sí.
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('5e350000-0000-4000-8000-000000000031', 'authenticated', 'authenticated',
   'llaves-staff@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.customers (id, tenant_id, name, is_active) values
  ('5e350000-0000-4000-8000-000000000101', '5e350000-0000-4000-8000-000000000001', 'Cliente R-35', true);
insert into public.job_statuses (id, tenant_id, name, code, is_system) values
  ('5e350000-0000-4000-8000-000000000401', '5e350000-0000-4000-8000-000000000001', 'Contactar R-35', 'CONTACTAR_R35', false),
  ('5e350000-0000-4000-8000-000000000402', '5e350000-0000-4000-8000-000000000001', 'Sin uso R-35', 'SIN_USO_R35', false);
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values
  ('5e350000-0000-4000-8000-000000000201', '5e350000-0000-4000-8000-000000000001', 'PG-R35-1',
   '5e350000-0000-4000-8000-000000000101', null, 'quotation', 'pending', now() + interval '7 days',
   'CONTACTAR_R35', '5e350000-0000-4000-8000-000000000401', 'NORMAL', 'Llaves', 0,
   '5e350000-0000-4000-8000-000000000031');

select is(
  (select confdeltype::text from pg_constraint
    where conrelid = 'public.mechanic_jobs'::regclass and conname = 'mechanic_jobs_status_id_fkey'),
  'a',
  'a status with jobs is refused by its own key, checked at the end of the statement'
);
select throws_ok(
  $$delete from public.job_statuses
     where tenant_id = '5e350000-0000-4000-8000-000000000001'
       and id = '5e350000-0000-4000-8000-000000000401'$$,
  '23503',
  null,
  'deleting a status that jobs use is refused'
);
select is(
  (select format('%s|%s', tenant_id, status_id) from public.mechanic_jobs
    where id = '5e350000-0000-4000-8000-000000000201'),
  '5e350000-0000-4000-8000-000000000001|5e350000-0000-4000-8000-000000000401',
  'the job keeps its tenant and its status'
);
select lives_ok(
  $$delete from public.job_statuses
     where tenant_id = '5e350000-0000-4000-8000-000000000001'
       and id = '5e350000-0000-4000-8000-000000000402'$$,
  'a status no job uses can still be deleted'
);
select is(
  (select count(*)::integer from public.job_statuses where id = '5e350000-0000-4000-8000-000000000402'),
  0,
  'the unused status is gone'
);

select * from finish();
rollback;
