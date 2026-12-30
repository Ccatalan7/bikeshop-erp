-- 20261231026000 · El comprobante de una transferencia deja el pago anotado. Sólo lectura: divide por cero si algo falta.
-- Parte apagado: sin la fila `transfer_receipt_mode` = `on` no existe para nadie.
select 1 / (case when not public.transfer_receipt_on_internal(gen_random_uuid())
                  and not exists (select 1 from public.tenants t where public.transfer_receipt_on_internal(t.id) is distinct from exists (
                        select 1 from public.company_settings s where s.tenant_id = t.id and s.key = 'transfer_receipt_mode' and lower(btrim(s.value)) = 'on')) then 1 else 0 end) as el_interruptor;
-- La cuenta de las transferencias de cada taller es la del banco que se concilia.
select 1 / (case when not exists (select 1 from public.tenants t cross join lateral (select public.transfer_method_internal(t.id) as m) x
                                   where t.is_active and (x.m).id is not null and ((x.m).tenant_id <> t.id or (x.m).code <> 'transfer' or (x.m).account_id is null)) then 1 else 0 end) as la_cuenta;
-- Nadie lee la tabla directo: trae a quién se le paga un sueldo. Y no tiene dónde guardar un RUT ni un número de cuenta.
select 1 / (case when (select c.relrowsecurity from pg_class c where c.oid = 'public.transfer_receipts'::regclass)
                  and not exists (select 1 from unnest(array['anon', 'authenticated']) r cross join unnest(array['select', 'insert', 'update', 'delete']) p
                                   where has_table_privilege(r, 'public.transfer_receipts', p))
                  and not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'transfer_receipts' and column_name ~ '(rut|account|cuenta|bank)')
                  and (select count(*) from pg_index i where i.indrelid = 'public.transfer_receipts'::regclass and i.indisunique) = 4 then 1 else 0 end) as la_tabla;
select 1 / (case when (select string_agg(f || ' ' || r, ', ' order by f, r)
                         from unnest(array['transfer_receipt_note_v1(text, jsonb, jsonb)', 'transfer_receipt_open_v1()', 'transfer_receipt_proof_v1(uuid, uuid)',
                                           'transfer_receipt_sheet_v1(numeric, date, text, text)', 'transfer_receipt_undo_v1(uuid)']) f
                         cross join unnest(array['anon', 'authenticated']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
                      = 'transfer_receipt_note_v1(text, jsonb, jsonb) authenticated, transfer_receipt_open_v1() authenticated, transfer_receipt_proof_v1(uuid, uuid) authenticated, '
                        || 'transfer_receipt_sheet_v1(numeric, date, text, text) authenticated, transfer_receipt_undo_v1(uuid) authenticated'
                  and not exists (select 1 from pg_proc p cross join unnest(array['anon', 'authenticated']) r where p.pronamespace = 'public'::regnamespace
                                     and (p.proname like 'transfer\_receipt%internal' or p.proname in ('transfer_method_internal', 'post_paid_expense_internal'))
                                     and has_function_privilege(r, p.oid, 'execute')) then 1 else 0 end) as quien_entra;
-- El gasto en efectivo sigue por su comando, que ahora comparte el camino; el banco agrega el nombre del comprobante; el respaldo conoce la tabla.
select 1 / (case when (select p.prosrc from pg_proc p where p.proname = 'post_cash_expense_internal' and p.pronamespace = 'public'::regnamespace) like '%post_paid_expense_internal(v_method%'
                  and (select p.prosrc from pg_proc p where p.proname = 'bank_candidates_internal' and p.pronamespace = 'public'::regnamespace) like '%transfer_receipt_names_internal(%'
                  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%''transfer_receipts''%'
                  and public.transfer_receipt_names_internal(gen_random_uuid(), 'expense', gen_random_uuid(), '{"counterparty_names": ["Uno"]}') = '{"counterparty_names": ["Uno"]}'::jsonb
                  then 1 else 0 end) as lo_que_ya_estaba;
-- Usa lo que deja 20261231126000.
select 1 / (case when to_regprocedure('public.wages_paid_v1(text, uuid, bigint, jsonb)') is not null and to_regprocedure('public.wages_unpaid_v1(text)') is not null
                  and to_regprocedure('public.wages_people_internal(uuid, uuid)') is not null then 1 else 0 end) as los_sueldos;
