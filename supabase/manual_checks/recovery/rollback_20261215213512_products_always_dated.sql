-- Vuelta atrás de 20261215213512_products_always_dated. La columna vuelve a
-- aceptar quedar vacía y sin valor por defecto; las fechas que se pusieron
-- (la de creación, en los que no tenían) se quedan: sin ellas la ficha del
-- ERP no abre.
begin;
set local lock_timeout = '5s';
drop trigger if exists trg_products_always_dated on public.products;
drop function if exists public.products_always_dated_v1();
alter table public.products alter column updated_at drop not null;
alter table public.products alter column updated_at drop default;
commit;
