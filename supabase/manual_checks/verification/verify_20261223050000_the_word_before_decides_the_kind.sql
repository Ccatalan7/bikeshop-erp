-- 20261223050000: falla si la lista de «#» y el mensaje dejan de leer la palabra de
-- antes con la misma función, o si cambió quién las puede usar.
select 1 / (count(*) = 2)::integer as afirma_un_solo_criterio
  from pg_proc
 where pronamespace = 'public'::regnamespace
   and proname in ('assistant_reference_search_v1', 'assistant_turn_references_v1')
   and prosecdef and prosrc like '%assistant_reference_noun_kind_internal_v1%';

select 1 / bool_and(public.assistant_reference_noun_kind_internal_v1(said) is not distinct from kind)::integer
       as afirma_lo_que_entiende
  from (values ('mira la factura ', 'salesInvoice'), ('la Cotización n° ', 'customerQuote'),
    ('y el pedido', 'onlineOrder'), ('revisa el ', null), ('', null), (null, null)) t(said, kind);

select 1 / (
  has_function_privilege('authenticated',
    'public.assistant_reference_search_v1(text,jsonb,integer,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_reference_search_v1(text,jsonb,integer,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.assistant_reference_noun_kind_internal_v1(text)', 'EXECUTE')
  and to_regprocedure('public.assistant_reference_search_v1(text,jsonb,integer)') is null
)::integer as afirma_quien_la_usa;
