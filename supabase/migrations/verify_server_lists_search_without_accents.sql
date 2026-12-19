-- Read-back for 20261219110000_server_lists_search_without_accents.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.

select 1 / (count(*) = 3)::integer as three_lists_have_search_text
from pg_proc
where oid in (
    'public.search_text(public.products)'::regprocedure,
    'public.search_text(public.customers)'::regprocedure,
    'public.search_text(public.app_files)'::regprocedure)
  and not prosecdef
  and proconfig is null
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute');

select 1 / (public.search_text_fold('ÁRBOL Ñandú Müller') = 'arbol nandu muller')::integer as folds_accents;

-- Con los datos reales: todo producto con «piñón», «puño» o «hidráulico» en el nombre se encuentra
-- escrito sin tilde, y los hay.
select 1 / (count(*) > 0 and bool_and(product.search_text ~ case
         when product.name ~* 'piñ[oó]n' then 'pinon'
         when product.name ~* 'puño' then 'puno'
         else 'hidraulico' end))::integer as every_accented_product_is_found
from public.products product
where product.is_active
  and product.name ~* 'piñ[oó]n|puño|hidráulico';
