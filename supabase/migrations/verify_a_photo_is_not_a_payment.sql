-- Verificación de 20261231042000: cada línea divide por cero si no es cierta.
select 1/(case when (select bool_and(position(patched.mark in pg_get_functiondef(patched.name::regprocedure)) > 0) from (values
  ('public.supplier_quotes_rows_internal(uuid, uuid)', 'supplier_quotes_live_internal'),
  ('public.agent_today_orders_internal(uuid, uuid, timestamptz)', 'order_note'),
  ('public.supplier_transfer_sheet_v1(text)', 'v_proof'),
  ('public.supplier_transfer_note_v1(text, text, numeric, date, text, uuid[], uuid, boolean)', 'proof_message_id'),
  ('public.supplier_advance_json_internal(public.supplier_advances)', 'proof_message_id'),
  ('public.agent_today_line_internal(text, jsonb, timestamptz, text)', 'order_note'),
  ('public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)', 'order_note')) patched(name, mark)) then 1 else 0 end) as todo_quedo_enlazado;
select 1/(case when (select count(*) from unnest(array['public.supplier_proof_internal(uuid, uuid, timestamptz, text)', 'public.supplier_quotes_live_internal(uuid, uuid)']) inside(name)
  where has_function_privilege('authenticated', inside.name, 'execute') or has_function_privilege('anon', inside.name, 'execute')) = 0 then 1 else 0 end) as lo_de_adentro_no_se_llama;
-- Ya nadie mira una imagen por su cuenta en lo que se le paga a un proveedor.
select 1/(case when position('proof.type in' in pg_get_functiondef('public.agent_today_orders_internal(uuid, uuid, timestamptz)'::regprocedure)) = 0
                and position('proof.type in' in pg_get_functiondef('public.supplier_quotes_rows_internal(uuid, uuid)'::regprocedure)) = 0 then 1 else 0 end) as una_sola_regla;
select 1/(case when (select count(*) from public.tenants tenant cross join lateral public.agent_today_orders_internal(tenant.id, null, now())) >= 0 then 1 else 0 end) as hoy_responde;
select 1/(case when (select bool_and(jsonb_typeof(public.supplier_quotes_rows_internal(tenant.id, null)) = 'array') from public.tenants tenant) then 1 else 0 end) as las_cotizaciones_responden;
