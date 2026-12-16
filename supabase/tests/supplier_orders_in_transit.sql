begin;
select no_plan();

-- Las compras existen para el ERP desde que se piden (20261216104123).
--
-- Lo fuerte: de los correos de un proveedor sale el pedido con sus líneas sólo
-- si suman lo que el correo declara; cada señal (listo, factura, despacho,
-- entrega) cae en el pedido que le toca; la compra registrada lo cierra al
-- recibirla, y nada de esto crea una compra, mueve stock ni escribe un asiento.
--
-- Nombres, códigos, folios y montos son inventados. Los datos se siembran con
-- los disparadores dormidos (`replica`).

set local timezone = 'UTC';
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- ---------------------------------------------------------------------------
-- 1. Quién puede qué
-- ---------------------------------------------------------------------------

select is((select string_agg(t || ' ' || r || ' ' || p, ', ' order by t, r, p)
     from unnest(array['supplier_orders', 'supplier_order_lines', 'supplier_order_events',
                       'supplier_order_reads']) t
    cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
    where has_table_privilege(r, 'public.' || t, p)),
  'supplier_order_events authenticated SELECT, supplier_order_lines authenticated SELECT, supplier_orders authenticated SELECT',
  'el equipo sólo lee los pedidos; nadie más los toca');

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array[
       'supplier_order_clean_text_internal(text)', 'supplier_order_lines_read_internal(text)',
       'supplier_order_mail_read_internal(text, text)', 'supplier_order_freight_read_internal(text, text)',
       'supplier_order_supplier_by_name_internal(uuid, text)',
       'supplier_order_save_internal(uuid, uuid, text, timestamptz, jsonb)',
       'supplier_order_pick_internal(uuid, uuid, timestamptz, text[], text)',
       'supplier_orders_settle_internal(uuid)', 'supplier_orders_settle_all_v1()',
       'supplier_order_json_internal(public.supplier_orders)', 'supplier_orders_in_transit_internal(uuid)',
       'supplier_orders_in_transit_v1()', 'supplier_order_close_v1(uuid, text, text)',
       'record_supplier_portal_orders_v1(uuid, jsonb)']) f
    cross join unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'record_supplier_portal_orders_v1(uuid, jsonb): authenticated, supplier_order_close_v1(uuid, text, text): authenticated, supplier_orders_in_transit_v1(): authenticated',
  'la app sólo alcanza los tres comandos, y nadie sin sesión');

-- ---------------------------------------------------------------------------
-- 2. Leer el correo de un pedido
-- ---------------------------------------------------------------------------

-- Código / cantidad / producto / unitario / total, cada uno en su línea.
create temp table f_codigo as select public.supplier_order_mail_read_internal(
  'Hemos recibido su pedido #700101 / tienda.example', E'Pedido Ingresado\n\nHemos recibido su orden #700101 .\n\nCliente\nTALLER PRUEBA (76000001-1)\n\nCódigo\nCant.\nProducto\nPrecio\nTotal\n\nK100\n2\nCandado Espiral 180cm\n$3.000\n$6.000\n\nK200\n1\nHorquilla 27.5 120mm 9x100mm\n$90.000\n$90.000\n\nNeto\n$96.000\n\nIVA (19%)\n$18.240\n\nTotal\n$114.240\n\nCuenta Corriente: 11-22222-3') as r;
select is((select r - 'lines' from f_codigo),
  '{"kind": "ordered", "ref": "700101", "net": 96000, "tax": 18240, "total": 114240, "lines_state": "ok"}'::jsonb,
  'código, cantidad, producto y precios en líneas separadas: el pedido y sus totales');
select is((select r->'lines' from f_codigo),
  '[{"code": "K100", "quantity": 2, "description": "Candado Espiral 180cm", "unit": 3000, "total": 6000},
    {"code": "K200", "quantity": 1, "description": "Horquilla 27.5 120mm 9x100mm", "unit": 90000, "total": 90000}]'::jsonb,
  'y sus dos líneas');

-- Producto / código / cantidad / precio, sin signo de pesos.
create temp table f_nombre as select public.supplier_order_mail_read_internal(
  'Pedido Web Nro. 800202', E'Confirmación del pedido # 800202\n\nNombre\n\nCódigo\n\nCant\n\n%D\n\nPrec\n\nPIÑON CASSETTE 7V 12-32 (EN BOLSA)\nS100\n6\n5024\n\nPIÑON 14-28T\n18700\n10\n4990\n\nNeto\n\n80044\n\nIVA\n\n15208\n\nTOTAL\n\n95252\n\nFecha de ingreso\n\n18-11-2026 12:39:14') as r;
select is((select r->'lines' from f_nombre),
  '[{"code": "S100", "quantity": 6, "description": "PIÑON CASSETTE 7V 12-32 (EN BOLSA)", "unit": 5024, "total": 30144},
    {"code": "18700", "quantity": 10, "description": "PIÑON 14-28T", "unit": 4990, "total": 49900}]'::jsonb,
  'producto antes que el código, con el total calculado');
select is((select r->>'lines_state' from f_nombre), 'ok', 'y cuadra con el neto');

-- Producto / cantidad / total de la línea, con «pedido completo» en el asunto.
create temp table f_tienda as select public.supplier_order_mail_read_internal(
  'Tu pedido en Bodega Sur ya está completo', E'Gracias por tu compra\n\n[Pedido #9001] (14 diciembre, 2026)\n\nProducto\nCantidad\nPrecio\n\nPIÑON ATORNILLADO 8V 13-34T\n\n2\n\n$ 25.750\n\nGUIA FRENO CURVA 90°\n\n50\n\n$ 16.500\n\nSubtotal:\n$ 42.250\n\nEnvío:\nDespacho a coordinar\n\nIVA:\n$ 8.027\n\nMétodos de pago:\nTransferencia bancaria\n\nTotal:\n$ 50.277') as r;
select is((select r - 'lines' from f_tienda),
  '{"kind": "ready", "ref": "9001", "net": 42250, "tax": 8027, "total": 50277, "lines_state": "ok"}'::jsonb,
  'una tienda que no escribe códigos, y el número del pedido en el cuerpo');
select is((select r->'lines'->1 from f_tienda),
  '{"quantity": 50, "description": "GUIA FRENO CURVA 90°", "unit": 330.00, "total": 16500}'::jsonb,
  'el unitario sale del total de la línea');

-- Todo en una línea, con un nombre partido y letras rotas por la codificación.
create temp table f_linea as select public.supplier_order_mail_read_internal(
  'Notificacion de Orden de Pedido:33001', E'Rut 76.000.001-1\nTransportista Transportes Prueba\n\nCodigo Nombre Producto Cantidad Precio Total\n20001 Camara 26x1.95/2.20 Valvula de Auto 48mm 8 $ 1.850 $ 14.800\n20002 Juego Manillas de cambio freno 2f-alloy, 7 Vel. for v-brake 2 $ 23.900 $\n47.800\n20003 Juego de DirecciÃ³n Semi-integrado 5 $ 2.995 $ 14.975\nTOTAL NETO $ 77.575\nDESCUENTO (10 %) $ 7.757\nNETO DESCUENTO $ 69.818\nIVA $ 13.265\nTOTAL $ 83.083\n\nPronto estaremos en contacto') as r;
select is((select jsonb_agg(l->'quantity') from f_linea, jsonb_array_elements(r->'lines') l), '[8, 2, 5]'::jsonb,
  'un nombre partido en dos renglones sigue siendo una línea');
select is((select r->'lines'->2->>'description' from f_linea), 'Juego de Dirección Semi-integrado',
  'las letras rotas vuelven a su forma');
select is((select r - 'lines' from f_linea),
  '{"kind": "ordered", "ref": "33001", "net": 69818, "tax": 13265, "total": 83083, "lines_state": "ok"}'::jsonb,
  'las líneas suman el neto antes del descuento, y el neto que vale es el de después');

-- La misma tabla pegada, como la guardaba el lector antiguo, con el teléfono
-- justo antes del encabezado.
create temp table f_pegada as select public.supplier_order_mail_read_internal(
  'Notificacion de Orden de Pedido:32001',
  'Fono 2900000520Condicion PagoContadoTransportistaDespacho 17CodigoNombre ProductoCantidadPrecioTotal20001Piñon 9 Vel. 11-40T en Caja 1$ 12.900$ 12.90020002Camara 26x1,95 Caja 50 unidades 10$ !' || E'\n2.000$\n20.000TOTAL NETO$ 32.900DESCUENTO (0 %)$ 0NETO DESCUENTO$ 32.900IVA$ 6.251TOTAL$ 39.151Pronto') as r;
select is((select r from f_pegada),
  '{"kind": "ordered", "ref": "32001", "net": 32900, "tax": 6251, "total": 39151, "lines_state": "ok",
    "lines": [{"code": "20001", "quantity": 1, "description": "Piñon 9 Vel. 11-40T en Caja", "unit": 12900, "total": 12900},
              {"code": "20002", "quantity": 10, "description": "Camara 26x1,95 Caja 50 unidades", "unit": 2000, "total": 20000}]}'::jsonb,
  'la tabla pegada se corta por sus montos, y lo de antes del encabezado no es un código');

-- Si las líneas no suman lo declarado, se guardan y se dice.
select is((select r->>'lines_state' from (select public.supplier_order_mail_read_internal(
  'Pedido Web Nro. 800203', E'PIÑON 14-28T\n18700\n1\n4990\n\nNeto\n\n99000\n\nTOTAL\n\n117810') as r) s),
  'mismatch', 'un pedido que no cuadra lo dice');

select is(public.supplier_order_mail_read_internal('Llegó lo nuevo, asegura tu stock', E'Pide hoy\n$5.000'), null,
  'una promoción no es un pedido');
select is(public.supplier_order_mail_read_internal('¡Compra más, paga menos!', 'Pedido mínimo $50.000'), null,
  'ni una oferta que nombra pedidos');

select is(public.supplier_order_mail_read_internal('Pedido Facturado 800202',
    E'Pedido Nro 800202 Facturado.\nMonto total del pedido: 95.252 CLP'),
  '{"kind": "invoiced", "ref": "800202", "total": 95252}'::jsonb, 'un pedido facturado, por su número');
select is(public.supplier_order_mail_read_internal('Documento Tributario Electronico Nro 53001 de Rodados SpA',
    E'Folio: 53001\nTipo: 33 - Factura Electrónica\nFecha Emision: 2026-12-03'),
  '{"kind": "invoiced", "folio": "53001"}'::jsonb, 'una factura electrónica, por su folio');
select is(public.supplier_order_mail_read_internal('Envío de Documento Electrónico',
    E'De\n:\nRODADOS LIMITADA\n\nFolio\n:\n146001\n\nMonto\n:\n$ 157.195\n\nFecha\n:\n26-11-2026'),
  '{"kind": "invoiced", "folio": "146001", "total": 157195}'::jsonb, 'o por folio y monto');
select is(public.supplier_order_mail_read_internal('Tu pedido M700101 está listo',
    E'Tu pedido M700101 estÃ¡ listo.\nM700101 Â· nota de venta 298001\nTransportista'),
  '{"kind": "ready", "ref": "700101", "other_refs": ["298001"], "lines": [], "lines_state": "none"}'::jsonb,
  'un pedido listo, con el otro número que le pone el proveedor');

-- ---------------------------------------------------------------------------
-- 3. Leer el aviso del transporte
-- ---------------------------------------------------------------------------

select is(public.supplier_order_freight_read_internal('DESPACHO DE ORDEN DE FLETE - DESTINATARIO',
    E'Se ha creado una solicitud de envío\n\nNúmero de Solicitud:\n285000001\n\nCreador de la solicitud:\nRODADOS DEL VALLE LTDA\n\nForma de Pago:\nPOR PAGAR $8,910\n\nCantidad de bultos:\n1\n'),
  '{"kind": "shipped", "freight_order": "285000001", "sender": "RODADOS DEL VALLE LTDA", "due": 8910, "packages": 1}'::jsonb,
  'el despacho: número, quién manda, cuánto cobra');
select is(public.supplier_order_freight_read_internal('Envío en camino, realiza el pago ahora',
    E'tu envío será entregado hoy en ALVAREZ\n\nNúmero de envío:\n\n285000001\n\nEnviado por:\nRODADOS DEL VALLE LTDA\n\nValor del envío:\n8910\n'),
  '{"kind": "out_for_delivery", "freight_order": "285000001", "sender": "RODADOS DEL VALLE LTDA", "due": 8910}'::jsonb,
  'el reparto del día');
select is(public.supplier_order_freight_read_internal('Tu envío fue entregado 😎',
    E'¡null, entregamos tu envío!\n\nN° de orden: 285000001\n\nEnviado por RODADOS DEL VALLE LTDA\n\nRecibido por:\nPERSONA PRUEBA .\n\nFecha de entrega:\n27-11-2026\n'),
  '{"kind": "delivered", "freight_order": "285000001", "sender": "RODADOS DEL VALLE LTDA", "received_by": "PERSONA PRUEBA"}'::jsonb,
  'la entrega y quién la recibió');
select is(public.supplier_order_freight_read_internal('¡Tu pedido n° 3780000001 será entregado hoy! 🚚',
    E'Hola\nTu pedido de TIENDA LEJANA , Nº 3780000001, será entregado en Alvarez')->>'kind', 'out_for_delivery',
  '«será entregado hoy» todavía no es entregado');
select is(public.supplier_order_freight_read_internal('¡Tu pedido N° 3780000001 ha sido entregado! 🙌',
    E'Hola\nTu pedido de TIENDA LEJANA Nº 3780000001 , ha sido entregado') - 'kind',
  '{"freight_order": "3780000001", "sender": "TIENDA LEJANA"}'::jsonb, 'otro transporte, con el nombre en la frase');

-- ---------------------------------------------------------------------------
-- 4. Un taller, sus proveedores y su correo
-- ---------------------------------------------------------------------------

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7a0000-0000-4000-8000-000000000001', 'Taller En Camino', 'camino@example.invalid', 'America/Santiago', true),
  ('5e7a0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5e7a0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-camino@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('5e7a0000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'equipo-otro@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in (
  '5e7a0000-0000-4000-8000-000000000091', '5e7a0000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7a0000-0000-4000-8000-000000000091', '5e7a0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7a0000-0000-4000-8000-000000000092', '5e7a0000-0000-4000-8000-000000000002', 'admin', '{}', true);

set local session_replication_role = replica;

insert into public.suppliers (id, tenant_id, name, legal_name, aliases, is_active) values
  ('5e7a0000-0000-4000-8000-000000000021', '5e7a0000-0000-4000-8000-000000000001', 'Valle', 'Comercializadora Rodados del Valle Limitada', '{}', true),
  ('5e7a0000-0000-4000-8000-000000000022', '5e7a0000-0000-4000-8000-000000000001', 'Cumbre', 'Repuestos Cumbre SpA', '{}', true),
  ('5e7a0000-0000-4000-8000-000000000023', '5e7a0000-0000-4000-8000-000000000001', 'Portal Mudo', 'Importadora Mudo S.A.', '{}', true),
  ('5e7a0000-0000-4000-8000-000000000024', '5e7a0000-0000-4000-8000-000000000001', 'Dominios', null, '{}', true),
  ('5e7a0000-0000-4000-8000-000000000029', '5e7a0000-0000-4000-8000-000000000002', 'Valle', 'Comercializadora Rodados del Valle Limitada', '{}', true);

insert into public.products (id, tenant_id, name, sku, supplier_code, supplier_id, inventory_qty) values
  ('5e7a0000-0000-4000-8000-000000000031', '5e7a0000-0000-4000-8000-000000000001', 'Cámara 26 auto', '20001', null, '5e7a0000-0000-4000-8000-000000000021', 3),
  ('5e7a0000-0000-4000-8000-000000000032', '5e7a0000-0000-4000-8000-000000000001', 'Manillas 7v', 'BARRA-555', null, '5e7a0000-0000-4000-8000-000000000021', 0),
  -- El mismo número en el catálogo de otro proveedor: no es la misma pieza.
  ('5e7a0000-0000-4000-8000-000000000033', '5e7a0000-0000-4000-8000-000000000001', 'Aceite de otro proveedor', '20003', null, '5e7a0000-0000-4000-8000-000000000022', 9),
  -- El código de barras en el SKU y el del proveedor aparte.
  ('5e7a0000-0000-4000-8000-000000000034', '5e7a0000-0000-4000-8000-000000000001', 'Cadena 8 vel', 'BARRA-777', '16002', '5e7a0000-0000-4000-8000-000000000023', 0),
  -- Dos fichas con el mismo código: decide el nombre completo.
  ('5e7a0000-0000-4000-8000-000000000035', '5e7a0000-0000-4000-8000-000000000001', 'Candado Espiral 120cm', 'BARRA-801', 'K100', '5e7a0000-0000-4000-8000-000000000022', 0),
  ('5e7a0000-0000-4000-8000-000000000036', '5e7a0000-0000-4000-8000-000000000001', E'CANDADO ESPIRAL\n180CM', 'BARRA-802', 'K100', '5e7a0000-0000-4000-8000-000000000022', 0),
  ('5e7a0000-0000-4000-8000-000000000037', '5e7a0000-0000-4000-8000-000000000001', 'Cadena 6 vel otra', 'BARRA-811', '16001', '5e7a0000-0000-4000-8000-000000000023', 0),
  ('5e7a0000-0000-4000-8000-000000000038', '5e7a0000-0000-4000-8000-000000000001', 'Cadena 6 vel otra más', 'BARRA-812', '16001', '5e7a0000-0000-4000-8000-000000000023', 0);

insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('5e7a0000-0000-4000-8000-0000000000a1', '5e7a0000-0000-4000-8000-000000000001', 'gmail', 'taller@camino.example', true);

create function pg_temp.correo(p_id text, p_hace interval, p_kind text, p_type text, p_party uuid, p_subject text, p_body text)
returns void language sql as $$
  insert into public.mail_messages (id, tenant_id, mailbox_id, provider_message_id, direction, kind,
    sender_party_type, sender_party_id, sender_label, from_address, subject, body_text, received_at, provider_read)
  values (('5e7a0000-0000-4000-8000-000000000' || p_id)::uuid, '5e7a0000-0000-4000-8000-000000000001',
    '5e7a0000-0000-4000-8000-0000000000a1', 'camino-' || p_id, 'in', p_kind, p_type, p_party,
    case when p_type = 'courier' then 'Transporte Prueba' end, 'x@example.invalid', p_subject, p_body, now() - p_hace, false)
$$;

create function pg_temp.flete(p_asunto text, p_of text, p_de text)
returns text language sql as $$
  select E'Número de Solicitud:\n' || p_of || E'\n\nCreador de la solicitud:\n' || p_de
      || E'\n\nForma de Pago:\nPOR PAGAR $9,000\n\nRecibido por:\nPERSONA PRUEBA .\n'
$$;

-- Valle: pedido con líneas, factura electrónica sin número de pedido, despacho.
select pg_temp.correo('101', interval '12 days', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000021',
  'Notificacion de Orden de Pedido:33001',
  E'Codigo Nombre Producto Cantidad Precio Total\n20001 Camara 26 auto 8 $ 1.850 $ 14.800\n20002 Juego Manillas 7 Vel. 2 $ 23.900 $ 47.800\n20003 Juego de Direccion 5 $ 2.995 $ 14.975\nTOTAL NETO $ 77.575\nIVA $ 14.739\nTOTAL $ 92.314');
select pg_temp.correo('102', interval '9 days', 'supplier_invoice', 'supplier', '5e7a0000-0000-4000-8000-000000000021',
  'Documento Tributario Electronico Nro 53001 de Valle', E'Folio: 53001\nTipo: 33');
select pg_temp.correo('103', interval '8 days', 'shipment', 'courier', null,
  'DESPACHO DE ORDEN DE FLETE - DESTINATARIO', pg_temp.flete('', '285000001', 'COM RODADOS DEL VALLE LTDA'));
-- Cumbre: el pedido se hizo por chat; su primer correo es «facturado».
select pg_temp.correo('111', interval '70 days', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000022',
  'Pedido Facturado 834001', 'Monto total del pedido: 59.075 CLP');
select pg_temp.correo('112', interval '69 days', 'shipment', 'courier', null,
  'Tu envío fue entregado', E'N° de orden: 278000001\n\nEnviado por REPUESTOS CUMBRE SPA\n\nRecibido por:\nPERSONA PRUEBA .\n');
-- Cumbre otra vez: un pedido con nota de venta, que se factura con ese número.
select pg_temp.correo('121', interval '6 days', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000022',
  'Hemos recibido su pedido #700101', E'K100\n2\nCandado Espiral 180cm\n$3.000\n$6.000\n\nNeto\n$6.000\n\nTotal\n$7.140');
select pg_temp.correo('122', interval '5 days', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000022',
  'Tu pedido M700101 está listo', 'nota de venta 298001');
select pg_temp.correo('123', interval '4 days', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000022',
  'Pedido 298001 facturado', E'Factura\n\nFAC 210001\n\nTotal\n\n$7.140 CLP');
-- El proveedor cuyo portal no manda correo: sólo avisa el transporte.
select pg_temp.correo('131', interval '1 day', 'shipment', 'courier', null,
  'DESPACHO DE ORDEN DE FLETE - DESTINATARIO', pg_temp.flete('', '285000009', 'IMPORTADORA MUDO SA'));
-- El dominio del sitio también manda factura: no es mercadería.
select pg_temp.correo('141', interval '2 days', 'supplier_invoice', 'supplier', '5e7a0000-0000-4000-8000-000000000024',
  'Envío documento tributario electrónico', E'Folio: 1333001\nMonto: $9.990');
select pg_temp.correo('142', interval '2 days', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000021',
  'Llegó lo nuevo, asegura tu stock', 'Pedido mínimo $50.000');

create function pg_temp.pasada() returns jsonb language sql as $$
  select public.supplier_orders_settle_internal('5e7a0000-0000-4000-8000-000000000001')
$$;
create function pg_temp.estado(p_ref text) returns text language sql as $$
  select public.supplier_order_json_internal(so)->>'state' from public.supplier_orders so
   where so.tenant_id = '5e7a0000-0000-4000-8000-000000000001' and so.order_ref = p_ref
$$;
create function pg_temp.rastro(p_ref text) returns text language sql as $$
  select string_agg(e.kind, ' ' order by e.occurred_at, e.kind) from public.supplier_order_events e
    join public.supplier_orders so on so.id = e.order_id
   where so.tenant_id = '5e7a0000-0000-4000-8000-000000000001' and so.order_ref = p_ref
$$;

select is(pg_temp.pasada() - 'products', '{"orders": 3, "events": 10, "attached": 0, "registered": 0, "received": 0, "failed": 0}'::jsonb,
  'la primera pasada lee todo: tres pedidos, y la promoción no deja señal');
select is(pg_temp.rastro('33001'), 'ordered invoiced shipped', 'la factura sin número y el despacho caen en su pedido');
select is(pg_temp.estado('33001'), 'shipping', 'que va en viaje');
select is(pg_temp.estado('834001'), 'arrived', 'un pedido hecho por chat nace con su factura, y ya llegó');
select is(pg_temp.rastro('700101'), 'ordered ready invoiced', 'la nota de venta es el mismo pedido');
select is((select count(*)::integer from public.supplier_orders
            where supplier_id = '5e7a0000-0000-4000-8000-000000000024'), 0, 'la factura del dominio no es un pedido');

-- Los productos: por código sólo si es de ese proveedor.
select is((select string_agg(l.supplier_code || '=' || coalesce(p.name, '-'), ', ' order by l.line_no)
     from public.supplier_order_lines l
     join public.supplier_orders so on so.id = l.order_id
     left join public.products p on p.id = l.product_id where so.order_ref = '33001'),
  '20001=Cámara 26 auto, 20002=-, 20003=-',
  'un código que es de otro proveedor no se usa');
select is((select p.sku from public.supplier_order_lines l
     join public.supplier_orders so on so.id = l.order_id join public.products p on p.id = l.product_id
    where so.order_ref = '700101'), 'BARRA-802', 'de dos fichas con el mismo código, la del mismo nombre');

select is(pg_temp.pasada() - 'products', '{"orders": 0, "events": 0, "attached": 0, "registered": 0, "received": 0, "failed": 0}'::jsonb,
  'una segunda pasada no repite nada');

-- El proveedor se registra en el ERP después de escribir: su correo, que ya
-- estaba guardado, cambia de dueño y recién ahí se lee.
select pg_temp.correo('161', interval '50 days', 'other', null, null,
  'Hemos recibido su pedido #700300', E'K300\n1\nBombin de pie\n$9.000\n$9.000\n\nNeto\n$9.000\n\nTotal\n$10.710');
update public.mail_messages set updated_at = now() - interval '50 days' where provider_message_id = 'camino-161';
select is((pg_temp.pasada()->>'orders')::integer, 0, 'un correo de alguien que no es proveedor no es un pedido');
update public.mail_messages
   set kind = 'supplier_order', sender_party_type = 'supplier',
       sender_party_id = '5e7a0000-0000-4000-8000-000000000024', updated_at = now()
 where provider_message_id = 'camino-161';
select is((pg_temp.pasada()->>'orders')::integer, 1, 'al registrarse el proveedor, su correo viejo se lee');
select is((select public.supplier_order_json_internal(so)->>'stale' from public.supplier_orders so where so.order_ref = '700300'),
  'true', 'un pedido de hace más de un mes sin ninguna señal lo dice');

-- Dos pedidos abiertos del mismo proveedor: el bulto es del que ya estaba listo.
select pg_temp.correo('171', interval '40 hours', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000024',
  'Hemos recibido su pedido #700401', '');
select pg_temp.correo('172', interval '39 hours', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000024',
  'Tu pedido M700401 está listo', '');
select pg_temp.correo('173', interval '38 hours', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000024',
  'Hemos recibido su pedido #700402', '');
select pg_temp.correo('174', interval '20 hours', 'shipment', 'courier', null,
  'DESPACHO DE ORDEN DE FLETE - DESTINATARIO', pg_temp.flete('', '285000021', 'DOMINIOS'));
select pg_temp.pasada();
select is(pg_temp.estado('700401') || ' ' || pg_temp.estado('700402'), 'shipping ordered',
  'con dos pedidos abiertos, el despacho es del que ya estaba listo');
update public.supplier_orders set closed_at = now(), closed_reason = 'mistake'
 where order_ref in ('700300', '700401', '700402');

-- ---------------------------------------------------------------------------
-- 5. La compra registrada y la recepción
-- ---------------------------------------------------------------------------

insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, supplier_invoice_number, total, status, created_at, sent_date) values
  -- El folio de la factura electrónica, con otro total (precios de oferta).
  ('5e7a0000-0000-4000-8000-000000000041', '5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000021', 'FC-1', '53001', 80000, 'paid', now() - interval '2 hours', now() - interval '2 hours'),
  -- Otra compra del mismo proveedor, anterior al pedido: no es suya.
  ('5e7a0000-0000-4000-8000-000000000042', '5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000021', 'FC-0', '52000', 92314, 'paid', now() - interval '30 days', now() - interval '30 days');
insert into public.purchase_receipts (id, tenant_id, purchase_invoice_id, receipt_number, status, received_at, idempotency_key, operation_id) values
  ('5e7a0000-0000-4000-8000-000000000052', '5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000042', 'REC-0', 'posted', now() - interval '30 days', 'camino-0', gen_random_uuid());
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, product_sku_snapshot, quantity, unit_cost) values
  ('5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000041', 1, '5e7a0000-0000-4000-8000-000000000031', 'Cámara 26 auto', '20001', 8, 1850),
  ('5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000041', 2, '5e7a0000-0000-4000-8000-000000000032', 'Manillas 7v', 'BARRA-555', 2, 23900);

select is((pg_temp.pasada()->>'registered')::integer, 1, 'la compra se liga por su folio');
select is((select string_agg(e.source_id, ',') from public.supplier_order_events e
            join public.supplier_orders so on so.id = e.order_id
           where so.order_ref = '33001' and e.kind = 'registered'),
  '5e7a0000-0000-4000-8000-000000000041', 'y es la de después del pedido, no la anterior del mismo total');
select is((select p.name from public.supplier_order_lines l
            join public.supplier_orders so on so.id = l.order_id join public.products p on p.id = l.product_id
           where so.order_ref = '33001' and l.supplier_code = '20002'), 'Manillas 7v',
  'de la compra se aprende qué ficha es cada código');
select is(pg_temp.estado('33001'), 'shipping', 'registrada pero sin contar: sigue en la lista');

insert into public.purchase_receipts (id, tenant_id, purchase_invoice_id, receipt_number, status, received_at, idempotency_key, operation_id) values
  ('5e7a0000-0000-4000-8000-000000000051', '5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000041', 'REC-1', 'posted', now(), 'camino-1', gen_random_uuid());
select is((pg_temp.pasada()->>'received')::integer, 1, 'al contarla en el local');
select is(pg_temp.estado('33001'), 'received', 'el pedido termina');

-- Lo aprendido sirve para el pedido siguiente del mismo proveedor.
select pg_temp.correo('151', interval '20 minutes', 'supplier_order', 'supplier', '5e7a0000-0000-4000-8000-000000000021',
  'Notificacion de Orden de Pedido:33002',
  E'20002 Juego Manillas 7 Vel. 4 $ 23.900 $ 95.600\nTOTAL NETO $ 95.600\nTOTAL $ 113.764');
select pg_temp.pasada();
select is((select p.name from public.supplier_order_lines l
            join public.supplier_orders so on so.id = l.order_id join public.products p on p.id = l.product_id
           where so.order_ref = '33002'), 'Manillas 7v', 'el código aprendido se reconoce solo en el pedido siguiente');

-- Una compra que se anula suelta el pedido; una recepción anulada, también.
update public.purchase_receipts set status = 'voided' where id = '5e7a0000-0000-4000-8000-000000000051';
select pg_temp.pasada();
select is(pg_temp.estado('33001'), 'shipping', 'anular la recepción lo devuelve a la lista');
update public.purchase_invoices set status = 'cancelled' where id = '5e7a0000-0000-4000-8000-000000000041';
select pg_temp.pasada();
select is(pg_temp.rastro('33001'), 'ordered invoiced shipped', 'anular la compra borra su registro');

-- ---------------------------------------------------------------------------
-- 6. Lo que se manda desde el ERP
-- ---------------------------------------------------------------------------

insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, created_at, sent_date) values
  ('5e7a0000-0000-4000-8000-000000000043', '5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000023', 'FC-00040', 45000, 'sent', now() - interval '3 hours', now() - interval '3 hours'),
  ('5e7a0000-0000-4000-8000-000000000044', '5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000023', 'FC-00041', 46000, 'sent', now() - interval '1 minute', now() - interval '1 minute');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, product_sku_snapshot, quantity, unit_cost) values
  ('5e7a0000-0000-4000-8000-000000000001', '5e7a0000-0000-4000-8000-000000000043', 1, '5e7a0000-0000-4000-8000-000000000031', 'Cámara 26 auto', '20001', 3, 1800);
select pg_temp.pasada();
select is((select string_agg(order_ref, ',') from public.supplier_orders where origin = 'erp'), 'FC-00040',
  'la orden enviada es un pedido; la que pasa por «Enviada» al ingresar una factura, no');
select is((select (public.supplier_order_json_internal(so)->'lines'->0->>'quantity')::numeric from public.supplier_orders so where so.order_ref = 'FC-00040'),
  3::numeric, 'sus líneas son las de la compra');

-- ---------------------------------------------------------------------------
-- 7. El portal que no manda correo
-- ---------------------------------------------------------------------------

set local session_replication_role = origin;
select set_config('request.jwt.claims', '{"sub": "5e7a0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7a0000-0000-4000-8000-000000000091', true);

select is(jsonb_array_length(public.supplier_orders_in_transit_v1()->'loose_shipments'), 1,
  'el bulto del portal mudo se ve aunque no se conozca su pedido');
select is((public.supplier_orders_in_transit_v1()->'loose_shipments'->0->>'due')::numeric, 9000::numeric,
  'con lo que cobra el transporte');

select is(public.record_supplier_portal_orders_v1('5e7a0000-0000-4000-8000-000000000023', jsonb_build_array(
    jsonb_build_object('ref', '214001', 'ordered_at', now() - interval '5 days', 'status', 'Despachada y Facturada',
      'subtotal', 20000, 'net', 18200, 'tax', 3458, 'total', 21658,
      'lines', jsonb_build_array(
        jsonb_build_object('code', '16001', 'description', 'Cadena 6 vel', 'quantity', 4, 'unit', 3000, 'total', 12000),
        jsonb_build_object('code', '16002', 'description', 'Cadena 8 vel', 'quantity', 1, 'unit', 8000, 'total', 8000))),
    jsonb_build_object('ref', '214002', 'ordered_at', now() - interval '3 days', 'status', 'En Confección', 'total', 5000))),
  '{"saved": 1, "ignored": 1}'::jsonb, 'el portal trae un pedido; un carrito a medio armar no lo es');
select is(pg_temp.rastro('214001'), 'ordered shipped ready', 'y el bulto que ya había avisado el transporte queda en él');
select is((select lines_state from public.supplier_orders where order_ref = '214001'), 'ok',
  'sus líneas suman el subtotal, antes del descuento');
select is((select string_agg(l.supplier_code || '=' || coalesce(p.sku, '-'), ', ' order by l.line_no)
     from public.supplier_order_lines l join public.supplier_orders so on so.id = l.order_id
     left join public.products p on p.id = l.product_id where so.order_ref = '214001'),
  '16001=-, 16002=BARRA-777', 'el código del proveedor guardado en la ficha sirve; si lo comparten dos, ninguna');
select is(jsonb_array_length(public.supplier_orders_in_transit_v1()->'loose_shipments'), 0, 'no quedan bultos sueltos');
select is(public.record_supplier_portal_orders_v1('5e7a0000-0000-4000-8000-000000000023', jsonb_build_array(
    jsonb_build_object('ref', '214001', 'ordered_at', now() - interval '5 days', 'status', 'Despachada y Facturada', 'total', 21658))),
  '{"saved": 1, "ignored": 0}'::jsonb, 'leer otra vez el portal');
select is((select count(*)::integer from public.supplier_order_lines l join public.supplier_orders so on so.id = l.order_id
            where so.order_ref = '214001'), 2, 'no borra las líneas que ya se tenían');

select is((select string_agg(o->>'ref', ', ' order by o->>'ordered_at' desc)
     from jsonb_array_elements(public.supplier_orders_in_transit_v1()->'orders') o),
  '33002, FC-00040, 214001, 700101, 33001, 834001',
  'en camino: todo lo que falta por contar en el local, también lo que llegó hace dos meses');

-- ---------------------------------------------------------------------------
-- 8. Sacar uno de la lista, y quién puede
-- ---------------------------------------------------------------------------

select is(public.supplier_order_close_v1((select id from public.supplier_orders where order_ref = '834001'), 'not_coming', ' Se devolvió ')->>'state',
  'closed', 'una persona saca de la lista lo que no viene');
select is((select closed_note || ' ' || (closed_by = auth.uid())::text from public.supplier_orders where order_ref = '834001'),
  'Se devolvió true', 'queda quién y por qué');
select is(public.supplier_order_close_v1((select id from public.supplier_orders where order_ref = '834001'), null)->>'state',
  'arrived', 'y se puede devolver');
select throws_ok($$select public.supplier_order_close_v1(gen_random_uuid(), 'porque sí')$$, '22023', 'supplier_orders_bad_reason',
  'sólo con un motivo de la lista');

select set_config('request.jwt.claims', '{"sub": "5e7a0000-0000-4000-8000-000000000092", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7a0000-0000-4000-8000-000000000092', true);
select is(public.supplier_orders_in_transit_v1(), '{"orders": [], "loose_shipments": []}'::jsonb, 'otro taller no ve nada');
select throws_ok(format('select public.supplier_order_close_v1(%L, %L)',
    (select id from public.supplier_orders where order_ref = '834001'), 'mistake'),
  'P0002', 'supplier_order_not_found', 'ni puede tocar un pedido ajeno');
select throws_ok($$select public.record_supplier_portal_orders_v1('5e7a0000-0000-4000-8000-000000000023', '[]')$$,
  'P0002', 'supplier_not_found', 'ni escribir en un proveedor ajeno');
set local role authenticated;
select is((select count(*)::integer from public.supplier_orders), 0, 'ni leerlo por la tabla');
select is((select count(*)::integer from public.supplier_order_lines), 0, 'ni sus líneas');
select is((select count(*)::integer from public.supplier_order_events), 0, 'ni sus señales');
reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select throws_ok($$select public.supplier_orders_in_transit_v1()$$, '42501', 'supplier_orders_forbidden', 'sin sesión, nada');

-- ---------------------------------------------------------------------------
-- 9. Es un espejo
-- ---------------------------------------------------------------------------

select is((select count(*)::integer from public.purchase_invoices where tenant_id = '5e7a0000-0000-4000-8000-000000000001'), 4,
  'no crea compras');
select is((select count(*)::integer from public.stock_movements where tenant_id = '5e7a0000-0000-4000-8000-000000000001'), 0,
  'no mueve stock');
select is((select count(*)::integer from public.journal_entries where tenant_id = '5e7a0000-0000-4000-8000-000000000001'), 0,
  'no escribe asientos');
select is((select inventory_qty::integer from public.products where id = '5e7a0000-0000-4000-8000-000000000031'), 3,
  'y el stock de la ficha sigue igual');
select is((select count(*)::integer from cron.job where jobname = 'vinabike_supplier_orders' and schedule = '4-59/10 * * * *'), 1,
  'la agenda corre cada diez minutos');

select * from finish();
rollback;
