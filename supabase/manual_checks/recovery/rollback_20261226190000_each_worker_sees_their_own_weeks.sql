-- Vuelta atrás de 20261226190000_each_worker_sees_their_own_weeks.sql. La app sin esta función no muestra la tarjeta.
begin;
drop function if exists public.my_work_weeks_v1(integer);
commit;
