-- Vuelta atrás de 20261219110000. Antes de correrla, la app publicada tiene que dejar de filtrar
-- por `search_text`: la 1.0.142 lo usa para buscar productos, clientes y archivos.
begin;
set local lock_timeout = '5s';
drop function if exists public.search_text(public.products);
drop function if exists public.search_text(public.customers);
drop function if exists public.search_text(public.app_files);
drop function if exists public.search_text_fold(text);
commit;
notify pgrst, 'reload schema';
