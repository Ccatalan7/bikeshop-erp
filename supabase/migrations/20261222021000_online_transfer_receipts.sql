-- Un correo no es un pago. El despacho ya existente de Correo lee comprobantes
-- y el núcleo de Conciliación acepta la asociación o revierte el pago entero.
begin;
set local lock_timeout = '5s';

-- El mismo comando contable para la persona y para el servidor. Como en
-- 20261220130000: se extrae el cuerpo vigente una sola vez. El envoltorio
-- público conserva permisos, argumentos, candado, validaciones y llave.
-- No se configura un JWT ajeno ni se inventa una persona para el servidor.
do $extract$
declare b text;
begin
  if to_regprocedure('public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)') is null then
    select prosrc into strict b from pg_proc
     where oid = 'public.confirm_online_order_payment(uuid,text,timestamptz)'::regprocedure;
    if position('v_tenant_id uuid := public.user_tenant_id();' in b) = 0
       or position('Confirmación manual de pago' in b) = 0
       or position('manual_payment_id = v_payment_id' in b) = 0 then
      raise exception 'Revisar confirm_online_order_payment antes de extraer el núcleo';
    end if;
    b := replace(b, 'public.user_tenant_id()', 'p_tenant_id');
    b := replace(b, '''Confirmación manual de pago - Pedido online #''',
      $note$case when p_receipt is null then 'Confirmación manual de pago - Pedido online #'
        else 'Comprobante y cartola - Pedido online #' end$note$);
    b := replace(b, '''online_sale_manual_payment''',
      $source$case when p_receipt is null then 'online_sale_manual_payment' else 'online_sale_transfer_receipt' end$source$);
    execute $body$create function public.online_transfer_payment_internal(
      p_tenant_id uuid, p_order_id uuid, p_payment_reference text, p_payment_date timestamptz,
      p_receipt uuid) returns uuid language plpgsql security invoker
      set search_path = pg_catalog, public, pg_temp as $body$ || quote_literal(b);
  end if;
end $extract$;
revoke all on function public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)
  from public, anon, authenticated, service_role;

create or replace function public.confirm_online_order_payment(
  p_order_id uuid, p_payment_reference text default null,
  p_payment_date timestamptz default now()
) returns uuid language sql security definer set search_path = pg_catalog, public, pg_temp as $$
  select public.online_transfer_payment_internal(public.user_tenant_id(), p_order_id,
     p_payment_reference, p_payment_date, null)
$$;

-- Se guarda el vínculo y el resultado. El original y su adjunto siguen en
-- Correo. Un reenvío o una segunda importación no reutilizan el movimiento.
create table if not exists public.online_transfer_receipts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants on delete cascade,
  message_id uuid not null,
  order_id uuid,
  received_at timestamptz not null,
  mode text not null check (mode in ('shadow','live')),
  state text not null default 'queued' check (state in ('queued','review','shadow_match','paid','closed')),
  reason text,
  observation jsonb,
  message_stamp text,
  bank_row_id uuid,
  payment_id uuid,
  due boolean not null default true,
  waiting_bank boolean not null default false,
  lease uuid,
  lease_until timestamptz,
  checked_at timestamptz,
  unique(tenant_id,message_id),
  foreign key (tenant_id,order_id) references public.online_orders(tenant_id,id),
  foreign key (tenant_id,payment_id) references public.sales_payments(tenant_id,id),
  check (state <> 'paid' or
    (mode='live' and order_id is not null and bank_row_id is not null and payment_id is not null))
);
create unique index if not exists online_transfer_one_payment_per_row
  on public.online_transfer_receipts(tenant_id,bank_row_id) where state='paid';
create unique index if not exists online_transfer_one_payment_per_order
  on public.online_transfer_receipts(tenant_id,order_id) where state='paid';
create index if not exists online_transfer_due
  on public.online_transfer_receipts(received_at) where due;
create index if not exists online_transfer_waiting
  on public.online_transfer_receipts(tenant_id) where waiting_bank;
create index if not exists online_transfer_review
  on public.online_transfer_receipts(tenant_id,order_id,received_at) where state='review';
alter table public.online_transfer_receipts enable row level security;
revoke all on public.online_transfer_receipts from public, anon, authenticated, service_role;

create or replace function public.online_transfer_reviews_internal(t uuid)
returns table(order_id uuid,received_at timestamptz,message_id uuid)
language sql stable security invoker set search_path=pg_catalog,public as $$
  select distinct on (r.order_id) r.order_id, r.received_at, r.message_id
    from public.online_transfer_receipts r
    join public.mail_messages m on m.tenant_id=t and m.id=r.message_id
    join public.mail_mailboxes b on b.tenant_id=t and b.id=m.mailbox_id and b.is_active
   where r.tenant_id=t and r.mode='live' and r.state='review'
     and r.order_id is not null and m.done_at is null
     and public.online_transfer_mode_internal(t)='live'
   order by r.order_id, r.received_at, r.id
$$;
revoke all on function public.online_transfer_reviews_internal(uuid)
  from public, anon, authenticated, service_role;

create or replace function public.online_transfer_recipients_internal(m public.mail_messages)
returns text[] language sql immutable security invoker set search_path=pg_catalog,public as $$
  select coalesce(array_agg(lower(btrim(x))),'{}')
    from unnest(coalesce(m.to_addresses,'{}')||coalesce(m.cc_addresses,'{}')) x
$$;
revoke all on function public.online_transfer_recipients_internal(public.mail_messages)
  from public, anon, authenticated, service_role;

-- La clasificación de Correo ya reconoce WEB-AA-NNNNN. No se deduce un pedido
-- sólo del monto ni de la dirección de quien escribe: hace falta el código, o
-- el aviso de un banco con el monto y el nombre de un único pedido pendiente.
create or replace function public.online_transfer_receipt_queue_internal()
returns trigger language plpgsql security definer set search_path=pg_catalog,public as $$
declare
  t uuid := new.tenant_id;
  current_mode text;
  candidate uuid;
  numbers text[];
begin
  if new.direction<>'in' or new.is_bulk or new.archived_at is not null
     or new.kind in ('statement','security','noise','promo','own')
     or new.done_at is not null or new.received_at < now()-interval '30 days'
     or not (new.subject ~* 'comprobante|transferencia'
             or (new.kind='transfer' and new.sender_party_type='bank')
             or (new.facts ? 'web_orders' and (new.has_attachments
                or coalesce(new.body_text,'') ~* 'comprobante|transferencia'))
             or (new.has_attachments and exists (
               select from public.online_orders o where o.tenant_id=t and o.payment_status='pending'
                 and lower(btrim(o.customer_email))=lower(btrim(new.from_address))
                 and public.online_transfer_applies_internal(o)))) then return null; end if;
  current_mode := public.online_transfer_mode_internal(t);
  if current_mode not in ('live','shadow') then return null; end if;

  select array_agg(distinct upper(x[1])) into numbers from regexp_matches(
    new.subject||E'\n'||coalesce(new.body_text,''),'\m(WEB-\d{2}-\d{5})\M','gi') x;
  if cardinality(numbers)=1 then
    select o.id into candidate from public.online_orders o
      where o.tenant_id=t and o.order_number=numbers[1] and not coalesce(o.is_test,false)
        and o.payment_method in ('transfer','bank_transfer','transferencia');
  elsif new.kind='transfer' and new.sender_party_type='bank' then
    -- Quien transfiere suele poner el correo del taller y el aviso lo manda su
    -- banco, sin código WEB. Correo ya leyó monto y nombre: con un único
    -- pedido pendiente que calce en ambos se revisa ahí; si no, sigue en Correo.
    if numbers is not null then return null; end if;
    select case when count(*)=1 then (array_agg(o.id))[1] end into candidate
      from public.online_orders o
     where o.tenant_id=t and o.payment_status='pending' and o.created_at<=new.received_at
       and o.total=(new.facts->>'amount')::numeric
       and public.mail_names_match_internal(new.facts->>'payer',o.customer_name)
       and public.online_transfer_applies_internal(o);
    if candidate is null then return null; end if;
  end if;
  -- La casilla de Pagos puede ser un alias: vale la casilla o la dirección a
  -- la que escribieron. Si cambió, un comprobante enviado a la que recibió el
  -- cliente también se revisa, pero jamás se procesa en forma automática. El
  -- aviso del banco llega a la casilla que haya puesto quien transfirió.
  if not exists (
    select from public.mail_mailboxes b
     where b.tenant_id=t and b.id=new.mailbox_id and b.is_active and (
       (new.kind='transfer' and new.sender_party_type='bank')
       or exists (select from public.website_settings s where s.tenant_id=t
         and s.key='payment_transfer_contact_email'
         and lower(btrim(s.value)) = any(public.online_transfer_recipients_internal(new)||b.address))
       or exists (select from public.transactional_email_outbox e where e.tenant_id=t
         and e.order_id=candidate and e.message_kind='transfer_stock_confirmed'
         and e.render_payload#>>'{transfer,contactEmail}'
           = any(public.online_transfer_recipients_internal(new)||b.address)))) then return null; end if;
  insert into public.online_transfer_receipts(tenant_id,message_id,order_id,received_at,mode)
    values(t,new.id,candidate,new.received_at,current_mode)
    on conflict(tenant_id,message_id) do nothing;
  return null;
exception when others then
  raise warning 'online_transfer_receipt_queue: %',sqlstate;
  return null;
end $$;

-- Importar como persona o por el piloto despierta los mismos comprobantes.
-- El importador y el cotejo toman el mismo candado por taller.
create or replace function public.online_transfer_receipt_bank_internal()
returns trigger language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  update public.online_transfer_receipts r set due=true
   where r.tenant_id=new.tenant_id and r.waiting_bank and not r.due
     and r.mode=public.online_transfer_mode_internal(new.tenant_id);
  return null;
exception when others then
  raise warning 'online_transfer_receipt_bank: %',sqlstate;
  return null;
end $$;

-- La autorización viajó con una cuenta y una casilla concretas. Se admite
-- que cambie la redacción del editor entre la confirmación y el abono.
create or replace function public.online_transfer_destination_internal(t uuid, oid uuid, m public.mail_messages)
returns boolean language sql stable security invoker set search_path=pg_catalog,public as $$
  select exists (
    select from public.transactional_email_outbox e join public.mail_mailboxes box
      on box.id=m.mailbox_id and box.tenant_id=t and box.is_active
        and ((m.kind='transfer' and m.sender_party_type='bank')
          or e.render_payload#>>'{transfer,contactEmail}'
            = any(public.online_transfer_recipients_internal(m)||box.address))
     where e.tenant_id=t and e.order_id=oid and e.message_kind='transfer_stock_confirmed'
       and e.delivery_mode='send'
       and (e.render_payload->'transfer') @>
         ((public.online_transfer_copy_internal(t,'transfer_stock_confirmed')->'transfer')
           - 'body' - 'instructions'))
$$;

-- Un boleto por correo, fuera del tiempo del guardado y con vencimiento.
-- El cliente no elige ni taller, ni pedido, ni movimiento. Ni siquiera el
-- trabajador recibe el monto esperado o los datos de la cuenta.
create or replace function public.claim_online_transfer_receipt_v1()
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare
  r public.online_transfer_receipts;
  m public.mail_messages;
  allowed boolean;
begin
  select x.* into r from public.online_transfer_receipts x
   where x.due and (x.lease_until is null or x.lease_until<clock_timestamp())
     and public.online_transfer_mode_internal(x.tenant_id)=x.mode
   order by x.received_at,x.id limit 1 for update skip locked;
  if not found then return null; end if;

  select msg.* into m from public.mail_messages msg
    join public.mail_mailboxes b on b.id=msg.mailbox_id and b.tenant_id=r.tenant_id and b.is_active
   where msg.tenant_id=r.tenant_id and msg.id=r.message_id
     and msg.direction='in' and msg.done_at is null and msg.archived_at is null;
  allowed := found and exists (
    select from public.online_orders o where o.tenant_id=r.tenant_id and o.id=r.order_id
      and o.payment_status='pending' and o.status='confirmed' and not coalesce(o.is_test,false)
      and o.created_at<=m.received_at
      and public.online_transfer_applies_internal(o)
      and (r.mode='shadow' or public.online_transfer_destination_internal(r.tenant_id,o.id,m))
      and lower(btrim(o.customer_email))=lower(btrim(m.from_address)) and btrim(m.from_address)<>'');
  update public.online_transfer_receipts set lease=gen_random_uuid(),
    lease_until=clock_timestamp()+interval '2 minutes',
    message_stamp=case when r.waiting_bank then r.message_stamp else
      public.bank_digest_internal(jsonb_build_array(m.mailbox_id,m.subject,m.body_text,m.attachments,m.from_address)) end
    where tenant_id=r.tenant_id and id=r.id returning * into r;
  return jsonb_build_object('lease',r.lease,'tenant_id',r.tenant_id,'message_id',r.message_id,
    'mode',r.mode,'recheck',r.waiting_bank,'eligible',allowed) ||
    case when allowed and not r.waiting_bank then
      jsonb_build_object('subject',m.subject,'body_text',coalesce(m.body_text,''),'attachments',m.attachments)
      else '{}'::jsonb end;
end $$;

-- Una asociación directa con el mismo escritor que valida las decisiones
-- automáticas del banco. Sólo esta fila, ninguna sugerencia de la pantalla.
create or replace function public.online_transfer_associate_internal(
  receipt public.online_transfer_receipts, o public.online_orders,
  movement public.bank_statement_rows, imported public.bank_statement_imports
) returns uuid language plpgsql security invoker set search_path=pg_catalog,public as $$
declare
  t uuid := o.tenant_id;
  paid uuid;
  look_id uuid := gen_random_uuid();
  x jsonb;
  paid_at timestamptz;
begin
  -- Nunca fechar mañana al pagar hoy en la mañana.
  paid_at := least(receipt.received_at,
    (movement.booking_date + time '12:00') at time zone public.workshop_time_zone_internal(t));
  paid := public.online_transfer_payment_internal(t, o.id,
    coalesce(nullif(btrim(movement.document_number),''), o.order_number),
    paid_at, receipt.id);
  x := jsonb_build_object(
    'row_id',movement.id,'action','associate_existing','kind','operation','look_id',look_id,
    'evidence',o.order_number||' · comprobante y abono de la misma fecha y monto',
    'allocations',jsonb_build_array(jsonb_build_object(
      'row_id',movement.id,'target_kind','sales_payment','target_id',paid,
      'bank_amount',o.total,'target_amount',o.total,'match_kind','direct',
      'confidence','high','provider','none','instrument','unknown')));
  insert into public.bank_autopilot_looks(id,tenant_id,account_id,reason,mode,
    facts_hash,engine_version,accepted,result,closed)
    values(look_id,t,imported.erp_account_id,'online_transfer','on',
      public.bank_digest_internal(x),'online_transfer_v1',true,
      jsonb_build_object('message_id',receipt.message_id,'order_id',o.id,'action',x),1);
  perform private.apply_bank_reconciliation_actions_without_terminal_settlements(
    t,null,imported.id,imported.revision,'online-transfer:'||receipt.id,
    public.bank_actions_internal(t,imported.id,jsonb_build_object(movement.id::text,x)));
  if not exists (select from public.bank_reconciliation_allocations a
    where a.tenant_id=t and a.row_id=movement.id and a.target_kind='sales_payment'
      and a.target_id=paid and a.automatic and a.bank_amount=o.total and a.target_amount=o.total)
    then raise exception 'online_transfer_allocation_missing'; end if;
  delete from public.bank_questions q where q.tenant_id=t and q.row_id=movement.id;
  return paid;
end $$;

-- El diagnóstico conserva el motivo aunque falle el núcleo contable. Nada
-- del mensaje del proveedor o de una excepción se persiste en la bitácora.
create or replace function public.finish_online_transfer_receipt_v1(p_lease uuid,p_observation jsonb)
returns text language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  t uuid;
  r public.online_transfer_receipts;
  m public.mail_messages;
  o public.online_orders;
  i public.bank_statement_imports;
  b public.bank_statement_rows;
  proof jsonb;
  d date;
  confirmed timestamptz;
  ending text;
  account uuid;
  matches uuid[];
  codes text[];
  ref text;
  verified boolean;
  bank boolean;
  -- El banco anota muchas transferencias el día hábil siguiente: dos de cada
  -- tres pagos reales quedaron 1 a 4 días después (examen del 2026-12-21).
  -- Con monto único en esa ventana y el nombre, ninguno fue de otra venta;
  -- sólo con el monto, uno de cada cien sí.
  days constant integer := 4;
begin
  select tenant_id into t from public.online_transfer_receipts
    where due and lease=p_lease and lease_until>clock_timestamp();
  if not found then return 'expired'; end if;
  perform public.bank_lock_internal(t);
  select * into r from public.online_transfer_receipts
    where tenant_id=t and due and lease=p_lease and lease_until>clock_timestamp() for update;
  if not found then return 'expired'; end if;
  -- Un boleto de sombra nunca se puede cobrar en vivo.
  perform 1 from public.online_transfer_settings where tenant_id=t for share;
  if public.online_transfer_mode_internal(t) is distinct from r.mode then return 'disabled'; end if;
  proof := case when r.waiting_bank then r.observation else p_observation end;
  r.waiting_bank := false;
  r.state := 'review';
  <<check_receipt>>
  begin
    r.reason := 'Correo o casilla sin vigencia';
    select msg.* into m from public.mail_messages msg
      join public.mail_mailboxes box on box.id=msg.mailbox_id and box.tenant_id=t and box.is_active
     where msg.id=r.message_id and msg.tenant_id=t and msg.direction='in'
       and msg.done_at is null and msg.archived_at is null and not msg.is_bulk
       and msg.kind not in ('statement','security','noise','promo','own')
       and msg.received_at=r.received_at
     for share of msg,box;
    if not found then r.state:='closed'; exit check_receipt; end if;
    bank := m.kind='transfer' and m.sender_party_type is not distinct from 'bank';
    r.reason := 'El correo cambió desde su lectura';
    if public.bank_digest_internal(jsonb_build_array(m.mailbox_id,m.subject,m.body_text,m.attachments,m.from_address))
       is distinct from r.message_stamp then exit check_receipt; end if;
    r.reason := 'No hay un único pedido en el comprobante';
    select array_agg(distinct upper(x[1])) into codes from regexp_matches(
      m.subject||E'\n'||coalesce(m.body_text,''),'\m(WEB-\d{2}-\d{5})\M','gi') x;
    select * into o from public.online_orders where tenant_id=t and id=r.order_id for update;
    if not found or not public.online_transfer_applies_internal(o)
       or not (codes is not distinct from array[o.order_number::text] or (bank and codes is null))
       then exit check_receipt; end if;
    if o.payment_status='paid' then
      r.state := 'closed'; r.reason := 'Pago registrado anteriormente'; exit check_receipt;
    end if;
    r.reason := 'El pedido requiere revisión antes de registrar un pago';
    select case when r.mode='live' then confirmed_at else coalesce(confirmed_at,shadow_at) end
      into confirmed from public.online_transfer_stock where tenant_id=t and order_id=o.id for share;
    if confirmed is null or confirmed>m.received_at or o.created_at>m.received_at
       or m.received_at>clock_timestamp()
       or o.payment_status is distinct from 'pending' or o.status is distinct from 'confirmed'
       or o.sales_invoice_id is null or o.manual_payment_id is not null
       or public.online_transfer_missing_internal(o) is distinct from '[]'::jsonb
       then exit check_receipt; end if;
    r.reason := 'La cuenta o la casilla cambió desde la autorización';
    perform 1 from public.website_settings s where s.tenant_id=t
      and starts_with(s.key,'payment_transfer_') for share;
    if r.mode='live' and not public.online_transfer_destination_internal(t,o.id,m)
       then exit check_receipt; end if;
    if bank then
      -- El aviso ya es la lectura: monto y nombre salen de Correo y el día es
      -- el de llegada. No se le pide a Claude ni al remitente nada más.
      r.reason := 'El aviso del banco no corresponde al pedido';
      if o.total is distinct from (m.facts->>'amount')::numeric
         or not public.mail_names_match_internal(m.facts->>'payer',o.customer_name)
         then exit check_receipt; end if;
      d := public.tenant_business_date(t,m.received_at);
      r.observation := jsonb_build_object('completed',true,'amount',o.total,'day',d,
        'reference',null,'order_number',o.order_number,'source','bank_notice');
    else
    r.reason := 'El remitente no corresponde al pedido';
    if nullif(lower(btrim(o.customer_email)),'') is null or
       lower(btrim(o.customer_email)) is distinct from lower(btrim(m.from_address))
       then exit check_receipt; end if;
    r.reason := 'El comprobante está incompleto o no coincide con el pedido';
    if (proof->'completed') is distinct from 'true'::jsonb
       or (proof->>'order_number') is distinct from o.order_number
       or (proof->'amount') is distinct from to_jsonb(o.total)
       or o.total<=0 or o.total<>trunc(o.total)
       or coalesce(proof->>'day','') !~ '^\d{4}-\d\d-\d\d$'
       then exit check_receipt; end if;
    d := (proof->>'day')::date;
    r.reason := 'La fecha de la transferencia no corresponde al pedido';
    if d<public.tenant_business_date(t,confirmed) or d>public.tenant_business_date(t,m.received_at)
       then exit check_receipt; end if;
    ref := upper(btrim(proof->>'reference'));
    if ref !~ '^[A-Z0-9-]{5,40}$' or ref ~ '^0+$' then ref:=null; end if;
    -- Sólo la lectura acotada queda disponible para otra cartola.
    r.observation := jsonb_build_object('completed',true,'amount',o.total,'day',d,
      'reference',ref,'order_number',o.order_number);
    end if;

    r.reason := 'Cuenta de destino sin identificar';
    select right(regexp_replace(s.value,'[^0-9]','','g'),4) into ending
      from public.website_settings s where s.tenant_id=t and s.key='payment_transfer_account_number'
      for share;
    select case when count(distinct pm.account_id)=1 then (array_agg(pm.account_id))[1] end
      into account from public.payment_methods pm
     where pm.tenant_id=t and lower(pm.code) in ('transfer','bank_transfer','transferencia')
       and pm.is_active and pm.usage_scope in ('inbound','both');
    if account is null or ending is null or length(ending)<>4 then exit check_receipt; end if;

    -- Contar antes de filtrar resueltos, advertencias y duplicados. Dos
    -- abonos iguales en la ventana hacen que el cruce sea ambiguo.
    select array_agg(x.id) into matches
      from public.bank_statement_rows x join public.bank_statement_imports stmt
        on stmt.tenant_id=t and stmt.id=x.import_id and stmt.erp_account_id=account
     where x.tenant_id=t and x.booking_date between d and d+days
       and x.direction='credit' and x.amount=o.total;
    if matches is null then
      r.reason := 'Falta el abono en la cartola'; r.waiting_bank := true; exit check_receipt;
    end if;
    r.reason := 'Hay más de un abono del mismo monto en esos días';
    if cardinality(matches)<>1 then exit check_receipt; end if;
    select * into strict b from public.bank_statement_rows where tenant_id=t and id=matches[1];
    select * into strict i from public.bank_statement_imports where tenant_id=t and id=b.import_id for update;
    r.reason := 'El movimiento está observado, conciliado o reservado para revisión';
    if coalesce(b.operation_date,d) not between d and d+days or cardinality(b.warning_codes)>0
       or i.status not in ('review','partially_reconciled')
       or (i.source_metadata->>'account_ending') is distinct from ending
       or public.bank_busy_internal(t,account) or public.bank_held_internal(t,account,b)
       or exists (select from public.bank_statement_row_repeat_internal(t,b.id) where is_settled or is_repeat)
       or exists (select from public.bank_reconciliation_row_decisions
                  where tenant_id=t and row_id=b.id and disposition<>'pending')
       or exists (select from public.bank_reconciliation_allocations where tenant_id=t and row_id=b.id)
       or exists (select from public.online_transfer_receipts where tenant_id=t and state='paid' and bank_row_id=b.id)
       then exit check_receipt; end if;

    -- Debe haber una clave independiente en el banco: el código del pedido o el
    -- nombre de quien compró, dos palabras o más. Las cartolas que manda el
    -- banco por correo no traen número de operación en las transferencias
    -- (0 de 58 de octubre a diciembre de 2026); si lo traen, tiene que calzar.
    r.reason := 'La cartola no nombra al cliente ni al pedido';
    select array_agg(distinct upper(x[1])) into codes from regexp_matches(
      b.description,'\m(WEB-\d{2}-\d{5})\M','gi') x;
    verified := case when codes is not null then codes=array[o.order_number::text]
      else cardinality(array(
          select unnest(public.mail_name_tokens_internal(o.customer_name))
          intersect select unnest(public.mail_name_tokens_internal(b.description))
        ))>=2 end;
    if verified is not true or (ref is not null and nullif(btrim(b.document_number),'') is not null
       and upper(btrim(b.document_number))<>ref) then exit check_receipt; end if;
    r.reason := 'La referencia ya está registrada o el pago podría corresponder a otra venta';
    if codes is null and exists (
        select from public.online_orders other_order
         where other_order.tenant_id=t and other_order.id<>o.id and other_order.total=o.total
           and other_order.payment_status='pending' and other_order.created_at<=m.received_at
           and public.online_transfer_applies_internal(other_order)
           and public.mail_names_match_internal(other_order.customer_name,o.customer_name))
       then exit check_receipt; end if;
    if exists (select from public.sales_payments sp join public.payment_methods pm
          on pm.tenant_id=t and pm.id=sp.payment_method_id and pm.account_id=account
        where sp.tenant_id=t and sp.deleted_at is null and sp.amount=o.total
          and (upper(btrim(sp.reference))=ref
            or public.accounting_day_internal(t,sp.date) between d-1 and d+days)
          -- Uno que ya tiene su propio abono en la cartola no compite por éste.
          and not exists (select from public.bank_reconciliation_allocations a
            where a.tenant_id=t and a.target_kind='sales_payment' and a.target_id=sp.id
              and a.row_id<>b.id))
       then exit check_receipt; end if;
    r.bank_row_id := b.id;
    if r.mode='shadow' then
      r.state := 'shadow_match'; r.reason := 'Cotejo completo en sombra'; exit check_receipt;
    end if;
    r.reason := 'La conciliación automática del banco está desactivada';
    perform 1 from public.company_settings where tenant_id=t and key='bank_autopilot_mode' for share;
    perform 1 from public.bank_autopilot_runtime where singleton for share;
    if public.bank_mode_internal(t)<>'on' or public.online_transfer_mode_internal(t)<>'live'
       then exit check_receipt; end if;
    r.payment_id := public.online_transfer_associate_internal(r,o,b,i);
    r.state := 'paid'; r.reason := 'Comprobante y abono conciliados';
  exception when others then
    r.state := 'review'; r.payment_id := null; r.waiting_bank := false;
    r.reason := 'No se pudo validar el pago ('||sqlstate||')';
  end check_receipt;
  update public.online_transfer_receipts set state=r.state, reason=r.reason, observation=r.observation,
    payment_id=r.payment_id, bank_row_id=r.bank_row_id, waiting_bank=r.waiting_bank,
    checked_at=clock_timestamp(), due=false, lease=null, lease_until=null
    where tenant_id=t and id=r.id;
  if r.mode='live' and r.state in ('review','paid') then
    -- También lo que llegó sin número sigue visible en «Para hoy» del correo.
    update public.mail_messages set kind='transfer', kind_source='rule'
      where tenant_id=t and id=r.message_id and kind_source='rule'
        and kind in ('other','web_order','customer');
    perform public.mail_state_mark_stale_internal(t,array[r.message_id],null);
  end if;
  return r.state;
end $$;

-- No dar por visto este correo por el pago de otra venta del mismo cliente.
-- Sigue mandando el botón humano «Ya lo revisé». Se conserva íntegro el
-- cálculo de Correo para cualquier mensaje ajeno al flujo.
do $mail$
declare
  src text := pg_get_functiondef('public.mail_message_state_parts_internal(uuid)'::regprocedure);
  anchor text := 'if not public.mail_can_ask_internal(m.kind, m.direction) then';
begin
  if position('online_transfer_receipts' in src)=0 then
    if position(anchor in src)=0 then raise exception 'Revisar mail_message_state_parts_internal'; end if;
    execute replace(src,anchor,$new$if m.direction='in' and m.kind='transfer' and exists (
      select from public.online_transfer_receipts rc where rc.tenant_id=m.tenant_id
        and rc.message_id=m.id and rc.mode='live' and rc.state in ('review','paid')
        and public.online_transfer_mode_internal(m.tenant_id)='live') then
    v_actionable := true;
    v_action := 'review';
    select coalesce(rc.state='paid' or o.payment_status='paid',false),
           case when rc.state='paid' then rc.checked_at else o.paid_at end,
           case when rc.state='paid' then 'Pago conciliado con el pedido web'
                when o.payment_status='paid' then 'Ya pagado: '||o.order_number end
      into v_done,v_at,v_text from public.online_transfer_receipts rc
      left join public.online_orders o on o.tenant_id=rc.tenant_id and o.id=rc.order_id
     where rc.tenant_id=m.tenant_id and rc.message_id=m.id;
    if not v_done then v_at := null; end if;
  elsif not public.mail_can_ask_internal(m.kind, m.direction) then$new$);
  end if;
end $mail$;

revoke all on function public.online_transfer_receipt_queue_internal(),
  public.online_transfer_receipt_bank_internal(),
  public.online_transfer_destination_internal(uuid,uuid,public.mail_messages),
  public.online_transfer_associate_internal(public.online_transfer_receipts,public.online_orders,
    public.bank_statement_rows,public.bank_statement_imports),
  public.claim_online_transfer_receipt_v1(),
  public.finish_online_transfer_receipt_v1(uuid,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function public.claim_online_transfer_receipt_v1(),
  public.finish_online_transfer_receipt_v1(uuid,jsonb) to service_role;

-- La evidencia pertenece a la venta y no se restaura al recuperar una pega.
do $policy$
declare
  src text:=pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text:=$list$'online_order_correction_events', 'online_order_corrections', 'online_order_events',$list$;
begin
  if position('online_transfer_receipts' in src)=0 then
    if position(anchor in src)=0 then raise exception 'Revisar workshop_backup_policy_internal'; end if;
    execute replace(src,anchor,anchor||' ''online_transfer_receipts'',');
  end if;
end $policy$;

-- La inserción y los cambios de texto pasan por mail_classify_message_internal.
drop trigger if exists online_transfer_receipt_queue on public.mail_messages;
create trigger online_transfer_receipt_queue after update of classified_at on public.mail_messages
  for each row when (new.direction='in') execute function public.online_transfer_receipt_queue_internal();
-- Al pagar el pedido, su comprobante deja de estar por revisar en Correo. El
-- estado de Correo se guarda; sin esto quedaría pendiente hasta su repaso.
create or replace function public.online_transfer_receipt_paid_internal()
returns trigger language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  perform public.mail_state_mark_stale_internal(new.tenant_id,
    array(select r.message_id from public.online_transfer_receipts r
           where r.tenant_id=new.tenant_id and r.order_id=new.id and r.mode='live'),null);
  return null;
exception when others then
  raise warning 'online_transfer_receipt_paid: %',sqlstate;
  return null;
end $$;
revoke all on function public.online_transfer_receipt_paid_internal()
  from public, anon, authenticated, service_role;
drop trigger if exists online_transfer_receipt_paid on public.online_orders;
create trigger online_transfer_receipt_paid after update of payment_status on public.online_orders
  for each row when (old.payment_status is distinct from new.payment_status)
  execute function public.online_transfer_receipt_paid_internal();
drop trigger if exists online_transfer_receipt_bank on public.bank_statement_imports;
create trigger online_transfer_receipt_bank after insert on public.bank_statement_imports
  for each row execute function public.online_transfer_receipt_bank_internal();
drop trigger if exists table_changes_broadcast_update on public.online_transfer_receipts;
create trigger table_changes_broadcast_update after update on public.online_transfer_receipts
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes();
commit;
