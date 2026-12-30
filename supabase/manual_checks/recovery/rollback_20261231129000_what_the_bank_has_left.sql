-- Vuelta atrás de 20261231129000: la ficha de transferir vuelve a avisar con el saldo de la última cartola. No borra datos.
-- La app sigue sirviendo: la clave es la misma.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.supplier_transfer_sheet_v1(text)', jsonb_build_array(
  jsonb_build_array($new$    -- Lo que queda en el banco: su saldo y las tarjetas por abonar, menos lo que falta que aparezca (20261231129000).
    'funds', jsonb_strip_nulls(jsonb_build_object(
      'bank', case when v_funds ? 'bank' then (v_funds->>'bank')::bigint + coalesce((v_funds->>'cards')::bigint, 0)
                                               - public.bank_waiting_internal(v_tenant, now()) end,
      'bank_at', v_funds->'bank_at', 'cash', v_funds->'cash')),
$new$,
$old$    'funds', jsonb_strip_nulls(jsonb_build_object('bank', v_funds->'bank', 'bank_at', v_funds->'bank_at', 'cash', v_funds->'cash')),
$old$)));

select pg_temp.patch_function('public.cash_ahead_internal(uuid, integer, timestamptz)', jsonb_build_array(
  jsonb_build_array($new$    select bills.*, late.says is not distinct from 'missing' as missing, late.says is not distinct from 'waits' as waits
      from bills
      cross join lateral (
        select public.bill_by_statement_internal(bills.kind, bills.ref_id is not null, bills.due_on, bills.paid_on, v_today, v_through) as says) late
$new$,
$old$    -- Vencido hace más de tres días: o la cartola lo cubre y no lo trae, y entonces se debe; o todavía no puede traerlo, y entonces ese
    -- saldo no lo tiene descontado. Una semana de sueldos sin guardar no tiene con qué calzar: se debe.
    select bills.*, bills.paid_on is null and late.is_late and late.is_covered as missing, bills.paid_on is not null or (late.is_late and not late.is_covered) as waits
      from bills
      cross join lateral (
        select v_through is not null and v_today > bills.due_on + 3
                 and (bills.kind in ('vat', 'monthly', 'planned') or (bills.kind = 'wages' and bills.ref_id is not null)) as is_late,
               coalesce(public.bill_statement_covers_internal(bills.due_on, bills.kind in ('vat', 'planned'), v_through), false) as is_covered) late
$old$),
  jsonb_build_array($new$        or public.bill_unseen_internal(bill.kind, bill.due_on, bill.settled_from, bill.settled_on, bill.settled_at, v_through,
                                       v_read_on::timestamp at time zone v_zone)
$new$,
$old$        or (bill.settled_from = 'bank'
            and (bill.settled_on > v_through
                 or (bill.settled_on = bill.due_on and bill.settled_at >= v_read_on::timestamp at time zone v_zone
                     and not public.bill_statement_covers_internal(bill.due_on, bill.kind in ('vat', 'planned'), v_through))))
$old$),
  jsonb_build_array($new$    select bill.bill_key, bill.kind, bill.label, bill.month, coalesce(bill.settled_amount, bill.amount) as amount, bill.due_on, bill.estimated, bill.unclear, bill.ref_id,
$new$,
$old$    -- Lo que alguien contestó que salió del banco sigue faltando hasta que la cartola llegue a ese día. El día del vencimiento es el que
    -- viene puesto al contestar: si la cartola llega hasta ahí y no lo traía, salió después.
    select bill.bill_key, bill.kind, bill.label, bill.month, coalesce(bill.settled_amount, bill.amount) as amount, bill.due_on, bill.estimated, bill.unclear, bill.ref_id,
$old$)));

drop function public.bank_waiting_internal(uuid, timestamptz);
drop function public.bill_by_statement_internal(text, boolean, date, date, date, date);
drop function public.bill_unseen_internal(text, date, text, date, timestamptz, date, timestamptz);

commit;
