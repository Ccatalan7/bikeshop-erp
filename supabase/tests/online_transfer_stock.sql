-- Datos inventados. La cola sólo existe dentro de la transacción de prueba.
-- No se habilita el worker, ni se invoca ninguna función externa.
begin;
select no_plan();
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);

create function pg_temp.t() returns uuid language sql immutable as $$
 select 'a1790000-0000-4000-8000-000000000001'::uuid
$$;
insert into public.tenants(id,shop_name,is_active) values(pg_temp.t(),'Tienda de prueba',true);
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,
    raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values ('a1790000-0000-4000-8000-000000000099','authenticated','authenticated',
    'equipo@example.invalid','',now(),'{}','{}',now(),now());
delete from public.user_profiles where user_id='a1790000-0000-4000-8000-000000000099';
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
values('a1790000-0000-4000-8000-000000000099',pg_temp.t(),'admin','{}',true);
select set_config('request.jwt.claims',
  '{"sub":"a1790000-0000-4000-8000-000000000099","role":"authenticated"}',true);
select set_config('request.jwt.claim.sub','a1790000-0000-4000-8000-000000000099',true);
insert into public.products(id,tenant_id,name,sku,price,website_price,cost,tax_rate,product_type,
  is_service,purchase_treatment,track_stock,inventory_qty,stock_quantity,
  min_stock_level,max_stock_level,is_active,is_published,show_on_website)
values ('a1790000-0000-4000-8000-000000000011',pg_temp.t(),'Cámara','TX-001',11900,11900,3000,
        19,'product',false,'inventory',true,1,1,0,10,true,true,true);
insert into public.website_settings(tenant_id,key,value)
select pg_temp.t(),'payment_transfer_'||k,case k
  when 'contact_email' then 'pagos@example.invalid' when 'bank_name' then 'Banco del editor'
  when 'account_number' then '00001234' when 'confirmed_subject' then 'Su pedido está confirmado'
  else 'Texto '||k end
from unnest(array['bank_name','account_type','account_number','account_holder','rut','contact_email',
  'checkout','received_subject','received_body','confirmed_subject','confirmed_body',
  'missing_subject','missing_body','paid_subject','paid_body','ready_subject','ready_body']) k
on conflict(tenant_id,key) do update set value=excluded.value;

create function pg_temp.checkout() returns jsonb language plpgsql as $$
declare j jsonb;
begin
  perform set_config('request.jwt.claims','{}',true);
  perform set_config('request.jwt.claim.sub','',true);
  j:=public.create_public_online_order_with_access(jsonb_build_object(
    'tenant_id',pg_temp.t(),'checkout_idempotency_key',gen_random_uuid(),
    'customer_email','cliente@example.invalid','customer_name','Cliente Prueba',
    'delivery_type','pickup','payment_method','transfer'),
    '[{"product_id":"a1790000-0000-4000-8000-000000000011","quantity":1}]');
  perform set_config('request.jwt.claims',
    '{"sub":"a1790000-0000-4000-8000-000000000099","role":"authenticated"}',true);
  perform set_config('request.jwt.claim.sub','a1790000-0000-4000-8000-000000000099',true);
  return j;
end $$;
create temp table checkouts(k text primary key,j jsonb);
create function pg_temp.oid_for(k text) returns uuid language sql stable as $$
  select (j->>'order_id')::uuid from pg_temp.checkouts c where c.k=$1
$$;
create function pg_temp.notice() returns jsonb language sql as $$
  select public.get_public_online_order_by_access_token(j->>'access_token')->'order'
    from pg_temp.checkouts where k='first'
$$;
create temp view email as select * from public.transactional_email_outbox
  where tenant_id=pg_temp.t() and order_id=pg_temp.oid_for('first');
create function pg_temp.action(notify boolean default false) returns jsonb language sql as $$
  select public.confirm_online_order_stock_v1(pg_temp.oid_for('first'),$1)
$$;
create function pg_temp.today_at(elapsed interval) returns text language sql as $$
  select f.kind from public.online_transfer_stock s
    cross join lateral public.agent_today_transfers_internal(s.tenant_id,auth.uid(),s.confirmed_at+$1) f
   where s.order_id=pg_temp.oid_for('first') and f.data#>>'{web,id}'=s.order_id::text
$$;

-- En qué va el pedido, como lo dicen la lista, el chat y el asistente.
create function pg_temp.step() returns text language sql as $$
  select concat_ws(' · ', public.online_order_step_internal(o),
      (select w.kind from public.online_orders_waiting_v1() w where w.order_id=o.id),
      (select r.status from public.assistant_reference_rows_internal_v1(pg_temp.t(),
         '["ai.read.sales"]'::jsonb,
         jsonb_build_array(jsonb_build_object('kind','onlineOrder','id',o.id))) r))
    from public.online_orders o where o.id=pg_temp.oid_for('first')
$$;

select ok(not has_function_privilege('anon','public.confirm_online_order_stock_v1(uuid,boolean)','execute')
  and not has_function_privilege('authenticated','public.online_transfer_reserve_internal(public.online_orders)','execute')
  and not has_table_privilege('authenticated','public.online_transfer_stock','update'),
  'nadie escribe la confirmación desde el cliente');
select is(public.online_transfer_mode_internal(pg_temp.t()),'shadow','una tienda parte en sombra');
select ok(not (public.get_public_checkout_capabilities(pg_temp.t()) ? 'transferNotice'),
    'en sombra el checkout no cambia');
insert into checkouts values('first',pg_temp.checkout());
select ok((select shadow_at is not null and shadow_missing='[]'::jsonb and confirmed_at is null
    from public.online_transfer_stock where order_id=pg_temp.oid_for('first')),
    'la sombra entiende la reserva de la última unidad y no confirma');
select is(pg_temp.action(),'{"active":false}'::jsonb,'sin botón activo en sombra');
select is((select count(*) from public.agent_today_transfers_internal(pg_temp.t(),auth.uid(),now())),0::bigint,
    'la sombra no agrega pendientes');
select is(pg_temp.step(),'Esperando transferencia · Esperando transferencia','en sombra espera la plata, como siempre');
select ok(not (pg_temp.notice() ? 'transferNotice') and not (select render_payload ? 'transfer' from email),
    'la recepción sigue intacta en sombra');
insert into public.online_transfer_settings values(pg_temp.t(),'off');
select is(pg_temp.action(),'{"active":false}'::jsonb,'el interruptor apaga también la escritura');
update public.online_transfer_settings set mode='live' where tenant_id=pg_temp.t();
select ok(public.get_public_checkout_capabilities(pg_temp.t())->>'transferNotice'='Texto checkout'
    and public.get_public_checkout_capabilities(pg_temp.t())::text not like '%00001234%',
    'el checkout recibe la explicación del editor sin la cuenta');
-- Quien compró antes de encender ya tiene la cuenta: su página la sigue
-- mostrando y el reloj no le escribe. En Hoy espera que alguien confirme.
select ok((select waiting_since is null and clock_at is null from public.online_transfer_stock
   where order_id=pg_temp.oid_for('first')),'el reloj no toca el pedido de antes');
select ok(not (pg_temp.notice() ? 'transferNotice'),'su página sigue mostrando la cuenta');
select is((select kind from public.agent_today_transfers_internal(pg_temp.t(),auth.uid(),clock_timestamp())),
   'web_stock','Hoy incluye pendientes que ya existían al encender');
-- WEB-26-00027 (2026-12-23): Hoy lo sabía y los demás decían «Confirmado».
select is(pg_temp.step(),'Por confirmar · web_stock · Por confirmar','sin confirmar, todos dicen que está por confirmar');
select ok(not has_function_privilege('anon','public.online_orders_waiting_v1()','execute')
  and not has_function_privilege('authenticated','public.online_transfer_waits_internal(uuid)','execute')
  and not has_function_privilege('authenticated','public.online_order_step_internal(public.online_orders)','execute'),
  'la lista pregunta por su propio taller');
savepoint outsider;
select set_config('request.jwt.claims','{"sub":"a1790000-0000-4000-8000-0000000000ff","role":"authenticated"}',true);
select set_config('request.jwt.claim.sub','a1790000-0000-4000-8000-0000000000ff',true);
select throws_ok('select * from public.online_orders_waiting_v1()','42501',null,'y sólo contesta a su equipo');
rollback to outsider;
savepoint before_live;
insert into public.transactional_email_settings(tenant_id,enabled,delivery_mode,from_name,from_email)
  values(pg_temp.t(),true,'send','Prueba','tienda@example.invalid')
  on conflict(tenant_id) do update set enabled=true,delivery_mode='send',
      from_name=excluded.from_name,from_email=excluded.from_email;
select ok(pg_temp.action()->>'confirmed_at' is not null
   and pg_temp.notice()->>'transferNotice'='Texto confirmed_body','y confirmarlo le avisa que hay stock');
rollback to before_live;
-- Desde aquí, el mismo pedido comprado con las transferencias encendidas.
update public.online_transfer_stock set waiting_since=clock_timestamp() where order_id=pg_temp.oid_for('first');
select ok((public.agent_today_v1()->'items') @> '[{"kind":"web_stock","group":"first"}]',
    'también en el RPC real de Hoy');
select ok(pg_temp.notice()->>'transferNotice'='Texto received_body' and not (pg_temp.notice() ? 'transferDetails'),
    'antes de confirmar, sólo la recepción del editor');
select is(pg_temp.action()->>'error','email_unavailable','en modo de prueba sigue esperando confirmación');
select is((select count(*) from email),1::bigint,'sin correo adicional si la cola no despacha');
insert into public.transactional_email_settings(tenant_id,enabled,delivery_mode,from_name,from_email)
  values(pg_temp.t(),true,'send','Prueba','tienda@example.invalid')
  on conflict(tenant_id) do update set enabled=true,delivery_mode='send',
      from_name=excluded.from_name,from_email=excluded.from_email;

savepoint shortage;
update public.online_order_inventory_reservations set reserved_at=now()-interval '2 hours',
    expires_at=now()-interval '1 hour' where order_id=pg_temp.oid_for('first');
select public.expire_online_order_inventory_reservations(pg_temp.t(),100);
insert into checkouts values('last',pg_temp.checkout());
select is((select render_payload#>>'{transfer,body}' from public.transactional_email_outbox
   where order_id=pg_temp.oid_for('last') and message_kind='order_received'),
   'Texto received_body','una compra nueva recibe el texto del editor');
select ok(pg_temp.action()->'missing' @> '[{"name":"Cámara","quantity":1,"stock":1}]'
   and jsonb_array_length(pg_temp.action()->'missing')=1,'otro pedido tomó la unidad');
-- El sistema decía que falta y había más en el estante: contar lo destraba.
savepoint counted;
select is(public.catalog_correct_stock_v1(pg_temp.t(),jsonb_build_array(jsonb_build_object(
    'product_id',pg_temp.action()#>>'{missing,0,product_id}',
    'seen',(pg_temp.action()#>>'{missing,0,stock}')::integer,'count',2)))->>'adjusted','1',
   'contar el estante corrige la ficha desde el pedido');
select ok(pg_temp.action()->>'confirmed_at' is not null,'y se confirma con lo que hay');
select lives_ok($$select public.confirm_online_order_payment(pg_temp.oid_for('first'),'PRUEBA-ESTANTE',clock_timestamp())$$,
   'el pago tampoco se frena');
rollback to counted;
select is((select count(*) from email),1::bigint,'el faltante nunca confirma ni avisa solo');
select ok(pg_temp.action(true)->>'notified_at' is not null,'se puede avisar de la falta');
select pg_temp.action(true);
select is((select count(*) from email where message_kind='transfer_stock_missing'
   and not (render_payload->'transfer' ? 'accountNumber')),1::bigint,'aviso sin cuenta ni duplicados');
select is(pg_temp.notice()->>'transferNotice','Texto missing_body','el pedido también avisa al cliente');
rollback to shortage;

select ok(pg_temp.action(true)->>'confirmed_at' is null,'avisar un faltante resuelto no autoriza cobrar');
select ok(pg_temp.action()->>'confirmed_at' is not null,'confirma la última unidad reservada por el propio pedido');
select pg_temp.action();
select is((select count(*) from email where message_kind='transfer_stock_confirmed'),1::bigint,'doble clic, un aviso');
select ok((select subject like 'Su pedido está confirmado · WEB-%'
   and reply_to_email='pagos@example.invalid' and render_payload#>>'{transfer,bankName}'='Banco del editor'
   and render_payload#>>'{transfer,contactEmail}'=reply_to_email
   from email where message_kind='transfer_stock_confirmed'),'asunto, banco y comprobante salen del editor');
update public.website_settings set value='Otra cuenta' where tenant_id=pg_temp.t() and key='payment_transfer_account_number';
select is(pg_temp.notice()#>>'{transferDetails,accountNumber}','00001234','la página conserva la cuenta del correo');
select is(pg_temp.step(),'Esperando transferencia · web_transfer · Esperando transferencia','confirmado, ya espera al cliente');
select is(pg_temp.today_at('23 hours 59 minutes 59 seconds'),null::text,'antes de 24 horas no molesta');
select is(pg_temp.today_at('24 hours'),'web_transfer','el plazo comienza al confirmar');
select ok(public.agent_today_v1()->>'next_transfer_at' is not null,'Hoy conoce el siguiente vencimiento');
savepoint shipped;
update public.online_orders set delivery_type='shipping' where id=pg_temp.oid_for('first');
select public.confirm_online_order_payment(pg_temp.oid_for('first'),'PRUEBA-DESPACHO',clock_timestamp());
select is((select array_agg(message_kind order by created_at) from email),
   array['order_received','transfer_stock_confirmed','payment_confirmed'],'un despacho pagado avisa el pago');
select is((select status from public.online_orders where id=pg_temp.oid_for('first')),'confirmed',
   'y sigue por preparar');
select is(pg_temp.step(),'Por preparar · Por preparar','pagado, le toca al taller prepararlo');
rollback to shipped;
select public.confirm_online_order_payment(pg_temp.oid_for('first'),'PRUEBA-ABONO',clock_timestamp());
select public.confirm_online_order_payment(pg_temp.oid_for('first'),'PRUEBA-ABONO',clock_timestamp());
select is((select status from public.online_orders where id=pg_temp.oid_for('first')),
   'ready_for_pickup','retiro pagado a mano');
select is(pg_temp.step(),'Para retirar · Para retirar','pagado y visto, espera que lo retiren');
select is((select array_agg(message_kind order by created_at) from email),
   array['order_received','transfer_stock_confirmed','ready_for_pickup'],
   'al pagar un retiro sale un solo correo, el de listo');
select is(pg_temp.today_at('25 hours'),null::text,'pagado sale de las transferencias sin llegar');
select is(pg_temp.notice()->>'transferNotice','Texto ready_body','al pagar ya no pide transferir');
-- El RPC sólo toma mensajes. Ningún trabajador externo ve este cambio sin commit.
insert into public.transactional_email_worker_runtime(singleton,tenant_id,enabled,delivery_mode)
  values(true,pg_temp.t(),true,'send')
  on conflict(singleton) do update set tenant_id=excluded.tenant_id,enabled=true,delivery_mode='send';
select is((select count(*) from public.claim_transactional_email_outbox_for_tenant(
     pg_temp.t(),'solo-prueba','send',10,120) b where b.order_id=pg_temp.oid_for('first')),
   1::bigint,'si el cliente ya pagó sólo queda para enviar el retiro');
select is((select state from email where message_kind='transfer_stock_confirmed'),
   'suppressed','un reintento no vuelve a pedir dinero');
select * from finish();
rollback;
