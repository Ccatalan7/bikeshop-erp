-- Un pago borrado no es plata que salió ni que entró (2026-12-22, inspección nocturna).
--
-- `sales_payments` y `purchase_payments` guardan lo borrado con `deleted_at`. En efectivo, el
-- gráfico de Inicio y el detalle del período descartaban el cobro borrado, pero no el pago a
-- proveedor borrado; el Estado de Resultados no descartaba ninguno. Una compra cuyo pago se borró
-- y se volvió a registrar contaba dos veces en su mes, y una anulada seguía contando.
--
-- Además, `normalize_journal_entry_to_clp` no la llama nadie y cualquier sesión podía reescribir
-- con ella un asiento de cualquier taller conociendo su id: queda sólo para el servidor.
--
-- Prueba: supabase/tests/a_deleted_payment_is_not_cash.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261222150000_a_deleted_payment_is_not_cash.sql

begin;
set local lock_timeout = '5s';

do $patch$
declare
  v_change record;
  v_body text;
  v_count integer;
begin
  for v_change in
    select * from (values
      ('public.get_income_expense_timeseries_internal(integer,boolean)',
       $t$and pp.tenant_id= (select public.user_tenant_id())),0)$t$,
       $t$and pp.tenant_id= (select public.user_tenant_id())
                and pp.deleted_at is null),0)$t$),
      ('public.get_income_expense_daily_timeseries_internal(timestamptz,timestamptz,boolean)',
       $t$and pp.tenant_id= (select public.user_tenant_id())),0)$t$,
       $t$and pp.tenant_id= (select public.user_tenant_id())
                and pp.deleted_at is null),0)$t$),
      ('public.get_income_statement_data_internal(timestamptz,timestamptz,boolean)',
       $t$and sp.tenant_id = (select public.user_tenant_id())$t$,
       $t$and sp.tenant_id = (select public.user_tenant_id())
        and sp.deleted_at is null$t$),
      ('public.get_income_statement_data_internal(timestamptz,timestamptz,boolean)',
       $t$and pp.tenant_id = (select public.user_tenant_id())$t$,
       $t$and pp.tenant_id = (select public.user_tenant_id())
        and pp.deleted_at is null$t$),
      ('public.get_expense_period_details(timestamptz,timestamptz,boolean)',
       $t$and payment.date < p_end_date
        and payment.tenant_id = (select public.user_tenant_id())$t$,
       $t$and payment.date < p_end_date
        and payment.tenant_id = (select public.user_tenant_id())
        and payment.deleted_at is null$t$)
    ) as change(fn, was, becomes)
  loop
    v_body := pg_get_functiondef(v_change.fn::regprocedure);
    v_count := (length(v_body) - length(replace(v_body, v_change.was, ''))) / length(v_change.was);
    if v_count <> 1 then
      raise exception '% no es la que se revisó (% coincidencias)', v_change.fn, v_count;
    end if;
    execute replace(v_body, v_change.was, v_change.becomes);
  end loop;
end
$patch$;

revoke all on function public.normalize_journal_entry_to_clp(uuid) from public, anon, authenticated;

commit;
