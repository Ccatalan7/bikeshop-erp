-- 20261213010000: pantallazos en el asistente (lienzo aprobado por el dueño
-- el 2026-12-12: «Apruebo el lienzo de pantallazos, constrúyelo»).
--
-- Quien conversa con el asistente puede pegar, arrastrar o elegir hasta
-- cuatro imágenes por mensaje. El modelo las lee y, si la conversación
-- termina en un reporte de problema, la sesión que lo atiende las abre.
--
-- Las imágenes viven en la base, junto al mensaje del hilo, y no en Storage:
-- la sesión en la nube que atiende los reportes sólo alcanza la base, por el
-- endpoint SQL de la Management API (docs/development/PROBLEM_REPORTS.md,
-- «En la nube»). La app las reduce antes de enviarlas (lado mayor 1568 px,
-- JPEG), así que cada una pesa unos cientos de KB; el tope es 1 MiB.
--
-- Qué hace:
--   1. `public.assistant_message_images`: una fila por imagen, colgada del
--      mensaje del hilo. Se va con el mensaje (vence a los 90 días, o al
--      borrar el hilo). Sin acceso directo: sólo por estas funciones.
--   2. `public.assistant_attach_message_images_v1`: el gateway adjunta las
--      imágenes del turno al mensaje que abrió la corrida, con la sesión de
--      quien escribe. Repetirla con las mismas imágenes no duplica nada.
--   3. `public.assistant_thread_images_v1`: las ocho más recientes del hilo,
--      para el modelo. Sólo del hilo propio.
--   4. `public.assistant_run_snapshot_internal_v1` dice cuántas imágenes
--      tiene cada mensaje (`imageCount`): el gateway sólo las pide si hay.
--      Un gateway anterior ignora la clave nueva.
--   5. `private.problem_report_get_v1` lista los pantallazos del reporte y
--      `private.problem_report_image_v1` entrega uno, para
--      `scripts/reports/report.mjs`.
--
-- `assistant_begin_run_v1` no cambia: las imágenes se adjuntan después de
-- abrir la corrida, en la misma secuencia del gateway.
--
-- Locks: ninguna tabla existente cambia; se reemplazan dos funciones
-- `language sql` sin cambiar su firma. Recuperación: borrar las funciones
-- nuevas y la tabla, y volver las dos funciones a su texto anterior
-- (20260811170000 y 20261205003000).

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.assistant_message_images (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  actor_user_id uuid not null,
  thread_id uuid not null,
  message_id uuid not null,
  ordinal smallint not null check (ordinal between 1 and 4),
  media_type text not null check (media_type in ('image/png', 'image/jpeg')),
  width integer not null check (width between 1 and 8000),
  height integer not null check (height between 1 and 8000),
  byte_size integer not null check (byte_size between 64 and 1048576),
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  content bytea not null check (octet_length(content) = byte_size),
  created_at timestamptz not null default statement_timestamp(),
  unique (message_id, ordinal),
  foreign key (tenant_id, actor_user_id, message_id)
    references public.assistant_messages(tenant_id, actor_user_id, id)
    on delete cascade
);

-- PNG y JPEG ya vienen comprimidos: comprimirlos otra vez sólo gasta CPU.
alter table public.assistant_message_images
  alter column content set storage external;

create index assistant_message_images_thread_idx
  on public.assistant_message_images(thread_id, message_id);

alter table public.assistant_message_images enable row level security;
alter table public.assistant_message_images force row level security;
revoke all on table public.assistant_message_images
  from public, anon, authenticated, service_role;

comment on table public.assistant_message_images is
  'Pantallazos de un mensaje del asistente (hasta 4, PNG o JPEG de hasta 1 MiB). Se van con el mensaje. Sólo por assistant_attach_message_images_v1, assistant_thread_images_v1 y las funciones del reporte.';

create or replace function public.assistant_attach_message_images_v1(
  p_run_id uuid,
  p_images jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '8s'
as $$
declare
  v_authority record;
  v_run record;
  v_item jsonb;
  v_ordinal integer := 0;
  v_media_type text;
  v_width integer;
  v_height integer;
  v_content bytea;
  v_decoded bytea[] := array[]::bytea[];
  v_media_types text[] := array[]::text[];
  v_widths integer[] := array[]::integer[];
  v_heights integer[] := array[]::integer[];
  v_hashes text[] := array[]::text[];
  v_existing text[];
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_current_authority_internal_v1() authority;

  if p_run_id is null or p_images is null
     or jsonb_typeof(p_images) <> 'array'
     or jsonb_array_length(p_images) not between 1 and 4 then
    raise exception 'Invalid assistant images' using errcode = '22023';
  end if;

  -- Todo se valida antes de tocar una fila: una imagen mala rechaza el
  -- turno entero, nunca deja la mitad adjunta.
  for v_item in select value from jsonb_array_elements(p_images) loop
    v_ordinal := v_ordinal + 1;
    if jsonb_typeof(v_item) <> 'object'
       or (select array_agg(key order by key) from jsonb_object_keys(v_item) key)
          <> array['data', 'height', 'mediaType', 'width']
       or jsonb_typeof(v_item -> 'data') <> 'string'
       or jsonb_typeof(v_item -> 'width') <> 'number'
       or jsonb_typeof(v_item -> 'height') <> 'number'
       or v_item ->> 'mediaType' not in ('image/png', 'image/jpeg')
       or (v_item ->> 'width') !~ '^[0-9]{1,4}$'
       or (v_item ->> 'height') !~ '^[0-9]{1,4}$' then
      raise exception 'Invalid assistant images' using errcode = '22023';
    end if;
    v_media_type := v_item ->> 'mediaType';
    v_width := (v_item ->> 'width')::integer;
    v_height := (v_item ->> 'height')::integer;
    if v_width not between 1 and 8000 or v_height not between 1 and 8000
       or octet_length(v_item ->> 'data') > 1400000 then
      raise exception 'Invalid assistant images' using errcode = '22023';
    end if;
    begin
      v_content := decode(v_item ->> 'data', 'base64');
    exception when others then
      raise exception 'Invalid assistant images' using errcode = '22023';
    end;
    if octet_length(v_content) not between 64 and 1048576
       or (v_media_type = 'image/png'
           and substring(v_content from 1 for 8) <> '\x89504e470d0a1a0a'::bytea)
       or (v_media_type = 'image/jpeg'
           and substring(v_content from 1 for 3) <> '\xffd8ff'::bytea) then
      raise exception 'Invalid assistant images' using errcode = '22023';
    end if;
    v_decoded := v_decoded || v_content;
    v_media_types := v_media_types || v_media_type;
    v_widths := v_widths || v_width;
    v_heights := v_heights || v_height;
    v_hashes := v_hashes || encode(extensions.digest(v_content, 'sha256'), 'hex');
  end loop;

  select run.id, run.thread_id, run.request_message_id, run.status
  into v_run
  from public.assistant_runs run
  where run.id = p_run_id
    and run.tenant_id = v_authority.tenant_id
    and run.actor_user_id = v_authority.actor_user_id
    and run.authority_fingerprint = v_authority.authority_fingerprint
  for update;
  if not found or v_run.status <> 'running' or v_run.request_message_id is null then
    raise exception 'Assistant run is unavailable' using errcode = '42501';
  end if;

  -- Repetir el mismo turno (el gateway reintenta una corrida reclamada) no
  -- duplica: las mismas imágenes en el mismo orden ya están.
  select array_agg(image.sha256 order by image.ordinal) into v_existing
  from public.assistant_message_images image
  where image.message_id = v_run.request_message_id;
  if v_existing is not null then
    if v_existing <> v_hashes then
      raise exception 'Assistant images were already attached' using errcode = '22023';
    end if;
  else
    for v_ordinal in 1 .. cardinality(v_decoded) loop
      insert into public.assistant_message_images (
        tenant_id, actor_user_id, thread_id, message_id, ordinal, media_type,
        width, height, byte_size, sha256, content
      ) values (
        v_authority.tenant_id, v_authority.actor_user_id, v_run.thread_id,
        v_run.request_message_id, v_ordinal, v_media_types[v_ordinal],
        v_widths[v_ordinal], v_heights[v_ordinal],
        octet_length(v_decoded[v_ordinal]), v_hashes[v_ordinal],
        v_decoded[v_ordinal]
      );
    end loop;
  end if;

  return jsonb_build_object(
    'messageId', v_run.request_message_id,
    'images', (
      select jsonb_agg(jsonb_build_object(
        'ordinal', image.ordinal,
        'mediaType', image.media_type,
        'sha256', image.sha256
      ) order by image.ordinal)
      from public.assistant_message_images image
      where image.message_id = v_run.request_message_id
    )
  );
end;
$$;

create or replace function public.assistant_thread_images_v1(p_thread_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '8s'
as $$
declare
  v_authority record;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_current_authority_internal_v1() authority;
  if p_thread_id is null then
    raise exception 'Invalid assistant thread' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.assistant_threads thread
    where thread.id = p_thread_id
      and thread.tenant_id = v_authority.tenant_id
      and thread.actor_user_id = v_authority.actor_user_id
      and thread.state = 'active'
      and thread.authority_fingerprint = v_authority.authority_fingerprint
      and thread.transcript_expires_at > statement_timestamp()
  ) then
    raise exception 'Assistant thread is unavailable' using errcode = '42501';
  end if;
  -- Las ocho más recientes: el modelo lee lo que se está conversando, no
  -- toda la historia. `encode` corta el base64 en líneas; se juntan.
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'messageId', recent.message_id,
      'ordinal', recent.ordinal,
      'mediaType', recent.media_type,
      'width', recent.width,
      'height', recent.height,
      'sha256', recent.sha256,
      'data', replace(encode(recent.content, 'base64'), E'\n', '')
    ) order by recent.sequence_no, recent.ordinal)
    from (
      select image.message_id, image.ordinal, image.media_type, image.width,
        image.height, image.sha256, image.content, message.sequence_no
      from public.assistant_message_images image
      join public.assistant_messages message on message.id = image.message_id
      where image.thread_id = p_thread_id
        and image.tenant_id = v_authority.tenant_id
        and image.actor_user_id = v_authority.actor_user_id
        and message.expires_at > statement_timestamp()
      order by message.sequence_no desc, image.ordinal desc
      limit 8
    ) recent
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.assistant_attach_message_images_v1(uuid, jsonb)
  from public, anon, authenticated, service_role;
revoke all on function public.assistant_thread_images_v1(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.assistant_attach_message_images_v1(uuid, jsonb)
  to authenticated;
grant execute on function public.assistant_thread_images_v1(uuid)
  to authenticated;

-- Copiada de producción el 2026-12-12; sólo se agrega `imageCount`.
create or replace function public.assistant_run_snapshot_internal_v1(
  p_run_id uuid,
  p_replayed boolean,
  p_lease_token uuid,
  p_fence_token bigint,
  p_lease_expires_at timestamp with time zone
)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
  select jsonb_build_object(
    'authorityTenantId', run.tenant_id,
    'actorUserId', run.actor_user_id,
    'authorityFingerprint', run.authority_fingerprint,
    'threadId', run.thread_id,
    'runId', run.id,
    'runNo', run.run_no,
    'runStatus', run.status,
    'replayed', p_replayed,
    'leaseToken', p_lease_token,
    'fenceToken', p_fence_token,
    'leaseExpiresAt', p_lease_expires_at,
    'nextProviderAttemptNo', coalesce((
      select max(attempt.attempt_no) + 1
      from public.assistant_provider_attempts attempt
      where attempt.run_id = run.id
    ), 1),
    'nextToolOrdinal', coalesce((
      select max(receipt.ordinal) + 1
      from public.assistant_tool_receipts receipt
      where receipt.run_id = run.id
    ), 1),
    'canonicalSummary', thread.canonical_summary,
    'canonicalMessages', coalesce((
      select jsonb_agg(jsonb_build_object(
        'messageId', visible.id,
        'sequenceNo', visible.sequence_no,
        'role', visible.role,
        'content', visible.content,
        'cards', visible.cards,
        'createdAt', visible.created_at,
        'imageCount', (
          select count(*)
          from public.assistant_message_images image
          where image.message_id = visible.id
        )
      ) order by visible.sequence_no)
      from (
        select message.id, message.sequence_no, message.role, message.content,
          message.cards, message.created_at
        from public.assistant_messages message
        where message.thread_id = run.thread_id
          and message.expires_at > statement_timestamp()
          and message.role in ('user', 'assistant')
          and not exists (
            select 1
            from public.assistant_runs terminal_run
            where terminal_run.request_message_id = message.id
              and terminal_run.status in ('failed', 'cancelled', 'timed_out')
          )
        order by message.sequence_no desc
        limit 20
      ) visible
    ), '[]'::jsonb),
    'response', case when response.id is null then null else jsonb_build_object(
      'messageId', response.id,
      'sequenceNo', response.sequence_no,
      'content', response.content,
      'cards', response.cards,
      'createdAt', response.created_at
    ) end
  )
  from public.assistant_runs run
  join public.assistant_threads thread on thread.id = run.thread_id
    and thread.state = 'active'
    and thread.authority_fingerprint = run.authority_fingerprint
    and thread.transcript_expires_at > statement_timestamp()
  left join public.assistant_messages response on response.id = run.response_message_id
    and response.expires_at > statement_timestamp()
  where run.id = p_run_id
    and run.expires_at > statement_timestamp()
$function$;

revoke all on function public.assistant_run_snapshot_internal_v1(
  uuid, boolean, uuid, bigint, timestamptz
) from public, anon, authenticated, service_role;

-- Copiada de producción el 2026-12-12; se agregan los pantallazos: la lista
-- numerada del hilo y, en cada mensaje, cuáles trae. El número es el orden
-- en la conversación («Pantallazo 2»), el mismo que lee el modelo.
create or replace function private.problem_report_get_v1(
  p_tenant_id uuid,
  p_report_id uuid
)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
  with numbered as (
    select image.message_id, image.media_type, image.width, image.height,
      image.byte_size, image.created_at,
      row_number() over (order by message.sequence_no, image.ordinal) as number
    from public.problem_reports report
    join public.assistant_message_images image
      on image.thread_id = report.thread_id
     and image.tenant_id = report.tenant_id
    join public.assistant_messages message on message.id = image.message_id
    where report.id = p_report_id and report.tenant_id = p_tenant_id
  )
  select jsonb_build_object(
    'id', report.id,
    'reportNo', report.report_no,
    'kind', report.kind,
    'title', report.title,
    'statement', report.statement,
    'evidence', report.evidence,
    'context', report.context,
    'reporterName', report.reporter_name,
    'status', report.status,
    'claimedBy', report.claimed_by,
    'attempts', report.attempts,
    'reply', report.reply,
    'feedbackNote', report.feedback_note,
    'createdAt', report.created_at,
    'timeline', report.timeline,
    'conversation', coalesce((
      select jsonb_agg(jsonb_build_object(
               'role', message.role,
               'at', message.created_at,
               'text', left(message.content, 4000),
               'images', coalesce((
                 select jsonb_agg(numbered.number order by numbered.number)
                 from numbered where numbered.message_id = message.id
               ), '[]'::jsonb)
             ) order by message.sequence_no)
        from (
          select recent.id, recent.role, recent.created_at, recent.content,
            recent.sequence_no
            from public.assistant_messages recent
           where recent.thread_id = report.thread_id
             and recent.tenant_id = report.tenant_id
             and recent.role in ('user', 'assistant')
           order by recent.sequence_no desc
           limit 40
        ) message
    ), '[]'::jsonb),
    'images', coalesce((
      select jsonb_agg(jsonb_build_object(
               'number', numbered.number,
               'mediaType', numbered.media_type,
               'width', numbered.width,
               'height', numbered.height,
               'bytes', numbered.byte_size,
               'at', numbered.created_at
             ) order by numbered.number)
        from numbered
    ), '[]'::jsonb)
  )
  from public.problem_reports report
  where report.id = p_report_id and report.tenant_id = p_tenant_id
$function$;

revoke all on function private.problem_report_get_v1(uuid, uuid)
  from public, anon, authenticated, service_role;

-- Un pantallazo del reporte, por su número, en base64 sin saltos de línea.
-- Null si el reporte no tiene ese número.
create or replace function private.problem_report_image_v1(
  p_tenant_id uuid,
  p_report_id uuid,
  p_number integer
)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
  select jsonb_build_object(
    'number', numbered.number,
    'mediaType', numbered.media_type,
    'data', replace(encode(numbered.content, 'base64'), E'\n', '')
  )
  from (
    select image.media_type, image.content,
      row_number() over (order by message.sequence_no, image.ordinal) as number
    from public.problem_reports report
    join public.assistant_message_images image
      on image.thread_id = report.thread_id
     and image.tenant_id = report.tenant_id
    join public.assistant_messages message on message.id = image.message_id
    where report.id = p_report_id and report.tenant_id = p_tenant_id
  ) numbered
  where numbered.number = p_number
$function$;

revoke all on function private.problem_report_image_v1(uuid, uuid, integer)
  from public, anon, authenticated, service_role;

commit;
