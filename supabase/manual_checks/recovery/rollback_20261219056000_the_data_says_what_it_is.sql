-- Vuelta atrás de 20261219056000_the_data_says_what_it_is.sql. Las explicaciones de tablas y columnas
-- se quedan: no cambian nada y siguen siendo ciertas.
begin;
set local lock_timeout = '5s';
drop function if exists public.workshop_board_v1();
drop function if exists public.workshop_test_jobs_v1();
commit;
