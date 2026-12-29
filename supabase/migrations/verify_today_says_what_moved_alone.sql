-- Comprobación de 20261231120500: cada línea se divide por cero si no se cumple.
select 1 / (case when not has_function_privilege('authenticated', 'public.claude_did_internal(uuid, timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.claude_did_internal(uuid, timestamptz)', 'execute') then 1 else 0 end) as por_dentro;
select 1 / (case when pg_get_functiondef('public.agent_today_v1()'::regprocedure) ~ 'claude_did_internal' then 1 else 0 end) as hoy_la_lee;
select 1 / (select case when bool_and(did.item ? 'title' and did.item ? 'undo_id') is not false then 1 else 0 end
              from public.tenants t cross join lateral public.claude_did_internal(t.id, now() - interval '30 days') did) as cada_una_dice_de_quien;
