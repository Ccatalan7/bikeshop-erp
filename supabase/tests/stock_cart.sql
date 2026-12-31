begin;
select no_plan();
-- Dos personas de un taller leen la misma versión. El taller de al lado no
-- debe enterarse de sus nombres, líneas, plazos ni publicaciones.
create function pg_temp.cid(n integer) returns uuid language sql immutable as $$
 select ('ca470000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.who(n integer) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.cid(n))::text,true);
 perform set_config('request.jwt.claim.sub',pg_temp.cid(n)::text,true);
end
$$;
select ok(not exists(
  select from unnest(array['anon','authenticated','service_role']) r
   where has_table_privilege(r,'public.stock_cart_lines','select,insert,update,delete')
), 'sólo se accede por RPC');
select ok(not exists(
  select from pg_proc p cross join unnest(array['anon','authenticated','service_role']) r
   where p.pronamespace='public'::regnamespace and p.proname like 'stock\_cart\_%'
     and has_function_privilege(r,p.oid,'execute') <> (r='authenticated' and right(p.proname,3)='_v1')
), 'ninguna lectura auxiliar se expone');
select is((select count(*)::int from pg_trigger where tgrelid='public.stock_cart_lines'::regclass
  and tgfoid='public.broadcast_table_changes()'::regprocedure and tgenabled='O'),2,'se difunden altas y cambios');
select is((select disposition from public.workshop_backup_policy_internal() where table_name='stock_cart_lines'),
  'exclude','recuperar un trabajo no reabre pedidos');
set local session_replication_role=replica;
insert into public.tenants(id,shop_name,owner_email,timezone,is_active)
select pg_temp.cid(n),'Taller ficticio '||n,'cart'||n||'@example.invalid','America/Santiago',true from generate_series(1,2) n;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.cid(n),'authenticated','authenticated','cart'||n||'@example.invalid','',now(),'{}','{}',now(),now()
from generate_series(11,13)n;
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
select pg_temp.cid(n),pg_temp.cid(case when n=13 then 2 else 1 end),'admin','{}',true from generate_series(11,13)n;
insert into public.suppliers(id,tenant_id,name,website) values
 (pg_temp.cid(21),pg_temp.cid(1),'Tienda de prueba','https://es.aliexpress.com'),
 (pg_temp.cid(22),pg_temp.cid(2),'Tienda de otro taller','https://aliexpress.com.example.invalid'),
 (pg_temp.cid(23),pg_temp.cid(1),'Otra tienda de prueba',null);
insert into public.products(id,tenant_id,name,sku,inventory_qty,stock_quantity,price,cost,is_active,is_service)
select pg_temp.cid(n),pg_temp.cid(case when n=32 then 2 else 1 end),'Ficha de prueba '||n,'CT-'||n,0,0,1200,500,true,false
from generate_series(31,34)n;
insert into public.stock_needs(tenant_id,need_key,label,family,by_eye,used_year,used_quarter,used_months,rhythm,
                                weekly_mean,weekly_variance,raw_weekly_mean)
values(pg_temp.cid(1),'camara:29:auto','Cámara 29 de prueba','Cámaras',false,52,13,12,'always',1,1,1);
insert into public.stock_need_products(tenant_id,product_id,need_key,sold_year,bought_on,bought_cost,supplier_id)
select pg_temp.cid(1),pg_temp.cid(n),'camara:29:auto',1,current_date,500,pg_temp.cid(21) from unnest(array[31,33])n;
insert into public.conversations(id,tenant_id,type,channel,counterparty_type)
values(pg_temp.cid(41),pg_temp.cid(1),'support','whatsapp','supplier');
set local session_replication_role=origin;
select pg_temp.who(11);
create function pg_temp.line(units integer) returns jsonb language sql as $$
 select jsonb_build_object('supplier_id',pg_temp.cid(21),'product_id',pg_temp.cid(31),'need_key','camara:29:auto',
                            'kind','need','quantity',units)
$$;
select is(public.stock_needs_v1()->'cart','[]'::jsonb,'abrir la propuesta no la guarda');
select ok((public.stock_needs_v1()#>>'{needs,0,suggest}')::int>0,'la sugerencia sigue viva');
-- Lo que se paga (20261228090000): la última compra recibida dice si a su costo
-- le falta el IVA.
create function pg_temp.sin_iva() returns text language sql as $$
 select string_agg(x->>'name',', ' order by x->>'name')
   from jsonb_array_elements(public.stock_needs_v1()->'cart_suppliers')x where (x->>'no_tax')::boolean
$$;
select is(pg_temp.sin_iva(),null,'sin compras no se dice nada del IVA');
savepoint compras;
set local session_replication_role=replica;
insert into public.purchase_invoices(id,tenant_id,invoice_number,supplier_id,supplier_name,date,status,items,subtotal,total,tax_treatment)
select pg_temp.cid(70+n),pg_temp.cid(t),'IVA-'||n,pg_temp.cid(s),'Compra de prueba',current_date-d,st,'[]'::jsonb,1000,1000,trato
  from (values(1,1,21,40,'received','tax_included'),(2,1,21,10,'paid','no_tax'),(3,1,23,5,'received','tax_included'),
              (4,1,23,1,'draft','no_tax'),(5,2,22,1,'paid','no_tax'))x(n,t,s,d,st,trato);
set local session_replication_role=origin;
select is(pg_temp.sin_iva(),'Tienda de prueba','manda la última recibida, no un borrador');
set local session_replication_role=replica;
update public.purchase_invoices set tax_treatment='tax_included' where id=pg_temp.cid(72);
set local session_replication_role=origin;
select is(pg_temp.sin_iva(),null,'si vuelve a facturar con IVA, se suma');
rollback to compras;
select is(public.stock_cart_identify_v1('123456','sku:101','CAMARA 29 X 1.75/2.35 V/AUTO 48mm')->>'need_key',
 'camara:29:auto','mismo clasificador que la lista');
-- El grupo leído se compara incluso si el taller no trabaja esa medida.
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara liviana 26x1.95 Presta 60 mm')#>>'{group,key}',
 'camara:26:francesa','un aro distinto no se oculta porque comparte válvula');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 29 válvula auto','27,5×1.90-2.25 AV')#>'{group}',
 '{"key":"camara:27.5:auto","label":"Cámara 27.5, válvula auto","family":"Cámaras","source":"variant","quote":"27,5×1.90-2.25 AV"}'::jsonb,
 'la variante manda y conserva su cita literal sin otra ficha en el taller');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 29 válvula auto','27,5×1.90-2.25 AV')->>'need_key',
 null,'el grupo ajeno a la lista no se reemplaza con el del título');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 26 y 29','29x2.10 AV')->>'match',
 'variant','la medida elegida sí reconoce la necesidad local');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 29x2.10')->>'need_key',
 null,'no suponer válvula auto');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 29x2.10')#>>'{group,key}',
 'camara:29','sin válvula aún queda dicho el aro');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 700 x 23/28C FV')#>>'{group,key}',
 'camara:700:ruta:francesa','un rango de ancho no es una lista de aros');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 700 x 35-43C FV')#>>'{group,key}',
 'camara:700:ancha:francesa','el ancho separa dos cámaras del mismo aro');
select is(public.stock_cart_identify_v1('123456','sku:102','Neumático 26','Negro')#>>'{group,missing}',
 'Ancho','el aro sin ancho no decide por omisión');
select is(public.stock_cart_identify_v1('123456','sku:102','Neumático 700x23 o 700x47','700x47C')#>>'{group,key}',
 'neumatico:700:gravel','neumático con variante explícita');
select is(public.stock_cart_identify_v1('123456','sku:102','Neumático 700x23 o 700x47','Negro')#>>'{group,ambiguous}',
 'true','el color no elige el primer ancho');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 26/27.5/29 x 2.2','AV')#>>'{group,ambiguous}',
 'true','la válvula sola no elige aro');
select is(public.stock_cart_identify_v1('123456','sku:102','Rotor 140MM 160MM 180MM','180 mm')#>>'{group,key}',
 'disco:180','diámetro elegido aunque no sea el primero');
select is(public.stock_cart_identify_v1('123456','sku:102','Rotor 140MM 160MM 180MM','Negro')#>>'{group,ambiguous}',
 'true','varios diámetros sin elección');
select is(public.stock_cart_identify_v1('123456','sku:102','Luz delantera 400 lm y luz trasera recargable')#>>'{group,ambiguous}',
 'true','no se escoge la trasera sólo porque el título la enumera');
select is(public.stock_cart_identify_v1('123456','sku:102','Luz delantera y trasera','Delantera')#>>'{group,key}',
 'luz:delantera','posición elegida');
select is(public.stock_cart_identify_v1('123456','sku:102','Juego deportivo','MS-01B')#>>'{group,key}',
 'pastillas:b01','el código se lee en el clasificador común aunque no diga pastilla');
select is(public.stock_cart_identify_v1('123456','sku:102','Rotor 140/160/180 mm','180')#>>'{group,key}',
 'disco:180','el tamaño elegido puede venir sin unidad');
select is(public.stock_cart_identify_v1('123456','sku:102','Rotor 140/160/180 mm','Rojo')#>>'{group,ambiguous}',
 'true','una lista de diámetros separados por barra no elige el primero');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara 26x1.95 Presta','29x2.20')#>>'{group,missing}',
 'Válvula','la válvula de otra medida no se traslada a la variante');
select is(public.stock_cart_identify_v1('123456','sku:102','Cámara válvula Presta','29x2.20')#>>'{group,key}',
 'camara:29:francesa','se puede completar con una válvula común del título');
select throws_ok($$select public.stock_cart_identify_v1('123456','sku:102','Pieza',repeat('x',2001))$$,
 '22023','stock_cart_invalid','el texto de la variante también tiene límite');
select is(public.stock_cart_identify_v1('123456','sku:101','pieza sin datos')->>'supplier_id',pg_temp.cid(21)::text,
 'un dominio válido permite ofrecer el proveedor del propio taller');
select throws_ok($$select public.stock_cart_save_v1(pg_temp.line(1)||jsonb_build_object('supplier_id',pg_temp.cid(22)))$$,
 '22023','stock_supplier_unknown','no se agrega a un proveedor ajeno');
select throws_ok($$select public.stock_cart_save_v1(pg_temp.line(1)||jsonb_build_object('product_id',pg_temp.cid(32)))$$,
 '22023','stock_product_unknown','no se agrega un producto ajeno');
-- Proponer no escribe nada. Encargar la sugerencia sin editar sí la vincula.
savepoint auto_request;
create temp table auto_line as
 select pg_temp.line(n.suggest)||jsonb_build_object('product_id',n.buy->>'product_id','revision',0) as line
   from public.stock_needs_now_internal(pg_temp.cid(1)) n where n.need_key='camara:29:auto';
select public.stock_cart_ask_v1(pg_temp.cid(21),jsonb_build_array((select line from auto_line)));
select is((select count(*)::int from public.stock_need_asks_open_internal(pg_temp.cid(1))),1,'la propuesta se convierte en una sola solicitud');
select throws_ok($$select public.stock_cart_ask_v1(pg_temp.cid(21),jsonb_build_array((select line from auto_line)))$$,
  'PT409','stock_cart_changed','segundo envío de la propuesta anterior');
rollback to auto_request;
select is(public.stock_cart_save_v1(pg_temp.line(3),0)#>>'{line,revision}','1','la primera persona deja tres');
select pg_temp.who(12);
select is(public.stock_cart_save_v1(pg_temp.line(7),0)->>'ok','false','dos altas del mismo artículo no se suman ni se pisan');
select is(public.stock_cart_save_v1(pg_temp.line(7),0)#>>'{line,actor_id}',pg_temp.cid(11)::text,'el conflicto dice quién');
select is(public.stock_cart_save_v1(pg_temp.line(7),0)#>>'{line,quantity}','3','y el total observado');
select is(public.stock_cart_save_v1(pg_temp.line(7)||jsonb_build_object('product_id',pg_temp.cid(33)),1)#>>'{line,revision}',
 '2','al aceptar cambia el total y la ficha');
select pg_temp.who(11);
select is(public.stock_needs_v1()#>>'{cart,0,buy,product_id}',pg_temp.cid(33)::text,'se conserva al volver y desde otra sesión');
select is(public.stock_cart_save_v1(pg_temp.line(0),1)->>'ok','false','una pantalla anterior no lo puede sacar');
select is(public.stock_cart_save_v1(pg_temp.line(0),2)#>>'{line,quantity}','0','se recuerda la exclusión');
select is(public.stock_cart_save_v1((pg_temp.line(3)-'product_id'),3)#>>'{line,quantity}','3','se puede decidir sólo la necesidad');
select pg_temp.who(13);
select is(public.stock_needs_v1()->'cart','[]'::jsonb,'el otro taller no recibe las decisiones');
select is(public.stock_cart_identify_v1('123456','sku:101','sin datos')->>'supplier_id',null,'un dominio parecido no vale');
select throws_ok($$select public.stock_cart_save_v1(pg_temp.line(7),0)$$,'22023','stock_supplier_unknown','el otro taller no cambia el pedido');
select pg_temp.who(11);
select throws_ok($$select public.stock_cart_ask_v1(pg_temp.cid(21),jsonb_build_array(pg_temp.line(3)||'{"revision":3}'))$$,
 'PT409','stock_cart_changed','no se pide lo de una lectura vieja');
create temp table solicitada as select public.stock_cart_ask_v1(pg_temp.cid(21),
  jsonb_build_array((pg_temp.line(3)-'product_id')||'{"revision":4}')) ids;
select is(public.stock_needs_v1()->'cart','[]'::jsonb,'pedido fuera del carro');
select is((public.stock_needs_v1()#>>'{needs,0,coming}')::numeric,3::numeric,'vienen tres incluso sin producto seleccionado');
select public.stock_need_ask_cancel_v1((select ids from solicitada));
select is(public.stock_needs_v1()#>>'{cart,0,quantity}','3','deshacer recupera la elección');
select is(public.stock_cart_save_v1(pg_temp.line(2)||jsonb_build_object('kind','product','product_id',pg_temp.cid(34)),0)
          #>>'{line,buy,name}','Ficha de prueba 34','se agrega un producto que no se proponía');
select throws_ok($$select public.stock_cart_remove_v1(jsonb_build_array(
 pg_temp.line(0)||jsonb_build_object('kind','product','product_id',pg_temp.cid(34),'revision',1),
 pg_temp.line(0)||'{"revision":1}'))$$,'PT409','stock_cart_changed','un retiro grupal con conflicto se revierte entero');
select is((select quantity from public.stock_cart_lines where tenant_id=pg_temp.cid(1) and kind='product'),2,'ni la primera se quitó');
select public.stock_cart_remove_v1(jsonb_build_array(
 pg_temp.line(0)||jsonb_build_object('kind','product','product_id',pg_temp.cid(34),'revision',1),
 pg_temp.line(0)||'{"revision":6}'));
select is((select sum(quantity) from public.stock_cart_open_internal(pg_temp.cid(1))),0::bigint,'se sacan juntas');

create function pg_temp.offer(v text,u int) returns jsonb language sql as $$
 select jsonb_build_object('kind','listing','supplier_id',pg_temp.cid(21),'quantity',u,'need_key','camara:29:auto',
  'listing',jsonb_build_object('item_id','123456','variant_key',v,'variant','Medida '||v,
    'title','Pieza de muestra','url','https://www.aliexpress.com/item/123456.html','pack_size',2,
    'price',500,'currency','CLP','shipping',0,'read_at',now(),'verdict',case when v='sku:101' then 'match' else 'conflict' end,
    'evidence','{"facts":[{"key":"test_size","label":"Medida","source":"photo:1","quote":"48 mm","value":48},{"key":"test_other","source":"title"}]}'::jsonb))
$$;
create function pg_temp.paid(v text,ref text,paid bool) returns jsonb language sql as $$
 select jsonb_build_array(jsonb_build_object('ref',ref,'paid',paid,'day',public.tenant_business_date(public.user_tenant_id(),now()),
    'items',jsonb_build_array(jsonb_build_object('item_id','123456','variant_key',v,'variant','Medida '||v,'packs',2))))
$$;
-- La publicación que calza ocupa el lugar de la de siempre (20261229090000).
savepoint reemplazo;
create function pg_temp.fija() returns integer language sql as $$
 select x.quantity from public.stock_cart_open_internal(pg_temp.cid(1)) x where x.kind='need' and x.need_key='camara:29:auto'
$$;
select is(public.stock_cart_save_v1(pg_temp.line(4),(select c.revision from public.stock_cart_lines c
  where c.tenant_id=pg_temp.cid(1) and c.kind='need' and not c.superseded))->>'ok','true','alguien fija cuatro de la de siempre');
select is(public.stock_cart_save_v1(pg_temp.offer('sku:102',4))->>'ok','true','otra que no calza entra igual');
select is(pg_temp.fija(),4,'y no reemplaza nada: quedan las dos a la vista');
select is(public.stock_cart_save_v1(pg_temp.offer('sku:101',4)-'listing'||jsonb_build_object('listing',(pg_temp.offer('sku:101',4)->'listing')-'pack_size'))->>'ok',
 'true','la que no dice cuántas trae tampoco');
select is(pg_temp.fija(),4,'sigue la que se fijó');
select is(public.stock_cart_save_v1(pg_temp.offer('sku:101',4),1)->>'ok','true','la misma, ahora contada');
select is(pg_temp.fija(),0,'la que calza deja en cero a la otra: no se pide el doble');
select is(public.stock_cart_save_v1(pg_temp.offer('sku:101',0),2)->>'ok','true','se saca');
select is(pg_temp.fija(),null,'y vuelve a valer lo calculado');
-- Lo que se saca es para ese pedido: a las tres semanas se propone de nuevo.
select is(public.stock_cart_save_v1(pg_temp.line(0))->>'ok','true','alguien la deja fuera');
select is(pg_temp.fija(),0,'esta vez no va');
set local session_replication_role=replica;
update public.stock_cart_lines set updated_at=now()-interval '22 days' where tenant_id=pg_temp.cid(1) and kind='need' and not superseded;
set local session_replication_role=origin;
select is(pg_temp.fija(),null,'en el pedido siguiente se propone otra vez');
select is(public.stock_cart_save_v1(pg_temp.line(3))#>>'{line,quantity}','3','y se puede fijar de nuevo');
rollback to reemplazo;
-- Dos dominios, una publicación. Números sintéticos que difieren en 2^51.
select is(public.stock_cart_item_internal('9000000000000000'),'9000000000000000',
 'fuera del rango observado no se alteran los dígitos');
savepoint regiones;
select is(public.stock_cart_save_v1(jsonb_set(pg_temp.offer('sku:101',4),
 '{listing,item_id}','"3256799813685359"'))#>>'{line,listing,item_id}','1005000000000111',
 'guardar desde EE. UU. conserva el número original');
select is(public.stock_cart_save_v1(jsonb_set(pg_temp.offer('sku:101',4),
 '{listing,item_id}','"1005000000000111"'))->>'ok','false',
 'desde Chile se encuentra la revisión anterior, no se agrega otra línea');
select is(public.stock_cart_paid_v1(jsonb_set(pg_temp.paid('sku:101','700005',true),
 '{0,items,0,item_id}','"3256799813685359"')),1,'el pago estadounidense cierra la línea original');
select is(public.stock_cart_paid_v1(jsonb_set(pg_temp.paid('sku:101','700005',true),
 '{0,items,0,item_id}','"1005000000000111"')),0,'el pago no se repite al cambiar de país');
select is(jsonb_array_length(public.stock_cart_proposals_v1(pg_temp.cid(21),jsonb_build_array(jsonb_build_object(
 'product_id',pg_temp.cid(31),'item_id','3256799813685359','variant_key','sku:101','refs',array['700005'])))),1,
 'las propuestas se recuperan con cualquiera de los dos números');
insert into public.supplier_orders (id,tenant_id,supplier_id,origin,order_ref,ordered_at,total_amount,lines_state)
values(pg_temp.cid(55),pg_temp.cid(1),pg_temp.cid(21),'mail','700005',now(),2000,'ok');
insert into public.supplier_order_lines (id,tenant_id,order_id,line_no,description,quantity,supplier_code)
values(pg_temp.cid(56),pg_temp.cid(1),pg_temp.cid(55),1,'Pieza de muestra',4,'3256799813685359');
select ok(not exists(select from public.stock_need_asks_open_internal(pg_temp.cid(1)) a
 join public.stock_cart_lines c on c.ask_id=a.ask_id where c.paid_order_ref='700005'),
 'la misma publicación en el pedido del proveedor no se duplica en tránsito');
rollback to regiones;
select is(public.stock_cart_save_v1(pg_temp.offer('sku:102',2))#>>'{line,listing,verdict}','conflict','el desacuerdo avisa sin impedir agregar');
select is(public.stock_cart_save_v1(pg_temp.offer('sku:101',6))#>>'{line,revision}','1','misma página y otra variante, otra línea');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:101','700001',false)),0,'crear o abrir no es pagar');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:103','700001',true)),0,'una medida parecida no basta');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:101','700001',true)),1,'el pago cierra sólo lo pagado');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:101','700001',true)),0,'releer la fecha no vuelve a pedir ni cierra el saldo');
select is((select quantity from public.stock_cart_open_internal(pg_temp.cid(1)) where listing->>'variant_key'='sku:101'),2,'pedido parcial conserva el resto');
select is((select quantity from public.stock_cart_open_internal(pg_temp.cid(1)) where listing->>'variant_key'='sku:102'),2,'la otra variante sigue');
select is((public.stock_needs_v1()#>>'{needs,0,coming}')::numeric,4::numeric,'dos paquetes pagados son cuatro unidades en camino');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:101','700002',true)),1,'otro pedido pagado se lee una vez');
select ok(not exists(select from public.stock_cart_open_internal(pg_temp.cid(1)) where listing->>'variant_key'='sku:101'),'al alcanzar lo decidido se retira la línea');
create temp table para_ficha as select jsonb_build_array(jsonb_build_object('product_id',pg_temp.cid(31),'item_id','123456',
  'variant_key','sku:101','refs',array['700001'])) payload;
select is(jsonb_array_length(public.stock_cart_proposals_v1(pg_temp.cid(21),(select payload from para_ficha))#>'{0,facts}'),1,
 'al recibir se propone sólo el dato con cita');
select ok(not exists(select from public.spec_facts where tenant_id=pg_temp.cid(1)),'no se escribe un dato de catálogo');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:102','700004',true)),1,'se puede comprar una variante incompatible');
select is((public.stock_needs_v1()#>>'{needs,0,coming}')::numeric,8::numeric,'lo incompatible no cubre esta necesidad');
select is(public.stock_cart_save_v1(pg_temp.line(2)||'{"kind":"product"}')#>>'{line,quantity}','2','una ficha adicional queda separada');
create temp table chat as select public.stock_cart_ask_v1(pg_temp.cid(21),
  jsonb_build_array(pg_temp.line(2)||'{"kind":"product","revision":1}'),pg_temp.cid(41)) ids;
select is((select data->>'pending_chat_id' from public.stock_cart_rows_internal(pg_temp.cid(1))
  where data->>'product_id'=pg_temp.cid(31)::text),pg_temp.cid(41)::text,'el borrador se ve y se espera el aviso de ese chat');
select is((public.stock_needs_v1()#>>'{needs,0,coming}')::numeric,8::numeric,'preparar no es enviar');
set local session_replication_role=replica;
insert into public.messages(tenant_id,conversation_id,content,type,message_direction,created_at) values
  (pg_temp.cid(1),pg_temp.cid(41),'• 2 × Ficha de prueba','text','outbound',clock_timestamp());
set local session_replication_role=origin;
select is((public.stock_needs_v1()#>>'{needs,0,coming}')::numeric,10::numeric,'al enviar sí viene');
select ok(not exists(select from public.stock_cart_open_internal(pg_temp.cid(1)) where ask_id=any((select ids from chat)::uuid[])),
 'al enviarse el mensaje sale del carro');
select public.stock_need_ask_cancel_v1(array(select ask_id from public.stock_cart_lines where paid_order_ref='700002'));
select is((public.stock_needs_v1()#>>'{needs,0,coming}')::numeric,6::numeric,'No viene descuenta también una compra pagada');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:101','700002',true)),0,'no reaparece al repetir la lectura');
insert into public.supplier_orders (id,tenant_id,supplier_id,origin,order_ref,ordered_at,total_amount,lines_state)
values(pg_temp.cid(51),pg_temp.cid(1),pg_temp.cid(21),'mail','700001',now(),2000,'ok');
insert into public.supplier_order_lines (id,tenant_id,order_id,line_no,description,quantity,supplier_code,product_id)
values(pg_temp.cid(52),pg_temp.cid(1),pg_temp.cid(51),1,'Pieza de muestra',4,'123456',pg_temp.cid(31));
select ok(not exists(select from public.stock_need_asks_open_internal(pg_temp.cid(1)) a
 join public.stock_cart_lines c on c.ask_id=a.ask_id where c.paid_order_ref='700001'),
 'el pedido del proveedor reemplaza a la compra en tránsito una sola vez');
update para_ficha set payload=jsonb_build_array(((payload->0)-'variant_key')||jsonb_build_object('box_line',pg_temp.cid(52)));
select is(jsonb_array_length(public.stock_cart_proposals_v1(pg_temp.cid(21),(select payload from para_ficha))),1,
 'la caja también recibe la propuesta del pedido con una sola variante');
insert into public.supplier_order_lines (id,tenant_id,order_id,line_no,description,quantity,supplier_code,product_id)
values(pg_temp.cid(53),pg_temp.cid(1),pg_temp.cid(51),2,'Otra opción',2,'123456',pg_temp.cid(33));
select is(public.stock_cart_proposals_v1(pg_temp.cid(21),(select payload from para_ficha)),'[]'::jsonb,
 'si el código se repite no se adivina la variante de la caja');
-- Una relación activa comprada distingue el producto del parecido del título.
set local session_replication_role=replica;
insert into public.purchase_invoices(id,tenant_id,supplier_id,invoice_number,date,status)
 values(pg_temp.cid(61),pg_temp.cid(1),pg_temp.cid(21),'CT-61',now(),'draft');
insert into public.supplier_variant_resolution_revisions(
 id,tenant_id,supplier_id,listing_id,variant_key,revision_number,state,resolution_kind,option_evidence_hash,
 option_unit_class,edge_set_hash,operation_id,request_fingerprint,decision_source,decision_evidence,decision_evidence_hash)
 values(pg_temp.cid(62),pg_temp.cid(1),pg_temp.cid(21),'123456','sku:101',1,'active','single',repeat('a',64),
 'piece',repeat('a',64),pg_temp.cid(63),repeat('a',64),'operator_confirmed','{}',repeat('a',64));
insert into public.supplier_variant_resolution_edges(
 tenant_id,revision_id,edge_ordinal,product_id,catalog_units_per_purchase,allocation_ratio,component_role)
 values(pg_temp.cid(1),pg_temp.cid(62),1,pg_temp.cid(31),1,1,'single');
insert into public.purchase_invoice_source_resolutions(
 tenant_id,purchase_invoice_id,source_line_key,source_row_index,source_document_date,supplier_resolution_revision_id,
 supplier_listing_id,supplier_variant_key,option_evidence_hash,edge_set_hash,source_order_numbers,source_title,
 option_unit_class,source_snapshot,source_snapshot_hash,source_purchase_quantity,source_line_total_minor,operation_id,
 request_fingerprint,bound_at)
 values(pg_temp.cid(1),pg_temp.cid(61),'L1',1,current_date,pg_temp.cid(62),'123456','sku:101',repeat('a',64),
 repeat('a',64),array['700001'],'Muestra','piece','{}',repeat('a',64),2,1000,pg_temp.cid(64),repeat('a',64),now());
select is(public.stock_cart_identify_v1('123456','sku:101','pieza')->>'product_id',null,'un borrador no identifica compras anteriores');
update public.purchase_invoices set status='received' where id=pg_temp.cid(61);
set local session_replication_role=origin;
select is(public.stock_cart_identify_v1('123456','sku:101','pieza')->>'product_id',pg_temp.cid(31)::text,'la misma variante comprada identifica su ficha');
select ok(public.stock_cart_identify_v1('123456','sku:101','Cámara','26x1.95 AV')
  @> '{"match":"purchase","need_key":"camara:29:auto","group":{"key":"camara:26:auto"}}'::jsonb,
  'la compra identifica la ficha sin ocultar la contradicción en la medida');
select is(public.stock_cart_identify_v1('123456','sku:102','pieza')->>'product_id',null,'no se hereda otra opción de la misma publicación');
-- Las etiquetas históricas viven en la fuente de la factura. El grafo
-- acredita la identidad sólo si las resoluciones dejan un destino único.
set local session_replication_role=replica;
update public.supplier_variant_resolution_revisions set listing_id='3256799813685359' where id=pg_temp.cid(62);
update public.purchase_invoice_source_resolutions set supplier_listing_id='3256799813685359',selected_option='Forma Z-48'
 where supplier_resolution_revision_id=pg_temp.cid(62);
set local session_replication_role=origin;
select is(public.stock_cart_identify_v1('1005000000000111','props:14:49','Muestra','  forma   Z-48 ')->>'product_id',
 pg_temp.cid(31)::text,'props encuentra sku por etiqueta completa también entre países');
select is(public.stock_cart_identify_v1('1005000000000111','sku:102','Muestra','Forma Z-48')->>'product_id',
 null,'dos sku distintos no se concilian por el nombre');
select is(public.stock_cart_identify_v1('1005000000000111','props:14:49','Muestra','Z-48')->>'product_id',
 null,'no basta parte de la etiqueta');
select is(public.stock_cart_identify_v1('1005000000000111','props:14:49','Muestra')->>'product_id',
 null,'sin etiqueta no hay identidad cruzada');
select is(public.stock_cart_identify_v1('1005000000000111','default','Muestra','Forma Z-48')->>'product_id',
 null,'la compra no se hereda sin una clave de variante');
set local session_replication_role=replica;
insert into public.supplier_variant_resolution_revisions(
 id,tenant_id,supplier_id,listing_id,variant_key,revision_number,state,resolution_kind,option_evidence_hash,
 option_unit_class,edge_set_hash,operation_id,request_fingerprint,decision_source,decision_evidence,decision_evidence_hash)
 values(pg_temp.cid(65),pg_temp.cid(1),pg_temp.cid(21),'1005000000000111','sku:103',1,'active','single',repeat('b',64),
 'piece',repeat('b',64),pg_temp.cid(66),repeat('b',64),'operator_confirmed','{}',repeat('b',64));
insert into public.supplier_variant_resolution_edges(
 tenant_id,revision_id,edge_ordinal,product_id,catalog_units_per_purchase,allocation_ratio,component_role)
 values(pg_temp.cid(1),pg_temp.cid(65),1,pg_temp.cid(33),1,1,'single');
insert into public.purchase_invoice_source_resolutions(
 tenant_id,purchase_invoice_id,source_line_key,source_row_index,source_document_date,supplier_resolution_revision_id,
 supplier_listing_id,supplier_variant_key,option_evidence_hash,edge_set_hash,source_order_numbers,source_title,selected_option,
 option_unit_class,source_snapshot,source_snapshot_hash,source_purchase_quantity,source_line_total_minor,operation_id,
 request_fingerprint,bound_at)
 values(pg_temp.cid(1),pg_temp.cid(61),'L2',2,current_date,pg_temp.cid(65),'1005000000000111','sku:103',repeat('b',64),
 repeat('b',64),array['700001'],'Otra muestra','Forma Z-48','piece','{}',repeat('b',64),2,1000,pg_temp.cid(67),repeat('b',64),now());
set local session_replication_role=origin;
select is(public.stock_cart_identify_v1('1005000000000111','props:14:49','Muestra','Forma Z-48')->>'product_id',
 null,'igual etiqueta y destinos distintos en el historial no eligen una ficha');
set local session_replication_role=replica;
update public.supplier_variant_resolution_revisions set resolution_kind='composite' where id=pg_temp.cid(65);
update public.supplier_variant_resolution_edges set allocation_ratio=0.5 where revision_id=pg_temp.cid(65);
insert into public.supplier_variant_resolution_edges(
 tenant_id,revision_id,edge_ordinal,product_id,catalog_units_per_purchase,allocation_ratio,component_role)
 values(pg_temp.cid(1),pg_temp.cid(65),2,pg_temp.cid(34),1,0.5,'second');
update public.products set is_active=false where id=pg_temp.cid(34);
set local session_replication_role=origin;
select is(public.stock_cart_identify_v1('1005000000000111','props:14:49','Muestra','Forma Z-48')->>'product_id',
 null,'una opción de dos fichas tampoco se descarta para favorecer la coincidencia simple');
select is(public.stock_cart_identify_v1('1005000000000111','sku:103','Muestra','Forma Z-48')->>'product_id',
 null,'aunque una ficha del juego esté archivada, la otra no representa el juego');
select pg_temp.who(13);
select is(public.stock_cart_proposals_v1(pg_temp.cid(21),(select payload from para_ficha)),'[]'::jsonb,'no se filtran las fotos de otra compra');
select is(public.stock_cart_paid_v1(pg_temp.paid('sku:102','700003',true)),0,'el vecino no cierra pedidos ajenos');
select set_config('request.jwt.claims','{}',true),set_config('request.jwt.claim.sub','',true);
select throws_ok($$select public.stock_cart_save_v1(pg_temp.line(1))$$,'42501','stock_needs_forbidden','sin sesión no se escribe');
select * from finish();
rollback;
