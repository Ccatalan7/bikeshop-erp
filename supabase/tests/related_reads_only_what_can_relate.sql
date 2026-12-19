-- R-132 (20261219041000): los relacionados leen sólo lo que puede estar relacionado con el
-- producto de la página: su categoría, su tipo de pieza o un tipo que el taller vende junto. El
-- resto se puntuaba entero y se botaba: 501 productos por visita para 18. Aquí, los casos en que
-- lo que se busca primero podría dejar fuera a alguien: sin documento, sin categoría, con varias
-- piezas a la vez, un producto de la página que la tienda no muestra y otro taller.
-- El cuerpo viejo contra el vivo está en related_and_fits_read_what_they_need.sql.
-- Datos sintéticos, con rollback.
begin;
select plan(10);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('13214100-0000-4000-8000-000000000001', 'Relacionados que se leen', 'r132c@example.invalid', 'America/Santiago', true),
  ('13214100-0000-4000-8000-000000000002', 'Otro taller', 'r132d@example.invalid', 'America/Santiago', true);

insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website, sort_order) values
  ('13214100-0000-4000-8000-000000000101', '13214100-0000-4000-8000-000000000001', 'Cadenas', 'Cadenas', null, 0, true, true, 1),
  ('13214100-0000-4000-8000-000000000102', '13214100-0000-4000-8000-000000000001', 'Varios', 'Varios', null, 0, true, true, 2),
  ('13214100-0000-4000-8000-000000000103', '13214100-0000-4000-8000-000000000001', 'Cascos', 'Cascos', null, 0, true, true, 3);

insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, category_id
) values
  -- El de la página: una cadena.
  ('13214100-0000-4000-8000-000000000011', '13214100-0000-4000-8000-000000000001', 'Cadena 8 velocidades', 'R141-11',
   10000, 4000, 19, 'product', false, true, 3, 3, true, true, true, '13214100-0000-4000-8000-000000000101'),
  -- La misma pieza en otra categoría: entra por su tipo.
  ('13214100-0000-4000-8000-000000000012', '13214100-0000-4000-8000-000000000001', 'Cadena reforzada', 'R141-12',
   11000, 4400, 19, 'product', false, true, 3, 3, true, true, true, '13214100-0000-4000-8000-000000000102'),
  -- Un kit con dos piezas a la vez, sin categoría: entra por una de ellas.
  ('13214100-0000-4000-8000-000000000013', '13214100-0000-4000-8000-000000000001', 'Kit de piñón y cadena', 'R141-13',
   12000, 4800, 19, 'product', false, true, 3, 3, true, true, true, null),
  -- Lo que el taller vende con una cadena: entra por el vínculo.
  ('13214100-0000-4000-8000-000000000014', '13214100-0000-4000-8000-000000000001', 'Piñón 8 velocidades', 'R141-14',
   9000, 3600, 19, 'product', false, true, 3, 3, true, true, true, '13214100-0000-4000-8000-000000000102'),
  -- Sin documento del buscador, en la misma categoría: entra por la categoría.
  ('13214100-0000-4000-8000-000000000015', '13214100-0000-4000-8000-000000000001', 'Cadena 8 velocidades sin documento', 'R141-15',
   9500, 3800, 19, 'product', false, true, 3, 3, true, true, true, '13214100-0000-4000-8000-000000000101'),
  -- Nada en común: no se lee ni sale.
  ('13214100-0000-4000-8000-000000000016', '13214100-0000-4000-8000-000000000001', 'Casco urbano', 'R141-16',
   30000, 12000, 19, 'product', false, true, 3, 3, true, true, true, '13214100-0000-4000-8000-000000000103'),
  -- Sin documento y sin categoría: no hay cómo relacionarlo.
  ('13214100-0000-4000-8000-000000000017', '13214100-0000-4000-8000-000000000001', 'Cadena sin nada escrito', 'R141-17',
   10500, 4200, 19, 'product', false, true, 3, 3, true, true, true, null),
  -- Una cadena que la tienda dejó de mostrar: también es página (410 con parecidos).
  ('13214100-0000-4000-8000-000000000018', '13214100-0000-4000-8000-000000000001', 'Cadena retirada', 'R141-18',
   10000, 4000, 19, 'product', false, true, 0, 0, true, false, false, '13214100-0000-4000-8000-000000000101'),
  -- La cadena del otro taller.
  ('13214100-0000-4000-8000-000000000021', '13214100-0000-4000-8000-000000000002', 'Cadena del otro taller', 'R141-21',
   10000, 4000, 19, 'product', false, true, 3, 3, true, true, true, null);

insert into public.catalog_search_documents (
  tenant_id, product_id, version, source_md5, name_n, own_parts, measures, related_is_kids
) values
  ('13214100-0000-4000-8000-000000000001', '13214100-0000-4000-8000-000000000011', 1, 'r141', 'cadena 8 velocidades', array['cadena'], '{}', false),
  ('13214100-0000-4000-8000-000000000001', '13214100-0000-4000-8000-000000000012', 1, 'r141', 'cadena reforzada', array['cadena'], '{}', false),
  ('13214100-0000-4000-8000-000000000001', '13214100-0000-4000-8000-000000000013', 1, 'r141', 'kit de pinon y cadena', array['pinon', 'cadena'], '{}', false),
  ('13214100-0000-4000-8000-000000000001', '13214100-0000-4000-8000-000000000014', 1, 'r141', 'pinon 8 velocidades', array['pinon'], '{}', false),
  ('13214100-0000-4000-8000-000000000001', '13214100-0000-4000-8000-000000000016', 1, 'r141', 'casco urbano', array['casco'], '{}', false),
  ('13214100-0000-4000-8000-000000000002', '13214100-0000-4000-8000-000000000021', 1, 'r141', 'cadena del otro taller', array['cadena'], '{}', false);

insert into public.catalog_part_affinity (tenant_id, part, other_part, together, part_tickets, strength, lift, source, workshop) values
  ('13214100-0000-4000-8000-000000000001', 'cadena', 'pinon', 40, 100, 0.4, 5, 'ventas', true);

set local session_replication_role = origin;

create function pg_temp.kind_of(p_page text, p_other text) returns text language sql as $$
  select related.kind
    from public.get_public_related_v2(
           '13214100-0000-4000-8000-000000000001',
           ('13214100-0000-4000-8000-0000000000' || p_page)::uuid, 24) related
   where related.product_id = ('13214100-0000-4000-8000-0000000000' || p_other)::uuid
$$;

select is(pg_temp.kind_of('11', '12'), 'alternativa', 'la misma pieza en otra categoría entra');
select is(pg_temp.kind_of('11', '13'), 'alternativa', 'un kit sin categoría entra por una de sus dos piezas');
select is(pg_temp.kind_of('11', '14'), 'complemento', 'lo que el taller vende junto entra por el vínculo');
select is(pg_temp.kind_of('11', '15'), 'categoria', 'sin documento del buscador entra por la categoría');
select is(pg_temp.kind_of('11', '16'), null, 'lo que no tiene nada en común no sale');
select is(pg_temp.kind_of('11', '17'), null, 'sin documento ni categoría no hay cómo relacionarlo');
select is(pg_temp.kind_of('11', '21'), null, 'lo de otro taller nunca sale');
select is(pg_temp.kind_of('18', '15'), 'categoria', 'un producto que la tienda dejó de mostrar también tiene parecidos');
select is(
  (select count(*)::integer from public.get_public_related_v2(
     '13214100-0000-4000-8000-000000000001', '13214100-0000-4000-8000-000000000017', 24)),
  0, 'sin categoría ni piezas la página no tiene relacionados, y no falla');

-- Lo que se quería: lo que no puede relacionarse no se lee. El dueño de cada nombre es la
-- marca; aquí ninguno tiene, así que se cuentan los ofrecidos que llegan a puntuarse.
select ok(
  (select position('join products on products.id = wanted.id' in prosrc) > position('wanted as materialized' in prosrc)
     from pg_proc where oid = 'public.get_public_related_v2(uuid,uuid,integer)'::regprocedure),
  'los candidatos salen de lo que puede relacionarse, no de todo lo ofrecido');

select * from finish();
rollback;
