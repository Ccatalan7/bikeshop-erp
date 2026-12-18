-- Lo que el cliente dijo en un audio (2026-12-18, R-125).
--
-- Un audio de WhatsApp entraba como «[audio]»: ni la lectura del chat ni la revisión de
-- lo pendiente sabían qué dijo el cliente, y «escuchar los audios y responderle» se
-- cerraba porque el taller escribió después, sin saber si contestó eso. Son pocos (unos
-- tres o cuatro minutos al mes), así que se transcriben todos los que entran, una vez.
--
-- * El proveedor es OpenAI `gpt-transcribe`: lee OGG y MP4 y su transcripción no guarda
--   registros (página de datos de OpenAI, 2026-12-18). Claude no recibe audio.
-- * Se dispara cuando el adjunto queda guardado (`messaging_attachments` 'attached'),
--   no al insertar el mensaje: el mensaje se guarda antes que el archivo.
-- * Tres intentos: al tiro, a los 5 y a los 30 minutos. Un formato que no se lee no
--   se reintenta.
-- * La lectura del chat espera hasta tres minutos un audio que se está transcribiendo.
-- * Una transcripción es un dato del cliente: la ve quien ve el mensaje, se borra con
--   él y nunca se escribe en un registro.
-- * Interruptor `company_settings.audio_transcripts_mode` (`off` / `on`); sin fila,
--   apagado. Se prende cuando exista la llave de OpenAI.
--
-- Una transcripción no autoriza sola un presupuesto, un precio ni nada irreversible:
-- lo dice la instrucción de quien la lee, que se cambia al prenderla.

begin;

set local lock_timeout = '5s';

create table if not exists public.message_transcripts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  message_id uuid not null unique references public.messages(id) on delete cascade,
  attachment_id uuid references public.messaging_attachments(id) on delete set null,
  conversation_id uuid not null,
  state text not null default 'pending'
    check (state in ('pending', 'dispatched', 'running', 'done', 'failed', 'skipped')),
  attempts integer not null default 0,
  next_attempt_at timestamptz not null default clock_timestamp(),
  token_hash text,
  lease_until timestamptz,
  provider text,
  model text,
  language text,
  text text check (length(text) <= 20000),
  seconds numeric(10, 2),
  quality text check (quality in ('usable', 'uncertain', 'unintelligible')),
  error_code text,
  created_at timestamptz not null default clock_timestamp(),
  started_at timestamptz,
  finished_at timestamptz
);

create index if not exists message_transcripts_open
  on public.message_transcripts (tenant_id, state, next_attempt_at)
  where state in ('pending', 'dispatched', 'running');
create index if not exists message_transcripts_conversation
  on public.message_transcripts (conversation_id, created_at desc);

alter table public.message_transcripts enable row level security;
revoke all on table public.message_transcripts from public, anon, authenticated;

comment on table public.message_transcripts is
  'Lo que el cliente dijo en un audio, transcrito una vez (20261218187000). Se borra con el mensaje.';

-- A dónde se pide: la misma base que la lectura del chat, otra función.
create table if not exists public.message_transcript_runtime (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default true,
  endpoint text not null
);
alter table public.message_transcript_runtime enable row level security;
revoke all on table public.message_transcript_runtime from public, anon, authenticated;

insert into public.message_transcript_runtime (singleton, enabled, endpoint)
select true, true, regexp_replace(runtime.endpoint, '/chat-review$', '/message-transcribe')
  from public.chat_review_runtime runtime
 where runtime.singleton and runtime.endpoint ~ '/chat-review$'
on conflict (singleton) do nothing;

create or replace function public.audio_transcripts_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce((select case when lower(btrim(setting.value)) = 'on' then 'on' else 'off' end
                     from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'audio_transcripts_mode'
                    limit 1), 'off')
$function$;

revoke all on function public.audio_transcripts_mode_internal(uuid) from public, anon, authenticated, service_role;

-- Manda a transcribir lo que toca: lo nuevo, lo que se cayó y le toca otra vez.
create or replace function public.dispatch_message_transcripts(p_tenant_id uuid default null, p_message_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_runtime public.message_transcript_runtime%rowtype;
  v_row record;
  v_token text;
  v_count integer := 0;
begin
  select * into v_runtime from public.message_transcript_runtime runtime where runtime.singleton;
  if not found or not v_runtime.enabled then
    return 0;
  end if;

  -- Una que quedó colgada vuelve a la fila, o se da por fallida al tercer intento.
  update public.message_transcripts stuck
     set state = case when stuck.attempts >= 3 then 'failed' else 'pending' end,
         error_code = coalesce(stuck.error_code, 'timeout'),
         token_hash = null, lease_until = null,
         next_attempt_at = clock_timestamp() + case when stuck.attempts >= 2 then interval '30 minutes' else interval '5 minutes' end,
         finished_at = case when stuck.attempts >= 3 then clock_timestamp() end
   where stuck.state in ('dispatched', 'running') and stuck.lease_until < clock_timestamp()
     and (p_tenant_id is null or stuck.tenant_id = p_tenant_id);

  for v_row in
    select transcript.id
      from public.message_transcripts transcript
     where transcript.state = 'pending' and transcript.next_attempt_at <= clock_timestamp()
       and (p_tenant_id is null or transcript.tenant_id = p_tenant_id)
       and (p_message_ids is null or transcript.message_id = any (p_message_ids))
       and public.audio_transcripts_mode_internal(transcript.tenant_id) = 'on'
     order by transcript.created_at
     limit 10
     for update skip locked
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    update public.message_transcripts transcript
       set state = 'dispatched', attempts = transcript.attempts + 1, error_code = null,
           token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
           lease_until = clock_timestamp() + interval '3 minutes'
     where transcript.id = v_row.id;
    perform net.http_post(
      url := v_runtime.endpoint,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('transcript_id', v_row.id, 'token', v_token),
      timeout_milliseconds := 10000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

revoke all on function public.dispatch_message_transcripts(uuid, uuid[]) from public, anon, authenticated, service_role;

-- Cuando el audio de un cliente queda guardado, se pide su transcripción.
create or replace function public.message_transcript_on_attachment_internal()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_message public.messages%rowtype;
begin
  if new.status <> 'attached' or new.message_id is null
     or (tg_op = 'UPDATE' and old.status = 'attached' and old.message_id is not distinct from new.message_id)
     or lower(coalesce(new.declared_mime_type, '')) not like 'audio/%' then
    return new;
  end if;
  select * into v_message from public.messages m where m.id = new.message_id and m.tenant_id = new.tenant_id;
  if not found or v_message.message_direction <> 'inbound'
     or public.audio_transcripts_mode_internal(new.tenant_id) <> 'on' then
    return new;
  end if;
  -- Pedir la transcripción nunca impide guardar el audio: si falla, queda el barrido.
  begin
    insert into public.message_transcripts (tenant_id, message_id, attachment_id, conversation_id, state, error_code, finished_at)
    values (new.tenant_id, new.message_id, new.id, v_message.conversation_id,
            -- OpenAI no lee AAC.
            case when lower(new.declared_mime_type) = 'audio/aac' then 'skipped' else 'pending' end,
            case when lower(new.declared_mime_type) = 'audio/aac' then 'unsupported_format' end,
            case when lower(new.declared_mime_type) = 'audio/aac' then clock_timestamp() end)
    on conflict (message_id) do nothing;
    perform public.dispatch_message_transcripts(new.tenant_id, array[new.message_id]);
  exception when others then
    raise warning 'message transcript not requested: %', sqlstate;
  end;
  return new;
end;
$function$;

revoke all on function public.message_transcript_on_attachment_internal() from public, anon, authenticated, service_role;

drop trigger if exists trg_messaging_attachments_transcript on public.messaging_attachments;
create trigger trg_messaging_attachments_transcript
  after insert or update of status, message_id on public.messaging_attachments
  for each row execute function public.message_transcript_on_attachment_internal();

-- La función canjea el boleto y recibe dónde está el archivo y las palabras del taller.
create or replace function public.redeem_message_transcript(p_id uuid, p_token text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_row public.message_transcripts%rowtype;
  v_file public.messaging_attachments%rowtype;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'message-transcribe requiere service role' using errcode = '42501';
  end if;
  update public.message_transcripts transcript
     set state = 'running', token_hash = null, started_at = clock_timestamp(),
         lease_until = clock_timestamp() + interval '3 minutes'
   where transcript.id = p_id and transcript.state = 'dispatched' and transcript.lease_until > clock_timestamp()
     and transcript.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning transcript.* into v_row;
  if not found then
    return null;
  end if;
  select * into v_file from public.messaging_attachments attachment
   where attachment.id = v_row.attachment_id and attachment.tenant_id = v_row.tenant_id and attachment.status = 'attached';
  if not found then
    update public.message_transcripts transcript
       set state = 'skipped', error_code = 'attachment_missing', finished_at = clock_timestamp(), lease_until = null
     where transcript.id = v_row.id;
    return null;
  end if;
  return jsonb_build_object(
    'attempt', v_row.attempts,
    'bucket', v_file.storage_bucket,
    'path', v_file.storage_path,
    'content_type', v_file.declared_mime_type,
    'extension', v_file.extension,
    'size_bytes', v_file.size_bytes,
    -- Lo que más cuesta transcribir bien en un taller: piezas y marcas.
    'keywords', jsonb_build_array('maza', 'postiza', 'pata de cambio', 'piola', 'funda', 'caliper', 'pastillas', 'patines',
      'cadena', 'piñón', 'cassette', 'plato', 'biela', 'pedalier', 'dirección', 'horquilla', 'tija', 'manubrio', 'cámara',
      'tubeless', 'llanta', 'aro', 'rayos', 'centrado', 'purgado', 'Shimano', 'SRAM', 'Deore', 'Altus', 'Tourney', 'Maxxis',
      'Trek', 'Specialized', 'Oxford', 'Bianchi', 'Viñabike'));
end;
$function$;

revoke all on function public.redeem_message_transcript(uuid, text) from public, anon, authenticated;
grant execute on function public.redeem_message_transcript(uuid, text) to service_role;

-- Y entrega el resultado. Un intento que llega tarde (ya hay otro) no cuenta.
create or replace function public.finish_message_transcript(p_id uuid, p_attempt integer, p_text text, p_seconds numeric,
  p_quality text, p_model text, p_error_code text default null, p_retry boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_row public.message_transcripts%rowtype;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'message-transcribe requiere service role' using errcode = '42501';
  end if;
  select * into v_row from public.message_transcripts transcript where transcript.id = p_id for update;
  if not found or v_row.state <> 'running' or v_row.attempts is distinct from p_attempt then
    return jsonb_build_object('ok', false, 'error', 'not_running');
  end if;
  if p_error_code is null then
    update public.message_transcripts transcript
       set state = 'done', text = left(btrim(coalesce(p_text, '')), 20000), seconds = p_seconds,
           quality = case when nullif(btrim(coalesce(p_text, '')), '') is null then 'unintelligible'
                          when p_quality in ('usable', 'uncertain', 'unintelligible') then p_quality else 'usable' end,
           provider = 'openai', model = left(p_model, 80), language = 'es', error_code = null,
           lease_until = null, finished_at = clock_timestamp()
     where transcript.id = p_id;
    return jsonb_build_object('ok', true, 'state', 'done');
  end if;
  -- Red, límite o proveedor caído: otra vez a los 5 y a los 30 minutos. Lo demás, no.
  update public.message_transcripts transcript
     set state = case when p_retry and transcript.attempts < 3 then 'pending' else 'failed' end,
         error_code = left(p_error_code, 80), lease_until = null,
         next_attempt_at = clock_timestamp() + case when transcript.attempts >= 2 then interval '30 minutes' else interval '5 minutes' end,
         finished_at = case when p_retry and transcript.attempts < 3 then null else clock_timestamp() end
   where transcript.id = p_id;
  return jsonb_build_object('ok', true, 'state', case when p_retry and v_row.attempts < 3 then 'pending' else 'failed' end);
end;
$function$;

revoke all on function public.finish_message_transcript(uuid, integer, text, numeric, text, text, text, boolean) from public, anon, authenticated;
grant execute on function public.finish_message_transcript(uuid, integer, text, numeric, text, text, text, boolean) to service_role;

-- Quien lee el chat ve lo que dijo el audio, marcado como transcripción automática.
do $json$
declare
  v_def text := pg_get_functiondef('public.chat_review_message_json_internal(public.messages)'::regprocedure);
  v_was constant text := $a$    'boton', nullif(p_message.metadata->'whatsapp_job_action'->>'action', ''),
$a$;
  v_now constant text := $b$    'boton', nullif(p_message.metadata->'whatsapp_job_action'->>'action', ''),
    'transcripcion', (
      select jsonb_strip_nulls(jsonb_build_object(
               'texto', left(transcript.text, 1500), 'automatica', true,
               'calidad', case when transcript.quality <> 'usable' then transcript.quality end))
        from public.message_transcripts transcript
       where transcript.message_id = p_message.id and transcript.tenant_id = p_message.tenant_id
         and transcript.state = 'done' and nullif(transcript.text, '') is not null),
$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'chat_review_message_json_internal no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$json$;

-- La lectura del chat espera un audio que se está transcribiendo, hasta tres minutos.
do $wait$
declare
  v_def text := pg_get_functiondef('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure);
  v_was constant text := $a$       and not exists (
         select 1
           from public.chat_reviews open_review
          where open_review.conversation_id = binding.conversation_id
            and open_review.state in ('dispatched', 'running')
       )
$a$;
  v_now constant text := $b$       and not exists (
         select 1
           from public.chat_reviews open_review
          where open_review.conversation_id = binding.conversation_id
            and open_review.state in ('dispatched', 'running')
       )
       and (p_force or not exists (
         select 1
           from public.message_transcripts listening
          where listening.conversation_id = binding.conversation_id
            and listening.state in ('pending', 'dispatched', 'running')
            and listening.created_at > clock_timestamp() - interval '3 minutes'
       ))
$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'dispatch_chat_reviews no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$wait$;

-- Una transcripción que llega también mueve lo pendiente de esa conversación (R-125): una
-- sola vez, cuando aparece el texto que ve quien lee.
do $evidence$
declare
  v_def text := pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure);
  v_was constant text := $a$'m:' || m.id, coalesce(m.external_status, '') || '/' || coalesce(m.metadata->>'whatsapp_status', ''), m.created_at$a$;
  v_now constant text := $b$'m:' || m.id, coalesce(m.external_status, '') || '/' || coalesce(m.metadata->>'whatsapp_status', '')
           || case when exists (select 1 from public.message_transcripts heard
                                 where heard.message_id = m.id and heard.state = 'done'
                                   and nullif(heard.text, '') is not null) then '/t' else '' end,
         m.created_at$b$;
begin
  if position(v_now in v_def) > 0 then
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'agent_open_evidence_internal no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$evidence$;

-- El barrido: lo que se cayó vuelve a pedirse.
do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise notice 'pg_cron no está: el barrido de transcripciones no quedó programado';
    return;
  end if;
  perform cron.schedule('vinabike_message_transcripts', '*/2 * * * *', 'select public.dispatch_message_transcripts();');
end
$$;

notify pgrst, 'reload schema';

commit;
