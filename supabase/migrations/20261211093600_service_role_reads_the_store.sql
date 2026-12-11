-- The job that makes the lighter copies of the store's photos reads the
-- storefront shell with the service key. get_public_storefront_shell_v1 is
-- granted to service_role, but it runs as its caller and starts with
-- get_public_store_data, which 20260728223000 left to anon and authenticated:
-- the service key could never read the shell, and the 1.0.95 publication made
-- no copy (42501). What it returns is public; this only lets the key that
-- already reads every table read it too.

begin;

grant execute on function public.get_public_store_data(uuid) to service_role;

commit;
