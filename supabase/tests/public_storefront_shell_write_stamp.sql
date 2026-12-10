begin;

select no_plan();

-- La estampa del armazón de la tienda (R-40, 20261209235117): la mueven las
-- escrituras de cada fuente que leen las funciones del armazón, en la misma
-- transacción y sólo la de su tienda; no la mueven una venta, el stock ni el
-- sitio de otra tienda. Con la estampa vigente la pregunta no arma nada.
-- Y lo que el armazón lee está en la estampa: el recorrido de los cuerpos de
-- sus funciones falla cuando una lectura nueva no entra.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('e7a40000-0000-4000-8000-000000000001', 'Tienda de la estampa',
   'estampa@example.invalid', 'America/Santiago', true),
  ('e7a40000-0000-4000-8000-000000000002', 'Otra tienda',
   'otra-estampa@example.invalid', 'America/Santiago', true);

insert into public.website_settings (tenant_id, key, value) values
  ('e7a40000-0000-4000-8000-000000000001', 'store_name',
   'Tienda de la estampa'),
  ('e7a40000-0000-4000-8000-000000000002', 'store_name', 'Otra tienda');

insert into public.website_pages (id, tenant_id, slug, title, is_home,
                                  is_published)
values
  ('e7a40000-0000-4000-8000-000000000501',
   'e7a40000-0000-4000-8000-000000000001', 'inicio', 'Inicio', true, true);

insert into public.website_blocks
  (id, tenant_id, page_id, block_type, block_data, order_index, is_visible)
values
  ('e7a40000-0000-4000-8000-000000000601',
   'e7a40000-0000-4000-8000-000000000001',
   'e7a40000-0000-4000-8000-000000000501', 'text',
   '{"text": "Hola"}'::jsonb, 0, true);

insert into public.product_categories
  (id, tenant_id, name, full_path, is_active, show_on_website, sort_order)
values
  ('e7a40000-0000-4000-8000-000000000201',
   'e7a40000-0000-4000-8000-000000000001', 'Bicicletas', 'Bicicletas',
   true, true, 1);

insert into public.product_brands (id, tenant_id, name, logo_url, is_active)
values
  -- Named by a menu of the shop (as the editor may save it: upper case and
  -- a trailing space), from the shared catalog.
  ('e7a40000-0000-4000-8000-000000000301', null, 'Marca del menú',
   'https://example.invalid/menu.png', true),
  -- Named by no menu.
  ('e7a40000-0000-4000-8000-000000000302', null, 'Marca suelta',
   'https://example.invalid/suelta.png', true);

insert into public.website_navigation
  (id, tenant_id, menu_location, label, link_type, link_value, order_index,
   is_visible)
values
  ('e7a40000-0000-4000-8000-000000000401',
   'e7a40000-0000-4000-8000-000000000001', 'header', 'Productos', 'url',
   '/productos', 1, true),
  ('e7a40000-0000-4000-8000-000000000402',
   'e7a40000-0000-4000-8000-000000000001', 'header', 'Marca', 'brand',
   'E7A40000-0000-4000-8000-000000000301 ', 2, true),
  ('e7a40000-0000-4000-8000-000000000403',
   'e7a40000-0000-4000-8000-000000000001', 'header', 'Oculto', 'url',
   '/oculto', 3, false);

insert into public.online_shipping_zones
  (id, tenant_id, name, region_codes, sort_order, is_active)
values
  ('e7a40000-0000-4000-8000-000000000701',
   'e7a40000-0000-4000-8000-000000000001', 'Todo Chile',
   array['CL-RM', 'CL-VS'], 0, true);

insert into public.online_shipping_rate_tiers
  (id, tenant_id, zone_id, country_code, min_order_gross, max_order_gross,
   shipping_gross)
values
  ('e7a40000-0000-4000-8000-000000000801',
   'e7a40000-0000-4000-8000-000000000001',
   'e7a40000-0000-4000-8000-000000000701', 'CL', 0, null, 6990);

insert into public.online_shipping_bike_categories (tenant_id, category_id)
values
  ('e7a40000-0000-4000-8000-000000000001',
   'e7a40000-0000-4000-8000-000000000201');

insert into public.products (
  id, tenant_id, name, sku, price, cost, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, category_id
) values
  ('e7a40000-0000-4000-8000-000000000101',
   'e7a40000-0000-4000-8000-000000000001', 'Bicicleta de la estampa',
   'EST-1', 550000, 300000, 'product', false, 'inventory', true, 2, 2, true,
   true, true, 'e7a40000-0000-4000-8000-000000000201');

reset session_replication_role;

create temporary table stamps (moment text primary key, stamp text not null)
  on commit drop;
grant select, insert on stamps to anon;

-- Forma y permisos.
select ok(
  has_function_privilege('anon',
    'public.get_public_storefront_shell_stamp_v1(uuid)', 'EXECUTE')
  and has_function_privilege('service_role',
    'public.get_public_storefront_shell_stamp_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('public',
    'public.get_public_storefront_shell_stamp_v1(uuid)', 'EXECUTE'),
  'la llave pública puede preguntar la estampa, PUBLIC no');
select is(
  (select fn.prosecdef and fn.provolatile = 's'
          and fn.proconfig @> array['search_path=""',
                                    'plan_cache_mode=force_generic_plan']
          and cardinality(fn.proconfig) = 2 and lang.lanname = 'plpgsql'
     from pg_proc fn
     join pg_language lang on lang.oid = fn.prolang
    where fn.oid =
      to_regprocedure('public.get_public_storefront_shell_stamp_v1(uuid)')),
  true,
  'la estampa corre como su dueño, sin ruta de búsqueda, con su plan guardado y genérico');
select is(
  (select not fn.prosecdef and fn.provolatile = 's' and lang.lanname = 'plpgsql'
     from pg_proc fn
     join pg_language lang on lang.oid = fn.prolang
    where fn.oid = to_regprocedure(
      'public.get_public_storefront_shell_if_changed_v1(uuid,text)')),
  true,
  'la pregunta corre como quien la hace, con su plan guardado');

-- Lo que leen las funciones del armazón, siguiendo sus cuerpos, está en la
-- estampa: cada tabla, por sus filas y por sus políticas, y cada función.
create temporary table shell_reads on commit drop as
with recursive
fn as (
  select p.proname::text collate "C" as proname, p.prosrc
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'private')
     and p.prokind = 'f'
),
names as (select distinct proname from fn),
walk(proname, depth) as (
  select 'get_public_storefront_shell_if_changed_v1'::text collate "C", 0
  union
  select callee.proname, w.depth + 1
    from walk w
    join fn caller on caller.proname = w.proname
    join names callee
      on callee.proname <> caller.proname
     and length(callee.proname) > 5
     and caller.prosrc ~ ('(^|[^a-z_0-9])' || callee.proname || '\s*\(')
   where w.depth < 8
)
select 'function'::text as kind, proname as name from (select distinct proname from walk) reached
union
select 'table', t.relname
  from (select distinct proname from walk) reached
  join fn f on f.proname = reached.proname
  join pg_class t
    on t.relnamespace = 'public'::regnamespace
   and t.relkind in ('r', 'p', 'v', 'm')
   and f.prosrc ~ ('(^|[^a-z_0-9.''"])(public\.)?' || t.relname
                   || '($|[^a-z_0-9(''"])')
 -- The stamp names every source it reads; its own body is not a read of
 -- the shell.
 where reached.proname <> 'get_public_storefront_shell_stamp_v1';

select ok(
  (select count(*) from shell_reads where kind = 'function') >= 7
  and (select count(*) from shell_reads where kind = 'table') >= 10,
  'el recorrido alcanza las funciones y las tablas del armazón');
select is(
  (select array_agg(r.name order by r.name)
     from shell_reads r
     join pg_proc stamp
       on stamp.oid =
          to_regprocedure('public.get_public_storefront_shell_stamp_v1(uuid)')
    where r.kind = 'table'
      and not (stamp.prosrc ~ ('public\.' || r.name || '($|[^a-z_0-9])')
               and stamp.prosrc ~ ('''' || r.name || ''''))),
  null,
  'cada tabla que lee el armazón está en la estampa, por filas y por políticas');
select is(
  (select array_agg(r.name order by r.name)
     from shell_reads r
     join pg_proc stamp
       on stamp.oid =
          to_regprocedure('public.get_public_storefront_shell_stamp_v1(uuid)')
    where r.kind = 'function'
      and not stamp.prosrc ~ ('''' || r.name || '''')),
  null,
  'cada función que arma el armazón está en la estampa');

-- Como la llave pública.
set local role anon;

insert into stamps values
  ('inicio', public.get_public_storefront_shell_stamp_v1(
     'e7a40000-0000-4000-8000-000000000001')),
  ('otra', public.get_public_storefront_shell_stamp_v1(
     'e7a40000-0000-4000-8000-000000000002'));

select matches(
  (select stamp from stamps where moment = 'inicio'),
  '^[0-9a-f]{32}$',
  'la estampa es un md5: dice que algo cambió, no qué');
select is(
  public.get_public_storefront_shell_stamp_v1(
    'e7a40000-0000-4000-8000-000000000001'),
  (select stamp from stamps where moment = 'inicio'),
  'sin escrituras la estampa es la misma');
select isnt(
  (select stamp from stamps where moment = 'inicio'),
  (select stamp from stamps where moment = 'otra'),
  'cada tienda tiene su propia estampa');
select is(
  public.get_public_storefront_shell_if_changed_v1(
    'e7a40000-0000-4000-8000-000000000001') ->> 'stamp',
  (select stamp from stamps where moment = 'inicio'),
  'la pregunta responde con la estampa');
select is(
  public.get_public_storefront_shell_if_changed_v1(
    'e7a40000-0000-4000-8000-000000000001') -> 'shell',
  public.get_public_storefront_shell_v1(
    'e7a40000-0000-4000-8000-000000000001'),
  'sin estampa, viaja el armazón entero');
select is(
  public.get_public_storefront_shell_if_changed_v1(
    'e7a40000-0000-4000-8000-000000000001',
    (select stamp from stamps where moment = 'inicio')),
  jsonb_build_object('stamp', (select stamp from stamps where moment = 'inicio')),
  'con la estampa vigente sólo vuelve la estampa');
select ok(
  public.get_public_storefront_shell_if_changed_v1(
    'e7a40000-0000-4000-8000-000000000001', 'estampa-vieja') ? 'shell',
  'con una estampa vieja vuelve el armazón');

reset role;


-- Cada fuente la mueve, en la misma transacción. Las escrituras van sin
-- disparadores: lo que se prueba es la versión de la fila.
set local session_replication_role = replica;
update public.tenants set shop_name = 'Tienda renombrada'
 where id = 'e7a40000-0000-4000-8000-000000000001';
reset session_replication_role;
insert into stamps values ('taller', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'taller'),
            (select stamp from stamps where moment = 'inicio'),
            'la fila del taller la mueve');

set local session_replication_role = replica;
update public.website_settings set value = 'Tienda renombrada'
 where tenant_id = 'e7a40000-0000-4000-8000-000000000001'
   and key = 'store_name';
reset session_replication_role;
insert into stamps values ('ajuste', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'ajuste'),
            (select stamp from stamps where moment = 'taller'),
            'un ajuste del sitio la mueve');

set local session_replication_role = replica;
update public.website_blocks set block_data = '{"text": "Hola de nuevo"}'::jsonb
 where id = 'e7a40000-0000-4000-8000-000000000601';
reset session_replication_role;
insert into stamps values ('bloque', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'bloque'),
            (select stamp from stamps where moment = 'ajuste'),
            'un bloque de la portada la mueve');

set local session_replication_role = replica;
update public.website_navigation set label = 'Catálogo'
 where id = 'e7a40000-0000-4000-8000-000000000401';
reset session_replication_role;
insert into stamps values ('menu', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'menu'),
            (select stamp from stamps where moment = 'bloque'),
            'un ítem de menú editado la mueve');

set local session_replication_role = replica;
update public.website_navigation set is_visible = true
 where id = 'e7a40000-0000-4000-8000-000000000403';
reset session_replication_role;
insert into stamps values ('menu_visible', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'menu_visible'),
            (select stamp from stamps where moment = 'menu'),
            'un ítem oculto que se muestra la mueve');

set local session_replication_role = replica;
update public.website_pages set title = 'Portada'
 where id = 'e7a40000-0000-4000-8000-000000000501';
reset session_replication_role;
insert into stamps values ('pagina', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'pagina'),
            (select stamp from stamps where moment = 'menu_visible'),
            'una página editada la mueve');

set local session_replication_role = replica;
update public.product_categories set name = 'Bicicletas de ruta'
 where id = 'e7a40000-0000-4000-8000-000000000201';
reset session_replication_role;
insert into stamps values ('categoria', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'categoria'),
            (select stamp from stamps where moment = 'pagina'),
            'una categoría editada la mueve');

set local session_replication_role = replica;
update public.online_shipping_zones set name = 'Centro'
 where id = 'e7a40000-0000-4000-8000-000000000701';
reset session_replication_role;
insert into stamps values ('zona', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'zona'),
            (select stamp from stamps where moment = 'categoria'),
            'una zona de despacho editada la mueve');

set local session_replication_role = replica;
update public.online_shipping_rate_tiers set shipping_gross = 7990
 where id = 'e7a40000-0000-4000-8000-000000000801';
reset session_replication_role;
insert into stamps values ('tramo', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'tramo'),
            (select stamp from stamps where moment = 'zona'),
            'un tramo de despacho editado la mueve');

set local session_replication_role = replica;
delete from public.online_shipping_bike_categories
 where tenant_id = 'e7a40000-0000-4000-8000-000000000001';
reset session_replication_role;
insert into stamps values ('bicicleta', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'bicicleta'),
            (select stamp from stamps where moment = 'tramo'),
            'una categoría de bicicleta del despacho borrada la mueve');

set local session_replication_role = replica;
update public.product_brands set logo_url = 'https://example.invalid/nuevo.png'
 where id = 'e7a40000-0000-4000-8000-000000000301';
reset session_replication_role;
insert into stamps values ('marca', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'marca'),
            (select stamp from stamps where moment = 'bicicleta'),
            'una marca que nombra un menú la mueve');

-- El código y las políticas también: una migración que los cambia.
alter function public.get_public_online_shipping_tiers(uuid) cost 101;
insert into stamps values ('codigo', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'codigo'),
            (select stamp from stamps where moment = 'marca'),
            'una función del armazón reemplazada la mueve');

alter policy public_product_brands_select on public.product_brands to anon;
insert into stamps values ('politica', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'politica'),
            (select stamp from stamps where moment = 'codigo'),
            'una política de una fuente la mueve');

-- Lo que no es del armazón no la mueve: una marca que ningún menú nombra,
-- el stock de un producto, una venta, ni el sitio de otra tienda.
set local session_replication_role = replica;
update public.product_brands set name = 'Marca suelta renombrada'
 where id = 'e7a40000-0000-4000-8000-000000000302';
update public.products
   set inventory_qty = 1, stock_quantity = 1, price = 499000
 where id = 'e7a40000-0000-4000-8000-000000000101';
update public.website_settings set value = 'Otra tienda renombrada'
 where tenant_id = 'e7a40000-0000-4000-8000-000000000002'
   and key = 'store_name';
reset session_replication_role;
select is(
  public.get_public_storefront_shell_stamp_v1(
    'e7a40000-0000-4000-8000-000000000001'),
  (select stamp from stamps where moment = 'politica'),
  'ni una marca sin menú, ni el stock, ni el sitio de otra tienda la mueven');
select isnt(
  public.get_public_storefront_shell_stamp_v1(
    'e7a40000-0000-4000-8000-000000000002'),
  (select stamp from stamps where moment = 'otra'),
  'y la otra tienda ve su propio cambio');

-- Quien guardó la estampa de antes recibe el armazón nuevo con la nueva.
set local role anon;
select is(
  public.get_public_storefront_shell_if_changed_v1(
    'e7a40000-0000-4000-8000-000000000001',
    (select stamp from stamps where moment = 'inicio')),
  jsonb_build_object(
    'stamp', (select stamp from stamps where moment = 'politica'),
    'shell', public.get_public_storefront_shell_v1(
               'e7a40000-0000-4000-8000-000000000001')),
  'con la estampa de antes viaja el armazón nuevo y su estampa');
select is(
  (select array_agg(item ->> 'label' order by item ->> 'label')
     from jsonb_array_elements(
       public.get_public_storefront_shell_if_changed_v1(
         'e7a40000-0000-4000-8000-000000000001',
         (select stamp from stamps where moment = 'inicio')) #> '{shell,navigation}'
     ) item),
  array['Catálogo', 'Marca', 'Oculto'],
  'y trae los menús como quedaron');
reset role;

-- Con la estampa vigente el armazón ni se arma. Al final, porque cambia la
-- función: el armazón pasa a ser una que revienta si alguien la llama (y su
-- nueva versión mueve la estampa, que se toma después).
create or replace function public.get_public_storefront_shell_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
stable
set search_path = public, pg_temp
as $$
begin
  raise exception 'el armazón se armó';
end;
$$;
insert into stamps values ('sin_armar', public.get_public_storefront_shell_stamp_v1(
  'e7a40000-0000-4000-8000-000000000001'));
select isnt((select stamp from stamps where moment = 'sin_armar'),
            (select stamp from stamps where moment = 'politica'),
            'reemplazar la función del armazón mueve la estampa');
set local role anon;
select lives_ok(
  $$ select public.get_public_storefront_shell_if_changed_v1(
       'e7a40000-0000-4000-8000-000000000001',
       (select stamp from stamps where moment = 'sin_armar')) $$,
  'con la estampa vigente el armazón no se arma');
select throws_ok(
  $$ select public.get_public_storefront_shell_if_changed_v1(
       'e7a40000-0000-4000-8000-000000000001', 'estampa-vieja') $$,
  'P0001', 'el armazón se armó',
  'con una estampa vieja sí se arma');
reset role;

select * from finish();
rollback;
