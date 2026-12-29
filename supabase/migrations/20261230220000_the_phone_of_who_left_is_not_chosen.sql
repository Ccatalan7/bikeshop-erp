-- El teléfono de quien no está en el taller no se elige solo.
--
-- El computador del taller queda abierto con la cuenta de una persona y lo usa quien está.
-- «Seguir en el celular» proponía el teléfono de esa cuenta aunque su dueño ya se hubiera
-- ido: a quien estaba ingresando la bici no le llegaba nada, y la notificación sonaba lejos.
-- `gone` es que quien lo usa marca asistencia, no está, y hay otra gente en el taller
-- (`shop_person_at_internal`): se puede elegir, no se propone. `away` sigue siendo el de
-- quien manda, que vive afuera.
--
-- Las versiones instaladas proponen el último que se usó aunque venga marcado: a ellas no
-- les llega. La que sabe leer la marca lo pide con `p_gone`.
begin;

drop function public.phone_handoff_targets_v2();
create function public.phone_handoff_targets_v2(p_gone boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  shop uuid := public.bike_photo_shop_internal();
  far uuid := public.agent_today_owner_internal(shop);
begin
  return (
    select coalesce(jsonb_agg(jsonb_build_object('userId', phone.user_id, 'name', phone.name, 'device', phone.device,
                                                 'mine', phone.mine, 'away', phone.away, 'gone', phone.gone)
                              order by not phone.mine, phone.gone, phone.away, phone.name), '[]'::jsonb)
      from (
        select distinct on (person.user_id) person.user_id,
               coalesce(nullif(btrim(concat_ws(' ', worker.first_name, worker.last_name)), ''),
                        nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''), split_part(account.email, '@', 1), 'Equipo') as name,
               rung.name as device,
               person.user_id = auth.uid() as mine,
               person.user_id is distinct from auth.uid() and person.user_id is not distinct from far as away,
               shift.gone
          from public.staff_phones_internal(shop) rung
          join public.user_profiles person on person.user_id = rung.user_id and person.tenant_id = shop
          cross join lateral (
            select coalesce((public.shop_person_at_internal(shop, person.user_id, now()) ->> 'away')::boolean, false) as gone) shift
          left join public.employees worker on worker.id = person.employee_id and worker.tenant_id = shop
          left join auth.users account on account.id = person.user_id
         where p_gone or not shift.gone
         order by person.user_id, rung.seen_at desc) phone);
end
$function$;
revoke all on function public.phone_handoff_targets_v2(boolean) from public, anon, authenticated, service_role;
grant execute on function public.phone_handoff_targets_v2(boolean) to authenticated;

-- La primera versión no conoce ninguna de las dos marcas.
create or replace function public.phone_handoff_targets_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  return (
    select coalesce(jsonb_agg(phone.item - 'away' - 'gone' order by phone.at), '[]'::jsonb)
      from jsonb_array_elements(public.phone_handoff_targets_v2()) with ordinality phone (item, at)
     where not (phone.item ->> 'away')::boolean);
end
$function$;

-- Lo mismo para los vinculados con ese computador: si el último que se usó es de quien ya se
-- fue, tampoco se propone.
create or replace function public.phone_link_json_internal(p_link public.phone_links)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
begin
  return (
    select jsonb_build_object(
      'id', p_link.id, 'computerKey', p_link.computer_key, 'computerName', p_link.computer_name,
      'phoneKey', p_link.phone_key, 'phoneName', p_link.phone_name, 'opens', p_link.opens,
      'linkedAt', p_link.linked_at, 'person', today.person, 'rings', today.rings,
      'gone', today.person is not null
        and coalesce((public.shop_person_at_internal(p_link.tenant_id, today.person, now()) ->> 'away')::boolean, false),
      'personName', (
        select coalesce(nullif(btrim(concat_ws(' ', worker.first_name, worker.last_name)), ''),
                        nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''), split_part(account.email, '@', 1))
          from public.user_profiles profile
          left join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = p_link.tenant_id
          left join auth.users account on account.id = profile.user_id
         where profile.user_id = today.person and profile.tenant_id = p_link.tenant_id))
      from public.phone_link_today_internal(p_link) today);
end
$function$;

commit;
