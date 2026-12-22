-- Lo que se confirma o se corrige en el teléfono aparece en el computador (2026-12-22, R-174).
--
-- El teléfono mostraba lo leído de la foto con «Por confirmar», y para confirmarlo o decir que
-- los neumáticos son otros había que volver al computador, lejos de la bici. Ahora lo dice quien
-- la tiene al frente: queda en el traspaso y el aviso en vivo de siempre lo lleva al formulario.
begin;
set local lock_timeout = '5s';

alter table public.phone_handoffs add column said jsonb not null default '{}'::jsonb check (jsonb_typeof(said) = 'object');
comment on column public.phone_handoffs.said is
  'Lo que la persona confirmó o corrigió en el teléfono, por dato leído de la foto. Vacío es que la bici no lo tiene.';

create or replace function public.phone_handoff_json_internal(p_handoff public.phone_handoffs)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object(
    'id', p_handoff.id, 'kind', p_handoff.kind, 'bikeId', p_handoff.bike_id, 'customerId', p_handoff.customer_id,
    'customerName', (select c.name from public.customers c where c.id = p_handoff.customer_id and c.tenant_id = p_handoff.tenant_id),
    'canReview', p_handoff.can_review, 'setId', p_handoff.set_id, 'jobBikeId', p_handoff.job_bike_id,
    'toUser', p_handoff.to_user, 'createdAt', p_handoff.created_at, 'rang', p_handoff.rang, 'said', p_handoff.said,
    'state', case when p_handoff.state not in ('done', 'back') and p_handoff.created_at < clock_timestamp() - interval '12 hours'
                  then 'back' else p_handoff.state end)
$$;

create function public.phone_handoff_say_v1(p_id uuid, p_said jsonb)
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
  if jsonb_typeof(p_said) is distinct from 'object' or exists (
       select from jsonb_each(case when jsonb_typeof(p_said) = 'object' then p_said else '{}' end) fact
        where fact.key !~ '^[a-z_]{2,40}$' or jsonb_typeof(fact.value) <> 'string' or char_length(fact.value #>> '{}') > 100) then
    return jsonb_build_object('error', 'bad_facts');
  end if;
  update public.phone_handoffs h set said = h.said || p_said, moved_at = clock_timestamp() where h.id = mine.id returning * into mine;
  return public.phone_handoff_json_internal(mine);
end
$$;
revoke all on function public.phone_handoff_say_v1(uuid, jsonb) from public, anon, service_role;
grant execute on function public.phone_handoff_say_v1(uuid, jsonb) to authenticated;

commit;
