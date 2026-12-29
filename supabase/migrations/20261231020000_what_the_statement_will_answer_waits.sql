-- Lo que la próxima cartola va a contestar no se pregunta (dueño, 2026-12-29: «va acumulando muchas cosas que hay que saldarlas
-- manualmente día a día, pero yo no tengo tiempo para hacer eso»).
--
-- Un sueldo, el IVA, el arriendo o lo que alguien anotó se paga por transferencia, y el ERP recién lo ve cuando llega la cartola.
-- Mientras tanto «Hoy» preguntaba todos los días si se había pagado. Ahora:
--
--   · se recuerda antes de vencer y hasta tres días después, como siempre;
--   · después espera: sale de la lista y del número, y queda en `waiting`, una línea cerrada que se abre y se puede contestar a mano;
--   · cuando la cartola ya cubre el pago y no está, vuelve arriba, como algo que falta pagar.
--
-- Hasta cuándo se mira la cartola sale de lo que pasó: un sueldo y el arriendo salen a lo más cinco días después de vencer, así que
-- si no están, algo falló y se pregunta hasta que alguien conteste. El IVA y lo anotado se pagan juntos y a veces doce días después:
-- se miran doce, y si no están se preguntan tres días por cada cartola que llega.
--
-- Nunca esconde un pago sin avisar: con más de 35 días sin cartola se pregunta todo igual, y una semana de sueldos que nadie guardó
-- se sigue preguntando, porque la cartola no tiene con qué calzarla. Lo del mes pasado no se borra al cambiar de mes.
--
-- Interruptor: `company_settings.agent_today_statement_mode` = `on`. Sin él, todo como antes.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «Los pagos». Prueba: supabase/tests/what_the_statement_will_answer_waits.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231020000_what_the_statement_will_answer_waits.sql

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

create function public.agent_today_statement_mode_internal(p_tenant_id uuid)
returns boolean
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select exists (select 1 from public.company_settings s
                  where s.tenant_id = p_tenant_id and s.key = 'agent_today_statement_mode' and lower(btrim(s.value)) = 'on')
$$;

-- Hasta qué día se conoce el banco de las transferencias, y desde cuándo.
create function public.bank_statement_through_internal(p_tenant_id uuid, p_now timestamptz default now())
returns table(through date, read_on date)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select statement.booking_date, (source.created_at at time zone zone.name)::date
    from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
    join public.bank_statement_imports source on source.tenant_id = p_tenant_id and source.created_at <= p_now
    join public.bank_statement_rows statement on statement.import_id = source.id and statement.tenant_id = p_tenant_id
   where statement.booking_date <= (p_now at time zone zone.name)::date
     and source.erp_account_id = (select method.account_id from public.payment_methods method
                                   where method.tenant_id = p_tenant_id and method.code = 'transfer' and method.account_id is not null
                                   order by method.is_active desc, method.sort_order limit 1)
   order by statement.booking_date desc, source.created_at
   limit 1
$$;

-- Qué se hace con un pago que no aparece hecho: `ask` como siempre, `waits` la cartola, `missing` en la que ya llegó.
create function public.bill_statement_says_internal(p_today date, p_due_on date, p_late_by_habit boolean, p_through date, p_read_on date)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when p_today <= p_due_on + 3 or p_through is null or p_today - p_through > 35 then 'ask'
    when p_through >= p_due_on + case when p_late_by_habit then 12 else 5 end and (not p_late_by_habit or p_today <= p_read_on + 3) then 'missing'
    else 'waits' end
$$;

create function public.agent_today_bills_all_internal(p_tenant_id uuid, p_now timestamptz)
returns table(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb, waits boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with place as (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), bank as (
    -- Sin el ajuste no hay cartola que esperar.
    select max(seen.through) as through, max(seen.read_on) as read_on
      from public.bank_statement_through_internal(p_tenant_id, p_now) seen
     where public.agent_today_statement_mode_internal(p_tenant_id)
  ), bills as (
    select 'bill:' || bill.bill_key as item_key, bill.unclear, bill.kind in ('vat', 'planned') as late_by_habit, true as can_match, bill.due_on,
           jsonb_strip_nulls(jsonb_build_object(
             'key', bill.bill_key, 'kind', bill.kind, 'title', public.bill_title_internal(bill.kind, bill.label, bill.month),
             'amount', bill.amount::bigint, 'on', bill.due_on, 'estimated', case when bill.estimated then true end)) as bill
      from place cross join lateral public.bills_ahead_internal(p_tenant_id, place.today + 5, p_now) bill
     where bill.kind in ('vat', 'monthly', 'planned')
    union all
    -- Los sueldos, desde que la semana está guardada o, si nadie la guardó, desde el lunes.
    select 'bill:wages:' || owed.week, false, false, owed.voucher_id is not null, owed.due_on,
           jsonb_strip_nulls(jsonb_build_object(
             'key', 'wages:' || owed.week, 'kind', 'wages', 'title', 'Sueldos de la semana',
             'amount', round(owed.amount)::bigint, 'on', owed.due_on, 'estimated', case when owed.estimated then true end,
             'ref', owed.voucher_id))
      from place cross join lateral public.wages_owed_internal(p_tenant_id, p_now) owed
     where round(owed.amount) > 0 and owed.due_on <= place.today + 5
  ), judged as (
    select bills.*, place.today, bank.through,
           case when bills.can_match then public.bill_statement_says_internal(place.today, bills.due_on, bills.late_by_habit, bank.through, bank.read_on)
                else 'ask' end as says
      from bills cross join place cross join bank
  )
  -- Lo que la cartola dijo que no está deja de ser una duda: falta pagarlo.
  select judged.item_key,
         case when judged.unclear and judged.says <> 'missing' then 'bill_unclear' else 'bill_due' end,
         case when judged.says = 'missing' or (not judged.unclear and judged.due_on <= judged.today + 1) then 'first' else 'calm' end, 'owner',
         case when judged.unclear and judged.says <> 'missing' then 5 else 3 end::numeric, judged.due_on::timestamp at time zone 'UTC', null::timestamptz,
         jsonb_build_object('bill', judged.bill || case when judged.says = 'missing' then jsonb_build_object('missing', judged.through) else '{}'::jsonb end),
         judged.says = 'waits'
    from judged
$$;

create or replace function public.agent_today_bills_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select bill.item_key, bill.kind, bill.grp, bill.audience, bill.rank, bill.sort_at, bill.fresh_at, bill.data
    from public.agent_today_bills_all_internal(p_tenant_id, p_now) bill
   where not bill.waits
$$;

-- Lo que espera la cartola: cuántos, cuánto suman, hasta qué día llega la última y cada uno, con la misma forma que en la lista.
create function public.agent_today_waiting_internal(p_tenant_id uuid, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with waits as (
    select jsonb_build_object('item_key', bill.item_key, 'kind', bill.kind, 'sort_at', bill.sort_at, 'data', bill.data) as item, bill.sort_at, bill.item_key
      from public.agent_today_bills_all_internal(p_tenant_id, p_now) bill
      left join lateral (
        select m.decision from public.agent_today_marks m
         where m.tenant_id = p_tenant_id and m.item_key = bill.item_key and m.decision not in ('acted', 'opened')
         order by m.created_at desc limit 1) mark on true
     where bill.waits and coalesce(mark.decision, '') not in ('done', 'dismissed')
  ), rows as (
    -- Dos semanas de sueldos son una fila, como en la lista.
    select r.value as item, r.n
      from jsonb_array_elements(public.agent_today_join_repeated_internal(
             (select jsonb_agg(waits.item order by waits.sort_at, waits.item_key) from waits))) with ordinality r(value, n)
  )
  select case when count(*) > 0 then jsonb_build_object(
           'n', count(*), 'total', sum((rows.item#>>'{data,bill,amount}')::bigint),
           'through', (select seen.through from public.bank_statement_through_internal(p_tenant_id, p_now) seen),
           'items', jsonb_agg(jsonb_build_object('key', rows.item->'item_key', 'kind', rows.item->'kind', 'group', 'calm', 'audience', 'owner')
                              || (rows.item->'data') order by rows.n)) end
    from rows
$$;

revoke all on function public.agent_today_statement_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.bank_statement_through_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.bill_statement_says_internal(date, date, boolean, date, date) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_bills_all_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_waiting_internal(uuid, timestamptz) from public, anon, authenticated, service_role;

-- El arriendo de fin de mes que espera la cartola no se pierde porque empezó otro mes.
select pg_temp.patch_function('public.bills_ahead_internal(uuid, date, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$      cross join lateral generate_series(place.this_month::timestamp, date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
$a$,
$b$      cross join lateral generate_series(
        place.this_month::timestamp - make_interval(months => case when public.agent_today_statement_mode_internal(p_tenant_id) then 1 else 0 end),
        date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
$b$)));

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($a$               -- Dejó de ser de hoy sin que nadie lo hiciera.
$a$,
$b$               -- Dejó de ser de hoy sin que nadie lo hiciera.
               when i.kind in ('bill_due', 'bill_unclear') and exists (
                      select 1 from public.agent_today_bills_all_internal(v_tenant, v_now) bill where bill.item_key = i.item_key and bill.waits) then 'moved'
$b$),
  jsonb_build_array($a$    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
$a$,
$b$    -- Lo que va a contestar la cartola, para quien ve los pagos (20261231020000).
    'waiting', case when (v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))
                      and public.agent_today_kind_reaches_me_internal(v_tenant, 'bill_due') and public.agent_today_statement_mode_internal(v_tenant)
                    then public.agent_today_waiting_internal(v_tenant, v_now) end,
    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
$b$)));

commit;
