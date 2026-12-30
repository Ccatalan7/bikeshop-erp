-- La app de prueba también anota un pago con su comprobante, aunque en el taller siga apagado (20261231026000 y 20261231209000).
-- Prueba: supabase/tests/a_receipt_notes_the_payment.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231210000_the_test_app_notes_a_receipt.sql

begin;

set local lock_timeout = '3s';

create or replace function public.transfer_receipt_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(setting.value)) in ('on', auth.uid()::text) from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'transfer_receipt_mode'), false)
      or public.trying_new_things_internal(p_tenant_id)
$$;

commit;
