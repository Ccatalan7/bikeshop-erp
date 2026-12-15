-- Todo producto dice cuándo cambió por última vez (2026-12-15).
--
-- `products.updated_at` era la única fecha de cambio del catálogo sin valor
-- por defecto y que aceptaba quedar vacía (categorías, marcas, modelos y
-- clientes la traen siempre). La app la manda al guardar; lo creado por SQL
-- no la puso: 127 productos, 113 de ellos del 2026-11-20. La ficha del ERP
-- la exige para abrir la parte técnica y para saber si otra persona guardó
-- entremedio, así que a esos productos les decía «No se pudo cargar la
-- ficha» y no dejaba guardar nada. Se vio al revisar la guía de tallas
-- (20261215201743): los ocho cuadros que la estrenan estaban entre ellos.
--
-- Desde aquí la fecha nunca falta: la pone la columna si no viene, un
-- disparador si viene vacía (un respaldo viejo la trae así y tiene que poder
-- restaurarse), y los que no la tenían quedan con la de su creación: nadie
-- los ha cambiado desde entonces.

begin;

set local lock_timeout = '5s';

create or replace function public.products_always_dated_v1()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;

revoke all on function public.products_always_dated_v1()
  from public, anon, authenticated, service_role;

update public.products
   set updated_at = coalesce(created_at, now())
 where updated_at is null;

-- Las reglas diferidas de la ficha se revisan aquí: con una pendiente, la
-- tabla no se puede alterar.
set constraints all immediate;

alter table public.products alter column updated_at set default now();
drop trigger if exists trg_products_always_dated on public.products;
create trigger trg_products_always_dated
  before insert or update on public.products
  for each row
  when (new.updated_at is null)
  execute function public.products_always_dated_v1();
alter table public.products alter column updated_at set not null;

commit;
