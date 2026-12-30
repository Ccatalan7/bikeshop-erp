-- Vuelta atrás de 20261231210000: el comprobante sigue sólo su interruptor.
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
$$;
commit;
