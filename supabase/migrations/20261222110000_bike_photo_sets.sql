-- Las fotos con que se ingresa una bici (dueño, 2026-12-21: «al apuntar la
-- bicicleta con la distancia correcta y el ángulo correcto la cámara saque sola
-- la foto»). La foto no queda como imagen de la bici: con ella se llenan sus
-- datos y, en 20261222120000, se hace su imagen de catálogo.
--
-- · Un juego es una bici vista una vez: la foto completa y, si las hay, el
--   cambio, el manubrio y los recortes. Las sube la app al depósito privado
--   `vinabike-files`, en `<taller>/bike-intake/<juego>/<nombre>.jpg`.
-- · El juego nace antes que la bici: `bike_id` se llena al guardarla. Nadie
--   espera al servidor para guardar ni para seguir.
-- · La app lee su taller por RLS y escribe sólo con estas órdenes. Lo leído lo
--   escribe `bike-intake-read` con la llave de servicio.
-- · Interruptor: `company_settings.bike_camera_mode`. `on` prende; `test` atiende
--   a la app de prueba sin mostrarle la cámara a nadie; sin fila, apagado.
--
-- Ver supabase/tests/bike_photo_sets.sql.
begin;
set local lock_timeout = '5s';

create table public.bike_photo_sets (
  id uuid primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  bike_id uuid references public.bikes(id) on delete set null,
  created_by uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  files text[] not null check (
    'full' = any (files)
    and files <@ array['full', 'drivetrain', 'cockpit', 'zoom-1', 'zoom-2', 'zoom-3', 'zoom-4', 'zoom-5']),
  reading jsonb check (jsonb_typeof(reading) = 'object'),
  reading_status text not null default 'pending' check (reading_status in ('pending', 'seen', 'done', 'failed')),
  reading_error text check (char_length(reading_error) <= 80),
  -- Cuántas veces se le pidió a Claude. Un juego no lee sin fin.
  read_calls integer not null default 0,
  portrait_status text not null default 'queued'
    check (portrait_status in ('queued', 'making', 'done', 'waiting_credit', 'failed')),
  portrait_path text,
  portrait_error text check (char_length(portrait_error) <= 80),
  portrait_attempts integer not null default 0,
  portrait_next_at timestamptz not null default clock_timestamp(),
  portrait_token_hash text,
  portrait_lease_until timestamptz
);
create index bike_photo_sets_by_bike on public.bike_photo_sets (bike_id) where bike_id is not null;
create index bike_photo_sets_by_day on public.bike_photo_sets (tenant_id, created_at desc);
comment on table public.bike_photo_sets is
  'Un juego de fotos del ingreso de una bici: lo leído y su imagen de catálogo. Las fotos son privadas.';

alter table public.bike_photo_sets enable row level security;
create policy bike_photo_sets_select on public.bike_photo_sets for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));
revoke all on public.bike_photo_sets from public, anon, authenticated, service_role;
-- Todo menos el boleto de la imagen.
grant select (id, tenant_id, bike_id, created_by, created_at, files, reading, reading_status, reading_error,
              portrait_status, portrait_path) on public.bike_photo_sets to authenticated;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Lo confirmado vive en la ficha de la bici y su imagen, en la bici. No repetir la lectura.',
       array['bike_photo_sets']),$more$);
end
$policy$;

create function public.bike_camera_mode_internal(p_tenant uuid)
returns text language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select case lower(btrim(s.value, '" ')) when 'on' then 'on' when 'test' then 'test' end
                     from public.company_settings s
                    where s.tenant_id = p_tenant and s.key = 'bike_camera_mode' limit 1), 'off')
$$;

-- El juego como lo ve la app.
create function public.bike_photo_set_json_internal(p_set public.bike_photo_sets)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object(
    'id', p_set.id, 'tenantId', p_set.tenant_id, 'bikeId', p_set.bike_id, 'createdAt', p_set.created_at,
    'files', p_set.files, 'reading', p_set.reading, 'readingStatus', p_set.reading_status,
    'readingError', p_set.reading_error, 'portraitStatus', p_set.portrait_status, 'portraitPath', p_set.portrait_path)
$$;

-- El taller de quien llama, si trabaja en él.
create function public.bike_photo_shop_internal()
returns uuid language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.user_tenant_id();
begin
  if shop is null or auth.uid() is null or public.messaging_is_staff_in_tenant(shop) is not true then
    raise exception 'bike_photo_forbidden' using errcode = '42501';
  end if;
  return shop;
end
$$;

-- Al terminar de subir. Repetirla no cambia nada; con fotos nuevas las suma y la
-- lectura vuelve a quedar pendiente. Cuenta sólo lo que de verdad llegó.
create function public.bike_photo_set_start_v1(p_set_id uuid, p_files text[])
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
  insert into public.bike_photo_sets as mine (id, tenant_id, created_by, files)
  values (p_set_id, shop, auth.uid(), arrived)
  on conflict (id) do update
     set files = array(select unnest(mine.files) union select unnest(excluded.files) order by 1),
         reading_status = case when excluded.files <@ mine.files then mine.reading_status else 'pending' end
   where mine.tenant_id = excluded.tenant_id
  returning * into made;
  if not found then
    raise exception 'bike_photo_forbidden' using errcode = '42501';
  end if;
  return public.bike_photo_set_json_internal(made);
end
$$;

-- Al guardar la bici. También con la cámara recién apagada: lo que ya se sacó se
-- guarda igual.
create function public.bike_photo_set_attach_v1(p_set_id uuid, p_bike_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  mine public.bike_photo_sets%rowtype;
begin
  select * into mine from public.bike_photo_sets s where s.id = p_set_id and s.tenant_id = shop for update;
  if not found then
    return jsonb_build_object('error', 'set_not_found');
  end if;
  if mine.bike_id is distinct from p_bike_id then
    if mine.bike_id is not null then
      return jsonb_build_object('error', 'set_of_another_bike');
    end if;
    if not exists (select from public.bikes b where b.id = p_bike_id and b.tenant_id = shop) then
      return jsonb_build_object('error', 'bike_not_found');
    end if;
    update public.bike_photo_sets s set bike_id = p_bike_id where s.id = mine.id returning * into mine;
  end if;
  return public.bike_photo_set_json_internal(mine);
end
$$;

create function public.bike_photo_set_v1(p_set_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return (select public.bike_photo_set_json_internal(s) from public.bike_photo_sets s
           where s.id = p_set_id and s.tenant_id = shop);
end
$$;

-- Aparta una lectura. Contesta nulo si se puede, o por qué no: un error de la app
-- que pida en círculos no gasta el crédito del mes.
create function public.bike_photo_read_begin_v1(p_tenant_id uuid, p_set_id uuid, p_stage text)
returns text language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_photo_read_service_only' using errcode = '42501';
  end if;
  if public.bike_camera_mode_internal(p_tenant_id) = 'off' then
    return 'off';
  end if;
  if (select coalesce(sum(s.read_calls), 0) from public.bike_photo_sets s
       where s.tenant_id = p_tenant_id and s.created_at > clock_timestamp() - interval '1 day') >= 150 then
    return 'too_many_readings';
  end if;
  update public.bike_photo_sets s set read_calls = s.read_calls + 1, reading_error = null
   where s.id = p_set_id and s.tenant_id = p_tenant_id and s.read_calls < 8;
  return case when found then null else 'too_many_readings' end;
end
$$;

-- Lo leído. Si mientras tanto llegaron más fotos, sigue pendiente. Una búsqueda
-- que falla no borra lo que se vio, y una respuesta atrasada no pisa la completa.
create function public.bike_photo_read_finish_v1(
  p_tenant_id uuid, p_set_id uuid, p_stage text, p_files text[], p_reading jsonb, p_error text)
returns boolean language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'bike_photo_read_service_only' using errcode = '42501';
  end if;
  update public.bike_photo_sets s
     set reading = case when p_error is null then p_reading else s.reading end,
         reading_error = left(p_error, 80),
         reading_status = case when not (s.files <@ p_files) then 'pending'
                               when p_error is not null then 'failed'
                               when p_stage = 'see' and p_reading ->> 'clear' = 'true' then 'seen'
                               else 'done' end
   where s.id = p_set_id and s.tenant_id = p_tenant_id
     and not (s.reading_status = 'done' and (p_stage = 'see' or p_error is not null));
  return found;
end
$$;

revoke all on function public.bike_camera_mode_internal(uuid), public.bike_photo_set_json_internal(public.bike_photo_sets),
  public.bike_photo_shop_internal(), public.bike_photo_set_start_v1(uuid, text[]), public.bike_photo_set_attach_v1(uuid, uuid),
  public.bike_photo_set_v1(uuid), public.bike_photo_read_begin_v1(uuid, uuid, text),
  public.bike_photo_read_finish_v1(uuid, uuid, text, text[], jsonb, text)
  from public, anon, authenticated, service_role;
grant execute on function public.bike_photo_set_start_v1(uuid, text[]), public.bike_photo_set_attach_v1(uuid, uuid),
  public.bike_photo_set_v1(uuid) to authenticated;
grant execute on function public.bike_photo_read_begin_v1(uuid, uuid, text),
  public.bike_photo_read_finish_v1(uuid, uuid, text, text[], jsonb, text) to service_role;

-- Con qué modelo se lee. Parte sin examen: si sale uno nuevo, avisa y no cambia.
insert into public.claude_model_routes (route, label, line, model, switching)
values ('bike_photo_read', 'Fotos de una bici', 'opus', 'claude-opus-5-6', 'notice')
on conflict (route) do nothing;
insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'función nueva', route.changed_at
  from public.claude_model_routes route
 where route.route = 'bike_photo_read'
   and not exists (select from public.claude_model_changes change where change.route = route.route);

notify pgrst, 'reload schema';
commit;
