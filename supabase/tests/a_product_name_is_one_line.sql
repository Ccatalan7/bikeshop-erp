begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions, pg_temp;
select plan(4);

insert into public.tenants (id, shop_name)
values ('a9000000-0000-4000-8000-000000000770', 'Taller de prueba');

insert into public.products (id, tenant_id, name, sku, price, cost)
values ('a9000000-0000-4000-8000-000000000771', 'a9000000-0000-4000-8000-000000000770',
        E'CADENA 8 VEL. DISPLAY\nMARCA  C/U ', 'UNA-LINEA-1', 10000, 5000);
select is((select name from public.products where id = 'a9000000-0000-4000-8000-000000000771'),
  'CADENA 8 VEL. DISPLAY MARCA C/U', 'un nombre partido en dos renglones se guarda en uno');

update public.products set name = E'CAMARA 26\tVALVULA AUTO' where id = 'a9000000-0000-4000-8000-000000000771';
select is((select name from public.products where id = 'a9000000-0000-4000-8000-000000000771'),
  'CAMARA 26 VALVULA AUTO', 'al cambiarlo también, y vale para un tabulador');

update public.products set name = 'Cámara  aro 26' where id = 'a9000000-0000-4000-8000-000000000771';
select is((select name from public.products where id = 'a9000000-0000-4000-8000-000000000771'),
  'Cámara  aro 26', 'un nombre de una línea queda tal como se escribió');

select is(has_function_privilege('authenticated', 'public.product_name_is_one_line_v1()', 'execute'),
  false, 'la guardia no se llama desde la app');

select * from finish();
rollback;
