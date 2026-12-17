-- Vuelta atrás de 20261217160000_what_the_diagnosis_asks: deja lo que le falta a una bici
-- como en 20261217110000, «Hoy» como en 20261217130000 y las filas de trabajos como en
-- 20261217040000. Se pierde lo que alguien marcó con «No hace falta».

begin;

set local lock_timeout = '5s';

create or replace function public.job_line_part_internal(p_profile text, p_category text, p_system_key text, p_name text)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $$
  select case
    when p_profile in ('brake_adjustment', 'brake_cable_replace_adjust', 'brake_service_general', 'caliper_service',
                       'hydraulic_brake_bleed', 'piston_clean_and_reset', 'rotor_truing') then 'brakes'
    when p_profile in ('bottom_bracket_adjustment', 'bottom_bracket_service') then 'bottom_bracket'
    when p_profile = 'headset_service' then 'headset'
    when p_profile = 'derailleur_adjustment' then 'shifting'
    when p_profile = 'chain_lube' then 'cleaning'
    when p_profile = 'hub_service' then 'hubs'
    when p_profile in ('wheel_build_and_true', 'wheel_truing') then 'truing'
    when p_profile in ('tube_replacement', 'tubeless_conversion') then 'tires'
    -- «Fundas y piolas» es de los frenos o de los cambios: lo dice la línea.
    when said.cat ~ '(cables y fundas|fundas y piolas)' then
      case when p_system_key like '%brake%' or said.name ~ 'fren' and said.name !~ 'cambio' then 'brakes' else 'shifting' end
    when said.cat ~ '/ frenos' then 'brakes'
    when said.cat ~ '/ motor' then 'bottom_bracket'
    when said.cat ~ '/ transmision / pinones' then 'sprockets'
    when said.cat ~ '/ transmision / (cadenas|missinglink)' then 'chain'
    when said.cat ~ '/ suspension' then 'suspension'
    when said.cat ~ '/ cambios' then 'shifting'
    when said.cat ~ '/ limpieza' then 'cleaning'
    when said.cat ~ '/ ruedas / mazas' then 'hubs'
    when said.cat ~ '/ ruedas / (neumaticos|camaras|tubeless)' then 'tires'
    when said.cat ~ '/ direccion / (juego|arana|espaciador)' or said.cat = 'servicio / direccion' then 'headset'
    -- Sin ficha, por cómo se llama.
    when said.name ~ '(manten|ajust|regul|servic|reempl|cambio de).*fren|pastilla|\mpatin' then 'brakes'
    when said.name ~ '(manten|ajust|servic).*direccion' then 'headset'
    when said.name ~ '(manten|ajust|servic).*motor' then 'bottom_bracket'
    when said.name ~ '(manten|ajust|servic).*maza' then 'hubs'
    when said.name ~ '(manten|ajust|regul).*cambio' then 'shifting'
    when said.name ~ 'centrado' then 'truing'
    when said.name ~ 'limpieza|oxido|lavado|lubricacion' then 'cleaning'
    when said.name ~ '\mcadena' then 'chain'
  end
  from (select translate(lower(coalesce(p_category, '')), 'áéíóúüñ', 'aeiouun') as cat,
               translate(lower(coalesce(p_name, '')), 'áéíóúüñ', 'aeiouun') as name) said
$$;

create or replace function public.bike_pending_work_internal(p_tenant_id uuid, p_bike_ids uuid[], p_job_id uuid default null)
returns table (
  declined_id uuid, item_id uuid, job_id uuid, job_number text, bike_id uuid, same_job boolean,
  basis text, name text, short_name text, detail text, item_type text, product_id uuid, quantity numeric,
  unit_price numeric, offered_unit_price numeric, total numeric, part text, reason text, note text,
  left_at timestamptz, item jsonb
)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with jobs as materialized (
    select job.id, job.job_number, job.bike_id, job.status_updated_at,
           coalesce(status.stage, public.job_status_default_stage(job.status)) = 'cerrado'
             and not public.mechanic_job_resolves_delivery(job.status, job.status_id) as cancelled
      from public.mechanic_jobs job
      left join public.job_statuses status
        on status.id = job.status_id and status.tenant_id = job.tenant_id
     where job.tenant_id = p_tenant_id
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
       and (job.id = p_job_id
         or job.bike_id = any (p_bike_ids)
         or job.id in (select job_bike.job_id from public.mechanic_job_bikes job_bike
                        where job_bike.tenant_id = p_tenant_id and job_bike.bike_id = any (p_bike_ids)))
  ), now_lines as materialized (
    select line.id, line.job_id, line.job_bike_id, coalesce(job_bike.bike_id, jobs.bike_id) as bike_id,
           line.created_at, line.quantity, line.unit_price, line.product_name, line.item_type,
           line.location_key, coalesce(line.product_id, line.service_product_id) as product_id,
           jobs.cancelled, jobs.status_updated_at, to_jsonb(line) as item,
           kind.is_service, kind.path, kind.part, kind.whole
      from jobs
      join public.mechanic_job_items line on line.job_id = jobs.id and line.tenant_id = p_tenant_id
      left join public.mechanic_job_bikes job_bike on job_bike.id = line.job_bike_id
      cross join lateral public.job_line_kind_internal(
        p_tenant_id, coalesce(line.product_id, line.service_product_id), line.item_type, line.system_key, line.product_name) kind
  ), gone as (
    select line.id as declined_id, line.item_id, line.job_id, line.job_bike_id, line.bike_id, line.product_id,
           line.product_name, line.item_type, line.origin, line.note, line.item, line.unit_price as offered,
           coalesce(nullif(line.item->>'location_key', ''), 'none') as side,
           coalesce(nullif(line.item->>'created_at', '')::timestamptz, line.declined_at) as added_at,
           line.declined_at as left_at,
           line.item ? 'quantity_before' as lowered,
           -- Bajó de cantidad: sólo cuenta lo que hoy sigue faltando.
           case when line.item ? 'quantity_before'
             then least(line.quantity, (line.item->>'quantity_before')::numeric
                    - coalesce((select now_lines.quantity from now_lines where now_lines.id = line.item_id), 0))
             else line.quantity end as quantity
      from jobs
      join public.mechanic_job_declined_items line on line.job_id = jobs.id and line.tenant_id = p_tenant_id
     where line.restored_at is null
       and line.dismissed_at is null
       and line.origin <> 'cancelled'
       -- Lo que se corrige en un trabajo ya cerrado no es del cliente.
       and line.job_stage is distinct from 'cerrado'
    union all
    select null, line.id, line.job_id, line.job_bike_id, line.bike_id, line.product_id,
           line.product_name, line.item_type, 'cancelled', null, line.item, line.unit_price,
           coalesce(line.location_key, 'none'), line.created_at,
           greatest(line.status_updated_at, line.created_at), false, line.quantity
      from now_lines line
     where line.cancelled
       and line.unit_price > 0
       and not exists (
         select 1 from public.mechanic_job_declined_items mark
          where mark.tenant_id = p_tenant_id
            and mark.job_id = line.job_id
            and mark.item_id = line.id
            and mark.origin = 'cancelled'
            and mark.dismissed_at is not null)
  ), judged as materialized (
    select gone.*, kind.is_service, kind.path, kind.part, sent.sent_at,
           case
             when gone.origin = 'declined' then 'declined'
             when sent.sent_at is not null then 'sent'
             when exists (
               select 1 from public.mechanic_job_approvals approval
                where approval.tenant_id = p_tenant_id
                  and approval.job_id = gone.job_id
                  and approval.undone_at is null
                  and approval.approved_at between gone.added_at and gone.left_at) then 'approved'
             when gone.origin <> 'cancelled' and gone.left_at - gone.added_at >= interval '1 hour' then 'job'
           end as basis
      from gone
      cross join lateral public.job_line_kind_internal(
        p_tenant_id, gone.product_id, gone.item_type, gone.item->>'system_key', gone.product_name) kind
      left join lateral (
        -- El último envío que llevaba esa línea.
        select least(version.last_sent_at, gone.left_at) as sent_at
          from public.mechanic_job_quote_versions version
         where version.tenant_id = p_tenant_id
           and version.job_id = gone.job_id
           and version.last_sent_at >= gone.added_at
           and version.first_sent_at <= gone.left_at
         order by version.version desc
         limit 1
      ) sent on true
  ), pending as materialized (
    select judged.*
      from judged
     where judged.basis is not null
       and judged.quantity > 0
       and (judged.bike_id = any (p_bike_ids) or judged.job_id = p_job_id)
       -- Bajar la cantidad de una limpieza es bajarle el precio, no dejarla para después.
       and (not judged.lowered or (judged.basis in ('sent', 'approved') and judged.part is distinct from 'cleaning'))
       -- Se cambió por otra que hace lo mismo, agregada después.
       and not (judged.declined_id is not null and exists (
         select 1 from now_lines line
          where line.job_id = judged.job_id
            and line.bike_id is not distinct from judged.bike_id
            and case when line.id = judged.item_id then not judged.lowered
                  else line.created_at > coalesce(judged.sent_at, judged.added_at) end
            and public.job_line_same_work_internal(
                  judged.product_id, judged.is_service, judged.path, judged.part, judged.side,
                  line.product_id, line.is_service, line.path, line.part, line.location_key, line.whole)))
       -- Se hizo en otro trabajo de la misma bici.
       and not exists (
         select 1 from now_lines line
          where line.job_id <> judged.job_id
            and not line.cancelled
            and line.bike_id = judged.bike_id
            and line.created_at > judged.added_at
            and public.job_line_same_work_internal(
                  judged.product_id, judged.is_service, judged.path, judged.part, judged.side,
                  line.product_id, line.is_service, line.path, line.part, line.location_key, line.whole))
  )
  select pending.declined_id, pending.item_id, pending.job_id, jobs.job_number, pending.bike_id,
         pending.job_id is not distinct from p_job_id,
         pending.basis, btrim(regexp_replace(pending.product_name, '\s+', ' ', 'g')),
         public.job_line_short_name_internal(pending.is_service, pending.path, pending.product_name),
         public.job_line_customer_detail_internal(pending.item_type, pending.side, pending.item->'service_configuration_data', true),
         pending.item_type, pending.product_id, pending.quantity,
         price.today, pending.offered, round(price.today * pending.quantity),
         pending.part,
         public.job_line_sheet_reason_internal(pending.part, pending.path, pending.is_service, pending.side, sheet.data),
         pending.note, pending.left_at, pending.item
    from pending
    join jobs on jobs.id = pending.job_id
    left join public.products product on product.id = pending.product_id and product.tenant_id = p_tenant_id
    -- Un repuesto cuesta lo que dice hoy la lista. Un servicio, lo que se ofreció para esa
    -- bici si fue más: se cobró por cómo venía.
    cross join lateral (
      select case
        when not coalesce(product.is_active and product.price > 0, false) then pending.offered
        when pending.is_service then greatest(product.price, pending.offered)
        else product.price end as today
    ) price
    left join lateral (
      select job_bike.diagnosis_sheet_data as data
        from public.mechanic_job_bikes job_bike
       where job_bike.tenant_id = p_tenant_id
         and job_bike.job_id = pending.job_id
         and (job_bike.id = pending.job_bike_id or (pending.job_bike_id is null and job_bike.bike_id = pending.bike_id))
       limit 1
    ) sheet on true
   -- Si lo mismo quedó pendiente dos veces, vale la última.
   where not exists (
     select 1 from pending newer
      where newer.job_id <> pending.job_id
        and newer.bike_id = pending.bike_id
        and newer.left_at > pending.left_at
        and public.job_line_same_work_internal(
              pending.product_id, pending.is_service, pending.path, pending.part, pending.side,
              newer.product_id, newer.is_service, newer.path, newer.part, newer.side, false))
   order by pending.job_id is not distinct from p_job_id desc, pending.left_at desc,
            round(price.today * pending.quantity) desc, pending.product_name
$$;

create or replace function public.agent_today_pending_internal(p_tenant_id uuid, p_job_ids uuid[])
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
                   'total', named.total, 'reason', named.reason, 'told', named.told)) order by named.reason is null, named.total desc, named.name)) as data
          from named group by named.job_id
      ) per_job), '{}'::jsonb);
exception when others then
  raise warning 'agent_today_pending_internal: %', sqlerrm;
  return '{}'::jsonb;
end;
$$;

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
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then (
      select 'quedó sin hacer: ' || string_agg(l.line->>'name' || coalesce(' (' || (l.line->>'reason') || ')', ''), ', ' order by l.n) filter (where l.n <= 4)
             || case when count(*) > 4 then ' y ' || (count(*) - 4) || ' más' else '' end
             || ', costaría ' || public.agent_money_internal((p_data#>>'{pending,total}')::numeric)
             || case when bool_or((l.line->>'told')::boolean) then '' else ', no se le ofreció' end
        from jsonb_array_elements(case when jsonb_typeof(p_data#>'{pending,lines}') = 'array' then p_data#>'{pending,lines}' else '[]'::jsonb end)
             with ordinality l(line, n)) end,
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

CREATE OR REPLACE FUNCTION public.agent_today_work_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), active as (
    select a.job_id, a.job_number, a.intake_kind, a.deadline
      from public.workshop_active_jobs_internal_v1(p_tenant_id) a
  ), plans as (
    select p.job_id, p.plan
      from public.mechanic_job_step_plans_internal(
             p_tenant_id, coalesce((select array_agg(job_id) from active), '{}'::uuid[])) p
  ), chats as materialized (
    select * from public.agent_today_chats_internal(p_tenant_id, p_now)
  ), asks as materialized (
    -- Lo que Claude leyó en un chat y todavía nadie resolvió.
    select action.id, action.kind, action.job_id, action.conversation_id, action.payload, action.quote, action.created_at,
           jsonb_typeof(coalesce(nullif(action.payload->'lineas', '[]'::jsonb), nullif(action.payload->'cambios', '[]'::jsonb)))
             is not distinct from 'array' as has_lines,
           -- En qué paso está el trabajo según el chat. El sí escrito a un
           -- presupuesto también es un paso.
           case when action.kind = 'quote_approval' then 'approve' else action.payload->>'paso' end as step,
           public.chat_review_task_closes_with_internal(action.payload) as closes_with,
           public.chat_review_is_complaint_internal(action.payload, action.quote) as complaint,
           told.at as told_at, told.item as told,
           public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote) as messages
      from public.chat_review_actions action
      left join lateral (
        select m.created_at as at, jsonb_strip_nulls(jsonb_build_object('at', m.created_at, 'from_customer', m.message_direction = 'inbound',
                 'by', case when m.message_direction = 'outbound'
                   then nullif(split_part(btrim(coalesce(public.erp_actor_display_name(m.sender_id, m.tenant_id), '')), ' ', 1), '') end)) as item
          from public.messages m
         where m.tenant_id = p_tenant_id
           and m.id = public.chat_review_quoted_message_internal(p_tenant_id, action.evidence_message_ids, action.quote)) told on true
     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized (
    -- Pasada su hora deja de mandar en la lista: si la bici sigue aquí, vuelve
    -- a su lugar y dice que quedó de venir.
    select visit.*, (visit.expected_from at time zone zone.z)::date = (p_now at time zone zone.z)::date
             and visit.expected_to > p_now - interval '1 hour' as today,
           jsonb_strip_nulls(jsonb_build_object('id', visit.id, 'from', visit.expected_from, 'to', visit.expected_to,
             'purpose', visit.purpose, 'said', visit.said, 'said_at', visit.said_at)) as item
      from public.customer_visits visit cross join zone
     where visit.tenant_id = p_tenant_id and visit.replaced_at is null
       and (visit.expected_to at time zone zone.z)::date >= (p_now at time zone zone.z)::date
       and visit.expected_from < p_now + interval '8 days'
  ), jobs as materialized (
    select active.job_id, active.job_number, active.intake_kind, active.deadline,
           plans.plan->>'stage' as stage, plans.plan->>'status_code' as status_code,
           -- Como se llama en la tabla de este taller.
           (select status.name from public.job_statuses status
             where status.id = job.status_id and status.tenant_id = p_tenant_id) as status_name,
           plans.plan#>>'{steps,0,code}' as step,
           coalesce((plans.plan->>'balance')::numeric, 0) as balance,
           coalesce((plans.plan->>'total')::numeric, 0) as total,
           customer.id as customer_id, customer.name as customer_name,
           nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '') as bike,
           chat.conversation_id, chat.last_at as chat_at, chat.last_text, chat.last_from_customer, chat.channel,
           chat.answered_sequence, chat.asked_at, chat.asked_text, coalesce(chat.waits_answer, false) as waits_answer,
           coalesce(chat.promised, false) as promised, job.status_updated_at,
           (plans.plan#>>'{facts,finished_at}')::timestamptz as finished_at,
           (plans.plan#>>'{facts,received_at}')::timestamptz as received_at,
           (plans.plan#>>'{facts,queued_at}')::timestamptz as queued_at,
           (plans.plan->>'quote_sent_at')::timestamptz as quote_sent_at,
           lines.id as lines_id, lines.created_at as lines_at,
           public.agent_today_ask_internal(lines.id, lines.payload, lines.quote, lines.created_at, lines.messages)
             || jsonb_strip_nulls(jsonb_build_object('total_after', case when lines.id is not null then (
                  select coalesce((plans.plan->>'total')::numeric, 0) + public.chat_review_lines_delta_internal(lines.payload)
                    from public.mechanic_job_items item
                   where item.tenant_id = p_tenant_id and item.job_id = active.job_id
                  having abs(coalesce(sum(item.quantity * item.unit_price), 0) - coalesce((plans.plan->>'total')::numeric, 0)) < 1) end)) as lines_item,
           public.agent_today_ask_internal(reply.id, reply.payload, reply.quote, reply.created_at, reply.messages) as reply_item,
           public.agent_today_ask_internal(quoting.id, quoting.payload, quoting.quote, quoting.created_at, quoting.messages) as quoting_item,
           said.id as said_id, said.step as said_step, said.told_at as said_at,
           public.agent_today_ask_internal(said.id, said.payload, said.quote, said.created_at, said.messages) as said_ask,
           case when said.id is not null then coalesce(said.told, '{}'::jsonb)
             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id) end as said_item,
           visit.id as visit_id, visit.expected_from as visit_from, coalesce(visit.today, false) as visit_today,
           visit.item as visit_item
      from active
      join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
      join plans on plans.job_id = active.job_id
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join lateral (
        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.has_lines order by a.created_at desc limit 1) lines on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and (a.closes_with = 'reply' or a.complaint) order by a.created_at desc limit 1) reply on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and a.closes_with = 'quote' order by a.created_at desc limit 1) quoting on true
      left join lateral (
        -- El chat va más adelante que la tabla, y nadie movió el trabajo desde
        -- que Claude lo leyó.
        select a.* from asks a where a.job_id = active.job_id and a.step is not null
           and public.chat_review_step_pending_internal(job, a.step)
           and coalesce(job.status_updated_at, job.created_at) <= a.created_at
         order by a.created_at desc limit 1) said on true
      left join lateral (
        -- Quien viene a dejar otra bici no viene por este trabajo.
        select v.id, v.expected_from, v.today, v.item from visits v
         where v.job_id = active.job_id
            or (v.job_id is null and v.customer_id = job.customer_id and v.purpose <> 'dropoff')
         order by v.expected_from limit 1) visit on true
  ), picked as materialized (
    select jobs.job_id, pick.place, pick.kind, pick.grp, pick.rank, pick.sort_at
      from jobs
      cross join lateral (
        select v.place, v.kind, v.grp, v.rank, v.sort_at
          from (values
            -- Lo acordado en el chat con líneas que el trabajo no tiene, o con
            -- otro precio.
            (1, 'job_lines', 'first', 10, jobs.lines_at, jobs.lines_id is not null),
            (2, 'job_reply', 'first', case when jobs.promised then 8 else 20 end, jobs.asked_at, jobs.waits_answer),
            -- El taller ya lo dijo en el chat y falta en la tabla. Va con el tipo
            -- de siempre para las versiones que no conocen `said`.
            (3, case jobs.stage when 'taller' then 'job_workshop' when 'recepcion' then 'job_diagnose' when 'para_retirar' then 'job_pickup'
                  else case when jobs.visit_today then 'visit' else 'ask' end end,
                case when jobs.visit_today then 'pickup' else 'first' end, case when jobs.visit_today then 4 else 12 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.said_at),
                jobs.said_step in ('finish', 'decline', 'deliver', 'approve')),
            (4, 'job_quote', 'first', 30, jobs.received_at,
                jobs.step in ('send_quote', 'resend_quote')
                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null))),
            -- Terminada, y quedó de venir o se conversó hace poco.
            (5, 'job_pickup', 'pickup', case when jobs.visit_today then 5 when jobs.visit_id is null then 10 else 30 end,
                jobs.visit_from,
                jobs.stage = 'para_retirar'
                and (jobs.visit_id is not null or jobs.chat_at > p_now - interval '72 hours')),
            -- Primero la que vienen a buscar hoy, después la prometida, después
            -- la que ya está en curso.
            (6, 'job_workshop', 'workshop', case when jobs.visit_today then 2
                                                 when jobs.deadline < p_now + interval '1 day' then 5
                                                 when jobs.status_code = 'EN_CURSO' then 10 else 20 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.deadline, jobs.queued_at, jobs.received_at),
                jobs.stage = 'taller' and jobs.status_code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS')),
            (7, 'job_diagnose', 'workshop', case when jobs.visit_today then 3 else 60 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.received_at),
                jobs.stage = 'recepcion' and coalesce(jobs.intake_kind, '') in ('bike', 'component')
                and jobs.quote_sent_at is null),
            -- Viene hoy por un trabajo que ninguna regla de arriba muestra.
            (8, 'visit', 'pickup', 5, jobs.visit_from, jobs.visit_today),
            (9, 'job_unclaimed', 'calm', 20, jobs.finished_at, jobs.stage = 'para_retirar'),
            (10, 'job_paused', 'calm', 30, jobs.status_updated_at,
                jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'),
            (11, 'job_no_answer', 'calm', 40, jobs.quote_sent_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at < p_now - interval '4 days'
                and coalesce(jobs.chat_at, jobs.quote_sent_at) < p_now - interval '3 days'),
            (12, 'job_open_quote', 'calm', 50, jobs.received_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at is null
                and jobs.received_at < p_now - interval '10 days')
          ) v(place, kind, grp, rank, sort_at, applies)
         where v.applies
         order by v.place
         limit 1) pick
  )
  select case
           -- Desde que contestó una persona: más mensajes del cliente son la
           -- misma cosa por hacer.
           when picked.place = 2 then 'job:' || jobs.job_id || ':reply:' || jobs.answered_sequence
           when picked.place = 1 then 'ask:' || jobs.lines_id
           when picked.place = 3 then 'ask:' || jobs.said_id
           when picked.place = 8 then 'visit:' || jobs.visit_id
           else 'job:' || jobs.job_id || ':' || picked.kind end,
         picked.kind, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,
         -- Una marca vale hasta que haya algo nuevo: otro mensaje, otro estado.
         case when picked.place = 2 then jobs.asked_at when picked.place in (1, 3) then null
              when picked.place = 8 then (jobs.visit_item->>'said_at')::timestamptz else jobs.status_updated_at end,
         jsonb_strip_nulls(jsonb_build_object(
           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike,
             'stage', jobs.stage, 'status', jobs.status_code, 'status_name', jobs.status_name, 'step', jobs.step, 'total', jobs.total,
             'balance', jobs.balance, 'deadline', jobs.deadline, 'since', case picked.kind
               when 'job_pickup' then jobs.finished_at when 'job_unclaimed' then coalesce(jobs.finished_at, jobs.status_updated_at)
               when 'job_paused' then jobs.status_updated_at when 'job_no_answer' then jobs.quote_sent_at
               when 'job_workshop' then coalesce(jobs.queued_at, jobs.status_updated_at) else jobs.received_at end),
           'customer', case when jobs.customer_id is not null
             then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
           'conversation_id', jobs.conversation_id,
           'visit', jobs.visit_item,
           'said', jobs.said_item,
           'chat', case
             when picked.place = 2 then jsonb_build_object('text', left(jobs.asked_text, 240), 'at', jobs.asked_at,
               'from_customer', true, 'channel', jobs.channel, 'promised', nullif(jobs.promised, false))
             when jobs.chat_at > p_now - interval '10 days' then jsonb_build_object('text', left(jobs.last_text, 240),
               'at', jobs.chat_at, 'from_customer', jobs.last_from_customer, 'channel', jobs.channel) end,
           'ask', case picked.place when 1 then jobs.lines_item when 2 then jobs.reply_item when 3 then jobs.said_ask
                                    when 4 then coalesce(jobs.quoting_item, jobs.reply_item) end))
    from picked join jobs using (job_id)

  union all
  -- Quien escribió sin tener un trabajo activo. Si Claude ya leyó qué pide, va
  -- con ese título.
  select 'chat:' || c.conversation_id || ':' || c.answered_sequence, 'chat_reply', 'first', 'shop',
         case when c.promised then 8 else 25 end::numeric, c.asked_at, c.asked_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', c.customer_id,
             'name', coalesce((select customer.name from public.customers customer
                                where customer.id = c.customer_id and customer.tenant_id = p_tenant_id), c.contact_name)),
           'conversation_id', c.conversation_id,
           'ask', (select public.agent_today_ask_internal(a.id, a.payload, a.quote, a.created_at, a.messages) from asks a
                    where a.conversation_id = c.conversation_id and a.kind = 'task' and (a.closes_with = 'reply' or a.complaint)
                    order by a.created_at desc limit 1),
           'chat', jsonb_build_object('text', left(c.asked_text, 240), 'at', c.asked_at, 'from_customer', true,
             'channel', c.channel, 'promised', nullif(c.promised, false))))
    from chats c
   where c.waits_answer
     and not exists (select 1 from jobs where jobs.conversation_id = c.conversation_id)

  union all
  -- Quien quedó de venir hoy y no es por un trabajo que ya está en la lista.
  select 'visit:' || v.id, 'visit', 'pickup', 'shop', 5::numeric, v.expected_from, v.said_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', v.customer_id, 'name', coalesce(customer.name, c.contact_name)),
           'conversation_id', v.conversation_id, 'visit', v.item))
    from visits v
    left join public.customers customer on customer.id = v.customer_id and customer.tenant_id = p_tenant_id
    left join chats c on c.conversation_id = v.conversation_id
   where v.today
     and not exists (select 1 from jobs where jobs.visit_id = v.id or jobs.job_id = v.job_id
                       or (v.purpose <> 'dropoff' and jobs.customer_id = v.customer_id))
     -- Ya vino: su trabajo se abrió o se cerró después de que lo dijo, también
     -- si se llevó la bici sin arreglarla.
     and not exists (
       select 1 from public.mechanic_jobs job
        where job.tenant_id = p_tenant_id and job.customer_id = v.customer_id and job.deleted_at is null
          and greatest(job.created_at, job.delivered_at,
                case when not exists (select 1 from active where active.job_id = job.id) then job.status_updated_at end) > v.said_at)

  union all
  -- Lo que Claude leyó y no es lo que ya dice la fila de su trabajo o de su chat.
  -- Un reclamo no espera a que haya calma.
  select 'ask:' || asks.id, 'ask', case when asks.complaint then 'first' else 'calm' end, 'shop',
         case when asks.complaint then 9 else 10 end::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asks.conversation_id,
           'job', (select jsonb_build_object('id', job.id, 'number', job.job_number,
                     'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''))
                     from public.mechanic_jobs job
                     left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
                    where job.id = asks.job_id and job.tenant_id = p_tenant_id),
           'customer', coalesce(
             case when jobs.customer_id is not null then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
             (select jsonb_build_object('id', c.customer_id, 'name', coalesce(customer.name, c.contact_name))
                from chats c
                left join public.customers customer on customer.id = c.customer_id and customer.tenant_id = p_tenant_id
               where c.conversation_id = asks.conversation_id limit 1)),
           'ask', public.agent_today_ask_internal(asks.id, asks.payload, asks.quote, asks.created_at, asks.messages)))
    from asks
    left join jobs on jobs.job_id = asks.job_id
    left join picked on picked.job_id = asks.job_id
   where asks.kind = 'task'
     and not ((asks.closes_with = 'reply' or asks.complaint)
              and exists (select 1 from chats c where c.conversation_id = asks.conversation_id and c.waits_answer)
              and (jobs.job_id is null or picked.place = 2))
     and (jobs.job_id is null
          or (not asks.has_lines and asks.step is null
              -- El presupuesto ya es la fila del trabajo, o lo será.
              and not (asks.closes_with = 'quote' and jobs.step in ('prepare_quote', 'send_quote', 'resend_quote'))
              and not (picked.place = 4 and asks.closes_with = 'reply')))
$function$;

drop function public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid);
drop function public.dismiss_job_diagnosis_gap_v1(uuid, text, text, text, boolean);
drop function public.job_diagnosis_gap_options_v1(text, text, uuid, text);
drop function public.agent_today_missing_internal(uuid, uuid[]);
drop function public.agent_today_undone_text_internal(jsonb);
drop function public.agent_today_asks_text_internal(jsonb);
drop function public.job_gaps_internal(uuid, uuid[], boolean);
drop function public.job_option_fits_internal(text, text, jsonb);
drop function public.job_line_left_for_real_internal(public.mechanic_job_declined_items);
drop function public.job_bike_has_rim_brakes_internal(uuid, uuid, jsonb, jsonb);
drop function public.job_gap_lines_internal(uuid, jsonb, jsonb);
drop function public.job_sheet_gaps_internal(jsonb, boolean, jsonb);
drop function public.job_sheet_asks_internal(jsonb, boolean);

delete from public.mechanic_job_declined_items where origin = 'sheet';
alter table public.mechanic_job_declined_items
  drop constraint mechanic_job_declined_items_origin_check,
  add constraint mechanic_job_declined_items_origin_check
    check (origin in ('declined', 'left', 'cancelled', 'history'));
comment on column public.mechanic_job_declined_items.origin is
  'declined: alguien marcó «No aceptó». left: salió de las líneas. cancelled: descartada en un trabajo cancelado. history: reconstruida del historial.';

notify pgrst, 'reload schema';

commit;
