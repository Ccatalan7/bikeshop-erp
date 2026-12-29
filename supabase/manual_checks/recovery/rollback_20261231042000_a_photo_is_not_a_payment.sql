-- Vuelta atrás de 20261231042000: una imagen vuelve a dar por pagada una cotización. Lo anotado no se toca; sólo se
-- pierde con qué mensaje se mandó el comprobante.
begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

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

select pg_temp.patch_function('public.agent_today_line_internal(text, jsonb, timestamptz, text)', jsonb_build_array(
  jsonb_build_array(
$b$      when 'order_pay' then 'Transferir a ' || supplier
      when 'order_note' then 'Anotar lo transferido a ' || supplier || ' (salió una imagen por su chat, ¿es el comprobante?)'
$b$,
$a$      when 'order_pay' then 'Transferir a ' || supplier
$a$)));

select pg_temp.patch_function('public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array(
$b$  elsif p_kind = 'order_note' then
    -- La plata ya salió y los libros no lo saben: es un toque.
    v_why := v_why || jsonb_build_object('c', 'unrecorded', 'p', 34, 'at', p_data#>>'{proof,at}');
  elsif p_kind = 'freight_pay' then
$b$,
$a$  elsif p_kind = 'freight_pay' then
$a$)));

select pg_temp.patch_function('public.supplier_advance_json_internal(public.supplier_advances)', jsonb_build_array(
  jsonb_build_array(
$b$    'proof', case when (p_advance).proof_file_id is not null then jsonb_build_object('file_id', (p_advance).proof_file_id) end,
    'sent', (select jsonb_build_object('id', sent.id, 'at', sent.created_at) from public.messages sent
              where sent.id = (p_advance).proof_message_id and sent.tenant_id = (p_advance).tenant_id),
$b$,
$a$    'proof', case when (p_advance).proof_file_id is not null then jsonb_build_object('file_id', (p_advance).proof_file_id) end,
$a$)));

select pg_temp.patch_function('public.supplier_transfer_note_v1(text, text, numeric, date, text, uuid[], uuid, boolean)', jsonb_build_array(
  jsonb_build_array(
$b$          p_amount, v_dues, p_paid_on, p_source, v_entry, p_proof_file_id, v_sent, v_key, v_actor)$b$,
$a$          p_amount, v_dues, p_paid_on, p_source, v_entry, p_proof_file_id, v_key, v_actor)$a$),
  jsonb_build_array(
$b$journal_entry_id, proof_file_id, proof_message_id, operation_key, created_by)$b$,
$a$journal_entry_id, proof_file_id, operation_key, created_by)$a$),
  jsonb_build_array(
$b$  -- Se anota por la imagen que ya salió: ése es el comprobante.
  if split_part(p_key, ':', 3) = 'note' and p_proof_file_id is null then
    select proof.message_id into v_sent from (
        select q.conversation_id, q.said_at from public.supplier_quotes q where v_kind = 'quote' and q.id = v_ref and q.tenant_id = v_tenant
        union all
        select (public.supplier_order_chat_internal(v_tenant, v_supplier)->>'conversation_id')::uuid, so.ordered_at
          from public.supplier_orders so where v_kind = 'order' and so.id = v_ref and so.tenant_id = v_tenant) asked
      cross join lateral public.supplier_proof_internal(v_tenant, asked.conversation_id, asked.said_at, v_kind || ':' || v_ref) proof;
  end if;

  v_title := left(case p_source when$b$,
$a$  v_title := left(case p_source when$a$),
  jsonb_build_array(
$b$  v_purchase uuid;
  v_paid jsonb;
  v_sent uuid;
begin
$b$,
$a$  v_purchase uuid;
  v_paid jsonb;
begin
$a$)));

select pg_temp.patch_function('public.supplier_transfer_sheet_v1(text)', jsonb_build_array(
  jsonb_build_array(
$b$    'asked_at', v_asked_at,
    'proof', case when v_proof.id is not null then jsonb_strip_nulls(jsonb_build_object('id', v_proof.id, 'at', v_proof.created_at, 'type', v_proof.type,
        'media', (select jsonb_object_agg(kept.key, kept.value) from jsonb_each(v_proof.metadata) kept
                   where kept.key in ('attachment_id', 'attachment_access', 'storage_bucket', 'storage_path', 'filename', 'extension', 'content_type', 'whatsapp_media_id')))) end,
$b$,
$a$    'asked_at', v_asked_at,
$a$),
  jsonb_build_array(
$b$   order by advance.created_at desc limit 1;

  -- El comprobante que ya se le mandó: el que quedó anotado, o el que podría serlo.
  select m.* into v_proof from public.messages m
   where m.tenant_id = v_tenant and m.id = case when v_advance.id is not null then v_advance.proof_message_id else (
     select proof.message_id from public.supplier_proof_internal(v_tenant, v_chat, coalesce(v_quote.said_at, v_order.ordered_at), v_kind || ':' || v_id) proof) end;

  -- Los datos de su cuenta,$b$,
$a$   order by advance.created_at desc limit 1;

  -- Los datos de su cuenta,$a$),
  jsonb_build_array(
$b$  v_account jsonb;
  v_proof public.messages%rowtype;
begin
$b$,
$a$  v_account jsonb;
begin
$a$)));

select pg_temp.patch_function('public.agent_today_orders_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array(
$b$   where not coalesce((q.value->>'paid')::boolean, false)
     and not exists (
       select 1 from orders where orders.o->>'supplier_id' = q.value->>'supplier_id' and abs((orders.o->>'total')::numeric - (q.value->>'total')::numeric) <= 5)

  union all
  -- Salió una imagen después de su cotización: puede ser el comprobante, y nadie lo anotó.
  select 'quote:' || q.id || ':note', 'order_note', 'first', 'owner', 1::numeric, said.proof_at, said.proof_at,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', q.conversation_id,
           'proof', jsonb_build_object('at', said.proof_at),
           'chat', jsonb_build_object('text', 'Cotización' || coalesce(' ' || q.quote_ref, ''), 'at', q.said_at, 'from_customer', true, 'channel', 'whatsapp'),
           'order', jsonb_build_object('id', q.id, 'supplier', s.name, 'ref', q.quote_ref, 'state', 'ordered', 'ordered_at', q.said_at, 'total', q.total_amount, 'supplier_id', q.supplier_id)))
    from public.supplier_quotes_live_internal(p_tenant_id, null) said
    join public.supplier_quotes q on q.id = said.quote_id
    join public.suppliers s on s.id = q.supplier_id and s.tenant_id = q.tenant_id
   where said.proof_at is not null and not said.noted and public.supplier_transfers_on_internal(p_tenant_id)
     and not exists (
       select 1 from orders where orders.o->>'supplier_id' = q.supplier_id::text and abs((orders.o->>'total')::numeric - q.total_amount) <= 5)
$b$,
$a$   where not coalesce((q.value->>'paid')::boolean, false)
     and not exists (
       select 1 from orders where orders.o->>'supplier_id' = q.value->>'supplier_id' and abs((orders.o->>'total')::numeric - (q.value->>'total')::numeric) <= 5)
$a$),
  jsonb_build_array(
$b$     and (proof.message_id is null or public.supplier_transfers_on_internal(p_tenant_id))
$b$,
$a$     and not exists (
       select 1 from public.messages proof
        where proof.conversation_id = asked.conversation_id and proof.tenant_id = p_tenant_id
          and proof.message_direction = 'outbound' and proof.type in ('image', 'file')
          and proof.message_sequence > asked.message_sequence)
$a$),
  jsonb_build_array(
$b$       order by m.message_sequence desc
       limit 1) asked on true
    left join lateral public.supplier_proof_internal(p_tenant_id, asked.conversation_id, asked.created_at, 'order:' || (orders.o->>'id')) proof on true
$b$,
$a$       order by m.message_sequence desc
       limit 1) asked on true
$a$),
  jsonb_build_array(
$b$  -- Con una imagen que salió después, ya no se dice «transferir»: se pregunta si ése es el comprobante (20261231042000).
  select 'order:' || (orders.o->>'id') || case when proof.message_id is null then ':pay' else ':note' end,
         case when proof.message_id is null then 'order_pay' else 'order_note' end, 'first', 'owner', 1::numeric,
         coalesce(proof.said_at, asked.created_at), proof.said_at,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asked.conversation_id,
           'proof', case when proof.message_id is not null then jsonb_build_object('at', proof.said_at) end,
$b$,
$a$  select 'order:' || (orders.o->>'id') || ':pay', 'order_pay', 'first', 'owner', 1::numeric, asked.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asked.conversation_id,
$a$)));

select pg_temp.patch_function('public.supplier_quotes_rows_internal(uuid, uuid)', jsonb_build_array(
  jsonb_build_array(
$b$'paid', case when live.paid then true end, 'noted', case when live.noted then true end,$b$,
$a$'paid', case when live.paid then true end,$a$),
  jsonb_build_array(
$b$  with live as (
    select q.*, said.noted, said.proof_at is not null or said.noted as paid
      from public.supplier_quotes_live_internal(p_tenant_id, p_supplier_id) said
      join public.supplier_quotes q on q.id = said.quote_id
  ), basis as (
$b$,
$a$  with latest as (
    select distinct on (q.supplier_id) q.*,
           exists (select 1 from public.messages proof
                    where proof.tenant_id = q.tenant_id and proof.conversation_id = q.conversation_id and proof.message_direction = 'outbound'
                      and proof.type in ('image', 'file') and proof.created_at > q.said_at)
             or exists (select 1 from public.supplier_advances advance
                         where advance.tenant_id = q.tenant_id and advance.quote_id = q.id and advance.voided_at is null) as paid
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
$a$)));

drop function public.supplier_quotes_live_internal(uuid, uuid);
drop function public.supplier_proof_internal(uuid, uuid, timestamptz, text);
alter table public.supplier_advances drop column proof_message_id;

commit;
