-- Comprobación de 20261231232000: cada línea se divide por cero si no se cumple.
select 1 / (case when position('"already": true' in pg_get_functiondef('public.transfer_receipt_note_v1(text, jsonb, jsonb)'::regprocedure)) > 0
                  and position('v_receipt.detail ? ''used''' in pg_get_functiondef('public.transfer_receipt_undo_v1(uuid)'::regprocedure)) > 0 then 1 else 0 end) as recuerda_que_ya_estaba;
select 1 / (case when has_function_privilege('authenticated', 'public.transfer_receipt_note_v1(text, jsonb, jsonb)', 'execute')
                  and has_function_privilege('authenticated', 'public.transfer_receipt_undo_v1(uuid)', 'execute')
                  and not has_function_privilege('anon', 'public.transfer_receipt_note_v1(text, jsonb, jsonb)', 'execute')
                  and not has_function_privilege('anon', 'public.transfer_receipt_undo_v1(uuid)', 'execute') then 1 else 0 end) as quien_puede;
