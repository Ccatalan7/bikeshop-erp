-- Vuelta atrás de 20261217231000: la cuenta de un cliente vuelve a leer la fila de sus trabajos
-- y de sus bicicletas. Sólo hace falta para volver a la tienda de antes del 2026-12-17.
begin;
set local lock_timeout = '5s';

create policy public_mechanic_jobs_select_own on public.mechanic_jobs for select to authenticated
  using (exists (select 1 from public.customers customer
                  where public.is_tenant_active(customer.tenant_id) and customer.id = mechanic_jobs.customer_id
                    and customer.tenant_id = mechanic_jobs.tenant_id and customer.auth_user_id = (select auth.uid())
                    and customer.is_active is true));
create policy public_bikes_select_own on public.bikes for select to authenticated
  using (exists (select 1 from public.customers customer
                  where public.is_tenant_active(customer.tenant_id) and customer.id = bikes.customer_id
                    and customer.tenant_id = bikes.tenant_id and customer.auth_user_id = (select auth.uid())
                    and customer.is_active is true));

commit;
