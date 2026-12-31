-- Sólo lectura, después de 20261231850000. Cada fila divide por cero si no es así.
select 1 / (case when position('read_through' in p.prosrc) > 0 and position('c_quiet' in p.prosrc) > 0 then 1 else 0 end) as el_aviso_dice_que_cambio
  from pg_proc p where p.oid = 'public.broadcast_messaging_change()'::regprocedure;
select 1 / (case when count(*) = 0 then 1 else 0 end) as nadie_llama_al_aviso
  from unnest(array['anon', 'authenticated', 'service_role']) r
 where has_function_privilege(r, 'public.broadcast_messaging_change()', 'execute');
select 1 / (case when has_function_privilege('authenticated', 'public.inbox_changes_v1(uuid[], text)', 'execute')
                  and not has_function_privilege('anon', 'public.inbox_changes_v1(uuid[], text)', 'execute')
                  and not p.prosecdef then 1 else 0 end) as la_pregunta_es_de_quien_entro
  from pg_proc p where p.oid = 'public.inbox_changes_v1(uuid[], text)'::regprocedure;
-- Sin sesión no contesta ningún chat.
select 1 / (case when public.inbox_changes_v1(array(select id from public.conversations limit 5))
                      = '{"conversations": [], "unread": [], "latest": []}'::jsonb then 1 else 0 end) as sin_sesion_no_hay_nada;
