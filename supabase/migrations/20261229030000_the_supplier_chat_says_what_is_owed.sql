-- El chat con un proveedor dice lo que queda debiendo (dueño, 2026-12-28).
--
-- «se podrían generar las notas de crédito automáticamente, sacado de contexto de las
-- conversaciones que se tienen con los proveedores». Claude lee cada chat de proveedor
-- cuando queda en calma y dice qué quedó a favor, qué pieza falta y qué ya se arregló.
-- Qué se anota lo decide la base: la frase tiene que estar en el mensaje, el monto tiene
-- que haberse dicho o salir de la compra, y «te queda la diferencia a favor» vale sólo si
-- el banco muestra que se pagó más que la factura. En diciembre de 2026 un proveedor lo
-- dijo así y se le había pagado justo lo facturado: no había nada que cobrar.
--
-- Interruptor: `company_settings.supplier_chat_reader` = 'on' (anota) o 'shadow' (lee y
-- guarda lo que habría anotado). Sin él, no se lee nada.

set lock_timeout = '5s';

create table if not exists public.supplier_chat_reads (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  mode text not null check (mode in ('shadow', 'on')),
  state text not null default 'dispatched' check (state in ('dispatched', 'running', 'done', 'failed')),
  token_hash text,
  lease_until timestamptz,
  from_sequence bigint not null,
  to_sequence bigint not null,
  asked_model text,
  model text,
  usage jsonb not null default '{}'::jsonb,
  cost_usd numeric(12,6),
  error_code text,
  -- Lo que dijo Claude y qué se hizo con cada cosa.
  found jsonb,
  created_at timestamptz not null default clock_timestamp(),
  started_at timestamptz,
  finished_at timestamptz
);
alter table public.supplier_chat_reads enable row level security;
revoke all on table public.supplier_chat_reads from public, anon, authenticated;
create index if not exists supplier_chat_reads_conversation_idx on public.supplier_chat_reads (conversation_id, mode, state, to_sequence desc);
create unique index if not exists supplier_chat_reads_one_at_a_time on public.supplier_chat_reads (conversation_id) where state in ('dispatched', 'running');
comment on table public.supplier_chat_reads is 'Cada lectura de un chat de proveedor: hasta qué mensaje, qué encontró y qué se anotó en supplier_dues.';

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''supplier_orders''';
begin
  if source like '%supplier_chat_reads%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''supplier_chat_reads''');
end
$policy$;

insert into public.claude_model_routes (route, label, line, model, switching)
values ('supplier_chat_read', 'Chats con proveedores', 'opus', 'claude-opus-5-6', 'notice')
on conflict (route) do nothing;
insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'función nueva', route.changed_at
  from public.claude_model_routes route
 where route.route = 'supplier_chat_read'
   and not exists (select from public.claude_model_changes change where change.route = route.route);

-- 1. Cuándo se lee ------------------------------------------------------------------

-- Un chat que tiene algo nuevo y quedó en calma. La primera vez parte noventa días atrás.
-- A mano (`p_force`) se salta el horario y la calma; con `p_restart` lee desde el principio.
create or replace function public.dispatch_supplier_chat_reads(p_conversation_ids uuid[] default null, p_force boolean default false, p_restart boolean default false, p_mode text default null, p_model text default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_hour integer := extract(hour from clock_timestamp() at time zone 'America/Santiago');
  v_row record;
  v_token text;
  v_id uuid;
  v_count integer := 0;
begin
  if (p_restart or p_mode is not null or p_model is not null) and (not p_force or p_conversation_ids is null) then
    raise exception 'supplier_chat_reads_restart_needs_conversations' using errcode = '22023';
  end if;
  select * into v_runtime from public.chat_review_runtime runtime where runtime.singleton;
  if not found then return 0; end if;
  update public.supplier_chat_reads r
     set state = 'failed', error_code = coalesce(r.error_code, 'timeout'), token_hash = null, lease_until = null, finished_at = clock_timestamp()
   where r.state in ('dispatched', 'running') and r.lease_until < clock_timestamp();
  if not p_force and (not v_runtime.enabled or v_hour < 9 or v_hour >= 21) then return 0; end if;

  for v_row in
    select chat.tenant_id, chat.id as conversation_id, chat.context_id as supplier_id, reader.mode, last_one.sequence as to_sequence,
           case when p_restart then coalesce(old.sequence, 0) else greatest(coalesce(previous.to_sequence, 0), coalesce(old.sequence, 0)) end as from_sequence
      from public.conversations chat
      join public.suppliers s on s.id = chat.context_id and s.tenant_id = chat.tenant_id
      cross join lateral (
        select coalesce(p_mode, (select setting.value from public.company_settings setting where setting.tenant_id = chat.tenant_id and setting.key = 'supplier_chat_reader')) as mode) reader
      cross join lateral (
        select max(m.message_sequence) as sequence, max(m.created_at) as at from public.messages m
         where m.tenant_id = chat.tenant_id and m.conversation_id = chat.id and coalesce(m.type, 'text') <> 'system') last_one
      left join lateral (
        select r.to_sequence from public.supplier_chat_reads r
         where r.conversation_id = chat.id and r.state = 'done' and r.mode = reader.mode order by r.to_sequence desc limit 1) previous on true
      left join lateral (
        select max(m.message_sequence) as sequence from public.messages m
         where m.tenant_id = chat.tenant_id and m.conversation_id = chat.id and m.created_at < clock_timestamp() - interval '90 days') old on true
     where chat.counterparty_type = 'supplier' and chat.context_type = 'supplier' and reader.mode in ('shadow', 'on')
       and (p_conversation_ids is null or chat.id = any (p_conversation_ids))
       and last_one.sequence > case when p_restart then coalesce(old.sequence, 0) else greatest(coalesce(previous.to_sequence, 0), coalesce(old.sequence, 0)) end
       and (p_force or last_one.at < clock_timestamp() - make_interval(mins => v_runtime.quiet_minutes))
       and not exists (select 1 from public.supplier_chat_reads going where going.conversation_id = chat.id and going.state in ('dispatched', 'running'))
       and (p_force or not exists (
         select 1 from public.supplier_chat_reads failed
          where failed.conversation_id = chat.id and failed.state = 'failed' and failed.finished_at > clock_timestamp() - interval '30 minutes'))
       and (p_force or not exists (
         select 1 from public.message_transcripts listening
          where listening.conversation_id = chat.id and listening.state in ('pending', 'dispatched', 'running') and listening.created_at > clock_timestamp() - interval '3 minutes'))
     order by last_one.at
     limit case when p_force then 20 else 3 end
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.supplier_chat_reads (tenant_id, supplier_id, conversation_id, mode, token_hash, lease_until, from_sequence, to_sequence, asked_model)
    values (v_row.tenant_id, v_row.supplier_id, v_row.conversation_id, v_row.mode, encode(extensions.digest(v_token, 'sha256'), 'hex'),
            clock_timestamp() + interval '2 minutes', v_row.from_sequence, v_row.to_sequence, p_model)
    on conflict do nothing
    returning id into v_id;
    continue when v_id is null;
    perform net.http_post(url := v_runtime.endpoint, headers := '{"Content-Type":"application/json"}'::jsonb,
                          body := jsonb_build_object('supplier_read_id', v_id, 'token', v_token), timeout_milliseconds := 10000);
    v_count := v_count + 1;
    v_id := null;
  end loop;
  return v_count;
end
$$;

-- 2. Con qué se lee ------------------------------------------------------------------

-- Una compra como la mira quien reclama: lo que decía la factura, lo que se pagó y cómo
-- llegó cada línea.
create or replace function public.supplier_chat_purchases_internal(p_tenant_id uuid, p_supplier_id uuid)
returns jsonb
language sql
stable security definer
set search_path = pg_catalog, public
as $$
  select coalesce(jsonb_agg(card order by at desc), '[]'::jsonb) from (
    select pi.date as at, jsonb_strip_nulls(jsonb_build_object(
             'compra', coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number),
             'fecha', public.tenant_business_date(pi.tenant_id, pi.date),
             'total', pi.total, 'factura_electronica', bill.total_amount, 'pagado', pi.paid_amount,
             'pagado_el', (select max(public.tenant_business_date(pp.tenant_id, pp.date)) from public.purchase_payments pp where pp.invoice_id = pi.id and pp.deleted_at is null),
             'nota_de_credito', nullif(pi.credited_amount, 0), 'a_favor', nullif(pi.supplier_credit_balance, 0), 'se_debe', nullif(pi.balance, 0),
             'descontado_aqui', nullif(pi.supplier_credit_received, 0),
             'lineas', (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                        'n', line.n, 'producto', left(coalesce(nullif(btrim(p.name), ''), nullif(btrim(line.item->>'product_name'), ''), nullif(btrim(line.item->>'description'), ''), 'sin nombre'), 120),
                        'cantidad', public.tax_number_internal(line.item->>'quantity'), 'valor_con_iva', round((b.original_allocated_net + b.original_allocated_tax)),
                        'no_llego', nullif(coalesce((select sum(rl.shortage_quantity) from public.purchase_receipt_lines rl join public.purchase_receipts r on r.id = rl.receipt_id and r.status = 'posted'
                                                      where rl.purchase_invoice_id = pi.id and rl.source_line_index = line.n - 1), 0), 0))) order by line.n)
                 from jsonb_array_elements(case when jsonb_typeof(pi.items) = 'array' then pi.items else '[]'::jsonb end) with ordinality line(item, n)
                 left join public.products p on p.tenant_id = pi.tenant_id and p.id::text = line.item->>'product_id'
                 left join public.purchase_credit_note_line_balance_view b on b.purchase_invoice_id = pi.id and b.source_line_index = line.n - 1))) as card
      from public.purchase_invoices pi
      left join lateral (
        select doc.total_amount from public.received_tax_documents doc
         where doc.tenant_id = pi.tenant_id and doc.supplier_id = pi.supplier_id and doc.document_type_code in ('33', '34')
           and doc.normalized_folio = regexp_replace(coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number, ''), '[^0-9]', '', 'g') limit 1) bill on true
     where pi.tenant_id = p_tenant_id and pi.supplier_id = p_supplier_id and pi.status in ('confirmed', 'received', 'paid') and pi.date > now() - interval '150 days'
     order by pi.date desc limit 12) recent
$$;

create or replace function public.redeem_supplier_chat_read(p_read_id uuid, p_token text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  r public.supplier_chat_reads%rowtype;
  v_local timestamp := clock_timestamp() at time zone 'America/Santiago';
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'supplier-chat-read requiere service role' using errcode = '42501';
  end if;
  update public.supplier_chat_reads read
     set state = 'running', token_hash = null, started_at = clock_timestamp(), lease_until = clock_timestamp() + interval '4 minutes'
   where read.id = p_read_id and read.state = 'dispatched' and read.lease_until > clock_timestamp()
     and read.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning read.* into r;
  if not found then return null; end if;
  return jsonb_build_object('modelo', r.asked_model, 'hechos', jsonb_strip_nulls(jsonb_build_object(
    'ahora', to_char(v_local, 'YYYY-MM-DD HH24:MI'),
    'proveedor', (select s.name from public.suppliers s where s.id = r.supplier_id and s.tenant_id = r.tenant_id),
    'mensajes', coalesce((
      select jsonb_agg(item order by sequence) from (
        select m.message_sequence as sequence, jsonb_strip_nulls(jsonb_build_object(
                 'n', m.message_sequence, 'cuando', public.chat_review_stamp_internal(m.created_at),
                 'de', case m.message_direction when 'inbound' then 'proveedor' else 'taller' end,
                 'nuevo', case when m.message_sequence > r.from_sequence then true end,
                 'no_llego', case when m.message_direction = 'outbound' and (coalesce(m.external_status, '') = 'failed' or coalesce(m.metadata->>'whatsapp_status', '') = 'failed') then true end,
                 'tipo', case when coalesce(m.type, 'text') not in ('text', 'action_request') then m.type end,
                 'texto', nullif(left(coalesce(m.content, ''), 1500), ''),
                 'archivo', case when m.type in ('file', 'image') then nullif(m.metadata->>'filename', '') end,
                 'transcripcion', (select left(t.text, 1500) from public.message_transcripts t where t.message_id = m.id and t.tenant_id = m.tenant_id and t.state = 'done' and nullif(t.text, '') is not null limit 1))) as item
          from public.messages m
         where m.tenant_id = r.tenant_id and m.conversation_id = r.conversation_id and m.message_sequence <= r.to_sequence and coalesce(m.type, 'text') <> 'system'
           and (m.message_sequence > r.from_sequence
                or m.message_sequence >= (select min(x.message_sequence) from (select b.message_sequence from public.messages b
                     where b.tenant_id = r.tenant_id and b.conversation_id = r.conversation_id and b.message_sequence <= r.from_sequence order by b.message_sequence desc limit 50) x))
         order by m.message_sequence desc limit 400) said), '[]'::jsonb),
    'compras', public.supplier_chat_purchases_internal(r.tenant_id, r.supplier_id),
    'pedidos', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'pedido', so.order_ref, 'fecha', public.tenant_business_date(so.tenant_id, so.ordered_at), 'total', so.total_amount,
               'total_antes_de_la_factura', case when so.ordered_total is distinct from so.total_amount then so.ordered_total end,
               'no_se_facturo', so.unbilled,
               'lineas', (select jsonb_agg(jsonb_build_object('producto', left(l.description, 120), 'cantidad', l.quantity) order by l.line_no) from public.supplier_order_lines l where l.order_id = so.id))) order by so.ordered_at desc)
        from (select o.* from public.supplier_orders o
               where o.tenant_id = r.tenant_id and o.supplier_id = r.supplier_id and o.closed_at is null and o.ordered_at > now() - interval '60 days'
                 and public.supplier_order_purchase_internal(o) is null
               order by o.ordered_at desc limit 6) so),
    'pendientes', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'id', left(d.id::text, 8), 'tipo', case d.kind when 'money' then 'plata' else 'producto' end, 'monto', d.amount, 'producto', d.item, 'cantidad', d.quantity,
               'estado', case when d.discounted_at is not null then 'dicen que ya se descontó' when d.state = 'claimed' then 'reclamado, sin respuesta' else 'lo debe' end,
               'compra', (select coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number) from public.purchase_invoices pi where pi.id = d.purchase_invoice_id),
               'cita', d.quote, 'desde', public.chat_review_stamp_internal(coalesce(d.said_at, d.created_at)))) order by d.created_at)
        from public.supplier_dues d where d.tenant_id = r.tenant_id and d.supplier_id = r.supplier_id and d.state in ('claimed', 'open')),
    'cerrados', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'tipo', case d.kind when 'money' then 'plata' else 'producto' end, 'monto', d.amount, 'producto', d.item,
               'como', case when d.state = 'dropped' then 'no correspondía' else d.settled_how end, 'cita', d.quote, 'cerrado', public.chat_review_stamp_internal(d.settled_at))) order by d.settled_at desc)
        from (select x.* from public.supplier_dues x where x.tenant_id = r.tenant_id and x.supplier_id = r.supplier_id and x.state in ('settled', 'dropped') and x.settled_at > now() - interval '120 days'
               order by x.settled_at desc limit 10) d))));
end
$$;

-- 3. Qué se anota ----------------------------------------------------------------------

-- Una cosa que dijo Claude, comprobada. Devuelve qué se hizo, o por qué no.
create or replace function public.supplier_chat_item_internal(r public.supplier_chat_reads, p_item jsonb, p_write boolean)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_what text := p_item->>'que';
  v_kind text := case p_item->>'tipo' when 'plata' then 'money' when 'producto' then 'goods' end;
  v_reason text := case p_item->>'motivo' when 'falto' then 'missing' when 'danado' then 'damaged' when 'cambiado' then 'swapped' when 'precio' then 'price'
                                          when 'pagado_de_mas' then 'overpaid' when 'no_facturado' then 'overpaid' when 'flete' then 'freight' else 'other' end;
  v_quote text := nullif(btrim(left(coalesce(p_item->>'cita', ''), 400)), '');
  v_item text := nullif(btrim(left(coalesce(p_item->>'producto', ''), 160)), '');
  v_quantity integer := least(greatest(coalesce(public.tax_number_internal(p_item->>'cantidad'), 1), 1), 9999)::integer;
  v_amount numeric := public.clp_round(public.tax_number_internal(p_item->>'monto'));
  v_line integer := public.tax_number_internal(p_item->>'linea')::integer;
  v_folded text;
  v_message public.messages%rowtype;
  v_said text := '';
  v_inbound boolean := false;
  v_news boolean := false;
  v_due public.supplier_dues%rowtype;
  v_purchase public.purchase_invoices%rowtype;
  v_product uuid;
  v_billed numeric;
  v_value numeric;
  v_state text;
  v_one record;
begin
  if v_what is null or v_what not in ('debe', 'reclamo', 'saldado', 'no_corresponde') then return jsonb_build_object('did', 'nada', 'why', 'sin_sentido'); end if;

  -- La frase tiene que estar, tal cual, en uno de los mensajes que nombra.
  v_folded := btrim(regexp_replace(public.unaccent(lower(coalesce(v_quote, ''))), '[^a-z0-9$]+', ' ', 'g'));
  for v_one in
    select m as message, btrim(regexp_replace(public.unaccent(lower(concat_ws(' ', m.content, t.text))), '[^a-z0-9$]+', ' ', 'g')) as folded, concat_ws(' ', m.content, t.text) as body
      from public.messages m
      left join lateral (select x.text from public.message_transcripts x where x.message_id = m.id and x.tenant_id = m.tenant_id and x.state = 'done' limit 1) t on true
     where m.tenant_id = r.tenant_id and m.conversation_id = r.conversation_id and m.message_sequence <= r.to_sequence
       and m.message_sequence::text in (select jsonb_array_elements_text(case when jsonb_typeof(p_item->'mensajes') = 'array' then p_item->'mensajes' else '[]'::jsonb end))
     order by m.message_sequence
  loop
    v_said := v_said || ' ' || v_one.body;
    v_inbound := v_inbound or (v_one.message).message_direction = 'inbound';
    v_news := v_news or (v_one.message).message_sequence > r.from_sequence;
    if length(v_folded) >= 2 and position(v_folded in v_one.folded) > 0 then v_message := v_one.message; end if;
  end loop;
  if v_message.id is null then return jsonb_build_object('did', 'nada', 'why', 'la_frase_no_esta'); end if;
  if not v_news then return jsonb_build_object('did', 'nada', 'why', 'nada_nuevo'); end if;

  if nullif(btrim(p_item->>'pendiente'), '') is not null then
    select * into v_due from public.supplier_dues d
     where d.tenant_id = r.tenant_id and d.supplier_id = r.supplier_id and d.state in ('claimed', 'open') and left(d.id::text, 8) = btrim(p_item->>'pendiente') for update;
  end if;
  if v_what in ('saldado', 'no_corresponde') then
    if v_due.id is null then return jsonb_build_object('did', 'nada', 'why', 'no_estaba_pendiente'); end if;
    if not coalesce((p_item->>'seguro')::boolean, false) then return jsonb_build_object('did', 'nada', 'why', 'no_es_seguro', 'due', v_due.id); end if;
    if p_write then
      perform public.supplier_due_close_internal(r.tenant_id, null, v_due.id, case when v_what = 'no_corresponde' then 'dropped' when v_due.kind = 'goods' then 'arrived' else 'discounted' end);
    end if;
    return jsonb_build_object('did', 'cerrado', 'due', v_due.id);
  end if;

  if v_kind is null then return jsonb_build_object('did', 'nada', 'why', 'sin_sentido'); end if;
  if nullif(regexp_replace(coalesce(p_item->>'compra', ''), '[^0-9]', '', 'g'), '') is not null then
    select * into v_purchase from public.purchase_invoices pi
     where pi.tenant_id = r.tenant_id and pi.supplier_id = r.supplier_id and pi.status in ('confirmed', 'received', 'paid')
       and regexp_replace(coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number, ''), '[^0-9]', '', 'g') = regexp_replace(p_item->>'compra', '[^0-9]', '', 'g')
     order by pi.date desc limit 1;
  end if;
  if v_purchase.id is null and v_due.purchase_invoice_id is not null then
    select * into v_purchase from public.purchase_invoices pi where pi.id = v_due.purchase_invoice_id;
  end if;
  if v_purchase.id is not null and v_line between 1 and jsonb_array_length(v_purchase.items) then
    select p.id into v_product from public.products p where p.tenant_id = r.tenant_id and p.id::text = v_purchase.items->(v_line - 1)->>'product_id';
    select round((b.original_allocated_net + b.original_allocated_tax) / nullif(b.original_quantity, 0) * least(v_quantity, b.original_quantity)) into v_value
      from public.purchase_credit_note_line_balance_view b where b.purchase_invoice_id = v_purchase.id and b.source_line_index = v_line - 1;
  end if;

  v_state := case when v_what = 'debe' and v_inbound and coalesce((p_item->>'seguro')::boolean, false) then 'open' else 'claimed' end;
  if v_kind = 'money' then
    if v_reason = 'overpaid' then
      -- «La diferencia te queda a favor» se comprueba con el banco y la factura.
      if v_purchase.id is null then return jsonb_build_object('did', 'nada', 'why', 'lo_dira_la_compra'); end if;
      select doc.total_amount into v_billed from public.received_tax_documents doc
       where doc.tenant_id = r.tenant_id and doc.supplier_id = r.supplier_id and doc.document_type_code in ('33', '34')
         and doc.normalized_folio = regexp_replace(coalesce(nullif(btrim(v_purchase.supplier_invoice_number), ''), v_purchase.invoice_number, ''), '[^0-9]', '', 'g') limit 1;
      v_value := v_purchase.paid_amount - v_purchase.supplier_refunded_amount - coalesce(v_billed, v_purchase.total) - v_purchase.supplier_credit_used;
      if v_value <= 1 then return jsonb_build_object('did', 'nada', 'why', 'se_pago_lo_facturado', 'purchase', v_purchase.id); end if;
      v_amount := v_value;
    elsif v_amount is not null and position(regexp_replace(v_amount::bigint::text, '[^0-9]', '', 'g') in regexp_replace(v_said, '[^0-9]', '', 'g')) = 0
          and (v_value is null or abs(v_amount - v_value) > greatest(v_value * 0.02, 2)) then
      -- Un monto que nadie dijo ni sale de la compra no se anota.
      v_amount := null;
    end if;
    v_amount := coalesce(v_amount, v_value);
    if v_amount is not null and (v_amount <= 0 or v_amount > 5000000 or (v_purchase.id is not null and v_amount > v_purchase.total)) then v_amount := null; end if;
    if v_amount is null then v_state := 'claimed'; end if;
  elsif v_item is null then
    return jsonb_build_object('did', 'nada', 'why', 'sin_producto');
  end if;

  -- Lo mismo que ya estaba anotado se completa; no se anota dos veces.
  if v_due.id is null then
    select * into v_due from public.supplier_dues d
     where d.tenant_id = r.tenant_id and d.supplier_id = r.supplier_id and d.state in ('claimed', 'open')
       and (d.message_id = v_message.id
            or (v_purchase.id is not null and d.purchase_invoice_id = v_purchase.id
                -- La misma plata, o la pieza que faltó y ahora se descuenta.
                and case when d.kind = 'money' then v_kind = 'money' and (abs(d.amount - v_amount) <= 1 or (d.source = 'books' and (d.reason = 'overpaid') = (v_reason = 'overpaid')) or d.reason = v_reason and d.product_id is not distinct from v_product)
                         else d.product_id = v_product or (d.product_id is null and v_product is null and public.mail_fold_internal(d.item) = public.mail_fold_internal(v_item)) end))
     order by (d.message_id = v_message.id) desc, (d.kind = v_kind) desc, d.created_at limit 1 for update;
  end if;
  if v_due.id is null and exists (
      select 1 from public.supplier_dues d where d.tenant_id = r.tenant_id and d.supplier_id = r.supplier_id and d.message_id = v_message.id) then
    return jsonb_build_object('did', 'nada', 'why', 'ya_se_cerro');
  end if;

  if not p_write then
    return jsonb_strip_nulls(jsonb_build_object('did', case when v_due.id is null then 'nuevo' else 'completado' end, 'due', v_due.id, 'kind', v_kind, 'state', v_state, 'reason', v_reason, 'amount', v_amount, 'purchase', v_purchase.id, 'product', v_product));
  end if;
  if v_due.id is null then
    insert into public.supplier_dues (tenant_id, supplier_id, kind, state, reason, amount, item, quantity, product_id, purchase_invoice_id, conversation_id, message_id, quote, said_at, source)
    values (r.tenant_id, r.supplier_id, v_kind, v_state, v_reason, case when v_kind = 'money' then v_amount end, v_item, case when v_kind = 'goods' or v_product is not null then v_quantity end,
            v_product, v_purchase.id, r.conversation_id, v_message.id, v_quote, v_message.created_at, 'chat')
    returning * into v_due;
    return jsonb_strip_nulls(jsonb_build_object('did', 'nuevo', 'due', v_due.id, 'state', v_state, 'amount', v_amount));
  end if;
  -- Lo que ya debía no vuelve a ser un reclamo porque alguien lo recuerde.
  update public.supplier_dues d
     set kind = case when v_kind = 'money' and v_amount is null then d.kind else v_kind end,
         state = case when d.state = 'open' and (d.kind = 'goods' or d.amount is not null) then 'open' else v_state end,
         reason = case when v_reason = 'other' then d.reason else v_reason end,
         amount = case when v_kind = 'money' then coalesce(v_amount, d.amount) end,
         item = coalesce(v_item, d.item), quantity = case when v_kind = 'goods' or v_product is not null then coalesce(d.quantity, v_quantity) else d.quantity end,
         product_id = coalesce(d.product_id, v_product), purchase_invoice_id = coalesce(d.purchase_invoice_id, v_purchase.id),
         conversation_id = r.conversation_id, message_id = v_message.id, quote = v_quote, said_at = v_message.created_at, source = 'chat', updated_at = clock_timestamp()
   where d.id = v_due.id;
  return jsonb_strip_nulls(jsonb_build_object('did', 'completado', 'due', v_due.id, 'state', v_state, 'amount', v_amount));
end
$$;

create or replace function public.finish_supplier_chat_read(p_read_id uuid, p_result jsonb, p_usage jsonb, p_model text, p_cost_usd numeric, p_error_code text default null)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  r public.supplier_chat_reads%rowtype;
  v_item jsonb;
  v_did jsonb;
  v_found jsonb := '[]'::jsonb;
  v_wrote integer := 0;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'supplier-chat-read requiere service role' using errcode = '42501';
  end if;
  select * into r from public.supplier_chat_reads read where read.id = p_read_id and read.state = 'running' for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'not_running'); end if;
  if p_error_code is null then
    for v_item in select value from jsonb_array_elements(case when jsonb_typeof(p_result->'novedades') = 'array' then p_result->'novedades' else '[]'::jsonb end) limit 20
    loop
      -- Una cosa que no se pudo anotar no bota a las demás.
      begin
        v_did := public.supplier_chat_item_internal(r, v_item, r.mode = 'on');
      exception when others then
        v_did := jsonb_build_object('did', 'nada', 'why', left(sqlerrm, 160));
      end;
      if v_did->>'did' <> 'nada' then v_wrote := v_wrote + 1; end if;
      v_found := v_found || jsonb_build_object('said', v_item, 'did', v_did);
    end loop;
    if r.mode = 'on' and v_wrote > 0 then perform public.supplier_dues_settle_internal(r.tenant_id, r.supplier_id); end if;
  end if;
  update public.supplier_chat_reads read
     set state = case when p_error_code is null then 'done' else 'failed' end, error_code = left(p_error_code, 80), found = v_found,
         usage = coalesce(p_usage, '{}'::jsonb), model = left(p_model, 80), cost_usd = p_cost_usd, lease_until = null, finished_at = clock_timestamp()
   where read.id = r.id;
  if p_error_code is not null then perform public.chat_review_notify_failure_internal(r.tenant_id, left(p_error_code, 80)); end if;
  return jsonb_build_object('ok', true, 'found', jsonb_array_length(v_found), 'wrote', v_wrote);
end
$$;

-- 4. La misma pasada de los pedidos ------------------------------------------------------

do $pass$
declare
  source text := pg_get_functiondef('public.supplier_orders_settle_all_v1()'::regprocedure);
begin
  if source like '%dispatch_supplier_chat_reads%' then return; end if;
  if cardinality(string_to_array(source, '  return v_done;')) <> 2 then raise exception 'Revisar la pasada de los pedidos'; end if;
  execute replace(source, '  return v_done;', '  begin
    perform public.dispatch_supplier_chat_reads();
  exception when others then
    raise warning ''supplier_chat_reads error=%'', sqlerrm;
  end;
  return v_done;');
end
$pass$;

revoke all on function
  public.dispatch_supplier_chat_reads(uuid[], boolean, boolean, text, text), public.supplier_chat_purchases_internal(uuid, uuid),
  public.supplier_chat_item_internal(public.supplier_chat_reads, jsonb, boolean),
  public.redeem_supplier_chat_read(uuid, text), public.finish_supplier_chat_read(uuid, jsonb, jsonb, text, numeric, text)
  from public, anon, authenticated, service_role;
grant execute on function public.redeem_supplier_chat_read(uuid, text), public.finish_supplier_chat_read(uuid, jsonb, jsonb, text, numeric, text) to service_role;

comment on function public.dispatch_supplier_chat_reads(uuid[], boolean, boolean, text, text) is
  'Manda a leer los chats de proveedor con algo nuevo (chat-review). La llama supplier_orders_settle_all_v1; a mano, con las conversaciones.';
comment on function public.finish_supplier_chat_read(uuid, jsonb, jsonb, text, numeric, text) is
  'Comprueba lo que Claude leyó y lo anota en supplier_dues: la frase está en el mensaje, el monto se dijo o sale de la compra, y lo pagado de más lo muestra el banco.';
