-- El collage de Instagram del sitio (dueño, 2026-12-01).
--
-- «En vez de ese video, podemos hacer como una integración que sea un bloque
-- como integrado de Instagram… como un collage… de las últimas publicaciones
-- o las historias». Lo aprobó en el lienzo «Portada con Instagram» y pidió
-- «construye el collage en el editor». La «Galería» del editor gana la forma
-- «Collage» y la fuente «Instagram»; esto es lo que le da las fotos.
--
-- Tres piezas, todas del servicio (ni la app ni la tienda las llaman):
--
--   * `meta_instagram_media_checks`: cuándo se miró por última vez la cuenta
--     de Instagram de un canal, cuántas fotos quedaron y con qué error. El
--     barrido programado de los canales de Meta
--     (`dispatch_meta_channel_sweeps`, minutos 7, 22, 37 y 52) despacha
--     ahora también un canal de Instagram cuya cuenta no se miró en 14
--     minutos (una hora si la última vez falló), aunque no tenga nombres ni
--     archivos pendientes.
--
--   * `website_instagram_media_state_v1`: el cliente y lo que ya está
--     guardado, para que el barrido baje sólo las fotos nuevas.
--
--   * `record_website_instagram_media_v1`: guarda lo nuevo en la
--     configuración del sitio (`website_settings`, clave
--     `instagram_media_v1`), donde la tienda y el editor ya leen las reseñas
--     de Google. La tienda la recibe con su armazón y su huella
--     (`website_settings` ya está vigilada); el editor, con el resto de la
--     configuración. La clave no es sensible
--     (`website_setting_is_sensitive`): se lee en público, como la tienda
--     la muestra.
--
-- Instagram entrega sólo las historias de las últimas 24 horas y sus enlaces
-- de imagen vencen. El barrido sube cada foto a
-- `vinabike-assets/website/instagram/<tenant>/` y la historia queda aunque
-- venza en Instagram. Lo que se borró en Instagram sale: una historia que
-- desaparece antes de sus 24 horas y una publicación que ya no está entre las
-- que la cuenta lista. Las historias del archivo que se importaron a mano
-- (`origin = archive`) no las toca ninguna de las dos reglas. Quedan las 60
-- más nuevas.

create table if not exists public.meta_instagram_media_checks (
  channel_id uuid primary key references public.meta_channels(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  checked_at timestamptz not null default now(),
  last_error text
    check (last_error is null or char_length(last_error) between 1 and 120),
  items_stored integer not null default 0 check (items_stored >= 0)
);

comment on table public.meta_instagram_media_checks is
  'When meta-channel-sweep last read the Instagram account of a channel for the site collage, how many photos the site keeps and the error of that read. dispatch_meta_channel_sweeps posts the channel again 14 minutes later (an hour after an error). Service only.';

alter table public.meta_instagram_media_checks enable row level security;
revoke all on public.meta_instagram_media_checks from public, anon, authenticated;

-- The items the site keeps for a tenant, as stored; an absent or unreadable
-- value is an empty list, never an error.
create or replace function private.website_instagram_media_items_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_value text;
  v_json jsonb;
begin
  select setting.value into v_value
  from public.website_settings setting
  where setting.tenant_id = p_tenant_id
    and setting.key = 'instagram_media_v1';
  if v_value is null then
    return '[]'::jsonb;
  end if;
  begin
    v_json := v_value::jsonb;
  exception when others then
    return '[]'::jsonb;
  end;
  if jsonb_typeof(v_json) <> 'object' or jsonb_typeof(v_json->'items') <> 'array' then
    return '[]'::jsonb;
  end if;
  return v_json->'items';
end;
$$;

revoke all on function private.website_instagram_media_items_v1(uuid)
  from public, anon, authenticated, service_role;

create or replace function public.website_instagram_media_state_v1(
  p_channel_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_tenant_id uuid;
  v_items jsonb;
begin
  if v_role <> 'service_role' then
    raise exception 'Instagram media requires service role'
      using errcode = '42501';
  end if;

  select channel.tenant_id into v_tenant_id
  from public.meta_channels channel
  where channel.id = p_channel_id
    and channel.is_active
    and channel.provider = 'instagram';
  if not found then
    return null;
  end if;

  v_items := private.website_instagram_media_items_v1(v_tenant_id);
  return jsonb_build_object(
    'tenant_id', v_tenant_id,
    'ids', coalesce(
      (select jsonb_agg(item->>'id') from jsonb_array_elements(v_items) item),
      '[]'::jsonb
    )
  );
end;
$$;

comment on function public.website_instagram_media_state_v1(uuid) is
  'Service only: the tenant of an active Instagram channel and the ids of the photos its site already keeps (website_settings instagram_media_v1), so meta-channel-sweep downloads only new ones. Null for another channel.';

revoke all on function public.website_instagram_media_state_v1(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.website_instagram_media_state_v1(uuid)
  to service_role;

create or replace function public.record_website_instagram_media_v1(
  p_channel_id uuid,
  p_items jsonb default '[]'::jsonb,
  p_live_story_ids text[] default null,
  p_listed_post_ids text[] default null,
  p_error text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_tenant_id uuid;
  v_error text := left(nullif(btrim(coalesce(p_error, '')), ''), 120);
  v_old jsonb;
  v_new jsonb := '[]'::jsonb;
  v_item jsonb;
  v_image text;
  v_permalink text;
  v_merged jsonb;
  v_kept jsonb;
  v_oldest_listed timestamptz;
  v_added integer;
  v_removed integer;
begin
  if v_role <> 'service_role' then
    raise exception 'Instagram media requires service role'
      using errcode = '42501';
  end if;

  select channel.tenant_id into v_tenant_id
  from public.meta_channels channel
  where channel.id = p_channel_id
    and channel.is_active
    and channel.provider = 'instagram';
  if not found then
    return null;
  end if;

  if p_items is not null and jsonb_typeof(p_items) <> 'array' then
    raise exception 'Instagram media items must be an array'
      using errcode = '22023';
  end if;

  -- Every new item is the sweep's own upload to this tenant's folder, with
  -- a link to Instagram or none.
  for v_item in
    select item from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) item
  loop
    v_image := v_item->>'image';
    v_permalink := nullif(v_item->>'permalink', '');
    if jsonb_typeof(v_item) <> 'object'
       or coalesce(v_item->>'id', '') !~ '^[A-Za-z0-9_.:-]{1,100}$'
       or coalesce(v_item->>'kind', '') not in ('story', 'post')
       or coalesce(v_item->>'type', '') not in ('IMAGE', 'VIDEO', 'CAROUSEL_ALBUM')
       or coalesce(v_item->>'origin', 'api') not in ('api', 'archive')
       or nullif(v_item->>'taken_at', '') is null
       or coalesce(v_image, '') !~ (
         '^https://[a-z0-9]{20}\.supabase\.co/storage/v1/object/public/vinabike-assets/website/instagram/'
         || v_tenant_id::text
         || '/[A-Za-z0-9_.:-]{1,140}\.(jpg|png|webp)$'
       )
       or (v_permalink is not null
           and v_permalink !~ '^https://www\.instagram\.com/[A-Za-z0-9_./?=&%-]{1,255}$')
    then
      raise exception 'Instagram media item is not valid'
        using errcode = '22023';
    end if;
    v_new := v_new || jsonb_build_array(jsonb_build_object(
      'id', v_item->>'id',
      'kind', v_item->>'kind',
      'type', v_item->>'type',
      'image', v_image,
      'permalink', v_permalink,
      'taken_at', to_char(
        (v_item->>'taken_at')::timestamptz at time zone 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS"Z"'
      ),
      'origin', coalesce(v_item->>'origin', 'api')
    ));
  end loop;

  v_old := private.website_instagram_media_items_v1(v_tenant_id);

  -- The new data of an item wins; what the sweep did not send stays.
  v_merged := v_new || coalesce((
    select jsonb_agg(old_item)
    from jsonb_array_elements(v_old) old_item
    where not exists (
      select 1 from jsonb_array_elements(v_new) new_item
      where new_item->>'id' = old_item->>'id'
    )
  ), '[]'::jsonb);

  select min((item->>'taken_at')::timestamptz) into v_oldest_listed
  from jsonb_array_elements(v_merged) item
  where item->>'kind' = 'post'
    and item->>'id' = any(coalesce(p_listed_post_ids, '{}'::text[]));

  select coalesce(jsonb_agg(kept.item order by kept.taken_at desc, kept.item->>'id'), '[]'::jsonb)
    into v_kept
  from (
    select item, (item->>'taken_at')::timestamptz as taken_at
    from jsonb_array_elements(v_merged) item
    where not (
      -- A story of the account that left /stories before its 24 hours was
      -- deleted (23 hours: one that just expired is not taken for deleted).
      p_live_story_ids is not null
      and item->>'origin' = 'api'
      and item->>'kind' = 'story'
      and (item->>'taken_at')::timestamptz > clock_timestamp() - interval '23 hours'
      and not (item->>'id' = any(p_live_story_ids))
    )
    and not (
      -- A post newer than the oldest the account still lists, and not among
      -- them, was deleted.
      v_oldest_listed is not null
      and item->>'origin' = 'api'
      and item->>'kind' = 'post'
      and (item->>'taken_at')::timestamptz >= v_oldest_listed
      and not (item->>'id' = any(p_listed_post_ids))
    )
    order by (item->>'taken_at')::timestamptz desc, item->>'id'
    limit 60
  ) kept;

  select count(*)::integer into v_added
  from jsonb_array_elements(v_kept) item
  where not exists (
    select 1 from jsonb_array_elements(v_old) old_item
    where old_item->>'id' = item->>'id'
  );
  v_removed := jsonb_array_length(v_old) + v_added - jsonb_array_length(v_kept);

  if v_kept is distinct from v_old then
    insert into public.website_settings as setting (
      tenant_id, key, value, description, updated_at
    ) values (
      v_tenant_id,
      'instagram_media_v1',
      jsonb_build_object('version', 1, 'items', v_kept)::text,
      'Instagram photos of the site collage (Galería › Fuente Instagram): written by meta-channel-sweep through record_website_instagram_media_v1.',
      clock_timestamp()
    )
    on conflict (tenant_id, key) do update
    set value = excluded.value,
        updated_at = excluded.updated_at;
  end if;

  insert into public.meta_instagram_media_checks as check_row (
    channel_id, tenant_id, checked_at, last_error, items_stored
  ) values (
    p_channel_id, v_tenant_id, clock_timestamp(), v_error, jsonb_array_length(v_kept)
  )
  on conflict (channel_id) do update
  set tenant_id = excluded.tenant_id,
      checked_at = excluded.checked_at,
      last_error = excluded.last_error,
      items_stored = excluded.items_stored;

  return jsonb_build_object(
    'stored', jsonb_array_length(v_kept),
    'added', v_added,
    'removed', v_removed,
    'changed', v_kept is distinct from v_old
  );
end;
$$;

comment on function public.record_website_instagram_media_v1(uuid, jsonb, text[], text[], text) is
  'Service only: stores the Instagram photos meta-channel-sweep uploaded for the site collage (website_settings instagram_media_v1, newest first, at most 60) and when the account was read. p_live_story_ids (what /stories answered) and p_listed_post_ids (what /media answered) take out what was deleted on Instagram; a null list leaves that kind as it is. Null for another channel.';

revoke all on function public.record_website_instagram_media_v1(uuid, jsonb, text[], text[], text)
  from public, anon, authenticated, service_role;
grant execute on function public.record_website_instagram_media_v1(uuid, jsonb, text[], text[], text)
  to service_role;

-- The scheduled dispatch, as `20261110100000` left it, plus the Instagram
-- account of a channel whose photos are due.
create or replace function public.dispatch_meta_channel_sweeps()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_endpoint text;
  v_channel record;
  v_token text;
  v_count integer := 0;
begin
  select runtime.endpoint into v_endpoint
  from public.meta_channel_sweep_runtime runtime
  where runtime.singleton and runtime.enabled;
  if v_endpoint is null then
    return 0;
  end if;

  -- Nothing is posted for a channel with nothing due, or with a ticket still
  -- out: a quiet account costs two reads per run and no request.
  for v_channel in
    select channel.id, channel.tenant_id
    from public.meta_channels channel
    where channel.is_active
      and (
        exists (
          select 1
          from public.meta_conversation_bindings binding
          where binding.channel_id = channel.id
            and binding.tenant_id = channel.tenant_id
            and public.meta_contact_profile_due(
              binding.contact_name, binding.username, binding.profile_checked_at
            )
        )
        or exists (
          select 1
          from public.meta_webhook_events event
          where event.channel_id = channel.id
            and event.tenant_id = channel.tenant_id
            and public.meta_message_media_due(event)
        )
        -- The site collage: the account's stories and posts every quarter
        -- of an hour (an hour after a failed read).
        or (
          channel.provider = 'instagram'
          and not exists (
            select 1
            from public.meta_instagram_media_checks check_row
            where check_row.channel_id = channel.id
              and check_row.checked_at > clock_timestamp() - case
                when check_row.last_error is null then interval '14 minutes'
                else interval '1 hour'
              end
          )
        )
      )
      and not exists (
        select 1
        from public.meta_channel_sweep_tickets ticket
        where ticket.channel_id = channel.id
          and ticket.lease_until > clock_timestamp()
      )
    order by channel.id
    limit 20
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.meta_channel_sweep_tickets as ticket (
      channel_id, tenant_id, token_hash, lease_until, dispatched_at
    ) values (
      v_channel.id,
      v_channel.tenant_id,
      encode(extensions.digest(v_token, 'sha256'), 'hex'),
      clock_timestamp() + interval '2 minutes',
      clock_timestamp()
    )
    on conflict (channel_id) do update
    set tenant_id = excluded.tenant_id,
        token_hash = excluded.token_hash,
        lease_until = excluded.lease_until,
        dispatched_at = excluded.dispatched_at;
    perform net.http_post(
      url := v_endpoint,
      headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
      body := jsonb_build_object('channel_id', v_channel.id, 'token', v_token),
      timeout_milliseconds := 120000
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

comment on function public.dispatch_meta_channel_sweeps() is
  'Scheduled: posts a single-use ticket to meta-channel-sweep for each active Meta channel with contact names or message files due, and for each Instagram channel whose account was not read for the site collage in 14 minutes (an hour after an error).';

revoke all on function public.dispatch_meta_channel_sweeps()
  from public, anon, authenticated, service_role;
grant execute on function public.dispatch_meta_channel_sweeps()
  to service_role;
