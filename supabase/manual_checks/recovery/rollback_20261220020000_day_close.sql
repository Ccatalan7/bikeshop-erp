-- Retira sólo el cierre. No borrar avisos enviados ni jornadas ya cerradas.
-- La tabla privada se conserva si hay historia, para que una reinstalación
-- tampoco vuelva a avisar por el mismo día. No se cambian los ajustes.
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

do $guard$
begin
  if exists (select from (values
    ('public.day_close_mode_internal(uuid)','22dc53bf662e94349f630ae4b52abe7e'),
    ('public.day_close_schedule_internal(uuid,date)','2d0ac33649c35d7fd1b12c906715be5d'),
    ('public.day_close_figures_internal(uuid,date)','239c3d9e9f9072f3c2ea9b4df23d53be'),
    ('public.day_close_cash_internal(uuid,timestamptz,timestamptz)','1748655acacf27195f85490e1efbc324'),
    ('public.day_close_plan_internal(timestamptz)','083c943467acba6a1e2693ffea5371f9'),
    ('public.day_close_next_due_internal(timestamptz)','4fb36cd8849146a374479625c6f2e7f9'),
    ('public.day_close_notice_internal(date,jsonb)','d6fa5a87a0dfea2baf53748fb16fd3ea'),
    ('public.day_close_run_internal(timestamptz)','f2f9b5f3379749b531bc5098eb4b1316'),
    ('public.day_close_wake_internal()','1705ec07fd7e91e4433ceee0c8e9136d'),
    ('public.day_close_pending_internal(uuid,date,timestamptz,timestamptz)','7efbe028860d226026ed9706c06cf392'),
    ('public.agent_today_closing_internal(uuid,date,timestamptz,jsonb)','95ae68e36e80d554c7aaaf1dd6c8afe8'),
    ('public.day_close_agenda_internal(uuid,date,timestamptz,jsonb,timestamptz)','60ba4fc6e311289f01521313eb4c3ac0'),
    ('public.agent_today_undelivered_internal(uuid,uuid,timestamptz)','5c9abfe054ad823f65436f96e4b3efc4'),
    ('public.agent_today_message_failed_internal(text,jsonb)','eb11f6f12454566504587d92918c4a49'),
    ('public.day_close_v1(date)','7f5792929339919b9056f58fcf0b2081')
  ) expected(signature, digest) join pg_proc p on p.oid=to_regprocedure(signature)
    where md5(p.prosrc) <> digest) then
    raise exception 'Cambió una función del cierre. Revisar antes de retirarla.';
  end if;
end
$guard$;

drop trigger if exists work_wake_day_close_attendances on public.attendances;
drop trigger if exists work_wake_day_close_company_settings on public.company_settings;
drop trigger if exists work_wake_day_close_website_settings on public.website_settings;
drop trigger if exists work_wake_day_close_workshop_calendar_days on public.workshop_calendar_days;
drop trigger if exists work_wake_day_close_tenants on public.tenants;
drop trigger if exists work_wake_day_close_sales_payments on public.sales_payments;
drop trigger if exists work_wake_day_close_mechanic_jobs on public.mechanic_jobs;
drop trigger if exists work_wake_day_close_mechanic_job_status_transitions on public.mechanic_job_status_transitions;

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

CREATE OR REPLACE FUNCTION public.work_workers_internal()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select array[
    'catalog_search',
    'chat_after_hours',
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
  return v_result;
end;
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

CREATE OR REPLACE FUNCTION public.agent_today_title_internal(p_kind text, p_data jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select left(coalesce(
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
  foreach v_source in array array['work', 'orders', 'parts', 'tasks', 'stock', 'prices', 'week', 'apps', 'cash', 'bills', 'month', 'counts'] loop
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
      select bool_or(reply.state = 'sent' and reply.kind = 'persona') as promised,
             bool_or((reply.state = 'sent' and reply.kind is distinct from 'persona')
                     or reply.skip_reason = 'nada_que_responder') as answered
        from public.chat_after_hours_replies reply
       where reply.tenant_id = p_tenant_id and reply.conversation_id = conv.id and not reply.replay
         and reply.to_sequence >= asked.message_sequence) night on true
   where conv.tenant_id = p_tenant_id and conv.type = 'support' and conv.counterparty_type = 'customer'
     and conv.status in ('pending', 'active') and wa.supplier_contact_id is null
     and conv.last_message_at > p_now - interval '60 days'
$function$;

delete from public.work_wakeups where worker='day_close';
drop function if exists public.day_close_v1(date);
drop function if exists public.day_close_wake_internal();
drop function if exists public.day_close_run_internal(timestamptz);
drop function if exists public.day_close_pending_internal(uuid,date,timestamptz,timestamptz);
drop function if exists public.agent_today_closing_internal(uuid,date,timestamptz,jsonb);
drop function if exists public.day_close_agenda_internal(uuid,date,timestamptz,jsonb,timestamptz);
drop function if exists public.agent_today_undelivered_internal(uuid,uuid,timestamptz);
drop function if exists public.agent_today_message_failed_internal(text,jsonb);
drop function if exists public.day_close_notice_internal(date,jsonb);
drop function if exists public.day_close_next_due_internal(timestamptz);
drop function if exists public.day_close_plan_internal(timestamptz);
drop function if exists public.day_close_cash_internal(uuid,timestamptz,timestamptz);
drop function if exists public.day_close_figures_internal(uuid,date);
drop function if exists public.day_close_schedule_internal(uuid,date);
drop function if exists public.day_close_mode_internal(uuid);

do $empty$
begin
  if to_regclass('public.day_closes') is not null then
    if not exists(select from public.day_closes) then drop table public.day_closes; end if;
  end if;
end
$empty$;
commit;
