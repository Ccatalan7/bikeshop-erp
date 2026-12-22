-- El teléfono de quien manda se puede elegir, y nunca viene puesto (2026-12-22).
--
-- 20261222140000 lo escondió de las demás cuentas para que un ingreso del taller no le
-- sonara de madrugada. Pero el dueño trabaja en su computador con la cuenta del taller y
-- tiene el teléfono con la suya: se lo escondió también a él («no aparece nada»).
--
-- Una cuenta no dice en qué computador está la persona. Ahora viene marcado `away`: la
-- app lo ofrece en la lista, no lo pone sola, y cada computador recuerda el que eligió.
-- Las versiones que no conocen la marca siguen con `phone_handoff_targets_v1`, sin él:
-- con un solo teléfono en la lista, un toque lo haría sonar.
begin;
set local lock_timeout = '5s';

create function public.phone_handoff_targets_v2()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  far uuid := public.agent_today_owner_internal(shop);
begin
  return (
    select coalesce(jsonb_agg(jsonb_build_object('userId', phone.user_id, 'name', phone.name, 'device', phone.device,
                                                 'mine', phone.mine, 'away', phone.away)
                              order by not phone.mine, phone.away, phone.name), '[]'::jsonb)
      from (
        select distinct on (person.user_id) person.user_id,
               coalesce(nullif(btrim(concat_ws(' ', worker.first_name, worker.last_name)), ''),
                        nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''), split_part(account.email, '@', 1), 'Equipo') as name,
               btrim(token.device_name) as device,
               person.user_id = auth.uid() as mine,
               person.user_id is distinct from auth.uid() and person.user_id is not distinct from far as away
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

create or replace function public.phone_handoff_targets_v1()
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(jsonb_agg(phone.item - 'away' order by phone.at), '[]'::jsonb)
    from jsonb_array_elements(public.phone_handoff_targets_v2()) with ordinality phone (item, at)
   where not (phone.item ->> 'away')::boolean
$$;

do $start$
declare
  source text := pg_get_functiondef('public.phone_handoff_start_v1(uuid,uuid,uuid,uuid,boolean,uuid)'::regprocedure);
  asks text := 'from jsonb_array_elements(public.phone_handoff_targets_v1()) phone';
begin
  if cardinality(string_to_array(source, asks)) <> 2 then
    raise exception 'Revisar a quién se le puede mandar un ingreso';
  end if;
  execute replace(source, asks, 'from jsonb_array_elements(public.phone_handoff_targets_v2()) phone');
end
$start$;

revoke all on function public.phone_handoff_targets_v2() from public, anon, authenticated, service_role;
grant execute on function public.phone_handoff_targets_v2() to authenticated;

commit;
