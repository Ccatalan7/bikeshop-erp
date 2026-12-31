begin;
select no_plan();

-- El estado de cada correo se guarda con las escrituras que lo cambian
-- (20261209234100).
--
-- Lo fuerte: cada registro que el estado lee (un pago, un pedido web, un
-- cliente, una factura, una compra, un gasto, un proveedor, una cartola, una
-- casilla, otro correo del hilo) anota como viejo lo que cambia; mientras
-- está anotado las listas lo calculan en el momento, y una vuelta del
-- trabajador lo deja guardado. En cada vuelta la revisión del trabajador
-- recalcula todo y no encuentra ninguna diferencia («drift» 0): no hubo un
-- cambio que nadie anotara.
--
-- Las filas se siembran con los disparadores dormidos (`replica`) y sin
-- llaves foráneas; sólo se despiertan los avisos de esta migración (`enable
-- always`). Nombres, direcciones, folios y montos son inventados.

set local timezone = 'UTC';
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5f760000-0000-4000-8000-000000000001', 'Taller Correo Guardado', 'guardado@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5f760000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'caja-guardado@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5f760000-0000-4000-8000-000000000091', '5f760000-0000-4000-8000-000000000001', 'admin', '{}', true);

set local session_replication_role = replica;
delete from public.work_wakeups;
delete from public.work_runs;

insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('5f760000-0000-4000-8000-000000000011', '5f760000-0000-4000-8000-000000000001', 'Camila Prueba', '+56 9 0000 0011', true),
  ('5f760000-0000-4000-8000-000000000012', '5f760000-0000-4000-8000-000000000001', 'Nadie Inventado', '+56 9 0000 0012', true),
  ('5f760000-0000-4000-8000-000000000013', '5f760000-0000-4000-8000-000000000001', 'Otra Persona', '+56 9 0000 0013', true);
insert into public.suppliers (id, tenant_id, name, email, rut, is_active) values
  ('5f760000-0000-4000-8000-000000000021', '5f760000-0000-4000-8000-000000000001',
   'Repuestos Guardados', 'ventas@repuestos-guardados.example', '76.000.001-1', true);
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, created_at) values
  ('5f760000-0000-4000-8000-000000000041', '5f760000-0000-4000-8000-000000000001',
   '5f760000-0000-4000-8000-000000000021', '52947', 204811, 'paid', now() - interval '12 hours');
insert into public.payment_methods (id, tenant_id, code, name, is_active, account_id) values
  ('5f760000-0000-4000-8000-000000000061', '5f760000-0000-4000-8000-000000000001', 'transfer-guardado', 'Transferencia', true,
   '5f760000-0000-4000-8000-000000000069');
insert into public.sales_invoices (id, tenant_id, invoice_number, total, balance, customer_id) values
  ('5f760000-0000-4000-8000-000000000071', '5f760000-0000-4000-8000-000000000001', 'V-G1', 45990, 0,
   '5f760000-0000-4000-8000-000000000011'),
  ('5f760000-0000-4000-8000-000000000072', '5f760000-0000-4000-8000-000000000001', 'V-G2', 77777, 77777,
   '5f760000-0000-4000-8000-000000000012');
insert into public.sales_payments (id, tenant_id, invoice_id, amount, date, payment_method_id) values
  ('5f760000-0000-4000-8000-000000000081', '5f760000-0000-4000-8000-000000000001',
   '5f760000-0000-4000-8000-000000000071', 45990, now() - interval '20 hours', '5f760000-0000-4000-8000-000000000061');
insert into public.online_orders (id, tenant_id, order_number, customer_email, customer_name, total, paid_at, is_test) values
  ('5f760000-0000-4000-8000-0000000000b1', '5f760000-0000-4000-8000-000000000001', 'WEB-G1',
   'orden@inventado.example', 'Orden Prueba', 88888, null, false);

insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('5f760000-0000-4000-8000-0000000000a1', '5f760000-0000-4000-8000-000000000001', 'gmail', 'taller@guardado.example', true),
  ('5f760000-0000-4000-8000-0000000000a2', '5f760000-0000-4000-8000-000000000001', 'zoho', 'contacto@guardado.example', false);

-- Cada correo, con su papel en la prueba.
insert into public.mail_messages (
  id, tenant_id, mailbox_id, provider_message_id, provider_thread_id, rfc_message_id, case_key,
  direction, kind, from_address, subject, body_text, facts, received_at, provider_read)
values
  -- Transferencias: una con su pago, una sin pago, una de un pedido web.
  ('5f760000-0000-4000-8000-0000000001a1', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'tr-pagada', 'th-tr1', null, null, 'in', 'transfer', 'avisos@banco.example', 'Transferencia recibida', 'Monto',
   '{"amount": "45990", "payer": "Camila Prueba"}', now() - interval '1 day', false),
  ('5f760000-0000-4000-8000-0000000001a2', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'tr-sin-pago', 'th-tr2', null, null, 'in', 'transfer', 'avisos@banco.example', 'Transferencia recibida', 'Monto',
   '{"amount": "77777", "payer": "Nadie Inventado"}', now() - interval '1 day', false),
  ('5f760000-0000-4000-8000-0000000001a3', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'tr-pedido', 'th-tr3', null, null, 'in', 'transfer', 'avisos@banco.example', 'Transferencia recibida', 'Monto',
   '{"amount": "88888", "payer": "Orden Prueba"}', now() - interval '1 day', false),
  -- Facturas: una ya en Compras, una sin registrar, un flete sin registrar.
  ('5f760000-0000-4000-8000-0000000001b1', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'fa-registrada', 'th-fa1', null, null, 'in', 'supplier_invoice', 'dte@proveedor.example', 'Factura 52947', 'Adjunto',
   '{"folio": "52947"}', now() - interval '1 day', false),
  ('5f760000-0000-4000-8000-0000000001b2', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'fa-pendiente', 'th-fa2', null, null, 'in', 'supplier_invoice', 'dte@proveedor.example', 'Factura 99001', 'Adjunto',
   '{"folio": "99001", "rut": "76.000.001-1"}', now() - interval '2 days', false),
  ('5f760000-0000-4000-8000-0000000001b3', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'flete-pendiente', 'th-fl1', null, null, 'in', 'freight_invoice', 'dte@courier.example', 'Factura flete 61234', 'Adjunto',
   '{"folio": "61234"}', now() - interval '1 day', false),
  -- Una cartola sin importar.
  ('5f760000-0000-4000-8000-0000000001c1', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'cartola', 'th-ca1', null, null, 'in', 'statement', 'cartolas@banco.example', 'Cartola', 'Adjunto',
   '{}', now() - interval '1 day', false),
  -- Un cliente sin responder, y lo que mandamos esperando respuesta.
  ('5f760000-0000-4000-8000-0000000001d1', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'cliente', 'th-cliente', '<cliente@inventado.example>', null, 'in', 'customer', 'cliente@inventado.example', 'Consulta', 'Hola',
   '{}', now() - interval '1 day', false),
  ('5f760000-0000-4000-8000-0000000001d2', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'mandado', 'th-mandado', '<mandado@guardado.example>', null, 'out', 'own', 'taller@guardado.example', 'Retiro',
   'Hola, ¿te acomoda retirarla el martes?',
   '{"to_party": {"type": "customer", "address": "cliente@inventado.example"}}', now() - interval '1 day', true),
  -- Un reclamo en dos casillas: la de contacto está apagada.
  ('5f760000-0000-4000-8000-0000000001e1', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'reclamo-taller', 'th-reclamo-1', null, 'caso-1', 'in', 'claim', 'reclamos@courier.example', 'Reclamo',
   'Le respondemos por su consulta.', '{}', now() - interval '2 days', false),
  ('5f760000-0000-4000-8000-0000000001e2', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a2',
   'reclamo-contacto', 'th-reclamo-2', null, 'caso-1', 'in', 'claim', 'reclamos@courier.example', 'Reclamo',
   'Le respondemos por su consulta.', '{}', now() - interval '1 day', false),
  -- Una promoción, que no pide nada.
  ('5f760000-0000-4000-8000-0000000001f1', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-0000000000a1',
   'promo', 'th-promo', null, null, 'in', 'promo', 'ofertas@inventado.example', 'Oferta', 'Oferta',
   '{}', now() - interval '1 day', false);

-- Despierta sólo los avisos de esta migración.
create function pg_temp.arm()
returns integer
language plpgsql
as $$
declare
  v_trigger record;
  v_count integer := 0;
begin
  for v_trigger in
    select t.tgrelid::regclass as relation, t.tgname
      from pg_trigger t
     where not t.tgisinternal
       and t.tgfoid in ('public.mail_state_stale_from_row()'::regprocedure,
                        'public.mail_state_stale_from_mail()'::regprocedure,
                        'public.mail_state_stale_from_mailbox()'::regprocedure)
  loop
    execute format('alter table %s enable always trigger %I', v_trigger.relation, v_trigger.tgname);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- Lo anotado como viejo en este taller: cada correo por su id, o un tipo.
create function pg_temp.noted()
returns text
language sql
as $$
  select coalesce(string_agg(distinct coalesce(p.kind, p.message_id::text), ','
                             order by coalesce(p.kind, p.message_id::text)), '')
    from public.mail_message_states_pending p
   where p.tenant_id = '5f760000-0000-4000-8000-000000000001';
$$;

-- El estado con que decide la lista.
create function pg_temp.listed(p_id uuid)
returns jsonb
language sql
as $$
  select public.mail_message_list_state_internal(m.id, m.tenant_id, m.kind, m.received_at)
    from public.mail_messages m
   where m.id = p_id;
$$;

-- Lo guardado.
create function pg_temp.kept(p_id uuid)
returns jsonb
language sql
as $$
  select jsonb_build_object('actionable', s.actionable, 'action', s.action, 'done', s.done)
    from public.mail_message_states s
   where s.id = p_id;
$$;

-- Una vuelta del trabajador, como la corre la pasada de cada minuto. La
-- última revisión anotada es de hace dos días: cada vuelta revisa también
-- todo lo guardado y dice cuántos estados difirieron.
insert into public.work_runs (worker, sources, outcome, ran_at)
values ('mail_states', array['rearm'], '{"verified": 0, "drift": 0}', now() - interval '2 days');

create function pg_temp.settle()
returns jsonb
language sql
as $$
  select public.work_run_internal('mail_states');
$$;

-- ---------------------------------------------------------------------------
-- 1. La forma
-- ---------------------------------------------------------------------------
select is(
  (select count(*)::integer from pg_class c
    where c.oid in ('public.mail_message_states'::regclass, 'public.mail_message_states_pending'::regclass)
      and c.relrowsecurity
      and not has_table_privilege('anon', c.oid, 'select, insert, update, delete')
      and not has_table_privilege('authenticated', c.oid, 'select, insert, update, delete')
      and not has_table_privilege('service_role', c.oid, 'select, insert, update, delete')),
  2, 'what is kept and what is noted are nobody''s to read or write');

select is(
  (select count(*)::integer from pg_trigger t
    where not t.tgisinternal
      and t.tgfoid in ('public.mail_state_stale_from_row()'::regprocedure,
                       'public.mail_state_stale_from_mail()'::regprocedure,
                       'public.mail_state_stale_from_mailbox()'::regprocedure)
      and t.tgtype & 1 = 1 and t.tgtype & 2 = 0),
  24, 'twenty-four signals, every one by row and after the write');

select is(
  (select count(distinct t.tgrelid)::integer from pg_trigger t
    where not t.tgisinternal
      and t.tgfoid in ('public.mail_state_stale_from_row()'::regprocedure,
                       'public.mail_state_stale_from_mail()'::regprocedure,
                       'public.mail_state_stale_from_mailbox()'::regprocedure)),
  12, 'on the twelve tables the state reads');

select is(
  (select count(*)::integer from pg_trigger t
    where not t.tgisinternal
      and t.tgfoid in ('public.mail_state_stale_from_row()'::regprocedure,
                       'public.mail_state_stale_from_mail()'::regprocedure,
                       'public.mail_state_stale_from_mailbox()'::regprocedure)
      and pg_get_triggerdef(t.oid) ~* 'when \(.*\m(public|auth|extensions)\.'),
  0, 'no condition calls a function: it is the writer who evaluates it');

select is(
  (select count(*)::integer from pg_trigger t
    where not t.tgisinternal
      and t.tgrelid in ('public.mail_messages'::regclass, 'public.mail_message_states'::regclass)
      and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure),
  6, 'a change of a mail or of a kept state is told on the shop''s topic');

select ok('mail_states' = any (public.work_workers_internal()), 'the worker is on the list of the pass');

select is(
  (select count(*)::integer
     from pg_proc p
    cross join (values ('anon'), ('authenticated'), ('service_role')) as role(name)
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('mail_message_state_parts_internal', 'mail_list_state_json_internal',
                        'mail_message_list_state_internal', 'mail_message_state_internal',
                        'mail_states_write_internal', 'mail_states_write_safely_internal',
                        'mail_state_mark_stale_internal', 'mail_state_related_internal',
                        'mail_state_stale_from_row', 'mail_state_stale_from_mail',
                        'mail_state_stale_from_mailbox', 'mail_states_verify_due_internal',
                        'mail_states_next_due_internal', 'mail_states_settle_v1')
      and has_function_privilege(role.name, p.oid, 'execute')),
  0, 'none of its functions can be called by the app or by the service role');

select is(pg_temp.arm(), 24, 'the twenty-four signals are woken for this test');

-- ---------------------------------------------------------------------------
-- 2. Lo guardado por primera vez es lo que dice la regla, y las listas lo leen
-- ---------------------------------------------------------------------------
select is(
  (public.mail_states_write_internal(array(
     select m.id from public.mail_messages m
      where m.tenant_id = '5f760000-0000-4000-8000-000000000001')))->>'written',
  '11', 'the eleven mails that can ask keep a state; the promotion keeps none');

select is(
  (select count(*)::integer
     from public.mail_message_states s
    cross join lateral public.mail_message_state_parts_internal(s.id) p
    where s.tenant_id = '5f760000-0000-4000-8000-000000000001'
      and (s.actionable, s.action, s.done, s.waiting_since, s.overdue_after_days)
          is distinct from (p.actionable, p.action, p.done, p.waiting_since, p.overdue_after_days)),
  0, 'and what is kept is what the rule says');

select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a1')->>'done', 'true',
  'a transfer with its payment is done');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001d2')->>'action', 'remind',
  'what we sent with a question waits for its answer');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001d2')->>'overdue_at',
  to_jsonb(now() + interval '2 days') #>> '{}',
  'and says when it falls due: three days after it was sent');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001f1'), '{"done": false, "actionable": false}'::jsonb,
  'a promotion asks for nothing');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001f1'), null::jsonb, 'and keeps no state');
select is(
  public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001a1'),
  jsonb_build_object('actionable', true, 'action', 'register_payment', 'done', true,
    'done_text', 'Ya registrado: pago de Camila Prueba',
    'done_at', (select created_at from public.sales_payments where id = '5f760000-0000-4000-8000-000000000081')),
  'what the app is shown of a mail keeps its keys and values');
select ok(not (public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001d2') ? 'overdue_at')
          and public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001d2') ? 'overdue',
  'and gains no key: when it falls due stays inside the lists');

-- Las listas leen lo guardado: si lo guardado dijera otra cosa, la lista lo
-- creería.
update public.mail_message_states set done = false where id = '5f760000-0000-4000-8000-0000000001a1';
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a1')->>'done', 'false',
  'the lists decide with what is kept, without working it out again');

-- Lo anotado como viejo se calcula en el momento.
insert into public.mail_message_states_pending (tenant_id, kind)
values ('5f760000-0000-4000-8000-000000000001', 'transfer');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a1')->>'done', 'true',
  'what a write noted as old is worked out on the spot');
delete from public.mail_message_states_pending;

-- La revisión del día encuentra lo que nadie anotó, y lo arregla.
select is((pg_temp.settle()->>'drift')::integer, 1,
  'the daily check finds a kept state nobody noted as old');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a1')->>'done', 'true', 'and puts it right');

-- El número: lo próximo que lo cambia sin que nadie escriba es el
-- recordatorio que vence en dos días.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"5f760000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5f760000-0000-4000-8000-000000000091', true);
select is(public.mail_counts_v2()->>'changes_at', to_jsonb(now() + interval '2 days') #>> '{}',
  'the count says when the clock alone changes it: the reminder falls due');
reset role;

-- ---------------------------------------------------------------------------
-- 3. Cada escritura anota lo que cambia, la lista lo ve al tiro y una vuelta
--    del trabajador lo deja guardado sin ninguna diferencia
-- ---------------------------------------------------------------------------

-- Un pago del monto y del nombre de una transferencia.
delete from public.work_wakeups;
insert into public.sales_payments (id, tenant_id, invoice_id, amount, date, payment_method_id) values
  ('5f760000-0000-4000-8000-000000000082', '5f760000-0000-4000-8000-000000000001',
   '5f760000-0000-4000-8000-000000000072', 77777, now() - interval '10 hours', '5f760000-0000-4000-8000-000000000061');
select is(pg_temp.noted(), 'transfer', 'a payment notes the transfers of its shop');
select is((select count(*)::integer from public.work_wakeups where worker = 'mail_states'), 1,
  'and wakes the worker once');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a2')->>'done', 'true',
  'the list sees the transfer paid at once');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it, and nothing was left unnoted');
select is(pg_temp.noted(), '', 'nothing stays noted');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a2')->>'done', 'true', 'what is kept says it is paid');

-- El mismo pago, borrado.
update public.sales_payments set deleted_at = now() where id = '5f760000-0000-4000-8000-000000000082';
select is(pg_temp.noted(), 'transfer', 'a payment taken back notes the transfers');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a2')->>'done', 'false',
  'and the transfer asks again at once');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a2')->>'done', 'false', 'what is kept asks again');

-- Lo que el estado no mira no anota nada.
update public.sales_payments set created_at = now() - interval '1 hour'
 where id = '5f760000-0000-4000-8000-000000000081';
update public.mail_messages set provider_read = true where id = '5f760000-0000-4000-8000-0000000001d1';
select is(pg_temp.noted(), '', 'what the state does not read (when a payment was keyed, a mail read) notes nothing');

-- Vuelve el pago, y la factura pasa a otro cliente: ya no calza el nombre.
update public.sales_payments set deleted_at = null where id = '5f760000-0000-4000-8000-000000000082';
select is((pg_temp.settle()->>'drift')::integer, 0, 'the payment back, kept');
update public.sales_invoices set customer_id = '5f760000-0000-4000-8000-000000000013'
 where id = '5f760000-0000-4000-8000-000000000072';
select is(pg_temp.noted(), 'transfer', 'an invoice of another customer notes the transfers');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a2')->>'done', 'false',
  'and the payer no longer matches');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- El cliente se llama como quien transfirió.
update public.customers set name = 'Nadie Inventado' where id = '5f760000-0000-4000-8000-000000000013';
select is(pg_temp.noted(), 'transfer', 'a customer''s new name notes the transfers');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a2')->>'done', 'true', 'and the payer matches again');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- Un pedido web pagado.
update public.online_orders set paid_at = now() - interval '5 hours' where id = '5f760000-0000-4000-8000-0000000000b1';
select is(pg_temp.noted(), 'transfer', 'a web order paid notes the transfers');
select is(public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001a3')->>'done_text', 'Ya pagado: WEB-G1',
  'and its transfer reads as paid');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a3')->>'done', 'true', 'what is kept says it');

-- Una compra con el folio de una factura.
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, created_at) values
  ('5f760000-0000-4000-8000-000000000042', '5f760000-0000-4000-8000-000000000001',
   '5f760000-0000-4000-8000-000000000021', 'F-99001', 1000, 'draft', now());
select is(pg_temp.noted(), 'freight_invoice,service_invoice,supplier_invoice',
  'a purchase notes the invoices, freights and services');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001b2')->>'done', 'true', 'and its invoice is done at once');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- Un gasto con el folio de un flete.
insert into public.expenses (id, tenant_id, expense_number, document_number, created_at) values
  ('5f760000-0000-4000-8000-000000000051', '5f760000-0000-4000-8000-000000000001', 'G-1', '61234', now());
select is(pg_temp.noted(), 'freight_invoice,service_invoice,supplier_invoice', 'an expense notes them too');
select is(public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001b3')->>'done_text', 'Ya está en Gastos',
  'and the freight reads as done');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- El RUT de un proveedor.
update public.suppliers set rut = '76.000.002-K' where id = '5f760000-0000-4000-8000-000000000021';
select is(pg_temp.noted(), 'freight_invoice,service_invoice,supplier_invoice', 'a supplier''s RUT notes them');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- Una cartola importada, desde su correo.
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, source_metadata, created_by, created_at) values
  ('5f760000-0000-4000-8000-000000000031', '5f760000-0000-4000-8000-000000000001',
   '5f760000-0000-4000-8000-000000000069', md5('cartola') || md5('prueba'),
   '{"mail_message_id":"5f760000-0000-4000-8000-0000000001c1"}', '5f760000-0000-4000-8000-000000000091', now());
select is(pg_temp.noted(), 'statement,transfer', 'an imported statement notes the statements and the transfers it may settle');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001c1')->>'done', 'true', 'and the statement mail is done');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- La conciliación (20261224060000): paga otra persona, el nombre no calza, y
-- el banco ya unió ese abono al pago de la venta.
insert into public.mail_messages (
  id, tenant_id, mailbox_id, provider_message_id, provider_thread_id, direction, kind,
  from_address, subject, body_text, facts, received_at, provider_read)
values ('5f760000-0000-4000-8000-0000000001a4', '5f760000-0000-4000-8000-000000000001',
        '5f760000-0000-4000-8000-0000000000a1', 'tr-otra-persona', 'th-tr4', 'in', 'transfer',
        'avisos@banco.example', 'Transferencia recibida', 'Monto',
        '{"amount": "45990", "payer": "Paga Otro"}', now() - interval '20 days', false);
insert into public.sales_payments (id, tenant_id, invoice_id, amount, date, payment_method_id) values
  ('5f760000-0000-4000-8000-000000000083', '5f760000-0000-4000-8000-000000000001',
   '5f760000-0000-4000-8000-000000000071', 45990, now() - interval '20 days', '5f760000-0000-4000-8000-000000000061');
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, booking_date, direction,
  amount, description, normalized_description, source_page, source_line_start, source_line_end, fingerprint) values
  ('5f760000-0000-4000-8000-000000000032', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-000000000031',
   'f-1', 1, public.tenant_business_date('5f760000-0000-4000-8000-000000000001', now() - interval '20 days') + 1, 'credit',
   45990, 'Traspaso de otra persona', 'traspaso de otra persona', 1, 1, 1, md5('f') || md5('1'));
select is((pg_temp.settle()->>'drift')::integer, 0, 'the new transfer, its payment and its credit, kept');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a4')->>'done', 'false',
  'the same amount from another name proves nothing by itself');
insert into public.bank_reconciliation_allocations (id, tenant_id, import_id, row_id, target_kind, target_id,
  bank_amount, target_amount, match_kind, confidence, created_by) values
  ('5f760000-0000-4000-8000-000000000033', '5f760000-0000-4000-8000-000000000001', '5f760000-0000-4000-8000-000000000031',
   '5f760000-0000-4000-8000-000000000032', 'sales_payment', '5f760000-0000-4000-8000-000000000083',
   45990, 45990, 'direct', 'high', '5f760000-0000-4000-8000-000000000091');
select is(pg_temp.noted(), 'transfer', 'a credit matched to its payment notes the transfers');
select is(public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001a4')->>'done_text',
  'Ya conciliado en el banco con su pago', 'and the transfer reads as done, whoever paid');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a4')->>'done', 'true', 'what is kept says it');

-- Otro aviso del mismo monto esos días: ya no se sabe de cuál es el abono.
insert into public.mail_messages (
  id, tenant_id, mailbox_id, provider_message_id, provider_thread_id, direction, kind,
  from_address, subject, body_text, facts, received_at, provider_read)
values ('5f760000-0000-4000-8000-0000000001a5', '5f760000-0000-4000-8000-000000000001',
        '5f760000-0000-4000-8000-0000000000a1', 'tr-gemela', 'th-tr5', 'in', 'transfer',
        'avisos@banco.example', 'Transferencia recibida', 'Monto',
        '{"amount": "45990", "payer": "Una Tercera"}', now() - interval '19 days', false);
select is(pg_temp.noted(), '5f760000-0000-4000-8000-0000000001a5,transfer', 'a twin transfer notes the others');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a4')->>'done', 'false',
  'and with two of the same amount neither is taken for done');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');
delete from public.mail_messages where id = '5f760000-0000-4000-8000-0000000001a5';
select is((pg_temp.settle()->>'drift')::integer, 0, 'the twin gone, one round keeps it');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a4')->>'done', 'true', 'and it is done again');

-- La conciliación se deshace: vuelve a pedir.
delete from public.bank_reconciliation_allocations where id = '5f760000-0000-4000-8000-000000000033';
select is(pg_temp.noted(), 'transfer', 'an undone match notes the transfers');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001a4')->>'done', 'false', 'and the transfer asks again');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- La casilla de contacto se enciende: el reclamo nuevo es de ella.
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001e1')->>'actionable', 'true',
  'with the contact mailbox off, the older claim is the one that asks');
update public.mail_mailboxes set is_active = true where id = '5f760000-0000-4000-8000-0000000000a2';
select is(pg_temp.noted(), 'claim', 'a mailbox turned on notes the claims');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001e1')->>'actionable', 'false',
  'and the newer claim of that mailbox takes the turn');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001e2')->>'actionable', 'true', 'what is kept says it');

-- Respondemos al cliente en su hilo.
insert into public.mail_messages (
  id, tenant_id, mailbox_id, provider_message_id, provider_thread_id, direction, kind,
  from_address, subject, body_text, facts, received_at, provider_read)
values ('5f760000-0000-4000-8000-0000000001d3', '5f760000-0000-4000-8000-000000000001',
        '5f760000-0000-4000-8000-0000000000a1', 'respuesta', 'th-cliente', 'out', 'own',
        'taller@guardado.example', 'Re: Consulta', 'Gracias, ya está.', '{}', now(), true);
select is(pg_temp.noted(), '5f760000-0000-4000-8000-0000000001d1,5f760000-0000-4000-8000-0000000001d3',
  'a reply notes itself and the mail of its thread');
select is(public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001d1')->>'done_text', 'Ya respondido',
  'and the customer reads as answered');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001d1')->>'done', 'true', 'what is kept says it');

-- Se borra la respuesta.
delete from public.mail_messages where id = '5f760000-0000-4000-8000-0000000001d3';
select is(pg_temp.noted(), '5f760000-0000-4000-8000-0000000001d1,5f760000-0000-4000-8000-0000000001d3',
  'a mail deleted notes itself and its thread');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001d1')->>'done', 'false', 'and the customer asks again');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001d3'), null::jsonb,
  'and what the deleted mail kept is gone with it');

-- Una persona lo marca como hecho.
update public.mail_messages set done_at = now(), done_by = '5f760000-0000-4000-8000-000000000091'
 where id = '5f760000-0000-4000-8000-0000000001d1';
select is(pg_temp.noted(), '5f760000-0000-4000-8000-0000000001d1', 'marking it done notes it');
select is(pg_temp.listed('5f760000-0000-4000-8000-0000000001d1')->>'done', 'true', 'and it is done at once');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- Nos responden lo que mandamos, en otro hilo, citándolo.
insert into public.mail_messages (
  id, tenant_id, mailbox_id, provider_message_id, provider_thread_id, in_reply_to, direction, kind,
  from_address, subject, body_text, facts, received_at, provider_read)
values ('5f760000-0000-4000-8000-0000000001d4', '5f760000-0000-4000-8000-000000000001',
        '5f760000-0000-4000-8000-0000000000a1', 'nos-responden', 'th-otro', '<mandado@guardado.example>', 'in', 'customer',
        'cliente@inventado.example', 'Re: Retiro', 'Sí, el martes.', '{}', now(), false);
select is(pg_temp.noted(), '5f760000-0000-4000-8000-0000000001d2,5f760000-0000-4000-8000-0000000001d4',
  'a reply notes the mail it answers');
select is(public.mail_message_state_internal('5f760000-0000-4000-8000-0000000001d2')->>'done_text', 'Ya respondieron',
  'and what we sent reads as answered');
select is((pg_temp.settle()->>'drift')::integer, 0, 'one round keeps it');

-- Un correo cuyo estado no se deja calcular no frena a los demás. Para que
-- falle de verdad, la regla de «espera respuesta» se reemplaza un momento
-- por una que falla con su texto, y se devuelve antes de seguir.
create temporary table real_expects on commit drop as
  select pg_get_functiondef('public.mail_expects_reply_internal(text)'::regprocedure) as def;
create or replace function public.mail_expects_reply_internal(p_body text)
returns boolean
language plpgsql
immutable
as $$
begin
  if p_body like '%ROMPE%' then
    raise exception 'no se deja calcular';
  end if;
  return false;
end;
$$;
insert into public.mail_messages (
  id, tenant_id, mailbox_id, provider_message_id, provider_thread_id, direction, kind,
  from_address, subject, body_text, facts, received_at, archived_at, provider_read)
values ('5f760000-0000-4000-8000-0000000001a9', '5f760000-0000-4000-8000-000000000001',
        '5f760000-0000-4000-8000-0000000000a1', 'mandado-roto', 'th-roto', 'out', 'own',
        'taller@guardado.example', 'Roto', 'ROMPE',
        '{"to_party": {"type": "customer", "address": "otro@inventado.example"}}',
        now() - interval '60 days', now(), true);
select is(
  (select f.failed from public.mail_states_write_safely_internal(array[
     '5f760000-0000-4000-8000-0000000001a9'::uuid, '5f760000-0000-4000-8000-0000000001a2'::uuid]) f),
  1, 'a mail whose state cannot be worked out fails alone');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a9'), null::jsonb, 'and keeps no state');
select is(pg_temp.kept('5f760000-0000-4000-8000-0000000001a2')->>'done', 'true', 'the others are kept');
do $$
begin
  execute (select def from real_expects);
end;
$$;
delete from public.mail_messages where id = '5f760000-0000-4000-8000-0000000001a9';
select is((pg_temp.settle()->>'drift')::integer, 0, 'and the round goes on');

-- ---------------------------------------------------------------------------
-- 4. El número y las listas responden lo que responde el camino largo
-- ---------------------------------------------------------------------------
create temporary table long_way on commit drop as
select m.id, m.received_at,
       (m.archived_at is null
        and m.received_at > now() - interval '45 days'
        and coalesce((s.st->>'actionable')::boolean, false)
        and not coalesce((s.st->>'done')::boolean, false)
        and case when s.st->>'action' = 'remind'
              then coalesce((s.st->>'overdue')::boolean, false)
                   or (m.direction = 'in' and m.read_at is null and not m.provider_read)
              else m.direction = 'in' end) as today,
       coalesce(m.archived_at is null
        and m.received_at > now() - interval '120 days'
        and s.st->>'action' = 'remind'
        and coalesce((s.st->>'actionable')::boolean, false)
        and not coalesce((s.st->>'done')::boolean, false), false) as waiting,
       (m.read_at is null and not m.provider_read and m.archived_at is null
        and m.direction = 'in' and m.kind not in ('promo', 'noise')) as unread
  from public.mail_messages m
  join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
 cross join lateral (select public.mail_message_state_internal(m.id) as st offset 0) s
 where m.tenant_id = '5f760000-0000-4000-8000-000000000001';
grant select on long_way to authenticated;

create temporary table counting on commit drop as
select pg_stat_get_xact_numscans('public.idx_sales_payments_tenant_amount_date'::regclass) as before,
       null::bigint as after, null::jsonb as counts;
grant select, update on counting to authenticated;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"5f760000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5f760000-0000-4000-8000-000000000091', true);

update counting set counts = public.mail_counts_v2();
update counting set after = pg_stat_get_xact_numscans('public.idx_sales_payments_tenant_amount_date'::regclass);

select ok((select count(*) filter (where today) > 1 and count(*) filter (where unread) > 1 from long_way),
  'the mail of this test has something in Para hoy and in the unread');
select is((select (counts->>'today')::bigint from counting), (select count(*) from long_way where today),
  'Para hoy counts what the long way counts');
select is((select (counts->>'waiting')::bigint from counting), (select count(*) from long_way where waiting),
  'Esperando too');
select is((select (counts->>'unread')::bigint from counting), (select count(*) from long_way where unread),
  'and the unread');
select is((select after - before from counting), 0::bigint,
  'counting looks for no payment of any transfer: it reads what is kept');
select is((select counts->>'changes_at' from counting), to_jsonb(now() + interval '6 days') #>> '{}',
  'with the reminder answered, the next change by the clock is the promotion archiving itself');
select is(
  (select array_agg((e->>'id')::uuid order by (e->>'id')::uuid)
     from jsonb_array_elements(public.mail_inbox_v2('today', null, null, 300)) e),
  (select array_agg(id order by id) from long_way where today),
  'the Para hoy list is the mail the long way finds');
select is(
  (select coalesce(array_agg((e->>'id')::uuid order by (e->>'id')::uuid), '{}')
     from jsonb_array_elements(public.mail_inbox_v2('waiting', null, null, 300)) e),
  (select coalesce(array_agg(id order by id), '{}') from long_way where waiting),
  'the Esperando list too');
select is((public.mail_morning_summary_v1()->>'today')::bigint, (select count(*) from long_way where today),
  'and the morning summary counts the same Para hoy');
reset role;

-- ---------------------------------------------------------------------------
-- 5. El reloj del trabajador
-- ---------------------------------------------------------------------------
insert into public.work_runs (worker, sources, outcome, ran_at)
values ('mail_states', array['rearm'], '{"verified": 11, "drift": 0}', now());
insert into public.mail_message_states_pending (tenant_id, kind)
values ('5f760000-0000-4000-8000-000000000001', 'statement');
select is(public.work_next_due_internal('mail_states', now()), now(),
  'with something noted, the worker is due now');
delete from public.mail_message_states_pending;
select is(public.work_next_due_internal('mail_states', now()),
  (date_trunc('day', now() at time zone 'America/Santiago') + interval '1 day 5 hours') at time zone 'America/Santiago',
  'with nothing noted, it is due at 05:00 of Chile, the day after its last check');
select ok(not (pg_temp.settle() ? 'verified'), 'and until then a round does not check everything again');

select * from finish();
rollback;
