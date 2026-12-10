-- Vuelta atrás de 20261209214700_workshop_calendar_days.sql (R-48).
--
-- Devuelve la pasada de los recordatorios a como estaba en producción el
-- 2026-12-09 antes de la migración (leída con pg_get_functiondef): la semana
-- de Google y todos los feriados nacionales cerrados. Apaga los tres
-- disparadores (`disable trigger` pide el candado que las lecturas no
-- estorban; `drop trigger` pediría `tenants` entera), así nada nuevo entra
-- al calendario ni corre recordatorios. Deja la tabla `workshop_calendar_days`
-- con lo que el taller anotó, y sus funciones de lectura, que nadie más
-- llama: volver a aplicar la migración la retoma sin perder nada (después de
-- `enable trigger` de los tres).
--
-- Se corre con scripts/db/query.sh production --write --file, con
-- VINABIKE_DB_WRITE_CONFIRM=production.

begin;

set local lock_timeout = '5s';

alter table public.tenants disable trigger trg_seed_workshop_calendar_on_tenant;
alter table public.chile_public_holidays disable trigger trg_seed_workshop_calendar_on_holiday;
alter table public.workshop_calendar_days disable trigger trg_workshop_calendar_moves_reminders;

CREATE OR REPLACE FUNCTION public.workshop_notice_open_slot_internal(p_tenant_id uuid, p_at timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_raw text;
  v_periods jsonb;
  v_period jsonb;
  v_local timestamp := p_at at time zone 'America/Santiago';
  v_day date;
  v_opens time;
  v_closes time;
  v_best time;
begin
  -- La primera hora abierta del taller desde [p_at], en los 14 días
  -- siguientes y sin feriados. Sin horario publicado, [p_at] tal cual: el
  -- despacho igual espera las 9 de la mañana.
  select setting.value into v_raw
    from public.website_settings setting
   where setting.tenant_id = p_tenant_id
     and setting.key = 'business_hours_json';
  begin
    v_periods := v_raw::jsonb -> 'periods';
  exception when others then
    return p_at;
  end;
  if v_periods is null or jsonb_typeof(v_periods) <> 'array' or jsonb_array_length(v_periods) = 0 then
    return p_at;
  end if;

  for v_offset in 0..14 loop
    v_day := v_local::date + v_offset;
    continue when exists (
      select 1 from public.chile_public_holidays holiday where holiday.holiday_date = v_day);
    v_best := null;
    for v_period in select value from jsonb_array_elements(v_periods)
    loop
      -- Los días de Google: 0 es domingo.
      continue when (v_period #>> '{open,day}') is distinct from extract(dow from v_day)::integer::text
        or coalesce(v_period #>> '{open,time}', '') !~ '^([01][0-9]|2[0-3])[0-5][0-9]$'
        or coalesce(v_period #>> '{close,time}', '') !~ '^([01][0-9]|2[0-3])[0-5][0-9]$';
      v_opens := make_time(substr(v_period #>> '{open,time}', 1, 2)::integer,
                           substr(v_period #>> '{open,time}', 3, 2)::integer, 0);
      v_closes := make_time(substr(v_period #>> '{close,time}', 1, 2)::integer,
                            substr(v_period #>> '{close,time}', 3, 2)::integer, 0);
      if v_offset = 0 then
        continue when v_local::time >= v_closes;
        v_opens := greatest(v_opens, v_local::time);
      end if;
      v_best := least(coalesce(v_best, v_opens), v_opens);
    end loop;
    if v_best is not null then
      return (v_day + v_best) at time zone 'America/Santiago';
    end if;
  end loop;
  return p_at;
end;
$function$

;

revoke all on function public.workshop_notice_open_slot_internal(uuid, timestamptz)
  from public, anon, authenticated;

commit;
