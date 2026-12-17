-- El cliente sabe para cuándo llega lo que espera su trabajo (2026-12-18).
--
-- Cuando un trabajo queda esperando un repuesto, hoy el cliente se entera si alguien se
-- acuerda de escribirle. Con el pedido unido al trabajo (20261218030000) la fecha ya está:
--
--   1. «Ya hicimos el pedido y llega a más tardar el viernes 20»: una vez, media hora
--      después de que todo lo que falta quedó pedido.
--   2. «Tenemos un atraso… la nueva fecha es a más tardar el miércoles 25»: sólo si la
--      fecha que se le dijo ya no se cumple y hay otra por delante.
--
-- Sólo de un trabajo en REPUESTOS, con su pedido a la vista. Si una persona ya se lo dijo
-- en su chat, no se repite; si el repuesto llegó o la fecha cambió antes de salir, se mira
-- de nuevo. Nace apagado: `company_settings.job_parts_tell` dice `on`, o los números con
-- que se prueba.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.workshop_customer_notices drop constraint if exists workshop_customer_notices_kind;
alter table public.workshop_customer_notices add constraint workshop_customer_notices_kind check (kind in (
  'received', 'quote_ready', 'ready', 'delivered', 'released', 'quote_reminder', 'pickup_reminder',
  'change_approval', 'change_notice', 'maintenance_reminder', 'part_ordered', 'part_late'));

-- 1. Para quién está encendido un aviso ---------------------------------------------

-- Sin nada escrito, apagado. `on` es para todos; una lista de números, sólo para ésos:
-- así se prueba antes con uno propio.
create or replace function public.notice_on_internal(p_tenant_id uuid, p_key text, p_phone text)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce((
    select case
      when lower(btrim(coalesce(setting.value, ''))) = 'on' then true
      else coalesce(public.normalize_whatsapp_phone(p_phone) = any (
        select public.normalize_whatsapp_phone(btrim(phone.value))
          from unnest(regexp_split_to_array(coalesce(setting.value, ''), '[,;\n]+')) as phone(value)
         where btrim(phone.value) <> ''), false)
    end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id and setting.key = p_key
     order by setting.updated_at desc nulls last
     limit 1), false);
$function$;

create or replace function public.maintenance_reminder_on_internal(p_tenant_id uuid, p_phone text)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select public.notice_on_internal(p_tenant_id, 'maintenance_reminder', p_phone);
$function$;

-- 2. Qué se le dijo, y qué hay que decirle --------------------------------------------

-- `viernes 20` si está a una semana; si no, `viernes 20 de noviembre`.
create or replace function public.customer_day_internal(p_day date, p_today date)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[extract(isodow from p_day)::integer]
         || ' ' || extract(day from p_day)::integer
         || case when abs(p_day - p_today) >= 7 then ' de ' || public.month_name_internal(p_day) else '' end
$function$;

-- Lo último que se le dijo desde que falta, si de verdad salió: lo que le escribió una
-- persona en su chat o el aviso del ERP.
create or replace function public.job_part_told_internal(p_tenant_id uuid, p_job_id uuid, p_since timestamptz)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_build_object('at', told.at, 'on', told.promised_on)
    from (
      select message.created_at as at, tell.promised_on
        from public.job_part_tells tell
        cross join lateral (
          select sent.created_at from public.messages sent
           where sent.tenant_id = p_tenant_id and sent.conversation_id = tell.conversation_id and sent.message_direction = 'outbound'
             and sent.created_at between tell.created_at - interval '1 minute' and tell.created_at + interval '7 days'
             and position(lower(btrim(tell.day_text)) in lower(coalesce(sent.content, ''))) > 0
           order by sent.created_at limit 1) message
       where tell.tenant_id = p_tenant_id and tell.mechanic_job_id = p_job_id
      union all
      select notice.sent_at, (notice.details->>'promised_on')::date
        from public.workshop_customer_notices notice
       where notice.tenant_id = p_tenant_id and notice.job_id = p_job_id and notice.kind in ('part_ordered', 'part_late')
         and notice.state = 'sent' and notice.details ? 'promised_on'
         and not exists (select 1 from public.messages sent
                          where sent.id = notice.message_id and sent.tenant_id = p_tenant_id
                            and 'failed' in (sent.external_status, sent.metadata->>'whatsapp_status'))) told
   where told.at >= p_since
   order by told.at desc
   limit 1
$function$;

-- Los trabajos a los que les toca, o uno solo. La fecha es la más tarde de todo lo que
-- falta; si algo falta pedir, ya llegó o no tiene fecha, todavía no hay qué decir.
create or replace function public.job_parts_tell_due_internal(p_tenant_id uuid, p_now timestamptz, p_job_id uuid default null)
returns table (job_id uuid, kind text, promised_on date, said text)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with today as (
    select public.tenant_business_date(p_tenant_id, p_now) as day
  ), jobs as (
    select (job.value->>'job_id')::uuid as id, (job.value#>>'{told,on}')::date as told_on, job.value->'parts' as parts
      from jsonb_array_elements(public.job_parts_read_internal(p_tenant_id, case when p_job_id is not null then array[p_job_id] end, p_now)) job
     -- Sólo los que el taller tiene en REPUESTOS.
     where job.value ? 'paused'
  ), waiting as (
    select jobs.id, jobs.told_on, max((part.value#>>'{order,latest}')::date) as promised_on,
           bool_and(part.value->>'step' in ('ordered', 'coming') and part.value#>>'{order,latest}' is not null) as coming,
           count(*) as units, bool_and(part.value ? 'spoken') as named,
           array_agg(distinct part.value->>'spoken' order by part.value->>'spoken') as names
      from jobs cross join lateral jsonb_array_elements(jobs.parts) part
     where part.value->>'step' <> 'here'
     group by jobs.id, jobs.told_on
  )
  select waiting.id, case when waiting.told_on is null then 'part_ordered' else 'part_late' end, waiting.promised_on,
         case when not waiting.named then case when waiting.units = 1 then 'un repuesto' else 'los repuestos' end
              when cardinality(waiting.names) = 1 then waiting.names[1]
              else array_to_string(waiting.names[:cardinality(waiting.names) - 1], ', ') || ' y ' || waiting.names[cardinality(waiting.names)] end
    from waiting cross join today
   where waiting.coming and waiting.promised_on >= today.day
     -- La que se le dijo vence mañana o ya venció, y la de ahora es más tarde.
     and (waiting.told_on is null or (waiting.promised_on > waiting.told_on and waiting.told_on <= today.day + 1))
$function$;

comment on function public.job_parts_tell_due_internal(uuid, timestamptz, uuid) is
  'A qué clientes hay que decirles para cuándo llega lo que espera su trabajo, o que se atrasó (20261218032000).';

-- 3. Se arma en la pasada de los pedidos ------------------------------------------------

create or replace function public.job_parts_tell_internal(p_tenant_id uuid, p_now timestamptz)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_due record;
  v_available timestamptz;
  v_count integer := 0;
begin
  if public.job_parts_wait_mode(p_tenant_id) = 'off'
     or not exists (select 1 from public.company_settings setting
                     where setting.tenant_id = p_tenant_id and setting.key = 'job_parts_tell' and btrim(coalesce(setting.value, '')) <> '')
     or not exists (select 1 from public.workshop_notice_settings_internal(p_tenant_id) settings
                     where settings.started_at is not null and settings.whatsapp_enabled) then
    return 0;
  end if;
  -- Media hora para corregir: un pedido mal unido no le llega a nadie.
  v_available := public.workshop_notice_open_slot_internal(p_tenant_id, p_now + interval '30 minutes');
  for v_due in
    select due.job_id, due.kind, due.promised_on, job.customer_id, public.normalize_whatsapp_phone(customer.phone) as phone
      from public.job_parts_tell_due_internal(p_tenant_id, p_now) due
      join public.mechanic_jobs job on job.id = due.job_id and job.tenant_id = p_tenant_id
      join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id and customer.is_active
     where public.normalize_whatsapp_phone(customer.phone) ~ '^569[0-9]{8}$'
       and public.notice_on_internal(p_tenant_id, 'job_parts_tell', customer.phone)
       and public.workshop_notice_template_v2_internal(p_tenant_id, due.kind, job.intake_kind, false) is not null
       and not exists (select 1 from public.customer_workshop_notice_preferences preference
                        where preference.tenant_id = p_tenant_id and preference.customer_id = customer.id and preference.whatsapp_enabled is false)
       -- Uno esperando se pone al día al salir; uno que no pudo salir no se insiste.
       and not exists (select 1 from public.workshop_customer_notices notice
                        where notice.tenant_id = p_tenant_id and notice.job_id = due.job_id and notice.channel = 'whatsapp'
                          and notice.kind in ('part_ordered', 'part_late')
                          and (notice.state in ('pending', 'sending')
                               or (notice.created_at > p_now - interval '3 days' and notice.state in ('failed', 'skipped')
                                   and notice.reason is distinct from 'job_moved_on')))
       and (select count(*) from public.workshop_customer_notices notice
             where notice.tenant_id = p_tenant_id and notice.job_id = due.job_id and notice.kind = due.kind and notice.channel = 'whatsapp') < 10
  loop
    insert into public.workshop_customer_notices (tenant_id, job_id, customer_id, kind, channel, occurrence, source_id, source_at,
                                                  recipient, state, available_at, expires_at, details)
    values (p_tenant_id, v_due.job_id, v_due.customer_id, v_due.kind, 'whatsapp',
      (select coalesce(max(done.occurrence), 0) + 1 from public.workshop_customer_notices done
        where done.tenant_id = p_tenant_id and done.job_id = v_due.job_id and done.kind = v_due.kind and done.channel = 'whatsapp'),
      v_due.job_id, p_now, v_due.phone, 'pending', v_available,
      v_available + public.workshop_notice_lifetime_internal(v_due.kind),
      jsonb_build_object('expected_on', v_due.promised_on));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- La pasada de los pedidos, cada diez minutos: los repuestos, y lo que hay que decir.
create or replace function public.supplier_orders_settle_all_v1()
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid;
  v_done integer := 0;
begin
  for v_tenant in
    select distinct b.tenant_id from public.mail_mailboxes b where b.is_active
  loop
    perform public.supplier_orders_settle_internal(v_tenant);
    begin
      perform public.job_parts_settle_internal(v_tenant);
      perform public.job_parts_tell_internal(v_tenant, clock_timestamp());
    exception when others then
      raise warning 'job_parts tenant=% error=%', v_tenant, sqlerrm;
    end;
    v_done := v_done + 1;
  end loop;
  return v_done;
end;
$function$;

-- 4. Sale como los demás avisos del taller ------------------------------------------------

do $patch$
declare
  v_def text := pg_get_functiondef('public.workshop_notice_template_v2_internal(uuid,text,text,boolean)'::regprocedure);
  v_old constant text := $old$    when 'maintenance_reminder' then array['taller_mantencion_v1']$old$;
  v_new constant text := $new$    when 'maintenance_reminder' then array['taller_mantencion_v1']
    when 'part_ordered' then array['taller_repuesto_pedido_v1']
    when 'part_late' then array['taller_repuesto_atraso_v1']$new$;
begin
  if position('taller_repuesto_pedido_v1' in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'workshop_notice_template_v2_internal cambió: revisar el parche';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.workshop_notice_stale_reason_internal(text,public.mechanic_jobs)'::regprocedure);
  v_old constant text := $old$  elsif p_kind = 'maintenance_reminder' then$old$;
  v_new constant text := $new$  elsif p_kind in ('part_ordered', 'part_late') then
    -- Llegó, se lo dijo una persona o ya no tiene fecha: no hay nada que decir.
    if not exists (select 1 from public.job_parts_tell_due_internal(p_job.tenant_id, clock_timestamp(), p_job.id) due where due.kind = p_kind) then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'maintenance_reminder' then$new$;
begin
  if position('job_parts_tell_due_internal' in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'workshop_notice_stale_reason_internal cambió: revisar el parche';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure);
  v_vars_old constant text := $old$  v_ask_on date;
begin$old$;
  v_vars_new constant text := $new$  v_ask_on date;
  v_part_on date;
  v_part_said text;
begin$new$;
  v_text_old constant text := $old$    elsif v_template = 'taller_presupuesto_pdf_v1' then
      v_params := array[v_greeting, v_number, v_amount];$old$;
  v_text_new constant text := $new$    elsif v_template in ('taller_repuesto_pedido_v1', 'taller_repuesto_atraso_v1') then
      -- La fecha de ahora, no la de cuando se armó el aviso.
      select due.promised_on, due.said into v_part_on, v_part_said
        from public.job_parts_tell_due_internal(v_notice.tenant_id, p_now, v_job.id) due;
      v_params := array[v_greeting, v_item, v_part_said,
        public.customer_day_internal(v_part_on, public.tenant_business_date(v_notice.tenant_id, p_now))];
      v_caption := format(case v_template
        when 'taller_repuesto_pedido_v1' then
          'Hola %s, para seguir con tu %s estamos esperando %s. Ya hicimos el pedido y llega a más tardar el %s. Apenas terminemos te avisamos por aquí.'
        else
          'Hola %s, tenemos un atraso con tu %s: seguimos esperando %s. La nueva fecha es a más tardar el %s. Disculpa la espera; apenas terminemos te avisamos por aquí.'
        end, v_params[1], v_params[2], v_params[3], v_params[4]);
      if v_part_on is null then
        v_reason := 'job_moved_on';
      end if;
    elsif v_template = 'taller_presupuesto_pdf_v1' then
      v_params := array[v_greeting, v_number, v_amount];$new$;
  v_kept_old constant text := $old$           details = case when v_ask_on is null then details
             else$old$;
  v_kept_new constant text := $new$           details = case
             -- Para cuándo se le dijo: si cambia, se le avisa.
             when v_part_on is not null then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('promised_on', v_part_on, 'part', v_part_said)
             when v_ask_on is null then details
             else$new$;
begin
  if position('taller_repuesto_pedido_v1' in v_def) = 0 then
    if position(v_vars_old in v_def) = 0 or position(v_text_old in v_def) = 0 or position(v_kept_old in v_def) = 0 then
      raise exception 'workshop_notice_dispatch_whatsapp_internal cambió: revisar el parche';
    end if;
    execute replace(replace(replace(v_def, v_vars_old, v_vars_new), v_text_old, v_text_new), v_kept_old, v_kept_new);
  end if;
end;
$patch$;

-- Claude, en el chat, sabe qué día se le dijo.
do $patch$
declare
  v_def text := pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure);
  v_old constant text := $old$               'a_mas_tardar', coalesce(link.expected_on::text, public.supplier_order_arrival_internal(so)->>'latest')$old$;
  v_new constant text := $new$               'a_mas_tardar', coalesce(link.expected_on::text, public.supplier_order_arrival_internal(so)->>'latest'),
               'se_le_dijo_a_mas_tardar', public.job_part_told_internal(need.tenant_id, p_job.id, need.created_at)->>'on'$new$;
begin
  if position('se_le_dijo_a_mas_tardar' in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'chat_review_job_card_internal cambió: revisar el parche';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end;
$patch$;

revoke all on function public.notice_on_internal(uuid, text, text) from public, anon, authenticated;
revoke all on function public.customer_day_internal(date, date) from public, anon, authenticated;
revoke all on function public.job_parts_tell_due_internal(uuid, timestamptz, uuid) from public, anon, authenticated;
revoke all on function public.job_parts_tell_internal(uuid, timestamptz) from public, anon, authenticated;

commit;
