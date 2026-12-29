-- 20261231008000 · Los puntos corregidos de «Hoy». Sólo lectura: divide por cero si algo falta.
select 1 / (case when (public.agent_today_points_internal('x', 'bill_due', 'first', 3, '{"bill": {"kind": "vat", "on": "2026-12-12"}}', '2026-12-16 18:00+00',
                        '{"zone": "America/Santiago", "day": "2026-12-16", "shown": {}}')->>'score')::integer = 45 then 1 else 0 end) as iva_atrasado;
select 1 / (case when (public.agent_today_points_internal('x', 'chat_reply', 'first', 3, '{"chat": {"at": "2026-12-12 15:00+00", "text": "¿cuánto sale?", "promised": true}}', '2026-12-16 18:00+00',
                        '{"zone": "America/Santiago", "day": "2026-12-16", "shown": {}}')->>'score')::integer >= 60 then 1 else 0 end) as lo_prometido;
select 1 / (case when pg_get_functiondef('public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)'::regprocedure) like '%least(4, 1.9 * log(v_money / 1000))%'
                  and pg_get_functiondef('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)'::regprocedure) like '%v_far and weighed.is_bench then 0.5%' then 1 else 0 end) as plata_desempata_y_lejos;
