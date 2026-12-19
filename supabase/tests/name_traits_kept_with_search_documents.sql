-- R-132 (20261218230000): el documento del buscador guarda lo que los relacionados leen
-- del nombre (talla, ancho de cadena, niño), con las mismas funciones y entradas.
-- Datos sintéticos, con rollback.
begin;
select plan(6);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('13213200-0000-4000-8000-000000000001', 'Rasgos R-132', 'r132@example.invalid', 'America/Santiago');
-- Sembrar un taller dejaba fijado el usuario de la sesión antes de 20261207235000 (R-30).
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.products (id, tenant_id, name, sku, price, is_active, is_published, show_on_website) values
  ('13213200-0000-4000-8000-000000000011', '13213200-0000-4000-8000-000000000001',
   'Neumático infantil 20 x 1.95', 'R132-11', 9990, true, true, true),
  ('13213200-0000-4000-8000-000000000012', '13213200-0000-4000-8000-000000000001',
   'Cadena KMC 1/2 x 1/8 single speed', 'R132-12', 7990, true, true, true);

select public.catalog_search_documents_build_internal_v1(
  '13213200-0000-4000-8000-000000000001',
  array['13213200-0000-4000-8000-000000000011', '13213200-0000-4000-8000-000000000012']::uuid[]);

select is(
  (select row(related_size_label, related_chain_width, related_is_kids)::text
     from public.catalog_search_documents
    where product_id = '13213200-0000-4000-8000-000000000011'),
  row('20'::text, null::text, true)::text,
  'a kids tyre keeps its size and that it is for kids'
);
select is(
  (select row(related_size_label, related_chain_width, related_is_kids)::text
     from public.catalog_search_documents
    where product_id = '13213200-0000-4000-8000-000000000012'),
  row(null::text, '1/8'::text, false)::text,
  'a 1/8 chain keeps its width, and a missing size stays missing'
);
select ok(
  not exists (
    select 1
      from public.catalog_search_documents document
      join public.products product on product.id = document.product_id
     where document.tenant_id = '13213200-0000-4000-8000-000000000001'
       and (document.related_size_label is distinct from public.catalog_related_size_label_internal_v1(product.name)
            or document.related_chain_width is distinct from public.catalog_related_chain_width_internal_v1(product.name)
            or document.related_is_kids is distinct from public.catalog_related_is_kids_internal_v1(
                 coalesce(nullif(document.name_n, ''), lower(product.name))))),
  'what is kept is exactly what the reading works out today'
);

-- Un nombre nuevo deja sus rasgos al rearmar el documento.
update public.products set name = 'Neumático 29 x 2.25'
 where id = '13213200-0000-4000-8000-000000000011';
select public.catalog_search_documents_build_internal_v1(
  '13213200-0000-4000-8000-000000000001',
  array['13213200-0000-4000-8000-000000000011']::uuid[]);
select is(
  (select row(related_size_label, related_is_kids)::text
     from public.catalog_search_documents
    where product_id = '13213200-0000-4000-8000-000000000011'),
  row('29'::text, false)::text,
  'a new name brings its own traits when the document is rebuilt'
);

select ok(
  (select related_is_kids is not null from public.catalog_search_documents
    where product_id = '13213200-0000-4000-8000-000000000012'),
  'the kids mark is never empty once worked out: it says the three are there'
);
select col_type_is('public', 'catalog_search_documents', 'related_is_kids', 'boolean',
  'the mark is a boolean');

select * from finish();
rollback;
