-- Verifica 20261218110000_buying_is_for_who_buys.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- «Comprar» va al taller: el cuerpo vigente ya no lo manda sólo a quien manda.
select 1 / (pg_get_functiondef('public.agent_today_stock_internal(uuid,uuid,timestamptz)'::regprocedure)
              like $l$%'shop', case when exists (select 1 from wanted w where w.gone) then 2 else 4 end%$l$
            and pg_get_functiondef('public.agent_today_stock_internal(uuid,uuid,timestamptz)'::regprocedure)
              not like $l$%'owner', case when exists (select 1 from wanted w where w.gone)%$l$)::integer
       as buying_goes_to_the_shop;

-- Sigue cerrada para quien llama desde afuera.
select 1 / (not has_function_privilege('authenticated', 'public.agent_today_stock_internal(uuid,uuid,timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.agent_today_stock_internal(uuid,uuid,timestamptz)', 'execute'))::integer
       as internal_closed;
