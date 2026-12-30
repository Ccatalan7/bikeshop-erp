-- Los avisos del banco también descartan (R-349).
--
-- El 2026-12-30 el banco ofreció «Es esa» con una venta que había pagado otra persona. El movimiento era del 11-12 y su aviso había
-- llegado el 10-12; la venta se anotó el 23-12, una hora después de un aviso por el mismo monto y a otro nombre. El motor recibía
-- sólo el monto, el cliente y la fecha del pago, y le quedaba «Fecha distante».
--
-- Ahora recibe los avisos: quién pagó, cuánto, cuándo llegó y con qué día lo muestra el banco (`transfer_bank_day_internal`). Y de
-- cada pago, cuándo se anotó (`noted_at`), que no es la fecha del pago: con eso se sabe de qué aviso es. La regla está en el motor
-- (`bank_transfer_notices.dart`), donde se examina con los movimientos reales; aquí sólo van los hechos.
--
-- Contrato: docs/architecture/bank-reconciliation-contract.md, «A notice rules out a sale».
-- Prueba: supabase/tests/a_notice_rules_out_a_sale.sql y test/unit/bank_transfer_notices_test.dart.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231400000_a_notice_rules_out_a_sale.sql
-- Con la función bank-autopilot anterior no cambia nada: ese motor no mira estos campos.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.bank_reconciliation_candidate_identity(uuid,text,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$      'counterparty_kind', 'customer',$a$, $b$      'noted_at', payment.created_at,
      'counterparty_kind', 'customer',$b$)));

-- Una venta se anota hasta 45 días después de su aviso, y el catálogo llega 45 días antes de la primera fila que se mira.
select pg_temp.patch_function('public.bank_facts_internal(uuid,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    'rows',coalesce((select jsonb_agg(item order by booking_date,ordinal,id) from opened),'[]'),$a$,
    $b$    'notices',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'amount',(m.facts->>'amount')::numeric,
        'payer',btrim(m.facts->>'payer'),'received_at',m.received_at,'bank_day',public.transfer_bank_day_internal(
          m.received_at at time zone (select coalesce(nullif(btrim(shop.timezone),''),'America/Santiago') from public.tenants shop where shop.id=t)))
        order by m.received_at,m.id)
      from public.mail_messages m where m.tenant_id=t and m.kind='transfer' and m.direction='in'
        and m.received_at>=(v_start-90)::timestamptz and m.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
        and btrim(coalesce(m.facts->>'payer',''))<>''),'[]'),
    'rows',coalesce((select jsonb_agg(item order by booking_date,ordinal,id) from opened),'[]'),$b$)));

commit;
