-- Al entregar, lo que quedó pendiente (2026-12-17).
--
-- La mayoría de las bicicletas no vuelve pronto: si lo que se sacó de un presupuesto
-- sólo sale cuando la bici vuelve, casi nunca sale. El momento de contarlo es cuando
-- el cliente la retira. La tarjeta de retiro de «Hoy» trae lo que
-- quedó pendiente en esa bici, con el motivo que anotó el diagnóstico, y el asistente
-- lo lee en la misma fila.
--
-- Es una ayuda de la tarjeta: si no se puede leer, la tarjeta sale igual.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217120000_the_pickup_says_what_is_pending.sql

begin;

set local lock_timeout = '5s';

-- Lo pendiente de la bici de cada trabajo: `{trabajo: {count, total, lines}}`.
create function public.agent_today_pending_internal(p_tenant_id uuid, p_job_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  if coalesce(cardinality(p_job_ids), 0) = 0 then
    return '{}'::jsonb;
  end if;
  return coalesce((
    with bikes as (
      select distinct job.id as job_id, coalesce(job_bike.bike_id, job.bike_id) as bike_id
        from public.mechanic_jobs job
        left join public.mechanic_job_bikes job_bike on job_bike.job_id = job.id and job_bike.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id
         and job.id = any (p_job_ids)
    ), pending as materialized (
      select * from public.bike_pending_work_internal(
        p_tenant_id, array(select distinct bikes.bike_id from bikes where bikes.bike_id is not null))
    ), named as (
      -- Dos filas de lo mismo, adelante y atrás, se cuentan en una.
      select bikes.job_id, pending.short_name as name, sum(pending.quantity) as quantity, sum(pending.total) as total,
             nullif(string_agg(distinct pending.reason, ' · '), '') as reason, bool_or(pending.basis <> 'job') as told
        from bikes join pending on pending.bike_id = bikes.bike_id
       group by bikes.job_id, pending.short_name
    )
    select jsonb_object_agg(per_job.job_id, per_job.data)
      from (
        select named.job_id, jsonb_build_object('count', count(*), 'total', sum(named.total),
                 'lines', jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', named.name, 'quantity', named.quantity,
                   'total', named.total, 'reason', named.reason, 'told', named.told)) order by named.total desc, named.name)) as data
          from named group by named.job_id
      ) per_job), '{}'::jsonb);
exception when others then
  raise warning 'agent_today_pending_internal: %', sqlerrm;
  return '{}'::jsonb;
end;
$$;

CREATE OR REPLACE FUNCTION public.agent_today_rows_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with listed as materialized (
    select l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end) as item
      from jsonb_array_elements(public.agent_today_list_internal(p_tenant_id, p_actor, p_now)) l(item)
      left join lateral (
        select m.decision, m.until from public.agent_today_marks m
         where m.tenant_id = p_tenant_id and m.item_key = l.item->>'item_key' and m.decision <> 'acted'
           and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
         order by m.created_at desc limit 1) mark on true
     where coalesce(mark.decision, '') not in ('done', 'dismissed')
  ), pending as materialized (
    -- Lo que hay que contarle a quien retira, en una sola lectura.
    select public.agent_today_pending_internal(p_tenant_id, array(
             select (listed.item#>>'{data,job,id}')::uuid from listed
              where listed.item->>'kind' in ('job_pickup', 'job_unclaimed'))) as by_job
  )
  select coalesce(jsonb_agg(
           case when listed.item->>'kind' in ('job_pickup', 'job_unclaimed') and pending.by_job ? (listed.item#>>'{data,job,id}')
             then jsonb_set(listed.item, '{data,pending}', pending.by_job->(listed.item#>>'{data,job,id}'))
             else listed.item end), '[]'::jsonb)
    from listed cross join pending
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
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
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total) end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que se sacó de su presupuesto: se le cuenta al entregar (20261217120000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then (
      select 'quedó pendiente ' || public.agent_money_internal((p_data#>>'{pending,total}')::numeric) || ': '
             || string_agg(l.line->>'name' || coalesce(' (' || (l.line->>'reason') || ')', ''), ', ' order by l.n)
             || case when (p_data#>>'{pending,count}')::integer > 4 then ' y ' || ((p_data#>>'{pending,count}')::integer - 4) || ' más' else '' end
        from jsonb_array_elements(case when jsonb_typeof(p_data#>'{pending,lines}') = 'array' then p_data#>'{pending,lines}' else '[]'::jsonb end)
             with ordinality l(line, n) where l.n <= 4) end,
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

revoke all on function public.agent_today_pending_internal(uuid, uuid[]) from public, anon, authenticated, service_role;

commit;
