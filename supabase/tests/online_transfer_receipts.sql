-- Solo datos sintéticos. No hay despachos, ni modelo ni casilla real.
begin;
select no_plan();
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);

select ok(not has_function_privilege('anon','public.claim_online_transfer_receipt_v1()','execute')
  and not has_function_privilege('authenticated','public.finish_online_transfer_receipt_v1(uuid,jsonb)','execute')
  and not has_function_privilege('service_role','public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)','execute')
  and not has_table_privilege('authenticated','public.online_transfer_receipts','select'),
  'el navegador no puede fabricar comprobantes ni el trabajador elegir pedidos para cobrar');

create function pg_temp.shop() returns uuid language sql immutable as $$
  select 'ba1e0000-0000-4000-8000-000000000001'::uuid
$$;
insert into public.tenants(id,shop_name,timezone,currency)
 values(pg_temp.shop(),'Transferencias de prueba','America/Santiago','CLP');
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
 values('ba1e0000-0000-4000-8000-000000000099','authenticated','authenticated',
   'equipo-tr@example.invalid','',now(),'{}','{}',now(),now());
delete from public.user_profiles where user_id='ba1e0000-0000-4000-8000-000000000099';
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
 values('ba1e0000-0000-4000-8000-000000000099',pg_temp.shop(),'admin','{}',true);
insert into public.website_settings(tenant_id,key,value)
 select pg_temp.shop(),'payment_transfer_'||k,case k
   when 'contact_email' then 'caja@example.invalid'
   when 'account_number' then '00001234'
   else k end from unnest(array['bank_name','account_type','account_number','account_holder',
     'rut','contact_email','checkout','received_subject','received_body','confirmed_subject','confirmed_body',
     'missing_subject','missing_body','paid_subject','paid_body','ready_subject','ready_body']) k
  on conflict(tenant_id,key) do update set value=excluded.value;
insert into public.mail_mailboxes(tenant_id,address,provider,is_active) values
 (pg_temp.shop(),'caja@example.invalid','gmail',true),
 (pg_temp.shop(),'otra@example.invalid','zoho',true);
insert into public.bank_autopilot_runtime(endpoint,enabled) values(null,true)
  on conflict(singleton) do update set endpoint=null,enabled=true;
insert into public.company_settings(tenant_id,key,value) values(pg_temp.shop(),'bank_autopilot_mode','on')
  on conflict(tenant_id,key) do update set value='on';

select set_config('request.jwt.claim.role','service_role',true);
insert into public.products(id,tenant_id,name,sku,price,cost,tax_rate,product_type,is_service,
  track_stock,inventory_qty,stock_quantity,min_stock_level,max_stock_level,
  is_active,is_published,show_on_website)
 values('ba1e0000-0000-4000-8000-000000000011',pg_temp.shop(),'Repuesto de prueba','ZZ-TR-1',
   21000,12000,19,'product',false,true,10,10,0,100,true,true,true);
select set_config('request.jwt.claim.role','',true);
select set_config('transfer.order', public.create_public_online_order_with_access(
 jsonb_build_object('tenant_id',pg_temp.shop(),'checkout_idempotency_key',gen_random_uuid(),
  'customer_email','ana@example.invalid','customer_name','Ana Prueba',
  'customer_address','Retiro en tienda','delivery_type','pickup','payment_method','transfer'),
 jsonb_build_array(jsonb_build_object('product_id','ba1e0000-0000-4000-8000-000000000011','quantity',1))
 )->>'order_id',true);
select set_config('request.jwt.claims','{"role":"service_role"}',true);
create temp view transfer_orders as select * from public.online_orders
 where tenant_id=pg_temp.shop() and id=current_setting('transfer.order')::uuid;
create temp view evidence as select r.*,m.provider_message_id from public.online_transfer_receipts r
 join public.mail_messages m on m.tenant_id=r.tenant_id and m.id=r.message_id
 where r.tenant_id=pg_temp.shop();
create function pg_temp.mode(v text) returns void language sql as $$
 insert into public.online_transfer_settings(tenant_id,mode) values(pg_temp.shop(),v)
  on conflict(tenant_id) do update set mode=excluded.mode
$$;
-- El permiso de transferir sale del mismo comando del botón. El worker de
-- entrega sigue apagado y toda la transacción se revierte.
create function pg_temp.confirm_stock() returns boolean language plpgsql as $$
declare response jsonb;
begin
  perform set_config('request.jwt.claims',
    '{"sub":"ba1e0000-0000-4000-8000-000000000099","role":"authenticated"}',true);
  perform set_config('request.jwt.claim.sub','ba1e0000-0000-4000-8000-000000000099',true);
  insert into public.transactional_email_settings(tenant_id,enabled,delivery_mode,from_name,from_email)
   values(pg_temp.shop(),true,'send','Prueba','tienda@example.invalid')
   on conflict(tenant_id) do update set enabled=true,delivery_mode='send',
     from_name=excluded.from_name,from_email=excluded.from_email;
  -- Comprado encendido: al cliente se le pidió esperar la cuenta.
  insert into public.online_transfer_stock(tenant_id,order_id,waiting_since)
   values(pg_temp.shop(),current_setting('transfer.order')::uuid,clock_timestamp())
   on conflict(tenant_id,order_id) do update set waiting_since=excluded.waiting_since;
  response:=public.confirm_online_order_stock_v1(current_setting('transfer.order')::uuid);
  update public.transactional_email_settings set enabled=false,delivery_mode='dry_run'
   where tenant_id=pg_temp.shop();
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  perform set_config('request.jwt.claim.sub','',true);
  return response->>'confirmed_at' is not null;
end $$;
create function pg_temp.inbox(msg text, sender text default 'ana@example.invalid',
  address text default 'caja@example.invalid', number text default null, sent_to text default null)
 returns jsonb language sql as $$
  select public.mail_upsert_messages_v1(
   (select b.id from public.mail_mailboxes b where b.tenant_id=pg_temp.shop() and b.address=$3),
   jsonb_build_array(jsonb_build_object('provider_message_id',msg,'direction','in',
    'subject','Comprobante '||coalesce(number,(select order_number from pg_temp.transfer_orders)),
    'from_address',sender,'to_addresses',jsonb_build_array(coalesce(sent_to,$3)),'received_at',clock_timestamp(),
    'body_text','Transferencia realizada. Monto $21.000. Operación 812345')))
$$;
create function pg_temp.proof() returns jsonb language sql as $$
  select jsonb_build_object('order_number',order_number,'amount',total,'reference','812345',
    'completed',true,'day',public.tenant_business_date(pg_temp.shop(),now())) from pg_temp.transfer_orders
$$;
create function pg_temp.read_receipt(delta jsonb default '{}') returns text language plpgsql as $$
declare job jsonb:=public.claim_online_transfer_receipt_v1();
begin
  if job->>'tenant_id' is distinct from pg_temp.shop()::text then raise exception 'Cola local ajena'; end if;
  return public.finish_online_transfer_receipt_v1((job->>'lease')::uuid,pg_temp.proof()||delta);
end $$;
-- El banco de quien transfiere avisa a la casilla que esa persona puso. Trae
-- el nombre y el monto, nunca el código del pedido.
create function pg_temp.bank_notice(msg text, payer text) returns jsonb language sql as $$
  select public.mail_upsert_messages_v1(
   (select b.id from public.mail_mailboxes b where b.tenant_id=pg_temp.shop() and b.address='otra@example.invalid'),
   jsonb_build_array(jsonb_build_object('provider_message_id',msg,'direction','in',
    'subject','Recibiste una transferencia de '||payer,'from_address','avisos@bancoprueba.example.invalid',
    'received_at',clock_timestamp(),'body_text','Transferencia recibida. Monto: $21.000')))
$$;
create function pg_temp.import_bank(key_char text, shift integer default 0,
  label text default null, doc text default '812345') returns jsonb language sql as $$
  select public.bank_save_internal(pg_temp.shop(),null,'cartola-'||key_char,
   repeat(key_char,64),repeat('b',64),
   (select account_id from public.payment_methods where tenant_id=pg_temp.shop() and code='transfer'),
   '{"account_ending":"1234"}',
   jsonb_build_array(jsonb_build_object('source_row_id','registro','ordinal',1,
    'direction','credit','booking_date',public.tenant_business_date(pg_temp.shop(),now())+shift,
    'amount',total,'description',coalesce(label,'Abono Ana Prueba '||order_number),
    'normalized_description',lower(coalesce(label,'abono ana prueba '||order_number)),'document_number',doc,
    'source_page',1,'source_line_start',1,'source_line_end',1,'fingerprint',repeat(key_char,64))))
   from pg_temp.transfer_orders
$$;

select pg_temp.mode('off');
select pg_temp.inbox('apagado');
select pg_temp.mode('shadow');
select pg_temp.inbox('otra','ana@example.invalid','otra@example.invalid');
select is((select count(*) from evidence),0::bigint,'apagado y casilla ajena no crean trabajo');
insert into public.online_transfer_stock(tenant_id,order_id,shadow_at)
  select tenant_id,id,clock_timestamp() from transfer_orders
  on conflict(tenant_id,order_id) do update set shadow_at=clock_timestamp();
savepoint bank_first;
select pg_temp.import_bank('a');
select pg_temp.inbox('sombra');
select is(pg_temp.read_receipt(),'shadow_match','cartola primero, la sombra anota el candidato');
select is((select payment_status from transfer_orders),'pending','la sombra no paga');
select is((select count(*) from public.bank_reconciliation_allocations where tenant_id=pg_temp.shop()),
  0::bigint,'la sombra no concilia');

select pg_temp.mode('live');
select ok(pg_temp.confirm_stock(),'el botón autorizó esta cuenta y casilla');
select pg_temp.inbox('sin-numero','ana@example.invalid','caja@example.invalid','sin número');
select is(pg_temp.read_receipt(),'review','sin código impreso queda para revisar en Correo');
select is((select (public.mail_message_state_parts_internal(message_id)).action
  from evidence where provider_message_id='sin-numero'),'review','no invita a registrar otro pago');
select is((select order_id from evidence where provider_message_id='sin-numero'),
  current_setting('transfer.order')::uuid,'sin código se une al único pedido pendiente de quien escribe');
-- Una pregunta en el mismo hilo la responde Correo.
select pg_temp.inbox('pregunta');
select is(pg_temp.read_receipt('{"completed":false,"about_payment":false}'),'closed','una pregunta no es un comprobante');
select isnt((select m.kind from public.mail_messages m join evidence e on e.message_id=m.id
  where e.provider_message_id='pregunta'),'transfer','y sigue su camino en Correo');
select pg_temp.inbox('ya-pague');
select is(pg_temp.read_receipt('{"completed":false,"about_payment":true}'),'review','decir que ya pagó sí se revisa');
select pg_temp.inbox('remitente','otro@example.invalid');
select is(pg_temp.read_receipt(),'review','el número no basta si escribe otra persona');
update public.website_settings set value='99991234'
 where tenant_id=pg_temp.shop() and key='payment_transfer_account_number';
select pg_temp.inbox('cuenta');
select is(pg_temp.read_receipt(),'review','otra cuenta aunque termine en los mismos cuatro dígitos');
update public.website_settings set value='00001234'
 where tenant_id=pg_temp.shop() and key='payment_transfer_account_number';
update public.website_settings set value='otra@example.invalid'
 where tenant_id=pg_temp.shop() and key='payment_transfer_contact_email';
select pg_temp.inbox('antigua');
select is(pg_temp.read_receipt(),'review','se revisa el comprobante escrito a la casilla anterior');
select pg_temp.inbox('nueva','ana@example.invalid','otra@example.invalid');
select is(pg_temp.read_receipt(),'review','la casilla nueva no es la que autorizó esa transferencia');
update public.website_settings set value='caja@example.invalid'
 where tenant_id=pg_temp.shop() and key='payment_transfer_contact_email';
select pg_temp.inbox('monto');
select is(pg_temp.read_receipt('{"amount":20999}'),'review','un peso de diferencia');
select pg_temp.inbox('fecha');
select is(pg_temp.read_receipt('{"day":"2001-01-01"}'),'review','fecha anterior a la confirmación');
select pg_temp.inbox('referencia');
select is(pg_temp.read_receipt('{"reference":"918273"}'),'review','operación que contradice la cartola');
select pg_temp.inbox('pedido');
select is(pg_temp.read_receipt('{"order_number":"WEB-98-98765"}'),'review','pedido distinto al impreso');
select is((select count(*) from public.online_transfer_reviews_internal(pg_temp.shop())),1::bigint,
 'varios comprobantes del mismo pedido se revisan en una fila');
select is((select count(*) from public.online_transfer_reviews_internal(gen_random_uuid())),0::bigint,
 'nada cruza de taller');
savepoint marked;
insert into public.bank_reconciliation_row_decisions(
  tenant_id,import_id,row_id,disposition,action_kind,automatic)
 select tenant_id,import_id,id,'reconciled','associate_existing',true from public.bank_statement_rows
  where tenant_id=pg_temp.shop();
select pg_temp.inbox('movimiento-usado');
select is(pg_temp.read_receipt(),'review','una fila conciliada no se reutiliza aunque la cartola siga abierta');
rollback to marked;
update public.bank_statement_imports set status='reconciled' where tenant_id=pg_temp.shop();
select pg_temp.inbox('usado');
select is(pg_temp.read_receipt(),'review','no se consume una cartola ya conciliada');
rollback to marked;
savepoint without_reference;
update public.bank_statement_rows set description='Abono Ana Prueba',document_number=null
 where tenant_id=pg_temp.shop();
select pg_temp.inbox('sin-referencia-banco');
select is(pg_temp.read_receipt(),'paid','sin número en la cartola pagan monto, día y nombre completo');
rollback to without_reference;
update public.bank_statement_rows set description='Abono Ana Distinta',document_number=null
 where tenant_id=pg_temp.shop();
select pg_temp.inbox('un-nombre');
select is(pg_temp.read_receipt(),'review','un solo nombre en común no paga');
rollback to without_reference;
select pg_temp.import_bank('c');
select pg_temp.inbox('ambiguo');
select is(pg_temp.read_receipt(),'review','dos abonos idénticos nunca hacen un pago automático');
select is((select count(*) from public.sales_payments where tenant_id=pg_temp.shop()),0::bigint,
  'ninguna discrepancia crea un pago');
rollback to bank_first;

-- Primero el correo. Se reutiliza la lectura cuando el banco entrega la cartola.
select pg_temp.mode('live');
select pg_temp.inbox('sin-stock-confirmado');
select is(pg_temp.read_receipt(),'review','una simulación no autoriza cobrar');
select ok(pg_temp.confirm_stock(),'el botón autorizó esta cuenta y casilla');
savepoint how_it_arrives;
-- La casilla de Pagos es un alias que entrega en otra.
select pg_temp.inbox('alias','ana@example.invalid','otra@example.invalid',null,'caja@example.invalid');
select pg_temp.read_receipt();
select pg_temp.import_bank('e',3,'Traspaso De:Ana Prueba',null);
select is(pg_temp.read_receipt(),'paid','un alias de la casilla y el abono del día hábil siguiente');
rollback to how_it_arrives;
select pg_temp.inbox('tarde');
select pg_temp.read_receipt();
select pg_temp.import_bank('e',6,'Traspaso De:Ana Prueba',null);
select is(pg_temp.read_receipt(),'review','un abono de la semana siguiente no es éste');
select ok((select waiting_bank from evidence where provider_message_id='tarde'),'y sigue esperando la cartola');
rollback to how_it_arrives;
insert into public.mail_senders(tenant_id,match_type,match_value,party_type,label,source)
 values(pg_temp.shop(),'domain','bancoprueba.example.invalid','bank','Banco de Prueba','seed');
select pg_temp.bank_notice('aviso-ajeno','Pedro Distinto');
select is((select count(*) from evidence where provider_message_id='aviso-ajeno'),0::bigint,
  'el aviso por otra persona sigue su propio camino en Correo');
select pg_temp.bank_notice('aviso','Ana Prueba');
select is((select order_id from evidence where provider_message_id='aviso'),
  current_setting('transfer.order')::uuid,'el aviso del banco encuentra su pedido por monto y nombre');
select is(pg_temp.read_receipt(),'review','un aviso no es el abono');
select is((select r.order_id from public.online_transfer_reviews_internal(pg_temp.shop()) r),
  current_setting('transfer.order')::uuid,'y el pedido avisa en Hoy apenas llega');
savepoint by_hand;
select public.online_transfer_payment_internal(pg_temp.shop(),current_setting('transfer.order')::uuid,
  'A-MANO',clock_timestamp(),null);
select is((select (public.mail_message_state_parts_internal(message_id)).done_text from evidence
   where provider_message_id='aviso'),
  (select 'Ya pagado: '||order_number from transfer_orders),'confirmar a mano deja el aviso resuelto en Correo');
rollback to by_hand;
select pg_temp.import_bank('e',1,'Traspaso De:Ana Prueba',null);
select is(pg_temp.read_receipt(),'paid','con el abono en la cartola se paga solo');
rollback to how_it_arrives;
select pg_temp.inbox('correcto');
select is(pg_temp.read_receipt(),'review','sin cartola, aunque el comprobante diga pagado');
create function pg_temp.bank() returns jsonb language sql as $$
  select public.online_transfer_bank_internal(o) from public.online_orders o where o.id=current_setting('transfer.order')::uuid
$$;
select is(pg_temp.bank(),'{"through":null,"credit":null}'::jsonb,'y la ficha dice que el abono no está');
select ok((select waiting_bank and not due from evidence where provider_message_id='correcto'),
  'espera la cartola sin sondear el banco');
select pg_temp.import_bank('d');
select ok((select due from evidence where provider_message_id='correcto'),'la importación despierta la lectura');
select is(pg_temp.bank(),jsonb_build_object('through',public.tenant_business_date(pg_temp.shop(),now()),
  'credit',public.tenant_business_date(pg_temp.shop(),now())),'con la cartola, la ficha dice qué día llegó');
create temp table work as select public.claim_online_transfer_receipt_v1() j;
select is((select j->>'recheck' from work),'true','no requiere otra llamada a Claude');
select pg_temp.mode('off');
select is((select public.finish_online_transfer_receipt_v1((j->>'lease')::uuid,'{}') from work),
  'disabled','el corte también detiene lo que estaba en vuelo');
select pg_temp.mode('live');
select is((select public.finish_online_transfer_receipt_v1((j->>'lease')::uuid,'{}') from work),
  'paid','pago y conciliación en la misma transacción');
select diag(reason) from evidence where provider_message_id='correcto';
select is((select public.finish_online_transfer_receipt_v1((j->>'lease')::uuid,'{}') from work),
  'expired','un boleto consumido no repite el pago');
select is((select payment_status||':'||status from transfer_orders),'paid:ready_for_pickup',
  'el mismo cierre prepara el retiro');
select is(pg_temp.bank()->>'credit',null::text,'un abono ya usado no vale para otro pedido');
select is((select count(*) from evidence e join public.bank_reconciliation_allocations a
    on a.tenant_id=e.tenant_id and a.row_id=e.bank_row_id and a.target_id=e.payment_id
    join transfer_orders o on o.id=e.order_id and o.manual_payment_id=a.target_id
    where a.automatic and a.target_kind='sales_payment' and a.bank_amount=o.total
      and e.provider_message_id='correcto'),1::bigint,'correo, pedido, pago y movimiento enlazados');
select is((select count(*) from public.transactional_email_outbox b join transfer_orders o on o.id=b.order_id
  where b.message_kind in ('payment_confirmed','ready_for_pickup') and b.delivery_mode='dry_run'),
  1::bigint,'un solo aviso, el de retiro, en la cola de prueba');
select pg_temp.inbox('reenvio');
select is(pg_temp.read_receipt(),'closed','el reenvío reconoce el pago previo');
select is((select count(*) from public.sales_payments where tenant_id=pg_temp.shop()),1::bigint,
  'un pago y uno solo');

-- El abono era de otra persona (R-314): el comprobante vuelve a revisión, el
-- movimiento a la pregunta del banco, y otra cartola no lo paga solo de nuevo.
select set_config('request.jwt.claims','{"sub":"ba1e0000-0000-4000-8000-000000000099","role":"authenticated"}',true),
  set_config('request.jwt.claim.sub','ba1e0000-0000-4000-8000-000000000099',true);
select is(public.online_transfer_not_arrived_v1(id,version,'recibo-no-llego')->>'changed','true','no era ese abono') from transfer_orders;
select is((select concat_ws(' ',payment_status,status,manual_payment_id is null) from transfer_orders),'pending confirmed t','el pedido vuelve a esperar');
select is((select concat_ws(' ',state,payment_id is null,waiting_bank,due) from evidence where provider_message_id='correcto'),'review t f f',
  'su comprobante vuelve a revisión');
select is((select concat_ws(' ',d.disposition,(select count(*) from public.bank_reconciliation_allocations a where a.row_id=d.row_id))
  from public.bank_reconciliation_row_decisions d join evidence e on e.bank_row_id=d.row_id where e.provider_message_id='correcto'),'pending 0',
  'y el movimiento, a la pregunta del banco');
select is((select r.order_id from public.online_transfer_reviews_internal(pg_temp.shop()) r),current_setting('transfer.order')::uuid,'el pedido avisa en Hoy que hay algo por revisar');
select set_config('request.jwt.claims','{"role":"service_role"}',true),set_config('request.jwt.claim.sub','',true);
select pg_temp.import_bank('f');
select is((select count(*) from public.online_transfer_receipts where tenant_id=pg_temp.shop() and due),0::bigint,'otra cartola no despierta el comprobante');
select is((select payment_status from transfer_orders),'pending','ni lo paga');
select * from finish();
rollback;
