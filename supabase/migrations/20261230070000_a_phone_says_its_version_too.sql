-- Un celular también dice qué versión corre.
--
-- «Hoy» avisa de un computador que sigue un día entero en una versión anterior.
-- De un celular no se sabía nada: su app no lo anotaba y sus comandos del taller
-- llegaban sin versión. En diciembre de 2026 uno pasó cinco días con una vieja, y en
-- Android nada se instala solo: espera un toque.

begin;

set local lock_timeout = '3s';

do $guard$
begin
  if (select md5(prosrc) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'agent_today_apps_internal') is distinct from 'fde956240e64db567eeb61072b5ae66b'
     or (select md5(prosrc) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'agent_today_line_internal') is distinct from 'ff0d6734b579eb26f6e953a416a56e43' then
    raise exception 'Revisar agent_today_apps_internal y agent_today_line_internal: cambiaron desde que se escribió esta migración';
  end if;
end;
$guard$;

create or replace function public.agent_today_apps_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with used as (
    select i.user_id, i.platform, i.version, i.seen_at as at, i.waiting_for from public.app_installations i
     where i.tenant_id = p_tenant_id and i.platform in ('macos', 'android') and i.seen_at > p_now - interval '14 days'
    union all
    select a.user_id, a.client_platform, a.app_version, a.received_at, null from public.workshop_command_attempts a
     where a.tenant_id = p_tenant_id and a.client_platform in ('macos', 'android') and a.received_at > p_now - interval '14 days'
  ), last as (
    -- Una persona trabaja en el computador y en su celular: cada uno con su versión.
    select distinct on (u.user_id, u.platform) u.user_id, u.platform, u.at, u.waiting_for, split_part(split_part(u.version, '-v', 2), '-', 1) as name,
           substring(u.version from '-([0-9]+)$')::bigint as build
      from used u where u.version ~ ('^' || u.platform || '-v[0-9.]+-[0-9]+$')
     order by u.user_id, u.platform, u.at desc
  ), known as (
    select v.platform, split_part(split_part(v.version, '-v', 2), '-', 1) as name, substring(v.version from '-([0-9]+)$')::bigint as build, v.seen_since
      from public.app_versions_seen v
     where v.tenant_id = p_tenant_id and v.platform in ('macos', 'android') and v.version ~ ('^' || v.platform || '-v[0-9.]+-[0-9]+$')
  )
  select 'app:' || l.user_id || case when l.platform = 'android' then ':android' else '' end || ':' || l.name, 'app_behind', 'calm', 'owner', 6::numeric, n.since, null::timestamptz,
         jsonb_build_object('app', jsonb_strip_nulls(jsonb_build_object('user_id', l.user_id, 'person', coalesce(p.name, 'el taller'),
           'device', case when l.platform = 'android' then 'phone' end,
           'version', l.name, 'latest', n.latest, 'since', n.since, 'waiting', l.waiting_for)))
    from last l
   cross join lateral (
      select min(k.seen_since) as since, (array_agg(k.name order by k.build desc))[1] as latest from known k where k.platform = l.platform and k.build > l.build) n
    left join lateral (
      select nullif(split_part(btrim(e.first_name), ' ', 1), '') as name from public.employees e
       where e.tenant_id = p_tenant_id and (e.user_id = l.user_id
          or e.id = (select u.employee_id from public.user_profiles u where u.user_id = l.user_id and u.tenant_id = p_tenant_id))
       limit 1) p on true
     -- Un día entero con una más nueva afuera, y siguió usando la suya: si no,
     -- sólo estaba apagado.
   where n.since < p_now - interval '24 hours' and l.at > n.since + interval '24 hours'
$function$;

create or replace function public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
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
      when p_kind = 'job_reply' and p_data#>>'{said,step}' = 'adjust_quote' then 'Ajustar el presupuesto de ' || coalesce(who, number)
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      when p_kind = 'job_quote' and p_data#>>'{missing,sent}' is not null
        then 'Completar el presupuesto de ' || coalesce(who, number)
      when p_kind in ('job_quote', 'job_diagnose', 'job_workshop') then case p_data#>>'{job,step}'
        when 'diagnose' then 'Diagnosticar la de ' || coalesce(who, number)
        when 'start' then 'Empezar la de ' || coalesce(who, number)
        when 'finish' then 'Terminar la de ' || coalesce(who, number)
        when 'send_quote' then 'Enviar el presupuesto a ' || coalesce(who, number)
        when 'resend_quote' then 'Reenviar el presupuesto a ' || coalesce(who, number)
        else concat_ws(' · ', 'Falta ' || coalesce(public.workshop_step_label_internal(p_data#>>'{job,step}'),
                                                   'revisar el trabajo'), who) end
      else case p_kind
      when 'bank_closed' then concat_ws(' · ',p_data->>'title',p_data->>'detail')
      when 'bank_question' then concat_ws(' · ',p_data->>'title',p_data->>'detail')
      when 'bank_unread' then concat_ws(' · ',p_data->>'title',p_data->>'detail')
      when 'bank_commission' then concat_ws(' · ',p_data->>'title',p_data->>'detail')
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then coalesce('Toca pedirle a ' || (p_data#>>'{turn,supplier}') || ': ' || many || case when many = '1' then ' cosa' else ' cosas' end || ' ya en su carro',
                                         'Pedir ' || many || ' cosas a los proveedores')
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'not_delivered' then public.agent_today_title_internal(p_kind, p_data)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'part_buy' then 'Pedir ' || coalesce(p_data#>>'{part,spoken}', p_data#>>'{part,name}') || ' de ' || coalesce(who, number)
      when 'part_which' then 'Anotar qué repuesto espera la de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_stock' then 'Confirmar el stock del pedido web ' || (p_data#>>'{web,number}') || coalesce(': ' || (p_data#>>'{web,what}'), '')
      when 'web_transfer' then 'No llega la transferencia del pedido web ' || (p_data#>>'{web,number}')
      when 'web_receipt' then 'Revisar el comprobante del pedido web ' || (p_data#>>'{web,number}')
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
      when 'cash_count' then 'Contar la caja'
      when 'stock_count' then 'Contar en la bodega: ' || lower(p_data#>>'{shelf,label}') || case when many = 1 then ' (1 producto)' else ' (' || many || ' productos)' end
      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
      when 'bill_due' then 'Pagar ' || (p_data#>>'{bill,title}')
      when 'bill_unclear' then (p_data#>>'{bill,title}') || ' no aparece pagado'
      when 'month_review' then (p_data#>>'{month,title}') || ' cerró'
      when 'app_behind' then case when p_data#>>'{app,device}' = 'phone' then 'El celular de ' else 'El programa de ' end || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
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
         when p_kind like 'job_%' then public.agent_money_internal(total)
           || coalesce(', quedaría en ' || public.agent_money_internal(case when p_data#>>'{said,step}' = 'adjust_quote' then (p_data#>>'{ask,total_after}')::numeric end)
                       || ' sin ' || (select string_agg(lower(gone->>'name'), ', ') from jsonb_array_elements(p_data#>'{ask,leaves}') gone), '') end,
    case when p_kind = 'stock_buy' then concat_ws(' · ', coalesce(public.agent_money_internal((p_data->>'payable')::numeric) || ' con IVA',
                                               public.agent_money_internal((p_data->>'net')::numeric) || ' neto'),
                                               'última compra hace ' || (p_data#>>'{turn,days}') || ' días')
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
    -- La bici que salió de un trabajo y no está en ninguno (20261220081507).
    case when p_data ? 'loose' then concat_ws(' · ', who,
      'salió ' || public.agent_today_ago_internal((p_data#>>'{loose,left_at}')::timestamptz, p_now, p_zone),
      (select string_agg(a.value, ', ') from jsonb_array_elements_text(p_data#>'{loose,asks}') a),
      public.agent_money_internal((p_data#>>'{loose,total}')::numeric)) end,
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'cash_count' then 'la última ' || public.agent_today_ago_internal((p_data#>>'{cash,last_at}')::timestamptz, p_now, p_zone)
           || ', ' || public.agent_money_internal((p_data#>>'{cash,last}')::numeric) end,
    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
           || ' en efectivo a ' || (p_data#>>'{freight,carrier}') end,
    case when p_kind in ('bill_due', 'bill_unclear') then public.agent_money_internal((p_data#>>'{bill,amount}')::numeric)
           || case when (p_data#>>'{bill,estimated}')::boolean then ' estimado' else '' end
           || case when p_kind = 'bill_due' then ', vence el ' else ', venció el ' end
           || to_char((p_data#>>'{bill,on}')::date, 'DD-MM') end,
    case when p_kind = 'month_review' then case when (p_data#>>'{month,result}')::numeric < 0 then 'faltaron ' else 'quedaron ' end
           || public.agent_money_internal(abs((p_data#>>'{month,result}')::numeric)) || ' después de pagar todo' end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'part_buy' then 'falta ' || public.agent_today_ago_internal((p_data#>>'{part,since}')::timestamptz, p_now, p_zone)
           || coalesce(', la última vez se compró a ' || (p_data#>>'{part,buy,supplier}'), '') end,
    case when p_kind in ('order_enter', 'order_coming') then 'espera ' || (select string_agg(coalesce(job->>'who', job->>'number'), ', ') from jsonb_array_elements(p_data#>'{order,waiting}') job) end,
    case when p_kind = 'order_coming' then 'atrasado ' || (p_data#>>'{order,late_days}') || case when p_data#>>'{order,late_days}' = '1' then ' día' else ' días' end end,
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

comment on column public.app_installations.ready_version is
  'La siguiente: en el computador ya está bajada; en el celular es la que se le ofrece, y espera un toque.';
comment on column public.app_installations.waiting_for is
  'Por qué la siguiente todavía no se instala: in_use, unsaved, saving, recent, tried, failed, off; en el celular, tap.';

commit;
