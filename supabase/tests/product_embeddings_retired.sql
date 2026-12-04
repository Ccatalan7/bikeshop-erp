begin;

select plan(5);

-- Las huellas de búsqueda por parecido (embeddings de Gemini) se retiraron el
-- 2026-12-04 (20261204230000): pesaban 15,7 de los 21,7 MB de la lista de
-- productos y sin Gemini no sirven. La vista que las listaba se rehízo sin
-- ellas, con el mismo modo y los mismos permisos.

select hasnt_column('public', 'products', 'embedding',
  'la tabla de productos ya no tiene huellas');
select has_view('public', 'products_with_sets', 'la vista de productos con juegos sigue');
select lives_ok($$select * from public.products_with_sets limit 0$$,
  'la vista se puede leer');
select hasnt_column('public', 'products_with_sets', 'embedding',
  'la vista ya no lista la huella');
select ok(not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'match_products_semantic'),
  'la búsqueda por parecido ya no existe');

select * from finish();
rollback;
