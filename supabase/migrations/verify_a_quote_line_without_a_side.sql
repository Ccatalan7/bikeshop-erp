-- Comprobación de 20261231220000: cada línea se divide por cero si no se cumple.
select 1 / (case when position('coalesce(v_line.side, ''none''), (v_line.item->>''quantity'')' in pg_get_functiondef('public.today_claude_quote_add_v1(uuid, integer[])'::regprocedure)) > 0 then 1 else 0 end) as sin_lado_se_escribe_none;
select 1 / (case when position('RETIRO_SIN_SERVICIO' in pg_get_functiondef('public.today_claude_quote_refusal_internal(uuid, uuid, text)'::regprocedure)) > 0 then 1 else 0 end) as lo_cancelado_no_se_presupuesta;
select 1 / (case when has_function_privilege('authenticated', 'public.today_claude_quote_add_v1(uuid, integer[])', 'execute')
                  and not has_function_privilege('anon', 'public.today_claude_quote_add_v1(uuid, integer[])', 'execute') then 1 else 0 end) as la_llama_sólo_quien_tiene_cuenta;
