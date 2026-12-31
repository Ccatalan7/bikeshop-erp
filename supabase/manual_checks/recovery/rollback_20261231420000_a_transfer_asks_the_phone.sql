-- Vuelta atrás de 20261231420000: deja «El aviso del banco anota el pago» como lo dejó la 20261231390000.
--   bash scripts/db/query.sh production --write --file supabase/manual_checks/recovery/rollback_20261231420000_a_transfer_asks_the_phone.sql
--
-- Antes de volver atrás conviene apagar el interruptor (`bank_notice_payment_mode` = off): con eso no suena ningún aviso más y no hay que
-- tocar nada. Los pagos que alguien confirmó se quedan: son pagos. Lo que se preguntaba vuelve a la fila; lo que sólo oyó un teléfono se
-- borra, porque la fila de antes era de correos, y con ellos se va quién contestó cada uno.
begin;
set local lock_timeout = '3s';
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
do $drop$
declare
  v_name regprocedure;
begin
  for v_name in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
    'bank_notice_not_done_internal', 'bank_notice_of_mail_internal', 'bank_notice_heard_internal', 'bank_notice_said_internal',
    'bank_notices_internal', 'bank_notice_sales_internal', 'bank_notice_look_internal', 'bank_notice_note_internal',
    'can_note_sales_payment_internal', 'bank_notice_is_private_internal', 'bank_notice_people_internal', 'bank_notice_tell_internal',
    'bank_notice_ask_internal', 'bank_notice_take_internal', 'bank_notice_gather_internal', 'bank_notice_sale_internal',
    'bank_notice_card_internal', 'bank_notice_answer_internal')
  loop
    execute format('drop function %s', v_name);
  end loop;
end;
$drop$;
drop table public.bank_notice_keys, public.bank_notice_people, public.bank_notice_phones;
select pg_temp.patch_function('public.workshop_backup_policy_internal()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'bank_notice_payments', 'bank_notice_people', 'bank_notice_phones', 'bank_reconciliation_undos'$a$, $b$'bank_notice_payments', 'bank_reconciliation_undos'$b$)));

delete from public.bank_notice_payments where message_id is null;
update public.bank_notice_payments set state = 'waiting', invoice_id = null, payment_id = null where state = 'asked';
drop index public.bank_notice_payments_waiting, public.bank_notice_payments_by_payment;
alter table public.bank_notice_payments
  drop constraint bank_notice_payments_heard, drop constraint bank_notice_payments_asked, drop constraint bank_notice_payments_state_check,
  drop column phone_ref, drop column heard, drop column told, drop column asked_at, drop column answer, drop column answered_by, drop column answered_at,
  alter column message_id set not null,
  add constraint bank_notice_payments_state_check check (state in ('waiting', 'shadow', 'noted', 'left'));
create index bank_notice_payments_waiting on public.bank_notice_payments (look_at) where state = 'waiting';

create or replace function public.bank_notice_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select case when setting.value in ('off', 'on') then setting.value else 'shadow' end
    from (select (select lower(btrim(s.value)) from public.company_settings s
                   where s.tenant_id = p_tenant_id and s.key = 'bank_notice_payment_mode') as value) setting
$$;

create function public.bank_notice_queue_internal()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  if new.sender_party_type is distinct from 'bank' or new.received_at < now() - interval '5 days'
     or public.bank_notice_mode_internal(new.tenant_id) = 'off' then
    return null;
  end if;
  insert into public.bank_notice_payments (tenant_id, message_id, received_at)
  values (new.tenant_id, new.id, new.received_at)
  on conflict (tenant_id, message_id) do nothing;
  return null;
exception when others then
  raise warning 'bank_notice_queue: %', sqlstate;
  return null;
end;
$$;

create trigger bank_notice_queue after update of classified_at on public.mail_messages
  for each row when (new.direction = 'in' and new.kind = 'transfer') execute function public.bank_notice_queue_internal();

create function public.bank_notice_look_internal(p_tenant_id uuid, p_message_id uuid, p_at timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_now timestamptz := coalesce(p_at, clock_timestamp());
  v_notice record;
  v_amount numeric;
  v_payer text;
  v_words text[];
  v_account text;
  v_seen record;
  v_proven boolean;
begin
  select m.id, m.received_at, m.from_address, m.body_text, m.facts, m.sender_proof,
         (m.done_at is not null and m.done_at <= v_now) or (m.archived_by is not null and m.archived_at <= v_now) as handled
    into v_notice
    from public.mail_messages m
    join public.mail_mailboxes box on box.id = m.mailbox_id and box.tenant_id = m.tenant_id and box.is_active
   where m.tenant_id = p_tenant_id and m.id = p_message_id and m.kind = 'transfer' and m.direction = 'in' and m.sender_party_type = 'bank';
  if not found then
    return jsonb_build_object('state', 'left', 'reason', 'not_a_notice');
  end if;

  v_amount := case when v_notice.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' then public.clp_round((v_notice.facts->>'amount')::numeric) end;
  v_payer := nullif(btrim(coalesce(v_notice.facts->>'payer', '')), '');
  v_words := public.mail_name_tokens_internal(v_payer);
  if coalesce(v_amount, 0) <= 0 or cardinality(v_words) < 2 then
    return jsonb_build_object('state', 'left', 'reason', 'incomplete');
  end if;
  -- Lo que entra a una billetera no entró a la cuenta del taller: tiene su propio camino.
  if v_notice.from_address ~* '[@.]mercadopago\.' then
    return jsonb_build_object('state', 'left', 'reason', 'wallet');
  end if;
  -- Ninguno de los avisos reales dice esto; uno que lo diga no es una transferencia hecha.
  if v_notice.body_text ~* '(rechazad|fallid|reversad|anulad|programad|agendad|pendiente|en proceso)|no (se )?(pudo|ha podido|fue posible)' then
    return jsonb_build_object('state', 'left', 'reason', 'not_done');
  end if;
  v_account := public.bank_notice_account_internal(p_tenant_id, v_notice.body_text);
  if v_account not in ('ours', 'unsaid') then
    return jsonb_build_object('state', 'left', 'reason', case v_account when 'other' then 'other_account' else 'account_unknown' end);
  end if;

  -- Ya está anotado, con cualquier medio: también si quien lo anotó se equivocó de medio.
  if exists (
       select 1
         from public.sales_payments payment
         join public.sales_invoices sale on sale.id = payment.invoice_id and sale.tenant_id = p_tenant_id
         left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
        where payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.amount = v_amount
          and payment.date >= v_notice.received_at - interval '3 days' and payment.date < v_notice.received_at + interval '10 days'
          and payment.created_at <= v_now
          and public.mail_names_match_internal(v_payer, coalesce(customer.name, sale.customer_name))) then
    return jsonb_build_object('state', 'left', 'reason', 'already_noted');
  end if;
  -- O se anotó en la venta de otra persona, por la que pagó: una transferencia por ese monto, sin aviso propio, desde que llegó éste.
  -- Una hora antes también: en el mesón se cobra mirando el teléfono y el correo llega después.
  if exists (
       select 1
         from public.sales_payments payment
         join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = p_tenant_id
          and lower(method.code) in ('transfer', 'bank_transfer', 'transferencia')
         join public.sales_invoices sale on sale.id = payment.invoice_id and sale.tenant_id = p_tenant_id
         left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
        where payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.amount = v_amount
          and payment.created_at >= v_notice.received_at - interval '1 hour' and payment.created_at < v_notice.received_at + interval '10 days'
          and payment.created_at <= v_now
          and not exists (
            select 1 from public.mail_messages own
             where own.tenant_id = p_tenant_id and own.kind = 'transfer' and own.direction = 'in' and own.id <> p_message_id
               and own.received_at between payment.created_at - interval '45 days' and payment.created_at + interval '1 day' and own.received_at <= v_now
               and case when own.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' then public.clp_round((own.facts->>'amount')::numeric) end = v_amount
               and public.mail_names_match_internal(own.facts->>'payer', coalesce(customer.name, sale.customer_name)))) then
    return jsonb_build_object('state', 'left', 'reason', 'noted_to_other');
  end if;
  if v_notice.handled then
    return jsonb_build_object('state', 'left', 'reason', 'by_hand');
  end if;

  -- Un pedido web espera la cartola o a una persona (20261222021000).
  if exists (select 1 from public.online_transfer_receipts receipt
              where receipt.tenant_id = p_tenant_id and receipt.message_id = p_message_id and receipt.order_id is not null)
     or exists (select 1 from public.online_orders orders
                 where orders.tenant_id = p_tenant_id and not coalesce(orders.is_test, false) and orders.payment_status = 'pending'
                   and orders.total = v_amount and orders.created_at <= v_now and orders.created_at > v_notice.received_at - interval '60 days'
                   and public.mail_names_match_internal(v_payer, orders.customer_name)) then
    return jsonb_build_object('state', 'left', 'reason', 'web_order');
  end if;

  -- Dos avisos iguales pueden ser dos pagos o el mismo dos veces.
  if exists (select 1 from public.mail_messages other
              where other.tenant_id = p_tenant_id and other.kind = 'transfer' and other.direction = 'in' and other.id <> p_message_id
                and other.received_at between v_notice.received_at - interval '5 days' and v_notice.received_at + interval '5 days'
                and other.received_at <= v_now
                and case when other.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' then public.clp_round((other.facts->>'amount')::numeric) end = v_amount
                and public.mail_names_match_internal(v_payer, other.facts->>'payer')) then
    return jsonb_build_object('state', 'left', 'reason', 'twice');
  end if;

  with sales as materialized (
    select sale.id, sale.status, sale.created_at, coalesce(customer.name, sale.customer_name) as who,
           public.mail_name_tokens_internal(coalesce(customer.name, sale.customer_name)) as words,
           public.clp_round(sale.balance) + case when p_at is null then 0 else coalesce((
             select sum(later.amount) from public.sales_payments later
              where later.tenant_id = p_tenant_id and later.invoice_id = sale.id and later.deleted_at is null and later.created_at > v_now), 0) end as owed
      from public.sales_invoices sale
      left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
     where sale.tenant_id = p_tenant_id and (p_at is not null or sale.balance > 0)
       and lower(coalesce(sale.status, '')) not in ('cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada')
       and sale.created_at <= v_now and sale.created_at > v_notice.received_at - interval '180 days'
  ), theirs as materialized (
    select sale.id, sale.created_at, sale.owed = v_amount as exact,
           -- «Ana Luz Quiroz» no es «Ana Luz Medel»: dos palabras iguales no bastan si las dos traen otra distinta.
           cardinality(sale.words) >= 2 and (sale.words <@ v_words or v_words <@ sale.words) as sure,
           -- Pagar un borrador lo confirma y mueve stock, salvo el de un trabajo sin terminar: ahí es un abono.
           not public.sales_invoice_is_unposted(sale.status) or public.sales_payment_is_job_deposit_internal(p_tenant_id, sale.id) as payable
      from sales sale
     where sale.owed > 0 and public.mail_names_match_internal(v_payer, sale.who)
  )
  select count(*) filter (where theirs.sure and theirs.payable) as open_sales,
         count(*) filter (where theirs.exact) as exact_sales,
         count(*) filter (where theirs.exact and theirs.sure and not theirs.payable) as drafts,
         (array_agg(theirs.id) filter (where theirs.exact and theirs.sure and theirs.payable))[1] as sale_id,
         max(theirs.created_at) filter (where theirs.exact and theirs.sure and theirs.payable) as sale_at
    into v_seen from theirs;

  if v_seen.open_sales > 1 or v_seen.exact_sales > 1 then
    return jsonb_build_object('state', 'left', 'reason', 'several_sales');
  end if;
  if v_seen.sale_id is null then
    return jsonb_build_object('state', 'waiting', 'reason',
      case when v_seen.drafts > 0 then 'draft' when v_seen.open_sales > 0 then 'other_amount'
        when v_seen.exact_sales > 0 then 'other_name' else 'no_sale' end);
  end if;
  if exists (select 1 from public.online_orders orders where orders.tenant_id = p_tenant_id and orders.sales_invoice_id = v_seen.sale_id) then
    return jsonb_build_object('state', 'left', 'reason', 'web_order');
  end if;
  if v_seen.sale_at > v_now - interval '3 minutes' then
    return jsonb_build_object('state', 'waiting', 'reason', 'just_made');
  end if;
  if public.job_invoice_difference_internal(p_tenant_id, v_seen.sale_id) is not null then
    return jsonb_build_object('state', 'waiting', 'reason', 'totals_differ');
  end if;

  -- Lo último: así se sabe cuántos calzaban y no se pudo comprobar de quién venían.
  v_proven := public.mail_sender_proven_internal(v_notice.sender_proof, v_notice.from_address);
  if v_proven is not true then
    return jsonb_build_object('state', case when v_proven is null then 'waiting' else 'left' end,
      'reason', case when v_proven is null then 'proof_unread' else 'not_proven' end, 'invoice_id', v_seen.sale_id);
  end if;
  return jsonb_build_object('state', 'match', 'invoice_id', v_seen.sale_id, 'amount', v_amount);
end;
$$;

create function public.bank_notice_note_internal(p_tenant_id uuid, p_message_id uuid, p_invoice_id uuid, p_amount numeric, p_at timestamptz)
returns uuid
language plpgsql
security invoker
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_methods uuid[];
  v_signed text;
  v_result jsonb;
begin
  select array_agg(method.id) into v_methods
    from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.is_active and lower(method.code) in ('transfer', 'bank_transfer', 'transferencia')
     and method.usage_scope in ('inbound', 'both');
  if coalesce(cardinality(v_methods), 0) <> 1 then
    raise exception 'bank_notice_no_method' using errcode = 'check_violation';
  end if;
  v_signed := public.change_sign_internal('system', 'bank', p_message_id::text);
  v_result := public.sales_payment_note_internal(p_tenant_id, null, p_invoice_id, v_methods[1], 'bank-notice:' || p_message_id, p_amount,
    p_at, null, 'Aviso del banco', 'no_tax');
  perform set_config('vinabike.change_actor', v_signed, true);
  -- La llave es el correo: si ese pago se deshizo, el comando contesta el de antes y no hay nada que anotar.
  if (v_result->>'replayed')::boolean then
    raise exception 'bank_notice_replayed' using errcode = 'check_violation';
  end if;
  return (v_result->'payment'->>'id')::uuid;
end;
$$;

create or replace function public.bank_notice_work_internal()
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set lock_timeout to '750ms'
as $$
declare
  v_row public.bank_notice_payments%rowtype;
  v_mode text;
  v_look jsonb;
  v_payment uuid;
  v_decided integer := 0;
begin
  for v_row in
    select notice.* from public.bank_notice_payments notice
     where notice.state = 'waiting' and notice.look_at <= clock_timestamp()
     order by notice.received_at, notice.id limit 20 for update skip locked
  loop
    v_mode := public.bank_notice_mode_internal(v_row.tenant_id);
    begin
      v_look := case when v_mode = 'off' then '{"state": "waiting", "reason": "off"}'::jsonb
        else public.bank_notice_look_internal(v_row.tenant_id, v_row.message_id) end;
      if v_look->>'state' = 'match' then
        v_payment := public.bank_notice_note_internal(v_row.tenant_id, v_row.message_id, (v_look->>'invoice_id')::uuid,
          (v_look->>'amount')::numeric, v_row.received_at);
        -- En shadow el pago se hizo entero y aquí se deshace, con su asiento y su aviso: queda sólo que se habría podido.
        if v_mode <> 'on' then raise exception using errcode = 'BN001', message = 'bank_notice_shadow'; end if;
        v_look := v_look || jsonb_build_object('state', 'noted', 'payment_id', v_payment);
      end if;
    exception
      when sqlstate 'BN001' then
        v_look := v_look || '{"state": "shadow"}'::jsonb;
      when others then
        -- La venta cambió o la tiene otra persona: se vuelve a mirar. El motivo es sólo el código: el mensaje trae montos y nombres.
        v_look := jsonb_build_object('state', 'waiting', 'reason', 'refused ' || sqlstate);
    end;
    -- Cinco días esperando su venta: es de una persona.
    if v_look->>'state' = 'waiting' and v_row.received_at < clock_timestamp() - interval '5 days' then
      v_look := v_look || '{"state": "left"}'::jsonb;
    end if;
    update public.bank_notice_payments notice
       set state = v_look->>'state', reason = v_look->>'reason', invoice_id = (v_look->>'invoice_id')::uuid,
           payment_id = (v_look->>'payment_id')::uuid,
           decided_at = case when v_look->>'state' <> 'waiting' then clock_timestamp() end,
           -- La primera hora, en cada traída; después, cada quince minutos.
           look_at = clock_timestamp() + case when v_row.received_at > clock_timestamp() - interval '1 hour' then interval '0' else interval '15 minutes' end
     where notice.id = v_row.id;
    if v_look->>'state' <> 'waiting' then v_decided := v_decided + 1; end if;
    exit when v_look->>'state' in ('noted', 'shadow');
  end loop;
  return v_decided;
end;
$$;

revoke all on function public.bank_notice_queue_internal() from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_look_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_note_internal(uuid, uuid, uuid, numeric, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_work_internal() from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_mode_internal(uuid) from public, anon, authenticated, service_role;
notify pgrst, 'reload schema';
commit;
