-- Quién aprueba un precio propuesto (2026-12-16).
--
-- «Puede editar la configuración» era cualquiera con la cuenta del taller, que
-- es de administrador: un toque en el mesón cambiaba la lista entera. Aprueba la
-- misma persona que recibe en «Hoy» lo que es de quien manda
-- (`agent_today_owner`); sin nadie anotado, quien puede editar la configuración.
-- El resto mira la lista, lo que se cobra y los otros talleres.

begin;

set local lock_timeout = '5s';

create or replace function public.service_prices_decides_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select public.can_edit_tenant_settings(p_tenant_id)
     and coalesce(public.agent_today_owner_internal(p_tenant_id) = auth.uid(), true)
$function$;

create or replace function public.service_prices_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
set statement_timeout to '5s'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_decides boolean;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  v_decides := public.service_prices_decides_internal(v_tenant);
  -- Un precio propuesto no es un precio: lo ve sólo quien lo aprueba, para que
  -- nadie lo cobre antes.
  return jsonb_build_object(
    'can_decide', v_decides,
    'services', coalesce((
      select jsonb_agg(jsonb_strip_nulls(to_jsonb(s)) - case when v_decides then '{}'::text[] else array['proposal', 'gain'] end
                       order by v_decides and s.proposal is null, case when v_decides then s.gain end desc nulls last,
                                s.charged * s.per_month desc nulls last, s.name)
        from public.service_prices_now_internal(v_tenant) s), '[]'::jsonb));
end;
$function$;

create or replace function public.service_prices_apply_v1(p_changes jsonb, p_reopen boolean default false)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_change record;
  v_price numeric;
  v_done integer := 0;
begin
  if v_tenant is null or not public.service_prices_decides_internal(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'array' or jsonb_array_length(p_changes) not between 1 and 100 then
    raise exception 'service_prices_invalid' using errcode = '22023';
  end if;
  for v_change in
    select c.product_id, c.price, c.seen
      from jsonb_to_recordset(p_changes) c(product_id uuid, price numeric, seen numeric)
     order by c.product_id
  loop
    if v_change.product_id is null or v_change.seen is null or v_change.price is null
       or v_change.price <= 0 or v_change.price > 10000000 or v_change.price <> trunc(v_change.price) then
      raise exception 'service_prices_invalid' using errcode = '22023';
    end if;
    select p.price into v_price from public.products p
     where p.tenant_id = v_tenant and p.id = v_change.product_id and p.is_service and p.is_active and p.merged_into_product_id is null
     for update;
    if not found then
      raise exception 'service_prices_unknown' using errcode = '22023';
    end if;
    if v_price is distinct from v_change.seen then
      raise exception 'service_prices_changed' using errcode = 'PT409';
    end if;
    update public.products p set price = v_change.price, updated_at = clock_timestamp()
     where p.tenant_id = v_tenant and p.id = v_change.product_id and p.price is distinct from v_change.price;
    if p_reopen then
      update public.service_price_proposals a
         set state = 'open', decided_at = null, actor = null, applied_price = null
       where a.id = (select last.id from public.service_price_proposals last
                      where last.tenant_id = v_tenant and last.product_id = v_change.product_id and last.state = 'applied'
                        and last.applied_price = v_change.seen
                      order by last.decided_at desc limit 1)
         and not exists (select 1 from public.service_price_proposals other
                          where other.tenant_id = v_tenant and other.product_id = v_change.product_id and other.state = 'open');
    else
      update public.service_price_proposals a
         set state = 'applied', decided_at = clock_timestamp(), actor = auth.uid(), applied_price = v_change.price
       where a.tenant_id = v_tenant and a.product_id = v_change.product_id and a.state = 'open';
    end if;
    v_done := v_done + 1;
  end loop;
  return v_done;
end;
$function$;

create or replace function public.service_price_keep_v1(p_product_id uuid, p_undo boolean default false)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.service_prices_decides_internal(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  if p_undo then
    update public.service_price_proposals a set state = 'open', decided_at = null, actor = null
     where a.id = (select last.id from public.service_price_proposals last
                    where last.tenant_id = v_tenant and last.product_id = p_product_id and last.state = 'dismissed'
                    order by last.decided_at desc limit 1)
       and not exists (select 1 from public.service_price_proposals other
                        where other.tenant_id = v_tenant and other.product_id = p_product_id and other.state = 'open');
  else
    update public.service_price_proposals a set state = 'dismissed', decided_at = clock_timestamp(), actor = auth.uid()
     where a.tenant_id = v_tenant and a.product_id = p_product_id and a.state = 'open';
  end if;
end;
$function$;

revoke all on function public.service_prices_decides_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.service_prices_v1() from public, anon, authenticated, service_role;
revoke all on function public.service_prices_apply_v1(jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.service_price_keep_v1(uuid, boolean) from public, anon, authenticated, service_role;
grant execute on function public.service_prices_v1() to authenticated;
grant execute on function public.service_prices_apply_v1(jsonb, boolean) to authenticated;
grant execute on function public.service_price_keep_v1(uuid, boolean) to authenticated;

commit;
