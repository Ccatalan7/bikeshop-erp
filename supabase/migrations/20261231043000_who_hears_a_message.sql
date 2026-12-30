-- A quién le suena un mensaje del equipo, y por qué no (dueño, 2026-12-29: «que le lleguen las
-- notificaciones directamente a él»).
--
-- Quien escribía no sabía si al otro le iba a sonar. A un mecánico no le sonaba nada: entraba al ERP
-- por Safari, y un iPhone sólo deja avisar a la página agregada a la pantalla de inicio. Ahí el
-- navegador ni siquiera ofrece los avisos, así que la app no le decía nada a él ni a quien le escribía.
--
-- 1. `staff_browser_notices`: el navegador de un teléfono dice en qué está con los avisos: le falta el
--    ícono (`needs_icon`), no los han activado (`off`), los negaron (`blocked`) o andan (`on`). Un iPhone
--    guarda aparte lo de Safari y lo del ícono, así que una persona puede tener una fila de cada uno.
-- 2. `web_push_devices.proved_at`: la persona tocó el primer aviso. El servicio de Apple contesta que lo
--    aceptó, no que sonó; que alguien lo haya tocado es la única prueba.
-- 3. `team_people_v1()`: el equipo, quién está en el taller y a quién le suena ahora, al abrir o no, con
--    la razón. Quien marcó su entrada está trabajando: le suena aunque el taller no haya abierto. No dice a
--    qué hora entró cada uno: eso es de quien lleva la asistencia.
--
-- Prueba: supabase/tests/who_hears_a_message.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231043000_who_hears_a_message.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.staff_browser_notices (
  device_key uuid primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  state text not null check (state in ('needs_icon', 'off', 'blocked', 'on')),
  phone_name text not null check (char_length(phone_name) between 1 and 60),
  seen_at timestamptz not null default clock_timestamp()
);
create index staff_browser_notices_by_person on public.staff_browser_notices (user_id, seen_at desc);
comment on table public.staff_browser_notices is
  'En qué está cada navegador de un teléfono del equipo con los avisos (20261231043000). Lo dice la página al abrirse.';
alter table public.staff_browser_notices enable row level security;
revoke all on public.staff_browser_notices from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Cada teléfono lo dice de nuevo al abrir el ERP.',
       array['staff_browser_notices']),$more$);
end
$policy$;

alter table public.web_push_devices add column proved_at timestamptz;
comment on column public.web_push_devices.proved_at is
  'Cuándo la persona tocó un aviso en ese navegador: ahí suena (20261231043000).';

-- El navegador dice en qué está. Contesta si a esta persona ya le suena otro teléfono: entonces no se le
-- insiste en éste.
create function public.tell_browser_notices_v1(p_device_key uuid, p_state text, p_phone_name text)
returns boolean language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  insert into public.staff_browser_notices as said (device_key, tenant_id, user_id, state, phone_name)
  values (p_device_key, shop, me, p_state, left(coalesce(nullif(btrim(p_phone_name), ''), 'Celular'), 60))
  on conflict (device_key) do update
     set tenant_id = excluded.tenant_id, user_id = excluded.user_id, state = excluded.state,
         phone_name = excluded.phone_name, seen_at = clock_timestamp();
  return exists (select from public.staff_phones_internal(shop) phone where phone.user_id = me);
end
$$;

-- Tocó el aviso: ese navegador suena. `false` si no está anotado a su nombre.
create function public.prove_web_push_device_v1(p_device_key uuid)
returns boolean language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  update public.web_push_devices mine set proved_at = clock_timestamp()
   where mine.device_key = p_device_key and mine.user_id = auth.uid();
  return found;
end
$$;

create function public.team_people_v1()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
  moment timestamptz := statement_timestamp();
  today date;
  closes timestamptz;
  opens timestamptz;
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  today := (moment at time zone public.workshop_time_zone_internal(shop))::date;
  select max(period.closes_at) filter (where period.opens_at <= moment and period.closes_at > moment),
         min(period.opens_at) filter (where period.opens_at > moment)
    into closes, opens
    from public.workshop_open_periods_internal(shop, today, today + 14) period;
  return jsonb_build_object('open', closes is not null, 'people', (
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'user_id', person.user_id, 'name', person.name, 'full_name', person.full_name, 'photo', person.photo,
             'me', nullif(person.user_id = me, false),
             'here', nullif(person.here, false),
             -- Marca asistencia y ahora no está. Quien nunca marca trabaja a distancia: de él no se dice nada.
             'out', nullif(person.clocks and not person.here, false),
             'rings', case when phone.name is null then 'no' when person.always or closes is not null or person.here then 'now' else 'opening' end,
             'rings_at', case when phone.name is not null and not person.always and closes is null and not person.here then opens end,
             'phone', coalesce(phone.name, silent.phone_name),
             'why', case when phone.name is null then silent.state end)) order by person.here desc, person.name, person.user_id), '[]'::jsonb)
      from (
        select distinct on (worker.id) profile.user_id, split_part(btrim(worker.first_name), ' ', 1) as name,
               btrim(concat_ws(' ', btrim(worker.first_name), nullif(btrim(worker.last_name), ''))) as full_name,
               nullif(btrim(worker.photo_url), '') as photo,
               public.account_has_permission_internal(profile.role, profile.permissions, 'accounting') as always,
               exists (select from public.shop_people_here_internal(shop, moment) inside where inside.employee_id = worker.id) as here,
               exists (select from public.attendances mark where mark.tenant_id = shop and mark.employee_id = worker.id
                         and mark.check_in > moment - interval '30 days') as clocks
          from public.user_profiles profile
          join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = shop and worker.status = 'active'
         where profile.tenant_id = shop and profile.is_active is true
         order by worker.id, profile.user_id = me desc, profile.created_at) person
      left join lateral (
        select rung.name from public.staff_phones_internal(shop) rung
         where rung.user_id = person.user_id
           -- Apple o Google rechazan lo que se le manda a ese navegador: aceptado antes no es que suene hoy.
           and not exists (select from public.web_push_devices refused
                            where refused.user_id = rung.user_id and refused.phone_name = rung.name and refused.updated_at = rung.seen_at
                              and refused.told_status between 400 and 428)
         order by rung.seen_at desc limit 1) phone on true
      left join lateral (
        select said.phone_name, said.state from public.staff_browser_notices said
         where said.user_id = person.user_id and said.tenant_id = shop and said.state <> 'on'
           and said.seen_at > moment - interval '45 days'
         -- Con el ícono puesto, lo que falta es activarlos ahí: eso manda sobre lo que diga Safari.
         order by said.state = 'needs_icon', said.seen_at desc limit 1) silent on phone.name is null));
end
$$;
comment on function public.team_people_v1() is
  'El equipo: quién está en el taller y a quién le suena un mensaje ahora (`now`), al abrir (`opening`) o no (`no`, con la razón en `why`) (20261231043000).';

revoke all on function public.tell_browser_notices_v1(uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.prove_web_push_device_v1(uuid) from public, anon, authenticated, service_role;
revoke all on function public.team_people_v1() from public, anon, authenticated, service_role;
grant execute on function public.tell_browser_notices_v1(uuid, text, text) to authenticated;
grant execute on function public.prove_web_push_device_v1(uuid) to authenticated;
grant execute on function public.team_people_v1() to authenticated;

commit;
