-- La app publicada sin esta función lee como antes (`ListReader.missing`).
begin;
set local lock_timeout = '3s';
drop function public.expenses_page_v1(jsonb);
commit;
