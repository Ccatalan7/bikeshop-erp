-- La caja se cuenta una vez por semana.
--
-- «Hoy» la pedía todos los días al cerrar, y el aviso de cierre repetía «la caja sin
-- contar» cada noche: siete de siete. Desde que se puede contar en el ERP (17-12-2026)
-- nadie la contó. Antes, por chat, se contaba más o menos cada ocho días, y casi siempre
-- entre las once y las seis de la tarde, no a la hora de cerrar. Un pedido que nadie
-- cumple deja de leerse, y éste es el único control del efectivo.
--
-- Ahora toca a los siete días del último conteo: ese día sale desde la mañana, y sigue
-- ahí hasta que se cuenta. El aviso de cierre la nombra sólo cuando ya tocaba, con los
-- días que lleva. Contarla antes siempre se puede.

begin;

set local lock_timeout = '3s';

do $guard$
declare
  v_old record;
begin
  for v_old in select * from (values
      ('agent_today_cash_internal', '18bd095370b70eed186ab0e4c02db633'),
      ('day_close_cash_internal', '1748655acacf27195f85490e1efbc324'),
      ('day_close_notice_internal', 'd6fa5a87a0dfea2baf53748fb16fd3ea')) as known(name, body)
  loop
    if (select md5(prosrc) from pg_proc
         where pronamespace = 'public'::regnamespace and proname = v_old.name) is distinct from v_old.body then
      raise exception 'Revisar %: cambió desde que se escribió esta migración', v_old.name;
    end if;
  end loop;
end;
$guard$;

create or replace function public.cash_count_days_internal(p_counted_at timestamptz, p_day date, p_zone text)
 returns integer
 language sql
 stable
 set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select p_day - (p_counted_at at time zone p_zone)::date
$function$;
comment on function public.cash_count_days_internal(timestamptz, date, text) is
  'Cuántos días lleva la caja sin contarse, en días del taller.';

create or replace function public.cash_count_due_internal(p_counted_at timestamptz, p_day date, p_zone text)
 returns boolean
 language sql
 stable
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- El ritmo vive aquí: «Hoy» y el cierre del día preguntan lo mismo.
  select p_counted_at is null or public.cash_count_days_internal(p_counted_at, p_day, p_zone) >= 7
$function$;
comment on function public.cash_count_due_internal(timestamptz, date, text) is
  'Si toca contar la caja: una vez por semana, a los siete días del último conteo.';
revoke all on function public.cash_count_days_internal(timestamptz, date, text) from public, anon, authenticated;
revoke all on function public.cash_count_due_internal(timestamptz, date, text) from public, anon, authenticated;

create or replace function public.agent_today_cash_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with place as (
    select zone.name as zone, (p_now at time zone zone.name)::date as day
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), shift as (
    select max(period.closes_at) as closes_at
      from place, public.workshop_open_periods_internal(p_tenant_id, place.day, place.day) period
  ), last as (
    select counts.counted, counts.difference, counts.counted_at
      from public.cash_counts counts
     where counts.tenant_id = p_tenant_id and counts.replaced_by is null
     order by counts.counted_at desc limit 1
  ), moment as (
    select place.day, place.zone, shift.closes_at, last.*,
           -- Desde 45 minutos antes de cerrar, y hasta que termine el día.
           coalesce(p_now >= shift.closes_at - interval '45 minutes', false) as closing,
           public.cash_count_due_internal(last.counted_at, place.day, place.zone) as due
      from place cross join shift left join last on true
  )
  -- Una sola por día: al acercarse el cierre sube, y un «Después» de la mañana
  -- ya no vale. A quien nunca ha contado se le ofrece sólo al cerrar. Hasta ahí va
  -- «con calma»: con «first», una app anterior a la 1.24.0 la pondría de portada con
  -- «Al cerrar»; con «days», la nueva la muestra entre lo que no espera.
  select 'cash:' || moment.day, 'cash_count',
         case when moment.closing then 'first' else 'calm' end, 'shop',
         case when moment.closing then 90 else 50 end::numeric, null::timestamptz,
         case when moment.closing then moment.closes_at - interval '45 minutes' end,
         jsonb_strip_nulls(jsonb_build_object('cash', jsonb_build_object(
           'last_at', moment.counted_at, 'last', moment.counted::bigint, 'last_difference', moment.difference::bigint,
           'days', public.cash_count_days_internal(moment.counted_at, moment.day, moment.zone))))
    from moment
   where public.tenant_cash_account_internal(p_tenant_id) is not null
     and moment.due and (moment.closing or moment.counted_at is not null)

  union all
  select 'freight:' || box.freight_order, 'freight_pay',
         case when box.delivered_at > p_now - interval '2 days' then 'first' else 'calm' end, 'shop', 36::numeric,
         box.delivered_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object('freight', jsonb_build_object(
           'order', box.freight_order, 'carrier', box.carrier, 'supplier', box.supplier_name,
           'amount', box.amount::bigint, 'received_by', box.received_by, 'at', box.delivered_at)))
    from public.freight_to_record_internal(p_tenant_id) box
$function$;

create or replace function public.day_close_cash_internal(p_tenant_id uuid, p_scheduled timestamp with time zone, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- Ventana de Hoy y cuenta vigente de cash_count_context_v1.
  with account as materialized (
    select public.tenant_cash_account_internal(p_tenant_id) as id, public.workshop_time_zone_internal(p_tenant_id) as zone
  ), last_count as (
    select c.counted_at, c.difference from public.cash_counts c
     where c.tenant_id=p_tenant_id and c.cash_account_id=(select id from account)
       and c.replaced_by is null and c.counted_at<=p_now
     order by c.counted_at desc, c.id desc limit 1
  )
  select jsonb_build_object('used', a.used,
     'counted', a.used and coalesce(c.counted_at>=p_scheduled-interval '90 minutes',false),
     'difference', case when a.used and c.counted_at>=p_scheduled-interval '90 minutes' then c.difference end,
     'last_at', c.counted_at, 'last_day', (c.counted_at at time zone a.zone)::date,
     -- Si ya tocaba: contada hace menos de una semana, no hay nada que pedir.
     'due', a.used and public.cash_count_due_internal(c.counted_at, (p_scheduled at time zone a.zone)::date, a.zone),
     'days', public.cash_count_days_internal(c.counted_at, (p_scheduled at time zone a.zone)::date, a.zone))
  from (select id is not null as used, zone from account) a
  left join last_count c on a.used
$function$;

do $patch$
declare
  v_def text := pg_get_functiondef((select oid from pg_proc
    where pronamespace = 'public'::regnamespace and proname = 'day_close_notice_internal'));
  v_old constant text := E'    cash := case when not (p_summary#>>''{cash,counted}'')::boolean then ''la caja sin contar''\n';
  v_new constant text := E'    -- Sin «due» viene de un cierre anterior a 20261230130000.\n'
    || E'    cash := case when not (p_summary#>>''{cash,counted}'')::boolean then\n'
    || E'        case when not coalesce((p_summary#>>''{cash,due}'')::boolean, true) then null\n'
    || E'             when (p_summary#>>''{cash,days}'')::int > 1 then ''la caja lleva ''||(p_summary#>>''{cash,days}'')||'' días sin contar''\n'
    || E'             else ''la caja sin contar'' end\n';
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'day_close_notice_internal ya no dice lo que esta migración busca';
  end if;
  execute replace(v_def, v_old, v_new);
end;
$patch$;

commit;
