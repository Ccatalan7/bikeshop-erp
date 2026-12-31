-- R-130 (20261231520000): una fila del negocio sin taller no entra.
-- Datos sintéticos, con rollback.
begin;
select plan(12);

-- Una tabla nueva con `tenant_id` nace exigiéndolo. Si de verdad la comparten todos los
-- talleres, entra en esta lista con su razón.
select is(
  (select string_agg(c.relname::text, ', ' order by c.relname)
     from pg_class c
     join pg_attribute a on a.attrelid = c.oid and a.attname = 'tenant_id'
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
      and not a.attisdropped and not a.attnotnull
      and c.relname not in (
        -- Lo que comparten todos: sin taller es de todos; con taller, propio.
        'catalog_search_terms', 'product_brands',
        'service_profiles', 'service_profile_part_rules', 'service_profile_questions',
        'service_profile_targets', 'service_profile_task_templates',
        'spec_definitions', 'spec_definition_values', 'spec_templates', 'spec_template_fields',
        -- Seis textos del sitio de antes de que hubiera talleres.
        'website_content',
        -- Una categoría que perdió su taller en abril de 2026 (R-35). Las nuevas lo exigen
        -- con un `CHECK`.
        'expense_categories',
        -- De máquina: el proveedor de correo avisa antes de saber de quién es, el trabajador
        -- apagado no tiene taller, y una falla se anota aunque no se sepa de quién.
        'transactional_email_provider_events', 'transactional_email_worker_runtime',
        'job_quote_capture_failures')),
  null,
  'every other table requires its shop'
);

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('13015200-0000-4000-8000-000000000100', 'Taller R-130', 'r130@example.invalid', 'America/Santiago');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select throws_ok(
  $$insert into public.product_categories (id, name, full_path)
    values ('13015200-0000-4000-8000-000000000001', 'Sin taller', 'Sin taller')$$,
  '23502', null, 'a category without its shop is refused'
);
select throws_ok(
  $$insert into public.customers (id, name) values ('13015200-0000-4000-8000-000000000002', 'Sin taller')$$,
  '23502', null, 'a customer without its shop is refused'
);
select throws_ok(
  $$insert into public.accounts (id, code, name, type, category, is_active)
    values ('13015200-0000-4000-8000-000000000003', '1998', 'Sin taller', 'asset', 'currentAsset', true)$$,
  '23502', null, 'an account without its shop is refused'
);

insert into public.product_categories (id, tenant_id, name, full_path)
values ('13015200-0000-4000-8000-000000000004', '13015200-0000-4000-8000-000000000100', 'Con taller', 'Con taller');
select throws_ok(
  $$update public.product_categories set tenant_id = null where id = '13015200-0000-4000-8000-000000000004'$$,
  '23502', null, 'a row cannot lose its shop'
);
select is(
  (select tenant_id from public.product_categories where id = '13015200-0000-4000-8000-000000000004'),
  '13015200-0000-4000-8000-000000000100'::uuid,
  'and it keeps the one it had'
);

-- Una línea de asiento también dice de quién es: nadie se lo pone por ella.
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('13015200-0000-4000-8000-000000000010', '13015200-0000-4000-8000-000000000100', '1999', 'Caja de prueba', 'asset', 'currentAsset', true);
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, status, type) values
  ('13015200-0000-4000-8000-000000000011', '13015200-0000-4000-8000-000000000100', 'R130-1', current_date, 'Asiento de prueba', 'draft', 'manual');
select throws_ok(
  $$insert into public.journal_lines (id, entry_id, account_id, description, debit_amount, credit_amount)
    values ('13015200-0000-4000-8000-000000000012', '13015200-0000-4000-8000-000000000011',
            '13015200-0000-4000-8000-000000000010', 'Sin taller', 1000, 0)$$,
  '23502', null, 'a journal line without its shop is refused'
);
-- Las dos funciones de 2025 que las escribían así ya no están; la que se usa, sí.
select ok(
  to_regprocedure('public.create_mechanic_job_journal_entry(uuid)') is null
  and to_regprocedure('public.create_sales_invoice_journal_entry(jsonb)') is null
  and to_regprocedure('public.create_sales_invoice_journal_entry(public.sales_invoices)') is not null,
  'and the two dead functions that wrote them that way are gone'
);

-- La sombra ya cumplió.
select is(
  (select count(*)::integer from pg_trigger where tgname = 'zz_row_without_tenant_shadow'),
  0, 'no table carries the shadow any more'
);
select hasnt_table('private', 'rows_without_tenant', 'its log is gone');
select hasnt_table('private', 'rows_without_tenant_switch', 'and its switch');

-- La recuperación de un trabajo sigue aceptando todas las tablas que escribe.
select is(
  (select string_agg(t.table_name, ', ' order by t.table_name)
     from public.workshop_restore_tables_internal() t
    where public.workshop_restore_effects_review_internal(to_regclass('public.' || t.table_name)) ilike '%shadow%'),
  null,
  'the workshop recovery names no shadow'
);

select * from finish();
rollback;
