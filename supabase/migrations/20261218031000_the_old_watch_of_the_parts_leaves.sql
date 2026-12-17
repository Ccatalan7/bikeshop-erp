-- La sombra de la espera por repuesto se retira (2026-12-18).
--
-- 20261207210000 miraba la espera de un trabajo con siete disparadores, en cada guardado
-- de una línea, una aprobación, un estado, una factura o el stock de un producto, y no
-- movía nada. Lo reemplaza 20261218030000, que mira al leer la tabla y en la pasada de
-- los pedidos. Quitar un disparador bloquea la tabla entera: cada una va en su propia
-- transacción, corta, y se aplica con el taller cerrado.

begin;
set local lock_timeout = '3s';
drop trigger if exists zz_products_parts_wait on public.products;
commit;

begin;
set local lock_timeout = '3s';
drop trigger if exists zz_mechanic_job_items_parts_wait_insert on public.mechanic_job_items;
drop trigger if exists zz_mechanic_job_items_parts_wait_update on public.mechanic_job_items;
drop trigger if exists zz_mechanic_job_items_parts_wait_delete on public.mechanic_job_items;
commit;

begin;
set local lock_timeout = '3s';
drop trigger if exists zz_mechanic_job_approvals_parts_wait on public.mechanic_job_approvals;
commit;

begin;
set local lock_timeout = '3s';
drop trigger if exists zz_mechanic_job_status_transitions_parts_wait on public.mechanic_job_status_transitions;
commit;

begin;
set local lock_timeout = '3s';
drop trigger if exists zz_mechanic_jobs_parts_wait on public.mechanic_jobs;
commit;

begin;
set local lock_timeout = '3s';
drop function if exists public.mechanic_job_items_parts_wait_shadow();
drop function if exists public.mechanic_job_approvals_parts_wait_shadow();
drop function if exists public.mechanic_job_status_transitions_parts_wait_shadow();
drop function if exists public.mechanic_jobs_parts_wait_shadow();
drop function if exists public.products_parts_wait_shadow();
drop function if exists public.mechanic_job_parts_wait_evaluate_internal(uuid, uuid, text);
drop function if exists public.job_parts_wait_skip_internal();
commit;
