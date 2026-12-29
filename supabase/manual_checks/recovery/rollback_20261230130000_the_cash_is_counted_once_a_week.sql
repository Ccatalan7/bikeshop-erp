-- Vuelve atrás 20261230130000: la caja se pide cada día al cerrar.
begin;
set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.agent_today_cash_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with place as (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day
  ), shift as (
    select max(period.closes_at) as closes_at
      from place, public.workshop_open_periods_internal(p_tenant_id, place.day, place.day) period
  ), last as (
    select counts.counted, counts.difference, counts.counted_at
      from public.cash_counts counts
     where counts.tenant_id = p_tenant_id and counts.replaced_by is null
     order by counts.counted_at desc limit 1
  ), before as (
    -- Cuándo cerró la última vez que el taller abrió.
    select max(period.closes_at) as closed_at
      from place, public.workshop_open_periods_internal(p_tenant_id, place.day - 10, place.day) period
     where period.closes_at < p_now
  ), moment as (
    select place.day, shift.closes_at, last.*,
           -- Desde 45 minutos antes de cerrar, y hasta que termine el día.
           p_now >= shift.closes_at - interval '45 minutes'
             and (last.counted_at is null or last.counted_at < shift.closes_at - interval '90 minutes') as closing,
           -- El último cierre quedó sin contar. A quien nunca ha contado se le
           -- ofrece sólo al cerrar.
           last.counted_at < before.closed_at - interval '90 minutes' as missed
      from place cross join shift cross join before left join last on true
  )
  -- Una sola por día: al acercarse el cierre sube, y un «Después» de la mañana
  -- ya no vale.
  select 'cash:' || moment.day, 'cash_count',
         case when moment.closing then 'first' else 'calm' end, 'shop',
         case when moment.closing then 90 else 2 end::numeric, null::timestamptz,
         case when moment.closing then moment.closes_at - interval '45 minutes' end,
         jsonb_strip_nulls(jsonb_build_object('cash', jsonb_build_object(
           'last_at', moment.counted_at, 'last', moment.counted::bigint, 'last_difference', moment.difference::bigint)))
    from moment
   where public.tenant_cash_account_internal(p_tenant_id) is not null
     and (moment.closing or moment.missed)

  union all
  select 'freight:' || box.freight_order, 'freight_pay',
         case when box.delivered_at > p_now - interval '2 days' then 'first' else 'calm' end, 'shop', 36::numeric,
         box.delivered_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object('freight', jsonb_build_object(
           'order', box.freight_order, 'carrier', box.carrier, 'supplier', box.supplier_name,
           'amount', box.amount::bigint, 'received_by', box.received_by, 'at', box.delivered_at)))
    from public.freight_to_record_internal(p_tenant_id) box
$function$
;

CREATE OR REPLACE FUNCTION public.day_close_cash_internal(p_tenant_id uuid, p_scheduled timestamp with time zone, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  -- Ventana de Hoy y cuenta vigente de cash_count_context_v1.
  with account as materialized (
    select public.tenant_cash_account_internal(p_tenant_id) as id
  ), last_count as (
    select c.counted_at, c.difference from public.cash_counts c
     where c.tenant_id=p_tenant_id and c.cash_account_id=(select id from account)
       and c.replaced_by is null and c.counted_at<=p_now
     order by c.counted_at desc, c.id desc limit 1
  )
  select jsonb_build_object('used', a.used,
     'counted', a.used and coalesce(c.counted_at>=p_scheduled-interval '90 minutes',false),
     'difference', case when a.used and c.counted_at>=p_scheduled-interval '90 minutes' then c.difference end,
     'last_at', c.counted_at, 'last_day', (c.counted_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date)
  from (select id is not null as used from account) a
  left join last_count c on a.used
$function$
;

CREATE OR REPLACE FUNCTION public.day_close_notice_internal(p_day date, p_summary jsonb)
 RETURNS TABLE(title text, body text)
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  days constant text[] := array['domingo','lunes','martes','miércoles','jueves','viernes','sábado'];
  delivered int := (p_summary->>'delivered')::int;
  waiting int := jsonb_array_length(p_summary->'waiting');
  deferred int := jsonb_array_length(p_summary->'later');
  undelivered int := (select count(*) from jsonb_array_elements(p_summary->'other') r
                       where r->>'kind'='not_delivered');
  other_count int := (select count(*) from jsonb_array_elements(p_summary->'other') r
                       where r->>'kind' is distinct from 'cash_count') - undelivered;
  delta numeric := (p_summary#>>'{cash,difference}')::numeric;
  cash text;
  replies text;
  later text;
begin
  title := 'Cerró el '||days[1+extract(dow from p_day)::int]||' · '||
    case when (p_summary->>'payments')::int=0 then 'sin cobros'
         else public.agent_money_internal((p_summary->>'collected')::numeric) end;
  if (p_summary#>>'{cash,used}')::boolean then
    cash := case when not (p_summary#>>'{cash,counted}')::boolean then 'la caja sin contar'
      when abs(delta)<100 then 'la caja calza'
      when delta<0 then 'faltan '||public.agent_money_internal(-delta)||' en caja'
      else 'sobran '||public.agent_money_internal(delta)||' en caja' end;
  end if;
  if waiting>0 then
    replies := case waiting when 1 then 'Quedó 1 cliente sin respuesta'
               else 'Quedaron '||waiting||' clientes sin respuesta' end;
  elsif coalesce((p_summary->>'incomplete')::boolean,false) then
    replies := 'Falta revisar las respuestas';
  elsif undelivered>0 then
    replies := case when undelivered=1 then '1 mensaje sin entregar'
                else undelivered||' mensajes sin entregar' end;
  elsif deferred=0 then
    replies := 'Todo contestado';
  end if;
  if deferred>0 then
    later := case deferred when 1 then '1 quedó' else deferred||' quedaron' end||
      coalesce(' para el '||days[1+extract(dow from (p_summary->>'next_day')::date)::int], ' para después');
  end if;
  if waiting>0 or coalesce((p_summary->>'incomplete')::boolean,false) then
    other_count := other_count + undelivered;
  end if;
  if cash='la caja sin contar' and waiting=0 then
    cash := 'falta contar la caja';
  end if;
  if replies is null then
    replies := later;
    later := null;
  end if;
  body := concat_ws('. ',
    case when delivered=1 then '1 entrega' when delivered>1 then delivered||' entregas' end,
    nullif(concat_ws(' y ',replies,cash),''),
    later,
    case when other_count=1 then '1 pendiente' when other_count>1 then other_count||' pendientes' end)||'.';
  return next;
end
$function$
;

do $check$
begin
  if (select string_agg(proname || ' ' || md5(prosrc), ', ' order by proname) from pg_proc
       where pronamespace = 'public'::regnamespace
         and proname in ('agent_today_cash_internal', 'day_close_cash_internal', 'day_close_notice_internal'))
     <> 'agent_today_cash_internal 18bd095370b70eed186ab0e4c02db633, day_close_cash_internal 1748655acacf27195f85490e1efbc324, day_close_notice_internal d6fa5a87a0dfea2baf53748fb16fd3ea' then
    raise exception 'Alguna función no volvió a la de antes';
  end if;
end;
$check$;

drop function public.cash_count_due_internal(timestamptz, date, text);
drop function public.cash_count_days_internal(timestamptz, date, text);
commit;
