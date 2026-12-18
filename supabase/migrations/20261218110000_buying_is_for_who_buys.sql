-- «Comprar» le llega a quien compra en el taller (2026-12-18).
--
-- La tarea del día de «Hoy» que arma el pedido por necesidad (`stock_buy`) le
-- llegaba sólo a quien manda (`agent_today_owner`), que vive afuera. En el taller
-- nunca la veía quien compra, y quien compra es quien más sabe: anotó las 10
-- compras de las últimas 8 semanas (por las marcas de asistencia). Para el
-- traspaso el ERP tiene que proponerle la compra a quien está en el mesón, y desde
-- ya: así se compara lo que propone con lo que de verdad se compra. Pagar sigue
-- siendo de quien tiene la cuenta; esto sólo muestra la tarea.

begin;

set local lock_timeout = '5s';

-- Una palabra del cuerpo vigente; el resto de la regla queda igual. Si ya se
-- cambió, no hace nada.
do $shop$
declare
  v_function regprocedure := 'public.agent_today_stock_internal(uuid,uuid,timestamptz)'::regprocedure;
  v_owner text := $l$'owner', case when exists (select 1 from wanted w where w.gone) then 2 else 4 end$l$;
  v_shop text := $l$'shop', case when exists (select 1 from wanted w where w.gone) then 2 else 4 end$l$;
  v_body text := pg_get_functiondef(v_function);
  v_owners integer := (length(v_body) - length(replace(v_body, v_owner, ''))) / length(v_owner);
  v_shops integer := (length(v_body) - length(replace(v_body, v_shop, ''))) / length(v_shop);
begin
  if v_owners = 1 and v_shops = 0 then
    execute replace(v_body, v_owner, v_shop);
  elsif not (v_owners = 0 and v_shops = 1) then
    raise exception 'agent_today_stock_internal no es la que se revisó';
  end if;
end;
$shop$;

commit;
