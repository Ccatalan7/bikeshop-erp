-- ¿Llegó una transferencia? Lo que se sabe sin esperar la cartola (R-347).
--
-- «Hay algún registro bancario de que nos hayan hecho una transferencia por 44 mil ayer?» (dueño, 2026-12-30). El asistente
-- contestó que la última cartola llegaba al 16 y no pudo decir más. El banco de quien paga avisa por correo al taller, el ERP ya
-- lo lee y lo muestra en la venta (`sale_transfer_notice_internal`), y el asistente no lo miraba.
--
-- `transfers_received_v1` junta las tres fuentes de un período, y dice de cuál sale cada una:
--   * la cartola, con la venta con que quedó calzada;
--   * los avisos por correo que la cartola todavía no trae;
--   * las ventas anotadas como transferencia que no tienen ni lo uno ni lo otro. No es que no hayan llegado: es que no se sabe.
--
-- La fecha del banco no es la del día en que se pagó. De 44 transferencias con aviso y cartola (julio a diciembre de 2026), las
-- 15 hechas antes de las 14:00 de un día hábil salieron con la fecha del mismo día, y las 29 de después, de fin de semana o de
-- feriado, con la del hábil siguiente. El 31 de diciembre es feriado bancario. Por eso cada aviso trae `bankDay`, el día con que
-- hay que buscarlo en la cartola o en la app del banco.
--
-- Sólo lee. La cartola la ve quien lleva la contabilidad y los avisos quien puede leer el correo, como en sus pantallas.
--
-- Contrato: docs/architecture/bank-reconciliation-contract.md, «Did a transfer arrive».
-- Prueba: supabase/tests/the_transfers_that_arrived.sql.
-- Vuelta atrás: drop function public.transfers_received_v1(date, date, numeric), public.transfer_bank_day_internal(timestamp).

begin;

set local lock_timeout = '3s';

-- Con qué día la muestra el banco: el mismo si se hizo antes de las 14:00 de un hábil; si no, el hábil que sigue.
create or replace function public.transfer_bank_day_internal(p_at timestamp without time zone)
returns date
language sql stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select day::date
    from generate_series(p_at::date + case when p_at::time >= time '14:00' then 1 else 0 end, p_at::date + 15, interval '1 day') day
   where public.chile_business_day_internal(day::date) and to_char(day, 'MM-DD') <> '12-31'
   order by day limit 1
$$;

revoke all on function public.transfer_bank_day_internal(timestamp without time zone) from public, anon, authenticated;

create or replace function public.transfers_received_v1(p_from date, p_to date, p_amount numeric default null)
returns jsonb
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_zone text;
  v_bank boolean;
  v_mail boolean;
  v_until date;
  v_received jsonb;
  v_noted jsonb;
begin
  v_bank := coalesce(v_tenant = any (public.rls_accounting_tenant_ids()), false);
  v_mail := coalesce(v_tenant = any (public.rls_permitted_tenant_ids(array['admin', 'manager', 'accountant'], 'read_mail')), false);
  if not v_bank and not v_mail then
    raise exception 'Reading transfers needs accounting or mail access' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then
    raise exception 'Ask for one to ninety-three days' using errcode = '22023';
  end if;
  select coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago') into v_zone from public.tenants t where t.id = v_tenant;

  if v_bank then
    select max(r.booking_date) into v_until from public.bank_statement_rows r where r.tenant_id = v_tenant;
  end if;

  with statement as (
    select r.id, r.booking_date, r.amount, btrim(regexp_replace(r.description, '^.*traspaso de\s*:?\s*', '', 'i')) as payer
      from public.bank_statement_rows r
     where v_bank and r.tenant_id = v_tenant and r.direction = 'credit' and r.description ~* 'traspaso de'
       and r.booking_date between p_from and p_to + 5
       and (p_amount is null or r.amount = p_amount)
  ), notices as (
    select m.id, m.received_at at time zone v_zone as at, (m.facts->>'amount')::numeric as amount,
           nullif(btrim(coalesce(m.facts->>'payer', '')), '') as payer, split_part(m.from_address, '@', 2) as bank
      from public.mail_messages m
     where v_mail and m.tenant_id = v_tenant and m.kind = 'transfer' and m.direction = 'in'
       and m.received_at >= p_from::timestamp at time zone v_zone
       and m.received_at < (p_to + 1)::timestamp at time zone v_zone
       and m.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
       and (p_amount is null or (m.facts->>'amount')::numeric = p_amount)
  ), dated as (
    select n.*, public.transfer_bank_day_internal(n.at) as bank_day from notices n
  ), paired as (
    -- El mismo pago en las dos partes sale una vez, con lo que dice cada una.
    select d.*, s.id as row_id
      from dated d
      left join lateral (
        select s.id from statement s
         where s.amount = d.amount and s.booking_date between d.at::date and d.bank_day + 1
         order by abs(s.booking_date - d.bank_day), s.id limit 1) s on true
  ), together as (
    select s.booking_date as day, null::text as hour, s.amount, s.payer, 'statement' as proof, s.booking_date as bank_day,
           s.id as row_id, false as with_notice
      from statement s
     where not exists (select 1 from paired p where p.row_id = s.id) and s.booking_date <= p_to
    union all
    select p.at::date, to_char(p.at, 'HH24:MI'), p.amount, p.payer,
           case when p.row_id is null then 'bank_notice' else 'statement' end,
           coalesce((select s.booking_date from statement s where s.id = p.row_id), p.bank_day), p.row_id, true
      from paired p
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'day', t.day, 'hour', t.hour, 'amount', public.clp_round(t.amount)::bigint, 'payer', t.payer, 'proof', t.proof, 'bankDay', t.bank_day,
           'sale', sale.number)) order by t.day desc, t.hour desc nulls last), '[]'::jsonb)
    into v_received
    from (select * from together order by day desc, hour desc nulls last limit 60) t
    left join lateral (
      select string_agg(i.invoice_number, ', ' order by i.invoice_number) as number
        from (
          select a.target_id as payment from public.bank_reconciliation_allocations a
           where a.tenant_id = v_tenant and a.row_id = t.row_id and a.target_kind = 'sales_payment'
          union
          select near.id from (
            select sp.id
              from public.sales_payments sp
              join public.sales_invoices si on si.id = sp.invoice_id and si.tenant_id = sp.tenant_id
              join public.payment_methods pm on pm.id = sp.payment_method_id and pm.tenant_id = sp.tenant_id and pm.code = 'transfer'
              left join public.customers c on c.id = si.customer_id and c.tenant_id = si.tenant_id
             where t.with_notice and sp.tenant_id = v_tenant and sp.deleted_at is null and sp.amount = t.amount
               and (sp.date at time zone v_zone)::date between t.day - 3 and t.day + 10
               and public.mail_names_match_internal(t.payer, coalesce(c.name, si.customer_name))
             order by abs((sp.date at time zone v_zone)::date - t.day), sp.created_at limit 1) near
        ) matched
        join public.sales_payments sp on sp.id = matched.payment and sp.tenant_id = v_tenant and sp.deleted_at is null
        join public.sales_invoices i on i.id = sp.invoice_id and i.tenant_id = v_tenant
    ) sale on true;

  select coalesce(jsonb_agg(jsonb_build_object(
           'sale', n.number, 'customer', n.customer, 'amount', public.clp_round(n.amount)::bigint, 'day', n.day,
           'notedAt', to_char(n.created_at at time zone v_zone, 'YYYY-MM-DD HH24:MI')) order by n.day desc, n.number desc), '[]'::jsonb)
    into v_noted
    from (
      select si.invoice_number as number, coalesce(c.name, si.customer_name) as customer, sp.amount,
             (sp.date at time zone v_zone)::date as day, sp.created_at
        from public.sales_payments sp
        join public.sales_invoices si on si.id = sp.invoice_id and si.tenant_id = sp.tenant_id
        join public.payment_methods pm on pm.id = sp.payment_method_id and pm.tenant_id = sp.tenant_id and pm.code = 'transfer'
        left join public.customers c on c.id = si.customer_id and c.tenant_id = si.tenant_id
       where sp.tenant_id = v_tenant and sp.deleted_at is null
         and sp.date >= p_from::timestamp at time zone v_zone and sp.date < (p_to + 1)::timestamp at time zone v_zone
         and (p_amount is null or sp.amount = p_amount)
         and not exists (
           select 1 from public.bank_reconciliation_allocations a
            where a.tenant_id = v_tenant and a.target_kind = 'sales_payment' and a.target_id = sp.id)
         and not (v_mail and exists (
           select 1 from public.mail_messages m
            where m.tenant_id = v_tenant and m.kind = 'transfer' and m.direction = 'in'
              and m.received_at between sp.date - interval '4 days' and sp.date + interval '4 days'
              and m.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' and (m.facts->>'amount')::numeric = sp.amount
              and public.mail_names_match_internal(m.facts->>'payer', coalesce(c.name, si.customer_name))))
       order by sp.date desc limit 60
    ) n;

  return jsonb_build_object(
    'from', p_from, 'to', p_to, 'statementUntil', v_until, 'readsNotices', v_mail,
    'received', v_received, 'notedWithoutProof', v_noted);
end;
$$;

comment on function public.transfers_received_v1(date, date, numeric) is
  'Transferencias que nos hicieron: si llegó un pago al banco, sin esperar la cartola. received: lo que muestra la cartola (proof statement) o avisó por correo el banco de quien paga (bank_notice), con su venta. notedWithoutProof: ventas anotadas como transferencia sin una ni otro; no prueba que no llegó: menos de la mitad avisa por correo. statementUntil: hasta qué día llega la cartola. bankDay: con qué fecha sale en el banco; después de las 14:00, en fin de semana o feriado, el hábil siguiente. p_amount nulo trae todas. No incluye tarjetas (Transbank).';

revoke all on function public.transfers_received_v1(date, date, numeric) from public, anon;
grant execute on function public.transfers_received_v1(date, date, numeric) to authenticated, service_role;

commit;
