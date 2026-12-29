-- Vuelta atrás de 20261231020000: los pagos sin aparecer se preguntan todos los días. No borra nada; el ajuste puede quedar.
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

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($b$               -- Dejó de ser de hoy sin que nadie lo hiciera.
               when i.kind in ('bill_due', 'bill_unclear') and exists (
                      select 1 from public.agent_today_bills_all_internal(v_tenant, v_now) bill where bill.item_key = i.item_key and bill.waits) then 'moved'
$b$, $a$               -- Dejó de ser de hoy sin que nadie lo hiciera.
$a$),
  jsonb_build_array($b$    -- Lo que va a contestar la cartola, para quien ve los pagos (20261231020000).
    'waiting', case when (v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))
                      and public.agent_today_kind_reaches_me_internal(v_tenant, 'bill_due') and public.agent_today_statement_mode_internal(v_tenant)
                    then public.agent_today_waiting_internal(v_tenant, v_now) end,
    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
$b$, $a$    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
$a$)));

select pg_temp.patch_function('public.bills_ahead_internal(uuid, date, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$      cross join lateral generate_series(
        place.this_month::timestamp - make_interval(months => case when public.agent_today_statement_mode_internal(p_tenant_id) then 1 else 0 end),
        date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
$b$, $a$      cross join lateral generate_series(place.this_month::timestamp, date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
$a$)));

CREATE OR REPLACE FUNCTION public.agent_today_bills_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with place as (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  )
  select 'bill:' || bill.bill_key, case when bill.unclear then 'bill_unclear' else 'bill_due' end,
         case when not bill.unclear and bill.due_on <= place.today + 1 then 'first' else 'calm' end, 'owner',
         case when bill.unclear then 5 else 3 end::numeric, bill.due_on::timestamp at time zone 'UTC', null::timestamptz,
         jsonb_build_object('bill', jsonb_strip_nulls(jsonb_build_object(
           'key', bill.bill_key, 'kind', bill.kind, 'title', public.bill_title_internal(bill.kind, bill.label, bill.month),
           'amount', bill.amount::bigint, 'on', bill.due_on, 'estimated', case when bill.estimated then true end)))
    from place cross join lateral public.bills_ahead_internal(p_tenant_id, place.today + 5, p_now) bill
   where bill.kind in ('vat', 'monthly', 'planned')
  union all
  -- Los sueldos, desde que la semana está guardada o, si nadie la guardó, desde el lunes.
  select 'bill:wages:' || owed.week, 'bill_due',
         case when owed.due_on <= place.today + 1 then 'first' else 'calm' end, 'owner',
         3::numeric, owed.due_on::timestamp at time zone 'UTC', null::timestamptz,
         jsonb_build_object('bill', jsonb_strip_nulls(jsonb_build_object(
           'key', 'wages:' || owed.week, 'kind', 'wages', 'title', 'Sueldos de la semana',
           'amount', round(owed.amount)::bigint, 'on', owed.due_on, 'estimated', case when owed.estimated then true end,
           'ref', owed.voucher_id)))
    from place cross join lateral public.wages_owed_internal(p_tenant_id, p_now) owed
   where round(owed.amount) > 0 and owed.due_on <= place.today + 5
$function$;

drop function public.agent_today_waiting_internal(uuid, timestamptz);
drop function public.agent_today_bills_all_internal(uuid, timestamptz);
drop function public.bill_statement_says_internal(date, date, boolean, date, date);
drop function public.bank_statement_through_internal(uuid, timestamptz);
drop function public.agent_today_statement_mode_internal(uuid);

commit;
