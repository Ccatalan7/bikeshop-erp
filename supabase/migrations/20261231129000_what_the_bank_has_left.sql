-- La ficha para transferirle a un proveedor avisa con lo que queda en el banco, no con el saldo de la última cartola.
--
-- Decía «No alcanza en el banco» con `funds_now_internal.bank`: ese saldo más lo que el libro movió después. No sabe de las ventas con
-- tarjeta que el banco ya abonó ni de los pagos que la cartola todavía no trae. «Disponible» sí (20261231022000), y es la cifra que el
-- dueño ve en Cuentas: la ficha dice esa, sin la caja.
--
-- Lo que falta que aparezca se decide en un solo lugar (`bill_by_statement_internal` y `bill_unseen_internal`): lo usan «Disponible» y
-- `bank_waiting_internal`. `cash_ahead_internal` contesta lo mismo que antes; no se la llama desde la ficha porque arma además seis
-- semanas y el presupuesto, y eso demora cinco veces más.
--
-- La cifra va en la misma clave (`funds.bank`), así que una versión instalada también avisa bien. Sólo avisa: nunca detiene.
--
-- Contrato: docs/architecture/cash-ahead-contract.md. Prueba: supabase/tests/what_the_bank_has_left.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231129000_what_the_bank_has_left.sql.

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

-- 1. La regla ---------------------------------------------------------------------------------------------------------------------------

-- Un pago que alguien contestó que salió del banco sigue faltando hasta que la cartola llegue a ese día. El día del vencimiento es el que
-- viene puesto al contestar: si la cartola llega hasta ahí y no lo traía, salió después.
create function public.bill_unseen_internal(p_kind text, p_due_on date, p_settled_from text, p_settled_on date, p_settled_at timestamptz,
                                            p_through date, p_read_at timestamptz)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select p_settled_from = 'bank'
     and (p_settled_on > p_through
          or (p_settled_on = p_due_on and p_settled_at >= p_read_at
              and not public.bill_statement_covers_internal(p_due_on, p_kind in ('vat', 'planned'), p_through)))
$$;

-- Vencido hace más de tres días: o la cartola lo cubre y no lo trae, y entonces se debe («missing»); o todavía no puede traerlo, y entonces
-- ese saldo no lo tiene descontado («waits»). Una semana de sueldos sin guardar no tiene con qué calzar: se debe.
create function public.bill_by_statement_internal(p_kind text, p_has_record boolean, p_due_on date, p_paid_on date, p_today date, p_through date)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when p_paid_on is not null then 'waits'
    when p_through is null or p_today <= p_due_on + 3 then null
    when p_kind not in ('vat', 'monthly', 'planned') and not (p_kind = 'wages' and p_has_record) then null
    when public.bill_statement_covers_internal(p_due_on, p_kind in ('vat', 'planned'), p_through) then 'missing'
    else 'waits' end
$$;
revoke all on function public.bill_unseen_internal(text, date, text, date, timestamptz, date, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.bill_by_statement_internal(text, boolean, date, date, date, date) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.cash_ahead_internal(uuid, integer, timestamptz)', jsonb_build_array(
  jsonb_build_array($old$        or (bill.settled_from = 'bank'
            and (bill.settled_on > v_through
                 or (bill.settled_on = bill.due_on and bill.settled_at >= v_read_on::timestamp at time zone v_zone
                     and not public.bill_statement_covers_internal(bill.due_on, bill.kind in ('vat', 'planned'), v_through))))
$old$,
$new$        or public.bill_unseen_internal(bill.kind, bill.due_on, bill.settled_from, bill.settled_on, bill.settled_at, v_through,
                                       v_read_on::timestamp at time zone v_zone)
$new$),
  jsonb_build_array($old$    -- Lo que alguien contestó que salió del banco sigue faltando hasta que la cartola llegue a ese día. El día del vencimiento es el que
    -- viene puesto al contestar: si la cartola llega hasta ahí y no lo traía, salió después.
$old$, ''),
  jsonb_build_array($old$    -- Vencido hace más de tres días: o la cartola lo cubre y no lo trae, y entonces se debe; o todavía no puede traerlo, y entonces ese
    -- saldo no lo tiene descontado. Una semana de sueldos sin guardar no tiene con qué calzar: se debe.
    select bills.*, bills.paid_on is null and late.is_late and late.is_covered as missing, bills.paid_on is not null or (late.is_late and not late.is_covered) as waits
      from bills
      cross join lateral (
        select v_through is not null and v_today > bills.due_on + 3
                 and (bills.kind in ('vat', 'monthly', 'planned') or (bills.kind = 'wages' and bills.ref_id is not null)) as is_late,
               coalesce(public.bill_statement_covers_internal(bills.due_on, bills.kind in ('vat', 'planned'), v_through), false) as is_covered) late
$old$,
$new$    select bills.*, late.says is not distinct from 'missing' as missing, late.says is not distinct from 'waits' as waits
      from bills
      cross join lateral (
        select public.bill_by_statement_internal(bills.kind, bills.ref_id is not null, bills.due_on, bills.paid_on, v_today, v_through) as says) late
$new$)));

-- 2. Cuánto falta que aparezca en el banco ------------------------------------------------------------------------------------------------

create function public.bank_waiting_internal(p_tenant_id uuid, p_now timestamptz default now())
returns bigint
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with place as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), seen as (
    select max(said.through) as through, max(said.read_on) as read_on
      from public.bank_statement_through_internal(p_tenant_id, p_now) said
     where public.agent_today_statement_mode_internal(p_tenant_id)
  ), bills as (
    -- Uno que se pagó antes de vencer también falta: se miran las mismas seis semanas de «Disponible».
    select bill.kind, bill.ref_id, bill.due_on, coalesce(bill.settled_amount, bill.amount) as amount, bill.settled_on as paid_on
      from place cross join seen
      cross join lateral public.bills_ahead_all_internal(p_tenant_id, date_trunc('week', place.today::timestamp)::date + 41, p_now) bill
     where bill.settled_from is null
        or public.bill_unseen_internal(bill.kind, bill.due_on, bill.settled_from, bill.settled_on, bill.settled_at, seen.through,
                                       seen.read_on::timestamp at time zone place.zone)
    union all
    select 'wages', wages.voucher_id, wages.due_on, wages.amount, null
      from public.wages_owed_internal(p_tenant_id, p_now) wages
  )
  select coalesce(sum(round(bills.amount)), 0)::bigint
    from bills cross join place cross join seen
   where public.bill_by_statement_internal(bills.kind, bills.ref_id is not null, bills.due_on, bills.paid_on, place.today, seen.through) = 'waits'
$$;
revoke all on function public.bank_waiting_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
comment on function public.bank_waiting_internal(uuid, timestamptz) is
  'Los pagos que la última cartola todavía no puede traer: lo que «Disponible» resta. El saldo más las tarjetas, menos esto, es lo que queda en el banco.';

-- 3. La ficha de transferir -----------------------------------------------------------------------------------------------------------------

select pg_temp.patch_function('public.supplier_transfer_sheet_v1(text)', jsonb_build_array(
  jsonb_build_array($old$    'funds', jsonb_strip_nulls(jsonb_build_object('bank', v_funds->'bank', 'bank_at', v_funds->'bank_at', 'cash', v_funds->'cash')),
$old$,
$new$    -- Lo que queda en el banco: su saldo y las tarjetas por abonar, menos lo que falta que aparezca (20261231129000).
    'funds', jsonb_strip_nulls(jsonb_build_object(
      'bank', case when v_funds ? 'bank' then (v_funds->>'bank')::bigint + coalesce((v_funds->>'cards')::bigint, 0)
                                               - public.bank_waiting_internal(v_tenant, now()) end,
      'bank_at', v_funds->'bank_at', 'cash', v_funds->'cash')),
$new$)));

commit;
