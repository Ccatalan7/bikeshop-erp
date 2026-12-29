-- El asistente lee lo que se dijo en los chats (2026-12-29).
--
-- Veía la lista de chats y el último mensaje de cada uno. A «¿quién preguntó cuánto cuesta
-- cambiar su piñón, y qué le contestamos?» respondía que los abriera una persona, aunque lo
-- que se acuerda con un cliente está ahí y en ninguna otra parte. Aquí lee los mensajes: los
-- de una persona, o los que nombran algo, con lo que se dijo alrededor.
--
-- Lee como quien pregunta: el mismo permiso de «Mensajería» por conversación. Es una lectura:
-- no marca nada como visto. Lo que dice un chat lo escribió otra persona, y así lo recibe.

create or replace function public.assistant_read_chats_v1(
  p_person text, p_words text[], p_days integer, p_limit integer)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_authority record;
  v_person text;
  v_words text[];
  v_zone text;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id, authority.actor_user_id
    into strict v_authority
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  v_person := nullif(public.assistant_normalize_query_internal_v1(p_person), '');
  -- «piñones» encuentra «piñón»: se compara la palabra sin su plural.
  select array_agg(distinct case when length(word.said) > 4 then regexp_replace(word.said, '(es|s)$', '') else word.said end)
    into v_words
    from unnest(coalesce(p_words, '{}'::text[])) raw
    cross join lateral (select public.assistant_normalize_query_internal_v1(raw) as said) word
   where word.said <> '';
  if octet_length(coalesce(p_person, '')) > 240 or cardinality(coalesce(p_words, '{}'::text[])) > 8
     or octet_length(array_to_string(coalesce(p_words, '{}'::text[]), ' ')) > 400
     or (v_person is null and v_words is null)
     or p_days is null or p_days not between 1 and 400
     or p_limit is null or p_limit not between 1 and 5 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_zone := public.workshop_time_zone_internal(v_authority.tenant_id);

  with chats as materialized (
    select conversation.id, conversation.channel, conversation.type,
           coalesce(conversation.counterparty_type,
             case when conversation.type = 'internal' then 'internal' else 'customer' end) as counterparty_type,
           coalesce(conversation.status, 'active') as status,
           coalesce(conversation.is_group, false) as is_group,
           coalesce(topic.context_type, conversation.context_type) as context_type,
           coalesce(topic.context_id, conversation.context_id) as context_id,
           coalesce(nullif(btrim(customer.name), ''), nullif(btrim(seller.name), ''),
             nullif(btrim(wa.contact_name), ''), nullif(btrim(meta.contact_name), ''),
             nullif(btrim(meta.username), ''), nullif(btrim(conversation.title), '')) as contact,
           nullif(btrim(supplier.name), '') as supplier_name,
           public.assistant_normalize_query_internal_v1(concat_ws(' ', customer.name, seller.name, supplier.name,
             wa.contact_name, wa.external_phone_number, meta.contact_name, meta.username, conversation.title,
             (select string_agg(job.job_number, ' ') from public.mechanic_jobs job
               where job.tenant_id = v_authority.tenant_id and job.customer_id = customer.id),
             (select string_agg(concat_ws(' ', bike.brand, bike.model), ' ') from public.bikes bike
               where bike.tenant_id = v_authority.tenant_id and bike.customer_id = customer.id))) as known_as
      from public.conversations conversation
      left join lateral (
        select binding.customer_id, binding.contact_name, binding.external_phone_number, binding.supplier_contact_id
          from public.whatsapp_conversation_bindings binding
         where binding.conversation_id = conversation.id and binding.tenant_id = conversation.tenant_id
         order by binding.updated_at desc, binding.id desc limit 1) wa on true
      left join lateral (
        select binding.contact_name, binding.username
          from public.meta_conversation_bindings binding
         where binding.conversation_id = conversation.id and binding.tenant_id = conversation.tenant_id
         order by binding.updated_at desc, binding.id desc limit 1) meta on true
      left join lateral (
        select person.id, person.name
          from public.customers person
         where person.tenant_id = conversation.tenant_id
           and (person.id = wa.customer_id
                or (conversation.channel = 'website_portal' and person.auth_user_id = conversation.created_by))
         order by (person.id = wa.customer_id) desc nulls last limit 1) customer on true
      left join public.supplier_contacts seller
        on seller.id = wa.supplier_contact_id and seller.tenant_id = conversation.tenant_id
      left join public.suppliers supplier
        on supplier.id = seller.supplier_id and supplier.tenant_id = conversation.tenant_id
      left join lateral (
        select context.context_type, context.context_id
          from public.conversation_contexts context
         where context.conversation_id = conversation.id and context.tenant_id = conversation.tenant_id
           and context.is_primary is true
         order by context.added_at desc nulls last, context.id desc limit 1) topic on true
     where conversation.tenant_id = v_authority.tenant_id
       and conversation.last_message_at >= now() - make_interval(days => p_days)
       and public.messaging_can_read_conversation_messages(conversation.id)
  ), asked as materialized (
    select chats.*
      from chats
     where v_person is null or not exists (
       select 1 from regexp_split_to_table(v_person, ' +') token where position(token in chats.known_as) = 0)
  ), said as materialized (
    select message.id, message.conversation_id, message.message_sequence, message.created_at,
           coalesce((select count(*) from unnest(v_words) word
             where position(word in public.assistant_normalize_query_internal_v1(
               public.message_said_internal(message.content, message.metadata))) > 0), 0)::integer as hits
      from asked
      join public.messages message
        on message.conversation_id = asked.id and message.tenant_id = v_authority.tenant_id
       and message.created_at >= now() - make_interval(days => p_days)
       and coalesce(message.type, 'text') <> 'system'
  ), ranked as (
    select said.conversation_id, max(said.hits) as best, max(said.message_sequence) filter (where said.hits > 0) as last_hit,
           max(said.message_sequence) as last_said
      from said
     group by said.conversation_id
    having v_words is null or max(said.hits) > 0
  ), chosen as materialized (
    select ranked.conversation_id, ranked.last_said,
           row_number() over (order by ranked.best desc, coalesce(ranked.last_hit, ranked.last_said) desc) as place,
           count(*) over () as found
      from ranked
     order by place limit p_limit
  ), hits as (
    -- Los tres mensajes que más nombran lo que se busca, y los más nuevos entre ellos.
    select said.conversation_id, said.message_sequence,
           row_number() over (partition by said.conversation_id order by said.hits desc, said.message_sequence desc) as place
      from said join chosen on chosen.conversation_id = said.conversation_id
     where said.hits > 0
  ), numbered as (
    select said.*, row_number() over (partition by said.conversation_id order by said.message_sequence) as n,
           row_number() over (partition by said.conversation_id order by said.message_sequence desc) as back
      from said join chosen on chosen.conversation_id = said.conversation_id
  ), shown as (
    select numbered.id, numbered.conversation_id, numbered.n
      from numbered
     where case when v_words is null then numbered.back <= 30
                else exists (select 1 from hits join numbered hit
                               on hit.conversation_id = hits.conversation_id and hit.message_sequence = hits.message_sequence
                              where hits.place <= 3 and hits.conversation_id = numbered.conversation_id
                                and numbered.n between hit.n - 2 and hit.n + 6) end
  ), lines as (
    select shown.conversation_id, shown.n, message.created_at,
           shown.n - lag(shown.n) over (partition by shown.conversation_id order by shown.n) > 1 as skips,
           public.assistant_truncate_utf8_internal_v1(
             to_char(message.created_at at time zone v_zone, 'DD-MM-YYYY HH24:MI') || ' · '
             || case when message.message_direction = 'inbound'
                       or (asked.channel = 'website_portal' and not exists (
                             select 1 from public.user_profiles profile
                              where profile.user_id = message.sender_id and profile.tenant_id = v_authority.tenant_id))
                     then case asked.counterparty_type when 'supplier' then 'Proveedor' else 'Cliente' end
                     else coalesce(nullif(btrim(read.json->>'quien'), ''), 'Taller') end
             || case when read.audio then ' (audio)' when message.type = 'image' then ' (foto)' when message.type = 'file' then ' (archivo)'
                     when message.type = 'action_request' then ' (tarjeta)' else '' end
             || ': '
             || case when read.audio then coalesce(read.json #>> '{transcripcion,texto}', 'sin transcribir')
                     else regexp_replace(coalesce(nullif(btrim(read.json->>'texto'), ''), read.json->>'archivo', 'sin texto'), '\s+', ' ', 'g') end
             || case when read.json #>> '{transcripcion,calidad}' is not null then ' [se entendió a medias]' else '' end
             || case when read.json->>'no_llego' = 'true' then ' [no le llegó]' else '' end, 500) as line
      from shown
      join asked on asked.id = shown.conversation_id
      join public.messages message on message.id = shown.id
      cross join lateral (
        select public.chat_review_message_json_internal(message) as json,
               coalesce(message.metadata->>'content_type', '') like 'audio/%' as audio) read
  ), told as (
    select lines.conversation_id,
           jsonb_agg(case when lines.skips then '… ' else '' end || lines.line order by lines.n) as messages
      from lines group by lines.conversation_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'entityId', asked.id,
           'channel', asked.channel,
           'counterpartyType', asked.counterparty_type,
           'status', asked.status,
           'contact', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(asked.contact, ''), 120), ''),
           'supplierName', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(asked.supplier_name, ''), 120), ''),
           'contextType', asked.context_type,
           'contextEntityId', asked.context_id,
           'contextLabel', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(case asked.context_type
             when 'job' then (select job.job_number from public.mechanic_jobs job
                               where job.id = asked.context_id and job.tenant_id = v_authority.tenant_id)
             when 'invoice' then (select invoice.invoice_number from public.sales_invoices invoice
                                   where invoice.id = asked.context_id and invoice.tenant_id = v_authority.tenant_id)
             when 'order' then (select web.order_number from public.online_orders web
                                 where web.id = asked.context_id and web.tenant_id = v_authority.tenant_id)
             when 'purchase_invoice' then (select bought.invoice_number from public.purchase_invoices bought
                                            where bought.id = asked.context_id and bought.tenant_id = v_authority.tenant_id)
           end, ''), 100), ''),
           'lastMessageAt', (select max(said.created_at) from said where said.conversation_id = asked.id),
           'messages', told.messages) order by chosen.place), '[]'::jsonb),
         coalesce(max(chosen.found), 0)::integer
    into v_items, v_total
    from chosen
    join asked on asked.id = chosen.conversation_id
    join told on told.conversation_id = chosen.conversation_id;
  return public.assistant_tool_envelope_internal_v1(v_authority.tenant_id, v_items, v_total > p_limit, v_total);
end;
$function$;

revoke all on function public.assistant_read_chats_v1(text, text[], integer, integer) from public, anon, service_role;
grant execute on function public.assistant_read_chats_v1(text, text[], integer, integer) to authenticated;
comment on function public.assistant_read_chats_v1(text, text[], integer, integer) is
  'Lo que se dijo en los chats que puede leer quien pregunta: los de una persona, o los que nombran algo con lo de alrededor. Audios transcritos incluidos.';

-- El recibo de cada lectura.
do $guard$
begin
  if (select md5(prosrc) from pg_proc
       where oid = 'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)'::regprocedure)
       not in ('98eabb0ff7260a59166a9a1357c25204', '24cd860e4e6000ea506cdb3196bdb07b') then
    raise exception 'Cambió la lista de recibos del asistente. Revisar antes de reemplazarla.';
  end if;
end
$guard$;

CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('list_today', 'read', 'allowed', 20),
    ('list_stock_needs', 'read', 'allowed', 20),
    ('read_fitment_guide', 'read', 'allowed', 3),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_business_result', 'read', 'allowed', 6),
    ('cut_business', 'read', 'allowed', 62),
    ('check_available_funds', 'read', 'allowed', 1),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('read_chats', 'read', 'allowed', 5),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('explore_data', 'read', 'allowed', 20),
    ('query_data', 'read', 'allowed', 200),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_stock_event', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)
  from public, anon, authenticated, service_role;
