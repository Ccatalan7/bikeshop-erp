-- El teléfono de quien manda no se ofrece al resto (2026-12-22).
--
-- «Seguir en el celular» ofrece los teléfonos del taller que ya tienen la versión nueva, y
-- con uno solo un toque basta. El dueño (`agent_today_owner`) vive en otro país: si su
-- teléfono se actualizaba antes que el de allá, un ingreso en el computador del taller le
-- habría sonado a él, de madrugada. A él le sigue saliendo el suyo, y con el código QR se
-- entra desde cualquier teléfono.
create or replace function public.phone_handoff_targets_v1()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  away uuid := public.agent_today_owner_internal(shop);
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
           and (person.user_id = auth.uid() or person.user_id is distinct from away)
           and token.device_type in ('android', 'ios') and nullif(btrim(token.device_name), '') is not null
           and token.updated_at > clock_timestamp() - interval '45 days'
         order by person.user_id, token.updated_at desc) phone);
end
$$;
