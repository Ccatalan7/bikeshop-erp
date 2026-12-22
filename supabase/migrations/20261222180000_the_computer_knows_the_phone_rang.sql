-- El computador sabe si la notificación llegó al teléfono (2026-12-22).
--
-- Al apretar «Seguir en el celular» la pantalla mostraba un código QR grande y «Esperando
-- foto», y no decía que al teléfono le había llegado una notificación: el dueño leyó el
-- código y recién después la vio. Para decirlo sólo cuando es cierto, quien la manda
-- (`push-notification`) anota a cuántos teléfonos llegó.
begin;
set local lock_timeout = '5s';

alter table public.phone_handoffs add column rang integer check (rang >= 0);
comment on column public.phone_handoffs.rang is
  'A cuántos teléfonos llegó la notificación. Nulo mientras no se sabe.';

create or replace function public.phone_handoff_json_internal(p_handoff public.phone_handoffs)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object(
    'id', p_handoff.id, 'kind', p_handoff.kind, 'bikeId', p_handoff.bike_id, 'customerId', p_handoff.customer_id,
    'customerName', (select c.name from public.customers c where c.id = p_handoff.customer_id and c.tenant_id = p_handoff.tenant_id),
    'canReview', p_handoff.can_review, 'setId', p_handoff.set_id, 'jobBikeId', p_handoff.job_bike_id,
    'toUser', p_handoff.to_user, 'createdAt', p_handoff.created_at, 'rang', p_handoff.rang,
    'state', case when p_handoff.state not in ('done', 'back') and p_handoff.created_at < clock_timestamp() - interval '12 hours'
                  then 'back' else p_handoff.state end)
$$;

create function public.phone_handoff_rang_v1(p_id uuid, p_phones integer)
returns void language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'phone_handoff_service_only' using errcode = '42501';
  end if;
  -- Uno que ya se abrió no necesita saberlo.
  update public.phone_handoffs h set rang = greatest(coalesce(p_phones, 0), 0)
   where h.id = p_id and h.state = 'sent';
end
$$;
revoke all on function public.phone_handoff_rang_v1(uuid, integer) from public, anon, authenticated, service_role;
grant execute on function public.phone_handoff_rang_v1(uuid, integer) to service_role;

commit;
