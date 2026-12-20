begin;
select no_plan();

-- El asiento lleva el día del taller (20261220040000). Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

-- 1. La regla, en los bordes.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7f0000-0000-4000-8000-000000000001', 'Taller Fechas', 'fechas@example.invalid', 'America/Santiago', true),
  ('5e7f0000-0000-4000-8000-000000000002', 'Taller Lejos', 'lejos@example.invalid', 'Pacific/Auckland', true);
create function pg_temp.dia(p_at timestamptz, p_shop int default 1) returns text language sql as $$
  select public.accounting_day_internal(('5e7f0000-0000-4000-8000-00000000000' || p_shop)::uuid, p_at)::text $$;
select is(pg_temp.dia('2026-12-31 21:15-03'), '2026-12-31', 'de noche en verano, sigue siendo hoy');
select is(pg_temp.dia('2026-06-30 20:15-04'), '2026-06-30', 'de noche en invierno, también');
select is(pg_temp.dia('2026-12-31 23:59:59.9-03'), '2026-12-31', 'hasta el último segundo');
select is(pg_temp.dia('2027-01-01 00:00:01-03'), '2027-01-01', 'y desde el primero es mañana');
select is(pg_temp.dia('2027-01-01 00:00-03'), '2027-01-01', 'un día escrito como medianoche del taller es ese día');
select is(pg_temp.dia('2027-01-01 00:00+00'), '2027-01-01', 'un día escrito como medianoche UTC no se corre al anterior');
select is(pg_temp.dia('2026-06-30 00:00+00'), '2026-06-30', 'tampoco en invierno');
select is(pg_temp.dia('2026-12-31 12:00+00'), '2026-12-31', 'mediodía');
select is(pg_temp.dia('2026-12-31 21:15-03', 2), '2027-01-01', 'cada taller con su hora');
select is(pg_temp.dia(null), null, 'sin fecha no inventa una');
select is((select string_agg(r, ', ') from unnest(array['anon', 'authenticated', 'service_role']) r
            where has_function_privilege(r, 'public.accounting_day_internal(uuid, timestamptz)', 'execute')), null, 'no se llama desde afuera');

-- 2. Nadie más convierte por su cuenta: cada asiento que se inserta saca su fecha
--    de la regla, o de un día que ya viene escrito.
select is((
  select string_agg(f.nombre, ', ' order by f.nombre) from (
    select p.proname as nombre,
           regexp_count(p.prosrc, 'insert\s+into\s+(public\.)?journal_entries', 1, 'i') as asientos,
           regexp_count(p.prosrc, 'accounting_day_internal\(', 1, 'i') as con_regla
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname in ('public', 'private') and p.prokind in ('f', 'p')
       and p.prosrc ~* 'insert\s+into\s+(public\.)?journal_entries') f
   where f.con_regla < f.asientos), 
  -- Día de la cartola, del conteo, del asiento manual o de la copia repuesta; y
  -- cinco antiguas que nadie llama.
  'apply_bank_reconciliation_actions_v2, apply_bank_reconciliation_actions_without_terminal_settlements, create_mechanic_job_journal_entry, create_prepaid_purchase_confirmation_entry, create_purchase_invoice_journal_entry, create_sales_invoice_journal_entry, post_cash_difference_internal, post_manual_journal_v1, record_cash_item_internal, restore_backup_legacy_rows_internal, reverse_manual_journal_v1, reverse_purchase_invoice_journal_entry, settle_prepaid_inventory_on_order',
  'una función nueva que asienta usa accounting_day_internal');

-- De punta a punta lo prueba the_cash_is_counted.sql: corrida después de las 21:00 de
-- Chile, sin esta migración fallan 10 de sus 53 pruebas.

select * from finish();
rollback;
