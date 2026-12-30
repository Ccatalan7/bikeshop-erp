-- El aviso del banco anota el pago (R-348).
--
-- Quien transfiere pone el correo del taller, y su banco avisa en minutos. El ERP ya leía ese aviso y lo mostraba en la venta, pero
-- anotarlo era de una persona: entre un minuto y dos horas después, y algunos a los días. Medido con los 48 avisos con monto y
-- nombre de julio a diciembre de 2026, sabiendo sólo lo que se sabía cuando llegó cada uno: 14 calzan con la única venta abierta de
-- esa persona, por su saldo exacto. En los 13 que alguien anotó después, era esa misma venta; en ninguno, otra.
--
-- 1. SE ANOTA SÓLO LO QUE TIENE UNA RESPUESTA. El aviso viene del banco, no nombra otra cuenta que la del taller, quien paga tiene
--    una sola venta abierta, un nombre está entero dentro del otro y el monto es su saldo. Con más de una venta, otro aviso igual en
--    cinco días, un pago ya anotado, un pedido web o un borrador que no es de un trabajo, queda para una persona, como hasta ahora.
--    Uno de cada tres avisos es de alguien que paga por otro: si ese monto ya se anotó en otra venta, tampoco se usa.
--
-- 2. QUE VENGA DEL BANCO LO DICE EL SERVIDOR QUE LO RECIBIÓ. Gmail y Zoho comprueban cada correo y anotan el resultado arriba
--    (`Authentication-Results`, RFC 8601). `mail-sync` lo guarda en `mail_messages.sender_proof`, y aquí se exige que el dominio que
--    se ve sea el que firmó o autorizó el envío. Sin eso, el aviso no anota nada.
--
-- 3. SI NO CALZA AL LLEGAR, SE VUELVE A MIRAR CINCO DÍAS: la venta puede nacer después, al terminar el trabajo. Una recién hecha no
--    se toca: la está cobrando alguien en el mesón.
--
-- 4. EL MISMO COMANDO PARA LA PERSONA Y PARA EL SERVIDOR. `register_sales_payment_with_invoice_tax` pide una persona con sesión. Su
--    cuerpo pasa entero a `sales_payment_note_internal`; la de la app queda como la puerta, que dice quién es y de qué taller. No se
--    inventa un usuario para el servidor: el pago queda firmado por el banco.
--
-- 5. GANA UNO. La venta se toma con candado: si una persona cobra a la vez, el segundo encuentra el saldo en cero. A la persona se le
--    dice que ya está anotado y a qué hora avisó el banco. Deshacerlo es «Deshacer pago», y no se vuelve a anotar.
--
-- 6. UN AVISO NO ES LA PLATA. Si la cartola ya cubre ese día y no trae el abono, «Hoy» muestra el pago para revisarlo.
--
-- Interruptor: `company_settings.bank_notice_payment_mode` = off | shadow | on. Sin fila, shadow: hace el pago entero, lo deshace en
-- el acto y guarda qué habría anotado. Lo que quedó en shadow no se anota al encenderlo. `scripts/db/bank_notice_exam.sql` compara la
-- regla con lo que anotó la gente.
--
-- Contrato: docs/architecture/bank-reconciliation-contract.md, «A bank notice notes the payment».
-- Prueba: supabase/tests/a_bank_notice_notes_the_payment.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231390000_a_bank_notice_notes_the_payment.sql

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

-- 1. Quién mandó el correo, según el servidor que lo recibió -------------------------------------------------------------------
-- `{by, via, dmarc, dmarc_from, dkim: [dominios que firmaron], spf}`. Sin `by`, el correo no trae el veredicto. Nulo: no se ha leído.
alter table public.mail_messages add column sender_proof jsonb;

comment on column public.mail_messages.sender_proof is
  'Lo que anotó el servidor que recibió el correo al comprobar quién lo manda (Authentication-Results). Lo escribe mail-sync (20261231390000).';

select pg_temp.patch_function('public.mail_upsert_messages_v1(uuid,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$      labels, provider_read, in_inbox, is_bulk, received_at
    ) values ($old$,
$new$      labels, provider_read, in_inbox, is_bulk, received_at, sender_proof
    ) values ($new$),
  jsonb_build_array(
$old$      coalesce((v_item->>'received_at')::timestamptz, now())
    )$old$,
$new$      coalesce((v_item->>'received_at')::timestamptz, now()),
      case when jsonb_typeof(v_item->'sender_proof') = 'object' then v_item->'sender_proof' end
    )$new$),
  jsonb_build_array(
$old$          has_attachments = mm.has_attachments or excluded.has_attachments
$old$,
$new$          has_attachments = mm.has_attachments or excluded.has_attachments,
          sender_proof = coalesce(mm.sender_proof, excluded.sender_proof)
$new$)));

-- El dominio que se ve, ¿es el que firmó o autorizó el envío? Vale sólo lo que anotó quien recibió el correo: en Gmail, el campo que
-- sigue a su propio «Received». Nulo si el correo todavía no se comprueba.
create function public.mail_sender_proven_internal(p_proof jsonb, p_from text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select case when p_proof is null then null else
    coalesce((p_proof->>'by' = 'mx.google.com' and p_proof->>'via' = 'mx.google.com') or p_proof->>'by' ~ '^mx\.zoho(mail)?\.', false)
    and exists (
      select 1
        from (select split_part(lower(btrim(coalesce(p_from, ''))), '@', 2) as seen) sender,
             lateral (
               select lower(p_proof->>'dmarc_from') as domain where p_proof->>'dmarc' = 'pass'
               union all
               select lower(signed.domain) from jsonb_array_elements_text(
                 case when jsonb_typeof(p_proof->'dkim') = 'array' then p_proof->'dkim' else '[]'::jsonb end) signed(domain)
             ) said
       where sender.seen ~ '^[^.].*\.[a-z]{2,}$' and said.domain ~ '^[^.].*\.[a-z]{2,}$'
         and (said.domain = sender.seen
              or right(sender.seen, length(said.domain) + 1) = '.' || said.domain
              or right(said.domain, length(sender.seen) + 1) = '.' || sender.seen)) end
$$;

-- Los avisos que ya estaban guardados se comprueban una vez, por la misma sincronización.
create function public.mail_notices_without_proof_v1(p_limit integer default 20)
returns table (message_id uuid, tenant_id uuid, mailbox_id uuid, provider_message_id text, provider_folder_id text)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select notice.id, box.tenant_id, box.id, notice.provider_message_id, notice.provider_folder_id
    from public.mail_mailboxes box
    join lateral (
      select m.id, m.provider_message_id, m.provider_folder_id, m.received_at
        from public.mail_messages m
       where m.tenant_id = box.tenant_id and m.kind = 'transfer' and m.mailbox_id = box.id
         and m.direction = 'in' and m.sender_party_type = 'bank' and m.sender_proof is null
       order by m.received_at desc limit 50) notice on true
   where box.is_active
   order by notice.received_at desc
   limit greatest(1, least(coalesce(p_limit, 20), 50))
$$;

create function public.mail_sender_proof_v1(p_message_id uuid, p_proof jsonb)
returns void
language sql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  update public.mail_messages m set sender_proof = p_proof
   where m.id = p_message_id and m.sender_proof is null and jsonb_typeof(p_proof) = 'object'
$$;

-- 2. Qué se decidió con cada aviso ------------------------------------------------------------------------------------------------
create function public.bank_notice_mode_internal(p_tenant_id uuid)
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

create table public.bank_notice_payments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  message_id uuid not null,
  received_at timestamptz not null,
  state text not null default 'waiting' check (state in ('waiting', 'shadow', 'noted', 'left')),
  reason text,
  invoice_id uuid,
  payment_id uuid,
  look_at timestamptz not null default now(),
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  unique (tenant_id, message_id),
  check (state <> 'noted' or (invoice_id is not null and payment_id is not null)),
  check (state <> 'shadow' or invoice_id is not null)
);
create index bank_notice_payments_waiting on public.bank_notice_payments (look_at) where state = 'waiting';
create index bank_notice_payments_by_sale on public.bank_notice_payments (tenant_id, invoice_id) where state = 'noted';

comment on table public.bank_notice_payments is
  'Qué se hizo con cada aviso de transferencia del banco: espera, se anotó el pago, se habría anotado (shadow) o queda para una persona, y por qué. El pago deshecho no se vuelve a anotar: su aviso ya tiene respuesta (20261231390000).';

alter table public.bank_notice_payments enable row level security;
revoke all on table public.bank_notice_payments from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.workshop_backup_policy_internal()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'bank_reconciliation_undos', 'bank_watch'$a$, $b$'bank_notice_payments', 'bank_reconciliation_undos', 'bank_watch'$b$)));

-- Un aviso que llega queda en la fila. Anotar va aparte: el correo se guarda aunque eso falle, y no se queda con el candado de la
-- venta mientras llegan otros.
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

-- 3. A qué venta corresponde ------------------------------------------------------------------------------------------------------
-- A qué cuenta dice el aviso que entró: `ours`, `other`, `unsaid` (BCI nombra sólo el banco) o `unknown` si el taller no tiene la suya
-- escrita. Se comparan los cuatro últimos números, como en los pedidos web (20261222021000).
create function public.bank_notice_account_internal(p_tenant_id uuid, p_body text)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with ours as (
    select right(said.digits, 4) as ending
      from (select regexp_replace(setting.value, '[^0-9]', '', 'g') as digits from public.website_settings setting
             where setting.tenant_id = p_tenant_id and setting.key = 'payment_transfer_account_number'
            union all
            select regexp_replace(account.account_number, '[^0-9]', '', 'g') from public.company_bank_accounts account
             where account.tenant_id = p_tenant_id and account.is_active) said
     where length(said.digits) >= 4
  ), numbers as (
    select regexp_replace(found[1], '[^0-9]', '', 'g') as digits
      from regexp_matches(coalesce(p_body, ''), '([0-9xX*][0-9xX*.-]{2,30}[0-9])', 'g') found
  )
  select case
    when not exists (select 1 from ours) then 'unknown'
    when exists (select 1 from numbers join ours on length(numbers.digits) >= 4 and right(numbers.digits, 4) = ours.ending) then 'ours'
    -- «…a su cuenta. Monto: $20.000»: ése no es el número de la cuenta.
    when p_body ~* '\m(cuenta|cta)\M((?!monto|fecha|hora)[^0-9$]){0,40}[0-9x*][0-9x*.-]{3,30}[0-9]' then 'other'
    else 'unsaid' end
$$;

-- Sólo mira. `match` con su venta, `waiting` si puede calzar más tarde y `left` si es de una persona. Con `p_at` contesta lo que se
-- sabía en ese momento: así se examina la regla con los avisos que ya pasaron.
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

-- 4. El mismo comando para la persona y para el servidor ---------------------------------------------------------------------------
do $extract$
declare
  v_body text;
  v_door text := $old$  if v_actor is null then
    raise exception 'Authenticated payment operator is required'
      using errcode = '42501';
  end if;

  select profile.tenant_id
    into v_tenant
    from public.user_profiles profile
   where profile.user_id = v_actor
     and profile.is_active is true;
  perform public.assert_sales_payment_access(v_tenant);
$old$;
  v_over text := $old$    raise exception 'El pago excede el saldo pendiente de la factura de venta.';
$old$;
begin
  select prosrc into strict v_body from pg_proc
   where oid = 'public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)'::regprocedure;
  if (select count(*) from unnest(array[v_door, v_over, '  v_actor uuid := auth.uid();' || chr(10), '  v_tenant uuid;' || chr(10)]) piece
       where (length(v_body) - length(replace(v_body, piece, ''))) / length(piece) <> 1) > 0
     or position('auth.' in replace(v_body, '  v_actor uuid := auth.uid();', '')) > 0 then
    raise exception 'Revisar register_sales_payment_with_invoice_tax antes de sacar su cuerpo';
  end if;
  v_body := replace(v_body, '  v_actor uuid := auth.uid();' || chr(10), '  v_actor uuid := p_actor;' || chr(10));
  v_body := replace(v_body, '  v_tenant uuid;' || chr(10), '  v_tenant uuid := p_tenant_id;' || chr(10));
  v_body := replace(v_body, v_door, '  perform public.assert_sales_payment_access(v_tenant);' || chr(10));
  v_body := replace(v_body, v_over, $new$    -- Lo anotó el aviso del banco mientras alguien cobraba.
    perform public.bank_notice_already_noted_internal(v_tenant, v_invoice.id, v_amount);
$new$ || v_over);
  execute $head$create function public.sales_payment_note_internal(
    p_tenant_id uuid, p_actor uuid, p_invoice_id uuid, p_payment_method_id uuid, p_idempotency_key text, p_amount numeric,
    p_date timestamptz, p_reference text, p_notes text, p_tax_treatment text)
    returns jsonb language plpgsql security invoker set search_path to 'public' as $head$ || quote_literal(v_body);
end;
$extract$;

comment on function public.sales_payment_note_internal(uuid, uuid, uuid, uuid, text, numeric, timestamptz, text, text, text) is
  'Anota el pago de una venta: el único cuerpo, para la persona (register_sales_payment_with_invoice_tax) y para el aviso del banco. Sin persona, p_actor es nulo (20261231390000).';

create or replace function public.register_sales_payment_with_invoice_tax(
  p_invoice_id uuid, p_payment_method_id uuid, p_idempotency_key text, p_amount numeric, p_date timestamp with time zone,
  p_reference text, p_notes text, p_tax_treatment text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid;
begin
  if v_actor is null then
    raise exception 'Authenticated payment operator is required'
      using errcode = '42501';
  end if;
  select profile.tenant_id
    into v_tenant
    from public.user_profiles profile
   where profile.user_id = v_actor
     and profile.is_active is true;
  return public.sales_payment_note_internal(v_tenant, v_actor, p_invoice_id, p_payment_method_id, p_idempotency_key, p_amount,
    p_date, p_reference, p_notes, p_tax_treatment);
end;
$function$;

-- Lo que se le dice a quien cobra lo que el banco ya anotó.
create function public.bank_notice_already_noted_internal(p_tenant_id uuid, p_invoice_id uuid, p_amount numeric)
returns void
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_at timestamp;
  v_payment uuid;
begin
  select notice.received_at at time zone public.workshop_time_zone_internal(p_tenant_id), payment.id into v_at, v_payment
    from public.bank_notice_payments notice
    join public.sales_payments payment on payment.tenant_id = p_tenant_id and payment.id = notice.payment_id and payment.deleted_at is null
   where notice.tenant_id = p_tenant_id and notice.invoice_id = p_invoice_id and notice.state = 'noted' and payment.amount = p_amount
   order by notice.received_at desc limit 1;
  if found then
    raise exception 'Ya está anotado: el banco avisó esta transferencia el % a las %.', to_char(v_at, 'DD/MM'), to_char(v_at, 'HH24:MI')
      using errcode = 'check_violation', hint = 'sale_noted_by_bank_notice', detail = jsonb_build_object('payment_id', v_payment)::text;
  end if;
end;
$$;

-- «Registró: Aviso del banco», en vez de nada.
select pg_temp.patch_function('public.create_sales_payment_erp_notification()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_recorded_by := public.erp_actor_display_name(auth.uid(), NEW.tenant_id);
$old$,
$new$  v_recorded_by := public.erp_actor_display_name(auth.uid(), NEW.tenant_id);
  if v_recorded_by is null and nullif(current_setting('vinabike.change_actor', true), '')::jsonb->>'source' = 'bank' then
    v_recorded_by := 'Aviso del banco';
  end if;
$new$)));

-- 5. El trabajo: al terminar cada traída de correo ----------------------------------------------------------------------------------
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

-- Un pago por corrida: así nunca se tienen dos ventas tomadas a la vez. Las corridas son cada dos minutos y los avisos, dos por semana.
create function public.bank_notice_work_internal()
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

create or replace function public.finish_mail_sync_run_v1(p_run_id uuid, p_result jsonb, p_error text)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  update public.mail_sync_runs
     set finished_at = clock_timestamp(), result = p_result, error = left(p_error, 1000)
   where id = p_run_id;
  -- Lo que acaba de llegar del banco (20261231390000). Si falla, la traída igual queda terminada.
  begin
    perform public.bank_notice_work_internal();
  exception when others then
    raise warning 'bank_notice_work: %', sqlstate;
  end;
end;
$function$;

-- 6. Un aviso no es la plata --------------------------------------------------------------------------------------------------------
-- Los pagos que anotó un aviso y la cartola no trae, con ese día ya leído. El banco muestra una transferencia el mismo día o el hábil
-- que sigue (`transfer_bank_day_internal`). Si el abono está sin explicar en la cartola, la pregunta es ésa y no sale aquí.
create function public.bank_notice_missing_internal(p_tenant_id uuid)
returns table (payment_id uuid, invoice_id uuid, invoice_number text, customer text, amount numeric, noticed_at timestamptz, noticed_on date, through date)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with noted as materialized (
    select payment.id, payment.invoice_id, payment.amount, method.account_id, notice.received_at, at.at::date as day,
           public.transfer_bank_day_internal(at.at) as bank_day
      from public.bank_notice_payments notice
      join public.sales_payments payment on payment.tenant_id = p_tenant_id and payment.id = notice.payment_id and payment.deleted_at is null
      join public.payment_methods method on method.tenant_id = p_tenant_id and method.id = payment.payment_method_id
       and lower(method.code) in ('transfer', 'bank_transfer', 'transferencia')
     cross join lateral (select notice.received_at at time zone public.workshop_time_zone_internal(p_tenant_id) as at) at
     where notice.tenant_id = p_tenant_id and notice.state = 'noted'
       and not exists (select 1 from public.bank_reconciliation_allocations seen
                        where seen.tenant_id = p_tenant_id and seen.target_kind = 'sales_payment' and seen.target_id = payment.id)
  )
  select noted.id, noted.invoice_id, sale.invoice_number, coalesce(customer.name, sale.customer_name), noted.amount, noted.received_at, noted.day, read.through
    from noted
    join public.sales_invoices sale on sale.tenant_id = p_tenant_id and sale.id = noted.invoice_id
    left join public.customers customer on customer.tenant_id = p_tenant_id and customer.id = sale.customer_id
   cross join lateral (select max(period.last_day) as through from public.bank_periods_internal(p_tenant_id, noted.account_id) period) read
   where read.through > noted.bank_day
     and not exists (
       select 1 from generate_series(noted.day, noted.bank_day, interval '1 day') day
        where (public.chile_business_day_internal(day::date) and to_char(day, 'MM-DD') <> '12-31' or day::date = noted.bank_day)
          and not exists (select 1 from public.bank_periods_internal(p_tenant_id, noted.account_id) period
                           where day::date between period.first_day and period.last_day))
     and not exists (
       select 1 from public.bank_statement_rows credit
         join public.bank_statement_imports statement on statement.tenant_id = p_tenant_id and statement.id = credit.import_id
          and statement.erp_account_id = noted.account_id
        where credit.tenant_id = p_tenant_id and credit.direction = 'credit' and credit.amount = noted.amount
          and credit.booking_date between noted.day and noted.bank_day + 1
          and not exists (select 1 from public.bank_reconciliation_allocations used
                           where used.tenant_id = p_tenant_id and used.row_id = credit.id))
$$;

select pg_temp.patch_function('public.agent_today_bank_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  union all
    select 'bank_unread:'||j.id,'bank_unread'$old$,
$new$  union all
    select 'bank_missing:'||m.payment_id,'bank_missing','calm','owner',21.5::numeric,m.noticed_at,m.noticed_at,
      jsonb_build_object('title','Pago sin abono en la cartola','invoice_id',m.invoice_id,'payment_id',m.payment_id,'through',m.through,
        'detail',concat_ws(' · ',m.invoice_number,m.customer,public.agent_money_internal(m.amount),'aviso del '||to_char(m.noticed_on,'DD/MM')))
      from public.bank_notice_missing_internal(t) m
  union all
    select 'bank_unread:'||j.id,'bank_unread'$new$)));

revoke all on function public.bank_notice_missing_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_account_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.mail_sender_proven_internal(jsonb, text) from public, anon, authenticated, service_role;
revoke all on function public.mail_notices_without_proof_v1(integer) from public, anon, authenticated;
revoke all on function public.mail_sender_proof_v1(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.mail_notices_without_proof_v1(integer) to service_role;
grant execute on function public.mail_sender_proof_v1(uuid, jsonb) to service_role;
revoke all on function public.bank_notice_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_queue_internal() from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_look_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_already_noted_internal(uuid, uuid, numeric) from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_note_internal(uuid, uuid, uuid, numeric, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.bank_notice_work_internal() from public, anon, authenticated, service_role;
revoke all on function public.sales_payment_note_internal(uuid, uuid, uuid, uuid, text, numeric, timestamptz, text, text, text)
  from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';
commit;
