-- Lo que contestó el proveedor al pedido (R-117, 2026-12-29).
--
-- El pedido sale del ERP por el chat y desde ese momento todo contaba como que venía,
-- aunque el proveedor contestara que tenía menos. Su respuesta es casi siempre una captura
-- de su sistema: código, producto, cantidad, precio y total. Quien compra la comparaba a
-- ojo con lo que había pedido, y a veces faltaba algo que nadie notaba hasta la factura.
--
-- Claude lee esa captura junto con el chat (`supplier_chat_read`) y la base decide:
--   * una cotización vale si es un mensaje del proveedor, sus líneas suman y su total es el
--     neto más el IVA; si no suma, no se anota nada;
--   * si cotizó menos unidades de las pedidas, viene eso y el resto vuelve a faltar; primero
--     se cubren los trabajos que esperan;
--   * lo que no aparece en la cotización se muestra para preguntarlo y no se da por agotado:
--     en noviembre faltaba una línea por descuido y llegó corregida a los cuatro minutos;
--   * «de ésa no me queda», dicho en palabras, sí la saca de lo que viene.
--
-- Una cotización no es una compra: aquí no nace ningún pedido. Eso lo hacen el correo, el
-- portal o la factura, como hasta ahora. Y lo pedido por chat sin que salga un comprobante
-- deja de contar a los siete días, no a los veintiuno.
--
-- Lo muestra el chat del proveedor (`supplier_dues_v1`, `quotes`) y «Hoy» le dice a quien
-- paga cuánto transferir. El interruptor es el del lector: `supplier_chat_reader`.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- 1. Dónde queda --------------------------------------------------------------------

create table if not exists public.supplier_quotes (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  -- El mensaje en que la mandó: una captura o el total dicho en palabras.
  message_id uuid not null,
  said_at timestamptz not null,
  quote_ref text check (length(quote_ref) between 1 and 40),
  net_amount numeric(12,2) check (net_amount > 0),
  total_amount numeric(12,2) not null check (total_amount > 0),
  -- code, description, quantity, unit, product_id (la ficha) y answers (lo pedido que contesta).
  lines jsonb not null default '[]'::jsonb check (jsonb_typeof(lines) = 'array'),
  dropped_at timestamptz,
  dropped_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint supplier_quotes_message unique (tenant_id, message_id)
);
alter table public.supplier_quotes enable row level security;
revoke all on table public.supplier_quotes from public, anon, authenticated;
create index if not exists supplier_quotes_latest_idx on public.supplier_quotes (tenant_id, supplier_id, said_at desc) where dropped_at is null;
comment on table public.supplier_quotes is 'Lo que un proveedor cotizó en el chat. No es una compra: se compara con lo pedido y se muestra en supplier_dues_v1.';

alter table public.stock_need_asks
  add column if not exists offered integer check (offered >= 0),
  add column if not exists answered_at timestamptz,
  add column if not exists answer_message_id uuid;
comment on column public.stock_need_asks.offered is 'Cuántas dijo el proveedor que manda. Nulo: no ha dicho.';

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''supplier_orders''';
begin
  if source like '%supplier_quotes%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''supplier_quotes''');
end
$policy$;

-- Quien tiene el chat abierto lo ve apenas se lee.
drop trigger if exists table_changes_broadcast_insert on public.supplier_quotes;
create trigger table_changes_broadcast_insert after insert on public.supplier_quotes
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.supplier_quotes;
create trigger table_changes_broadcast_update after update on public.supplier_quotes
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

-- 2. Lo pedido, y qué ficha es cada línea ----------------------------------------------

-- Lo que se le pidió por chat y todavía no llega a ser una compra, por producto. Dos
-- pedidos del mismo producto (uno para un trabajo y otro para la bodega) salieron en una
-- sola línea del mensaje y se contestan juntos.
create or replace function public.supplier_asked_internal(p_tenant_id uuid, p_supplier_id uuid, p_at timestamptz)
returns table (product_id uuid, quantity integer, asked_at timestamptz)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select a.product_id, sum(a.quantity)::integer, min(a.asked_at)
    from public.stock_need_asks a
   where a.tenant_id = p_tenant_id and a.supplier_id = p_supplier_id and a.product_id is not null
     and a.conversation_id is not null and a.paid_order_ref is null
     and a.asked_at <= p_at and a.asked_at > p_at - interval '21 days'
     -- Lo que sacó una persona no se le vuelve a preguntar.
     and (a.cancelled_at is null or a.offered = 0)
     and public.stock_need_ask_sent_internal(a.tenant_id, a.conversation_id, a.asked_at)
     and not exists (
       select 1 from public.supplier_orders so
        where so.tenant_id = a.tenant_id and so.supplier_id = a.supplier_id and so.ordered_at >= a.asked_at and so.ordered_at < p_at)
     and not exists (
       select 1 from public.purchase_invoices i
        where i.tenant_id = a.tenant_id and i.supplier_id = a.supplier_id and i.created_at >= a.asked_at and i.created_at < p_at
          and lower(coalesce(i.status, '')) not in ('draft', 'cancelled', 'canceled', 'void', 'voided'))
   group by a.product_id
$$;

-- La ficha de una línea del proveedor: por su código, por lo que ya se aprendió de él o por
-- el mismo nombre completo; sólo si es una.
create or replace function public.supplier_line_product_internal(p_tenant_id uuid, p_supplier_id uuid, p_code text, p_description text)
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  with bought as (
    select p.id from public.products p where p.tenant_id = p_tenant_id and p.supplier_id = p_supplier_id
    union
    select pil.product_id
      from public.purchase_invoices pi
      join public.purchase_invoice_lines pil on pil.tenant_id = pi.tenant_id and pil.purchase_invoice_id = pi.id and pil.product_id is not null
     where pi.tenant_id = p_tenant_id and pi.supplier_id = p_supplier_id
  ), sheets as (
    select coalesce(p.merged_into_product_id, p.id) as id, p.sku,
           case when p.supplier_id = p_supplier_id then nullif(btrim(p.supplier_code), '') end as code,
           btrim(regexp_replace(public.mail_fold_internal(p.name), '\s+', ' ', 'g')) as name
      from bought join public.products p on p.id = bought.id and p.tenant_id = p_tenant_id
  ), found as (
    select 1 as step, sheets.id from sheets where p_code is not null and p_code in (sheets.sku, sheets.code)
    union all
    select 2, coalesce(p.merged_into_product_id, p.id)
      from public.supplier_orders so
      join public.supplier_order_lines l on l.order_id = so.id and l.supplier_code = p_code and l.product_id is not null and not coalesce(l.source ? 'guess', false)
      join public.products p on p.id = l.product_id and p.tenant_id = p_tenant_id
     where so.tenant_id = p_tenant_id and so.supplier_id = p_supplier_id
    union all
    select 3, sheets.id from sheets
     where length(sheets.name) >= 10 and sheets.name = btrim(regexp_replace(public.mail_fold_internal(p_description), '\s+', ' ', 'g'))
  )
  select one.id from (select step, min(id::text)::uuid as id from found group by step having count(distinct id) = 1 order by step limit 1) one
$$;

-- 3. Lo que contestó, sobre lo pedido --------------------------------------------------

-- Cuántas manda de un producto. Primero las que esperan los trabajos. Devuelve cuántas
-- dejan de venir.
create or replace function public.supplier_answer_apply_internal(
  p_tenant_id uuid, p_supplier_id uuid, p_product_id uuid, p_units integer, p_message_id uuid, p_at timestamptz)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  a record;
  v_left integer := p_units;
  v_take integer;
  v_freed integer := 0;
begin
  if not exists (select 1 from public.supplier_asked_internal(p_tenant_id, p_supplier_id, p_at) asked where asked.product_id = p_product_id) then
    return 0;
  end if;
  for a in
    select ask.id, ask.quantity
      from public.stock_need_asks ask
     where ask.tenant_id = p_tenant_id and ask.supplier_id = p_supplier_id and ask.product_id = p_product_id
       and ask.conversation_id is not null and ask.paid_order_ref is null
       and ask.asked_at <= p_at and ask.asked_at > p_at - interval '21 days' and (ask.cancelled_at is null or ask.offered = 0)
     order by (exists (select 1 from public.supply_need_links link where link.ask_id = ask.id and link.undone_at is null)
               or exists (select 1 from public.stock_cart_lines c where c.tenant_id = p_tenant_id and c.ask_id = ask.id and c.kind = 'job')) desc,
              ask.asked_at, ask.quantity, ask.id
       for update of ask
  loop
    v_take := least(v_left, a.quantity);
    v_left := v_left - v_take;
    v_freed := v_freed + a.quantity - v_take;
    update public.stock_need_asks ask
       set offered = v_take, answered_at = p_at, answer_message_id = p_message_id,
           cancelled_at = case when v_take = 0 then coalesce(ask.cancelled_at, clock_timestamp()) end
     where ask.id = a.id;
    -- Lo que no tiene no vuelve a su carro: se busca de nuevo, en otro proveedor si se puede.
    update public.stock_cart_lines c
       set superseded = (v_take = 0), revision = c.revision + 1, updated_at = clock_timestamp()
     where c.tenant_id = p_tenant_id and c.ask_id = a.id and c.superseded is distinct from (v_take = 0);
  end loop;
  return v_freed;
end
$$;

-- Aplica una cotización, o la deshace si no correspondía.
create or replace function public.supplier_quote_apply_internal(p_quote public.supplier_quotes, p_undo boolean default false)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  a record;
  v_freed integer := 0;
begin
  if p_undo then
    update public.stock_cart_lines c
       set superseded = false, revision = c.revision + 1, updated_at = clock_timestamp()
     where c.tenant_id = p_quote.tenant_id and c.superseded and c.ask_id in (
       select ask.id from public.stock_need_asks ask
        where ask.tenant_id = p_quote.tenant_id and ask.answer_message_id = p_quote.message_id and ask.offered = 0);
    update public.stock_need_asks ask
       set cancelled_at = case when ask.offered = 0 then null else ask.cancelled_at end, offered = null, answered_at = null, answer_message_id = null
     where ask.tenant_id = p_quote.tenant_id and ask.answer_message_id = p_quote.message_id;
    return 0;
  end if;
  for a in
    select asked.product_id, sum(line.quantity)::integer as units
      from public.supplier_asked_internal(p_quote.tenant_id, p_quote.supplier_id, p_quote.said_at) asked
      join jsonb_to_recordset(p_quote.lines) line(quantity numeric, product_id uuid, answers uuid)
        on asked.product_id = coalesce(line.answers, line.product_id)
     group by asked.product_id
  loop
    v_freed := v_freed + public.supplier_answer_apply_internal(p_quote.tenant_id, p_quote.supplier_id, a.product_id, a.units, p_quote.message_id, p_quote.said_at);
  end loop;
  return v_freed;
end
$$;

-- 4. Lo que lee Claude, juzgado ----------------------------------------------------------

create or replace function public.supplier_chat_quote_internal(r public.supplier_chat_reads, p_item jsonb, p_write boolean)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_message public.messages%rowtype;
  v_ref text := nullif(left(regexp_replace(coalesce(p_item->>'numero', ''), '[^0-9A-Za-z-]', '', 'g'), 40), '');
  v_net numeric := nullif(public.clp_round(public.tax_number_internal(p_item->>'neto')), 0);
  v_subtotal numeric := nullif(public.clp_round(public.tax_number_internal(p_item->>'subtotal')), 0);
  v_tax numeric := coalesce(public.clp_round(public.tax_number_internal(p_item->>'iva')), 0);
  v_total numeric := nullif(public.clp_round(public.tax_number_internal(p_item->>'total')), 0);
  v_lines jsonb;
  v_sum numeric;
  v_count integer;
  v_wrong integer;
  v_quote public.supplier_quotes%rowtype;
  v_freed integer;
begin
  if coalesce(p_item->>'clase', '') <> 'cotizacion' then
    return jsonb_build_object('did', 'nada', 'why', 'es_' || coalesce(nullif(left(p_item->>'clase', 20), ''), 'otra_cosa'));
  end if;
  select m.* into v_message from public.messages m
   where m.tenant_id = r.tenant_id and m.conversation_id = r.conversation_id and m.message_direction = 'inbound' and m.type in ('image', 'file')
     and m.message_sequence = public.tax_number_internal(p_item->>'mensaje')::bigint and m.message_sequence <= r.to_sequence;
  if not found then return jsonb_build_object('did', 'nada', 'why', 'no_es_su_mensaje'); end if;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('code', x.code, 'description', x.description, 'quantity', x.quantity, 'unit', x.unit,
           'product_id', x.product_id, 'answers', x.answers)) order by x.ord),
         sum(x.amount), count(*), count(*) filter (where x.bad)
    into v_lines, v_sum, v_count, v_wrong
    from (
      select l.ord, l.code, l.description, l.quantity, l.unit, l.amount,
             l.description is null or coalesce(l.quantity, 0) <= 0 or l.quantity <> trunc(l.quantity) or coalesce(l.amount, 0) <= 0
               or coalesce(abs(l.quantity * l.unit - l.amount) > greatest(l.quantity, l.amount * 0.02), true) as bad,
             public.supplier_line_product_internal(r.tenant_id, r.supplier_id, l.code, l.description) as product_id,
             (select asked.product_id from public.supplier_asked_internal(r.tenant_id, r.supplier_id, v_message.created_at) asked
               where left(asked.product_id::text, 8) = l.asked limit 1) as answers
        from (
          select e.ord, nullif(left(btrim(e.l->>'codigo'), 60), '') as code, nullif(left(btrim(e.l->>'producto'), 300), '') as description,
                 public.tax_number_internal(e.l->>'cantidad') as quantity, public.tax_number_internal(e.l->>'precio') as unit,
                 coalesce(nullif(public.tax_number_internal(e.l->>'total'), 0), public.tax_number_internal(e.l->>'cantidad') * public.tax_number_internal(e.l->>'precio')) as amount,
                 nullif(btrim(e.l->>'pedido'), '') as asked
            from jsonb_array_elements(case when jsonb_typeof(p_item->'lineas') = 'array' then p_item->'lineas' else '[]'::jsonb end) with ordinality e(l, ord)
           limit 120) l) x;
  -- Sin que sume, no se sabe si se leyó entera.
  if coalesce(v_count, 0) = 0 or v_wrong > 0 or v_net is null or v_total is null
     or abs(v_sum - coalesce(v_subtotal, v_net)) > greatest(5, v_count)
     or v_net not between coalesce(v_subtotal, v_net) * 0.4 and coalesce(v_subtotal, v_net) * 1.5
     or abs(v_net + v_tax - v_total) > 5 or (v_tax <> 0 and abs(v_tax - v_net * 0.19) > 5) or v_total not between 500 and 20000000 then
    return jsonb_strip_nulls(jsonb_build_object('did', 'nada', 'why', 'no_suma', 'lines', v_count, 'wrong', nullif(v_wrong, 0), 'sum', v_sum, 'total', v_total));
  end if;
  if not p_write then
    return jsonb_strip_nulls(jsonb_build_object('did', 'cotizo', 'ref', v_ref, 'total', v_total, 'lines', v_lines));
  end if;

  insert into public.supplier_quotes as q (tenant_id, supplier_id, conversation_id, message_id, said_at, quote_ref, net_amount, total_amount, lines)
  values (r.tenant_id, r.supplier_id, r.conversation_id, v_message.id, v_message.created_at, v_ref, v_net, v_total, v_lines)
  on conflict (tenant_id, message_id) do update
    set quote_ref = excluded.quote_ref, net_amount = excluded.net_amount, total_amount = excluded.total_amount, lines = excluded.lines, updated_at = clock_timestamp()
  returning q.* into v_quote;
  if v_quote.dropped_at is not null then return jsonb_build_object('did', 'nada', 'why', 'ya_se_descarto', 'quote', v_quote.id); end if;
  v_freed := public.supplier_quote_apply_internal(v_quote);
  return jsonb_strip_nulls(jsonb_build_object('did', 'cotizo', 'quote', v_quote.id, 'ref', v_ref, 'total', v_total, 'lines', v_count, 'freed', nullif(v_freed, 0)));
end
$$;

-- «De ésa no me queda», «te puedo mandar cinco».
create or replace function public.supplier_chat_answer_internal(r public.supplier_chat_reads, p_item jsonb, p_write boolean)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_units integer := public.tax_number_internal(p_item->>'manda')::integer;
  v_folded text := btrim(regexp_replace(public.unaccent(lower(coalesce(p_item->>'cita', ''))), '[^a-z0-9$]+', ' ', 'g'));
  v_message public.messages%rowtype;
  v_asked record;
  v_freed integer := 0;
begin
  if v_units is null or v_units < 0 or not coalesce((p_item->>'seguro')::boolean, false) then
    return jsonb_build_object('did', 'nada', 'why', 'no_es_seguro');
  end if;
  -- La frase tiene que estar, tal cual, en un mensaje suyo que no se había leído.
  select m.* into v_message
    from public.messages m
    left join lateral (select x.text from public.message_transcripts x where x.message_id = m.id and x.tenant_id = m.tenant_id and x.state = 'done' limit 1) t on true
   where m.tenant_id = r.tenant_id and m.conversation_id = r.conversation_id and m.message_direction = 'inbound'
     and m.message_sequence > r.from_sequence and m.message_sequence <= r.to_sequence
     and m.message_sequence::text in (select jsonb_array_elements_text(case when jsonb_typeof(p_item->'mensajes') = 'array' then p_item->'mensajes' else '[]'::jsonb end))
     and length(v_folded) >= 2
     and position(v_folded in btrim(regexp_replace(public.unaccent(lower(concat_ws(' ', m.content, t.text))), '[^a-z0-9$]+', ' ', 'g'))) > 0
   order by m.message_sequence desc limit 1;
  if not found then return jsonb_build_object('did', 'nada', 'why', 'la_frase_no_esta'); end if;
  select asked.* into v_asked from public.supplier_asked_internal(r.tenant_id, r.supplier_id, v_message.created_at) asked
   where left(asked.product_id::text, 8) = btrim(coalesce(p_item->>'pedido', '')) limit 1;
  if not found then return jsonb_build_object('did', 'nada', 'why', 'no_se_pidio'); end if;
  if p_write then
    v_freed := public.supplier_answer_apply_internal(r.tenant_id, r.supplier_id, v_asked.product_id, v_units, v_message.id, v_message.created_at);
  end if;
  return jsonb_strip_nulls(jsonb_build_object('did', 'contesto', 'product', v_asked.product_id, 'asked', v_asked.quantity, 'sends', least(v_units, v_asked.quantity), 'freed', nullif(v_freed, 0)));
end
$$;

-- «El total a transferir es $180.500», sin decir de qué.
create or replace function public.supplier_chat_total_internal(r public.supplier_chat_reads, p_item jsonb, p_write boolean)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_amount numeric := nullif(public.clp_round(public.tax_number_internal(p_item->>'monto')), 0);
  v_message public.messages%rowtype;
  v_quote public.supplier_quotes%rowtype;
begin
  if v_amount is null then return jsonb_build_object('did', 'nada', 'why', 'nadie_lo_dijo'); end if;
  select m.* into v_message from public.messages m
   where m.tenant_id = r.tenant_id and m.conversation_id = r.conversation_id and m.message_direction = 'inbound'
     and m.message_sequence > r.from_sequence and m.message_sequence <= r.to_sequence
     and m.message_sequence = public.tax_number_internal(p_item->>'mensaje')::bigint
     and regexp_replace(coalesce(m.content, ''), '(?<=\d)[.,](?=\d{3})', '', 'g') ~ ('(^|\D)' || v_amount::bigint || '(\D|$)');
  if not found then return jsonb_build_object('did', 'nada', 'why', 'nadie_lo_dijo'); end if;
  if exists (select 1 from public.supplier_quotes q
              where q.tenant_id = r.tenant_id and q.supplier_id = r.supplier_id and q.dropped_at is null and q.message_id <> v_message.id
                and abs(q.total_amount - v_amount) <= 1 and q.said_at between v_message.created_at - interval '7 days' and v_message.created_at) then
    return jsonb_build_object('did', 'nada', 'why', 'ya_estaba');
  end if;
  -- Tiene que haber algo pedido de qué hablar.
  if not exists (select 1 from public.supplier_asked_internal(r.tenant_id, r.supplier_id, v_message.created_at))
     and not exists (
       select 1 from public.supplier_orders so
        where so.tenant_id = r.tenant_id and so.supplier_id = r.supplier_id and so.closed_at is null
          and so.ordered_at between v_message.created_at - interval '15 days' and v_message.created_at) then
    return jsonb_build_object('did', 'nada', 'why', 'nada_pedido');
  end if;
  if p_write then
    insert into public.supplier_quotes as q (tenant_id, supplier_id, conversation_id, message_id, said_at, total_amount)
    values (r.tenant_id, r.supplier_id, r.conversation_id, v_message.id, v_message.created_at, v_amount)
    on conflict (tenant_id, message_id) do update set updated_at = clock_timestamp()
    returning q.* into v_quote;
  end if;
  return jsonb_strip_nulls(jsonb_build_object('did', 'pidio_transferir', 'total', v_amount, 'quote', v_quote.id));
end
$$;

-- 5. El lector ve las capturas y lo pedido ------------------------------------------------

do $patch$
declare
  v_edit record;
  v_source text;
begin
  for v_edit in
    select * from (values
      (1, 'public.redeem_supplier_chat_read(uuid,text)',
       'return jsonb_build_object(''modelo'', r.asked_model, ''hechos'', jsonb_strip_nulls(jsonb_build_object(',
       'return jsonb_build_object(''modelo'', r.asked_model,
    -- Las capturas que mandó el proveedor, para mirarlas. Un catálogo no es una respuesta.
    ''adjuntos'', coalesce((
      select jsonb_agg(jsonb_build_object(''n'', seen.message_sequence, ''bucket'', seen.metadata->>''storage_bucket'', ''path'', seen.metadata->>''storage_path'', ''archivo'', seen.metadata->>''filename'') order by seen.message_sequence)
        from (select m.message_sequence, m.metadata from public.messages m
               where m.tenant_id = r.tenant_id and m.conversation_id = r.conversation_id and m.message_direction = ''inbound'' and m.type in (''image'', ''file'')
                 and m.message_sequence > r.from_sequence and m.message_sequence <= r.to_sequence
                 and m.metadata->>''storage_path'' is not null
                 and case when m.metadata->>''filename'' ~* ''\.pdf$'' then coalesce(public.tax_number_internal(m.metadata->>''size_bytes''), 0) between 1 and 400000
                          else m.metadata->>''filename'' ~* ''\.(jpe?g|png|webp)$'' and coalesce(public.tax_number_internal(m.metadata->>''size_bytes''), 0) between 1 and 4000000 end
               order by m.message_sequence desc limit 6) seen), ''[]''::jsonb),
    ''hechos'', jsonb_strip_nulls(jsonb_build_object('),
      (2, 'public.redeem_supplier_chat_read(uuid,text)',
       '''pedidos'', (',
       '''pedido_por_chat'', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               ''id'', left(asked.product_id::text, 8), ''producto'', p.name, ''codigo'', coalesce(nullif(btrim(p.supplier_code), ''''), p.sku),
               ''cantidad'', asked.quantity, ''pedido'', public.chat_review_stamp_internal(asked.asked_at))) order by asked.asked_at, p.name)
        from public.supplier_asked_internal(r.tenant_id, r.supplier_id, clock_timestamp()) asked
        join public.products p on p.id = asked.product_id and p.tenant_id = r.tenant_id),
    ''pedidos'', ('),
      (3, 'public.finish_supplier_chat_read(uuid,jsonb,jsonb,text,numeric,text)',
       '  v_wrote integer := 0;',
       '  v_wrote integer := 0;
  v_one record;'),
      (4, 'public.finish_supplier_chat_read(uuid,jsonb,jsonb,text,numeric,text)',
       '    if r.mode = ''on'' and v_wrote > 0 then perform public.supplier_dues_settle_internal(r.tenant_id, r.supplier_id); end if;',
       '    if r.mode = ''on'' and v_wrote > 0 then perform public.supplier_dues_settle_internal(r.tenant_id, r.supplier_id); end if;
    -- Lo que contestó al pedido (20261229150000). La última captura manda.
    for v_one in
      select 1 as turn, d.value as item, public.tax_number_internal(d.value->>''mensaje'') as at from jsonb_array_elements(case when jsonb_typeof(p_result->''documentos'') = ''array'' then p_result->''documentos'' else ''[]''::jsonb end) d
      union all
      select 2, a.value, null from jsonb_array_elements(case when jsonb_typeof(p_result->''respuestas'') = ''array'' then p_result->''respuestas'' else ''[]''::jsonb end) a
      union all
      select 3, p_result->''a_transferir'', null where jsonb_typeof(p_result->''a_transferir'') = ''object'' and coalesce(public.tax_number_internal(p_result#>>''{a_transferir,monto}''), 0) > 0
      order by 1, 3 limit 60
    loop
      begin
        v_did := case v_one.turn when 1 then public.supplier_chat_quote_internal(r, v_one.item, r.mode = ''on'')
                                 when 2 then public.supplier_chat_answer_internal(r, v_one.item, r.mode = ''on'')
                                 else public.supplier_chat_total_internal(r, v_one.item, r.mode = ''on'') end;
      exception when others then
        v_did := jsonb_build_object(''did'', ''nada'', ''why'', left(sqlerrm, 160));
      end;
      if v_did->>''did'' <> ''nada'' then v_wrote := v_wrote + 1; end if;
      v_found := v_found || jsonb_build_object(''said'', v_one.item, ''did'', v_did);
    end loop;'),
      -- 6. Lo que viene es lo que dijo que manda, y a los siete días sin comprobante se olvida.
      (5, 'public.stock_need_asks_open_internal(uuid)',
       'select a.id, a.supplier_id, a.product_id, a.need_key, a.quantity, a.asked_at
    from (select ask.*,',
       'select a.id, a.supplier_id, a.product_id, a.need_key, coalesce(a.offered, a.quantity), a.asked_at
    from (select ask.*,'),
      (6, 'public.stock_need_asks_open_internal(uuid)',
       'where ask.tenant_id = p_tenant_id and ask.cancelled_at is null and ask.paid_order_ref is null',
       'where ask.tenant_id = p_tenant_id and ask.cancelled_at is null and ask.paid_order_ref is null
             and coalesce(ask.offered, 1) > 0'),
      (7, 'public.stock_need_asks_open_internal(uuid)',
       'case when ask.conversation_id is null then interval ''60 days'' else interval ''21 days'' end',
       'case when ask.conversation_id is null then interval ''60 days''
                  -- Sin que salga un comprobante, a la semana ya no se compró.
                  when ask.asked_at > clock_timestamp() - interval ''7 days'' then interval ''7 days''
                  when exists (select 1 from public.messages proof
                                where proof.tenant_id = ask.tenant_id and proof.conversation_id = ask.conversation_id and proof.message_direction = ''outbound''
                                  and proof.type in (''image'', ''file'') and proof.created_at > ask.asked_at) then interval ''21 days''
                  else interval ''7 days'' end'),
      -- 7. Lo que ese proveedor no tenía se propone primero en otro que lo venda.
      (9, 'public.stock_need_position_internal(uuid)',
       '''supplier_id'', supplier.id, ''supplier'', supplier.name, ''ali'', offers.offer)) end as buy',
       '''supplier_id'', supplier.id, ''supplier'', supplier.name, ''ali'', offers.offer, ''out_on'', refused.day)) end as buy'),
      (8, 'public.stock_need_position_internal(uuid)',
       'and public.stock_cart_ali_internal(supplier.website, supplier.name)
     where member.tenant_id = p_tenant_id
     order by member.need_key, (member.bought_on > current_date - 540) desc nulls last,',
       'and public.stock_cart_ali_internal(supplier.website, supplier.name)
      left join lateral (
        select max(said.answered_at)::date as day from public.stock_need_asks said
         where said.tenant_id = p_tenant_id and said.product_id = member.product_id and said.supplier_id = member.supplier_id
           and said.offered < said.quantity and said.answered_at > clock_timestamp() - interval ''21 days''
           and (member.bought_on is null or member.bought_on <= said.answered_at::date)) refused on true
     where member.tenant_id = p_tenant_id
     order by member.need_key, (member.bought_on > current_date - 540 and refused.day is null) desc nulls last, (member.bought_on > current_date - 540) desc nulls last,')
    ) as t(turn, fn, old, new)
     order by turn
  loop
    v_source := pg_get_functiondef(v_edit.fn::regprocedure);
    if cardinality(string_to_array(v_source, v_edit.old)) <> 2 then
      raise exception 'Revisar % (%): %', v_edit.fn, v_edit.turn, left(v_edit.old, 80);
    end if;
    execute replace(v_source, v_edit.old, v_edit.new);
  end loop;
end
$patch$;

-- 8. Lo que se muestra ------------------------------------------------------------------------

-- La última cotización de cada proveedor mientras sirve: hasta que llega su factura, o una
-- semana si nadie la pagó. Ya pagada y sin diferencias, no hay nada que mirar.
create or replace function public.supplier_quotes_rows_internal(p_tenant_id uuid, p_supplier_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  with latest as (
    select distinct on (q.supplier_id) q.*,
           exists (select 1 from public.messages proof
                    where proof.tenant_id = q.tenant_id and proof.conversation_id = q.conversation_id and proof.message_direction = 'outbound'
                      and proof.type in ('image', 'file') and proof.created_at > q.said_at) as paid
      from public.supplier_quotes q
     where q.tenant_id = p_tenant_id and (p_supplier_id is null or q.supplier_id = p_supplier_id) and q.dropped_at is null
       and q.said_at > clock_timestamp() - interval '15 days'
     order by q.supplier_id, q.said_at desc, q.created_at desc
  ), live as (
    select latest.* from latest
     where (latest.paid or latest.said_at > clock_timestamp() - interval '7 days')
       and not exists (select 1 from public.supplier_order_events e
                        where e.tenant_id = latest.tenant_id and e.supplier_id = latest.supplier_id and e.kind in ('invoiced', 'shipped', 'registered', 'received')
                          and e.occurred_at > latest.said_at)
       and not exists (select 1 from public.purchase_invoices pi
                        where pi.tenant_id = latest.tenant_id and pi.supplier_id = latest.supplier_id and pi.created_at > latest.said_at
                          and pi.status not in ('draft', 'cancelled'))
  ), basis as (
    -- Contra qué se compara: lo pedido por el chat o, si se pidió en su sitio o por correo, ese pedido.
    select live.id as quote_id, so.id as order_id, so.total_amount as order_total
      from live
      left join lateral (
        select o.* from public.supplier_orders o
         where o.tenant_id = live.tenant_id and o.supplier_id = live.supplier_id and o.closed_at is null and o.lines_state = 'ok'
           and o.ordered_at between live.said_at - interval '15 days' and live.said_at + interval '5 minutes'
           and not exists (select 1 from public.supplier_asked_internal(live.tenant_id, live.supplier_id, live.said_at))
         order by o.ordered_at desc limit 1) so on true
  ), wanted as (
    select live.id as quote_id, asked.product_id, null::text as code, null::text as said, asked.quantity::numeric as quantity
      from live cross join lateral public.supplier_asked_internal(live.tenant_id, live.supplier_id, live.said_at) asked
    union all
    select basis.quote_id, l.product_id, l.supplier_code, l.description, l.quantity
      from basis join public.supplier_order_lines l on l.order_id = basis.order_id
  ), wants as (
    select row_number() over (order by wanted.quote_id, wanted.product_id, wanted.code, wanted.said) as n, wanted.quote_id, wanted.product_id, wanted.code,
           coalesce(nullif(btrim(p.website_name), ''), p.name, wanted.said) as name, wanted.said, wanted.quantity
      from wanted left join public.products p on p.id = wanted.product_id and p.tenant_id = p_tenant_id
  ), offers as (
    select live.id as quote_id, e.ord, nullif(e.l->>'code', '') as code, e.l->>'description' as description, (e.l->>'quantity')::numeric as quantity, (e.l->>'unit')::numeric as unit,
           (e.l->>'product_id')::uuid as product_id, coalesce((e.l->>'answers')::uuid, (e.l->>'product_id')::uuid) as answers
      from live cross join lateral jsonb_array_elements(live.lines) with ordinality e(l, ord)
  ), paired as (
    select offers.*, (
             select wants.n from wants
              where wants.quote_id = offers.quote_id
                and (wants.product_id = offers.answers or wants.code = offers.code
                     or public.mail_fold_internal(wants.said) = public.mail_fold_internal(offers.description))
              order by (wants.product_id = offers.answers) desc nulls last, wants.n limit 1) as n
      from offers
  ), got as (
    select wants.n, wants.quote_id, wants.name, wants.quantity, coalesce(sum(paired.quantity), 0) as offered
      from wants left join paired on paired.n = wants.n
     group by wants.n, wants.quote_id, wants.name, wants.quantity
  ), raised as (
    select offers.quote_id, offers.ord, coalesce(nullif(btrim(p.website_name), ''), p.name, offers.description) as name, prev.unit_net as was, offers.unit as now
      from offers
      join live on live.id = offers.quote_id
      left join public.products p on p.id = offers.product_id and p.tenant_id = p_tenant_id
      join lateral (
        -- El precio de lista de la última vez que ese proveedor lo facturó.
        select l.unit_net from public.supplier_orders so join public.supplier_order_lines l on l.order_id = so.id
         where so.tenant_id = p_tenant_id and so.supplier_id = live.supplier_id and so.ordered_at < live.said_at - interval '1 day' and l.unit_net > 0
           and (l.supplier_code = offers.code or l.product_id = offers.product_id)
         order by so.ordered_at desc limit 1) prev on true
     where offers.unit >= prev.unit_net * 1.03 and offers.unit - prev.unit_net >= 20
  ), said as (
    select live.said_at, live.supplier_id, live.paid,
           (select count(*) from got where got.quote_id = live.id and got.offered < got.quantity and live.lines <> '[]'::jsonb) as gaps,
           jsonb_strip_nulls(jsonb_build_object(
             'id', live.id, 'supplier_id', live.supplier_id, 'supplier', s.name, 'ref', live.quote_ref, 'at', live.said_at, 'total', live.total_amount, 'net', live.net_amount,
             'chat', live.conversation_id, 'message', live.message_id, 'paid', case when live.paid then true end,
             'order_total', basis.order_total,
             'detailed', case when live.lines <> '[]'::jsonb then true end,
             'asked', nullif((select count(*) from wants where wants.quote_id = live.id), 0),
             'missing', case when live.lines <> '[]'::jsonb then (
               select jsonb_agg(jsonb_build_object('name', got.name, 'quantity', got.quantity::integer) order by got.n) from got where got.quote_id = live.id and got.offered = 0) end,
             'less', case when live.lines <> '[]'::jsonb then (
               select jsonb_agg(jsonb_build_object('name', got.name, 'asked', got.quantity::integer, 'quantity', got.offered::integer) order by got.n)
                 from got where got.quote_id = live.id and got.offered > 0 and got.offered < got.quantity) end,
             'extra', case when exists (select 1 from wants where wants.quote_id = live.id) then (
               select jsonb_agg(jsonb_build_object('name', paired.description, 'quantity', paired.quantity::integer) order by paired.ord) from paired where paired.quote_id = live.id and paired.n is null) end,
             'raised', (select jsonb_agg(jsonb_build_object('name', raised.name, 'was', raised.was, 'now', raised.now) order by raised.ord) from raised where raised.quote_id = live.id))) as data
      from live
      join basis on basis.quote_id = live.id
      join public.suppliers s on s.id = live.supplier_id and s.tenant_id = live.tenant_id
  )
  select coalesce(jsonb_agg(said.data order by said.said_at desc), '[]'::jsonb) from said where not said.paid or said.gaps > 0
$$;

do $patch$
declare
  v_edit record;
  v_source text;
begin
  for v_edit in
    select * from (values
      (1, 'public.supplier_dues_v1(uuid)',
       '''dues'', public.supplier_dues_rows_internal(v_tenant, p_supplier_id),',
       '''dues'', public.supplier_dues_rows_internal(v_tenant, p_supplier_id),
    ''quotes'', nullif(public.supplier_quotes_rows_internal(v_tenant, p_supplier_id), ''[]''::jsonb),'),
      -- Quien paga ve cuánto transferir apenas lo cotizan. En cuanto sale un archivo por ese
      -- chat se da por hecho: pedirlo dos veces sería pagarlo dos veces.
      (2, 'public.agent_today_orders_internal(uuid,uuid,timestamp with time zone)',
       '  union all
  -- Un pedido pagado en la web: prepararlo o entregarlo.',
       '  union all
  -- Lo mismo con lo que cotizó un proveedor en su chat (20261229150000).
  select ''quote:'' || (q.value->>''id'') || '':pay'', ''order_pay'', ''first'', ''owner'', 1::numeric, (q.value->>''at'')::timestamptz, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           ''conversation_id'', q.value->>''chat'',
           ''chat'', jsonb_build_object(''text'', ''Cotización'' || coalesce('' '' || (q.value->>''ref''), ''''), ''at'', q.value->>''at'', ''from_customer'', true, ''channel'', ''whatsapp''),
           ''order'', jsonb_build_object(
             ''id'', q.value->>''id'', ''supplier'', q.value->>''supplier'', ''ref'', q.value->>''ref'', ''state'', ''ordered'', ''ordered_at'', q.value->>''at'', ''total'', (q.value->>''total'')::numeric)))
    from jsonb_array_elements(public.supplier_quotes_rows_internal(p_tenant_id, null)) q
   where not coalesce((q.value->>''paid'')::boolean, false)
     and not exists (
       select 1 from orders where orders.o->>''supplier_id'' = q.value->>''supplier_id'' and abs((orders.o->>''total'')::numeric - (q.value->>''total'')::numeric) <= 5)

  union all
  -- Un pedido pagado en la web: prepararlo o entregarlo.')
    ) as t(turn, fn, old, new)
     order by turn
  loop
    v_source := pg_get_functiondef(v_edit.fn::regprocedure);
    if cardinality(string_to_array(v_source, v_edit.old)) <> 2 then
      raise exception 'Revisar % (%): %', v_edit.fn, v_edit.turn, left(v_edit.old, 80);
    end if;
    execute replace(v_source, v_edit.old, v_edit.new);
  end loop;
end
$patch$;

-- «No corresponde»: se leyó mal, o no era para esto. Lo pedido queda como antes.
create or replace function public.supplier_quote_drop_v1(p_quote_id uuid, p_back boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_quote public.supplier_quotes%rowtype;
  v_supplier uuid;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_quotes_forbidden' using errcode = '42501';
  end if;
  update public.supplier_quotes q
     set dropped_at = case when p_back then null else coalesce(q.dropped_at, clock_timestamp()) end,
         dropped_by = case when p_back then null else auth.uid() end, updated_at = clock_timestamp()
   where q.id = p_quote_id and q.tenant_id = v_tenant
  returning q.* into v_quote;
  if v_quote.id is null then raise exception 'supplier_quote_not_found' using errcode = 'P0002'; end if;
  v_supplier := v_quote.supplier_id;
  perform public.supplier_quote_apply_internal(v_quote, not p_back);
  -- Vuelve a valer la que mandó antes.
  if not p_back then
    for v_quote in
      select q.* from public.supplier_quotes q
       where q.tenant_id = v_tenant and q.supplier_id = v_supplier and q.dropped_at is null and q.said_at > clock_timestamp() - interval '7 days'
       order by q.said_at
    loop
      perform public.supplier_quote_apply_internal(v_quote);
    end loop;
  end if;
  return jsonb_build_object('quotes', public.supplier_quotes_rows_internal(v_tenant, v_supplier));
end
$$;

-- 9. Quién puede ---------------------------------------------------------------------------------

revoke all on function public.supplier_asked_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.supplier_line_product_internal(uuid, uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.supplier_answer_apply_internal(uuid, uuid, uuid, integer, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.supplier_quote_apply_internal(public.supplier_quotes, boolean) from public, anon, authenticated, service_role;
revoke all on function public.supplier_chat_quote_internal(public.supplier_chat_reads, jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.supplier_chat_answer_internal(public.supplier_chat_reads, jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.supplier_chat_total_internal(public.supplier_chat_reads, jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.supplier_quotes_rows_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.supplier_quote_drop_v1(uuid, boolean) from public, anon, authenticated, service_role;
grant execute on function public.supplier_quote_drop_v1(uuid, boolean) to authenticated;

comment on function public.supplier_quotes_rows_internal(uuid, uuid) is
  'La última cotización de cada proveedor en su chat, comparada con lo pedido: qué falta, qué viene en menor cantidad y qué subió (20261229150000).';

commit;
