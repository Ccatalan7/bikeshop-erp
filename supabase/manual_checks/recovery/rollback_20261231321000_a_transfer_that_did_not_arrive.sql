-- Vuelve atrás 20261231321000: una transferencia web confirmada por error vuelve a corregirse sólo con «Gestionar devolución».
-- Lo que ya se marcó «no llegó» queda como está: esos pedidos siguen esperando su pago.
-- Si hay alguno, la llave por confirmación y la cuenta de lo que salió se quedan: con las de antes no se podrían confirmar de nuevo.

begin;

set local lock_timeout = '3s';

drop function public.online_transfer_not_arrived_v1(uuid, bigint, text);

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.online_order_step_internal(public.online_orders)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$    when o.status = 'delivered' then case o.payment_status when 'pending' then 'Entregado, sin pagar' else 'Entregado' end
    when o.status = 'shipped' then case o.payment_status when 'pending' then 'Despachado, sin pagar' else 'Despachado' end
$now$,
$before$    when o.status = 'delivered' then 'Entregado'
    when o.status = 'shipped' then 'Despachado'
$before$)));

do $do$
begin
  if exists (select 1 from public.inventory_accounting_operations where document_type = 'online_order' and action = 'payment_not_arrived') then
    raise notice 'Hay pedidos marcados «no llegó»: su confirmación sigue con llave propia.';
  else
    perform pg_temp.patch_function('public.finalize_online_inventory_reservations_for_invoice(uuid,uuid,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$       and movement.reference = 'sales_invoice:' || p_invoice_id::text;
$now$,
$before$       and movement.reference = 'sales_invoice:' || p_invoice_id::text
       and movement.quantity < 0;
$before$),
  jsonb_build_array(
$now$    select greatest(coalesce(-sum(movement.quantity), 0), 0)::integer,
           coalesce(array_agg(movement.id order by movement.id) filter (where movement.quantity < 0), array[]::uuid[])
$now$,
$before$    select coalesce(-sum(movement.quantity), 0)::integer,
           coalesce(array_agg(movement.id order by movement.id), array[]::uuid[])
$before$)));
    perform pg_temp.patch_function('public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$now$           || ':insert:' || v_key
$now$,
$before$           || ':insert:online_order_manual_payment:' || p_order_id::text
$before$),
  jsonb_build_array(
$now$    v_key,
    v_invoice.total, p_payment_date, v_reference,
$now$,
$before$    'online_order_manual_payment:' || p_order_id::text,
    v_invoice.total, p_payment_date, v_reference,
$before$),
  jsonb_build_array(
$now$  perform set_config('app.inventory_idempotency_key', v_key, true);
  insert into public.sales_payments(
$now$,
$before$  perform set_config('app.inventory_idempotency_key', 'online_order_manual_payment:' || p_order_id::text, true);
  insert into public.sales_payments(
$before$),
  jsonb_build_array(
$now$             || ':update:' || v_key
$now$,
$before$             || ':update:online_order_manual_payment:' || p_order_id::text
$before$),
  jsonb_build_array(
$now$    perform set_config('app.inventory_idempotency_key', v_key, true);
    update public.sales_invoices
$now$,
$before$    perform set_config('app.inventory_idempotency_key', 'online_order_manual_payment:' || p_order_id::text, true);
    update public.sales_invoices
$before$),
  jsonb_build_array(
$now$    v_key,
    case when p_receipt is null then 'online_sale_manual_payment' else 'online_sale_transfer_receipt' end,
    'confirm_payment',
$now$,
$before$    'online_order_manual_payment:' || p_order_id::text,
    case when p_receipt is null then 'online_sale_manual_payment' else 'online_sale_transfer_receipt' end,
    'confirm_payment',
$before$),
  jsonb_build_array(
$now$  v_key := 'online_order_manual_payment:' || p_order_id::text || coalesce((
    select ':' || count(*) from public.inventory_accounting_operations seen
     where seen.tenant_id = v_tenant_id and seen.document_type = 'online_order' and seen.document_id = p_order_id
       and seen.action = 'confirm_payment'
    having count(*) > 0), '');
  v_before := jsonb_build_object(
    'order', to_jsonb(v_order),
$now$,
$before$  v_before := jsonb_build_object(
    'order', to_jsonb(v_order),
$before$),
  jsonb_build_array(
$now$  v_before jsonb;
  v_key text;
begin
$now$,
$before$  v_before jsonb;
begin
$before$)));
  end if;
end;
$do$;

notify pgrst, 'reload schema';
commit;
