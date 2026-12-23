-- «¿Qué pedidos de la página están esperando?», preguntado al asistente el
-- 2026-12-23: los encontró y aconsejó el camino de antes («si llegó la plata,
-- confirma»), porque nada en la base decía que primero alguien busca el producto.
-- El asistente averigua solo con lo que la base explica de sí misma.
begin;
set local lock_timeout = '5s';

comment on table public.online_orders is
  'Pedidos de la página web. status confirmed dice sólo que la compra se recibió: no que alguien vio el producto ni que pagó. Pagado con tarjeta, payment_status paid ya es plata recibida. Por transferencia, en qué va y qué sigue lo dice get_online_order_transfer_v1(id). is_test son pruebas y no se atienden.';
comment on column public.online_orders.status is
  'confirmed: la compra se recibió y falta atenderla. processing: preparándolo. ready_for_pickup: listo para retirar. shipped: enviado. delivered: entregado.';
comment on column public.online_orders.payment_status is
  'pending: no ha llegado la plata, o nadie la ha visto. paid: recibida; antes de eso el producto no se entrega. refunded: devuelta.';
comment on column public.online_orders.internal_notes is
  'Lo que el taller anota para sí sobre el pedido. customer_notes es lo que escribió el cliente al comprar.';

comment on table public.online_order_inventory_reservations is
  'Lo que está apartado para pedidos web. En expires_at vence solo y la unidad se puede vender a otro; no es el plazo del cliente para pagar, que es reserved_until de get_online_order_transfer_v1. Apartar no mueve el stock: active pasa a consumed con la venta.';

comment on function public.get_online_order_transfer_v1(uuid) is
  'En qué va un pedido web por transferencia y qué sigue. Sin confirmed_at, primero alguien busca el producto en el local: si está, «Confirmar pedido» (el cliente recibe la cuenta y queda apartado un día); si no está, «Contar» y «Avisar al cliente». Con confirmed_at se espera la plata: «Confirmar transferencia» sólo con el abono visto en la cuenta del banco, y después se entrega. missing: lo que falta. shelf: lo que el ERP cree que hay. reserved_until: hasta cuándo está apartado. bank.through: hasta qué día llega la cartola. phone_to_confirm: el celular parece de relleno, va por correo.';

comment on function public.online_order_on_order_detail_v1(uuid, uuid) is
  'Un pedido web pagado que espera algo que no está en el local: qué falta, si llegó y qué se le pidió a cada proveedor. La venta sale sola cuando llega; mientras tanto se puede anular y devolver.';

commit;
