-- Claude también toma cosas de «Hoy»: arma un presupuesto o deja escrita una respuesta, y una persona lo aprueba.
--
-- En «Pasar a…» Claude es uno más del equipo, sólo en lo que de verdad puede armar:
--
--   · el presupuesto de un trabajo que dice qué quiere el cliente. Elige entre los servicios del taller y los repuestos que calzan con esa
--     bicicleta, mirando cómo se cobraron trabajos parecidos. El precio lo pone la base; Claude nunca lo escribe.
--   · la respuesta a un cliente, la misma de la ficha de «Hoy» (20261231128000).
--
-- Lo que necesita mirar la bicicleta no lo toma: dice «falta revisarla». La fila queda en su lugar mientras lo arma y vuelve lista para
-- aprobar, con lo que le faltó saber. Nada sale ni se guarda en el trabajo hasta que una persona lo agrega, con su nombre, y se deshace.
--
-- Interruptor: `company_settings.today_claude_mode` = `on`; sin fila, apagado. La app de prueba lo ve igual (20261231209000).
--
-- Contrato: docs/architecture/hoy-cada-fila.md. Prueba: supabase/tests/claude_takes_a_thing.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231218000_claude_takes_a_thing.sql.

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

-- 1. Lo que Claude tiene ----------------------------------------------------------------------------------------------------------------

create table public.today_claude_work (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  -- La fila de «Hoy».
  item_key text not null check (char_length(item_key) between 3 and 200),
  kind text not null check (kind in ('quote', 'reply')),
  job_id uuid references public.mechanic_jobs(id) on delete cascade,
  conversation_id uuid references public.conversations(id) on delete cascade,
  reply_id uuid references public.chat_after_hours_replies(id) on delete cascade,
  asked_by uuid not null,
  note text check (char_length(note) <= 300),
  state text not null default 'working' check (state in ('working', 'ready', 'failed', 'used', 'dropped')),
  -- Por qué no pudo, en pocas palabras.
  why text check (char_length(why) <= 60),
  token_hash text,
  lease_until timestamptz,
  -- Los repuestos que se le ofrecieron: qué cosa son, de qué lado y cuánto se suma por ponerlos.
  offered jsonb not null default '{}'::jsonb,
  lines jsonb not null default '[]'::jsonb,
  unknown jsonb not null default '[]'::jsonb,
  -- Las líneas que quedaron en el trabajo, para deshacer y para medir después cuánto las cambió la gente.
  added jsonb not null default '[]'::jsonb,
  model text,
  cost_usd numeric(10,4),
  created_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz,
  settled_at timestamptz,
  settled_by uuid,
  check ((kind = 'quote') = (job_id is not null and reply_id is null)),
  check (kind <> 'reply' or conversation_id is not null)
);
comment on table public.today_claude_work is
  'Lo que se le pasó a Claude desde «Hoy»: qué fila, en qué va y lo que dejó armado. Aprobarlo es de una persona.';
create unique index today_claude_work_one_live on public.today_claude_work (tenant_id, item_key) where state in ('working', 'ready');
create index today_claude_work_recent on public.today_claude_work (tenant_id, created_at desc);
create index today_claude_work_job on public.today_claude_work (job_id);
create index today_claude_work_conversation on public.today_claude_work (conversation_id);
create index today_claude_work_reply on public.today_claude_work (reply_id);
alter table public.today_claude_work enable row level security;
revoke all on public.today_claude_work from public, anon, authenticated;
grant select, insert, update, delete on public.today_claude_work to service_role;

-- La lista de otro equipo se entera sola.
create trigger table_changes_broadcast_insert after insert on public.today_claude_work
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.today_claude_work
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if source like '%today_claude_work%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Lo que Claude dejó armado en «Hoy» se vuelve a pedir; lo aprobado ya es del trabajo o del chat.',
       array['today_claude_work']),$more$);
end
$policy$;

create function public.today_claude_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (select 1 from public.company_settings setting
                  where setting.tenant_id = p_tenant_id and setting.key = 'today_claude_mode' and lower(btrim(setting.value)) = 'on')
      or public.trying_new_things_internal(p_tenant_id)
$$;

insert into public.claude_model_routes (route, label, line, model, switching)
values ('today_prepare', 'Presupuestos que arma Claude', 'opus', 'claude-opus-5-6', 'notice')
on conflict (route) do nothing;
insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'función nueva', route.changed_at
  from public.claude_model_routes route
 where route.route = 'today_prepare'
   and not exists (select from public.claude_model_changes change where change.route = route.route);

-- 2. Qué puede tomar --------------------------------------------------------------------------------------------------------------------

-- Nulo si puede; si no, por qué, en dos a cinco palabras.
create function public.today_claude_quote_refusal_internal(p_tenant_id uuid, p_job_id uuid, p_note text)
returns text
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_request text;
  v_bikes integer;
  v_bike uuid;
begin
  select job.* into v_job from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = p_tenant_id and job.deleted_at is null;
  if not found then return 'ya no está'; end if;
  if v_job.invoice_id is not null or v_job.is_invoiced or v_job.workflow_kind = 'sale' then return 'ya tiene su factura'; end if;
  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null then return 'ya no se presupuesta'; end if;
  if exists (select 1 from public.mechanic_job_approvals approval
              where approval.tenant_id = p_tenant_id and approval.job_id = v_job.id and approval.undone_at is null) then
    return 'ya está aprobado';
  end if;
  if exists (select 1 from public.mechanic_job_items item where item.tenant_id = p_tenant_id and item.job_id = v_job.id) then
    return 'ya tiene líneas';
  end if;
  select count(*), min(link.bike_id::text)::uuid into v_bikes, v_bike
    from public.mechanic_job_bikes link where link.tenant_id = p_tenant_id and link.job_id = v_job.id;
  if v_bikes > 1 then return 'son varias bicis'; end if;

  select concat_ws(E'\n', nullif(btrim(v_job.client_request), ''), nullif(btrim(link.work_requested), '')) into v_request
    from (select 1) one
    left join public.mechanic_job_bikes link on link.tenant_id = p_tenant_id and link.job_id = v_job.id;
  if nullif(btrim(coalesce(v_request, '')), '') is null and nullif(btrim(coalesce(p_note, '')), '') is null then
    return 'no dice qué pidió';
  end if;
  -- «Diagnóstico completo» es mirarla. Con una nota que diga qué cotizar, sí.
  if nullif(btrim(coalesce(p_note, '')), '') is null
     and exists (select 1 from jsonb_array_elements(public.job_quote_proposal_internal(p_tenant_id, coalesce(v_bike, v_job.bike_id), v_request, '{}'::jsonb)->'items') item
                  where (item->>'decision')::boolean) then
    return 'falta revisarla';
  end if;
  return null;
end;
$$;

create function public.today_claude_reply_refusal_internal(p_tenant_id uuid, p_conversation_id uuid)
returns text
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_chat public.conversations%rowtype;
  v_wait record;
begin
  select chat.* into v_chat from public.conversations chat where chat.id = p_conversation_id and chat.tenant_id = p_tenant_id;
  if not found or not public.messaging_can_read_conversation_messages(v_chat.id) then return 'ya no está'; end if;
  if v_chat.channel not in ('whatsapp', 'instagram') or v_chat.counterparty_type is distinct from 'customer' then return 'no es un cliente'; end if;
  select waiting.* into v_wait from public.chat_reply_waiting_internal(p_tenant_id, v_chat.id, now()) waiting;
  if v_wait.last_id is null then return 'ya se contestó'; end if;
  return null;
end;
$$;

-- 3. Con qué arma un presupuesto -----------------------------------------------------------------------------------------------------------

-- Lo que miraría quien lo arma a mano: qué pidió, qué bicicleta es, qué se habló, qué repuestos calzan y quedan, y cómo se cobraron los
-- trabajos parecidos. Sin nombre ni teléfono del cliente, sin costos ni proveedores.
create function public.today_claude_quote_context_internal(p_tenant_id uuid, p_job_id uuid, p_note text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_link public.mechanic_job_bikes%rowtype;
  v_bike uuid;
  v_request text;
  v_proposal jsonb;
  v_options jsonb;
begin
  select job.* into v_job from public.mechanic_jobs job where job.id = p_job_id and job.tenant_id = p_tenant_id and job.deleted_at is null;
  if not found then return null; end if;
  select link.* into v_link from public.mechanic_job_bikes link
   where link.tenant_id = p_tenant_id and link.job_id = v_job.id order by link.order_index, link.id limit 1;
  v_bike := coalesce(v_link.bike_id, v_job.bike_id);
  v_request := concat_ws(E'\n', nullif(btrim(v_job.client_request), ''),
                 case when btrim(v_link.work_requested) is distinct from btrim(v_job.client_request) then nullif(btrim(v_link.work_requested), '') end);
  v_proposal := public.job_quote_proposal_internal(p_tenant_id, v_bike, concat_ws(E'\n', nullif(btrim(p_note), ''), v_request), v_link.diagnosis_sheet_data);

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'que', coalesce(entry.item#>>'{required_part,name}', entry.item->>'service_name', entry.item->>'key'), 'clave', entry.item->>'key',
           'lado', nullif(entry.item->>'side', 'none'), 'cantidad', entry.item->'quantity',
           'motivo', case when entry.item->>'source' = 'sheet' then entry.item->>'reason' end,
           'servicio', case when entry.item->>'service_product_id' is not null
                            then jsonb_build_object('id', entry.item->>'service_product_id', 'nombre', entry.item->>'service_name', 'precio', entry.item->'unit_price') end,
           'instalacion', case when not coalesce((entry.item->>'service')::boolean, false) then public.install_price_internal(p_tenant_id, entry.item->>'key') end,
           'repuestos', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', option.product_id, 'nombre', option.name, 'precio', option.price, 'stock', option.stock,
                                  'veces_puesto', nullif(option.used, 0), 'calza', option.fits)) order by option.place)
                           from (select * from public.job_part_options_internal(p_tenant_id, entry.item->>'key', coalesce(entry.item#>>'{required_part,search}', ''), v_bike,
                                          entry.item->>'side', greatest(coalesce((entry.item->>'quantity')::numeric, 1), 1), v_job.id, true) one
                                  where not one.service order by one.place limit 7) option))) order by entry.n)
    into v_options
    from jsonb_array_elements(v_proposal->'items') with ordinality entry(item, n);

  return jsonb_strip_nulls(jsonb_build_object(
    'nota', nullif(btrim(p_note), ''),
    'pedido', v_request,
    'bicicleta', (select jsonb_strip_nulls(jsonb_build_object('marca', bike.brand, 'modelo', bike.model, 'tipo', bike.bike_type, 'aro', bike.wheel_size,
                    'ficha', (select profile.technical_profile->'values' from public.bike_profiles profile
                               where profile.bike_id = bike.id and profile.tenant_id = p_tenant_id limit 1)))
                    from public.bikes bike where bike.id = v_bike and bike.tenant_id = p_tenant_id),
    'diagnostico', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('parte', seen->>'part', 'lado', nullif(seen->>'side', 'none'), 'estado', seen->>'reason')))
                      from jsonb_array_elements(coalesce(v_proposal->'observed', '[]'::jsonb)) seen where seen->>'reason' is not null),
    -- Sólo lo del cliente de este trabajo, y desde que lo dejó.
    'conversacion', (select jsonb_agg(jsonb_build_object('de', case when said.message_direction = 'inbound' then 'cliente' else 'taller' end,
                              'texto', left(public.message_said_internal(said.content, said.metadata), 400)) order by said.message_sequence)
                       from (select message.message_direction, message.content, message.metadata, message.message_sequence from public.messages message
                              where message.tenant_id = p_tenant_id
                                and message.conversation_id in (select binding.conversation_id from public.whatsapp_conversation_bindings binding
                                                                 where binding.tenant_id = p_tenant_id and binding.customer_id = v_job.customer_id)
                                and message.created_at > v_job.created_at - interval '3 days' and coalesce(message.type, 'text') in ('text', 'audio')
                              order by message.message_sequence desc limit 16) said
                      where nullif(btrim(public.message_said_internal(said.content, said.metadata)), '') is not null),
    'opciones', v_options,
    'servicios', (select jsonb_agg(jsonb_build_object('id', product.id, 'nombre', btrim(regexp_replace(product.name, '\s+', ' ', 'g')), 'precio', round(product.price)) order by product.name)
                    from public.products product
                   where product.tenant_id = p_tenant_id and product.is_active and (product.is_service or product.product_type = 'service') and product.price > 0),
    'antes', (select jsonb_agg(jsonb_build_object('pedido', old.request, 'cuando', old.month, 'lineas', old.lines) order by old.alike desc)
                from (select left(past.client_request, 200) as request, to_char(past.created_at, 'YYYY-MM') as month, past.created_at,
                             public.similarity(public.unaccent(lower(past.client_request)), public.unaccent(lower(concat_ws(' ', p_note, v_request)))) as alike,
                             (select jsonb_agg(jsonb_build_object('nombre', btrim(regexp_replace(item.product_name, '\s+', ' ', 'g')), 'cantidad', item.quantity::numeric,
                                                                  'total', round(item.total_price)) order by item.created_at)
                                from public.mechanic_job_items item where item.tenant_id = p_tenant_id and item.job_id = past.id) as lines
                        from public.mechanic_jobs past
                       where past.tenant_id = p_tenant_id and past.deleted_at is null and past.id <> v_job.id and past.total_cost > 0
                         and past.created_at > now() - interval '300 days' and nullif(btrim(past.client_request), '') is not null
                       order by alike desc, past.created_at desc limit 7) old
               where old.alike > 0.12 and old.lines is not null)));
end;
$$;

-- 4. Pasárselo ---------------------------------------------------------------------------------------------------------------------------

create function public.today_claude_dispatch_internal(p_work_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'extensions', 'net', 'pg_temp'
as $$
declare
  v_endpoint text;
  v_token text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  -- Vive al lado de la que contesta los chats.
  select regexp_replace(runtime.endpoint, '[^/]+$', 'today-prepare') into v_endpoint
    from public.chat_after_hours_runtime runtime where runtime.singleton and runtime.enabled and runtime.endpoint is not null;
  if v_endpoint is null then return false; end if;
  update public.today_claude_work work
     set token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'), lease_until = clock_timestamp() + interval '3 minutes'
   where work.id = p_work_id and work.state = 'working';
  if not found then return false; end if;
  perform net.http_post(url := v_endpoint, headers := '{"Content-Type":"application/json"}'::jsonb,
                        body := jsonb_build_object('work_id', p_work_id, 'token', v_token), timeout_milliseconds := 10000);
  return true;
end;
$$;

-- Pedir la respuesta de un chat, sin mirar si la ficha la pide sola: la usan la ficha y «Pasar a Claude».
create function public.chat_reply_ask_internal(p_tenant_id uuid, p_conversation_id uuid, p_actor uuid)
returns public.chat_after_hours_replies
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_chat public.conversations%rowtype;
  v_wait record;
  v_span record;
  v_reply public.chat_after_hours_replies%rowtype;
begin
  select chat.* into v_chat from public.conversations chat where chat.id = p_conversation_id and chat.tenant_id = p_tenant_id;
  if not found or v_chat.channel not in ('whatsapp', 'instagram') or v_chat.counterparty_type is distinct from 'customer'
     or not exists (select 1 from public.chat_after_hours_runtime runtime where runtime.singleton and runtime.enabled and runtime.endpoint is not null) then
    return null;
  end if;
  select waiting.* into v_wait from public.chat_reply_waiting_internal(p_tenant_id, v_chat.id, now()) waiting;
  if v_wait.last_id is null then return null; end if;

  -- Dos personas que la abren a la vez piden la misma.
  perform pg_advisory_xact_lock(hashtextextended('chat-reply:' || v_chat.id::text, 0));
  select reply.* into v_reply from public.chat_after_hours_replies reply
   where reply.tenant_id = p_tenant_id and reply.conversation_id = v_chat.id and reply.for_team
     and reply.to_sequence = v_wait.to_sequence and reply.created_at > now() - interval '12 hours'
   order by reply.created_at desc limit 1;
  if found then return v_reply; end if;
  -- Unas ocho al día es lo normal: esto corta un error que las pida sin parar.
  if (select count(*) from public.chat_after_hours_replies reply
       where reply.tenant_id = p_tenant_id and reply.for_team and reply.created_at > now() - interval '24 hours') >= 60 then
    return null;
  end if;

  select span.* into v_span from public.chat_after_hours_stretch_internal(p_tenant_id, now()) span;
  insert into public.chat_after_hours_replies (
    tenant_id, conversation_id, channel, mode, replay, for_team, asked_by, as_of, closed_from, opens_at,
    from_sequence, to_sequence, trigger_message_id, state, while_open)
  values (
    p_tenant_id, v_chat.id, v_chat.channel, 'shadow', true, true, p_actor, now(),
    case when coalesce(v_span.is_open, true) then v_wait.first_at else v_span.closed_from end, v_span.opens_at,
    v_wait.from_sequence, v_wait.to_sequence, v_wait.last_id, 'dispatched', coalesce(v_span.is_open, true))
  returning * into v_reply;
  if not public.chat_after_hours_dispatch_internal(v_reply.id) then
    update public.chat_after_hours_replies reply set state = 'failed', error_code = 'sin_configuracion', finished_at = now() where reply.id = v_reply.id;
  end if;
  select reply.* into v_reply from public.chat_after_hours_replies reply where reply.id = v_reply.id;
  return v_reply;
end;
$$;

create or replace function public.chat_reply_propose_v1(p_conversation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_reply public.chat_after_hours_replies%rowtype;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'chat_reply_forbidden';
  end if;
  if not exists (select 1 from public.conversations chat where chat.id = p_conversation_id and chat.tenant_id = v_tenant)
     or not public.messaging_can_read_conversation_messages(p_conversation_id) then
    raise exception using errcode = 'P0002', message = 'chat_reply_not_found';
  end if;
  if public.chat_reply_proposal_on_internal(v_tenant) then
    v_reply := public.chat_reply_ask_internal(v_tenant, p_conversation_id, auth.uid());
  end if;
  return case when v_reply.id is null then '{"state": "none"}'::jsonb else public.chat_reply_proposal_json_internal(v_reply) end;
end;
$$;

-- Si Claude toma respuestas, la ficha del chat muestra la que dejó.
create or replace function public.chat_reply_proposal_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select public.today_claude_on_internal(p_tenant_id)
      or coalesce((select lower(btrim(setting.value)) from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'chat_reply_proposal_mode'), 'off') = 'on'
$$;

-- En qué va lo que tiene, para las filas de la lista.
create function public.today_claude_works_internal(p_tenant_id uuid, p_now timestamptz default now())
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with works as (
    -- De cada fila, lo último que se le pasó. Lo que no pudo se dice un rato y se borra solo.
    select distinct on (work.item_key) work.* from public.today_claude_work work
     where work.tenant_id = p_tenant_id and work.created_at > p_now - interval '7 days'
     order by work.item_key, work.created_at desc
  ), told as (
    select works.*, reply.reply_text, shown.state as now_state, shown.why as now_why
      from works
      left join public.chat_after_hours_replies reply on reply.id = works.reply_id and reply.tenant_id = p_tenant_id
      left join lateral (select waiting.to_sequence from public.chat_reply_waiting_internal(p_tenant_id, works.conversation_id, p_now) waiting
                          where works.kind = 'reply' and works.state in ('working', 'ready')) wait on true
      cross join lateral (
        select case
                 when works.state in ('used', 'dropped') then null
                 when works.state = 'failed' then 'failed'
                 when works.kind = 'quote' then
                   case when works.state = 'working' and works.lease_until < p_now then 'failed'
                        -- Alguien ya le puso líneas: lo de Claude no va encima.
                        when works.state = 'ready' and exists (select 1 from public.mechanic_job_items item where item.tenant_id = p_tenant_id and item.job_id = works.job_id) then null
                        else works.state end
                 -- Escribió de nuevo, o ya se le contestó: ésa ya no sirve.
                 when wait.to_sequence is distinct from reply.to_sequence then null
                 when reply.state = 'dispatched' then case when reply.lease_until < p_now then 'failed' else 'working' end
                 when reply.state = 'drafted' and nullif(btrim(reply.reply_text), '') is not null then 'ready'
                 else 'failed' end as state,
               case
                 when works.state = 'failed' then works.why
                 when works.kind = 'quote' then 'no respondió'
                 when reply.state = 'dispatched' then 'no respondió'
                 when reply.kind = 'no_responder' then 'no hace falta contestar'
                 when reply.kind = 'persona' then 'lo sabe una persona'
                 else 'no pudo' end as why) shown
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'id', told.id, 'key', told.item_key, 'kind', told.kind, 'state', told.now_state, 'at', told.created_at,
           'why', case when told.now_state = 'failed' then coalesce(told.now_why, 'no pudo') end,
           'seconds', case when told.now_state = 'ready' and told.finished_at is not null then greatest(round(extract(epoch from told.finished_at - told.created_at)), 1) end,
           'text', case when told.now_state = 'ready' then told.reply_text end,
           'lines', case when told.now_state = 'ready' and told.kind = 'quote' then told.lines end,
           'unknown', case when told.now_state = 'ready' and told.unknown <> '[]'::jsonb then told.unknown end,
           'job_id', told.job_id, 'conversation_id', told.conversation_id)) order by told.created_at), '[]'::jsonb)
    from told
   where told.now_state in ('working', 'ready') or (told.now_state = 'failed' and told.created_at > p_now - interval '2 hours')
$$;

create function public.today_claude_internal(p_tenant_id uuid, p_now timestamptz default now())
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select case when public.today_claude_on_internal(p_tenant_id)
              then jsonb_build_object('taken', jsonb_build_object('works', public.today_claude_works_internal(p_tenant_id, p_now))) else '{}'::jsonb end
$$;

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($old$      || public.online_transfer_schedule_internal(v_tenant,v_now)
$old$, $new$      || public.online_transfer_schedule_internal(v_tenant,v_now)
      -- Lo que se le pasó a Claude, y si se le puede pasar (20261231218000).
      || public.today_claude_internal(v_tenant, v_now)
$new$)));

create function public.today_claude_take_v1(p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_item jsonb;
  v_key text;
  v_note text;
  v_job uuid;
  v_chat uuid;
  v_why text;
  v_work public.today_claude_work%rowtype;
  v_reply public.chat_after_hours_replies%rowtype;
  v_refused jsonb := '[]'::jsonb;
begin
  if v_tenant is null or v_actor is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception using errcode = '42501', message = 'today_claude_forbidden';
  end if;
  if not public.today_claude_on_internal(v_tenant) then
    raise exception using errcode = '55000', message = 'today_claude_off';
  end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 12
     or exists (select 1 from jsonb_array_elements(p_items) item
                 where jsonb_typeof(item) <> 'object' or char_length(coalesce(item->>'key', '')) not between 3 and 200
                    or coalesce(item->>'kind', '') not in ('quote', 'reply')
                    or coalesce(item->>(case item->>'kind' when 'quote' then 'job' else 'chat' end), '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then
    raise exception using errcode = '22023', message = 'today_claude_invalid';
  end if;

  for v_item in select item from jsonb_array_elements(p_items) item loop
    v_key := v_item->>'key';
    v_note := nullif(left(btrim(coalesce(v_item->>'note', '')), 300), '');
    v_job := case when v_item->>'kind' = 'quote' then (v_item->>'job')::uuid end;
    v_chat := case when v_item->>'kind' = 'reply' then (v_item->>'chat')::uuid end;
    -- Dos personas que se lo pasan a la vez le piden una sola.
    perform pg_advisory_xact_lock(hashtextextended('today-claude:' || v_tenant::text || ':' || v_key, 0));
    select work.* into v_work from public.today_claude_work work
     where work.tenant_id = v_tenant and work.item_key = v_key and work.state in ('working', 'ready');
    if found then
      -- La misma, si sigue en curso o lista y no se le pidió otra cosa.
      continue when v_work.note is not distinct from v_note
        and exists (select 1 from jsonb_array_elements(public.today_claude_works_internal(v_tenant)) live where live->>'id' = v_work.id::text and live->>'state' <> 'failed');
      update public.today_claude_work work set state = 'dropped', settled_at = now(), settled_by = v_actor where work.id = v_work.id;
    end if;

    v_why := case when v_job is not null then public.today_claude_quote_refusal_internal(v_tenant, v_job, v_note)
                  else public.today_claude_reply_refusal_internal(v_tenant, v_chat) end;
    if v_why is null and (select count(*) from public.today_claude_work work
                           where work.tenant_id = v_tenant and work.created_at > now() - interval '24 hours') >= 80 then
      v_why := 'son muchas por hoy';
    end if;
    if v_why is not null then
      v_refused := v_refused || jsonb_build_object('key', v_key, 'why', v_why);
      continue;
    end if;

    if v_chat is not null then
      v_reply := public.chat_reply_ask_internal(v_tenant, v_chat, v_actor);
      if v_reply.id is null then
        v_refused := v_refused || jsonb_build_object('key', v_key, 'why', 'no pudo');
        continue;
      end if;
      insert into public.today_claude_work (tenant_id, item_key, kind, conversation_id, reply_id, asked_by, note)
      values (v_tenant, v_key, 'reply', v_chat, v_reply.id, v_actor, v_note);
    else
      insert into public.today_claude_work (tenant_id, item_key, kind, job_id, asked_by, note, lease_until)
      values (v_tenant, v_key, 'quote', v_job, v_actor, v_note, now() + interval '3 minutes') returning * into v_work;
      if not public.today_claude_dispatch_internal(v_work.id) then
        update public.today_claude_work work set state = 'failed', why = 'no pudo', finished_at = now() where work.id = v_work.id;
      end if;
    end if;
  end loop;
  return jsonb_build_object('works', public.today_claude_works_internal(v_tenant), 'refused', v_refused);
end;
$$;
comment on function public.today_claude_take_v1(jsonb) is
  'Le pasa a Claude filas de «Hoy» para que las deje armadas: un presupuesto o una respuesta. No sale nada: lo aprueba una persona.';

create function public.today_claude_drop_v1(p_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or auth.uid() is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception using errcode = '42501', message = 'today_claude_forbidden';
  end if;
  update public.today_claude_work work set state = 'dropped', settled_at = now(), settled_by = auth.uid()
   where work.tenant_id = v_tenant and work.id = any (coalesce(p_ids, '{}')) and work.state in ('working', 'ready', 'failed');
  return jsonb_build_object('works', public.today_claude_works_internal(v_tenant));
end;
$$;

-- La respuesta de un chat vive en su propia tabla: cuando termina, la fila de «Hoy» se entera igual que con un presupuesto.
create function public.today_claude_reply_done_internal()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
begin
  update public.today_claude_work work set finished_at = clock_timestamp()
   where work.reply_id = new.id and work.state = 'working' and work.finished_at is null;
  return null;
end;
$$;
create trigger today_claude_reply_done after update of state on public.chat_after_hours_replies
  for each row when (new.for_team and old.state = 'dispatched' and new.state <> 'dispatched')
  execute function public.today_claude_reply_done_internal();

-- 5. La función lo recoge y lo deja ------------------------------------------------------------------------------------------------------

create function public.today_claude_redeem_v1(p_work_id uuid, p_token text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'extensions', 'pg_temp'
as $$
declare
  v_work public.today_claude_work%rowtype;
  v_context jsonb;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'today_claude_service_only';
  end if;
  -- El boleto sirve una vez.
  update public.today_claude_work work set token_hash = null, lease_until = clock_timestamp() + interval '3 minutes'
   where work.id = p_work_id and work.state = 'working' and work.kind = 'quote' and work.lease_until > clock_timestamp()
     and work.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning * into v_work;
  if not found then return null; end if;
  v_context := public.today_claude_quote_context_internal(v_work.tenant_id, v_work.job_id, v_work.note);
  if v_context is null then return null; end if;
  update public.today_claude_work work
     set offered = coalesce((select jsonb_object_agg(part->>'id', jsonb_strip_nulls(jsonb_build_object('key', option->>'clave', 'side', option->>'lado', 'install', option->'instalacion')))
                               from jsonb_array_elements(coalesce(v_context->'opciones', '[]'::jsonb)) option
                               cross join jsonb_array_elements(coalesce(option->'repuestos', '[]'::jsonb)) part), '{}'::jsonb)
   where work.id = v_work.id;
  return jsonb_build_object('tenant', v_work.tenant_id, 'context', v_context);
end;
$$;

-- Claude dice qué líneas; la base les pone nombre y precio. Lo que no se le ofreció no entra.
create function public.today_claude_finish_v1(p_work_id uuid, p_model text, p_result jsonb, p_error text default null, p_cost_usd numeric default null)
returns text
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_work public.today_claude_work%rowtype;
  v_lines jsonb;
  v_unknown jsonb;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'today_claude_service_only';
  end if;
  select work.* into v_work from public.today_claude_work work where work.id = p_work_id and work.kind = 'quote' for update;
  if not found or v_work.state <> 'working' then return 'ignored'; end if;

  select jsonb_agg(line.item order by line.n) into v_lines from (
    select said.n, jsonb_strip_nulls(jsonb_build_object(
             'product_id', product.id, 'name', btrim(regexp_replace(product.name, '\s+', ' ', 'g')), 'service', product.is_service or product.product_type = 'service',
             'quantity', said.quantity, 'side', nullif(said.item->>'lado', 'none'), 'unit', round(product.price + coalesce(paid.install, 0)),
             'total', round(product.price + coalesce(paid.install, 0)) * said.quantity, 'install', paid.install,
             'stock', case when not coalesce(product.is_service, false) and coalesce(product.track_stock, true) then greatest(coalesce(product.inventory_qty, 0), 0) end,
             'why', nullif(left(btrim(said.item->>'por_que'), 80), ''))) as item
      from jsonb_array_elements(case when jsonb_typeof(p_result->'lineas') = 'array' then p_result->'lineas' else '[]'::jsonb end) with ordinality raw(item, n)
      cross join lateral (select raw.item, raw.n, case when raw.item->>'cantidad' ~ '^[1-9][0-9]?$' then (raw.item->>'cantidad')::integer else 1 end as quantity) said
      join public.products product
        on product.id::text = lower(said.item->>'id') and product.tenant_id = v_work.tenant_id and product.is_active and product.price > 0
       and (v_work.offered ? product.id::text or product.is_service or product.product_type = 'service')
      cross join lateral (select case when (said.item->>'puesto')::boolean and not (product.is_service or product.product_type = 'service')
                                      then (v_work.offered#>>array[product.id::text, 'install'])::numeric end as install) paid
     where coalesce(said.item->>'lado', 'none') in ('front', 'rear', 'both', 'none') and said.n <= 20) line;
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('what', left(btrim(raw.item->>'que'), 60), 'who', case when raw.item->>'a_quien' = 'cliente' then 'customer' else 'shop' end,
                     'ask', case when raw.item->>'a_quien' = 'cliente' then nullif(left(btrim(raw.item->>'pregunta'), 300), '') end)) order by raw.n)
    into v_unknown
    from jsonb_array_elements(case when jsonb_typeof(p_result->'falta_saber') = 'array' then p_result->'falta_saber' else '[]'::jsonb end) with ordinality raw(item, n)
   where raw.n <= 3 and nullif(btrim(raw.item->>'que'), '') is not null;

  update public.today_claude_work work
     set state = case when v_lines is null then 'failed' else 'ready' end, lines = coalesce(v_lines, '[]'::jsonb), unknown = coalesce(v_unknown, '[]'::jsonb),
         why = case when v_lines is null then case when p_error is not null then 'no respondió'
                                                   else coalesce(nullif(left(btrim(p_result->>'no_puede'), 60), ''), v_unknown#>>'{0,what}', 'no pudo') end end,
         model = left(p_model, 80), cost_usd = p_cost_usd, finished_at = clock_timestamp(), lease_until = null
   where work.id = v_work.id;
  return case when v_lines is null then 'failed' else 'ready' end;
end;
$$;

-- 6. Una persona lo aprueba -----------------------------------------------------------------------------------------------------------------

-- Pone en el trabajo las líneas que quedaron marcadas, a nombre de quien las aprobó. Enviarlo es el paso de siempre.
create function public.today_claude_quote_add_v1(p_work_id uuid, p_without integer[] default '{}')
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_work public.today_claude_work%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_link public.mechanic_job_bikes%rowtype;
  v_line record;
  v_id uuid;
  v_added jsonb := '[]'::jsonb;
begin
  if v_tenant is null or v_actor is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception using errcode = '42501', message = 'today_claude_forbidden';
  end if;
  select work.* into v_work from public.today_claude_work work
   where work.id = p_work_id and work.tenant_id = v_tenant and work.kind = 'quote' for update;
  if not found then raise exception using errcode = 'P0002', message = 'today_claude_not_found'; end if;
  -- El mismo toque otra vez.
  if v_work.state = 'used' then
    return jsonb_build_object('job_id', v_work.job_id, 'count', jsonb_array_length(v_work.added), 'replayed', true,
      'total', (select round(job.total_cost) from public.mechanic_jobs job where job.id = v_work.job_id and job.tenant_id = v_tenant));
  end if;
  if v_work.state <> 'ready' then raise exception using errcode = '55000', message = 'today_claude_changed'; end if;
  select job.* into v_job from public.mechanic_jobs job where job.id = v_work.job_id and job.tenant_id = v_tenant and job.deleted_at is null for update;
  -- Alguien ya le puso líneas, lo mandó o lo cerró.
  if not found or public.today_claude_quote_refusal_internal(v_tenant, v_work.job_id, coalesce(v_work.note, 'x')) is not null then
    raise exception using errcode = '55000', message = 'today_claude_changed';
  end if;
  if not exists (select 1 from jsonb_array_elements(v_work.lines) with ordinality line(item, n) where not (line.n = any (coalesce(p_without, '{}')))) then
    raise exception using errcode = '22023', message = 'today_claude_invalid';
  end if;
  select link.* into v_link from public.mechanic_job_bikes link where link.tenant_id = v_tenant and link.job_id = v_job.id order by link.order_index, link.id limit 1;

  for v_line in
    select line.item, line.n, product.id as product_id, product.sku, product.is_service or product.product_type = 'service' as is_service,
           case when line.item->>'side' in ('front', 'rear') then line.item->>'side' end as side, place.part, place.slot_key
      from jsonb_array_elements(v_work.lines) with ordinality line(item, n)
      join public.products product on product.id = (line.item->>'product_id')::uuid and product.tenant_id = v_tenant
      left join lateral (select part.part, part.slot_key from public.product_spec_bindings_internal_v1 binding
                           cross join lateral public.bike_part_of_family_internal(binding.technical_family) part
                          where binding.tenant_id = v_tenant and binding.product_id = product.id limit 1) place
             on not (product.is_service or product.product_type = 'service')
     where not (line.n = any (coalesce(p_without, '{}')))
     order by line.n
  loop
    -- Un repuesto dice en qué parte de la bici va, como lo escribe el formulario.
    insert into public.mechanic_job_items (tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, product_sku, item_type, location_key,
      quantity, unit_price, total_price, system_key, component_slot_key, intervention_type, creates_lifecycle)
    values (v_tenant, v_job.id, v_link.id, v_line.product_id, case when v_line.is_service then v_line.product_id end, v_line.item->>'name', v_line.sku,
      case when v_line.is_service then 'service' else 'product' end, v_line.side, (v_line.item->>'quantity')::numeric, (v_line.item->>'unit')::numeric,
      (v_line.item->>'total')::numeric, case when v_line.part is not null then public.bike_system_internal(v_line.part, coalesce(v_line.side, 'none')) end,
      case when v_line.slot_key is not null then case when v_line.side is not null then v_line.side || '_' else '' end || v_line.slot_key end,
      case when v_line.part is not null then 'replacement' end, v_line.part is not null)
    returning id into v_id;
    v_added := v_added || jsonb_build_object('id', v_id, 'n', v_line.n);
  end loop;

  update public.today_claude_work work set state = 'used', added = v_added, settled_at = now(), settled_by = v_actor where work.id = v_work.id;
  return jsonb_build_object('job_id', v_job.id, 'count', jsonb_array_length(v_added),
    'total', (select round(job.total_cost) from public.mechanic_jobs job where job.id = v_job.id and job.tenant_id = v_tenant));
end;
$$;

create function public.today_claude_quote_undo_v1(p_work_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_work public.today_claude_work%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_gone integer;
begin
  if v_tenant is null or auth.uid() is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception using errcode = '42501', message = 'today_claude_forbidden';
  end if;
  select work.* into v_work from public.today_claude_work work
   where work.id = p_work_id and work.tenant_id = v_tenant and work.kind = 'quote' for update;
  if not found then raise exception using errcode = 'P0002', message = 'today_claude_not_found'; end if;
  if v_work.state = 'ready' then return jsonb_build_object('undone', true, 'replayed', true); end if;
  select job.* into v_job from public.mechanic_jobs job where job.id = v_work.job_id and job.tenant_id = v_tenant and job.deleted_at is null for update;
  -- Lo que ya se le mandó, se aprobó o alguien cambió no se borra desde aquí.
  if not found or v_work.state <> 'used' or v_job.invoice_id is not null or public.quick_review_sent_internal(v_job)
     or exists (select 1 from public.mechanic_job_approvals approval where approval.tenant_id = v_tenant and approval.job_id = v_job.id and approval.undone_at is null)
     or (select count(*) from jsonb_array_elements(v_work.added) kept
           join public.mechanic_job_items item on item.id = (kept->>'id')::uuid and item.tenant_id = v_tenant and item.job_id = v_job.id
          where item.quantity = (v_work.lines->((kept->>'n')::integer - 1)->>'quantity')::numeric
            and item.unit_price = (v_work.lines->((kept->>'n')::integer - 1)->>'unit')::numeric) <> jsonb_array_length(v_work.added) then
    raise exception using errcode = '55000', message = 'today_claude_changed';
  end if;
  delete from public.mechanic_job_items item using jsonb_array_elements(v_work.added) kept
   where item.id = (kept->>'id')::uuid and item.tenant_id = v_tenant and item.job_id = v_job.id;
  get diagnostics v_gone = row_count;
  update public.today_claude_work work set state = 'ready', added = '[]'::jsonb, settled_at = null, settled_by = null where work.id = v_work.id;
  return jsonb_build_object('undone', true, 'count', v_gone);
end;
$$;

-- 7. Permisos ---------------------------------------------------------------------------------------------------------------------------------

revoke all on function
  public.today_claude_on_internal(uuid), public.today_claude_quote_refusal_internal(uuid, uuid, text), public.today_claude_reply_refusal_internal(uuid, uuid),
  public.today_claude_quote_context_internal(uuid, uuid, text), public.today_claude_dispatch_internal(uuid), public.chat_reply_ask_internal(uuid, uuid, uuid),
  public.today_claude_works_internal(uuid, timestamptz), public.today_claude_internal(uuid, timestamptz), public.today_claude_reply_done_internal(),
  public.today_claude_take_v1(jsonb), public.today_claude_drop_v1(uuid[]), public.today_claude_quote_add_v1(uuid, integer[]), public.today_claude_quote_undo_v1(uuid),
  public.today_claude_redeem_v1(uuid, text), public.today_claude_finish_v1(uuid, text, jsonb, text, numeric)
from public, anon, authenticated, service_role;
grant execute on function public.today_claude_take_v1(jsonb), public.today_claude_drop_v1(uuid[]), public.today_claude_quote_add_v1(uuid, integer[]),
  public.today_claude_quote_undo_v1(uuid) to authenticated;
grant execute on function public.today_claude_redeem_v1(uuid, text), public.today_claude_finish_v1(uuid, text, jsonb, text, numeric) to service_role;

notify pgrst, 'reload schema';

commit;
