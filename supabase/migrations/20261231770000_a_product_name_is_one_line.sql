-- El nombre de un producto es una sola línea.
--
-- El lector de facturas copia el nombre como viene impreso, y cuando el
-- proveedor lo parte en dos renglones el salto queda adentro: 33 productos,
-- siete desde octubre. En una lista el nombre se corta, y una búsqueda por dos
-- palabras que quedaron en renglones distintos no lo encuentra.

create or replace function public.product_name_is_one_line_v1()
returns trigger
language plpgsql
set search_path to 'public', 'pg_temp'
as $$
begin
  new.name := btrim(regexp_replace(new.name, '\s+', ' ', 'g'));
  return new;
end;
$$;

revoke all on function public.product_name_is_one_line_v1() from public, anon, authenticated;

drop trigger if exists trg_products_name_one_line on public.products;
create trigger trg_products_name_one_line
  before insert or update of name on public.products
  for each row
  when (new.name ~ E'[\n\r\t]')
  execute function public.product_name_is_one_line_v1();

-- Los que ya estaban: guardar el mismo nombre lo deja en una línea.
update public.products
   set name = name
 where name ~ E'[\n\r\t]';
