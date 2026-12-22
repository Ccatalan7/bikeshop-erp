-- Vincular un computador con un celular (dueño, 2026-12-22): «al apretar pasarlo al
-- celular, me abra solo la aplicación en el celular. ¿No se podría hacer eso como alguna
-- especie de vinculación previa entre la aplicación de desktop y el celular mismo… y que
-- después esas vinculaciones uno las pueda administrar en settings?».
--
-- · Una vez, el celular lee un código en la pantalla del computador. Desde ahí «Seguir en
--   el celular» va a ese aparato, sin importar con qué cuenta está cada uno.
-- · El vínculo es entre dos instalaciones de la app. Cada una tiene su número
--   (`device_key`), que no cambia con la cuenta ni cuando Google renueva la dirección de
--   los avisos.
-- · `opens`: en ese celular aceptaron que la tarea se abra sola.
-- · El código es el número del vínculo y dura diez minutos. Lo puede leer cualquiera del
--   taller; a quien no trabaja en él no le sirve.
--
-- Recuperación: `phone_handoff_start_v2` y las `phone_link*` se pueden borrar; la app
-- vuelve a `phone_handoff_start_v1`, que no cambia.
-- Ver supabase/tests/a_computer_and_a_phone_are_linked.sql.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.user_fcm_tokens add column device_key uuid;
comment on column public.user_fcm_tokens.device_key is
  'La instalación de la app en ese aparato (20261222200000). No cambia con la cuenta ni con la dirección de los avisos.';
create index user_fcm_tokens_by_device on public.user_fcm_tokens (device_key) where device_key is not null;

create table public.phone_links (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  computer_key uuid not null,
  computer_name text not null check (char_length(computer_name) between 1 and 60),
  created_by uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  -- Hasta que el celular lee el código, son nulos.
  phone_key uuid check (phone_key <> computer_key),
  phone_name text check (char_length(phone_name) between 1 and 60),
  linked_by uuid,
  linked_at timestamptz,
  opens boolean not null default false,
  ended_at timestamptz,
  check ((linked_at is null) = (phone_key is null))
);
create unique index phone_links_one_each on public.phone_links (tenant_id, computer_key, phone_key)
  where linked_at is not null and ended_at is null;
create index phone_links_by_phone on public.phone_links (phone_key) where linked_at is not null and ended_at is null;
comment on table public.phone_links is
  'Un computador y un celular del taller que ya se conocen: a dónde va «Seguir en el celular».';

alter table public.phone_handoffs add column link_id uuid references public.phone_links(id) on delete set null;

alter table public.phone_links enable row level security;
revoke all on public.phone_links from public, anon, authenticated, service_role;
grant select on public.phone_links to service_role;

create trigger table_changes_broadcast_insert after insert on public.phone_links
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.phone_links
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
    ('Un vínculo es de dos aparatos y se rehace leyendo un código.',
       array['phone_links']),$more$);
end
$policy$;

-- Quién usa hoy ese celular, si la app lo abrió hace poco y sabe abrir un traspaso.
create function public.phone_link_person_internal(p_shop uuid, p_phone uuid)
returns uuid language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select token.user_id
    from public.user_fcm_tokens token
    join public.user_profiles person on person.user_id = token.user_id and person.tenant_id = p_shop and person.is_active
   where token.device_key = p_phone and token.device_type in ('android', 'ios')
     and nullif(btrim(token.device_name), '') is not null
     and token.updated_at > clock_timestamp() - interval '45 days'
   order by token.updated_at desc limit 1
$$;

-- El vínculo como lo ve la app. `person` es quien usa hoy ese celular; nulo si no se le
-- puede mandar nada: cerró la sesión, o no lo abre hace semanas.
create function public.phone_link_json_internal(p_link public.phone_links)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object(
    'id', p_link.id, 'computerKey', p_link.computer_key, 'computerName', p_link.computer_name,
    'phoneKey', p_link.phone_key, 'phoneName', p_link.phone_name, 'opens', p_link.opens,
    'linkedAt', p_link.linked_at, 'person', today.person,
    'personName', (
      select coalesce(nullif(btrim(concat_ws(' ', worker.first_name, worker.last_name)), ''),
                      nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''), split_part(account.email, '@', 1))
        from public.user_profiles profile
        left join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = p_link.tenant_id
        left join auth.users account on account.id = profile.user_id
       where profile.user_id = today.person and profile.tenant_id = p_link.tenant_id))
    from (select public.phone_link_person_internal(p_link.tenant_id, p_link.phone_key) as person) today
$$;

-- Los vínculos de este aparato: los celulares de un computador, o los computadores de un
-- celular.
create function public.phone_links_v1(p_device uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return (select coalesce(jsonb_agg(public.phone_link_json_internal(l) order by l.linked_at desc), '[]'::jsonb)
            from public.phone_links l
           where l.tenant_id = shop and p_device in (l.computer_key, l.phone_key)
             and l.linked_at is not null and l.ended_at is null);
end
$$;

-- El código que muestra el computador. El anterior que nadie leyó deja de servir.
create function public.phone_link_offer_v1(p_computer uuid, p_name text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  made public.phone_links%rowtype;
begin
  delete from public.phone_links l where l.tenant_id = shop and l.computer_key = p_computer and l.linked_at is null;
  insert into public.phone_links (tenant_id, computer_key, computer_name, created_by)
  values (shop, p_computer, left(coalesce(nullif(btrim(p_name), ''), 'Computador'), 60), auth.uid())
  returning * into made;
  return public.phone_link_json_internal(made);
end
$$;

-- El código recién leído, antes de aceptar: con qué computador es.
create function public.phone_link_v1(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return (select public.phone_link_json_internal(l) from public.phone_links l
           where l.id = p_id and l.tenant_id = shop and l.ended_at is null
             and (l.linked_at is not null or l.created_at > clock_timestamp() - interval '10 minutes'));
end
$$;

create function public.phone_link_accept_v1(p_id uuid, p_phone uuid, p_name text, p_opens boolean default false)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  mine public.phone_links%rowtype;
begin
  select * into mine from public.phone_links l where l.id = p_id and l.tenant_id = shop and l.ended_at is null for update;
  -- Leerlo otra vez con el mismo celular no es un error.
  if mine.linked_at is not null and mine.phone_key = p_phone then
    return public.phone_link_json_internal(mine);
  end if;
  if mine.id is null or mine.linked_at is not null or mine.created_at < clock_timestamp() - interval '10 minutes' then
    return jsonb_build_object('error', 'code_expired');
  end if;
  if p_phone is null or p_phone = mine.computer_key then
    return jsonb_build_object('error', 'same_device');
  end if;
  update public.phone_links l set ended_at = clock_timestamp()
   where l.tenant_id = shop and l.computer_key = mine.computer_key and l.phone_key = p_phone
     and l.linked_at is not null and l.ended_at is null;
  update public.phone_links l
     set phone_key = p_phone, phone_name = left(coalesce(nullif(btrim(p_name), ''), 'Celular'), 60),
         linked_by = auth.uid(), linked_at = clock_timestamp(), opens = coalesce(p_opens, false)
   where l.id = mine.id returning * into mine;
  return public.phone_link_json_internal(mine);
end
$$;

-- Que se abra sola o no, y desvincular. Se hace desde cualquiera de los dos aparatos.
create function public.phone_link_change_v1(p_id uuid, p_opens boolean default null, p_end boolean default false)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  mine public.phone_links%rowtype;
begin
  update public.phone_links l
     set opens = coalesce(p_opens, l.opens), ended_at = case when p_end then clock_timestamp() else l.ended_at end
   where l.id = p_id and l.tenant_id = shop and l.ended_at is null returning * into mine;
  if not found then
    return jsonb_build_object('error', 'link_not_found');
  end if;
  return public.phone_link_json_internal(mine);
end
$$;

-- «Seguir en el celular» a un aparato vinculado. Con quién está hoy ese celular lo dice
-- él mismo; lo demás es lo de siempre.
create function public.phone_handoff_start_v2(
  p_id uuid, p_to_user uuid default null, p_bike_id uuid default null, p_customer_id uuid default null,
  p_can_review boolean default false, p_job_bike_id uuid default null, p_link_id uuid default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  person uuid := p_to_user;
  answer jsonb;
begin
  if p_link_id is not null then
    select public.phone_link_person_internal(shop, l.phone_key) into person
      from public.phone_links l
     where l.id = p_link_id and l.tenant_id = shop and l.linked_at is not null and l.ended_at is null;
    if person is null then
      return jsonb_build_object('error', 'no_phone');
    end if;
  end if;
  answer := public.phone_handoff_start_v1(p_id, person, p_bike_id, p_customer_id, p_can_review, p_job_bike_id);
  -- El aviso sale cuando esto termina: ya va a leer a qué aparato es.
  if p_link_id is not null and answer ->> 'error' is null then
    update public.phone_handoffs h set link_id = p_link_id where h.id = p_id and h.tenant_id = shop and h.link_id is null;
  end if;
  return answer;
end
$$;

revoke all on function public.phone_link_person_internal(uuid, uuid), public.phone_link_json_internal(public.phone_links),
  public.phone_links_v1(uuid), public.phone_link_offer_v1(uuid, text), public.phone_link_v1(uuid),
  public.phone_link_accept_v1(uuid, uuid, text, boolean), public.phone_link_change_v1(uuid, boolean, boolean),
  public.phone_handoff_start_v2(uuid, uuid, uuid, uuid, boolean, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.phone_links_v1(uuid), public.phone_link_offer_v1(uuid, text), public.phone_link_v1(uuid),
  public.phone_link_accept_v1(uuid, uuid, text, boolean), public.phone_link_change_v1(uuid, boolean, boolean),
  public.phone_handoff_start_v2(uuid, uuid, uuid, uuid, boolean, uuid, uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
