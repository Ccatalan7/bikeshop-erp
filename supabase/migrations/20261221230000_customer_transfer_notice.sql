-- /cuenta also asks for payment. Keep that decision with /pedido, in the
-- same read as the customer's orders. PostgREST only projects this computed
-- field when requested, and the unnamed argument keeps it out of /rpc.
begin;

create function public.customer_transfer_notice(public.online_orders)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare
  given_order alias for $1;
  stored public.online_orders;
  notice jsonb;
begin
  if auth.uid() is null or given_order.payment_method is null
     or lower(given_order.payment_method) not in ('transfer','transferencia','bank_transfer')
     or given_order.status not in ('pending','confirmed','processing','ready_for_pickup')
  then return null; end if;

  -- The argument is only a lookup key. A forged customer_id, status or
  -- payment field must never influence access or the resulting notice.
  select o.* into stored
    from public.online_orders o
    join public.customers c on c.tenant_id = o.tenant_id and c.id = o.customer_id
   where o.id = given_order.id and o.tenant_id = given_order.tenant_id
     and c.auth_user_id = auth.uid() and c.is_active
     and public.is_tenant_active(c.tenant_id);
  if not found then return null; end if;
  notice := public.online_transfer_public_internal(stored);
  if notice->>'transferNotice' is null then return null; end if;

  -- Only the order page, with its access token, needs the account details.
  return jsonb_build_object(
    'transferSubject', notice->>'transferSubject',
    'transferNotice', notice->>'transferNotice',
    'transferStockConfirmed', notice->'transferStockConfirmed'
  );
end
$$;

revoke all on function public.customer_transfer_notice(public.online_orders)
  from public, anon, authenticated, service_role;
grant execute on function public.customer_transfer_notice(public.online_orders)
  to authenticated;
notify pgrst, 'reload schema';
commit;
