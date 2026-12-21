-- «Por cobrar» de las listas es lo que está en el libro (2026-12-21, inspección nocturna).
--
-- Una factura «enviada» no tiene asiento ni descuenta stock: es un borrador que se mostró
-- (20261218040000). Las listas de Facturas y de Clientes pasaron a leerse del servidor el
-- 2026-12-20 con la lista de estados que traía la app, que todavía la contaba: 16 facturas por
-- cobrar donde el libro tiene 12, y tres clientes con una deuda que no existe.
--
-- Las dos funciones corren con los permisos de quien pregunta y no pueden llamar a
-- sales_invoice_state_internal; llevan los mismos nombres que ella da por asentados. La guardia
-- está en supabase/tests/sales_invoice_page.sql y customer_directory_page.sql.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261221031000_lists_owe_what_is_posted.sql

begin;
set local lock_timeout = '5s';

do $patch$
declare
  v_body text := pg_get_functiondef('public.sales_invoice_page_v1(jsonb)'::regprocedure);
  v_old constant text := $t$(b.balance>0 and b.status in ('sent','confirmed','overdue','paid')) as collectible$t$;
  v_new constant text := $t$(b.balance>0 and b.status in ('confirmed','overdue','paid')) as collectible$t$;
  v_count integer := (length(v_body) - length(replace(v_body, v_old, ''))) / length(v_old);
begin
  if v_count <> 1 then
    raise exception 'sales_invoice_page_v1 no es la que se revisó (% coincidencias)', v_count;
  end if;
  execute replace(v_body, v_old, v_new);
end
$patch$;

do $patch$
declare
  v_body text := pg_get_functiondef('public.customer_directory_page_v1(jsonb)'::regprocedure);
  v_old constant text := $t$select * from bills where state in ('sent','confirmed','overdue') and balance>0.5$t$;
  v_new constant text := $t$select * from bills where state in ('confirmed','overdue') and balance>0.5$t$;
  v_count integer := (length(v_body) - length(replace(v_body, v_old, ''))) / length(v_old);
begin
  if v_count <> 1 then
    raise exception 'customer_directory_page_v1 no es la que se revisó (% coincidencias)', v_count;
  end if;
  execute replace(v_body, v_old, v_new);
end
$patch$;

commit;
