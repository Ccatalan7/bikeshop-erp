-- El aviso de mantención que pide el propio cliente (2026-12-17).
--
-- Cerca de uno de cada siete clientes vuelve solo, casi siempre a los seis meses,
-- y en invierno el taller queda corto. Un recordatorio ayuda, pero sin permiso no
-- se escribe: WhatsApp lo exige y el taller vive de ese número.
--
-- Qué hace:
--   1. El comprobante que ya sale al entregar pregunta al final si quiere que le
--      avisen cuando le toque la próxima mantención. Es el mismo mensaje, no uno
--      más. A la mitad se le ofrece a los cinco meses y a la otra a los siete:
--      así se ve si el aviso sirve sin dejar a nadie afuera.
--   2. «Sí, avísame» queda en `maintenance_reminders` con su fecha, sus palabras
--      y el mensaje con que lo dijo. Se le contesta al tiro.
--   3. Ese día sale el aviso: qué pidió, cuándo fue la última y qué quedó
--      pendiente en esa bicicleta. «Más adelante» lo corre dos meses; «No
--      avisarme más», o decirlo en el chat, lo termina.
--   4. Si la bicicleta vuelve antes, el aviso se corre solo.
--   5. Una persona también lo anota desde la ficha de la bicicleta, cuando se lo
--      piden en el mesón.
--   6. Un aviso ya no se pierde porque quien creó el trabajo dejó de estar.
--
-- Nace apagado: `company_settings.maintenance_reminder` dice `on`, o los números
-- con que se prueba.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- 1. Quién lo pidió, con qué palabras y para cuándo
-- ---------------------------------------------------------------------------

create table if not exists public.maintenance_reminders (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  customer_id uuid not null references public.customers (id) on delete cascade,
  bike_id uuid not null references public.bikes (id) on delete cascade,
  -- La última entrega: de ahí se cuenta la fecha.
  job_id uuid not null references public.mechanic_jobs (id) on delete cascade,
  due_on date not null,
  -- `waiting`: se le avisa ese día. `sent`: ya salió. `stopped`: pidió que no.
  state text not null default 'waiting',
  -- El permiso: por dónde lo dio, qué se le preguntó, cuándo y con qué mensaje.
  asked_via text not null,
  asked_text text not null,
  asked_at timestamptz not null default now(),
  answer_message_id uuid,
  noted_by uuid,
  notice_id uuid references public.workshop_customer_notices (id) on delete set null,
  closed_at timestamptz,
  closed_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint maintenance_reminders_state check (state in ('waiting', 'sent', 'stopped')),
  constraint maintenance_reminders_asked_via check (asked_via in ('whatsapp', 'person')),
  constraint maintenance_reminders_asked_text check (length(asked_text) between 3 and 1200),
  constraint maintenance_reminders_closed check ((state = 'stopped') = (closed_at is not null))
);
create unique index if not exists maintenance_reminders_one_waiting
  on public.maintenance_reminders (tenant_id, bike_id) where state = 'waiting';
create index if not exists maintenance_reminders_due_idx on public.maintenance_reminders (due_on) where state = 'waiting';
create index if not exists maintenance_reminders_customer_idx on public.maintenance_reminders (customer_id, state);
create index if not exists maintenance_reminders_bike_idx on public.maintenance_reminders (bike_id, created_at desc);
create index if not exists maintenance_reminders_job_idx on public.maintenance_reminders (job_id);
create index if not exists maintenance_reminders_notice_idx on public.maintenance_reminders (notice_id) where notice_id is not null;

alter table public.maintenance_reminders enable row level security;
drop policy if exists maintenance_reminders_read on public.maintenance_reminders;
create policy maintenance_reminders_read on public.maintenance_reminders for select to authenticated
  using (tenant_id = (select public.user_tenant_id()) and (select public.messaging_is_staff_in_tenant(maintenance_reminders.tenant_id)));
revoke all on public.maintenance_reminders from anon, authenticated;
grant select on public.maintenance_reminders to authenticated;
grant all on public.maintenance_reminders to service_role;

-- Un toque dice a qué mensaje responde: de ahí se llega al aviso.
create index if not exists workshop_customer_notices_message_idx
  on public.workshop_customer_notices (message_id) where message_id is not null;
alter table public.workshop_customer_notices drop constraint if exists workshop_customer_notices_kind;
alter table public.workshop_customer_notices add constraint workshop_customer_notices_kind check (kind in (
  'received', 'quote_ready', 'ready', 'delivered', 'released', 'quote_reminder', 'pickup_reminder',
  'change_approval', 'change_notice', 'maintenance_reminder'));

-- ---------------------------------------------------------------------------
-- 2. Para quién está encendido, y para cuándo
-- ---------------------------------------------------------------------------

create or replace function public.maintenance_reminder_on_internal(p_tenant_id uuid, p_phone text)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  -- Sin nada escrito, apagado. `on` es para todos; una lista de números, sólo
  -- para ésos: así se prueba antes con uno propio.
  select coalesce((
    select case
      when lower(btrim(coalesce(setting.value, ''))) = 'on' then true
      else coalesce(public.normalize_whatsapp_phone(p_phone) = any (
        select public.normalize_whatsapp_phone(btrim(phone.value))
          from unnest(regexp_split_to_array(coalesce(setting.value, ''), '[,;\n]+')) as phone(value)
         where btrim(phone.value) <> ''), false)
    end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id and setting.key = 'maintenance_reminder'
     order by setting.updated_at desc nulls last
     limit 1), false);
$function$;

create or replace function public.maintenance_on_internal(p_job_id uuid, p_delivered_on date)
returns date
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  -- El trabajo decide el grupo, siempre el mismo: cinco meses o siete.
  select (p_delivered_on + case when hashtextextended(p_job_id::text, 0) % 2 = 0
                             then interval '5 months' else interval '7 months' end)::date;
$function$;

create or replace function public.bike_in_workshop_internal(p_tenant_id uuid, p_bike_id uuid)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  -- Con un trabajo sin cerrar de los últimos tres meses. Uno más viejo es una
  -- cotización que nadie cerró, no una bicicleta en el taller.
  select p_bike_id is not null and exists (
    select 1
      from public.mechanic_jobs job
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
     where job.tenant_id = p_tenant_id
       and job.deleted_at is null
       and job.workflow_kind is distinct from 'sale'
       and job.created_at > now() - interval '90 days'
       and (job.bike_id = p_bike_id or exists (
         select 1 from public.mechanic_job_bikes job_bike
          where job_bike.tenant_id = p_tenant_id and job_bike.job_id = job.id and job_bike.bike_id = p_bike_id))
       and coalesce(status.stage, public.job_status_default_stage(job.status)) <> 'cerrado');
$function$;

create or replace function public.maintenance_month_internal(p_tenant_id uuid, p_bike_id uuid)
returns text
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select public.month_name_internal(reminder.due_on)
    from public.maintenance_reminders reminder
   where reminder.tenant_id = p_tenant_id and reminder.bike_id = p_bike_id and reminder.state = 'waiting';
$function$;

-- Lo que se sabe de esa bicicleta, dicho en una frase.
create or replace function public.maintenance_last_time_internal(p_job public.mechanic_jobs)
returns text
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  with last_time as (
    select public.month_name_internal((coalesce(max(event.occurred_at), p_job.status_updated_at, p_job.created_at)
             at time zone public.workshop_time_zone_internal(p_job.tenant_id))::date) as month
      from public.mechanic_job_delivery_events event
     where event.tenant_id = p_job.tenant_id and event.job_id = p_job.id and event.event_kind = 'delivered'
  ), left_over as (
    select replace(lower(left(work.short_name, 1)) || substr(work.short_name, 2), ' + ', ' y ') as name,
           row_number() over (order by sum(coalesce(work.total, 0)) desc, min(work.short_name)) as place
      from public.bike_pending_work_internal(p_job.tenant_id, array[p_job.bike_id], null) work
     where nullif(btrim(work.short_name), '') is not null
     group by work.short_name
  ), said as (
    select array_agg(left_over.name order by left_over.place) as names from left_over where left_over.place <= 3
  )
  select 'La última fue en ' || last_time.month || case
      when said.names is null then ''
      when cardinality(said.names) = 1 then ' y quedó pendiente: ' || said.names[1]
      else ' y quedaron pendientes: ' || array_to_string(said.names[1:cardinality(said.names) - 1], ', ')
           || ' y ' || said.names[cardinality(said.names)]
    end
    from last_time cross join said;
$function$;

-- ---------------------------------------------------------------------------
-- 3. La pregunta, al final del comprobante
-- ---------------------------------------------------------------------------

create or replace function public.maintenance_question_internal(
  p_notice public.workshop_customer_notices, p_job public.mechanic_jobs
)
returns date
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_on date;
begin
  -- Se pregunta por una bicicleta, no por una rueda suelta.
  if p_job.intake_kind is distinct from 'bike' or p_job.bike_id is null or p_job.customer_id is null
     or not public.maintenance_reminder_on_internal(p_job.tenant_id, p_notice.recipient) then
    return null;
  end if;
  v_on := public.maintenance_on_internal(
    p_job.id, (p_notice.source_at at time zone public.workshop_time_zone_internal(p_job.tenant_id))::date);

  -- Ya lo había pedido para esta bicicleta: se cuenta desde la entrega de hoy.
  update public.maintenance_reminders reminder
     set due_on = v_on, job_id = p_job.id, updated_at = now()
   where reminder.tenant_id = p_job.tenant_id and reminder.bike_id = p_job.bike_id and reminder.state = 'waiting';
  if found then return null; end if;

  -- A quien pidió que no, no se le vuelve a preguntar en un año.
  if exists (
       select 1 from public.maintenance_reminders reminder
        where reminder.tenant_id = p_job.tenant_id and reminder.customer_id = p_job.customer_id
          and reminder.state = 'stopped' and reminder.closed_at > now() - interval '1 year')
     or not public.workshop_notice_template_usable_internal(p_job.tenant_id, 'taller_entregada_pdf_v3') then
    return null;
  end if;
  return v_on;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Lo que contesta
-- ---------------------------------------------------------------------------

create or replace function public.maintenance_stop_internal(
  p_tenant_id uuid, p_customer_id uuid, p_bike_id uuid, p_reason text
)
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_count integer;
begin
  -- Sin bicicleta, todos los de ese cliente.
  update public.maintenance_reminders reminder
     set state = 'stopped', closed_at = now(), closed_reason = p_reason, updated_at = now()
   where reminder.tenant_id = p_tenant_id and reminder.customer_id = p_customer_id
     and (p_bike_id is null or reminder.bike_id = p_bike_id)
     and reminder.state in ('waiting', 'sent');
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

-- «Si más adelante prefieres que no, basta con decirlo por aquí».
create or replace function public.maintenance_says_stop_internal(p_text text)
returns boolean
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select lower(public.unaccent(btrim(coalesce(p_text, '')))) ~ (
    '(^(stop|baja|no avisarme mas)[.! ]*$'
    || '|\yno (me |nos )?(avis|escrib|mand|envi|recuerd)[a-z]*( mas\y| nada\y|.*(recordatorio|aviso|mantencion|mensaje))'
    || '|\ydej(a|en|ar) de (avisar|escribir|mandar|enviar)'
    || '|\y(prefiero|mejor) (que )?no (me |nos )?(avis|escrib|recuerd)'
    || '|\yno (quiero|necesito) (que me (avis|escrib|recuerd)|(mas |el |los |ese |esos )*(aviso|recordatorio|mensaje)))');
$function$;

create or replace function public.maintenance_answer_v1()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_said text := lower(public.unaccent(btrim(new.content)));
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_reminder public.maintenance_reminders%rowtype;
  v_binding public.whatsapp_conversation_bindings%rowtype;
  v_kind text;
  v_job_id uuid;
begin
  -- Un botón, sólo si responde a uno de los dos mensajes.
  if v_said in ('si, avisame', 'la llevo esta semana', 'mas adelante', 'no avisarme mas')
     and new.metadata #>> '{reply_to,message_id}' ~ '^[0-9a-f-]{36}$' then
    select * into v_notice from public.workshop_customer_notices notice
     where notice.message_id = (new.metadata #>> '{reply_to,message_id}')::uuid
       and notice.tenant_id = new.tenant_id
       and notice.template_name in ('taller_entregada_pdf_v3', 'taller_mantencion_v1');
  end if;

  if v_notice.template_name = 'taller_entregada_pdf_v3' and v_said = 'si, avisame'
     and v_notice.details->>'maintenance_on' is not null then
    select * into v_job from public.mechanic_jobs job where job.id = v_notice.job_id and job.tenant_id = new.tenant_id;
    if v_job.bike_id is null or v_job.customer_id is null then return null; end if;
    insert into public.maintenance_reminders (
      tenant_id, customer_id, bike_id, job_id, due_on, asked_via, asked_text, asked_at, answer_message_id
    ) values (
      new.tenant_id, v_job.customer_id, v_job.bike_id, v_job.id,
      -- El sí puede llegar semanas después, nunca para una fecha que ya pasó.
      greatest((v_notice.details->>'maintenance_on')::date, current_date + 30),
      'whatsapp', v_notice.details->>'maintenance_question', new.created_at, new.id
    ) on conflict (tenant_id, bike_id) where state = 'waiting' do nothing;
    if not found then return null; end if;
    v_kind := 'maintenance_accepted';
    v_job_id := v_job.id;
  elsif v_notice.template_name = 'taller_mantencion_v1' then
    select * into v_reminder from public.maintenance_reminders reminder
     where reminder.tenant_id = new.tenant_id and reminder.notice_id = v_notice.id and reminder.state = 'sent'
     for update;
    if not found then return null; end if;
    v_job_id := v_reminder.job_id;
    if v_said = 'mas adelante' then
      update public.maintenance_reminders set state = 'waiting', due_on = current_date + 60, notice_id = null, updated_at = now()
       where id = v_reminder.id;
      v_kind := 'maintenance_later';
    elsif v_said = 'no avisarme mas' then
      perform public.maintenance_stop_internal(new.tenant_id, v_reminder.customer_id, null, 'customer_button');
      v_kind := 'maintenance_stopped';
    elsif v_said = 'la llevo esta semana' then
      v_kind := 'maintenance_coming';
    end if;
  elsif v_notice.id is null and public.maintenance_says_stop_internal(new.content) then
    select binding.* into v_binding from public.whatsapp_conversation_bindings binding
     where binding.tenant_id = new.tenant_id and binding.conversation_id = new.conversation_id
     order by binding.created_at limit 1;
    select reminder.* into v_reminder from public.maintenance_reminders reminder
     where reminder.tenant_id = new.tenant_id and reminder.customer_id = v_binding.customer_id
       and reminder.state in ('waiting', 'sent')
     order by reminder.created_at desc limit 1;
    if v_reminder.id is null
       or public.maintenance_stop_internal(new.tenant_id, v_binding.customer_id, null, 'customer_said') = 0 then
      return null;
    end if;
    v_kind := 'maintenance_stopped';
    v_job_id := v_reminder.job_id;
  end if;
  if v_kind is null then return null; end if;

  if v_binding.id is null then
    select binding.* into v_binding from public.whatsapp_conversation_bindings binding
     where binding.tenant_id = new.tenant_id and binding.conversation_id = new.conversation_id
     order by binding.created_at limit 1;
  end if;
  perform public.whatsapp_card_reply_internal(
    new.tenant_id, new.conversation_id, v_binding.customer_id, v_binding.external_wa_id, v_job_id,
    v_kind, 'maintenance-reply:' || new.id);
  return null;
exception when others then
  -- Guardar un mensaje que llega no depende de esto.
  raise warning 'maintenance_answer_v1: %', sqlerrm;
  return null;
end;
$function$;

drop trigger if exists trg_messages_maintenance_answer on public.messages;
create trigger trg_messages_maintenance_answer after insert on public.messages
  for each row when (new.message_direction = 'inbound' and new.external_provider = 'whatsapp'
                     and length(new.content) between 4 and 200)
  execute function public.maintenance_answer_v1();

-- ---------------------------------------------------------------------------
-- 5. El día que toca
-- ---------------------------------------------------------------------------

create or replace function public.maintenance_due_internal(p_tenant_id uuid, p_until timestamptz)
returns table (reminder_id uuid, tenant_id uuid, job_id uuid, due_at timestamptz)
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  -- Los que esperan y ya pueden salir. Con la bicicleta en el taller no se
  -- avisa: al entregarla, la fecha se corre sola.
  select reminder.id, reminder.tenant_id, reminder.job_id, due.at
    from public.maintenance_reminders reminder
    join public.customers customer on customer.id = reminder.customer_id and customer.tenant_id = reminder.tenant_id
    cross join lateral (
      select (reminder.due_on + time '11:00') at time zone public.workshop_time_zone_internal(reminder.tenant_id) as at
    ) due
   where reminder.state = 'waiting'
     and (p_tenant_id is null or reminder.tenant_id = p_tenant_id)
     and due.at <= p_until
     and public.maintenance_reminder_on_internal(reminder.tenant_id, customer.phone)
     and public.workshop_notice_template_usable_internal(reminder.tenant_id, 'taller_mantencion_v1')
     and not public.bike_in_workshop_internal(reminder.tenant_id, reminder.bike_id);
$function$;

create or replace function public.maintenance_remind_internal(p_tenant_id uuid, p_now timestamptz)
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_due record;
  v_reminder public.maintenance_reminders%rowtype;
  v_customer public.customers%rowtype;
  v_phone text;
  v_reason text;
  v_available timestamptz;
  v_notice uuid;
  v_count integer := 0;
begin
  for v_due in
    select due.* from public.maintenance_due_internal(p_tenant_id, p_now) due order by due.due_at limit 20
  loop
    select * into v_reminder from public.maintenance_reminders reminder
     where reminder.id = v_due.reminder_id and reminder.state = 'waiting' for update skip locked;
    if not found then continue; end if;
    select * into v_customer from public.customers customer
     where customer.id = v_reminder.customer_id and customer.tenant_id = p_tenant_id;
    v_phone := public.normalize_whatsapp_phone(v_customer.phone);
    v_reason := case
      when v_customer.id is null or v_customer.is_active is not true then 'no_customer'
      when v_phone is null or v_phone !~ '^569[0-9]{8}$' then 'no_mobile'
      when exists (
        select 1 from public.customer_workshop_notice_preferences preference
         where preference.tenant_id = p_tenant_id and preference.customer_id = v_customer.id
           and preference.whatsapp_enabled is false) then 'customer_opted_out'
    end;
    v_available := public.workshop_notice_open_slot_internal(p_tenant_id, greatest(v_due.due_at, p_now));
    insert into public.workshop_customer_notices (
      tenant_id, job_id, customer_id, kind, channel, occurrence, source_id, source_at,
      recipient, state, reason, available_at, expires_at
    ) values (
      p_tenant_id, v_reminder.job_id, v_reminder.customer_id, 'maintenance_reminder', 'whatsapp',
      (select coalesce(max(done.occurrence), 0) + 1 from public.workshop_customer_notices done
        where done.tenant_id = p_tenant_id and done.job_id = v_reminder.job_id
          and done.kind = 'maintenance_reminder' and done.channel = 'whatsapp'),
      v_reminder.id, v_due.due_at,
      case when v_reason is distinct from 'no_mobile' then v_phone end,
      case when v_reason is null then 'pending' else 'skipped' end, v_reason,
      v_available, v_available + public.workshop_notice_lifetime_internal('maintenance_reminder')
    ) returning id into v_notice;
    update public.maintenance_reminders reminder
       set state = case when v_reason is null then 'sent' else 'stopped' end,
           notice_id = v_notice,
           closed_at = case when v_reason is null then null else now() end,
           closed_reason = v_reason, updated_at = now()
     where reminder.id = v_reminder.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. Los avisos del taller, con esto adentro
-- ---------------------------------------------------------------------------

-- Un aviso sale a nombre de quien hizo el cambio, o de quien creó el trabajo. Si
-- ninguno de los dos sigue en el taller no salía, y nadie se enteraba: un aviso
-- de seis meses después lo hace probable. El mensaje es del taller, así que sale
-- con la cuenta de administración más antigua.
create or replace function public.workshop_notice_actor_internal(p_tenant_id uuid, p_actor uuid, p_fallback uuid)
returns uuid
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select profile.user_id
    from public.user_profiles profile
   where profile.tenant_id = p_tenant_id
     and profile.is_active is true
     and (profile.user_id in (p_actor, p_fallback) or profile.role in ('admin', 'manager'))
   order by profile.user_id is not distinct from p_actor desc,
            profile.user_id is not distinct from p_fallback desc,
            profile.created_at, profile.user_id
   limit 1;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_template_v2_internal(p_tenant_id uuid, p_kind text, p_intake_kind text, p_document_ready boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_choices text[] := case p_kind
    when 'received' then array['taller_recibida_v3', 'taller_recibida_v2', 'taller_recibida_v1']
    when 'quote_ready' then array['taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1',
                                  'taller_presupuesto_v2', 'taller_presupuesto_v1',
                                  'seguimiento_presupuesto_bicicleta']
    when 'ready' then array['taller_lista_v4', 'taller_lista_v3', 'taller_lista_v2',
                            'taller_lista_v1', 'bicicleta_lista_retiro']
    when 'delivered' then array['taller_entregada_pdf_v2', 'taller_entregada_pdf_v1',
                                'taller_entregada_v2', 'taller_entregada_v1']
    when 'released' then array['taller_puede_retirar_v1']
    when 'quote_reminder' then array['taller_presupuesto_recordatorio_v1']
    when 'pickup_reminder' then array['taller_retiro_recordatorio_v1']
    when 'change_approval' then array['taller_cambio_aprobacion_v1']
    when 'change_notice' then array['taller_cambio_aviso_v1']
    when 'maintenance_reminder' then array['taller_mantencion_v1']
  end;
  v_name text;
begin
  foreach v_name in array coalesce(v_choices, array[]::text[])
  loop
    -- El PDF, sólo cuando el trabajo puede llevarlo.
    continue when v_name in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                             'taller_entregada_pdf_v1', 'taller_entregada_pdf_v2')
      and p_document_ready is not true;
    -- El mapa necesita el punto del taller.
    continue when v_name in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4',
                             'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1')
      and public.workshop_notice_location_internal(p_tenant_id) is null;
    -- «tu bicicleta está lista»: sólo cuando lo que dejó es una bici.
    continue when v_name = 'bicicleta_lista_retiro'
      and coalesce(p_intake_kind, 'bike') = 'component';
    if public.workshop_notice_template_usable_internal(p_tenant_id, v_name) then
      return v_name;
    end if;
  end loop;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_stale_reason_internal(p_kind text, p_job mechanic_jobs)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_status text := upper(btrim(coalesce(p_job.status, '')));
  v_completion boolean := false;
  v_delivery boolean := false;
begin
  if p_job.id is null or p_job.deleted_at is not null then
    return 'job_deleted';
  end if;
  select coalesce(status.triggers_completion, false), coalesce(status.triggers_delivery, false)
    into v_completion, v_delivery
    from public.job_statuses status
   where status.id = p_job.status_id
     and status.tenant_id = p_job.tenant_id;
  v_completion := public.workshop_notice_ready_status_internal(
    p_job.tenant_id, p_job.status_id, v_status, null, v_completion);
  v_delivery := coalesce(v_delivery, false) or v_status = 'ENTREGADO';

  if p_kind = 'received' then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'quote_ready' then
    -- Un trabajo en `quotation` decide su presupuesto en `quotation_status`;
    -- `approved_by_customer` se marca recién al pasar a `service`.
    if v_status <> 'ESPERANDO_APROBACION'
       or p_job.approved_by_customer is true
       or coalesce(p_job.quotation_status, '') in ('approved', 'rejected', 'expired') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'ready' then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'already_delivered';
    end if;
    if not v_completion then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'delivered' then
    if not v_delivery then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'released' then
    -- «Puede retirarla» (B6.1): mientras siga en Retiro sin servicio.
    if v_delivery then
      return 'already_delivered';
    end if;
    if v_status <> 'RETIRO_SIN_SERVICIO' then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'quote_reminder' then
    -- El presupuesto sigue por decidir y el trabajo no entró al taller: uno
    -- que ya se está trabajando tiene su sí, aunque no esté anotado.
    if p_job.approved_by_customer is true
       or coalesce(p_job.quotation_status, '') in ('approved', 'rejected', 'expired')
       or p_job.quotation_valid_until < clock_timestamp()
       or v_delivery
       or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO')
       or coalesce((
            select status.stage
              from public.job_statuses status
             where status.id = p_job.status_id
               and status.tenant_id = p_job.tenant_id
          ), '') not in ('recepcion', 'con_cliente') then
      return 'job_moved_on';
    end if;
  elsif p_kind in ('change_approval', 'change_notice') then
    -- Un cambio se pide o se cuenta mientras la bici sigue en el taller o
    -- esperando el retiro.
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'pickup_reminder' then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'already_delivered';
    end if;
    if not v_completion then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'maintenance_reminder' then
    -- El aviso que pidió: si la bicicleta ya volvió, no hay nada que avisar.
    if public.bike_in_workshop_internal(p_job.tenant_id, p_job.bike_id) then
      return 'bike_in_workshop';
    end if;
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.whatsapp_card_reply_internal(p_tenant_id uuid, p_conversation_id uuid, p_customer_id uuid, p_phone text, p_job_id uuid, p_kind text, p_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_first text;
  v_item text;
  v_text text;
  v_actor uuid;
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
  v_result jsonb;
  v_finished boolean;
begin
  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = p_tenant_id;
  select * into v_customer
    from public.customers customer
   where customer.id = p_customer_id and customer.tenant_id = p_tenant_id;
  v_first := public.customer_greeting_internal(v_customer);
  v_actor := public.workshop_notice_actor_internal(p_tenant_id, null, v_job.created_by);
  if v_job.id is null or v_first is null or v_actor is null
     or nullif(btrim(coalesce(p_phone, '')), '') is null then
    return null;
  end if;
  v_item := public.workshop_notice_item_internal(v_job);
  -- Aprobó con el trabajo ya terminado: no se le promete empezarlo.
  v_finished := upper(btrim(coalesce(v_job.status, ''))) = 'FINALIZADO';
  v_text := case p_kind
    when 'quote_approved' then case when v_finished then format(
      'Gracias, %s, quedó aprobado.', v_first) else format(
      'Gracias, %s, quedó aprobado. Ya nos ponemos manos a la obra con tu %s y te avisamos por aquí apenas terminemos.',
      v_first, v_item) end
    when 'question' then format(
      'Claro, %s. Cuéntanos tu consulta por aquí y te respondemos lo antes posible.',
      v_first)
    -- Los del presupuesto en dos toques, con el texto del lienzo aprobado
    -- (2026-12-02).
    when 'quote_approved_confirmed' then case when v_finished then format(
      'Listo, %s: quedó aprobado el presupuesto de %s.', v_first,
      public.workshop_notice_money_internal(public.workshop_notice_quote_total_internal(v_job)))
      else format(
      'Listo, %s: quedó aprobado el presupuesto de %s. Empezamos con tu %s y te avisamos por aquí apenas %s.',
      v_first,
      public.workshop_notice_money_internal(public.workshop_notice_quote_total_internal(v_job)),
      v_item,
      case when v_job.intake_kind = 'component' then 'terminemos' else 'esté lista' end) end
    -- B3.3: la respuesta al sí o al no de un cambio.
    when 'change_approved' then format(
      'Listo, %s: lo agregamos al trabajo de tu %s. Te avisamos por aquí apenas %s.',
      v_first, v_item,
      case when v_job.intake_kind = 'component' then 'terminemos' else 'esté lista' end)
    when 'change_declined' then format(
      'Entendido, %s: no lo hacemos. Seguimos con lo que ya estaba aprobado y te avisamos por aquí apenas %s.',
      v_first,
      case when v_job.intake_kind = 'component' then 'terminemos' else 'esté lista' end)
    when 'quote_deferred' then format(
      'Sin problema, %s. El presupuesto queda guardado tal cual; cuando lo tengas claro, lo apruebas desde el mismo mensaje, y si algo no te calza, lo conversamos por aquí.',
      v_first)
    -- El aviso de mantención que pide el cliente (20261218015000).
    when 'maintenance_accepted' then format(
      'Listo, %s: te escribimos en %s. Si más adelante prefieres que no, basta con decirlo por aquí.',
      v_first, public.maintenance_month_internal(p_tenant_id, v_job.bike_id))
    when 'maintenance_later' then format(
      'Sin problema, %s: te escribimos en %s.',
      v_first, public.maintenance_month_internal(p_tenant_id, v_job.bike_id))
    when 'maintenance_coming' then format('Perfecto, %s, te esperamos.', v_first)
    when 'maintenance_stopped' then format('Listo, %s: no te avisamos más por esto.', v_first)
  end;
  if v_text is null then
    return null;
  end if;

  begin
    perform set_config('request.jwt.claims', jsonb_build_object(
      'sub', v_actor, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_actor::text, true);
    v_result := public.enqueue_whatsapp_message_v1(jsonb_build_object(
      'conversationId', p_conversation_id,
      'phoneNumber', p_phone,
      'contactName', v_customer.name,
      'customerId', v_customer.id,
      'contextType', 'job',
      'contextId', v_job.id,
      'type', 'text',
      'text', v_text,
      'metadata', jsonb_build_object(
        'source', 'workshop_card_reply',
        'client_message_id', p_key,
        'card_reply_kind', p_kind,
        'job_id', v_job.id)));
    perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    return nullif(v_result->>'message_id', '')::uuid;
  exception when others then
    -- Una respuesta de cortesía nunca deshace el toque que la pidió.
    raise warning 'whatsapp_card_reply_internal(%): %', p_kind, sqlerrm;
    return null;
  end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_dispatch_whatsapp_internal(p_notice_id uuid, p_now timestamp with time zone, p_in_hours boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_reason text;
  v_template text;
  v_actor uuid;
  v_channel uuid;
  v_link text;
  v_code text;
  v_location jsonb;
  v_hours text;
  v_name text;
  v_greeting text;
  v_item text;
  v_number text;
  v_until text;
  v_params text[];
  v_caption text;
  v_components jsonb;
  v_binding jsonb;
  v_conversation uuid;
  v_result jsonb;
  v_message uuid;
  v_document_ready boolean := false;
  v_document_token text;
  v_total numeric;
  v_amount text;
  v_request jsonb;
  v_session_claims text;
  v_session_sub text;
  v_change_text text;
  v_change_amount text;
  v_ask_on date;
begin
  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = p_notice_id
     and notice.channel = 'whatsapp'
     and notice.state = 'pending'
   for update skip locked;
  if not found then
    return null;
  end if;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = v_notice.job_id and job.tenant_id = v_notice.tenant_id;
  v_reason := public.workshop_notice_stale_reason_internal(v_notice.kind, v_job);
  -- Un recordatorio se calla si el cliente escribió o dejó de recibir
  -- avisos después de armarlo (B6.2).
  if v_reason is null and v_notice.kind in ('quote_reminder', 'pickup_reminder') then
    v_reason := public.workshop_notice_reminder_hold_internal(
      v_notice.tenant_id, v_notice.kind, v_notice.source_id, p_now);
  end if;
  -- «Enviar presupuesto» (2026-12-03): lo pidió una persona, así que no
  -- depende de que el trabajo esté en «Esperando aprobación». Sí de que el
  -- presupuesto siga por decidir.
  if v_reason = 'job_moved_on' and v_notice.kind = 'quote_ready'
     and v_notice.requested_at is not null
     and v_job.approved_by_customer is not true
     and coalesce(v_job.quotation_status, '') not in ('approved', 'rejected', 'expired') then
    v_reason := null;
  end if;
  if v_reason is null then
    v_document_ready := public.workshop_notice_document_ready_internal(v_notice.kind, v_job);
    v_template := public.workshop_notice_template_v2_internal(
      v_notice.tenant_id, v_notice.kind, v_job.intake_kind, v_document_ready);
    -- El presupuesto en dos toques (2026-12-02), sólo donde está encendido
    -- y una vez que Meta aprobó la plantilla.
    if v_template in ('taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1')
       and public.workshop_quote_review_step_internal(v_notice.tenant_id, v_notice.recipient) then
      -- La v4 dice dónde está el PDF (dueño, 2026-12-02); mientras Meta la
      -- revisa, sale la v3.
      if public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v4') then
        v_template := 'taller_presupuesto_pdf_v4';
      elsif public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v3') then
        v_template := 'taller_presupuesto_pdf_v3';
      end if;
    end if;
    -- El comprobante le pregunta si quiere que le avisen cuando le toque la
    -- próxima mantención (20261218015000), donde está encendido.
    if v_template = 'taller_entregada_pdf_v2' then
      v_ask_on := public.maintenance_question_internal(v_notice, v_job);
      if v_ask_on is not null then
        v_template := 'taller_entregada_pdf_v3';
      end if;
    end if;
  end if;

  if v_reason is null and p_now >= v_notice.expires_at then
    v_reason := case when v_template is null then 'template_not_approved' else 'expired' end;
  end if;
  if v_reason is not null then
    update public.workshop_customer_notices
       set state = 'skipped', reason = v_reason, updated_at = clock_timestamp()
     where id = v_notice.id;
    return 'skipped';
  end if;
  -- De noche, o sin plantilla aprobada todavía: espera la siguiente pasada.
  -- Lo que pidió una persona sale a la hora que lo pide.
  if (not p_in_hours and v_notice.requested_at is null) or v_template is null then
    return 'pending';
  end if;

  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_job.tenant_id;
  v_name := nullif(btrim(coalesce(v_customer.name, '')), '');
  v_greeting := public.customer_greeting_internal(v_customer);
  v_actor := public.workshop_notice_actor_internal(v_notice.tenant_id, v_notice.actor_id, v_job.created_by);
  select channel.id into v_channel
    from public.whatsapp_channels channel
   where channel.tenant_id = v_notice.tenant_id and channel.is_active
   order by channel.created_at
   limit 1;

  v_reason := case
    when v_name is null then 'no_customer'
    when v_actor is null then 'no_actor'
    when v_channel is null then 'no_channel'
  end;

  if v_reason is null then
    v_number := coalesce(nullif(btrim(v_job.job_number), ''), 'de taller');
    v_item := public.workshop_notice_item_internal(v_job);
  end if;

  if v_reason is null and v_template in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4',
                                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
    v_location := public.workshop_notice_location_internal(v_notice.tenant_id);
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
    if v_location is null then
      v_reason := 'no_store_location';
    end if;
  elsif v_reason is null and v_template = 'taller_mantencion_v1' then
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
  end if;

  if v_reason is null
     and v_template in ('taller_entregada_v1', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                        'taller_entregada_pdf_v2', 'taller_entregada_pdf_v3') then
    select public.workshop_notice_date_internal(document.service_warranty_expires_at)
      into v_until
      from public.mechanic_job_delivery_documents document
     where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id;
    if v_until is null then
      select public.workshop_notice_date_internal(event.warranty_expires_at)
        into v_until
        from public.mechanic_job_delivery_events event
       where event.id = v_notice.source_id;
    end if;
    if v_until is null then
      v_reason := 'no_warranty';
    end if;
  end if;

  -- El link o el código, al final: cada uno deja un código de cuenta nuevo,
  -- y un aviso que no sale no debe dejar códigos sueltos.
  if v_reason is null then
    if v_template in ('taller_recibida_v1', 'taller_presupuesto_v1', 'taller_lista_v1', 'taller_entregada_v1') then
      v_link := public.workshop_notice_link_internal(v_job, v_notice.kind, v_actor);
      if v_link is null then
        v_reason := 'no_store_url';
      end if;
    elsif v_template in ('taller_recibida_v2', 'taller_presupuesto_v2', 'taller_lista_v2',
                         'taller_lista_v3', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                         'taller_recibida_v3', 'taller_lista_v4', 'taller_entregada_pdf_v2',
                         'taller_entregada_pdf_v3',
                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
      v_code := public.workshop_notice_claim_code_internal(v_job, v_notice.kind, v_actor);
      if v_code is null then
        v_reason := 'no_customer';
      end if;
    end if;
  end if;

  -- El PDF: el código de un solo uso con que la tienda lo dibuja al enviar.
  if v_reason is null and v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                                         'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4') then
    v_total := public.workshop_notice_quote_total_internal(v_job);
    v_amount := public.workshop_notice_money_internal(v_total);
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'quote');
  elsif v_reason is null and v_template in ('taller_entregada_pdf_v1', 'taller_entregada_pdf_v2',
                                            'taller_entregada_pdf_v3') then
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'delivery');
  elsif v_reason is null and v_template = 'taller_presupuesto_recordatorio_v1' then
    -- El recordatorio no dice el monto; la tarjeta del resumen sí lo lleva.
    v_total := public.workshop_notice_quote_total_internal(v_job);
  elsif v_reason is null and v_template in ('taller_cambio_aprobacion_v1', 'taller_cambio_aviso_v1') then
    -- Lo escribió quien pidió el cambio (B3.3): qué se encontró o se hizo,
    -- y la plata que se le dijo. El total con el cambio es el que aprueba
    -- «Sí, háganlo».
    v_change_text := nullif(btrim(coalesce(v_notice.details->>'description', '')), '');
    v_total := nullif(v_notice.details->>'total', '')::numeric;
    v_change_amount := public.workshop_notice_money_internal(case
      when v_template = 'taller_cambio_aprobacion_v1'
        then nullif(v_notice.details->>'amount', '')::numeric
      else v_total
    end);
    if v_change_text is null or v_total is null or v_change_amount is null then
      v_reason := 'no_change_details';
    end if;
  end if;

  if v_reason is null then
    -- Trato humano (2026-11-08): la bici o el componente en vez del número
    -- de trabajo, y el presupuesto sin el monto, que va en el PDF.
    if v_template = 'taller_recibida_v3' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Te iremos contando por aquí cómo va el trabajo, y si te surge cualquier duda, respóndenos en este mismo chat.',
        v_greeting, v_item);
    elsif v_template = 'taller_presupuesto_pdf_v4' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, en la parte de arriba de este mensaje te dejamos el presupuesto para tu %s: %s. Al tocar el PDF verás el detalle de cada trabajo. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v3' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s: %s, con el detalle de cada trabajo en el PDF. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v2' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s en el PDF adjunto. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos. Si está todo en orden, puedes aprobarlo directamente desde este mensaje.',
        v_greeting, v_item);
    elsif v_template = 'taller_lista_v4' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, terminamos el trabajo en tu %s y ya está todo listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_puede_retirar_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, tu %s ya está disponible para el retiro en el taller. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_presupuesto_recordatorio_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te escribimos por el presupuesto de tu %s que te enviamos hace unos días y que todavía está pendiente. Si tienes dudas o quieres ajustar algo, lo conversamos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_retiro_recordatorio_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, te recordamos que el trabajo de tu %s está terminado y listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_cambio_aprobacion_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, durante el servicio de tu %s encontramos %s. Este cambio tiene un valor de %s y necesitamos tu confirmación antes de hacerlo.',
        v_greeting, v_item, v_change_text, v_change_amount);
    elsif v_template = 'taller_cambio_aviso_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, hicimos un cambio en el servicio de tu %s y te lo contamos: %s. Con esto, el total queda en %s. Si tienes alguna duda, lo conversamos por aquí.',
        v_greeting, v_item, v_change_text, v_change_amount);
    elsif v_template = 'taller_entregada_pdf_v2' then
      v_params := array[v_greeting, v_item, v_until];
      v_caption := format(
        'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.',
        v_greeting, v_item, v_until);
    elsif v_template = 'taller_entregada_pdf_v3' then
      v_params := array[v_greeting, v_item, v_until, public.month_name_internal(v_ask_on)];
      v_caption := format(
        E'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.\n\n¿Quieres que te avisemos en %s, cuando le toque la próxima mantención?',
        v_greeting, v_item, v_until, public.month_name_internal(v_ask_on));
    elsif v_template = 'taller_mantencion_v1' then
      v_params := array[v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours];
      v_caption := format(
        'Hola %s, nos pediste que te avisáramos cuando a tu %s le tocara mantención, y ya llegó la fecha. %s. Puedes traerla %s. Si prefieres otro momento, respóndenos por aquí.',
        v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours);
    elsif v_template = 'taller_presupuesto_pdf_v1' then
      v_params := array[v_greeting, v_number, v_amount];
      v_caption := format(
        'Hola %s, te enviamos el presupuesto de tu trabajo %s por %s. ¿Lo apruebas?',
        v_greeting, v_number, v_amount);
    elsif v_template = 'taller_entregada_pdf_v1' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. Te dejamos tu comprobante; la garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v2' then
      v_params := array[v_greeting, v_item, v_number];
      v_caption := format(
        'Hola %s, recibimos tu %s. Tu número de trabajo es %s y te avisaremos por aquí cuando esté listo.',
        v_greeting, v_item, v_number);
    elsif v_template = 'taller_presupuesto_v2' then
      v_params := array[v_greeting, v_number];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Revísalo y respóndenos por aquí para aprobarlo o hacer una consulta.',
        v_greeting, v_number);
    elsif v_template = 'taller_lista_v3' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo. Puedes retirarlo %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_lista_v2' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar. Te esperamos %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_entregada_v2' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. La garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v1' then
      v_params := array[v_greeting, v_item, v_number, v_link];
      v_caption := format(
        'Hola %s, recibimos tu %s en Viñabike. Tu número de trabajo es %s y aquí puedes seguir su estado: %s Te avisaremos por este medio cuando esté listo.',
        v_greeting, v_item, v_number, v_link);
    elsif v_template = 'taller_presupuesto_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Puedes verlo aquí: %s Para aprobarlo o hacer una consulta, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_lista_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar en Viñabike. El detalle está aquí: %s Si necesitas coordinar el retiro, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_entregada_v1' then
      v_params := array[v_greeting, v_number, v_until, v_link];
      v_caption := format(
        'Hola %s, gracias por retirar tu trabajo %s. La garantía del servicio vale hasta el %s y tu comprobante está aquí: %s Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until, v_link);
    elsif v_template = 'seguimiento_presupuesto_bicicleta' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, necesitamos tu respuesta sobre un presupuesto o aprobación pendiente en %s. Responde este mensaje para continuar.',
        v_greeting, 'Viñabike');
    elsif v_template = 'bicicleta_lista_retiro' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, tu bicicleta está lista para retiro en %s. Responde este mensaje si necesitas coordinar algo.',
        v_greeting, 'Viñabike');
    end if;

    v_components := jsonb_build_array(jsonb_build_object(
      'type', 'body',
      'parameters', (
        select jsonb_agg(jsonb_build_object('type', 'text', 'text', value) order by ord)
          from unnest(v_params) with ordinality as param(value, ord)
      )));
    if v_location is not null then
      v_components := jsonb_build_array(jsonb_build_object(
        'type', 'header',
        'parameters', jsonb_build_array(jsonb_build_object(
          'type', 'location', 'location', v_location)))) || v_components;
    end if;
    if v_code is not null then
      v_components := v_components || jsonb_build_array(jsonb_build_object(
        'type', 'button',
        'sub_type', 'url',
        -- En el que pregunta, «Sí, avísame» va primero.
        'index', case when v_template = 'taller_entregada_pdf_v3' then '1' else '0' end,
        'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_code))));
    end if;
  end if;

  if v_reason is null then
    -- La sesión de quien llamó se guarda y vuelve tal como estaba.
    v_session_claims := current_setting('request.jwt.claims', true);
    v_session_sub := current_setting('request.jwt.claim.sub', true);
    begin
      -- Como quien hizo el cambio: la cola, la conversación y la bandeja
      -- aplican sus reglas de equipo y de tienda a esa persona.
      perform set_config('request.jwt.claims', jsonb_build_object(
        'sub', v_actor, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_actor::text, true);

      v_binding := public.ensure_whatsapp_conversation_binding(
        p_tenant_id => v_notice.tenant_id,
        p_channel_id => v_channel,
        p_wa_id => v_notice.recipient,
        p_phone_number => v_notice.recipient,
        p_contact_name => v_name,
        p_customer_id => v_customer.id,
        p_context_type => 'job',
        p_context_id => v_job.id,
        p_conversation_id => null);
      v_conversation := (v_binding->>'conversation_id')::uuid;

      v_request := jsonb_build_object(
        'conversationId', v_conversation,
        'phoneNumber', v_notice.recipient,
        'contactName', v_name,
        'customerId', v_customer.id,
        'contextType', 'job',
        'contextId', v_job.id,
        'type', 'template',
        'templateName', v_template,
        'templateLanguage', 'es_CL',
        'caption', v_caption,
        'templateComponents', v_components,
        'metadata', jsonb_build_object(
          'source', 'workshop_notice',
          -- Un reenvío es otro mensaje: lleva su número de intento para
          -- no chocar con la clave del anterior.
          'client_message_id', 'workshop-notice:' || v_notice.id
            || case when v_notice.attempt_count > 0
                 then ':' || v_notice.attempt_count else '' end,
          'greeting_name_source', 'contact_preference',
          'template_purpose', 'workshop_' || v_notice.kind,
          'template_name', v_template,
          'template_language', 'es_CL',
          'message_category', 'utility',
          'workshop_notice_id', v_notice.id,
          'job_id', v_job.id));
      if v_document_token is not null then
        v_request := v_request || jsonb_build_object('templateDocumentToken', v_document_token);
      end if;
      -- «Aprobar presupuesto» aprueba de verdad: whatsapp-send verifica el
      -- trabajo, pone la clave de un solo uso en la respuesta rápida y deja
      -- la tarjeta del presupuesto en la conversación
      -- (`apply_whatsapp_job_action`).
      -- En la v3, «Revisar y aprobar» pide el resumen (`review_quote`).
      -- El recordatorio del presupuesto lleva el mismo «Revisar y aprobar».
      if v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                        'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                        'taller_presupuesto_recordatorio_v1') then
        v_request := v_request || jsonb_build_object(
          'actionType', case when v_template in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                                                 'taller_presupuesto_recordatorio_v1')
            then 'review_quote' else 'approve_quote' end,
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          'amount', v_total);
      end if;
      -- «Sí, háganlo» y «No, gracias» llevan su clave (B3.3); el monto de la
      -- tarjeta es el total con el cambio, el que queda aprobado.
      if v_template = 'taller_cambio_aprobacion_v1' then
        v_request := v_request || jsonb_build_object(
          'actionType', 'approve_change',
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          'amount', v_total);
      end if;
      v_result := public.enqueue_whatsapp_message_v1(v_request);
      v_message := nullif(v_result->>'message_id', '')::uuid;
      if v_message is null then
        v_reason := 'send_not_accepted';
      end if;
    exception when others then
      v_reason := left('send_failed: ' || sqlerrm, 280);
    end;
    perform set_config('request.jwt.claims', coalesce(v_session_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_session_sub, ''), true);
  end if;

  if v_message is not null then
    update public.workshop_customer_notices
       set state = 'sent', sent_at = clock_timestamp(), template_name = v_template,
           message_id = v_message, attempt_count = attempt_count + 1,
           reason = null, updated_at = clock_timestamp(),
           -- Lo que se le preguntó, tal cual, y para cuándo: es lo que acepta
           -- al tocar «Sí, avísame».
           details = case when v_ask_on is null then details
             else coalesce(details, '{}'::jsonb) || jsonb_build_object(
               'maintenance_on', v_ask_on, 'maintenance_question', v_caption) end
     where id = v_notice.id;
    return 'sent';
  end if;

  update public.workshop_customer_notices
     set state = case when v_reason like 'send_%' then 'failed' else 'skipped' end,
         reason = v_reason, template_name = v_template,
         attempt_count = attempt_count + 1, updated_at = clock_timestamp()
   where id = v_notice.id;
  return case when v_reason like 'send_%' then 'failed' else 'skipped' end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_workshop_customer_notices_v1(p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare
  v_local_hour integer := extract(hour from (p_now at time zone 'America/Santiago'))::integer;
  v_in_hours boolean := v_local_hour >= 9 and v_local_hour < 21;
  v_tenant record;
  v_source record;
  v_notice record;
  v_state text;
  v_created integer := 0;
  v_sent integer := 0;
  v_skipped integer := 0;
  v_waiting integer := 0;
begin
  for v_tenant in
    select tenant.id as tenant_id, settings.started_at, settings.email_enabled, settings.whatsapp_enabled
      from public.tenants tenant
      cross join lateral public.workshop_notice_settings_internal(tenant.id) settings
     where settings.started_at is not null
  loop
    for v_source in
      select 'received'::text as kind, creation.job_id, creation.id as source_id,
             creation.completed_at as source_at, creation.created_by as actor_id
        from public.mechanic_job_creations creation
       where creation.tenant_id = v_tenant.tenant_id
         and creation.job_id is not null
         and creation.completed_at >= v_tenant.started_at
         and creation.completed_at > p_now - interval '12 hours'
         and creation.completed_at <= p_now
      union all
      select case
               when transition.to_status = 'ESPERANDO_APROBACION' then 'quote_ready'
               when upper(btrim(transition.to_status)) = 'RETIRO_SIN_SERVICIO' then 'released'
               else 'ready'
             end,
             transition.job_id, transition.id, transition.occurred_at, transition.actor_user_id
        from public.mechanic_job_status_transitions transition
       where transition.tenant_id = v_tenant.tenant_id
         and transition.occurred_at >= v_tenant.started_at
         and transition.occurred_at > p_now - interval '12 hours'
         and transition.occurred_at <= p_now
         and transition.from_status is distinct from transition.to_status
         and (
           transition.to_status = 'ESPERANDO_APROBACION'
           or upper(btrim(coalesce(transition.to_status, ''))) = 'RETIRO_SIN_SERVICIO'
           or (
             public.workshop_notice_ready_status_internal(
               transition.tenant_id, transition.to_status_id, transition.to_status,
               transition.to_stage, transition.to_triggers_completion)
             and not transition.to_triggers_delivery
           )
         )
      union all
      select 'delivered', delivery.job_id, delivery.id, delivery.occurred_at, delivery.actor_id
        from public.mechanic_job_delivery_events delivery
       where delivery.tenant_id = v_tenant.tenant_id
         and delivery.event_kind = 'delivered'
         and delivery.source = 'status_transition'
         and delivery.occurred_at >= v_tenant.started_at
         and delivery.occurred_at > p_now - interval '12 hours'
         and delivery.occurred_at <= p_now
    loop
      -- Lo ya anotado se salta sin escribir.
      continue when not (v_tenant.email_enabled or v_tenant.whatsapp_enabled)
        or (
          select count(*) from public.workshop_customer_notices notice
           where notice.tenant_id = v_tenant.tenant_id
             and notice.job_id = v_source.job_id
             and notice.kind = v_source.kind
             -- Un aviso omitido porque el trabajo siguió de largo no cuenta
             -- cuando el momento vuelve a pasar después (B6.1).
             and not public.workshop_notice_rearms_internal(
               notice.kind, notice.state, notice.reason, notice.source_at, v_source.source_at)
        ) >= (v_tenant.email_enabled::integer + v_tenant.whatsapp_enabled::integer);
      v_created := v_created + public.workshop_notice_enqueue_internal(
        v_tenant.tenant_id, v_source.job_id, v_source.kind, v_source.source_id,
        v_source.source_at, v_source.actor_id, v_tenant.email_enabled, v_tenant.whatsapp_enabled);
    end loop;

    -- Los recordatorios que vencieron (B6.2). En sombra se anotan sin salir.
    if v_tenant.whatsapp_enabled then
      v_created := v_created + public.workshop_notice_remind_internal(v_tenant.tenant_id, p_now);
      -- El aviso de mantención que pidió el cliente (20261218015000).
      v_created := v_created + public.maintenance_remind_internal(v_tenant.tenant_id, p_now);
    end if;

    -- WhatsApp apagado (o sin canal): lo que estaba por salir no sale.
    if not v_tenant.whatsapp_enabled then
      with off as (
        update public.workshop_customer_notices notice
           set state = 'skipped', reason = 'channel_off', updated_at = clock_timestamp()
         where notice.tenant_id = v_tenant.tenant_id
           and notice.channel = 'whatsapp'
           and notice.state = 'pending'
        returning 1
      )
      select v_skipped + count(*) into v_skipped from off;
      continue;
    end if;

    for v_notice in
      select notice.id
        from public.workshop_customer_notices notice
       where notice.tenant_id = v_tenant.tenant_id
         and notice.channel = 'whatsapp'
         and notice.state = 'pending'
         and notice.available_at <= p_now
       order by notice.available_at
       limit 50
    loop
      -- Si una persona ya le dijo que está lista, ese mensaje es el aviso
      -- (20261216080000).
      if public.workshop_notice_told_by_person_internal(v_notice.id, p_now) then
        v_sent := v_sent + 1;
        continue;
      end if;
      v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, p_now, v_in_hours);
      if v_state = 'sent' then
        v_sent := v_sent + 1;
      elsif v_state in ('skipped', 'failed') then
        v_skipped := v_skipped + 1;
      elsif v_state = 'pending' then
        v_waiting := v_waiting + 1;
      end if;
    end loop;
  end loop;

  return jsonb_build_object(
    'created', v_created,
    'whatsapp_sent', v_sent,
    'skipped', v_skipped,
    'waiting', v_waiting,
    'in_hours', v_in_hours);
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notices_next_due_internal(p_now timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select least(
    (select min(case
                  when notice.requested_at is not null then greatest(notice.available_at, p_now)
                  else least(
                    public.workshop_notice_hours_at_internal(greatest(notice.available_at, p_now)),
                    greatest(notice.expires_at, p_now))
                end)
       from public.workshop_customer_notices notice
      where notice.channel = 'whatsapp'
        and notice.state = 'pending'),
    (select min(due.due_at)
       from public.workshop_notice_reminders_due_internal(
              null, p_now - interval '12 hours', 'infinity') due),
    (select min(greatest(due.due_at, p_now))
       from public.maintenance_due_internal(null, 'infinity') due));
$function$;

-- Al pedirlo o correrlo cambia cuándo tiene que volver la pasada.
drop trigger if exists work_wake_maintenance on public.maintenance_reminders;
create trigger work_wake_maintenance after insert or update of state, due_on on public.maintenance_reminders
  for each row execute function public.work_wake_from_row('workshop_notices');

-- ---------------------------------------------------------------------------
-- 7. En la ficha de la bicicleta
-- ---------------------------------------------------------------------------

create or replace function public.bike_maintenance_reminder_v1(p_bike_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_bike public.bikes%rowtype;
  v_customer public.customers%rowtype;
  v_delivered date;
  v_reminder public.maintenance_reminders%rowtype;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'maintenance_reminder_forbidden';
  end if;
  select * into v_bike from public.bikes bike where bike.id = p_bike_id and bike.tenant_id = v_tenant;
  if not found then raise exception using errcode = 'P0002', message = 'bike_not_found'; end if;
  select * into v_customer from public.customers customer where customer.id = v_bike.customer_id and customer.tenant_id = v_tenant;
  select (max(event.occurred_at) at time zone public.workshop_time_zone_internal(v_tenant))::date into v_delivered
    from public.mechanic_job_delivery_events event
    join public.mechanic_jobs job on job.id = event.job_id and job.tenant_id = event.tenant_id
   where event.tenant_id = v_tenant and event.event_kind = 'delivered' and job.bike_id = v_bike.id and job.deleted_at is null;
  select * into v_reminder from public.maintenance_reminders reminder
   where reminder.tenant_id = v_tenant and reminder.bike_id = v_bike.id
   order by reminder.state = 'waiting' desc, reminder.created_at desc limit 1;
  return jsonb_strip_nulls(jsonb_build_object(
    -- Sin celular, sin una entrega o apagado, no hay nada que ofrecer.
    'can_ask', v_customer.id is not null and v_delivered is not null
      and coalesce(public.normalize_whatsapp_phone(v_customer.phone) ~ '^569[0-9]{8}$', false)
      and public.maintenance_reminder_on_internal(v_tenant, v_customer.phone),
    'suggested_on', greatest((v_delivered + interval '6 months')::date, current_date + 30),
    'state', v_reminder.state,
    'due_on', v_reminder.due_on,
    'asked_via', v_reminder.asked_via,
    'asked_at', v_reminder.asked_at,
    'closed_reason', v_reminder.closed_reason,
    'sent_at', (select notice.sent_at from public.workshop_customer_notices notice where notice.id = v_reminder.notice_id)));
end;
$function$;

create or replace function public.set_bike_maintenance_reminder_v1(p_bike_id uuid, p_on boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_now jsonb := public.bike_maintenance_reminder_v1(p_bike_id);
  v_bike public.bikes%rowtype;
begin
  select * into v_bike from public.bikes bike where bike.id = p_bike_id and bike.tenant_id = v_tenant;
  if p_on is null then
    raise exception using errcode = '22023', message = 'maintenance_reminder_invalid';
  end if;
  if not p_on then
    perform public.maintenance_stop_internal(v_tenant, v_bike.customer_id, v_bike.id, 'person');
  elsif v_now->>'state' is distinct from 'waiting' then
    if (v_now->>'can_ask')::boolean is not true then
      raise exception using errcode = '23514', message = 'maintenance_reminder_not_available';
    end if;
    insert into public.maintenance_reminders (
      tenant_id, customer_id, bike_id, job_id, due_on, asked_via, asked_text, noted_by
    )
    select v_tenant, v_bike.customer_id, v_bike.id, job.id, (v_now->>'suggested_on')::date, 'person', 'Lo pidió en el taller', auth.uid()
      from public.mechanic_jobs job
      join public.mechanic_job_delivery_events event on event.job_id = job.id and event.tenant_id = job.tenant_id and event.event_kind = 'delivered'
     where job.tenant_id = v_tenant and job.bike_id = v_bike.id and job.deleted_at is null
     order by event.occurred_at desc limit 1
    on conflict (tenant_id, bike_id) where state = 'waiting' do nothing;
  end if;
  return public.bike_maintenance_reminder_v1(p_bike_id);
end;
$function$;

revoke all on function public.maintenance_reminder_on_internal(uuid, text) from public, anon, authenticated;
revoke all on function public.maintenance_on_internal(uuid, date) from public, anon, authenticated;
revoke all on function public.bike_in_workshop_internal(uuid, uuid) from public, anon, authenticated;
revoke all on function public.maintenance_month_internal(uuid, uuid) from public, anon, authenticated;
revoke all on function public.maintenance_last_time_internal(public.mechanic_jobs) from public, anon, authenticated;
revoke all on function public.maintenance_question_internal(public.workshop_customer_notices, public.mechanic_jobs) from public, anon, authenticated;
revoke all on function public.maintenance_stop_internal(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.maintenance_says_stop_internal(text) from public, anon, authenticated;
revoke all on function public.maintenance_answer_v1() from public, anon, authenticated;
revoke all on function public.maintenance_due_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.maintenance_remind_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.bike_maintenance_reminder_v1(uuid) from public, anon;
revoke all on function public.set_bike_maintenance_reminder_v1(uuid, boolean) from public, anon;
grant execute on function public.bike_maintenance_reminder_v1(uuid) to authenticated, service_role;
grant execute on function public.set_bike_maintenance_reminder_v1(uuid, boolean) to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
