-- Vuelta atrás de 20261221031000: las listas de Facturas y de Clientes vuelven a contar una
-- factura enviada entre lo por cobrar. No cambia ningún documento.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  v_body text := pg_get_functiondef('public.sales_invoice_page_v1(jsonb)'::regprocedure);
  v_now constant text := $t$(b.balance>0 and b.status in ('confirmed','overdue','paid')) as collectible$t$;
  v_before constant text := $t$(b.balance>0 and b.status in ('sent','confirmed','overdue','paid')) as collectible$t$;
begin
  if position(v_now in v_body) = 0 then
    raise exception 'sales_invoice_page_v1 no tiene el cambio';
  end if;
  execute replace(v_body, v_now, v_before);
end
$patch$;

do $patch$
declare
  v_body text := pg_get_functiondef('public.customer_directory_page_v1(jsonb)'::regprocedure);
  v_now constant text := $t$select * from bills where state in ('confirmed','overdue') and balance>0.5$t$;
  v_before constant text := $t$select * from bills where state in ('sent','confirmed','overdue') and balance>0.5$t$;
begin
  if position(v_now in v_body) = 0 then
    raise exception 'customer_directory_page_v1 no tiene el cambio';
  end if;
  execute replace(v_body, v_now, v_before);
end
$patch$;

commit;
