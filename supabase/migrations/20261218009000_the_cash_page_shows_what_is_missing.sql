-- La página «Caja» dice cuánto hay. Esa cifra queda alta mientras haya un flete
-- pagado al recibir que nadie anotó, y eso sólo se veía al contar: ahora la
-- página lo muestra y se anota ahí mismo. También dice desde cuándo está afuera
-- la plata que alguien se llevó a depositar.

create or replace function public.list_cash_counts_v1(p_limit integer default 60)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_account uuid;
  v_outside uuid;
  v_handed numeric := 0;
  v_since date;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_count_forbidden';
  end if;
  v_account := public.tenant_cash_account_internal(v_tenant);

  select account.id into v_outside
    from public.accounts account
   where account.tenant_id = v_tenant and account.type = 'asset' and account.code in ('1102', '1102-CAJA')
   order by account.code limit 1;
  if v_outside is not null then
    v_handed := public.cash_book_balance_internal(v_tenant, v_outside);
    if v_handed > 0 then
      -- El primer día después de la última vez que esa cuenta quedó en cero.
      with days as (
        select entry.entry_date as day, sum(line.debit_amount - line.credit_amount) as moved
          from public.journal_lines line
          join public.journal_entries entry on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
         where line.tenant_id = v_tenant and line.account_id = v_outside and entry.status = 'posted'
         group by entry.entry_date
      ), running as (
        select days.day, sum(days.moved) over (order by days.day) as balance from days
      )
      select min(running.day) into v_since
        from running
       where running.balance > 0
         and running.day > coalesce((select max(settled.day) from running settled where settled.balance <= 0), '-infinity'::date);
    end if;
  end if;

  return jsonb_build_object(
    'expected', public.cash_book_balance_internal(v_tenant, v_account)::bigint,
    'handed', v_handed::bigint,
    'handed_since', v_since,
    -- Con la misma forma que traen al contar (cash_count_context_v1).
    'freights', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'kind', 'freight', 'key', 'freight:' || box.freight_order, 'amount', -box.amount::bigint,
               'freight_order', box.freight_order, 'carrier', box.carrier, 'supplier', box.supplier_name,
               'received_by', box.received_by, 'at', box.delivered_at)) order by box.delivered_at desc)
        from public.freight_to_record_internal(v_tenant) box), '[]'::jsonb),
    'total', (select count(*) from public.cash_counts counts
               where counts.tenant_id = v_tenant and counts.replaced_by is null),
    'counts', coalesce((
      select jsonb_agg(public.cash_count_json_internal(recent) order by recent.counted_at desc)
        from (select counts.* from public.cash_counts counts
               where counts.tenant_id = v_tenant and counts.replaced_by is null
               order by counts.counted_at desc
               limit least(greatest(coalesce(p_limit, 60), 1), 400)) recent), '[]'::jsonb));
end;
$function$;
