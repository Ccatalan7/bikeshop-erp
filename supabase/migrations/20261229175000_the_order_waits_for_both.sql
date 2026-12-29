-- El aviso del pedido espera a que los dos estén despiertos (2026-12-29).
--
-- Compra quien está en el taller, y también lo aprueba el dueño, que vive cinco horas más
-- atrás: a media hora de abrir, a él le sonaba a las seis y media de la mañana. Dos horas
-- después de abrir ya pasó lo primero del día y quedan seis para escribirle al proveedor.

begin;

set local lock_timeout = '5s';

do $patch$
declare
  v_fn regprocedure := 'public.present_stock_orders_internal(timestamptz)'::regprocedure;
  v_source text := pg_get_functiondef(v_fn);
  v_old text := $a$between p.opens_at + interval '30 minutes' and p.closes_at - interval '1 hour'$a$;
begin
  if cardinality(string_to_array(v_source, v_old)) <> 2 then
    raise exception 'Revisar %', v_fn;
  end if;
  execute replace(v_source, v_old, $b$between p.opens_at + interval '2 hours' and p.closes_at - interval '1 hour'$b$);
end
$patch$;

commit;
