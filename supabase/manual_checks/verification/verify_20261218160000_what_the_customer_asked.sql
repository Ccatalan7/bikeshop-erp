-- Verifica 20261218160000_what_the_customer_asked.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Lee el pedido en asuntos: pieza, lado y qué se pide.
select 1 / ((select string_agg(a.kind || ' ' || a.key || case when a.side <> 'none' then '@' || a.side else '' end,
                               ' | ' order by a.ord)
               from public.job_request_asks_internal('CAMBIO DE CAMARA TRASERA') a)
            = 'change tube:tubes@rear')::integer as camara_trasera;

select 1 / ((select string_agg(a.kind || ' ' || a.key || case when a.side <> 'none' then '@' || a.side else '' end,
                               ' | ' order by a.ord)
               from public.job_request_asks_internal(
                      'REVISIÓN DE MAZA TRASERA POR JUEGO REVISIÓN DE FRENO DELANTERO. DIAGNÓSTICO COMPLETO') a)
            = 'review bearing:hubs@rear | review brake:brakes@front | full full')::integer as dos_revisiones_y_diagnostico;

select 1 / ((select string_agg(a.kind || ' ' || a.key, ' | ' order by a.ord)
               from public.job_request_asks_internal('CAMBIO DE PATA DE CAMBIO') a)
            = 'change derailleur:shifting')::integer as pata_de_cambio;

select 1 / ((select string_agg(a.kind || ' ' || a.key || case when a.side <> 'none' then '@' || a.side else '' end,
                               ' | ' order by a.ord)
               from public.job_request_asks_internal('Freno delantero con cambio de piola') a)
            = 'review brake:brakes@front | change brake_cables:brakes@front')::integer as piola_del_freno;

select 1 / (not exists (select 1 from public.job_request_asks_internal('guardar bici para retirar mañana')))::integer
       as sin_pieza_nada;

-- Es interna: ninguna sesión la llama.
select 1 / (not has_function_privilege('authenticated', 'public.job_request_asks_internal(text)', 'execute')
            and not has_function_privilege('anon', 'public.job_request_asks_internal(text)', 'execute'))::integer
       as interna;
