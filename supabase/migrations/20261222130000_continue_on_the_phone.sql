-- «Seguir en el celular» (dueño, 2026-12-21): «cuando uno esté haciendo el ingreso por
-- desktop, que uno pueda llevar la tarea de subir la foto al celular… y que me dé la
-- opción de terminar ahí en el celular con el diagnóstico rápido».
--
-- · El computador manda un traspaso y el teléfono de esa persona suena. Al tocar el aviso
--   se abre la cámara para esa bici. Las fotos y lo leído ya viven en `bike_photo_sets`:
--   el traspaso sólo dice cuál juego es, y las dos pantallas lo miran.
-- · El formulario del computador sigue siendo el único que guarda la bici y el trabajo.
--   Si en el teléfono piden el diagnóstico, el computador guarda y contesta con qué bici
--   de qué trabajo; ahí el teléfono abre la revisión de siempre.
-- · Las dos pantallas se enteran por el aviso de cambios de la tabla
--   (`broadcast_table_changes`), que lleva el número del traspaso y nada más.
-- · Un traspaso dura medio día. No guarda datos de la bici ni del cliente.
--
-- Ver supabase/tests/continue_on_the_phone.sql y bike-photo-intake-contract.md.
begin;
set local lock_timeout = '5s';

alter table public.user_fcm_tokens add column device_name text
  check (char_length(device_name) <= 60);
comment on column public.user_fcm_tokens.device_name is
  'Cómo se llama el teléfono en sus ajustes («Galaxy S23»). Lo escribe la app al registrarse, desde la versión que sabe abrir un traspaso.';

create table public.phone_handoffs (
  id uuid primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  created_by uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  to_user uuid not null,
  kind text not null check (kind in ('bike_photo', 'quick_review')),
  -- La bici, o el número que tendrá al guardarse.
  bike_id uuid not null,
  customer_id uuid references public.customers(id) on delete set null,
  -- El computador puede guardar el trabajo: el teléfono ofrece el diagnóstico.
  can_review boolean not null default false,
  set_id uuid references public.bike_photo_sets(id) on delete set null,
  job_bike_id uuid references public.mechanic_job_bikes(id) on delete set null,
  state text not null default 'sent' check (state in ('sent', 'open', 'photo', 'review', 'done', 'back')),
  moved_at timestamptz not null default clock_timestamp(),
  check (kind <> 'quick_review' or job_bike_id is not null or state in ('done', 'back'))
);
create index phone_handoffs_by_bike on public.phone_handoffs (bike_id) where state not in ('done', 'back');
create index phone_handoffs_by_sender on public.phone_handoffs (created_by, created_at desc);
comment on table public.phone_handoffs is
  'Una tarea que pasó del computador al teléfono: la foto de una bici o su diagnóstico rápido.';

alter table public.phone_handoffs enable row level security;
revoke all on public.phone_handoffs from public, anon, authenticated, service_role;
grant select on public.phone_handoffs to service_role;

create trigger table_changes_broadcast_insert after insert on public.phone_handoffs
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.phone_handoffs
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Un traspaso al teléfono dura horas. Lo que se hizo con él vive en la bici y en el trabajo.',
       array['phone_handoffs']),$more$);
end
$policy$;

-- Los teléfonos del taller, el de uno primero. Sólo los que la app usó hace poco y que ya
-- saben abrir un traspaso: el nombre lo escribe esa versión de la app, y a uno sin nombre
-- le llegaría un aviso que no abre nada.
create function public.phone_handoff_targets_v1()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return (
    select coalesce(jsonb_agg(jsonb_build_object('userId', phone.user_id, 'name', phone.name, 'device', phone.device,
                                                 'mine', phone.user_id = auth.uid())
                              order by phone.user_id <> auth.uid(), phone.name), '[]'::jsonb)
      from (
        select distinct on (person.user_id) person.user_id,
               coalesce(nullif(btrim(concat_ws(' ', worker.first_name, worker.last_name)), ''),
                        nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''), split_part(account.email, '@', 1), 'Equipo') as name,
               btrim(token.device_name) as device
          from public.user_profiles person
          join public.user_fcm_tokens token on token.user_id = person.user_id
          left join public.employees worker on worker.id = person.employee_id and worker.tenant_id = shop
          left join auth.users account on account.id = person.user_id
         where person.tenant_id = shop and person.is_active
           and token.device_type in ('android', 'ios') and nullif(btrim(token.device_name), '') is not null
           and token.updated_at > clock_timestamp() - interval '45 days'
         order by person.user_id, token.updated_at desc) phone);
end
$$;

create function public.phone_handoff_json_internal(p_handoff public.phone_handoffs)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object(
    'id', p_handoff.id, 'kind', p_handoff.kind, 'bikeId', p_handoff.bike_id, 'customerId', p_handoff.customer_id,
    'customerName', (select c.name from public.customers c where c.id = p_handoff.customer_id and c.tenant_id = p_handoff.tenant_id),
    'canReview', p_handoff.can_review, 'setId', p_handoff.set_id, 'jobBikeId', p_handoff.job_bike_id,
    'toUser', p_handoff.to_user, 'createdAt', p_handoff.created_at,
    'state', case when p_handoff.state not in ('done', 'back') and p_handoff.created_at < clock_timestamp() - interval '12 hours'
                  then 'back' else p_handoff.state end)
$$;

-- Hace sonar el teléfono. Que falle no detiene nada: en la pantalla está el código QR.
create function public.phone_handoff_ring_internal(p_tenant uuid, p_id uuid)
returns void language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  host text := public.bike_portrait_host_internal();
  secret text;
begin
  select s.decrypted_secret into secret from vault.decrypted_secrets s
   where s.name = 'push_notification_webhook_secret' and nullif(s.decrypted_secret, '') is not null
   order by s.created_at desc limit 1;
  if secret is null or host is null then
    return;
  end if;
  perform net.http_post(
    url := host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', secret),
    body := jsonb_build_object('type', 'PHONE_HANDOFF', 'table', 'phone_handoffs', 'schema', 'public',
                               'record', jsonb_build_object('id', p_id, 'tenant_id', p_tenant)),
    timeout_milliseconds := 5000);
exception when others then
  raise warning 'phone handoff ring: %', sqlstate;
end
$$;

-- Desde el computador. Con el trabajo ya guardado va el diagnóstico, y la bici y el
-- cliente salen de él; si no, la foto. Repetirla con el mismo número no lo manda dos
-- veces.
create function public.phone_handoff_start_v1(
  p_id uuid, p_to_user uuid, p_bike_id uuid default null, p_customer_id uuid default null,
  p_can_review boolean default false, p_job_bike_id uuid default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  mine public.phone_handoffs%rowtype;
  bike uuid := p_bike_id;
  customer uuid := p_customer_id;
begin
  select * into mine from public.phone_handoffs h where h.id = p_id;
  if found then
    if mine.tenant_id <> shop then
      raise exception 'bike_photo_forbidden' using errcode = '42501';
    end if;
    return public.phone_handoff_json_internal(mine);
  end if;
  if not exists (
       select from jsonb_array_elements(public.phone_handoff_targets_v1()) phone
        where phone ->> 'userId' = p_to_user::text) then
    return jsonb_build_object('error', 'no_phone');
  end if;
  if p_job_bike_id is not null then
    select b.bike_id, j.customer_id into bike, customer
      from public.mechanic_job_bikes b join public.mechanic_jobs j on j.id = b.job_id and j.tenant_id = b.tenant_id
     where b.id = p_job_bike_id and b.tenant_id = shop and b.bike_id = coalesce(p_bike_id, b.bike_id);
    if not found then
      return jsonb_build_object('error', 'job_not_found');
    end if;
  end if;
  if p_id is null or bike is null then
    return jsonb_build_object('error', 'bike_not_found');
  end if;
  if customer is not null and not exists (
       select from public.customers c where c.id = customer and c.tenant_id = shop) then
    return jsonb_build_object('error', 'customer_not_found');
  end if;
  if (select count(*) from public.phone_handoffs h
       where h.created_by = auth.uid() and h.created_at > clock_timestamp() - interval '1 hour') >= 40 then
    return jsonb_build_object('error', 'too_many');
  end if;
  update public.phone_handoffs h set state = 'back', moved_at = clock_timestamp()
   where h.tenant_id = shop and h.bike_id = bike and h.state not in ('done', 'back');
  insert into public.phone_handoffs (id, tenant_id, created_by, to_user, kind, bike_id, customer_id, can_review, job_bike_id)
  values (p_id, shop, auth.uid(), p_to_user, case when p_job_bike_id is null then 'bike_photo' else 'quick_review' end,
          bike, customer, p_can_review, p_job_bike_id)
  returning * into mine;
  perform public.phone_handoff_ring_internal(shop, mine.id);
  return public.phone_handoff_json_internal(mine);
end
$$;

create function public.phone_handoff_v1(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return (select public.phone_handoff_json_internal(h) from public.phone_handoffs h where h.id = p_id and h.tenant_id = shop);
end
$$;

-- Lo que va pasando. El teléfono abre, saca la foto, pide el diagnóstico o termina; el
-- computador lo trae de vuelta o contesta con el trabajo que guardó. Uno terminado ya no
-- se mueve: quien llega tarde recibe cómo quedó.
create function public.phone_handoff_move_v1(
  p_id uuid, p_to text, p_set_id uuid default null, p_job_bike_id uuid default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  mine public.phone_handoffs%rowtype;
begin
  select * into mine from public.phone_handoffs h where h.id = p_id and h.tenant_id = shop for update;
  if not found then
    return jsonb_build_object('error', 'handoff_not_found');
  end if;
  if mine.state in ('done', 'back') or mine.created_at < clock_timestamp() - interval '12 hours' then
    return public.phone_handoff_json_internal(mine);
  end if;
  if p_to = 'photo' and not exists (
       select from public.bike_photo_sets s where s.id = p_set_id and s.tenant_id = shop) then
    return jsonb_build_object('error', 'set_not_found');
  end if;
  if p_to = 'saved' and not exists (
       select from public.mechanic_job_bikes b where b.id = p_job_bike_id and b.tenant_id = shop and b.bike_id = mine.bike_id) then
    return jsonb_build_object('error', 'job_not_found');
  end if;
  if p_to = 'review' and not (mine.can_review or mine.job_bike_id is not null) then
    return jsonb_build_object('error', 'no_review');
  end if;
  if p_to not in ('open', 'photo', 'review', 'saved', 'done', 'back') then
    return jsonb_build_object('error', 'unknown_move');
  end if;
  update public.phone_handoffs h
     set state = case p_to when 'open' then case mine.state when 'sent' then 'open' else mine.state end
                           -- Guardar el trabajo no le quita la foto ni el diagnóstico a nadie.
                           when 'saved' then mine.state
                           -- Otra foto después de pedir el diagnóstico no lo olvida.
                           when 'photo' then case mine.state when 'review' then 'review' else 'photo' end
                           else p_to end,
         set_id = case when p_to = 'photo' then p_set_id else mine.set_id end,
         job_bike_id = case when p_to = 'saved' then p_job_bike_id else mine.job_bike_id end,
         moved_at = clock_timestamp()
   where h.id = mine.id returning * into mine;
  return public.phone_handoff_json_internal(mine);
end
$$;

revoke all on function public.phone_handoff_targets_v1(), public.phone_handoff_json_internal(public.phone_handoffs),
  public.phone_handoff_ring_internal(uuid, uuid), public.phone_handoff_start_v1(uuid, uuid, uuid, uuid, boolean, uuid),
  public.phone_handoff_v1(uuid), public.phone_handoff_move_v1(uuid, text, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.phone_handoff_targets_v1(), public.phone_handoff_start_v1(uuid, uuid, uuid, uuid, boolean, uuid),
  public.phone_handoff_v1(uuid), public.phone_handoff_move_v1(uuid, text, uuid, uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
