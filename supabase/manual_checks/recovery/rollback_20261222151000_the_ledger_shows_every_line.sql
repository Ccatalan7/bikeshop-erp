-- Vuelta atrás de 20261222151000. Antes, la app publicada tiene que dejar de usarlas.
begin;
set local lock_timeout = '5s';
drop function if exists public.account_ledger_v1(uuid, date, date, integer, integer);
drop function if exists public.search_text(public.journal_entries);
commit;
notify pgrst, 'reload schema';
