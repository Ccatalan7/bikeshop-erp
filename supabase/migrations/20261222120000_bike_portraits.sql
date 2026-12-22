-- La imagen de catálogo de una bici, hecha con la foto de su ingreso (dueño,
-- 2026-12-21: «yo no quiero que la dejen guardado con la foto porque se va a ver
-- muy desordenado. Quiero que con esa foto la pasen a como el tipo de imágenes que
-- ya están subidos», y «nos quedamos con GPT»).
--
-- · Se pide sola apenas la lectura dice que la foto sirve. La base manda un boleto
--   de un solo uso a `bike-portrait`; nadie más puede pedir una imagen, porque
--   cada una cuesta plata.
-- · Sin saldo en OpenAI no se pierde nada: queda esperando, se prueba cada seis
--   horas y, cuando una sale, siguen las demás.
-- · Nunca tapa una imagen que alguien puso. Sí reemplaza a la que hizo antes para
--   la misma bici.
-- · Vive en la carpeta de su bici, como toda foto de una bici: lo exigen la base al
--   guardarla y el respaldo al restaurarla. Por eso el juego sabe desde el principio
--   qué número tendrá la bici (`draft_bike_id`): la imagen suele estar antes.
-- · Llega sola, y no es un cambio de otra persona: quien estaba editando la bici
--   guarda igual, y no la borra por no haberla visto.
--
-- Ver supabase/tests/bike_portraits.sql y bike-photo-intake-contract.md.
begin;
set local lock_timeout = '5s';

alter table public.bike_photo_sets
  add column draft_bike_id uuid,
  add column portrait_at timestamptz,
  add column portrait_usd numeric(8, 4),
  add column portrait_over timestamptz,
  add column portrait_on timestamptz;
comment on column public.bike_photo_sets.draft_bike_id is 'El número que tendrá la bici al guardarse.';
comment on column public.bike_photo_sets.portrait_at is 'Cuándo se pidió su imagen por última vez.';
comment on column public.bike_photo_sets.portrait_on is
  'La versión de la bici (`updated_at`) que dejó la imagen al llegar; `portrait_over` es la que había.';
comment on column public.bike_photo_sets.portrait_usd is 'Lo que cobró OpenAI por su imagen.';
create index bike_photo_sets_portrait_due on public.bike_photo_sets (portrait_next_at)
  where portrait_status in ('queued', 'making', 'waiting_credit');

-- Al terminar de subir (20261222110000), ahora con el número que tendrá la bici.
drop function public.bike_photo_set_start_v1(uuid, text[]);
create function public.bike_photo_set_start_v1(p_set_id uuid, p_files text[], p_bike_id uuid default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  arrived text[];
  made public.bike_photo_sets%rowtype;
begin
  if public.bike_camera_mode_internal(shop) = 'off' then
    return jsonb_build_object('error', 'off');
  end if;
  select array_agg(photo order by photo) into arrived
    from unnest(array['full', 'drivetrain', 'cockpit', 'zoom-1', 'zoom-2', 'zoom-3', 'zoom-4', 'zoom-5']) photo
   where (photo = any (p_files) or photo || '.jpg' = any (p_files))
     and exists (select from storage.objects o
                  where o.bucket_id = 'vinabike-files'
                    and o.name = shop || '/bike-intake/' || p_set_id || '/' || photo || '.jpg');
  if p_set_id is null or arrived is null or not ('full' = any (arrived)) then
    return jsonb_build_object('error', 'full_photo_missing');
  end if;
  insert into public.bike_photo_sets as mine (id, tenant_id, created_by, files, draft_bike_id)
  values (p_set_id, shop, auth.uid(), arrived, p_bike_id)
  on conflict (id) do update
     set files = array(select unnest(mine.files) union select unnest(excluded.files) order by 1),
         draft_bike_id = coalesce(mine.draft_bike_id, excluded.draft_bike_id),
         reading_status = case when excluded.files <@ mine.files then mine.reading_status else 'pending' end
   where mine.tenant_id = excluded.tenant_id
  returning * into made;
  if not found then
    raise exception 'bike_photo_forbidden' using errcode = '42501';
  end if;
  return public.bike_photo_set_json_internal(made);
end
$$;

-- La dirección de este proyecto. Sale de la función que ya transcribe los audios:
-- así un respaldo restaurado en otra parte no llama a la base de verdad.
create function public.bike_portrait_host_internal()
returns text language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select substring(r.endpoint from '^(https?://[^/]+)/functions/v1/message-transcribe$')
    from public.message_transcript_runtime r where r.singleton
$$;

-- Dónde va la imagen de un juego: en la carpeta de su bici. Nulo si no se sabe cuál.
create function public.bike_portrait_path_internal(p_set public.bike_photo_sets)
returns text language sql immutable set search_path = pg_catalog, public, pg_temp as $$
  select p_set.tenant_id || '/' || coalesce(p_set.bike_id, p_set.draft_bike_id) || '/portrait-' || p_set.id || '.jpg'
$$;

create function public.dispatch_bike_portraits(p_set_id uuid default null)
returns integer language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  host text := public.bike_portrait_host_internal();
  due record;
  ticket text;
  sent integer := 0;
begin
  if host is null then
    return 0;
  end if;
  -- Una que se colgó vuelve a la fila; a la tercera se deja.
  update public.bike_photo_sets s
     set portrait_status = case when s.portrait_attempts >= 3 then 'failed' else 'queued' end,
         portrait_error = 'timeout', portrait_token_hash = null, portrait_lease_until = null,
         portrait_next_at = clock_timestamp() + interval '10 minutes'
   where s.portrait_status = 'making' and s.portrait_lease_until < clock_timestamp();

  for due in
    select s.id, s.tenant_id from public.bike_photo_sets s
     where s.portrait_status in ('queued', 'waiting_credit') and s.portrait_next_at <= clock_timestamp()
       and (p_set_id is null or s.id = p_set_id)
       and s.reading ->> 'clear' = 'true' and public.bike_portrait_path_internal(s) is not null
       and s.created_at > clock_timestamp() - interval '30 days'
       -- Un ingreso que nadie guardó se hace sólo mientras la persona lo mira.
       and (s.bike_id is not null or s.created_at > clock_timestamp() - interval '1 hour')
       and public.bike_camera_mode_internal(s.tenant_id) <> 'off'
     order by s.created_at
     limit 5
     for update skip locked
  loop
    -- Tope del día: una falla que se repite no se come el saldo.
    if (select count(*) from public.bike_photo_sets s
         where s.tenant_id = due.tenant_id and s.portrait_at > clock_timestamp() - interval '1 day'
           and s.portrait_status in ('making', 'done')) >= 40 then
      continue;
    end if;
    ticket := encode(extensions.gen_random_bytes(32), 'hex');
    update public.bike_photo_sets s
       set portrait_status = 'making', portrait_attempts = s.portrait_attempts + 1, portrait_error = null,
           portrait_at = clock_timestamp(), portrait_lease_until = clock_timestamp() + interval '6 minutes',
           portrait_token_hash = encode(extensions.digest(ticket, 'sha256'), 'hex')
     where s.id = due.id;
    perform net.http_post(
      url := host || '/functions/v1/bike-portrait',
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('set_id', due.id, 'token', ticket),
      timeout_milliseconds := 10000);
    sent := sent + 1;
  end loop;
  return sent;
end
$$;

-- La función canjea el boleto y recibe qué foto mirar y dónde dejar la imagen.
create function public.redeem_bike_portrait_v1(p_set_id uuid, p_token text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  mine public.bike_photo_sets%rowtype;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_portrait_service_only' using errcode = '42501';
  end if;
  update public.bike_photo_sets s set portrait_token_hash = null
   where s.id = p_set_id and s.portrait_status = 'making' and s.portrait_lease_until > clock_timestamp()
     and s.portrait_token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning s.* into mine;
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'attempt', mine.portrait_attempts,
    'photo', mine.tenant_id || '/bike-intake/' || mine.id || '/full.jpg',
    'path', public.bike_portrait_path_internal(mine),
    -- Para que las letras salgan bien escritas: sólo lo que se leyó sin duda en la foto.
    'facts', (select coalesce(jsonb_object_agg(f.key, f.value ->> 'value'), '{}'::jsonb)
                from jsonb_each(coalesce(mine.reading -> 'facts', '{}'::jsonb)) f
               where f.key in ('brand', 'model', 'color') and f.value ->> 'confidence' = 'high'));
end
$$;

-- El resultado. Uno que llega tarde, cuando ya hay otro intento, no cuenta.
create function public.finish_bike_portrait_v1(
  p_set_id uuid, p_attempt integer, p_path text, p_usd numeric, p_error text)
returns text language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  mine public.bike_photo_sets%rowtype;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_portrait_service_only' using errcode = '42501';
  end if;
  update public.bike_photo_sets s
     set portrait_status = case
           when p_error is null then 'done'
           when p_error in ('no_credit', 'not_configured') then 'waiting_credit'
           when p_error in ('refused', 'photo_missing') or s.portrait_attempts >= 3 then 'failed'
           else 'queued' end,
         -- Sin saldo no es un intento: la foto no tiene la culpa.
         portrait_attempts = s.portrait_attempts
           - case when p_error in ('no_credit', 'not_configured') then 1 else 0 end,
         portrait_next_at = clock_timestamp()
           + case when p_error in ('no_credit', 'not_configured') then interval '6 hours' else interval '10 minutes' end,
         portrait_path = case when p_error is null then p_path else s.portrait_path end,
         portrait_usd = coalesce(p_usd, s.portrait_usd),
         portrait_error = left(p_error, 80), portrait_lease_until = null
   where s.id = p_set_id and s.portrait_status = 'making' and s.portrait_attempts = p_attempt
  returning s.* into mine;
  if not found then
    return 'late';
  end if;
  if p_error is null then
    -- Hay saldo: las que esperaban siguen en la próxima vuelta.
    update public.bike_photo_sets s set portrait_next_at = clock_timestamp()
     where s.tenant_id = mine.tenant_id and s.portrait_status = 'waiting_credit';
  end if;
  return mine.portrait_status;
end
$$;

-- Le pone la imagen a su bici, si no tiene otra que haya puesto alguien.
create function public.bike_portrait_place_internal(p_set public.bike_photo_sets)
returns boolean language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shelf text := public.bike_portrait_host_internal() || '/storage/v1/object/public/bike-images/';
  mine public.bikes%rowtype;
  landed timestamptz;
begin
  select * into mine from public.bikes b where b.id = p_set.bike_id and b.tenant_id = p_set.tenant_id for update;
  if not found or shelf is null or exists (
       select from unnest(mine.image_urls || mine.image_url) url
        where url <> '' and not starts_with(url, shelf || p_set.tenant_id || '/' || p_set.bike_id || '/portrait-')) then
    return false;
  end if;
  update public.bikes b
     set image_url = shelf || p_set.portrait_path, image_urls = array[shelf || p_set.portrait_path]
   where b.id = mine.id
  returning b.updated_at into landed;
  update public.bike_photo_sets s set portrait_over = mine.updated_at, portrait_on = landed where s.id = p_set.id;
  return true;
end
$$;

-- Si lo único que cambió en la bici desde que alguien la leyó es que llegó su imagen.
create function public.bike_portrait_landed_internal(p_bike uuid, p_seen timestamptz, p_now timestamptz)
returns boolean language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select exists (select from public.bike_photo_sets s
                  where s.bike_id = p_bike and s.portrait_over = p_seen and s.portrait_on = p_now)
$$;

do $save$
declare
  source text := pg_get_functiondef(
    'public.save_bike_aggregate_internal(text,uuid,uuid,timestamptz,timestamptz,jsonb,jsonb)'::regprocedure);
  anchor text := '    if p_expected_bike_updated_at is null' || chr(10)
    || '       or v_existing_bike.updated_at is distinct from p_expected_bike_updated_at then';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar el guardado de la bici';
  end if;
  execute replace(source, anchor, $more$    -- Su imagen de catálogo llegó mientras la editaban: no es un cambio de otra
    -- persona, y no se borra por no haberla visto (20261222120000).
    if public.bike_portrait_landed_internal(p_bike_id, p_expected_bike_updated_at, v_existing_bike.updated_at) then
      p_expected_bike_updated_at := v_existing_bike.updated_at;
      if nullif(btrim(p_bike_payload->>'image_url'), '') is null
         and coalesce(p_bike_payload->'image_urls', 'null'::jsonb) in ('null'::jsonb, '[]'::jsonb) then
        p_bike_payload := p_bike_payload - 'image_url' - 'image_urls';
      end if;
    end if;

$more$ || anchor);
end
$save$;

-- Lo leído pide la imagen; la imagen y la bici se juntan, llegue primero la que sea.
create function public.bike_photo_set_moves_internal()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  -- Nada de esto puede botar una lectura ni un guardado: queda el barrido.
  begin
    if new.reading_status in ('seen', 'done') and old.reading_status = 'pending' then
      perform public.dispatch_bike_portraits(new.id);
    end if;
    if new.portrait_status = 'done' and new.bike_id is not null
       and (old.portrait_status <> 'done' or old.bike_id is distinct from new.bike_id) then
      if new.portrait_path = public.bike_portrait_path_internal(new) then
        perform public.bike_portrait_place_internal(new);
      else
        -- Se guardó como otra bici que la prevista: se hace de nuevo, en su carpeta.
        update public.bike_photo_sets s
           set portrait_status = 'queued', portrait_attempts = 0, portrait_next_at = clock_timestamp()
         where s.id = new.id;
      end if;
    end if;
  exception when others then
    raise warning 'bike portrait: % %', sqlstate, sqlerrm;
  end;
  return null;
end
$$;
create trigger bike_photo_set_moves
  after update of reading_status, portrait_status, bike_id on public.bike_photo_sets
  for each row execute function public.bike_photo_set_moves_internal();

-- Sin saldo las imágenes esperan calladas: lo sabe quien puede cargarlo, donde ya ve el
-- crédito de Claude.
do $notice$
declare
  source text := pg_get_functiondef('public.claude_model_notices_v1()'::regprocedure);
  anchor text := '    with news as (' || chr(10);
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar los avisos de los modelos';
  end if;
  execute replace(source, anchor, anchor || $more$      select 'no_credit' as kind, 'openai' as model, max(waiting.portrait_at) as at,
             'Sin saldo en OpenAI: ' || count(*) || case when count(*) = 1 then ' imagen de bici espera'
               else ' imágenes de bicis esperan' end as text
        from public.bike_photo_sets waiting
       where waiting.tenant_id = v_tenant and waiting.portrait_status = 'waiting_credit' and waiting.portrait_at is not null
      having count(*) > 0
      union all
$more$);
end
$notice$;

revoke all on function public.bike_photo_set_start_v1(uuid, text[], uuid), public.bike_portrait_host_internal(),
  public.bike_portrait_path_internal(public.bike_photo_sets), public.dispatch_bike_portraits(uuid),
  public.redeem_bike_portrait_v1(uuid, text), public.finish_bike_portrait_v1(uuid, integer, text, numeric, text),
  public.bike_portrait_place_internal(public.bike_photo_sets), public.bike_portrait_landed_internal(uuid, timestamptz, timestamptz),
  public.bike_photo_set_moves_internal()
  from public, anon, authenticated, service_role;
grant execute on function public.bike_photo_set_start_v1(uuid, text[], uuid) to authenticated;
grant execute on function public.redeem_bike_portrait_v1(uuid, text),
  public.finish_bike_portrait_v1(uuid, integer, text, numeric, text) to service_role;

do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise notice 'Sin pg_cron: las imágenes que esperan no se barren solas';
    return;
  end if;
  perform cron.schedule('vinabike_bike_portraits', '6-59/10 * * * *', 'select public.dispatch_bike_portraits();');
end
$cron$;

notify pgrst, 'reload schema';
commit;
