-- El asistente sabe qué hora es en el taller, cuándo abre y cuándo viene cada
-- uno.
--
-- Nadie le decía la fecha ni el horario: una tarea para «mañana a primera hora»
-- la propuso a las 9:00, y el taller abre a las 10:30.
--
-- «Puedo pasar mañana am», dicho el martes, le llegaba tal cual el miércoles: el
-- asistente contestaba «dijeron que pasaban mañana, ojo si eso fue ayer». La
-- visita ya trae su ventana (`from`, `to`); se escribe como en la pantalla.

create or replace function public.agent_today_visit_internal(p_visit jsonb, p_now timestamptz, p_zone text)
returns text
language sql
stable
set search_path = pg_catalog
as $function$
  select concat_ws(' ',
    case when p_now > v.ends + interval '15 minutes' then 'quedó de venir' else 'viene' end,
    case when v.days <= 0 then 'hoy' when v.days = 1 then 'mañana' else 'el ' || to_char(v.starts, 'DD-MM') end,
    case when v.span = interval '0' then 'a las ' || to_char(v.starts, 'HH24:MI')
         when v.span >= interval '6 hours' then null
         when v.span > interval '90 minutes' and extract(hour from v.stops) <= 13 then 'en la mañana'
         when v.span > interval '90 minutes' and extract(hour from v.starts) >= 14 then 'en la tarde'
         else 'entre ' || to_char(v.starts, 'HH24:MI') || ' y ' || to_char(v.stops, 'HH24:MI') end)
    from (select t.ends, t.ends - t.begins as span,
                 t.begins at time zone p_zone as starts, t.ends at time zone p_zone as stops,
                 (t.begins at time zone p_zone)::date - (p_now at time zone p_zone)::date as days
            from (select (p_visit->>'from')::timestamptz as begins, (p_visit->>'to')::timestamptz as ends) t
           where t.begins is not null and t.ends is not null) v
$function$;

create or replace function public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamptz, p_zone text)
returns text
language sql
stable
set search_path = pg_catalog, public
as $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      else coalesce(ask, 'Pendiente') end,
    bike, number,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total) end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end), 480)
    from f
$function$;

revoke all on function public.agent_today_visit_internal(jsonb, timestamptz, text) from public, anon, authenticated, service_role;

create or replace function public.assistant_shop_clock_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '1500ms'
as $function$
declare
  v_tenant uuid;
  v_zone text;
  v_local timestamp;
  v_days constant text[] := array['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  v_zone := public.workshop_time_zone_internal(v_tenant);
  v_local := statement_timestamp() at time zone v_zone;
  return jsonb_build_object(
    'today', v_days[extract(dow from v_local)::integer + 1] || to_char(v_local, ' DD-MM-YYYY'),
    -- A la media hora: con el minuto exacto, cada pregunta botaría lo que el
    -- proveedor ya tiene guardado de la conversación, y se paga de nuevo.
    'time', to_char(date_trunc('hour', v_local)
                      + case when extract(minute from v_local) >= 30 then interval '30 minutes' else interval '0' end, 'HH24:MI'),
    'zone', v_zone,
    'open', coalesce((
      select jsonb_agg(v_days[extract(dow from p.open_day)::integer + 1] || to_char(p.open_day, ' DD-MM') || ' de '
                         || to_char(p.opens_at at time zone v_zone, 'HH24:MI') || ' a ' || to_char(p.closes_at at time zone v_zone, 'HH24:MI')
                       order by p.opens_at)
        from public.workshop_open_periods_internal(v_tenant, v_local::date, v_local::date + 7) p), '[]'::jsonb));
end;
$function$;

revoke all on function public.assistant_shop_clock_v1() from public, anon, service_role;
grant execute on function public.assistant_shop_clock_v1() to authenticated;
