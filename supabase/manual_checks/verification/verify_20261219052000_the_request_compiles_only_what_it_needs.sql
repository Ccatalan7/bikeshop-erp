-- Verifica 20261219052000_the_request_compiles_only_what_it_needs.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (position('v_piece like any (p.roots)' in p.prosrc) > 0 and p.provolatile = 'i'
            and not has_function_privilege('anon', p.oid, 'execute')
            and not has_function_privilege('authenticated', p.oid, 'execute'))::integer as preselecciona
  from pg_proc p where p.oid = 'public.job_request_asks_internal(text)'::regprocedure;

select 1 / ((select string_agg(concat_ws(':', a.key, a.part, a.side, a.kind), ' ' order by a.ord)
               from public.job_request_asks_internal('Cambio de cámara trasera, revisión de frenos; suena el motor') a)
            = 'tube:tubes:tubes:rear:change brake:brakes:brakes:both:review bearing:bottom_bracket:bottom_bracket:none:review')::integer as entiende_un_pedido;
