-- Llegó una transferencia: el teléfono pregunta, y con un toque queda anotada (R-353).
--
-- El dueño, 2026-12-30: «que llegue la notificación y que tenga un botón rápido para confirmarla o revisarla; si se confirma, ahí el
-- asistente registra el pago». Corrige la 20261231390000: ella anotaba sola lo que tenía una sola respuesta. Ahora decide una persona,
-- y por eso se puede preguntar por más: también por un borrador, que es cobrarlo como en el mesón.
--
-- 1. UN AVISO POR TRANSFERENCIA. Suena una vez. Si después aparece su venta, el mismo cambia a «Confirmar»; cuando alguien contesta, o
--    lo anotan en el mesón, a los demás se les cambia. Lo que ya estaba anotado no suena.
--
-- 2. «CONFIRMAR» SÓLO CON UNA RESPUESTA: quien paga tiene una venta abierta por ese monto exacto. Lo demás —varias ventas, otro monto,
--    otro nombre, un pedido web, nadie— lleva sólo «Revisar».
--
-- 3. EL BOTÓN NO ABRE LA APP. Trae una clave de un uso, de una persona, atada a la venta que se le mostró; aquí queda su huella. Al
--    tocarlo se mira todo otra vez y se anota como esa persona, con sus permisos. Si algo cambió, contesta que hay que revisarla.
--
-- 4. A QUIÉN: al dueño y a quien puede cobrar y está en turno. Gana el primero: la fila del aviso se toma con candado.
--
-- 5. EL AVISO NO ES UN CORREO: es {fuente, quién, cuánto, cuándo, cuenta}. Llega por el correo del banco de quien paga o por la
--    notificación que el banco del taller le manda a un teléfono, y los dos de la misma transferencia son uno. Lo que un teléfono oyó
--    en una cuenta que no se sabe si es del taller le suena sólo a su dueño, salvo que calce con una venta.
--
-- 6. LA FILA SE LLENA AL TERMINAR CADA TRAÍDA DE CORREO, con lo de los últimos cinco días que no esté. Reemplaza al disparador sobre el
--    correo: había dos maneras de entrar, y un aviso que llegó con el interruptor apagado no entraba nunca.
--
-- Interruptor: `company_settings.bank_notice_payment_mode` = off | shadow | ask | on. Sin fila, shadow. Al pasar a `ask` se pregunta
-- también por lo que quedó en shadow en los últimos cinco días.
--
-- Contrato: docs/architecture/bank-reconciliation-contract.md, «A transfer asks the phone».
-- Prueba: supabase/tests/a_transfer_asks_the_phone.sql y, con dos a la vez, manual_checks/probes/two_confirm_the_same_transfer.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231420000_a_transfer_asks_the_phone.sql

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

-- 1. El interruptor y la fila -------------------------------------------------------------------------------------------------------
create or replace function public.bank_notice_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select case when setting.value in ('off', 'ask', 'on') then setting.value else 'shadow' end
    from (select (select lower(btrim(s.value)) from public.company_settings s
                   where s.tenant_id = p_tenant_id and s.key = 'bank_notice_payment_mode') as value) setting
$$;

alter table public.bank_notice_payments
  alter column message_id drop not null,
  -- Lo que oyó un teléfono: {payer, amount, account, stop, title, text, by}. `phone_ref` es la notificación, para no repetirla.
  add column phone_ref text,
  add column heard jsonb,
  -- Lo que muestra el aviso ahora: {show, why, invoice_id, order_id, twin_at, sales, private, sound}. Nulo: no se ha preguntado.
  add column told jsonb,
  add column asked_at timestamptz,
  add column answer text check (answer in ('confirm', 'other_sale', 'not_a_sale')),
  add column answered_by uuid references auth.users(id) on delete set null,
  add column answered_at timestamptz,
  add unique (tenant_id, phone_ref),
  add constraint bank_notice_payments_heard check (message_id is not null or phone_ref is not null and heard is not null),
  drop constraint bank_notice_payments_state_check,
  add constraint bank_notice_payments_state_check check (state in ('waiting', 'shadow', 'asked', 'noted', 'left')),
  add constraint bank_notice_payments_asked check (state <> 'asked' or told is not null);
create index bank_notice_payments_by_payment on public.bank_notice_payments (tenant_id, payment_id) where payment_id is not null;
drop index public.bank_notice_payments_waiting;
create index bank_notice_payments_waiting on public.bank_notice_payments (look_at) where state in ('waiting', 'asked', 'shadow');

comment on table public.bank_notice_payments is
  'Cada transferencia que avisó un banco y qué se hizo: espera, se le preguntó al teléfono, se anotó el pago, se habría anotado (shadow) o queda para una persona, y por qué. El pago deshecho no se vuelve a anotar solo (20261231390000, 20261231420000).';

-- A quién se le avisó.
create table public.bank_notice_people (
  notice_id uuid not null references public.bank_notice_payments(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  told_at timestamptz not null default now(),
  primary key (notice_id, user_id)
);
create index bank_notice_people_user on public.bank_notice_people (user_id);
create index bank_notice_people_tenant on public.bank_notice_people (tenant_id);
comment on table public.bank_notice_people is 'A quién le llegó el aviso de cada transferencia: a ellos se les cambia cuando alguien contesta.';

-- La clave del botón. Va atada a la venta que se mostró: una notificación vieja no anota otra.
create table public.bank_notice_keys (
  key_hash text primary key check (key_hash ~ '^[0-9a-f]{64}$'),
  notice_id uuid not null,
  user_id uuid not null,
  invoice_id uuid not null,
  created_at timestamptz not null default now(),
  foreign key (notice_id, user_id) references public.bank_notice_people (notice_id, user_id) on delete cascade
);
create index bank_notice_keys_notice on public.bank_notice_keys (notice_id, user_id);
comment on table public.bank_notice_keys is 'La clave de «Confirmar» de una persona, para un aviso y una venta. Vive en el teléfono; acá, su huella.';

-- El teléfono que lee las notificaciones del banco. Su clave sólo sirve para dejar avisos.
create table public.bank_notice_phones (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  device_key uuid not null,
  key_hash text not null unique check (key_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  heard_at timestamptz,
  ended_at timestamptz
);
create unique index bank_notice_phones_one_live on public.bank_notice_phones (device_key) where ended_at is null;
create index bank_notice_phones_user on public.bank_notice_phones (user_id);
create index bank_notice_phones_tenant on public.bank_notice_phones (tenant_id) where ended_at is null;
comment on table public.bank_notice_phones is 'Teléfonos que leen la notificación del banco del taller. La clave vive en el teléfono; acá, su huella.';

alter table public.bank_notice_people enable row level security;
alter table public.bank_notice_keys enable row level security;
alter table public.bank_notice_phones enable row level security;
revoke all on table public.bank_notice_people, public.bank_notice_keys, public.bank_notice_phones from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.workshop_backup_policy_internal()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'bank_notice_payments', 'bank_reconciliation_undos'$a$,
    $b$'bank_notice_payments', 'bank_notice_people', 'bank_notice_phones', 'bank_reconciliation_undos'$b$)));

-- 2. Lo que dice un aviso, venga de donde venga --------------------------------------------------------------------------------------
-- Dice que no se hizo, o que falta. Lo que escribió quien paga («Comentario: saldo pendiente») no cuenta.
create function public.bank_notice_not_done_internal(p_text text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select regexp_replace(coalesce(p_text, ''), '\m(comentario|mensaje|glosa|asunto|motivo|descripci[oó]n|detalle)s?\M[ :]*\n?[^\n]*', '', 'gi')
         ~* '(rechazad|fallid|reversad|anulad|programad|agendad|pendiente|en proceso)|no (se )?(pudo|ha podido|fue posible)'
$$;

-- `stop`: por qué no es una transferencia para el taller. `proven`: si se sabe que lo dijo el banco; nulo, todavía no se comprueba.
create function public.bank_notice_of_mail_internal(p_tenant_id uuid, p_message_id uuid, p_at timestamptz default null)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select jsonb_build_object('source', 'mail', 'message_id', mail.id, 'at', mail.received_at, 'payer', said.payer, 'amount', said.amount,
           'bank', (select sender.label from public.mail_senders sender
                     where sender.tenant_id = p_tenant_id and sender.party_type = 'bank' and sender.match_type = 'domain'
                       and split_part(lower(mail.from_address), '@', 2) ~ ('(^|\.)' || replace(sender.match_value, '.', '\.') || '$')
                     order by length(sender.match_value) desc limit 1),
           'proven', public.mail_sender_proven_internal(mail.sender_proof, mail.from_address),
           'handled', coalesce(mail.done_at <= seen.at, false) or mail.archived_by is not null and coalesce(mail.archived_at <= seen.at, false),
           'stop', case
             when coalesce(said.amount, 0) <= 0 then 'incomplete'
             -- Lo que entra a una billetera no entró a la cuenta del taller: tiene su propio camino.
             when mail.from_address ~* '[@.]mercadopago\.' then 'wallet'
             -- Ninguno de los avisos reales dice esto; uno que lo diga no es una transferencia hecha.
             when public.bank_notice_not_done_internal(mail.body_text) then 'not_done'
             else case public.bank_notice_account_internal(p_tenant_id, mail.body_text) when 'other' then 'other_account' when 'unknown' then 'account_unknown' end end)
    from public.mail_messages mail
    join public.mail_mailboxes box on box.id = mail.mailbox_id and box.tenant_id = mail.tenant_id and box.is_active
   cross join lateral (select coalesce(p_at, clock_timestamp()) as at) seen
   cross join lateral (select nullif(btrim(coalesce(mail.facts->>'payer', '')), '') as payer,
                              case when mail.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' then public.clp_round((mail.facts->>'amount')::numeric) end as amount) said
   where mail.tenant_id = p_tenant_id and mail.id = p_message_id and mail.kind = 'transfer' and mail.direction = 'in' and mail.sender_party_type = 'bank'
$$;

-- La notificación del banco del taller. No hemos visto ninguna de verdad: si dice otra cosa, se corrige aquí y no en el teléfono, y lo
-- que no se entiende queda guardado con su texto. Lo que no es plata que ENTRÓ no se guarda.
create function public.bank_notice_heard_internal(p_tenant_id uuid, p_title text, p_text text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  -- Sin lo que escribió quien paga: «Comentario: compra cámara» no es una compra.
  v_said text := btrim(regexp_replace(regexp_replace(concat_ws('. ', nullif(btrim(p_title), ''), nullif(btrim(p_text), '')),
    '\m(comentario|mensaje|glosa|asunto|motivo|descripci[oó]n|detalle)s?\M.*$', '', 'i'), '[\s\u00a0]+', ' ', 'g'));
  v_rest text;
  v_payer text;
  v_amount numeric;
  v_account text;
begin
  if v_said !~* '(transferencia|transfiri|transferid|traspaso)' or v_said !~* '(recib|\m(te|le) (ha |han )?(transf|envi|deposit)|a tu (cuenta|favor)|abono)'
     or v_said ~* '(clave|c[oó]digo|token|coordenada|contrase|compra|giro|enviaste|realizaste|transferiste|hiciste|cargo)' then
    return null;
  end if;
  v_amount := nullif(replace(substring(v_said from '\$ ?([0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)'), '.', ''), '')::numeric;
  -- «Ana Luz Quiroz te transfirió $20.000». Si no, el primer nombre después de «de», «desde», «origen»…, hasta el monto, la cuenta o el banco.
  v_payer := substring(v_said from '(?i)(?:^|[.:!] ?)([[:alpha:]][[:alpha:]'' -]{3,78}) (?:te|le) (?:ha |han )?(?:transf|envi|deposit)');
  v_rest := v_said;
  while cardinality(public.mail_name_tokens_internal(v_payer)) < 2 loop
    v_rest := substring(v_rest from '(?i)\m(?:de|desde|origen|remitente|ordenante|nombre):? (.*)$');
    exit when v_rest is null;
    v_payer := btrim(regexp_replace(substring(v_rest from '^([[:alpha:]][[:alpha:]'' -]*)'),
      '(?i)\s*\m(por|a|en|hacia|desde|con|rut|monto|tu|su|banco|(la )?cuenta|(la )?cta|recibid[oa]|recibiste|el d[ií]a)\M.*$', ''), ' -');
  end loop;
  if cardinality(public.mail_name_tokens_internal(v_payer)) < 2 then v_payer := null; end if;
  v_account := public.bank_notice_account_internal(p_tenant_id, v_said);
  return jsonb_build_object('payer', v_payer, 'amount', public.clp_round(v_amount), 'account', v_account,
    'stop', case when coalesce(v_amount, 0) <= 0 then 'incomplete' when public.bank_notice_not_done_internal(v_said) then 'not_done' when v_account = 'other' then 'other_account' end,
    'title', left(btrim(p_title), 200), 'text', left(btrim(p_text), 600));
end;
$$;

-- El aviso de una fila: lo del correo, y lo que oyó el teléfono si el correo no lo dice.
create function public.bank_notice_said_internal(p_row public.bank_notice_payments)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select case
    when p_row.message_id is null then jsonb_build_object('source', 'phone', 'at', p_row.received_at, 'payer', p_row.heard->>'payer', 'amount', p_row.heard->'amount',
      'proven', true, 'handled', false, 'stop', p_row.heard->>'stop')
    when p_row.phone_ref is null then mail.said
    -- Los dos lo dijeron: con el del banco del taller basta para saber que es cierto.
    else mail.said || jsonb_build_object('payer', coalesce(mail.said->>'payer', p_row.heard->>'payer'), 'proven', true) end
    || jsonb_build_object('notice_id', p_row.id)
    from (select public.bank_notice_of_mail_internal(p_row.tenant_id, p_row.message_id) as said) mail
$$;

-- Las transferencias que se avisaron entre dos horas. `id` es el correo; sin correo, la fila que dejó un teléfono.
create function public.bank_notices_internal(p_tenant_id uuid, p_from timestamptz, p_to timestamptz)
returns table (id uuid, amount numeric, payer text, at timestamptz)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select mail.id, case when mail.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' then public.clp_round((mail.facts->>'amount')::numeric) end, mail.facts->>'payer', mail.received_at
    from public.mail_messages mail
   where mail.tenant_id = p_tenant_id and mail.kind = 'transfer' and mail.direction = 'in' and mail.received_at between p_from and p_to
  union all
  select notice.id, (notice.heard->>'amount')::numeric, notice.heard->>'payer', notice.received_at
    from public.bank_notice_payments notice
   where notice.tenant_id = p_tenant_id and notice.message_id is null and notice.received_at between p_from and p_to
$$;

-- 3. A qué venta corresponde ----------------------------------------------------------------------------------------------------------
-- Las ventas abiertas de quien paga (`named`) o por ese monto (`exact`). Con `p_at`, como estaban en ese momento.
create function public.bank_notice_sales_internal(p_tenant_id uuid, p_payer text, p_amount numeric, p_since timestamptz, p_at timestamptz default null)
returns table (id uuid, customer text, owed numeric, created_at timestamptz, named boolean, sure boolean, exact boolean, payable boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with payer as materialized (
    select public.mail_name_tokens_internal(p_payer) as words
  ), sales as materialized (
    select sale.id, sale.status, sale.created_at, coalesce(customer.name, sale.customer_name) as who,
           public.mail_name_tokens_internal(coalesce(customer.name, sale.customer_name)) as words,
           public.clp_round(sale.balance) + case when p_at is null then 0 else coalesce((
             select sum(later.amount) from public.sales_payments later
              where later.tenant_id = p_tenant_id and later.invoice_id = sale.id and later.deleted_at is null and later.created_at > p_at), 0) end as owed
      from public.sales_invoices sale
      left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
     where sale.tenant_id = p_tenant_id and (p_at is not null or sale.balance > 0)
       and lower(coalesce(sale.status, '')) not in ('cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada')
       and sale.created_at <= coalesce(p_at, clock_timestamp()) and sale.created_at > p_since - interval '180 days'
  )
  select sale.id, sale.who, sale.owed, sale.created_at, seen.named,
         -- «Ana Luz Quiroz» no es «Ana Luz Medel»: dos palabras iguales no bastan si las dos traen otra distinta.
         seen.named and cardinality(sale.words) >= 2 and (sale.words <@ payer.words or payer.words <@ sale.words),
         sale.owed = p_amount,
         -- Pagar un borrador lo confirma y mueve stock, salvo el de un trabajo sin terminar: ahí es un abono.
         not public.sales_invoice_is_unposted(sale.status) or public.sales_payment_is_job_deposit_internal(p_tenant_id, sale.id)
    from sales sale
   cross join payer
   cross join lateral (select public.mail_names_match_internal(p_payer, sale.who) as named) seen
   where sale.owed > 0 and (seen.named or sale.owed = p_amount)
$$;

drop function public.bank_notice_look_internal(uuid, uuid, timestamptz);

-- Sólo mira. Contesta dos cosas del mismo aviso:
--   * lo que haría el servidor solo: `match` con su venta, `waiting` si puede calzar más tarde y `left` si es de una persona;
--   * `ask`, lo que se le pregunta a una persona: `confirm` con su venta, `review` con el porqué, o nulo si no hay nada que preguntar.
-- Con `p_at` contesta lo que se sabía en ese momento: así se examina la regla con los avisos que ya pasaron.
create function public.bank_notice_look_internal(p_tenant_id uuid, p_notice jsonb, p_at timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_now timestamptz := coalesce(p_at, clock_timestamp());
  v_id uuid := coalesce(p_notice->>'message_id', p_notice->>'notice_id')::uuid;
  v_at timestamptz := (p_notice->>'at')::timestamptz;
  v_amount numeric := (p_notice->>'amount')::numeric;
  v_payer text := p_notice->>'payer';
  v_proven boolean := (p_notice->>'proven')::boolean;
  v_noted record;
  v_elsewhere record;
  v_twins record;
  v_order record;
  v_seen record;
  v_reason text;
  v_sale uuid;
  v_ask jsonb;
  v_look jsonb;
begin
  if p_notice is null then
    return jsonb_build_object('state', 'left', 'reason', 'not_a_notice');
  end if;
  if p_notice->>'stop' is not null then
    return jsonb_build_object('state', 'left', 'reason', p_notice->>'stop');
  end if;

  -- Otros avisos iguales de esa persona: pueden ser dos pagos o el mismo dos veces. `before`, los de los tres días anteriores, que es
  -- desde cuándo se buscan los pagos; `unpaid`, los de ésos que no tienen el suyo anotado.
  select count(*) as n, count(*) filter (where twin.earlier) as before, count(*) filter (where twin.earlier and not twin.paid) as unpaid, max(twin.at) filter (where twin.earlier) as last_at
    into v_twins
    from (select other.at, (other.at, other.id) < (v_at, v_id) and other.at >= v_at - interval '3 days' as earlier,
                 exists (select 1 from public.bank_notice_payments known where known.tenant_id = p_tenant_id and coalesce(known.message_id, known.id) = other.id and known.payment_id is not null) as paid
            from public.bank_notices_internal(p_tenant_id, v_at - interval '5 days', least(v_now, v_at + interval '5 days')) other
           where other.id <> v_id and other.amount = v_amount and public.mail_names_match_internal(v_payer, other.payer)) twin;

  -- Ya está anotado, con cualquier medio: también si quien lo anotó se equivocó de medio. El pago que ya es de otro aviso no cuenta.
  select count(*) as n, (array_agg(payment.id order by abs(extract(epoch from payment.created_at - v_at)), payment.id))[1] as id into v_noted
    from public.sales_payments payment
    join public.sales_invoices sale on sale.id = payment.invoice_id and sale.tenant_id = p_tenant_id
    left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
   where payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.amount = v_amount
     and payment.date >= v_at - interval '3 days' and payment.date < v_at + interval '10 days' and payment.created_at <= v_now
     and public.mail_names_match_internal(v_payer, coalesce(customer.name, sale.customer_name))
     and not exists (select 1 from public.bank_notice_payments used where used.tenant_id = p_tenant_id and used.payment_id = payment.id and coalesce(used.message_id, used.id) <> v_id
       and (used.state = 'noted' or used.reason = 'already_noted'));
  if v_noted.n > v_twins.unpaid then
    return jsonb_build_object('state', 'left', 'reason', 'already_noted', 'payment_id', v_noted.id);
  end if;
  -- O se anotó en la venta de otra persona, por la que pagó: una transferencia por ese monto, sin aviso propio, desde que llegó éste.
  -- Una hora antes también: en el mesón se cobra mirando el teléfono y el correo llega después.
  select payment.id into v_elsewhere
    from public.sales_payments payment
    join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = p_tenant_id
     and lower(method.code) in ('transfer', 'bank_transfer', 'transferencia')
    join public.sales_invoices sale on sale.id = payment.invoice_id and sale.tenant_id = p_tenant_id
    left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
   where payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.amount = v_amount
     and payment.created_at >= v_at - interval '1 hour' and payment.created_at < v_at + interval '10 days' and payment.created_at <= v_now
     and not exists (select 1 from public.bank_notice_payments used where used.tenant_id = p_tenant_id and used.payment_id = payment.id and coalesce(used.message_id, used.id) <> v_id
       and (used.state = 'noted' or used.reason = 'already_noted'))
     and not exists (
       select 1 from public.bank_notices_internal(p_tenant_id, payment.created_at - interval '45 days', least(v_now, payment.created_at + interval '1 day')) own
        where own.id <> v_id and own.amount = v_amount and public.mail_names_match_internal(own.payer, coalesce(customer.name, sale.customer_name)))
   order by payment.created_at limit 1;
  if (p_notice->>'handled')::boolean then
    return jsonb_build_object('state', 'left', 'reason', case when v_elsewhere.id is null then 'by_hand' else 'noted_to_other' end);
  end if;

  -- Un pedido web espera la cartola o a una persona (20261222021000).
  select orders.id, orders.payment_status into v_order
    from public.online_transfer_receipts receipt
    join public.online_orders orders on orders.tenant_id = p_tenant_id and orders.id = receipt.order_id
   where receipt.tenant_id = p_tenant_id and receipt.message_id = (p_notice->>'message_id')::uuid limit 1;
  if v_order.payment_status <> 'pending' then
    return jsonb_build_object('state', 'left', 'reason', 'web_order');
  end if;
  if v_order.id is null then
    select orders.id, orders.payment_status into v_order
      from public.online_orders orders
     where orders.tenant_id = p_tenant_id and orders.payment_status = 'pending' and not coalesce(orders.is_test, false) and orders.total = v_amount
       and orders.created_at <= v_now and orders.created_at > v_at - interval '60 days' and public.mail_names_match_internal(v_payer, orders.customer_name)
     order by orders.created_at desc limit 1;
  end if;

  select count(*) filter (where theirs.sure and theirs.payable) as open_sales, count(*) filter (where theirs.exact) as exact_sales, count(*) as sales,
         count(*) filter (where theirs.exact and theirs.sure and not theirs.payable) as drafts,
         (array_agg(theirs.id order by theirs.sure desc, theirs.payable desc, theirs.created_at desc) filter (where theirs.exact))[1] as exact_id,
         (array_agg(theirs.id) filter (where theirs.exact and theirs.sure and theirs.payable))[1] as sale_id,
         (array_agg(theirs.id) filter (where theirs.sure and theirs.payable))[1] as open_id,
         max(theirs.created_at) filter (where theirs.exact and theirs.sure) as sale_at
    into v_seen from public.bank_notice_sales_internal(p_tenant_id, v_payer, v_amount, v_at, p_at) theirs where theirs.named;
  -- La venta de un borrador también se le puede proponer a una persona, si es la única.
  v_sale := coalesce(v_seen.sale_id, case when v_seen.drafts = 1 and v_seen.open_sales = 0 then v_seen.exact_id end);
  if v_order.id is null and v_sale is not null then
    select orders.id, orders.payment_status into v_order from public.online_orders orders where orders.tenant_id = p_tenant_id and orders.sales_invoice_id = v_sale;
  end if;

  v_reason := case
    when v_order.id is not null then 'web_order'
    when v_twins.before > 0 then 'twice'
    when cardinality(public.mail_name_tokens_internal(v_payer)) < 2 then 'no_payer'
    when v_seen.open_sales > 1 or v_seen.exact_sales > 1 then 'several_sales'
    when v_sale is null then case when v_seen.drafts > 0 then 'several_sales' when v_seen.open_sales > 0 then 'other_amount'
      when v_seen.exact_sales > 0 then 'other_name' else 'no_sale' end
    -- La está cobrando alguien en el mesón.
    when v_seen.sale_at > v_now - interval '3 minutes' then 'just_made'
    when public.job_invoice_difference_internal(p_tenant_id, v_sale) is not null then 'totals_differ' end;

  -- Lo que se le pregunta a una persona. Si ese monto ya se anotó en la venta de otra, sólo si calza justo. `wait`: la venta se acaba de
  -- hacer y todavía no suena, pero quien la esté mirando la puede confirmar.
  v_ask := case
    when v_proven is not true or v_elsewhere.id is not null and v_reason is not null and v_reason <> 'just_made' then null
    when v_reason is null then jsonb_build_object('show', 'confirm', 'invoice_id', v_sale)
    when v_reason = 'just_made' then jsonb_build_object('show', 'confirm', 'invoice_id', v_sale, 'wait', true)
    else jsonb_strip_nulls(jsonb_build_object('show', 'review', 'why', v_reason, 'order_id', v_order.id,
      'invoice_id', case v_reason when 'other_amount' then v_seen.open_id when 'other_name' then v_seen.exact_id when 'totals_differ' then v_sale end,
      'twin_at', case when v_reason = 'twice' then v_twins.last_at end,
      'sales', case when v_reason = 'several_sales' then v_seen.sales end)) end;

  -- Lo que haría el servidor solo. Un borrador, no: pagarlo lo confirma y mueve stock.
  v_look := case
    when v_elsewhere.id is not null then jsonb_build_object('state', 'left', 'reason', 'noted_to_other', 'payment_id', v_elsewhere.id)
    when v_reason in ('web_order', 'several_sales', 'no_payer') then jsonb_build_object('state', 'left', 'reason', v_reason)
    when v_twins.n > 0 then jsonb_build_object('state', 'left', 'reason', 'twice')
    when v_seen.sale_id is null then jsonb_build_object('state', 'waiting', 'reason', case when v_sale is not null then 'draft' else v_reason end)
    when v_reason is not null then jsonb_build_object('state', 'waiting', 'reason', v_reason)
    -- Lo último: así se sabe cuántos calzaban y no se pudo comprobar de quién venían.
    when v_proven is null then jsonb_build_object('state', 'waiting', 'reason', 'proof_unread', 'invoice_id', v_sale)
    when not v_proven then jsonb_build_object('state', 'left', 'reason', 'not_proven', 'invoice_id', v_sale)
    else jsonb_build_object('state', 'match', 'invoice_id', v_sale, 'amount', v_amount) end;
  return v_look || jsonb_build_object('ask', v_ask, 'proven', v_proven);
end;
$$;

-- 4. Anotar ---------------------------------------------------------------------------------------------------------------------------
drop function public.bank_notice_note_internal(uuid, uuid, uuid, numeric, timestamptz);

-- Con [p_actor], lo anota esa persona; sin ella, el banco. El IVA es el del medio de pago, como en el formulario de cobro.
create function public.bank_notice_note_internal(p_tenant_id uuid, p_notice_id uuid, p_invoice_id uuid, p_notice jsonb, p_actor uuid default null)
returns uuid
language plpgsql
security invoker
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_methods uuid[];
  v_tax text;
  v_signed text;
  v_undone integer := 0;
  v_customer text;
  v_result jsonb;
begin
  select array_agg(method.id), max(method.default_tax_treatment) into v_methods, v_tax
    from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.is_active and lower(method.code) in ('transfer', 'bank_transfer', 'transferencia')
     and method.usage_scope in ('inbound', 'both');
  if coalesce(cardinality(v_methods), 0) <> 1 then
    raise exception 'bank_notice_no_method' using errcode = 'check_violation';
  end if;
  -- La llave es el aviso: si ese pago se deshizo, sólo una persona lo vuelve a anotar, con otra. El recibo del comando queda siempre.
  if p_actor is not null then
    select count(*) into v_undone from public.sales_payment_command_receipts receipt
     where receipt.tenant_id = p_tenant_id and receipt.idempotency_key like 'bank-notice:' || p_notice_id || '%';
  end if;
  select coalesce(customer.name, sale.customer_name) into v_customer
    from public.sales_invoices sale
    left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
   where sale.tenant_id = p_tenant_id and sale.id = p_invoice_id;

  v_signed := public.change_sign_internal(case when p_actor is null then 'system' else 'person' end, 'bank', p_notice_id::text, p_actor);
  v_result := public.sales_payment_note_internal(p_tenant_id, p_actor, p_invoice_id, v_methods[1],
    'bank-notice:' || p_notice_id || case when v_undone > 0 then ':' || v_undone + 1 else '' end, (p_notice->>'amount')::numeric, (p_notice->>'at')::timestamptz, null,
    'Aviso del banco' || case when p_notice->>'payer' is not null and not public.mail_names_match_internal(p_notice->>'payer', v_customer)
      then ' · transfirió ' || (p_notice->>'payer') else '' end,
    case when v_tax = 'tax_included' then 'tax_included' else 'no_tax' end);
  perform set_config('vinabike.change_actor', v_signed, true);
  if (v_result->>'replayed')::boolean then
    raise exception 'bank_notice_replayed' using errcode = 'check_violation';
  end if;
  return (v_result->'payment'->>'id')::uuid;
end;
$$;

-- 5. A quién se le pregunta -------------------------------------------------------------------------------------------------------------
-- La misma regla de `assert_sales_payment_access_internal`, para quien no es quien llama. Una prueba las compara.
create function public.can_note_sales_payment_internal(p_role text, p_permissions jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select coalesce(p_role in ('admin', 'manager', 'cashier', 'accountant') or p_permissions->'access_pos' = 'true'::jsonb
    or p_permissions->'create_invoices' = 'true'::jsonb or p_permissions->'access_accounting' = 'true'::jsonb, false)
$$;

-- Lo que oyó un teléfono en una cuenta que no se sabe si es del taller puede ser plata de esa persona: es sólo de ella, salvo que calce
-- con una venta o llegue también el correo.
create function public.bank_notice_is_private_internal(p_row public.bank_notice_payments)
returns boolean
language sql
stable
set search_path to 'pg_catalog'
as $$
  select p_row.message_id is null and p_row.heard->>'account' <> 'ours' and p_row.state not in ('noted') and p_row.told->>'show' is distinct from 'confirm'
$$;

-- El dueño y quien puede cobrar y está en turno.
create function public.bank_notice_people_internal(p_row public.bank_notice_payments)
returns setof uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select person.user_id
    from public.user_profiles person
   where person.tenant_id = p_row.tenant_id and person.is_active and public.can_note_sales_payment_internal(person.role, person.permissions)
     and case when public.bank_notice_is_private_internal(p_row) then person.user_id = (p_row.heard->>'by')::uuid
              else person.user_id = public.agent_today_owner_internal(p_row.tenant_id)
                or person.user_id in (select here.user_id from public.shop_people_here_internal(p_row.tenant_id) here) end
$$;

-- Pide el aviso. La función lee qué mostrar con `bank_notice_push_v1`: aquí no viaja ningún dato.
create function public.bank_notice_tell_internal(p_notice_id uuid)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_row public.bank_notice_payments%rowtype;
  v_host text := public.bike_portrait_host_internal();
  v_secret text;
begin
  select * into v_row from public.bank_notice_payments notice where notice.id = p_notice_id;
  if v_row.state = 'asked' then
    insert into public.bank_notice_people (notice_id, user_id, tenant_id)
    select v_row.id, person, v_row.tenant_id from public.bank_notice_people_internal(v_row) person
    on conflict (notice_id, user_id) do nothing;
  end if;
  if not exists (select 1 from public.bank_notice_people told where told.notice_id = v_row.id) then
    return;
  end if;
  select kept.decrypted_secret into v_secret from vault.decrypted_secrets kept
   where kept.name = 'push_notification_webhook_secret' and nullif(kept.decrypted_secret, '') is not null
   order by kept.created_at desc limit 1;
  if v_secret is null or v_host is null then
    return;
  end if;
  perform net.http_post(
    url := v_host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', v_secret),
    body := jsonb_build_object('type', 'BANK_TRANSFER', 'table', 'bank_notice_payments', 'schema', 'public',
      'record', jsonb_build_object('id', v_row.id, 'tenant_id', v_row.tenant_id)),
    timeout_milliseconds := 8000);
exception when others then
  raise warning 'bank_notice_tell: %', sqlstate;
end;
$$;

-- Mira un aviso y pregunta, cambia lo que se preguntó o lo da por terminado. Quien llama ya tiene la fila tomada.
create function public.bank_notice_ask_internal(p_row public.bank_notice_payments)
returns text
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_look jsonb := public.bank_notice_look_internal(p_row.tenant_id, public.bank_notice_said_internal(p_row));
  v_ask jsonb := nullif(v_look->'ask', 'null'::jsonb);
  v_old boolean := p_row.received_at < clock_timestamp() - interval '5 days';
  v_next timestamptz := clock_timestamp() + case when p_row.received_at > clock_timestamp() - interval '3 hours' then interval '0' else interval '15 minutes' end;
  v_shown jsonb := p_row.told - 'sound';
  v_opens boolean;
begin
  if v_ask is not null and not v_ask ? 'wait' and not v_old then
    -- La que la base no quiso anotar sigue para revisar: proponerla otra vez sería dar la misma vuelta.
    if v_shown->>'why' = 'refused' and v_ask->>'show' = 'confirm' and v_ask->>'invoice_id' = v_shown->>'invoice_id' then
      v_ask := v_shown - 'private';
    end if;
    p_row.told := v_ask;
    if public.bank_notice_is_private_internal(p_row) then v_ask := v_ask || '{"private": true}'; end if;
    v_opens := v_shown ? 'private' and not v_ask ? 'private';
    update public.bank_notice_payments notice
       set state = 'asked', invoice_id = (v_ask->>'invoice_id')::uuid, payment_id = null, decided_at = null,
           reason = case when v_shown = v_ask then notice.reason else v_ask->>'why' end,
           -- Suena la primera vez, y cuando pasa de ser de uno a ser de todos.
           told = case when v_shown = v_ask then notice.told else v_ask || jsonb_build_object('sound', v_shown is null or v_opens) end,
           asked_at = coalesce(notice.asked_at, clock_timestamp()), look_at = v_next
     where notice.id = p_row.id;
    -- «Revisar» abre lo que haya en ese momento: el aviso cambia sólo si cambian sus botones o la venta del botón.
    if v_shown is null or v_opens or v_shown->>'show' <> v_ask->>'show' or v_ask->>'show' = 'confirm' and v_shown->>'invoice_id' <> v_ask->>'invoice_id' then
      perform public.bank_notice_tell_internal(p_row.id);
    end if;
    return 'asked';
  end if;

  if v_ask is null and (v_look->>'state' = 'left' or v_look->>'proven' = 'false') or v_old then
    update public.bank_notice_payments notice
       set state = 'left', decided_at = clock_timestamp(), payment_id = (v_look->>'payment_id')::uuid,
           reason = case when v_look->>'payment_id' is not null or v_ask is null and v_look->>'state' = 'left' then v_look->>'reason'
             when v_look->>'proven' = 'false' then 'not_proven' else 'unanswered' end,
           invoice_id = (select payment.invoice_id from public.sales_payments payment where payment.tenant_id = p_row.tenant_id and payment.id = (v_look->>'payment_id')::uuid)
     where notice.id = p_row.id;
    if v_shown is not null then
      perform public.bank_notice_tell_internal(p_row.id);
    end if;
    return 'left';
  end if;

  update public.bank_notice_payments notice
     set look_at = v_next, reason = case when notice.state = 'asked' then notice.reason else v_look->>'reason' end,
         state = case when notice.state = 'asked' then 'asked' else 'waiting' end
   where notice.id = p_row.id;
  return 'waiting';
end;
$$;

-- 6. Cómo entra un aviso --------------------------------------------------------------------------------------------------------------------
-- El correo y el teléfono de la misma transferencia quedan en una fila. Uno solo a la vez: si no, los dos podrían entrar juntos.
create function public.bank_notice_take_internal(p_tenant_id uuid, p_at timestamptz, p_payer text, p_amount numeric, p_message_id uuid default null, p_ref text default null, p_heard jsonb default null)
returns uuid
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended('bank_notice:' || p_tenant_id, 0));
  select notice.id into v_id from public.bank_notice_payments notice
   where notice.tenant_id = p_tenant_id and (notice.message_id = p_message_id or notice.phone_ref = p_ref);
  if found then
    return null;
  end if;
  -- La otra mitad: el mismo monto por la otra vía, y el mismo nombre. Si uno no dijo el nombre, tienen que ser casi de la misma hora.
  select other.id into v_id
    from (
      select notice.id, notice.received_at, coalesce(mail.payer, notice.heard->>'payer') as payer, coalesce(mail.amount, (notice.heard->>'amount')::numeric) as amount
        from public.bank_notice_payments notice
        left join lateral (
          select seen.facts->>'payer' as payer, case when seen.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' then public.clp_round((seen.facts->>'amount')::numeric) end as amount
            from public.mail_messages seen where seen.id = notice.message_id) mail on true
       where notice.tenant_id = p_tenant_id and case when p_message_id is null then notice.phone_ref is null else notice.message_id is null end
         and notice.received_at between p_at - interval '6 hours' and p_at + interval '6 hours') other
   where other.amount = p_amount
     and case when cardinality(public.mail_name_tokens_internal(p_payer)) >= 2 and cardinality(public.mail_name_tokens_internal(other.payer)) >= 2
              then public.mail_names_match_internal(p_payer, other.payer)
              else other.received_at between p_at - interval '30 minutes' and p_at + interval '30 minutes' end
   order by abs(extract(epoch from other.received_at - p_at)), other.id limit 1;
  if found then
    update public.bank_notice_payments notice
       set message_id = coalesce(notice.message_id, p_message_id), phone_ref = coalesce(notice.phone_ref, p_ref), heard = coalesce(notice.heard, p_heard),
           received_at = least(notice.received_at, p_at), look_at = clock_timestamp()
     where notice.id = v_id;
    return v_id;
  end if;
  insert into public.bank_notice_payments (tenant_id, message_id, phone_ref, heard, received_at)
  values (p_tenant_id, p_message_id, p_ref, p_heard, p_at)
  returning id into v_id;
  return v_id;
end;
$$;

-- Lo que llegó por correo en cinco días y todavía no está en la fila.
create function public.bank_notice_gather_internal()
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  perform public.bank_notice_take_internal(mail.tenant_id, mail.received_at, mail.facts->>'payer',
            case when mail.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$' then public.clp_round((mail.facts->>'amount')::numeric) end, mail.id)
    from public.mail_mailboxes box
    join public.mail_messages mail on mail.tenant_id = box.tenant_id and mail.kind = 'transfer' and mail.mailbox_id = box.id
     and mail.received_at > clock_timestamp() - interval '5 days' and mail.direction = 'in' and mail.sender_party_type = 'bank'
   where box.is_active and public.bank_notice_mode_internal(box.tenant_id) <> 'off'
     and not exists (select 1 from public.bank_notice_payments known where known.tenant_id = mail.tenant_id and known.message_id = mail.id)
   order by mail.received_at;
end;
$$;

drop trigger bank_notice_queue on public.mail_messages;
drop function public.bank_notice_queue_internal();

-- 7. El trabajo: al terminar cada traída de correo -------------------------------------------------------------------------------------------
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
  perform public.bank_notice_gather_internal();
  for v_row in
    select notice.* from public.bank_notice_payments notice
     where notice.state in ('waiting', 'asked', 'shadow') and notice.look_at <= clock_timestamp()
       and (notice.state <> 'shadow' or notice.received_at > clock_timestamp() - interval '5 days' and public.bank_notice_mode_internal(notice.tenant_id) = 'ask')
     order by notice.received_at, notice.id limit 20 for update skip locked
  loop
    v_mode := public.bank_notice_mode_internal(v_row.tenant_id);
    -- Lo que ya se preguntó se termina, aunque se apague el interruptor.
    if v_mode = 'ask' or v_row.state = 'asked' then
      begin
        if public.bank_notice_ask_internal(v_row) = 'left' then v_decided := v_decided + 1; end if;
      exception when others then
        update public.bank_notice_payments notice set reason = 'refused ' || sqlstate, look_at = clock_timestamp() + interval '15 minutes' where notice.id = v_row.id;
      end;
      continue;
    end if;
    begin
      v_look := case when v_mode = 'off' then '{"state": "waiting", "reason": "off"}'::jsonb
        else public.bank_notice_look_internal(v_row.tenant_id, public.bank_notice_said_internal(v_row)) end;
      if v_look->>'state' = 'match' then
        v_payment := public.bank_notice_note_internal(v_row.tenant_id, v_row.id, (v_look->>'invoice_id')::uuid, public.bank_notice_said_internal(v_row));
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
           payment_id = case when v_look->>'state' = 'noted' then (v_look->>'payment_id')::uuid end,
           decided_at = case when v_look->>'state' <> 'waiting' then clock_timestamp() end,
           -- La primera hora, en cada traída; después, cada quince minutos.
           look_at = clock_timestamp() + case when v_row.received_at > clock_timestamp() - interval '1 hour' then interval '0' else interval '15 minutes' end
     where notice.id = v_row.id;
    if v_look->>'state' <> 'waiting' then v_decided := v_decided + 1; end if;
    -- Un pago por corrida: así nunca se tienen dos ventas tomadas a la vez.
    exit when v_look->>'state' in ('noted', 'shadow');
  end loop;
  return v_decided;
end;
$$;

-- 8. Lo que se muestra: el aviso del teléfono y la página dicen lo mismo ------------------------------------------------------------------------
create function public.bank_notice_sale_internal(p_tenant_id uuid, p_invoice_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select jsonb_build_object('id', sale.id, 'number', sale.invoice_number, 'label', coalesce(job.job_number, sale.invoice_number),
           'customer', coalesce(customer.name, sale.customer_name), 'owed', public.clp_round(sale.balance), 'draft', public.sales_invoice_is_unposted(sale.status), 'job_id', job.id)
    from public.sales_invoices sale
    left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = p_tenant_id
    left join lateral (select work.id, work.job_number from public.mechanic_jobs work
                        where work.tenant_id = p_tenant_id and work.invoice_id = sale.id and work.deleted_at is null order by work.created_at limit 1) job on true
   where sale.tenant_id = p_tenant_id and sale.id = p_invoice_id
$$;

-- [p_ask]: qué se pregunta; en el aviso, lo último que se le mandó al teléfono; en la página, lo que se ve ahora.
create function public.bank_notice_card_internal(p_row public.bank_notice_payments, p_ask jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_said jsonb := public.bank_notice_said_internal(p_row);
  v_zone text := public.workshop_time_zone_internal(p_row.tenant_id);
  v_at timestamp := p_row.received_at at time zone v_zone;
  v_payment record;
  v_show text;
  v_sale jsonb;
  v_order jsonb;
  v_by text;
  v_words text;
begin
  select payment.id, payment.invoice_id, public.erp_actor_display_name(coalesce(p_row.answered_by, receipt.created_by), p_row.tenant_id) as noted_by into v_payment
    from public.sales_payments payment
    left join public.sales_payment_command_receipts receipt on receipt.tenant_id = p_row.tenant_id and receipt.payment_id = payment.id
   where payment.tenant_id = p_row.tenant_id and payment.id = p_row.payment_id and payment.deleted_at is null limit 1;
  v_show := case when v_payment.id is not null and p_row.state in ('noted', 'left') then 'done' when p_ask is not null then p_ask->>'show' else 'gone' end;
  v_sale := public.bank_notice_sale_internal(p_row.tenant_id, case when v_show = 'done' then v_payment.invoice_id else (p_ask->>'invoice_id')::uuid end);
  select jsonb_build_object('id', orders.id, 'number', orders.order_number) into v_order
    from public.online_orders orders where orders.tenant_id = p_row.tenant_id and orders.id = (p_ask->>'order_id')::uuid and v_show = 'review';
  v_by := case when v_show = 'done' then v_payment.noted_by when p_row.answer is not null then public.erp_actor_display_name(p_row.answered_by, p_row.tenant_id) end;
  v_words := case
    when v_show = 'done' then concat_ws(' · ', case when p_row.state = 'noted' then 'Anotado' else 'Ya estaba anotado' end, v_sale->>'label', v_by)
    when v_show = 'gone' then case when p_row.reason = 'not_a_sale' then concat_ws(' · ', 'No es de una venta', v_by) end
    when v_show = 'confirm' then 'Calza con ' || (v_sale->>'label') || case when (v_sale->>'draft')::boolean then ' · en borrador' else '' end
    else case p_ask->>'why'
      when 'no_sale' then 'Sin venta por cobrar a su nombre'
      when 'no_payer' then 'El banco no dice quién'
      when 'several_sales' then (p_ask->>'sales') || ' ventas por cobrar'
      when 'other_amount' then (v_sale->>'label') || ' debe ' || public.agent_money_internal((v_sale->>'owed')::numeric)
      when 'other_name' then (v_sale->>'label') || ' es de ' || (v_sale->>'customer')
      when 'twice' then 'Otra igual el ' || to_char((p_ask->>'twin_at')::timestamptz at time zone v_zone, 'DD/MM') || ' a las ' || to_char((p_ask->>'twin_at')::timestamptz at time zone v_zone, 'HH24:MI')
      when 'totals_differ' then (v_sale->>'label') || ' y su factura no suman lo mismo'
      when 'web_order' then 'Pedido ' || (v_order->>'number')
      when 'refused' then 'No se pudo anotar en ' || (v_sale->>'label') end end;
  return jsonb_build_object('id', p_row.id, 'tenant_id', p_row.tenant_id, 'show', v_show, 'why', case when v_show = 'review' then p_ask->>'why' end,
    'payer', v_said->>'payer', 'amount', v_said->'amount', 'money', public.agent_money_internal((v_said->>'amount')::numeric), 'bank', v_said->>'bank',
    'at', p_row.received_at, 'clock', to_char(v_at, 'HH24:MI'), 'today', v_at::date = (clock_timestamp() at time zone v_zone)::date,
    'words', v_words, 'sale', v_sale, 'order', v_order,
    'done', case when v_show = 'done' then jsonb_build_object('by', v_by, 'how', case when p_row.state = 'noted' then coalesce(p_row.answer, 'bank') else 'counter' end, 'payment_id', v_payment.id) end);
end;
$$;

-- Para la función que manda el aviso.
create function public.bank_notice_push_v1(p_notice_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select public.bank_notice_card_internal(notice, case when notice.state = 'asked' then notice.told end)
         || jsonb_build_object('sound', notice.state = 'asked' and coalesce((notice.told->>'sound')::boolean, false),
              'people', (select coalesce(jsonb_agg(jsonb_build_object('user_id', told.user_id, 'answered', told.user_id is not distinct from notice.answered_by) order by told.told_at, told.user_id), '[]'::jsonb)
                           from public.bank_notice_people told where told.notice_id = notice.id))
    from public.bank_notice_payments notice where notice.id = p_notice_id and notice.told is not null
$$;

create function public.bank_notice_key_v1(p_notice_id uuid, p_user_id uuid, p_hash text)
returns boolean
language sql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with kept as (
    insert into public.bank_notice_keys (key_hash, notice_id, user_id, invoice_id)
    select p_hash, notice.id, told.user_id, (notice.told->>'invoice_id')::uuid
      from public.bank_notice_payments notice
      join public.bank_notice_people told on told.notice_id = notice.id and told.user_id = p_user_id
     where notice.id = p_notice_id and notice.state = 'asked' and notice.told->>'show' = 'confirm' and p_hash ~ '^[0-9a-f]{64}$'
    on conflict (key_hash) do nothing
    returning 1)
  select exists (select 1 from kept)
$$;

-- 9. La respuesta -----------------------------------------------------------------------------------------------------------------------------------
-- Una sola, para el botón y para la página. La fila se toma con candado: el segundo encuentra lo que hizo el primero.
create function public.bank_notice_answer_internal(p_tenant_id uuid, p_notice_id uuid, p_user_id uuid, p_answer text, p_invoice_id uuid, p_button boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
-- El botón tiene tres segundos en total: el tope de quien llama sin sesión.
set lock_timeout to '1s'
as $$
declare
  v_row public.bank_notice_payments%rowtype;
  v_said jsonb;
  v_look jsonb;
  v_sale jsonb;
  v_payment uuid;
  v_why text;
  v_refused text;
begin
  select * into v_row from public.bank_notice_payments notice where notice.id = p_notice_id and notice.tenant_id = p_tenant_id for update;
  if not found then
    return jsonb_build_object('state', 'gone', 'words', 'Este aviso ya no está');
  end if;
  v_said := public.bank_notice_said_internal(v_row);
  if v_row.state = 'noted' and exists (select 1 from public.sales_payments payment where payment.tenant_id = p_tenant_id and payment.id = v_row.payment_id and payment.deleted_at is null) then
    v_sale := public.bank_notice_sale_internal(p_tenant_id, v_row.invoice_id);
    -- El mismo que lo anotó y perdió la respuesta en el camino recibe la misma.
    return jsonb_build_object('state', case when v_row.answered_by = p_user_id and p_answer <> 'not_a_sale' then 'noted' else 'already' end,
      'words', case when v_row.answered_by = p_user_id and p_answer <> 'not_a_sale' then 'Anotado · ' || (v_sale->>'label') else concat_ws(' · ', 'Ya estaba anotado', v_sale->>'label') end,
      'invoice_id', v_row.invoice_id, 'payment_id', v_row.payment_id);
  end if;

  if p_answer = 'not_a_sale' then
    update public.bank_notice_payments notice
       set state = 'left', reason = 'not_a_sale', invoice_id = null, payment_id = null, answer = p_answer, answered_by = p_user_id, answered_at = clock_timestamp(), decided_at = clock_timestamp()
     where notice.id = v_row.id;
    if v_row.told is not null then perform public.bank_notice_tell_internal(v_row.id); end if;
    return jsonb_build_object('state', 'closed', 'words', 'No es de una venta', 'invoice_id', null, 'payment_id', null);
  end if;

  -- Dos vueltas: si alguien terminó de cobrar esa venta mientras se tomaba, la segunda mirada lo encuentra anotado.
  for v_try in 1..2 loop
    v_look := public.bank_notice_look_internal(p_tenant_id, v_said);
    -- Un botón viejo no reabre lo que se cerró de otra forma, ni un pago que alguien deshizo.
    if p_button and v_row.state <> 'asked' and v_look->>'reason' is distinct from 'already_noted' then
      return jsonb_build_object('state', 'review', 'words', case when v_row.reason = 'not_a_sale' then concat_ws(' · ', 'No es de una venta', public.erp_actor_display_name(v_row.answered_by, p_tenant_id))
        when v_row.state = 'noted' then 'Se anotó y se deshizo: hay que revisarla' else 'Hay que revisarla' end, 'invoice_id', p_invoice_id, 'payment_id', null);
    end if;
    if v_look->>'reason' = 'already_noted' then
      perform public.bank_notice_ask_internal(v_row);
      v_sale := public.bank_notice_sale_internal(p_tenant_id, (select payment.invoice_id from public.sales_payments payment where payment.tenant_id = p_tenant_id and payment.id = (v_look->>'payment_id')::uuid));
      return jsonb_build_object('state', 'already', 'words', concat_ws(' · ', 'Ya estaba anotado', v_sale->>'label'), 'invoice_id', v_sale->'id', 'payment_id', v_look->'payment_id');
    end if;

    v_sale := public.bank_notice_sale_internal(p_tenant_id, p_invoice_id);
    v_why := case
      -- Tiene que ser la venta que vio, y seguir calzando.
      when p_answer = 'confirm' then case when v_look->'ask'->>'show' is distinct from 'confirm' or (v_look->'ask'->>'invoice_id')::uuid is distinct from p_invoice_id
        then 'Cambió el saldo: hay que revisarla' end
      when v_sale is null or exists (select 1 from public.sales_invoices sale where sale.tenant_id = p_tenant_id and sale.id = p_invoice_id
        and lower(coalesce(sale.status, '')) in ('cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada')) then 'Esa venta no está'
      when exists (select 1 from public.online_orders orders where orders.tenant_id = p_tenant_id and orders.sales_invoice_id = p_invoice_id) then (v_sale->>'label') || ' es de un pedido web: se confirma en el pedido'
      when (v_sale->>'owed')::numeric <= 0 then (v_sale->>'label') || ' ya está pagada'
      when (v_said->>'amount')::numeric > (v_sale->>'owed')::numeric then (v_sale->>'label') || ' debe sólo ' || public.agent_money_internal((v_sale->>'owed')::numeric)
      when public.job_invoice_difference_internal(p_tenant_id, p_invoice_id) is not null then (v_sale->>'label') || ' y su factura no suman lo mismo' end;
    if v_why is not null then
      if p_answer = 'confirm' and v_row.state = 'asked' then perform public.bank_notice_ask_internal(v_row); end if;
      return jsonb_build_object('state', 'review', 'words', v_why, 'invoice_id', p_invoice_id, 'payment_id', null);
    end if;

    begin
      v_payment := public.bank_notice_note_internal(p_tenant_id, v_row.id, p_invoice_id, v_said, p_user_id);
      exit;
    exception
      -- Alguien tiene tomada la venta: en un momento se puede.
      when lock_not_available or deadlock_detected then
        return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar. Prueba de nuevo.', 'invoice_id', p_invoice_id, 'payment_id', null);
      when others then
        v_refused := sqlstate;
    end;
  end loop;

  if v_payment is null then
    raise warning 'bank_notice_answer: %', v_refused;
    if v_row.state = 'asked' and p_answer = 'confirm' then
      update public.bank_notice_payments notice
         set told = jsonb_build_object('show', 'review', 'why', 'refused', 'invoice_id', p_invoice_id, 'sound', false), reason = 'refused ' || v_refused
       where notice.id = v_row.id;
      perform public.bank_notice_tell_internal(v_row.id);
    end if;
    return jsonb_build_object('state', 'review', 'words', 'No se pudo anotar en ' || (v_sale->>'label'), 'invoice_id', p_invoice_id, 'payment_id', null);
  end if;

  update public.bank_notice_payments notice
     set state = 'noted', reason = null, invoice_id = p_invoice_id, payment_id = v_payment, answer = p_answer, answered_by = p_user_id, answered_at = clock_timestamp(), decided_at = clock_timestamp()
   where notice.id = v_row.id;
  if v_row.told is not null then perform public.bank_notice_tell_internal(v_row.id); end if;
  return jsonb_build_object('state', 'noted', 'words', 'Anotado · ' || (v_sale->>'label'), 'invoice_id', p_invoice_id, 'payment_id', v_payment);
exception when lock_not_available then
  return jsonb_build_object('state', 'retry', 'words', 'No se pudo anotar. Prueba de nuevo.', 'invoice_id', p_invoice_id, 'payment_id', null);
end;
$$;

-- El botón «Confirmar», sin abrir la app. La clave no da más permiso que el de su dueño.
create function public.bank_notice_confirm_v1(p_notice_id uuid, p_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_key record;
  v_gone constant jsonb := '{"state": "gone", "words": "Este aviso ya no sirve", "invoice_id": null, "payment_id": null}';
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then
    return v_gone;
  end if;
  select kept.user_id, kept.invoice_id, notice.tenant_id into v_key
    from public.bank_notice_keys kept
    join public.bank_notice_payments notice on notice.id = kept.notice_id
   where kept.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex') and kept.notice_id = p_notice_id and kept.created_at > clock_timestamp() - interval '5 days'
     and notice.reason is distinct from 'unanswered';
  if not found then
    return v_gone;
  end if;
  perform set_config('request.jwt.claim.sub', v_key.user_id::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_key.user_id, 'role', 'authenticated')::text, true);
  begin
    if public.erp_member_tenant_id() is distinct from v_key.tenant_id then return v_gone; end if;
    perform public.assert_sales_payment_access(v_key.tenant_id);
  exception when insufficient_privilege then
    return v_gone;
  end;
  return public.bank_notice_answer_internal(v_key.tenant_id, p_notice_id, v_key.user_id, 'confirm', v_key.invoice_id, true);
end;
$$;

-- La página «Revisar».
create function public.bank_notice_read_v1(p_notice_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.erp_member_tenant_id();
  v_row public.bank_notice_payments%rowtype;
  v_said jsonb;
  v_look jsonb;
  v_ask jsonb;
begin
  perform public.assert_sales_payment_access(v_tenant);
  select * into v_row from public.bank_notice_payments notice where notice.id = p_notice_id and notice.tenant_id = v_tenant;
  if not found then
    return null;
  end if;
  v_said := public.bank_notice_said_internal(v_row);
  v_look := public.bank_notice_look_internal(v_tenant, v_said);
  -- Quien ya dijo que no es de una venta la dejó cerrada: igual se le puede cambiar la respuesta.
  v_ask := case when v_row.reason is distinct from 'not_a_sale' then coalesce(nullif(v_look->'ask', 'null'::jsonb), jsonb_build_object('show', 'review', 'why', v_look->>'reason')) end;
  -- Lo que se anotó después de la última mirada.
  if v_row.state not in ('noted', 'left') and v_look->>'payment_id' is not null then
    v_row.state := 'left';
    v_row.payment_id := (v_look->>'payment_id')::uuid;
  end if;
  v_row.told := v_ask;
  if public.bank_notice_is_private_internal(v_row) and (v_row.heard->>'by')::uuid is distinct from auth.uid() then
    return null;
  end if;
  return public.bank_notice_card_internal(v_row, v_ask) || jsonb_build_object('source', case when v_row.message_id is null then 'phone' else 'mail' end, 'mail_id', v_row.message_id,
    'others', (
      select coalesce(jsonb_agg(public.bank_notice_sale_internal(v_tenant, other.id) || jsonb_build_object('created_at', other.created_at,
               'why', to_jsonb(array_remove(array[case when other.named then 'person' end, case when other.exact then 'amount' end], null)))
               order by other.named and other.exact desc, other.named desc, other.created_at desc), '[]'::jsonb)
        from (select sale.* from public.bank_notice_sales_internal(v_tenant, v_said->>'payer', (v_said->>'amount')::numeric, v_row.received_at) sale
               where sale.id is distinct from (v_ask->>'invoice_id')::uuid
               order by sale.named and sale.exact desc, sale.named desc, sale.created_at desc limit 12) other));
end;
$$;

create function public.bank_notice_answer_v1(p_notice_id uuid, p_answer text, p_invoice_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.erp_member_tenant_id();
begin
  perform public.assert_sales_payment_access(v_tenant);
  if p_answer is null or p_answer not in ('confirm', 'other_sale', 'not_a_sale') then
    raise exception 'Respuesta desconocida' using errcode = '22023';
  end if;
  if public.bank_notice_read_v1(p_notice_id) is null then
    return jsonb_build_object('state', 'gone', 'words', 'Este aviso ya no está', 'invoice_id', null, 'payment_id', null);
  end if;
  return public.bank_notice_answer_internal(v_tenant, p_notice_id, auth.uid(), p_answer, p_invoice_id);
end;
$$;

-- 10. El teléfono que lee la notificación del banco ----------------------------------------------------------------------------------------------------
create function public.bank_notice_phone_link_v1(p_device_key uuid)
returns text
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.erp_member_tenant_id();
  v_key text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if v_tenant is null or p_device_key is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'Accounting access denied' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('bank_notice_phone:' || p_device_key, 0));
  -- Un teléfono, una clave: la anterior deja de servir, también la de otra persona.
  update public.bank_notice_phones phone set ended_at = now() where phone.device_key = p_device_key and phone.ended_at is null;
  insert into public.bank_notice_phones (tenant_id, user_id, device_key, key_hash)
  values (v_tenant, auth.uid(), p_device_key, encode(sha256(convert_to(v_key, 'UTF8')), 'hex'));
  return v_key;
end;
$$;

create function public.bank_notice_phone_unlink_v1(p_key text)
returns void
language sql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  update public.bank_notice_phones phone set ended_at = now()
   where phone.key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex') and phone.ended_at is null
$$;

-- `p_heard`: [{ref, at, title, text}]. Contesta cuántas eran transferencias que entraron y no estaban.
create function public.bank_notice_heard_v1(p_key text, p_heard jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set lock_timeout to '1500ms'
as $$
declare
  v_phone record;
  v_item jsonb;
  v_at timestamptz;
  v_said jsonb;
  v_id uuid;
  v_row public.bank_notice_payments%rowtype;
  v_taken integer := 0;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{64}$' or jsonb_typeof(p_heard) is distinct from 'array' or jsonb_array_length(p_heard) > 20 then
    return '{"taken": 0}';
  end if;
  select phone.id, phone.tenant_id, phone.user_id into v_phone from public.bank_notice_phones phone
   where phone.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex') and phone.ended_at is null;
  if not found then
    return '{"taken": 0}';
  end if;
  if not exists (select 1 from public.user_profiles person where person.user_id = v_phone.user_id and person.tenant_id = v_phone.tenant_id and person.is_active
                    and public.account_has_permission_internal(person.role, person.permissions, 'accounting')) then
    update public.bank_notice_phones phone set ended_at = now() where phone.id = v_phone.id;
    return '{"taken": 0}';
  end if;
  update public.bank_notice_phones phone set heard_at = now() where phone.id = v_phone.id;
  if public.bank_notice_mode_internal(v_phone.tenant_id) = 'off' then
    return '{"taken": 0}';
  end if;
  for v_item in select value from jsonb_array_elements(p_heard)
  loop
    begin
      v_at := (v_item->>'at')::timestamptz;
      continue when v_at is null or v_at < clock_timestamp() - interval '5 days' or v_at > clock_timestamp() + interval '10 minutes'
        or length(coalesce(v_item->>'ref', '')) not between 1 and 200;
      v_said := public.bank_notice_heard_internal(v_phone.tenant_id, left(v_item->>'title', 300), left(v_item->>'text', 1000));
      continue when v_said is null;
      v_id := public.bank_notice_take_internal(v_phone.tenant_id, least(v_at, clock_timestamp()), v_said->>'payer', (v_said->>'amount')::numeric, null,
        v_phone.user_id || ':' || (v_item->>'ref'), v_said || jsonb_build_object('by', v_phone.user_id));
      continue when v_id is null;
      v_taken := v_taken + 1;
      -- El teléfono ya lo sabe: se pregunta al tiro. En los otros modos lo mira la corrida que sigue.
      if public.bank_notice_mode_internal(v_phone.tenant_id) = 'ask' then
        select * into v_row from public.bank_notice_payments notice where notice.id = v_id and notice.state in ('waiting', 'asked', 'shadow') for update skip locked;
        if found then perform public.bank_notice_ask_internal(v_row); end if;
      end if;
    exception when others then
      raise warning 'bank_notice_heard: %', sqlstate;
    end;
  end loop;
  return jsonb_build_object('taken', v_taken);
end;
$$;

-- 11. Quién puede qué -----------------------------------------------------------------------------------------------------------------------------------
do $grants$
declare
  v_name regprocedure;
begin
  for v_name in select p.oid::regprocedure from pg_proc p
                 where p.pronamespace = 'public'::regnamespace and (p.proname like 'bank\_notice%' or p.proname = 'can_note_sales_payment_internal')
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', v_name);
  end loop;
end;
$grants$;
grant execute on function public.bank_notice_push_v1(uuid) to service_role;
grant execute on function public.bank_notice_key_v1(uuid, uuid, text) to service_role;
grant execute on function public.bank_notice_confirm_v1(uuid, text) to anon;
grant execute on function public.bank_notice_heard_v1(text, jsonb) to anon;
grant execute on function public.bank_notice_phone_unlink_v1(text) to anon;
grant execute on function public.bank_notice_phone_link_v1(uuid) to authenticated;
grant execute on function public.bank_notice_read_v1(uuid) to authenticated;
grant execute on function public.bank_notice_answer_v1(uuid, text, uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
