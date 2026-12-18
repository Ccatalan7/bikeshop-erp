-- R-130 · Las filas sin taller, en sombra (2026-12-18).
--
-- 26 tablas del negocio aceptan `tenant_id` nulo, y ninguna tiene una fila así en toda su
-- historia. Una fila sin taller queda escondida para todos por RLS: ya pasó en abril con
-- una categoría de gastos (R-35). Antes de exigir el taller con `NOT NULL`, esto anota
-- durante una semana cada fila que entre o quede sin taller, sin impedir nada:
--   - en `private.rows_without_tenant` queda la tabla, la operación, el id de la fila, el
--     rol, la aplicación y la huella (md5) de la consulta. El texto de la consulta no se
--     guarda, porque puede traer datos de clientes o montos;
--   - un disparador `AFTER INSERT OR UPDATE` por tabla, con `WHEN (new.tenant_id is null
--     …)`: si el taller viene, no se encola nada. Sin `OF tenant_id`, porque un disparador
--     `BEFORE` puede vaciarlo aunque el comando no lo nombre;
--   - la recuperación de un trabajo no lo dispara. Su condición termina con la cláusula
--     de R-31 (`workshop_restore_effect_suppressed`), que la guardia de la recuperación
--     exige a todo disparador de INSERT que no conoce;
--   - un error de la sombra nunca frena la escritura: se traga y se cuenta;
--   - el interruptor no necesita publicar la app:
--     `update private.rows_without_tenant_switch set enabled = false`.
-- Lo que no ve: un `INSERT … ON CONFLICT DO NOTHING` sin taller que choca (Postgres revisa
-- `NOT NULL` antes del choque) y una transacción que termina en rollback. Para eso, antes
-- del `NOT NULL`, se revisan también los `INSERT` de las funciones (R-130).
-- Quedan fuera dos tablas:
--   - `transactional_email_worker_runtime`, una fila de configuración que no tiene taller
--     mientras está apagada, a propósito;
--   - `web_presence_runs`, que anota sin taller el error de un secreto que falta. Se
--     arregla aparte.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218224000_rows_without_a_tenant_in_shadow.sql

begin;

set local lock_timeout = '3s';

-- Los candados de una vez, sin esperar detrás del tráfico (AGENT_DATABASE_CONTRACT.md,
-- «Cambiar políticas con tráfico»). Si alguno está tomado, la migración falla entera sin
-- sellar y se reintenta.
lock table
  public.accounts, public.attendances, public.bikes, public.customer_addresses,
  public.customers, public.expense_attachments, public.expense_lines,
  public.expense_payments, public.expenses, public.journal_entries, public.journal_lines,
  public.mechanic_job_items, public.mechanic_job_timeline, public.mechanic_jobs,
  public.online_orders, public.payment_integrity_backfill_audit, public.payment_methods,
  public.product_catalog_sync_events, public.product_categories, public.products,
  public.purchase_invoices, public.purchase_payments, public.sales_payments,
  public.suppliers, public.website_blocks, public.website_settings
  in share row exclusive mode nowait;

create table if not exists private.rows_without_tenant (
  id bigint generated always as identity primary key,
  seen_at timestamptz not null default clock_timestamp(),
  table_name text not null,
  operation text not null check (operation in ('INSERT', 'UPDATE', 'ERROR')),
  row_id text,
  role_name text,
  session_role text,
  application text,
  query_md5 text,
  transaction_id xid8 not null default pg_current_xact_id()
);
create index if not exists rows_without_tenant_seen on private.rows_without_tenant (seen_at desc);

create table if not exists private.rows_without_tenant_switch (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default true,
  changed_at timestamptz not null default now()
);
insert into private.rows_without_tenant_switch (singleton) values (true)
  on conflict (singleton) do nothing;

revoke all on private.rows_without_tenant, private.rows_without_tenant_switch
  from public, anon, authenticated;

create or replace function private.note_row_without_tenant()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'private', 'pg_temp'
as $function$
begin
  if coalesce((select s.enabled from private.rows_without_tenant_switch s where s.singleton), true) then
    begin
      insert into private.rows_without_tenant (
        table_name, operation, row_id, role_name, session_role, application, query_md5)
      values (
        tg_table_name, tg_op, to_jsonb(new) ->> 'id',
        -- Dentro de una función `security definer`, `current_user` es su dueño; el rol de
        -- quien escribe sigue en la variable `role` (PostgREST hace `set local role`).
        nullif(current_setting('role', true), 'none'),
        session_user,
        nullif(current_setting('application_name', true), ''),
        md5(coalesce(current_query(), '')));
    exception when others then
      -- La sombra nunca frena una escritura. Si no pudo anotar, deja una marca sin datos.
      begin
        insert into private.rows_without_tenant (table_name, operation)
        values (tg_table_name, 'ERROR');
      exception when others then
        null;
      end;
    end;
  end if;
  return null;
end;
$function$;

revoke all on function private.note_row_without_tenant() from public, anon, authenticated;

do $do$
declare
  v_table text;
begin
  foreach v_table in array array[
    'accounts', 'attendances', 'bikes', 'customer_addresses', 'customers',
    'expense_attachments', 'expense_lines', 'expense_payments', 'expenses',
    'journal_entries', 'journal_lines', 'mechanic_job_items', 'mechanic_job_timeline',
    'mechanic_jobs', 'online_orders', 'payment_integrity_backfill_audit', 'payment_methods',
    'product_catalog_sync_events', 'product_categories', 'products', 'purchase_invoices',
    'purchase_payments', 'sales_payments', 'suppliers', 'website_blocks', 'website_settings'
  ] loop
    execute format('drop trigger if exists zz_row_without_tenant_shadow on public.%I', v_table);
    execute format(
      'create trigger zz_row_without_tenant_shadow after insert or update on public.%I '
      'for each row when (new.tenant_id is null '
      'and not public.workshop_restore_effect_suppressed(%L::regclass, %L::name)) '
      'execute function private.note_row_without_tenant()',
      v_table, v_table, 'zz_row_without_tenant_shadow');
  end loop;
end;
$do$;

-- La recuperación de un trabajo debe seguir aceptando sus tablas: el disparador nuevo
-- lleva el enganche de R-31 y la guardia no lo puede nombrar.
do $contract$
declare
  v_table text;
  v_reason text;
begin
  for v_table in
    select t.table_name from public.workshop_restore_tables_internal() t
     where exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.' || t.table_name)
                      and g.tgname = 'zz_row_without_tenant_shadow')
  loop
    v_reason := public.workshop_restore_effects_review_internal(to_regclass('public.' || v_table));
    if v_reason = 'trigger zz_row_without_tenant_shadow' then
      raise exception 'R-130: the workshop recovery would refuse % because of the shadow', v_table;
    end if;
  end loop;
end;
$contract$;

commit;
