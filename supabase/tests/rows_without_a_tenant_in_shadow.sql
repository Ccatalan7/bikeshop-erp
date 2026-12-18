-- R-130 (20261218224000): una fila sin taller se anota y nunca se frena.
-- Datos sintéticos, con rollback.
begin;
select plan(12);

select is(
  (select count(*)::integer
     from pg_trigger t
     join pg_class c on c.oid = t.tgrelid
    where c.relnamespace = 'public'::regnamespace
      and t.tgname = 'zz_row_without_tenant_shadow'
      and not t.tgisinternal
      and t.tgenabled = 'O'
      and public.workshop_restore_trigger_hooked_internal(
        c.relname::text, t.tgname, pg_get_triggerdef(t.oid))),
  27,
  'the 26 business tables and the web presence runs carry the shadow, each with the R-31 recovery hook'
);

select is(
  (select string_agg(c.relname::text, ', ' order by c.relname)
     from pg_trigger t
     join pg_class c on c.oid = t.tgrelid
     join pg_attribute a on a.attrelid = c.oid and a.attname = 'tenant_id'
    where t.tgname = 'zz_row_without_tenant_shadow' and a.attnotnull),
  null,
  'a table that already requires its tenant does not carry the shadow'
);

select ok(
  not exists (
    select 1 from pg_trigger t
     where t.tgname = 'zz_row_without_tenant_shadow'
       and t.tgrelid = 'public.transactional_email_worker_runtime'::regclass),
  'the email worker runtime stays out on purpose: it has no tenant while it is off'
);

select is(
  (select string_agg(t.table_name, ', ' order by t.table_name)
     from public.workshop_restore_tables_internal() t
    where public.workshop_restore_effects_review_internal(to_regclass('public.' || t.table_name))
          = 'trigger zz_row_without_tenant_shadow'),
  null,
  'the workshop recovery refuses no table because of the shadow'
);

select ok(
  not has_table_privilege('authenticated', 'private.rows_without_tenant', 'select'),
  'the app cannot read the shadow log'
);
select ok(
  not has_table_privilege('authenticated', 'private.rows_without_tenant_switch', 'update'),
  'the app cannot turn the shadow off'
);
select hasnt_column(
  'private', 'rows_without_tenant', 'query',
  'the query text is never stored, only its fingerprint'
);

-- Una fila sin taller entra igual y queda anotada.
insert into public.product_categories (id, name, full_path)
values ('13013000-0000-4000-8000-000000000001', 'Sin taller R-130', 'Sin taller R-130');
select ok(
  exists (select 1 from public.product_categories
           where id = '13013000-0000-4000-8000-000000000001'),
  'the shadow never stops the write'
);
select is(
  (select operation || ':' || row_id from private.rows_without_tenant
    where row_id = '13013000-0000-4000-8000-000000000001'),
  'INSERT:13013000-0000-4000-8000-000000000001',
  'the row without a tenant is noted with its operation and id'
);

-- Una fila con taller no se anota; si lo pierde, sí.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('13013000-0000-4000-8000-000000000100', 'Taller R-130', 'r130@example.invalid', 'America/Santiago');
-- Sembrar un taller dejaba fijado el usuario de la sesión antes de 20261207235000 (R-30).
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.product_categories (id, tenant_id, name, full_path)
values ('13013000-0000-4000-8000-000000000002', '13013000-0000-4000-8000-000000000100',
        'Con taller R-130', 'Con taller R-130');
update public.product_categories set tenant_id = null
 where id = '13013000-0000-4000-8000-000000000002';
select is(
  (select string_agg(operation, ', ' order by id) from private.rows_without_tenant
    where row_id = '13013000-0000-4000-8000-000000000002'),
  'UPDATE',
  'a row with its tenant is not noted, and the same row losing it is'
);

-- Con el interruptor apagado no se anota nada, y la escritura sigue entrando.
-- La copia con forma de producción trae la estructura sin filas: la del interruptor, que
-- la migración siembra en producción, se escribe aquí (lo mismo que `chat_after_hours_runtime`).
insert into private.rows_without_tenant_switch (singleton, enabled) values (true, false)
  on conflict (singleton) do update set enabled = false;
insert into public.product_categories (id, name, full_path)
values ('13013000-0000-4000-8000-000000000003', 'Apagado R-130', 'Apagado R-130');
select is(
  (select count(*)::integer from private.rows_without_tenant
    where row_id = '13013000-0000-4000-8000-000000000003'),
  0,
  'the switch turns the shadow off without publishing the app'
);
select ok(
  exists (select 1 from public.product_categories
           where id = '13013000-0000-4000-8000-000000000003'),
  'with the shadow off the write still goes in'
);

select * from finish();
rollback;
