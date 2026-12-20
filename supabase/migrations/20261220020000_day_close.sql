-- Una jornada se cierra una sola vez. Sin ajuste, el reloj no tiene trabajo.
-- Ver supabase/tests/day_close.sql y supabase/tests/day_close_today.sql.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '90s';

-- Conservar las otras fuentes de Hoy y los demás trabajadores.
do $guard$
declare
  item record;
begin
  for item in select * from (values
    ('public.agent_today_chats_internal(uuid,timestamptz)','95f28b04afc9d991960dbdbdb46256ff','8973e4aa2e28e6da380d2191b8e55a29'),
    ('public.agent_today_list_internal(uuid,uuid,timestamptz)','0228e8ca652bb3cefd718263940c9fb3','d5bb10ce64d0d200c56c6b0c307b09b3'),
    ('public.agent_today_title_internal(text,jsonb)','e436b25702e1fade12b671f1f60bc56c','1ac33b242c84767456244694c1aaa98f'),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)','286a27c0a6e5c2c704be7439be7d31de','f12df810e5b241631e43ef0961ed67af'),
    ('public.agent_today_v1()','e2d254b92d968225524161c1e7bf29ce','0a578f8b03797b3776efb46937603af0'),
    ('public.work_workers_internal()','ee3ca87c83f04e08db9c0a9dbc079436','7f61b6e4d3451fca1fb515cdaa9c92c9'),
    ('public.work_next_due_internal(text,timestamptz)','e363bb55139ed7e6987da7ecf5a3161a','08f2d8dd2a51c49dabefc817c4a060b3'),
    ('public.work_run_internal(text)','3ee49e9e01af67fb38a6bb28ed3f3ac9','40a2fd80383a129dfba36bfef8b4b7bf')
  ) as signatures(signature,before_md5,after_md5) loop
    if not exists (select from pg_proc p where p.oid=to_regprocedure(item.signature)
                   and md5(p.prosrc) in (item.before_md5,item.after_md5)) then
      raise exception 'Cambió %. Revisar el cierre antes de continuar.',item.signature;
    end if;
  end loop;
end
$guard$;

create table if not exists public.day_closes (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  scheduled_at timestamptz not null,
  closed_at timestamptz not null check (closed_at >= scheduled_at),
  reason text not null check (reason in ('last_out','limit')),
  summary jsonb not null check (jsonb_typeof(summary) = 'object'),
  notice_id uuid references public.erp_notifications(id) on delete set null,
  unique (tenant_id, day)
);
alter table public.day_closes enable row level security;
-- Sólo el trabajador escribe. Leer por day_close_v1 evita tomar la foto
-- antigua por las cifras actuales, también al investigar desde el asistente.
revoke all on public.day_closes from public, anon, authenticated, service_role;
comment on table public.day_closes is
  'Cierre del taller, pendientes de ese momento y aviso único. Para consultar usar day_close_v1.';

create or replace function public.day_close_mode_internal(p_tenant_id uuid)
returns text language sql stable security invoker set search_path = pg_catalog, public
as $$
  select coalesce((select s.value from public.company_settings s
    where s.tenant_id = p_tenant_id and s.key = 'day_close_mode'
      and s.value in ('on','shadow')), 'off')
$$;

-- El turno partido termina en el último cierre. Una semana más por cada
-- excepción futura alcanza incluso si el taller sólo abre un día por semana.
create or replace function public.day_close_schedule_internal(p_tenant_id uuid, p_day date)
returns table(closes_at timestamptz, next_day date, next_opens_at timestamptz)
language sql stable security invoker set search_path = pg_catalog, public
as $$
  select max(o.closes_at) filter (where o.open_day = p_day),
         min(o.open_day) filter (where o.open_day > p_day),
         min(o.opens_at) filter (where o.open_day > p_day)
    from public.workshop_open_periods_internal(p_tenant_id,p_day,
      p_day + 7 * (1 + (select count(*)::int from public.workshop_calendar_days c
                         where c.tenant_id=p_tenant_id and c.closed and c.day>p_day))) o
$$;

-- Los límites de los días se convierten por separado para los cambios de
-- hora. Igual que refresh_week_review_internal, también para pagos tardíos.
create or replace function public.day_close_figures_internal(p_tenant_id uuid, p_day date)
returns jsonb language plpgsql stable security invoker set search_path = pg_catalog, public
as $$
declare
  zone_name text := public.workshop_time_zone_internal(p_tenant_id);
  t0 timestamptz := p_day::timestamp at time zone zone_name;
  t1 timestamptz := (p_day+1)::timestamp at time zone zone_name;
  result jsonb;
begin
  with prior as (
    -- Ocho días abiertos, incluidos los de cero cobros. Un solo voto por día.
    select distinct o.open_day
      from public.workshop_open_periods_internal(p_tenant_id,
         p_day-7*(8+(select count(*)::int from public.workshop_calendar_days c
                      where c.tenant_id=p_tenant_id and c.closed and c.day<p_day
                        and (p_day-c.day)%7=0)), p_day-1) o
     where (p_day-o.open_day)%7=0
     order by o.open_day desc limit 8
  ), days as (
    select open_day from prior union all select p_day
  ), paid as (
    select d.open_day, count(p.id) as payments, coalesce(sum(p.amount),0) as amount
      from days d left join public.sales_payments p on p.tenant_id=p_tenant_id and p.deleted_at is null
       and p.date >= (d.open_day::timestamp at time zone zone_name)
       and p.date < ((d.open_day+1)::timestamp at time zone zone_name)
     group by d.open_day
  ), jobs as (
    select count(*) filter (where m.received_at>=t0 and m.received_at<t1) as received,
           count(*) filter (where m.ready_at>=t0 and m.ready_at<t1) as finished,
           count(*) filter (where m.delivered_at>=t0 and m.delivered_at<t1) as delivered
      from public.mechanic_job_milestones_internal_v1(p_tenant_id) m
     where not m.is_test_fixture
  )
  select jsonb_build_object(
    'collected', p.amount, 'payments', p.payments,
    'normal', (select percentile_cont(0.5) within group (order by h.amount)
                 from paid h where h.open_day<p_day),
    'received', j.received, 'finished', j.finished, 'delivered', j.delivered)
    into result from paid p cross join jobs j where p.open_day=p_day;
  return result;
end
$$;

create or replace function public.day_close_cash_internal(
  p_tenant_id uuid, p_scheduled timestamptz, p_now timestamptz)
returns jsonb language sql stable security invoker set search_path = pg_catalog, public
as $$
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
$$;

-- Función de lectura ofrecida por el catálogo del asistente. No recibe taller.
create or replace function public.day_close_v1(p_day date default null)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp
as $$
declare
  shop uuid := public.user_tenant_id();
  saved public.day_closes%rowtype;
begin
  if shop is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(shop) then
    raise exception 'day_close_forbidden' using errcode='42501';
  end if;
  select d.* into saved from public.day_closes d
   where d.tenant_id=shop and (p_day is null or d.day=p_day)
   order by d.day desc limit 1;
  if not found then return null; end if;
  return saved.summary || public.day_close_figures_internal(shop,saved.day)
    || jsonb_build_object('id',saved.id,'day',saved.day,'scheduled_at',saved.scheduled_at,
                          'closed_at',saved.closed_at,'reason',saved.reason);
end
$$;
revoke all on function public.day_close_v1(date) from public, anon, service_role;
grant execute on function public.day_close_v1(date) to authenticated;
comment on function public.day_close_v1(date) is
  'Cierre del día del taller (fecha local, por defecto el último). Cobrado, pagos y trabajos actualizados. Caja, clientes sin respuesta, postergados y pendientes al cerrar, y próxima apertura. Devuelve null si no se cerró ese día.';

-- Hoy: una entrega fallida no satisface una pregunta. Una confirmación
-- de entrega o lectura tampoco se pierde por un rechazo tardío.
create or replace function public.agent_today_message_failed_internal(p_status text, p_meta jsonb)
returns boolean language sql immutable set search_path = pg_catalog
as $function$
  select array[p_status, p_meta->>'whatsapp_status', p_meta->>'meta_status', p_meta->>'external_status'] && array['failed']
     and not (array[p_status, p_meta->>'whatsapp_status', p_meta->>'meta_status', p_meta->>'external_status']
               && array['delivered', 'read'])
$function$;
revoke all on function public.agent_today_message_failed_internal(text,jsonb)
  from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.agent_today_chats_internal(p_tenant_id uuid, p_now timestamp with time zone)
 RETURNS TABLE(conversation_id uuid, channel text, customer_id uuid, contact_name text, last_at timestamp with time zone, last_text text, last_from_customer boolean, answered_sequence bigint, asked_at timestamp with time zone, asked_text text, waits_answer boolean, promised boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select conv.id, conv.channel, wa.customer_id, coalesce(wa.contact_name, meta.contact_name, meta.username),
         last.created_at, last.content, coalesce(last.message_direction = 'inbound', false),
         coalesce(person.message_sequence, 0), asked.created_at, asked.content,
         asked.message_sequence is not null
           and (conv.resolved_at is null or conv.resolved_at < asked.created_at)
           and (coalesce(night.promised, false)
                -- La revisión puede haber dado por buena una respuesta antes
                -- del rechazo de Meta. Una respuesta que rebotó no resuelve
                -- la pregunta, tampoco si fue la de fuera de horario.
                or (not coalesce(night.answered, false) and (coalesce(night.failed, false) or exists (
                  select 1 from public.messages sent
                   where sent.tenant_id = p_tenant_id and sent.conversation_id = conv.id
                     and sent.message_direction = 'outbound' and coalesce(sent.type, 'text') <> 'system'
                     and sent.message_sequence > asked.message_sequence
                     and public.chat_message_class_internal(sent.metadata) = 'chat'
                     and public.agent_today_message_failed_internal(sent.external_status, sent.metadata))))
                or exists (select 1 from public.chat_review_actions action
                            where action.tenant_id = p_tenant_id and action.conversation_id = conv.id
                              and action.state = 'proposed' and action.created_at > p_now - interval '21 days'
                              -- Algo que contestarle, o un reclamo. «Avisar si llega la
                              -- pieza» es un pendiente, no un mensaje sin responder.
                              and (public.chat_review_task_closes_with_internal(action.payload) = 'reply'
                                   or public.chat_review_is_complaint_internal(action.payload, action.quote)))
                -- Claude ya leyó ese mensaje y no dejó nada pendiente: no hay
                -- qué contestar.
                or not (coalesce(night.answered, false)
                        or exists (select 1 from public.chat_reviews review
                                    where review.tenant_id = p_tenant_id and review.conversation_id = conv.id
                                      and review.state = 'done' and review.to_sequence >= asked.message_sequence))),
         coalesce(night.promised, false)
    from public.conversations conv
    left join lateral (
      select b.customer_id, b.contact_name, b.supplier_contact_id
        from public.whatsapp_conversation_bindings b
       where b.conversation_id = conv.id and b.tenant_id = p_tenant_id
       order by b.last_inbound_at desc nulls last
       limit 1) wa on true
    left join lateral (
      select b.contact_name, b.username
        from public.meta_conversation_bindings b
       where b.conversation_id = conv.id and b.tenant_id = p_tenant_id
       limit 1) meta on true
    join lateral (
      select m.created_at, m.content, m.message_direction
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and coalesce(m.type, 'text') <> 'system'
       order by m.message_sequence desc nulls last
       limit 1) last on true
    left join lateral (
      select m.message_sequence
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and m.message_direction = 'outbound'
         and coalesce(m.type, 'text') <> 'system' and public.chat_message_class_internal(m.metadata) = 'chat'
         and not public.agent_today_message_failed_internal(m.external_status, m.metadata)
       order by m.message_sequence desc nulls last
       limit 1) person on true
    left join lateral (
      -- Lo último que preguntó desde que le contestó una persona. Un «gracias»
      -- después de la pregunta no la borra.
      select m.message_sequence, m.created_at, m.content
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and m.message_direction = 'inbound'
         and m.message_sequence > coalesce(person.message_sequence, 0) and m.created_at > p_now - interval '6 days'
         and not public.chat_after_hours_is_tap_internal(m.metadata)
         and public.agent_today_is_question_internal(m.content)
       order by m.message_sequence desc nulls last
       limit 1) asked on true
    left join lateral (
      select bool_or(reply.state = 'sent' and reply.kind = 'persona' and not delivery.failed) as promised,
             bool_or((reply.state = 'sent' and reply.kind is distinct from 'persona' and not delivery.failed)
                     or reply.skip_reason = 'nada_que_responder') as answered,
             bool_or(delivery.failed) as failed
        from public.chat_after_hours_replies reply
        left join public.messages outgoing on outgoing.tenant_id = reply.tenant_id
          and outgoing.id = reply.message_id and outgoing.conversation_id = reply.conversation_id
        cross join lateral (select public.agent_today_message_failed_internal(
          outgoing.external_status, outgoing.metadata) as failed) delivery
       where reply.tenant_id = p_tenant_id and reply.conversation_id = conv.id and not reply.replay
         and reply.to_sequence >= asked.message_sequence) night on true
   where conv.tenant_id = p_tenant_id and conv.type = 'support' and conv.counterparty_type = 'customer'
     and conv.status in ('pending', 'active') and wa.supplier_contact_id is null
     and conv.last_message_at > p_now - interval '60 days'
$function$;

-- Un reclamo por conversación. Usa la secuencia del chat para decidir qué
-- ocurrió después (la hora de Meta y la de la bandeja pueden venir cruzadas).
create or replace function public.agent_today_undelivered_internal(
  p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric,
               sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql stable security definer set search_path = pg_catalog, public
as $function$
  with failed as materialized (
    select m.id, m.conversation_id, m.created_at, m.message_sequence, conv.channel,
           m.metadata#>>'{whatsapp_status_payload,errors,0,code}' as code,
           case
             when notice.kind in ('ready','pickup_reminder') then 'ready'
             when notice.kind in ('quote_ready','quote_reminder') then 'quote'
             when notice.id is null and public.chat_message_class_internal(m.metadata) = 'chat' then 'chat'
           end as what, notice.job_id, notice.customer_id
      from public.messages m
      join public.conversations conv on conv.id = m.conversation_id and conv.tenant_id = m.tenant_id
      left join public.workshop_customer_notices notice
        on notice.message_id = m.id and notice.tenant_id = m.tenant_id
     where m.tenant_id = p_tenant_id and m.message_direction = 'outbound' and coalesce(m.type,'text') <> 'system'
       and m.created_at > p_now - interval '10 days' and m.created_at <= p_now
       and public.agent_today_message_failed_internal(m.external_status, m.metadata)
       and conv.type = 'support' and conv.counterparty_type = 'customer' and conv.status in ('pending','active')
       and not exists (
         select 1 from public.messages newer
          where newer.tenant_id = m.tenant_id and newer.conversation_id = m.conversation_id
            and newer.message_sequence > m.message_sequence and newer.created_at <= p_now
            and coalesce(newer.type, 'text') <> 'system'
            and (newer.message_direction = 'inbound' or (newer.message_direction = 'outbound'
              and (array[newer.external_status, newer.metadata->>'whatsapp_status', newer.metadata->>'meta_status']
                   && array['delivered','read']
                   or (conv.channel <> 'whatsapp' and newer.external_status = 'sent')))))
  ), jobs as (
    select * from public.mechanic_job_step_facts_internal(p_tenant_id, array(
      select distinct f.job_id from failed f where f.what in ('ready','quote')))
  ), actionable as (
    select distinct on (f.conversation_id) f.*
      from failed f left join jobs j on j.job_id = f.job_id
     where f.what = 'chat'
        or (f.what = 'ready' and j.stage = 'para_retirar')
        or (f.what = 'quote' and j.stage in ('recepcion','con_cliente')
            and j.approval_id is null and coalesce(j.quotation_status, 'pending') = 'pending')
     order by f.conversation_id, f.message_sequence desc
  )
  select 'not_delivered:' || a.id, 'not_delivered', 'first', 'shop', 7::numeric, a.created_at, a.created_at,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', a.conversation_id,
           'customer', jsonb_build_object('id', c.id, 'name', coalesce(c.name, wa.contact_name, meta.contact_name, meta.username)),
           'job', case when j.id is not null then jsonb_build_object('id', j.id, 'number', j.job_number) end,
           'delivery', jsonb_build_object('at', a.created_at, 'what', a.what,
             'code', case when a.code ~ '^[0-9]{1,9}$' then a.code::int end,
             'phone', case when a.channel = 'whatsapp' then
               coalesce(nullif(wa.external_phone_number,''), nullif(wa.external_wa_id,''), c.phone) end)))
    from actionable a
    left join lateral (
      select b.* from public.whatsapp_conversation_bindings b
       where b.tenant_id = p_tenant_id and b.conversation_id = a.conversation_id
       order by b.last_inbound_at desc nulls last limit 1) wa on true
    left join lateral (
      select b.contact_name, b.username from public.meta_conversation_bindings b
       where b.tenant_id = p_tenant_id and b.conversation_id = a.conversation_id limit 1) meta on true
    left join public.mechanic_jobs j on j.id = a.job_id and j.tenant_id = p_tenant_id
    left join public.customers c on c.id = coalesce(a.customer_id,j.customer_id,wa.customer_id) and c.tenant_id = p_tenant_id
   where wa.supplier_contact_id is null
$function$;
revoke all on function public.agent_today_undelivered_internal(uuid,uuid,timestamptz)
  from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'undelivered', 'orders', 'parts', 'tasks', 'stock', 'prices', 'week', 'apps', 'cash', 'bills', 'month', 'counts'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;

  with rows as (
    select r.item, r.n, r.item#>>'{data,job,id}' as job_id, (r.item->>'rank')::numeric as rank,
           (r.item->>'sort_at')::timestamptz as sort_at,
           array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], r.item->>'grp') as part
      from jsonb_array_elements(v_all) with ordinality r(item, n)
  ), active as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select distinct on (rows.job_id) rows.*
      from rows where rows.job_id is not null and rows.item#>'{data,job}' ? 'stage' order by rows.job_id, rows.n
  ), jobs as (
    -- En su grupo, el trabajo va a la altura de lo que más apura de él.
    select active.n, active.item, active.job_id, active.part,
           coalesce(first.rank, active.rank) as rank, case when first.rank is null then active.sort_at else first.sort_at end as sort_at,
           first.rank is not null as raised
      from active
      left join lateral (
        select task.rank, task.sort_at
          from rows task
         where task.job_id = active.job_id and task.item->>'kind' = 'task' and task.part = active.part and task.rank < active.rank
         order by task.rank, task.sort_at
         limit 1
      ) first on true
  ), steps as (
    select task.n, jobs.n as job_n, task.item,
           jsonb_build_object('grp', jobs.item->'grp', 'rank', case when jobs.sort_at is null then jobs.rank - 0.001 else jobs.rank end,
             'sort_at', jobs.sort_at - interval '1 millisecond') as place
      from rows task
      join jobs on jobs.job_id = task.job_id
     where task.item->>'kind' = 'task' and (jobs.part, jobs.rank) <= (task.part, task.rank)
  ), asks as (
    select ask.n, jobs.n as job_n, ask.item
      from rows ask
      join jobs on jobs.job_id = ask.job_id and jobs.n <> ask.n
     where ask.item->>'kind' = 'ask' and jobs.part <= ask.part
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when up.raised then jsonb_build_object('rank', up.rank, 'sort_at', up.sort_at) else '{}'::jsonb end
           || case when mine.tasks is null and more.asks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data'
                     || jsonb_strip_nulls(jsonb_build_object('tasks', mine.tasks, 'asks', more.asks))) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join jobs up on up.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true
    left join lateral (
      select jsonb_agg(jsonb_build_object('key', a.item->'item_key', 'title', a.item#>'{data,ask,title}') order by a.n) as asks
        from asks a where a.job_n = rows.n) more on true;
  return v_all;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_title_internal(p_kind text, p_data jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select left(coalesce(
    case when p_kind = 'not_delivered' then 'A ' ||
      coalesce(nullif(split_part(btrim(p_data#>>'{customer,name}'), ' ', 1), ''), 'un cliente') || ' no le llegó el aviso' end,
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    case when p_data ? 'part' then concat_ws(' · ', p_data#>>'{part,name}', p_data#>>'{customer,name}') end,
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}',
    'Flete de ' || (p_data#>>'{freight,supplier}'), p_data#>>'{bill,title}', p_data#>>'{month,title}', p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'price_review' then 'Precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'Programa atrasado'
      when 'cash_count' then 'Contar la caja'
      when 'stock_count' then 'Contar ' || coalesce(lower(p_data#>>'{shelf,label}'), 'la bodega')
      when 'freight_pay' then 'Flete por anotar'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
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
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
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
         when p_kind like 'job_%' then public.agent_money_internal(total)
           || coalesce(', quedaría en ' || public.agent_money_internal(case when p_data#>>'{said,step}' = 'adjust_quote' then (p_data#>>'{ask,total_after}')::numeric end)
                       || ' sin ' || (select string_agg(lower(gone->>'name'), ', ') from jsonb_array_elements(p_data#>'{ask,leaves}') gone), '') end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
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

-- Una sola clasificación en la franja de Hoy y en la foto. Al leer Hoy se
-- usan sus filas, con sus marcas y permisos, sin volver a pedir las fuentes.
-- En la foto, p_next_open permite preparar también la siguiente jornada.
create or replace function public.day_close_agenda_internal(
  p_tenant_id uuid, p_day date, p_now timestamptz, p_rows jsonb, p_next_open timestamptz)
returns table(item_key text, kind text, bucket text, since timestamptz, data jsonb, extra boolean)
language sql stable security definer set search_path = pg_catalog, public
as $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), days as materialized (
    select z, (p_next_open at time zone z)::date as next_day from zone
  ), listed as materialized (
    select r.*, (r.data#>>'{visit,from}')::timestamptz as visit_at,
           (r.data#>>'{job,deadline}')::timestamptz as deadline,
           (r.data#>>'{task,due}')::timestamptz as task_due,
           -- La misma fecha que al aceptar la tarea leída en el chat.
           case when r.data#>>'{ask,due}' is not null then
             public.chat_review_local_time_internal((r.data#>>'{ask,due}') || ' 18:00') end as ask_due
      from jsonb_to_recordset(p_rows) r(item_key text, kind text, audience text, sort_at timestamptz,
                                        data jsonb, later_until timestamptz)
     where r.audience = 'shop'
  ), visits as materialized (
    -- Una hora después de la cita, Hoy deja de priorizarla. A la hora de
    -- cerrar siguen importando también las que no tenían un trabajo abierto.
    select v.*, (v.expected_from at time zone d.z)::date as day
      from public.customer_visits v cross join days d
     where v.tenant_id = p_tenant_id and v.replaced_at is null and v.said_at <= p_now
       and (v.expected_from at time zone d.z)::date in (p_day, d.next_day)
       and not exists (
         select 1 from public.mechanic_jobs j
         left join public.job_statuses s on s.tenant_id = j.tenant_id and s.id = j.status_id
          where j.tenant_id = p_tenant_id and j.deleted_at is null
            and (j.id = v.job_id or (v.job_id is null and j.customer_id = v.customer_id))
            and ((v.purpose <> 'dropoff' and j.delivered_at > v.said_at)
                 or (v.purpose <> 'pickup' and v.job_id is null and j.created_at > v.said_at)
                 or (v.purpose <> 'dropoff' and coalesce(s.stage,public.job_status_default_stage(j.status)) = 'cerrado'
                     and j.status_updated_at > v.said_at)))
  ), dated as (
    select l.*, case
      when l.kind in ('chat_reply','job_reply') and l.data ? 'conversation_id'
        then coalesce((l.data#>>'{chat,at}')::timestamptz, l.sort_at)
      when l.kind = 'cash_count' then coalesce((l.data#>>'{cash,last_at}')::timestamptz, p_now)
      when l.kind = 'not_delivered' then l.sort_at
      when (l.task_due at time zone days.z)::date = p_day then l.task_due
      when exists (select 1 from visits v where v.day = p_day and v.id::text = l.data#>>'{visit,id}') then l.visit_at
      when (l.ask_due at time zone days.z)::date <= p_day then l.ask_due
      -- Lo terminado cumplió su plazo. Sin cita, la bicicleta lista
      -- conserva su lugar normal en Hoy.
      when l.data#>>'{job,stage}' in ('recepcion','taller','con_cliente')
        and (l.deadline at time zone days.z)::date <= p_day then l.deadline
    end as moment
    from listed l cross join days
  ), visit_facts as (
    select * from public.mechanic_job_step_facts_internal(p_tenant_id, array(
      select v.job_id from visits v where v.job_id is not null))
  ), absent as materialized (
    -- Hoy da una sola acción a cada trabajo. Un chat pendiente puede
    -- ocupar su lugar, y una pausa reciente aún no tiene tarjeta. Para
    -- el cierre también importa el plazo de esas bicicletas.
    select a.job_id, a.deadline,
           case when (a.deadline at time zone d.z)::date <= p_day then p_day else d.next_day end as day
      from public.workshop_active_jobs_internal_v1(p_tenant_id) a cross join days d
     where ((a.deadline at time zone d.z)::date <= p_day or (a.deadline at time zone d.z)::date = d.next_day)
       and not exists (select 1 from listed l where l.data#>>'{job,id}' = a.job_id::text
                         and l.kind <> 'job_reply' and l.deadline is not null)
       and not exists (select 1 from visits v where v.job_id = a.job_id
                        and v.day = greatest(p_day,(a.deadline at time zone d.z)::date))
  ), plans as (
    select job_id, plan, case plan#>>'{steps,0,code}'
      when 'diagnose' then 'job_diagnose'
      when 'prepare_quote' then 'job_quote'
      when 'send_quote' then 'job_quote'
      when 'resend_quote' then 'job_quote'
      else 'job_workshop' end as kind
      from public.mechanic_job_step_plans_internal(p_tenant_id, array(select a.job_id from absent a))
     where plan->>'stage' in ('recepcion','taller','con_cliente')
  ), extra_visits as (
    -- Un mismo trabajo admite horas alternativas. Manda la fila de Hoy
    -- de ese día y, si falta, la primera hora como en agent_today_work_internal.
    -- Una respuesta, tarea o aviso fallido es una acción aparte. Sin trabajo
    -- cada cita conserva su identidad, aunque comparta fecha o conversación.
    select distinct on (v.day, v.job_id, case when v.job_id is null then v.id end) v.*
      from visits v
     where v.day <> p_day or not exists (
       select 1 from dated l
        where l.kind <> 'job_reply' and l.moment is not null
          and (l.data#>>'{visit,id}' = v.id::text
            or ((left(l.kind,4) = 'job_' or l.kind = 'visit') and l.data#>>'{job,id}' = v.job_id::text)))
     order by v.day, v.job_id, case when v.job_id is null then v.id end, v.expected_from, v.id
  ), additional as (
    select 'visit:' || v.id as item_key, 'visit' as kind, v.day, v.expected_from as moment, v.said_at as fresh_at,
           jsonb_strip_nulls(jsonb_build_object(
             'customer', jsonb_build_object('id', c.id, 'name', c.name),
             'job', case when j.id is not null then jsonb_build_object(
                 'id', j.id, 'number', j.job_number, 'balance', f.balance, 'stage', f.stage) end,
             'conversation_id', v.conversation_id,
             'visit', jsonb_build_object('id', v.id, 'from', v.expected_from, 'to', v.expected_to,
                                         'purpose', v.purpose, 'said_at', v.said_at))) as data
      from extra_visits v
      left join public.mechanic_jobs j on j.tenant_id = p_tenant_id and j.id = v.job_id
      left join visit_facts f on f.job_id = v.job_id
      left join public.customers c on c.tenant_id = p_tenant_id and c.id = coalesce(v.customer_id,j.customer_id)
     where v.job_id is null or f.stage <> 'cerrado'
    union all
    select 'job:' || j.id || ':' || p.kind, p.kind, a.day, a.deadline, j.status_updated_at,
           jsonb_strip_nulls(jsonb_build_object(
             'job', jsonb_build_object('id', j.id, 'number', j.job_number, 'deadline', a.deadline,
               'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''), 'since', j.status_updated_at,
               'stage', p.plan->>'stage', 'status', p.plan->>'status_code', 'status_name', s.name,
               'step', p.plan#>>'{steps,0,code}', 'total', p.plan->'total', 'balance', p.plan->'balance'),
             'conversation_id', (select l.data->'conversation_id' from listed l
                                  where l.kind = 'job_reply' and l.data#>>'{job,id}' = j.id::text limit 1),
             'customer', jsonb_build_object('id', c.id, 'name', c.name)))
      from absent a join plans p on p.job_id = a.job_id
      join public.mechanic_jobs j on j.id = a.job_id and j.tenant_id = p_tenant_id
      left join public.job_statuses s on s.id = j.status_id and s.tenant_id = p_tenant_id
      left join public.customers c on c.id = j.customer_id and c.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = j.bike_id and bike.tenant_id = p_tenant_id
    union all
    -- Una tarea del lunes puede estar a más de 36 horas del último turno.
    -- La foto es compartida. Un actor nulo sólo ve tareas de equipo.
    select 'task:' || t.id, 'task', d.next_day, t.due_date, null::timestamptz,
           jsonb_build_object('task', jsonb_build_object('id', t.id, 'title', t.title))
      from public.smart_tasks t cross join days d
     where d.next_day is not null and t.tenant_id = p_tenant_id and t.status not in ('completed','cancelled')
       and t.due_date >= (d.next_day::timestamp at time zone d.z)
       and t.due_date < ((d.next_day + 1)::timestamp at time zone d.z)
       and public.smart_task_visible_to_internal_v1(t.visibility,t.created_by,t.assigned_to,null)
    union all
    select l.item_key, l.kind, d.next_day,
           case when (l.ask_due at time zone d.z)::date = d.next_day then l.ask_due else l.deadline end,
           null::timestamptz, l.data - 'visit'
      from listed l cross join days d
     where l.kind not in ('job_reply','chat_reply') and d.next_day is not null
       and ((l.ask_due at time zone d.z)::date = d.next_day
         or ((l.deadline at time zone d.z)::date = d.next_day and l.data#>>'{job,stage}' in ('recepcion','taller','con_cliente')))
       and not exists (select 1 from visits v where v.day = d.next_day
                        and (v.job_id::text = l.data#>>'{job,id}' or v.id::text = l.data#>>'{visit,id}'))
  )
  select r.item_key, r.kind,
         case when r.kind in ('chat_reply','job_reply') then
                case when r.later_until > p_now then 'later' else 'waiting' end
              else 'other' end,
         r.moment, r.data, false
    from dated r
   where r.moment is not null
     and (r.kind in ('chat_reply','job_reply') or r.later_until is null or r.later_until <= p_now)
  union all
  select a.item_key, a.kind, case when a.day = p_day then 'other' else 'upcoming' end,
         a.moment, a.data, true
    from additional a
    left join lateral (
      select m.decision, m.until from public.agent_today_marks m
       where m.tenant_id = p_tenant_id and m.item_key = a.item_key and m.decision <> 'acted'
         and m.created_at >= coalesce(a.fresh_at, '-infinity'::timestamptz)
       order by m.created_at desc limit 1) mark on true
   where coalesce(mark.decision,'') not in ('done','dismissed')
     and (mark.until is null or mark.until <= p_now)
$function$;
revoke all on function public.day_close_agenda_internal(uuid,date,timestamptz,jsonb,timestamptz)
  from public, anon, authenticated, service_role;

create or replace function public.agent_today_closing_internal(
  p_tenant_id uuid, p_day date, p_now timestamptz, p_rows jsonb)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public
as $function$
declare
  period record;
  result jsonb;
begin
  if public.day_close_mode_internal(p_tenant_id) <> 'on' then return '{}'::jsonb; end if;
  select * into period from public.day_close_schedule_internal(p_tenant_id, p_day);
  if period.closes_at is null or p_now < period.closes_at - interval '30 minutes'
     or exists (select 1 from public.day_closes c where c.tenant_id = p_tenant_id and c.day = p_day) then
    return '{}'::jsonb;
  end if;

  select jsonb_build_object('closing', jsonb_build_object(
    'closes_at', period.closes_at, 'next_day', period.next_day, 'next_opens_at', period.next_opens_at,
    'waiting_keys', coalesce(jsonb_agg(a.item_key order by a.since, a.item_key)
      filter (where a.bucket = 'waiting'), '[]'::jsonb),
    'other_keys', coalesce(jsonb_agg(a.item_key order by a.kind = 'cash_count', a.since, a.item_key)
      filter (where a.bucket = 'other'), '[]'::jsonb),
    'extras', coalesce(jsonb_agg(jsonb_build_object(
      'key', a.item_key, 'kind', a.kind, 'group', case when a.kind = 'visit' then 'pickup' else 'workshop' end,
      'audience', 'shop') || a.data
      order by a.since, a.item_key) filter (where a.extra), '[]'::jsonb)))
  into result
  from public.day_close_agenda_internal(p_tenant_id, p_day, p_now, p_rows, null) a;
  return result;
end;
$function$;
revoke all on function public.agent_today_closing_internal(uuid,date,timestamptz,jsonb)
  from public, anon, authenticated, service_role;

-- El aviso cuenta conversaciones, no bicicletas. La foto conserva destinos
-- y etiquetas, nunca el texto del chat ni el teléfono de la conversación.
create or replace function public.day_close_pending_internal(
  p_tenant_id uuid, p_day date, p_now timestamptz, p_next_open timestamptz)
returns jsonb language sql stable security definer set search_path = pg_catalog, public
as $function$
  with listed as materialized (
    select public.agent_today_rows_internal(p_tenant_id, null, p_now) as rows
  ), agenda as materialized (
    select a.*, a.data->>'conversation_id' as chat,
           nullif(split_part(btrim(a.data#>>'{customer,name}'), ' ', 1),'') as who
      from listed l cross join lateral
        public.day_close_agenda_internal(p_tenant_id, p_day, p_now, l.rows, p_next_open) a
  ), replies as (
    select distinct on (a.chat) a.* from agenda a
     where a.bucket in ('waiting','later')
     order by a.chat, (a.bucket = 'waiting') desc, a.since, a.item_key
  ), picked as (
    select * from replies
    union all
    select a.* from agenda a
     where a.bucket in ('other','upcoming') and (a.kind <> 'not_delivered'
       or not exists (select 1 from replies r where r.chat = a.chat))
  ), entries as (
    select p.bucket, p.kind, p.since, p.item_key,
           jsonb_strip_nulls(jsonb_build_object(
             'key', p.item_key, 'kind', p.kind, 'since', p.since, 'customer', p.who,
             'since_day', (p.since at time zone (select public.workshop_time_zone_internal(p_tenant_id)))::date,
             'is_visit', coalesce((p.data#>>'{visit,from}')::timestamptz = p.since,false),
             'title', case
               when p.kind = 'cash_count' then 'Caja sin contar'
               when p.kind = 'task' then p.data#>>'{task,title}'
               when p.kind = 'ask' then coalesce(nullif(p.data#>>'{ask,title}',''),'Revisar la conversación')
               when p.kind = 'not_delivered' then public.agent_today_title_internal(p.kind,p.data)
               when p.bucket in ('waiting','later') then coalesce(p.who,'Cliente')
               when (p.data#>>'{visit,from}')::timestamptz = p.since then
                 coalesce(p.who,'Cliente') || case
                   when p.bucket = 'upcoming' and p.data#>>'{visit,purpose}' = 'pickup' then ' viene por su bici'
                   when p.bucket = 'upcoming' and p.data#>>'{visit,purpose}' = 'dropoff' then ' viene a dejar su bici'
                   when p.bucket = 'upcoming' then ' viene al taller'
                   when p.since > p_now then ' quedó de venir'
                   when p.data#>>'{visit,purpose}' = 'pickup' then ' no retiró su bici'
                   else ' no vino al taller' end
               else concat_ws(' ', case p.data#>>'{job,step}'
                   when 'diagnose' then 'Diagnóstico para'
                   when 'prepare_quote' then 'Presupuesto para'
                   when 'send_quote' then 'Enviar presupuesto a'
                   when 'resend_quote' then 'Reenviar presupuesto a'
                   when 'finish' then 'Terminar la bici de'
                   else 'Trabajo de' end, coalesce(p.who,p.data#>>'{job,number}','cliente')) end,
             'job_id', p.data#>>'{job,id}', 'task_id', p.data#>>'{task,id}',
             'conversation_id', p.chat, 'balance', p.data#>'{job,balance}',
             'detail', case when p.kind = 'not_delivered' then
                    case p.data#>>'{delivery,what}' when 'quote' then 'Presupuesto' when 'ready' then 'Bici lista' else 'Mensaje' end
                 when p.bucket = 'upcoming' and p.data#>>'{job,stage}' = 'para_retirar' then 'Lista'
                 else p.data#>>'{job,bike}' end)) as item
    from picked p
  )
  select jsonb_build_object(
    'waiting', coalesce(jsonb_agg(e.item order by e.since,e.item_key) filter (where e.bucket = 'waiting'),'[]'::jsonb),
    'later', coalesce(jsonb_agg(e.item order by e.since,e.item_key) filter (where e.bucket = 'later'),'[]'::jsonb),
    'other', coalesce(jsonb_agg(e.item order by e.kind = 'cash_count', e.since,e.item_key)
                      filter (where e.bucket = 'other'),'[]'::jsonb),
    'upcoming', coalesce(jsonb_agg(e.item order by e.since,e.item_key) filter (where e.bucket = 'upcoming'),'[]'::jsonb),
    'incomplete', exists (select 1 from listed l cross join lateral jsonb_array_elements(l.rows) r(item)
                           where r.item->>'kind' = 'source_down' and r.item#>>'{data,source}' in ('work','cash','tasks','undelivered'))
  ) from entries e
$function$;
revoke all on function public.day_close_pending_internal(uuid,date,timestamptz,timestamptz)
  from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.agent_today_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_day date;
  v_owner uuid;
  v_rows jsonb;
  v_result jsonb;
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  v_day := public.tenant_business_date(v_tenant, v_now);
  v_owner := public.agent_today_owner_internal(v_tenant);

  v_rows := public.agent_today_rows_internal(v_tenant, v_actor, v_now);

  -- Lo que se vio hoy. Dos pantallas que leen a la vez no se esperan: la
  -- segunda sólo lee. Si una fuente falló, nada se da por hecho.
  if pg_try_advisory_xact_lock(hashtextextended('agent_today:' || v_tenant::text, 0)) then
    insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot)
    select v_tenant, v_day, n.item_key, n.kind, n.audience,
           jsonb_strip_nulls(jsonb_build_object('group', n.grp, 'title', public.agent_today_title_internal(n.kind, n.data),
             'job_id', n.data#>>'{job,id}', 'job_number', n.data#>>'{job,number}',
             'said', n.data#>>'{said,step}',
             'asked_at', case when n.kind in ('chat_reply', 'job_reply') then n.data#>>'{chat,at}' end))
      from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, data jsonb)
     where n.grp <> 'coming' and n.kind not in ('source_down', 'questions')
       and not exists (select 1 from public.agent_today_items i
                        where i.tenant_id = v_tenant and i.day = v_day and i.item_key = n.item_key and i.gone_at is null)
    on conflict (tenant_id, day, item_key) do update set gone_at = null, outcome = null;

    if not exists (select 1 from jsonb_to_recordset(v_rows) n(kind text) where n.kind = 'source_down') then
      update public.agent_today_items i
         set gone_at = v_now,
             outcome = case
               when exists (select 1 from public.agent_today_marks m
                             where m.tenant_id = v_tenant and m.item_key = i.item_key and m.decision = 'dismissed'
                               and m.created_at >= i.first_seen_at) then 'dismissed'
               -- Dejó de ser de hoy sin que nadie lo hiciera.
               when i.kind = 'visit' and i.snapshot->>'said' is null then 'moved'
               when (i.snapshot->>'asked_at')::timestamptz < v_now - interval '6 days' then 'moved'
               when i.kind in ('job_pickup', 'job_workshop', 'job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')
                    and exists (select 1 from jsonb_to_recordset(v_rows) n(kind text, data jsonb)
                                 where n.data#>>'{job,id}' = i.snapshot->>'job_id'
                                   and n.kind in ('job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')) then 'moved'
               else 'done' end
       where i.tenant_id = v_tenant and i.day = v_day and i.gone_at is null
         and not exists (select 1 from jsonb_to_recordset(v_rows) n(item_key text) where n.item_key = i.item_key)
         -- Una tarea depende de quién mira: no se da por hecha porque otra
         -- persona no la vea.
         and (i.kind not in ('task', 'tasks_old')
              or exists (select 1 from public.agent_today_marks m
                          where m.tenant_id = v_tenant and m.item_key = i.item_key and m.decision in ('done', 'dismissed'))
              or (i.kind = 'task' and not exists (
                    select 1 from public.smart_tasks t
                     where t.tenant_id = v_tenant and 'task:' || t.id = i.item_key and t.status not in ('completed', 'cancelled'))));
    end if;
  end if;

  select jsonb_build_object(
    'day', v_day,
    'now', v_now,
    'is_owner', v_owner is not null and v_owner = v_actor,
    'hours', (select jsonb_build_object('opens_at', p.opens_at, 'closes_at', p.closes_at)
                from public.workshop_open_periods_internal(v_tenant, v_day, v_day) p order by p.opens_at limit 1),
    'rhythm', public.agent_today_rhythm_internal(v_tenant, v_now),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object('key', n.item_key, 'kind', n.kind, 'group', n.grp, 'audience', n.audience)
                       || n.data order by
               case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
               n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key)
        from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, rank numeric,
                                          sort_at timestamptz, data jsonb, later_until timestamptz)
       where (n.later_until is null or n.later_until <= v_now)
         and (n.audience = 'shop' or v_owner is null or v_owner = v_actor)), '[]'::jsonb),
    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
               where n.later_until > v_now and n.audience = 'shop'),
    'done', coalesce((
      with seen as (
        -- Lo que Claude vio hecho y cerró solo, con el dato que lo prueba.
        select case verdict.item_kind when 'task' then 'task:' else 'ask:' end || verdict.item_id as key, verdict.*
          from public.agent_open_verdicts verdict
         where verdict.tenant_id = v_tenant and verdict.reopened_at is null and verdict.applied_at > v_now - interval '36 hours'
           and public.tenant_business_date(v_tenant, verdict.applied_at) = v_day
      )
      select jsonb_agg(d.item order by d.at desc)
        from (select merged.item, merged.at
                from (
                  select jsonb_strip_nulls(jsonb_build_object('key', seen.key, 'kind', case seen.item_kind when 'task' then 'task' else 'ask' end,
                           'title', seen.title, 'group', coalesce(i.snapshot->>'group', 'calm'), 'job_id', i.snapshot->>'job_id',
                           'job_number', i.snapshot->>'job_number', 'at', seen.applied_at, 'proof', seen.proof, 'proof_at', seen.proof_at,
                           'reopen_id', seen.id)) as item, seen.applied_at as at
                    from seen
                    left join public.agent_today_items i on i.tenant_id = v_tenant and i.day = v_day and i.item_key = seen.key
                  union all
                  select jsonb_strip_nulls(jsonb_build_object('key', i.item_key, 'kind', i.kind, 'title', i.snapshot->>'title',
                           'group', i.snapshot->>'group', 'job_id', i.snapshot->>'job_id',
                           'job_number', i.snapshot->>'job_number', 'at', i.gone_at)), i.gone_at
                    from public.agent_today_items i
                   where i.tenant_id = v_tenant and i.day = v_day and i.outcome = 'done' and i.audience = 'shop'
                     and not exists (select 1 from seen where seen.key = i.item_key)) merged
               order by merged.at desc limit 40) d), '[]'::jsonb),
    'claude', coalesce((
      select jsonb_agg(c.item order by c.at desc) from (
        -- Lo que el ERP y Claude hicieron solos desde que cerró el taller ayer.
        select jsonb_strip_nulls(jsonb_build_object('what', 'notice', 'kind', notice.kind, 'at', notice.sent_at,
                 'customer', customer.name, 'job_number', job.job_number, 'job_id', job.id)) as item, notice.sent_at as at
          from public.workshop_customer_notices notice
          join public.mechanic_jobs job on job.id = notice.job_id and job.tenant_id = notice.tenant_id
          left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
         where notice.tenant_id = v_tenant and notice.state = 'sent' and notice.requested_by is null
           and notice.sent_at > v_now - interval '24 hours'
        union all
        select jsonb_strip_nulls(jsonb_build_object('what', 'reply', 'kind', reply.kind, 'at', reply.sent_at,
                 'text', left(reply.reply_text, 240), 'conversation_id', reply.conversation_id,
                 'customer', coalesce((select customer.name from public.whatsapp_conversation_bindings b
                                         join public.customers customer on customer.id = b.customer_id and customer.tenant_id = v_tenant
                                        where b.conversation_id = reply.conversation_id and b.tenant_id = v_tenant limit 1),
                                      (select coalesce(b.contact_name, b.username) from public.meta_conversation_bindings b
                                        where b.conversation_id = reply.conversation_id and b.tenant_id = v_tenant limit 1)))), reply.sent_at
          from public.chat_after_hours_replies reply
         where reply.tenant_id = v_tenant and reply.state = 'sent' and not reply.replay
           and reply.sent_at > v_now - interval '24 hours'
        union all
        select jsonb_strip_nulls(jsonb_build_object('what', 'chat', 'kind', action.kind, 'at', action.applied_at,
                 'title', action.payload->>'tarea_titulo', 'action_id', action.id,
                 'conversation_id', action.conversation_id)), action.applied_at
          from public.chat_review_actions action
         where action.tenant_id = v_tenant and action.state = 'applied' and action.applied_auto
           and action.applied_at > v_now - interval '24 hours'
         limit 40) c), '[]'::jsonb))
    into v_result;
  -- Las claves de cierre son otra lectura de las mismas filas. No se
  -- recortan los items de los clientes anteriores ni se calcula Hoy dos veces.
  return v_result || public.agent_today_closing_internal(v_tenant, v_day, v_now, v_rows);
end;
$function$;

-- La próxima cita del reloj y el trabajador leen exactamente la misma regla.
-- No se hace una foto vacía para recordar que el taller no abrió.
create or replace function public.day_close_plan_internal(p_now timestamptz)
returns table(tenant_id uuid, day date, scheduled_at timestamptz, due_at timestamptz, reason text)
language plpgsql stable security invoker set search_path = pg_catalog, public
as $$
declare
  shop record;
  period record;
  today date;
  t0 timestamptz;
  t1 timestamptz;
  stop_at timestamptz;
  attended boolean;
  inside boolean;
begin
  for shop in
    select t.id, public.workshop_time_zone_internal(t.id) as zone_name
    from public.company_settings s join public.tenants t on t.id=s.tenant_id
    where t.is_active and s.key='day_close_mode' and s.value in ('shadow','on')
  loop
    today := (p_now at time zone shop.zone_name)::date;
    for period in
      select o.open_day, max(o.closes_at) as finish
        from public.workshop_open_periods_internal(shop.id,today-1,
          today+7*(1+(select count(*)::int from public.workshop_calendar_days c
                       where c.tenant_id=shop.id and c.closed and c.day>today))) o
       where not exists (select from public.day_closes d where d.tenant_id=shop.id and d.day=o.open_day)
       group by o.open_day
       order by o.open_day
    loop
      -- También cuando la última hora de espera atraviesa medianoche.
      stop_at := period.finish + interval '1 hour';
      if period.open_day < today and stop_at < (today::timestamp at time zone shop.zone_name) then
        continue;
      end if;
      tenant_id := shop.id;
      day := period.open_day;
      scheduled_at := period.finish;
      due_at := period.finish;
      reason := 'last_out';
      if p_now < period.finish then
        return next;
        exit; -- basta el primer día futuro
      end if;

      t0 := day::timestamp at time zone shop.zone_name;
      t1 := (day+1)::timestamp at time zone shop.zone_name;
      select count(*)>0, coalesce(bool_or(a.check_out is null or a.check_out>least(p_now,stop_at)),false)
        into attended, inside from public.attendances a
       where a.tenant_id=shop.id and a.check_in>=t0 and a.check_in<t1 and a.check_in<=p_now
         and a.status is distinct from 'rejected';
      if inside then
        due_at := stop_at;
        reason := 'limit';
      elsif not attended and not exists (
        select from public.sales_payments p where p.tenant_id=shop.id
          and p.deleted_at is null and p.date>=t0 and p.date<t1
      ) then
        -- Sin marcas ni pagos se requiere una entrega. Las pruebas y los
        -- pasos deshechos los descarta el mismo dueño de los hitos semanales.
        if not exists (
          select from public.mechanic_job_milestones_internal_v1(shop.id) m
           where not m.is_test_fixture and m.delivered_at>=t0 and m.delivered_at<t1
        ) then continue; end if;
      end if;
      return next;
    end loop;
  end loop;
end
$$;

create or replace function public.day_close_next_due_internal(p_now timestamptz)
returns timestamptz language sql stable security invoker set search_path = pg_catalog, public
as $$
  select min(p.due_at) from public.day_close_plan_internal(p_now) p
$$;

create or replace function public.day_close_notice_internal(p_day date, p_summary jsonb)
returns table(title text, body text)
language plpgsql immutable security invoker set search_path = pg_catalog, public
as $$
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
$$;

create or replace function public.day_close_run_internal(p_now timestamptz)
returns jsonb language plpgsql volatile security invoker set search_path = pg_catalog, public
as $$
declare
  p record;
  hours record;
  photo jsonb;
  owner_id uuid;
  close_id uuid;
  notice uuid;
  zone_name text;
  n integer := 0;
begin
  for p in select * from public.day_close_plan_internal(p_now) where due_at<=p_now loop
    select * into hours from public.day_close_schedule_internal(p.tenant_id,p.day);
    zone_name := public.workshop_time_zone_internal(p.tenant_id);
    photo := public.day_close_figures_internal(p.tenant_id,p.day)
      || jsonb_build_object('zone',zone_name, 'next_day',hours.next_day,
          'next_opens_at', hours.next_opens_at,
          'next_opens_hm',to_char(hours.next_opens_at at time zone zone_name,'HH24:MI'),
          'cash',public.day_close_cash_internal(p.tenant_id,p.scheduled_at,p_now))
      || public.day_close_pending_internal(p.tenant_id,p.day,p_now,hours.next_opens_at);

    -- Sólo quien ganó la inserción puede dejar el aviso y pedir el push.
    insert into public.day_closes(tenant_id, day, scheduled_at, closed_at, reason, summary)
    values(p.tenant_id,p.day,p.scheduled_at,p_now,p.reason,photo)
    on conflict (tenant_id, day) do nothing returning id into close_id;
    if close_id is null then continue; end if;
    n := n+1;
    if public.day_close_mode_internal(p.tenant_id)<>'on' then continue; end if;
    owner_id := public.agent_today_owner_internal(p.tenant_id);
    if not exists(select from public.user_profiles u where u.user_id=owner_id
                  and u.tenant_id=p.tenant_id and u.is_active) then continue; end if;
    insert into public.erp_notifications(tenant_id,type,title,body,route,entity_type,entity_id,
                                         severity,data,recipient_user_id,occurred_at)
    select p.tenant_id,'day_closed',words.title,words.body,
           '/accounting/cash/day-close?day='||to_char(p.day,'YYYY-MM-DD'),'day_close',close_id,
           'info',jsonb_build_object('day',p.day),owner_id,p_now
      from public.day_close_notice_internal(p.day,photo) words
    returning id into notice;
    update public.day_closes set notice_id=notice where id=close_id and tenant_id=p.tenant_id;
    perform public.ring_erp_notice_internal(p.tenant_id,notice);
  end loop;
  return jsonb_build_object('closed',n);
end
$$;

-- No hace falta esperar a la defensa del reloj. Después de un día sin
-- marcas, un primer pago o entrega tardíos también pueden habilitarlo.
create or replace function public.day_close_wake_internal()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp
as $$
declare
  shop uuid;
begin
  if tg_table_name='tenants' then
    shop := new.id;
  else
    shop := case when tg_op='DELETE' then old.tenant_id else new.tenant_id end;
  end if;
  if tg_table_name='company_settings' then
    if tg_op<>'DELETE' and new.key='day_close_mode' then null;
    elsif tg_op<>'INSERT' and old.key='day_close_mode' then null;
    else return null;
    end if;
  else
    if public.day_close_mode_internal(shop)='off' then return null; end if;
    if tg_table_name='website_settings' then
      if tg_op<>'DELETE' and new.key='business_hours_json' then null;
      elsif tg_op<>'INSERT' and old.key='business_hours_json' then null;
      else return null;
      end if;
    end if;
  end if;
  insert into public.work_wakeups(worker) values('day_close');
  return null;
end
$$;

-- El mismo reloj de todas las colas, sin otro cron.
CREATE OR REPLACE FUNCTION public.work_workers_internal()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select array[
    'catalog_search',
    'chat_after_hours',
    'day_close',
    'mail_states',
    'mercadopago',
    'problem_reports_cloud',
    'product_photos',
    'storefront_publication',
    'supplier_orders',
    'transactional_email',
    'whatsapp_outbox',
    'workshop_notices'
  ];
$function$;

CREATE OR REPLACE FUNCTION public.work_next_due_internal(p_worker text, p_now timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  case p_worker
    when 'catalog_search' then
      return public.catalog_search_next_due_internal(p_now);
    when 'chat_after_hours' then
      return public.chat_after_hours_next_due_internal(p_now);
    when 'day_close' then
      return public.day_close_next_due_internal(p_now);
    when 'mail_states' then
      return public.mail_states_next_due_internal(p_now);
    when 'mercadopago' then
      return public.mercadopago_next_due_internal(p_now);
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_next_due_internal(p_now);
    when 'product_photos' then
      return public.product_photos_next_due_internal(p_now);
    when 'storefront_publication' then
      return public.storefront_publication_next_due_internal(p_now);
    when 'supplier_orders' then
      return public.supplier_orders_next_due_internal(p_now);
    when 'transactional_email' then
      return public.transactional_email_next_due_internal(p_now);
    when 'whatsapp_outbox' then
      return public.whatsapp_outbox_next_due_internal(p_now);
    when 'workshop_notices' then
      return public.workshop_notices_next_due_internal(p_now);
    else
      return null;
  end case;
end;
$function$;

CREATE OR REPLACE FUNCTION public.work_run_internal(p_worker text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  case p_worker
    when 'catalog_search' then
      return jsonb_build_object('rebuilt', public.catalog_search_documents_refresh_v1());
    when 'chat_after_hours' then
      return public.chat_after_hours_run_v1();
    when 'day_close' then
      return public.day_close_run_internal(clock_timestamp());
    when 'mail_states' then
      return public.mail_states_settle_v1();
    when 'mercadopago' then
      return jsonb_build_object('request_id', public.invoke_mercadopago_preference_worker());
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_run_v1();
    when 'product_photos' then
      return private.dispatch_product_photo_copies_v1();
    when 'storefront_publication' then
      return jsonb_build_object('request_id', private.invoke_storefront_publication_dispatcher());
    when 'supplier_orders' then
      return public.process_supplier_order_dispatches_v1();
    when 'transactional_email' then
      return jsonb_build_object('request_id', public.invoke_transactional_email_worker());
    when 'whatsapp_outbox' then
      -- Recovery first, as in the job this replaces: what it puts back in
      -- the queue leaves in the same call.
      perform public.recover_whatsapp_outbox_v1();
      return jsonb_build_object('dispatched', public.dispatch_whatsapp_outbox_v1());
    when 'workshop_notices' then
      return public.process_workshop_customer_notices_v1();
    else
      return jsonb_build_object('unknown_worker', p_worker);
  end case;
end;
$function$;

revoke all on function public.day_close_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.day_close_schedule_internal(uuid,date) from public, anon, authenticated, service_role;
revoke all on function public.day_close_figures_internal(uuid,date) from public, anon, authenticated, service_role;
revoke all on function public.day_close_cash_internal(uuid,timestamptz,timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.day_close_plan_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.day_close_next_due_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.day_close_notice_internal(date,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.day_close_run_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.day_close_wake_internal() from public, anon, authenticated, service_role;

-- Los disparadores se instalan al final para acortar el bloqueo de las tablas.
drop trigger if exists work_wake_day_close_attendances on public.attendances;
create trigger work_wake_day_close_attendances after insert or update of check_in, check_out, status or delete on public.attendances
  for each row
  execute function public.day_close_wake_internal();

drop trigger if exists work_wake_day_close_company_settings on public.company_settings;
create trigger work_wake_day_close_company_settings after insert or update of key, value or delete on public.company_settings
  for each row
  execute function public.day_close_wake_internal();

drop trigger if exists work_wake_day_close_website_settings on public.website_settings;
create trigger work_wake_day_close_website_settings after insert or update of key, value or delete on public.website_settings
  for each row
  execute function public.day_close_wake_internal();

drop trigger if exists work_wake_day_close_workshop_calendar_days on public.workshop_calendar_days;
create trigger work_wake_day_close_workshop_calendar_days after insert or update of day, closed or delete on public.workshop_calendar_days
  for each row
  execute function public.day_close_wake_internal();

drop trigger if exists work_wake_day_close_tenants on public.tenants;
create trigger work_wake_day_close_tenants after update of timezone, is_active on public.tenants
  for each row
  execute function public.day_close_wake_internal();

drop trigger if exists work_wake_day_close_sales_payments on public.sales_payments;
create trigger work_wake_day_close_sales_payments after insert or update of date, deleted_at on public.sales_payments
  for each row
  when (new.deleted_at is null and not public.workshop_restore_effect_suppressed('public.sales_payments'::regclass, 'work_wake_day_close_sales_payments'::name))
  execute function public.day_close_wake_internal();

drop trigger if exists work_wake_day_close_mechanic_jobs on public.mechanic_jobs;
create trigger work_wake_day_close_mechanic_jobs after insert or update of delivered_at, deleted_at on public.mechanic_jobs
  for each row
  when (new.delivered_at is not null and new.deleted_at is null and not public.workshop_restore_effect_suppressed('public.mechanic_jobs'::regclass, 'work_wake_day_close_mechanic_jobs'::name))
  execute function public.day_close_wake_internal();

drop trigger if exists work_wake_day_close_mechanic_job_status_transitions on public.mechanic_job_status_transitions;
create trigger work_wake_day_close_mechanic_job_status_transitions after insert or update of to_triggers_delivery, undoes_transition_id, occurred_at on public.mechanic_job_status_transitions
  for each row
  when (new.to_triggers_delivery and new.undoes_transition_id is null and not public.workshop_restore_effect_suppressed('public.mechanic_job_status_transitions'::regclass, 'work_wake_day_close_mechanic_job_status_transitions'::name))
  execute function public.day_close_wake_internal();

insert into public.work_wakeups(worker,due_at,source)
select 'day_close', slot, 'install' from (select public.day_close_next_due_internal(clock_timestamp()) slot) q
where slot is not null and not exists(select from public.work_wakeups
    where worker='day_close' and source<>'heartbeat' and due_at<=slot);

commit;
