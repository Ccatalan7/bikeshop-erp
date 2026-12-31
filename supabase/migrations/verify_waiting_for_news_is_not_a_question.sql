-- Sólo lectura: 20261231540000 quedó puesta y la función sigue cerrada para la app.
select 1/(case when public.agent_today_asks_internal('dale, espero sus novedades') = 0.6 and public.agent_today_asks_internal('Quedo atenta a novedades') = 0.6 then 1 else 0 end) as esperar_no_pregunta;
select 1/(case when public.agent_today_asks_internal('Todavía espero novedades') = 1 and public.agent_today_asks_internal('¿Hay novedades?') = 1
               and public.agent_today_asks_internal('Espero sus novedades, y cuánto sale la cadena') = 1
               and public.agent_today_asks_internal('Muchas gracias') = 0 then 1 else 0 end) as lo_demas_igual;
select 1/(case when not exists (select 1 from unnest(array['anon', 'authenticated']) r
                where has_function_privilege(r, 'public.agent_today_asks_internal(text)', 'execute')) then 1 else 0 end) as sigue_cerrada;
