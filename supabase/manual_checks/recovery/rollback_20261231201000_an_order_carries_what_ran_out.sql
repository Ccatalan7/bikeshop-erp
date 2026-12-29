-- Vuelve atrás 20261231201000: el pedido deja de ofrecer lo que se acabó y ese proveedor también vende. La app
-- que lo lee sigue andando: si la lectura falla, muestra el pedido sin ofertas. Lo que ya se sumó queda en su carro.
-- Para apagarla sin desplegar basta el ajuste `stock_order_offers_mode` = off.

begin;

set local lock_timeout = '3s';

drop function public.stock_cart_release_v1(text, integer);
drop function public.stock_order_offers_v1();
drop function public.stock_order_offers_internal(uuid, timestamptz);
delete from public.company_settings where key = 'stock_order_offers_mode';

commit;
