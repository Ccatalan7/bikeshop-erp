begin;
select no_plan();

-- Un plural encuentra su singular (20261220122000). La regla es una sola,
-- la de la tienda, y toda búsqueda por palabras la usa. Todo inventado.

create temp table dichas (palabra text, nombre text, esta boolean) on commit drop;
insert into dichas values
  ('luces', 'luz trasera usb', true), ('luces', 'juego de luces', true), ('luces', 'manubrio lucky', false),
  ('luz', 'juego de luces', true), ('luz', 'luz delantera', true),
  ('motores', 'motor integrado', true), ('ejes', 'eje trasero qr', true), ('aros', 'aro 29', true),
  ('pedales', 'pedal mtb', true), ('pedales', 'pedales de aluminio', true), ('pedales', 'pedalier bsa', false),
  ('sillines', 'sillin urbano', true), ('cables', 'cable de freno', true), ('puentes', 'puente', true),
  ('topes', 'tope de goma', true), ('topes', 'bolso topeak', false), ('postes', 'adaptador post mount', false),
  ('cadenas', 'cadena 9v', true), ('cadenas', 'guardacadenas', true), ('ds01s', 'pastilla ds01', true), ('ds01s', 'pastilla ds01s', true),
  ('delanteros', 'luz delantera', true), ('tres', 'trek marlin', false), ('tres', 'volante tres platos', true),
  ('gris', 'grips lock-on', false), ('gris', 'casco gris', true), ('hidraulico', 'freno hidraulico', true),
  ('27.5', 'camara 27.5 auto', true), ('27.5', 'camara 27x5', false), ('29', 'camara 29', true);
select is((select string_agg(palabra || ' en «' || nombre || '»', ', ') from dichas
            where (nombre ~ public.search_word_pattern_internal(palabra)) is distinct from esta), null,
  'cada palabra encuentra lo suyo y nada más');

-- La tienda busca por el comienzo de la palabra con las mismas formas.
select is((select string_agg(w || ' → ' || n, ', ') from (values ('topes', 'tope', true), ('topes', 'top', false), ('postes', 'post', false),
    ('ejes', 'eje', true), ('tres', 'trek', false), ('patches', 'patch', true), ('valves', 'valvula', true), ('luces', 'luz', true)) v(w, n, esta)
    where coalesce(n ~ ('^(' || public.catalog_search_alt_v1(w) || ')'), false) is distinct from esta), null,
  'la regla de la tienda corta bien el plural');

-- Nadie corta el plural a mano.
select is((select string_agg(p.proname, ', ' order by p.proname) from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.prosrc ~ $q$regexp_replace\((w|word|token), '(e\?)?s\$', ''\)$q$), null,
  'toda búsqueda por palabras usa search_word_pattern_internal');
select is((select string_agg(r, ', ') from unnest(array['anon', 'authenticated', 'service_role']) r
            where has_function_privilege(r, 'public.search_word_pattern_internal(text)', 'execute')), null, 'la regla es interna');

-- Lo comprado responde a la tarea aunque una lo diga en plural y el otro no.
select is(public.agent_open_words_internal('Comprar pedales'), '{pedales}'::text[], 'la palabra queda como se dijo');
select ok('pedal aluminio' ~ ('(^|[^a-z0-9])' || public.search_word_pattern_internal('pedales')), 'y se busca con la regla');

select * from finish();
rollback;
