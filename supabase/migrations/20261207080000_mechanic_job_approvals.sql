-- B1.1 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- la aprobación del cliente como un solo hecho, con su prueba (R-25).
--
-- Hoy la aprobación vive en cuatro lugares y «aprobado» mezcla el sí del
-- cliente con el candado de los precios: quotation_status = 'approved' congela
-- las líneas, así que el taller lo deja pendiente hasta facturar. Este bloque
-- es aditivo:
--   - el hecho mechanic_job_approvals, que no congela nada;
--   - su comando (interno para WhatsApp y el enlace, y uno para el ERP);
--   - deshacer y la lectura por trabajo;
--   - el relleno con las aprobaciones reales que ya hay: el botón de WhatsApp
--     y el sí escrito que registró la revisión de Claude.
-- Ningún camino escribe aquí todavía (B1.2) y nada lo lee para decidir.
-- «Aprobar y facturar» no es un sí del cliente y no se rellena.

create table if not exists public.mechanic_job_approvals (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  scope text not null default 'quote'
    check (scope in ('quote', 'change')),
  channel text not null
    check (channel in (
      'whatsapp_button', 'whatsapp_text', 'in_person', 'phone',
      'workshop', 'customer_link'
    )),
  approved_total numeric,
  snapshot jsonb not null default '{}'::jsonb,
  evidence jsonb not null default '{}'::jsonb,
  note text,
  actor_id uuid,
  approved_at timestamptz not null default clock_timestamp(),
  created_at timestamptz not null default clock_timestamp(),
  undone_at timestamptz,
  undone_by uuid,
  undo_reason text,
  operation_key text not null,
  constraint mechanic_job_approvals_operation_key_key
    unique (tenant_id, operation_key),
  constraint mechanic_job_approvals_undo_check
    check (undone_at is not null or (undone_by is null and undo_reason is null))
);

comment on table public.mechanic_job_approvals is
  'La aprobación del cliente: canal, monto aprobado, foto del trabajo y prueba. No congela nada; se deshace, no se edita.';

create index if not exists mechanic_job_approvals_job_idx
  on public.mechanic_job_approvals (tenant_id, job_id, approved_at desc);

alter table public.mechanic_job_approvals enable row level security;

drop policy if exists mechanic_job_approvals_select on public.mechanic_job_approvals;
create policy mechanic_job_approvals_select
  on public.mechanic_job_approvals
  for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));

revoke all on public.mechanic_job_approvals from anon;
revoke insert, update, delete, truncate on public.mechanic_job_approvals from authenticated;
grant select on public.mechanic_job_approvals to authenticated;

-- Una aprobación es prueba: no se edita. Se deshace una vez y se registra otra.
create or replace function public.mechanic_job_approvals_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.undone_at is not null then
    raise exception 'La aprobación ya está deshecha.' using errcode = '23514';
  end if;
  if (new.tenant_id, new.job_id, new.scope, new.channel, new.approved_total,
      new.snapshot, new.evidence, new.note, new.actor_id, new.approved_at,
      new.created_at, new.operation_key)
     is distinct from
     (old.tenant_id, old.job_id, old.scope, old.channel, old.approved_total,
      old.snapshot, old.evidence, old.note, old.actor_id, old.approved_at,
      old.created_at, old.operation_key) then
    raise exception 'Una aprobación no se edita: se deshace y se registra otra.'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_mechanic_job_approvals_guard on public.mechanic_job_approvals;
create trigger trg_mechanic_job_approvals_guard
  before update on public.mechanic_job_approvals
  for each row execute function public.mechanic_job_approvals_guard();

create or replace function public.mechanic_job_approval_channel_label(p_channel text)
returns text
language sql
immutable
set search_path = public
as $$
  select case p_channel
    when 'whatsapp_button' then 'WhatsApp'
    when 'whatsapp_text' then 'WhatsApp escrito'
    when 'in_person' then 'En persona'
    when 'phone' then 'Por teléfono'
    when 'workshop' then 'Autorización del taller'
    when 'customer_link' then 'Enlace del cliente'
    else p_channel
  end
$$;

create or replace function public.mechanic_job_approval_json_internal(
  p_row public.mechanic_job_approvals
)
returns jsonb
language sql
immutable
set search_path = public
as $$
  select jsonb_build_object(
    'approval_id', p_row.id,
    'job_id', p_row.job_id,
    'scope', p_row.scope,
    'channel', p_row.channel,
    'approved_total', p_row.approved_total,
    'approved_at', p_row.approved_at,
    'actor_id', p_row.actor_id,
    'note', p_row.note,
    'undone_at', p_row.undone_at
  )
$$;

-- El comando. Lo llaman los caminos de la base (WhatsApp, el enlace del
-- cliente) y el comando del ERP de abajo. No toca el estado ni el presupuesto
-- del trabajo: aprobar no congela.
create or replace function public.register_mechanic_job_approval_internal(
  p_job_id uuid,
  p_channel text,
  p_scope text default 'quote',
  p_approved_total numeric default null,
  p_evidence jsonb default '{}'::jsonb,
  p_note text default null,
  p_actor_id uuid default null,
  p_approved_at timestamptz default null,
  p_operation_key text default null,
  p_write_timeline boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_row public.mechanic_job_approvals%rowtype;
  v_channel text := lower(btrim(coalesce(p_channel, '')));
  v_scope text := lower(btrim(coalesce(p_scope, 'quote')));
  v_key text := coalesce(nullif(btrim(coalesce(p_operation_key, '')), ''), gen_random_uuid()::text);
  v_total numeric;
begin
  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null
  for update;
  if not found then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;

  select * into v_row
  from public.mechanic_job_approvals
  where tenant_id = v_job.tenant_id
    and operation_key = v_key;
  if found then
    if v_row.job_id <> v_job.id then
      raise exception 'La clave de operación ya pertenece a otra aprobación.'
        using errcode = '23505';
    end if;
    return public.mechanic_job_approval_json_internal(v_row)
      || jsonb_build_object('duplicate', true);
  end if;

  if v_channel not in (
    'whatsapp_button', 'whatsapp_text', 'in_person', 'phone',
    'workshop', 'customer_link'
  ) then
    raise exception 'Canal de aprobación inválido: %', p_channel using errcode = '22023';
  end if;
  if v_scope not in ('quote', 'change') then
    raise exception 'Alcance de aprobación inválido: %', p_scope using errcode = '22023';
  end if;

  v_total := coalesce(p_approved_total, v_job.total_cost);

  insert into public.mechanic_job_approvals (
    tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
    note, actor_id, approved_at, operation_key
  ) values (
    v_job.tenant_id,
    v_job.id,
    v_scope,
    v_channel,
    v_total,
    coalesce(public.mechanic_job_quotation_content_snapshot(v_job.id), '{}'::jsonb),
    coalesce(p_evidence, '{}'::jsonb),
    nullif(btrim(coalesce(p_note, '')), ''),
    p_actor_id,
    coalesce(p_approved_at, clock_timestamp()),
    v_key
  )
  returning * into v_row;

  if p_write_timeline then
    insert into public.mechanic_job_timeline (
      job_id, tenant_id, event_type, new_value, description, created_by, created_at
    ) values (
      v_job.id,
      v_job.tenant_id,
      'approved',
      v_row.channel,
      'Aprobado · ' || public.mechanic_job_approval_channel_label(v_row.channel)
        || coalesce(' · $' || replace(to_char(v_row.approved_total, 'FM999,999,999,990'), ',', '.'), ''),
      p_actor_id,
      v_row.approved_at
    );
  end if;

  return public.mechanic_job_approval_json_internal(v_row)
    || jsonb_build_object('duplicate', false);
end;
$$;

revoke all on function public.register_mechanic_job_approval_internal(
  uuid, text, text, numeric, jsonb, text, uuid, timestamptz, text, boolean
) from public, anon, authenticated;

-- Desde el ERP: en persona, por teléfono, un «aceptado» escrito que leyó la
-- persona, o la autorización del taller. El botón de WhatsApp y el enlace del
-- cliente sólo entran por sus caminos de la base.
create or replace function public.register_mechanic_job_approval_v1(
  p_job_id uuid,
  p_channel text,
  p_note text default null,
  p_operation_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_channel text := lower(btrim(coalesce(p_channel, '')));
begin
  if v_channel not in ('in_person', 'phone', 'whatsapp_text', 'workshop') then
    raise exception 'Desde el ERP la aprobación se registra en persona, por teléfono, por WhatsApp escrito o como autorización del taller.'
      using errcode = '22023';
  end if;
  select tenant_id into v_tenant
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if v_tenant is null then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);

  return public.register_mechanic_job_approval_internal(
    p_job_id, v_channel, 'quote', null, '{}'::jsonb, p_note, auth.uid(),
    null, p_operation_key, true
  );
end;
$$;

revoke all on function public.register_mechanic_job_approval_v1(uuid, text, text, text)
  from public, anon;
grant execute on function public.register_mechanic_job_approval_v1(uuid, text, text, text)
  to authenticated;

-- Deshacer deja su propia línea en el historial. La app la mostrará con su
-- nombre desde B1.4; antes de eso nada llama a deshacer.
alter table public.mechanic_job_timeline
  drop constraint if exists mechanic_job_timeline_event_type_check;
alter table public.mechanic_job_timeline
  add constraint mechanic_job_timeline_event_type_check
  check (event_type = any (array[
    'created', 'status_changed', 'assigned', 'diagnosis_added', 'parts_added',
    'labor_added', 'photo_added', 'note_added', 'approved', 'invoiced', 'paid',
    'completed', 'delivered', 'approval_undone'
  ]));

create or replace function public.undo_mechanic_job_approval_v1(
  p_approval_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_row public.mechanic_job_approvals%rowtype;
begin
  select * into v_row
  from public.mechanic_job_approvals
  where id = p_approval_id
  for update;
  if not found then
    raise exception 'Aprobación no encontrada.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_row.tenant_id);

  if v_row.undone_at is not null then
    return public.mechanic_job_approval_json_internal(v_row)
      || jsonb_build_object('duplicate', true);
  end if;

  update public.mechanic_job_approvals
  set undone_at = clock_timestamp(),
      undone_by = auth.uid(),
      undo_reason = nullif(btrim(coalesce(p_reason, '')), '')
  where id = v_row.id
  returning * into v_row;

  insert into public.mechanic_job_timeline (
    job_id, tenant_id, event_type, old_value, description, created_by, created_at
  ) values (
    v_row.job_id,
    v_row.tenant_id,
    'approval_undone',
    v_row.channel,
    'Aprobación deshecha' || coalesce(' · ' || v_row.undo_reason, ''),
    v_row.undone_by,
    v_row.undone_at
  );

  return public.mechanic_job_approval_json_internal(v_row)
    || jsonb_build_object('duplicate', false);
end;
$$;

revoke all on function public.undo_mechanic_job_approval_v1(uuid, text) from public, anon;
grant execute on function public.undo_mechanic_job_approval_v1(uuid, text) to authenticated;

-- La lectura: la última aprobación vigente de cada trabajo, contra su total
-- de hoy. Con los permisos de quien lee.
create or replace function public.mechanic_job_approval_states_v1(p_job_ids uuid[])
returns table (
  job_id uuid,
  approval_id uuid,
  channel text,
  approved_total numeric,
  approved_at timestamptz,
  actor_id uuid,
  current_total numeric,
  difference numeric
)
language sql
stable
security invoker
set search_path = public
as $$
  select
    job.id,
    approval.id,
    approval.channel,
    approval.approved_total,
    approval.approved_at,
    approval.actor_id,
    job.total_cost,
    case
      when approval.id is null or approval.approved_total is null then null
      else coalesce(job.total_cost, 0) - approval.approved_total
    end
  from public.mechanic_jobs job
  left join lateral (
    select a.*
    from public.mechanic_job_approvals a
    where a.tenant_id = job.tenant_id
      and a.job_id = job.id
      and a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ) approval on true
  where job.id = any(p_job_ids)
    and job.deleted_at is null
$$;

revoke all on function public.mechanic_job_approval_states_v1(uuid[]) from public, anon;
grant execute on function public.mechanic_job_approval_states_v1(uuid[]) to authenticated;

-- Relleno 1: el botón «Aprobar presupuesto» de WhatsApp. El evento guarda el
-- mensaje del cliente; la tarjeta a la que respondió guarda el monto que vio.
insert into public.mechanic_job_approvals (
  tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
  actor_id, approved_at, operation_key
)
select
  event.tenant_id,
  event.job_id,
  'quote',
  'whatsapp_button',
  case
    when card.metadata->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
      then (card.metadata->>'amount')::numeric
  end,
  '{}'::jsonb,
  jsonb_strip_nulls(jsonb_build_object(
    'backfill', true,
    'mode_event_id', event.id,
    'inbound_message_id', reply.id,
    'card_message_id', card.id
  )),
  null,
  event.occurred_at,
  'backfill:mode_event:' || event.id
from public.mechanic_job_mode_events event
join public.mechanic_jobs job
  on job.id = event.job_id
 and job.tenant_id = event.tenant_id
left join public.messages reply
  on reply.tenant_id = event.tenant_id
 and reply.external_provider = 'whatsapp'
 and reply.external_message_id = substring(event.reason from '\((wamid\.[^)]+)\)')
left join public.messages card
  on card.tenant_id = event.tenant_id
 and card.external_provider = 'whatsapp'
 and card.external_message_id = reply.metadata #>> '{whatsapp_job_action,reply_to_external_message_id}'
where event.event_type = 'quotation_status_changed'
  and event.to_quotation_status = 'approved'
  and event.reason like 'Cotización aprobada por cliente vía WhatsApp (%'
on conflict (tenant_id, operation_key) do nothing;

-- Relleno 2: el sí escrito que aplicó la revisión de Claude. El monto es el
-- de la última tarjeta de presupuesto del trabajo antes del mensaje.
do $backfill$
begin
  if to_regclass('public.chat_review_actions') is null then
    return;
  end if;
  execute $sql$
    insert into public.mechanic_job_approvals (
      tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
      actor_id, approved_at, operation_key
    )
    select
      action.tenant_id,
      action.job_id,
      'quote',
      'whatsapp_text',
      (
        select case
          when card.metadata->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
            then (card.metadata->>'amount')::numeric
        end
        from public.messages card
        where card.tenant_id = action.tenant_id
          and card.conversation_id = action.conversation_id
          and card.type = 'action_request'
          and coalesce(nullif(card.metadata->>'target_id', ''), nullif(card.metadata->>'jobId', ''))
            = action.job_id::text
          and card.created_at <= coalesce(said.at, action.created_at)
        order by card.created_at desc
        limit 1
      ),
      '{}'::jsonb,
      jsonb_build_object(
        'backfill', true,
        'chat_review_action_id', action.id,
        'quote', action.quote,
        'evidence_message_ids', to_jsonb(action.evidence_message_ids)
      ),
      action.applied_by,
      coalesce(said.at, action.applied_at, action.created_at),
      'backfill:chat_review:' || action.id
    from public.chat_review_actions action
    join public.mechanic_jobs job
      on job.id = action.job_id
     and job.tenant_id = action.tenant_id
    left join lateral (
      select min(m.created_at) as at
      from public.messages m
      where m.tenant_id = action.tenant_id
        and m.id = any(action.evidence_message_ids)
    ) said on true
    where action.kind = 'quote_approval'
      and action.state = 'applied'
      and action.undone_at is null
    on conflict (tenant_id, operation_key) do nothing
  $sql$;
end
$backfill$;
