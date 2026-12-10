-- Vuelve atrás 20261209234100_mail_state_kept_by_its_writes: las lecturas
-- del correo calculan el estado de cada correo en cada llamada, como el
-- 2026-12-04 (20261204040000); sin el trabajador mail_states, sin sus
-- disparadores ni los avisos del correo por el tema de la tienda, y sin lo
-- guardado. Las definiciones son las de producción antes de la migración.

begin;

set local lock_timeout = '5s';

drop trigger if exists mail_state_stale_insert on public.mail_messages;
drop trigger if exists mail_state_stale_delete on public.mail_messages;
drop trigger if exists mail_state_stale_update on public.mail_messages;
drop trigger if exists table_changes_broadcast_insert on public.mail_messages;
drop trigger if exists table_changes_broadcast_update on public.mail_messages;
drop trigger if exists table_changes_broadcast_delete on public.mail_messages;
drop trigger if exists mail_state_stale_update on public.mail_mailboxes;
drop trigger if exists mail_state_stale_write on public.sales_payments;
drop trigger if exists mail_state_stale_update on public.sales_payments;
drop trigger if exists mail_state_stale_write on public.online_orders;
drop trigger if exists mail_state_stale_update on public.online_orders;
drop trigger if exists mail_state_stale_delete on public.sales_invoices;
drop trigger if exists mail_state_stale_update on public.sales_invoices;
drop trigger if exists mail_state_stale_delete on public.customers;
drop trigger if exists mail_state_stale_update on public.customers;
drop trigger if exists mail_state_stale_write on public.purchase_invoices;
drop trigger if exists mail_state_stale_update on public.purchase_invoices;
drop trigger if exists mail_state_stale_write on public.expenses;
drop trigger if exists mail_state_stale_update on public.expenses;
drop trigger if exists mail_state_stale_delete on public.suppliers;
drop trigger if exists mail_state_stale_update on public.suppliers;
drop trigger if exists mail_state_stale_write on public.bank_statement_imports;
drop trigger if exists mail_state_stale_update on public.bank_statement_imports;

CREATE OR REPLACE FUNCTION public.work_workers_internal()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select array[
    'catalog_search',
    'mercadopago',
    'storefront_publication',
    'supplier_orders',
    'transactional_email',
    'whatsapp_outbox',
    'workshop_notices'
  ];
$function$

;

CREATE OR REPLACE FUNCTION public.work_run_internal(p_worker text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  case p_worker
    when 'catalog_search' then
      return jsonb_build_object('rebuilt', public.catalog_search_documents_refresh_v1());
    when 'mercadopago' then
      return jsonb_build_object('request_id', public.invoke_mercadopago_preference_worker());
    when 'storefront_publication' then
      return jsonb_build_object('request_id', private.invoke_storefront_publication_dispatcher());
    when 'supplier_orders' then
      return public.process_supplier_order_dispatches_v1();
    when 'transactional_email' then
      return jsonb_build_object('request_id', public.invoke_transactional_email_worker());
    when 'whatsapp_outbox' then
      -- Recovery first, as in the job this replaces: what it puts back in
      -- the queue leaves in the same call.
      perform public.recover_whatsapp_outbox_v1();
      return jsonb_build_object('dispatched', public.dispatch_whatsapp_outbox_v1());
    when 'workshop_notices' then
      return public.process_workshop_customer_notices_v1();
    else
      return jsonb_build_object('unknown_worker', p_worker);
  end case;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.work_next_due_internal(p_worker text, p_now timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  case p_worker
    when 'catalog_search' then
      return public.catalog_search_next_due_internal(p_now);
    when 'mercadopago' then
      return public.mercadopago_next_due_internal(p_now);
    when 'storefront_publication' then
      return public.storefront_publication_next_due_internal(p_now);
    when 'supplier_orders' then
      return public.supplier_orders_next_due_internal(p_now);
    when 'transactional_email' then
      return public.transactional_email_next_due_internal(p_now);
    when 'whatsapp_outbox' then
      return public.whatsapp_outbox_next_due_internal(p_now);
    when 'workshop_notices' then
      return public.workshop_notices_next_due_internal(p_now);
    else
      return null;
  end case;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.mail_message_state_internal(p_message_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  m record;
  v_folio text;
  v_row record;
  v_done boolean := false;
  v_text text;
  v_at timestamptz;
  v_who uuid;
  v_action text;
  v_actionable boolean := false;
  v_since timestamptz;
  v_days integer;
  v_remind_to text;
  v_last_in timestamptz;
  v_last_out timestamptz;
begin
  -- Sólo las columnas que la regla mira. El texto del correo y su índice de
  -- búsqueda —lo pesado de la fila— no se leen aquí: los dos casos que
  -- necesitan el texto lo piden abajo, cuando les toca.
  select x.id, x.tenant_id, x.mailbox_id, x.direction, x.kind, x.facts, x.subject,
         x.from_address, x.provider_thread_id, x.rfc_message_id, x.case_key,
         x.sender_party_id, x.received_at, x.done_at, x.done_by
    into m
    from public.mail_messages x
   where x.id = p_message_id;
  if not found then return null; end if;
  v_folio := m.facts->>'folio';

  if not public.mail_can_ask_internal(m.kind, m.direction) then
    -- Una promoción, un aviso, un pedido que ya se despachó: no pide nada.
    -- Sólo puede estar «marcado como hecho» por una persona, más abajo.
    null;
  elsif m.direction = 'out' then
    -- Lo que mandamos y pide algo espera respuesta de quien lo recibió. Si
    -- después mandamos otro en el mismo hilo, el que espera es ese.
    if m.facts->'to_party'->>'type' in ('customer', 'supplier', 'courier', 'person', 'unknown', 'bank')
       and public.mail_expects_reply_internal(
             (select b.body_text from public.mail_messages b where b.id = m.id))
       -- En el hilo de un reclamo, el que espera es el reclamo.
       and not exists (
         select 1 from public.mail_messages x
          where x.tenant_id = m.tenant_id and x.kind = 'claim'
            and m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
            and x.provider_thread_id = m.provider_thread_id)
       and not exists (
         select 1 from public.mail_messages x
          where x.tenant_id = m.tenant_id and x.id <> m.id and x.direction = 'out'
            and x.received_at > m.received_at
            and ((m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
                  and x.provider_thread_id = m.provider_thread_id)
              or (m.rfc_message_id is not null
                  and (x.in_reply_to = m.rfc_message_id or m.rfc_message_id = any (x.reference_ids))))) then
      v_actionable := true;
      v_action := 'remind';
      v_since := m.received_at;
      v_days := 3;
      v_remind_to := m.facts->'to_party'->>'address';
      select min(x.received_at) into v_at
        from public.mail_messages x
       where x.tenant_id = m.tenant_id and x.direction = 'in' and x.received_at > m.received_at
         and ((m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
               and x.provider_thread_id = m.provider_thread_id)
           or (m.rfc_message_id is not null
               and (x.in_reply_to = m.rfc_message_id or m.rfc_message_id = any (x.reference_ids))));
      if v_at is not null then
        v_done := true;
        v_text := 'Ya respondieron';
      end if;
    end if;
  elsif m.kind in ('supplier_invoice', 'freight_invoice', 'service_invoice') then
    v_actionable := true;
    v_action := case when m.kind = 'supplier_invoice' then 'register_purchase' else 'register_expense' end;
    if v_folio is not null then
      select pi.id, pi.created_at, pi.created_by, pi.invoice_number into v_row
        from public.purchase_invoices pi
       where pi.tenant_id = m.tenant_id
         and regexp_replace(coalesce(pi.invoice_number, ''), '\D', '', 'g') = v_folio
         and (m.sender_party_id is null or pi.supplier_id = m.sender_party_id
              or (m.facts ? 'rut' and exists (select 1 from public.suppliers s
                    where s.id = pi.supplier_id and s.tenant_id = pi.tenant_id
                      and public.mail_rut_key_internal(s.rut) = public.mail_rut_key_internal(m.facts->>'rut'))))
       order by pi.created_at desc limit 1;
      if found then
        v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
        v_text := 'Ya registrada en Compras';
      else
        select e.id, e.created_at, e.created_by into v_row
          from public.expenses e
         where e.tenant_id = m.tenant_id
           and regexp_replace(coalesce(e.document_number, ''), '\D', '', 'g') = v_folio
         order by e.created_at desc limit 1;
        if found then
          v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
          v_text := 'Ya está en Gastos';
        end if;
      end if;
    end if;
  elsif m.kind = 'statement' then
    v_actionable := true;
    v_action := 'import_statement';
    select i.created_at, i.created_by into v_row
      from public.bank_statement_imports i
     where i.tenant_id = m.tenant_id and i.created_at >= m.received_at
     order by i.created_at limit 1;
    if found then
      v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
      v_text := 'Ya importada en Conciliación';
    end if;
  elsif m.kind = 'transfer' then
    v_actionable := true;
    v_action := 'register_payment';
    -- Hecho sólo si calzan el monto y el nombre de quien transfiere: un pago
    -- del mismo monto de otra persona no prueba nada (dueño, 2026-11-06:
    -- nunca esconder algo que falta hacer). Sin nombre, queda para elegir.
    if (m.facts->>'amount') is not null and nullif(m.facts->>'payer', '') is not null then
      select sp.created_at, coalesce(c.name, '') as who into v_row
        from public.sales_payments sp
        join public.sales_invoices si on si.id = sp.invoice_id and si.tenant_id = sp.tenant_id
        left join public.customers c on c.id = si.customer_id and c.tenant_id = si.tenant_id
       where sp.tenant_id = m.tenant_id and sp.deleted_at is null
         and sp.amount = (m.facts->>'amount')::numeric
         and sp.date >= m.received_at - interval '3 days'
         and sp.date < m.received_at + interval '10 days'
         and public.mail_names_match_internal(m.facts->>'payer', c.name)
       order by abs(extract(epoch from (sp.created_at - m.received_at))) limit 1;
      if found then
        v_done := true; v_at := v_row.created_at;
        v_text := 'Ya registrado: pago de ' || v_row.who;
      else
        select o.paid_at, o.order_number into v_row
          from public.online_orders o
         where o.tenant_id = m.tenant_id and coalesce(o.is_test, false) = false
           and o.total = (m.facts->>'amount')::numeric and o.paid_at is not null
           and o.paid_at between m.received_at - interval '3 days' and m.received_at + interval '10 days'
           and public.mail_names_match_internal(m.facts->>'payer', o.customer_name)
         order by o.paid_at limit 1;
        if found then
          v_done := true; v_at := v_row.paid_at;
          v_text := 'Ya pagado: ' || v_row.order_number;
        end if;
      end if;
    end if;
  elsif m.kind = 'customer' and m.direction = 'in' then
    v_actionable := true;
    v_action := 'reply';
    select x.received_at into v_at from public.mail_messages x
     where x.mailbox_id = m.mailbox_id and x.provider_thread_id = m.provider_thread_id
       and x.direction = 'out' and x.received_at > m.received_at
     order by x.received_at limit 1;
    if v_at is not null then
      v_done := true; v_text := 'Ya respondido';
    end if;
  elsif m.kind = 'claim' then
    -- Un reclamo sigue abierto hasta que una persona lo cierra. De quién es
    -- el turno lo dice su último correo: si lo escribimos nosotros, o si lo
    -- último de ellos es un acuse («caso registrado», «estamos revisando»),
    -- esperamos novedades; si ellos respondieron, nos toca responder.
    -- Cuenta sólo el último correo de ellos: los anteriores son la historia.
    select max(x.received_at) filter (where x.direction = 'in'),
           max(x.received_at) filter (where x.direction = 'out'),
           max(x.received_at)
      into v_last_in, v_last_out, v_since
      from public.mail_messages x
      join public.mail_mailboxes mb on mb.id = x.mailbox_id and mb.is_active
     where x.tenant_id = m.tenant_id
       and (x.id = m.id or (m.case_key is not null and x.case_key = m.case_key)
            or (m.provider_thread_id is not null and x.mailbox_id = m.mailbox_id
                and x.provider_thread_id = m.provider_thread_id));
    if m.received_at >= v_last_in then
      v_actionable := true;
      if (v_last_out is not null and v_last_out > m.received_at)
         or public.mail_is_acknowledgment_internal(
              m.subject, (select b.body_text from public.mail_messages b where b.id = m.id)) then
        v_action := 'remind';
        v_days := 5;
        -- A una dirección de no responder no se le manda el recordatorio.
        v_remind_to := case when split_part(m.from_address, '@', 1) ~ '^(no-?reply|noreply|no_responder|no-responder|donotreply)'
                            then null else m.from_address end;
      else
        v_action := 'reply';
        v_since := null;
      end if;
    end if;
  elsif m.kind in ('review', 'shipment', 'security', 'supplier_order', 'web_order') then
    v_actionable := m.kind in ('review', 'security');
    v_action := case m.kind when 'review' then 'reply_review' when 'security' then 'review' else null end;
  end if;

  if not v_done and m.done_at is not null then
    v_done := true; v_at := m.done_at; v_who := m.done_by; v_text := 'Marcado como hecho';
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'actionable', v_actionable,
    'action', v_action,
    'done', v_done,
    'done_text', v_text,
    'done_at', v_at,
    'done_by', case when v_who is not null then public.erp_actor_display_name(v_who, m.tenant_id) end,
    'waiting_since', v_since,
    'overdue', case when v_since is not null and not v_done
                    then v_since < now() - make_interval(days => v_days) end,
    'remind_to', v_remind_to
  ));
end;
$function$

;

CREATE OR REPLACE FUNCTION public.mail_counts_v2(p_mailbox text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_tenant uuid := public.mail_require_staff_internal();
  v_wanted text := nullif(lower(btrim(coalesce(p_mailbox, ''))), '');
  v_mailbox uuid;
  v_today integer;
  v_waiting integer;
  v_unread integer;
  v_archived integer;
  v_per jsonb;
  v_spaces jsonb;
begin
  if v_wanted is not null then
    select mb.id into v_mailbox from public.mail_mailboxes mb
     where mb.tenant_id = v_tenant and mb.address = v_wanted and mb.is_active;
  end if;

  -- Una pasada por casilla encendida: lo de cada una para el selector y, para
  -- las pestañas, la suma (o sólo la elegida). `stated` va materializada: sin
  -- eso Postgres repite el cálculo del estado en cada cuenta que lo usa.
  with light as (
    select m.id, m.mailbox_id, m.kind, m.direction, m.received_at, m.archived_at,
           (m.read_at is null and not m.provider_read) as unread
      from public.mail_messages m
      join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
     where m.tenant_id = v_tenant and m.received_at > now() - interval '120 days'
  ), stated as materialized (
    select l.*,
           case when public.mail_state_matters_internal(l.kind, l.direction, l.received_at, l.archived_at)
                then public.mail_message_state_internal(l.id) end as st
      from light l
  ), per as (
    select s.mailbox_id,
           count(*) filter (where public.mail_in_view_internal(
             'today', s.kind, s.direction, s.received_at, s.archived_at, s.unread, s.st)) as today,
           count(*) filter (where public.mail_in_view_internal(
             'waiting', s.kind, s.direction, s.received_at, s.archived_at, s.unread, s.st)) as waiting,
           count(*) filter (where s.unread and s.archived_at is null
             and s.direction = 'in' and s.kind not in ('promo', 'noise')) as unread,
           count(*) filter (where public.mail_in_view_internal(
             'archived', s.kind, s.direction, s.received_at, s.archived_at, s.unread, s.st)) as archived
      from stated s
     group by s.mailbox_id
  )
  select coalesce(sum(p.today) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(sum(p.waiting) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(sum(p.unread) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(sum(p.archived) filter (where v_wanted is null or p.mailbox_id = v_mailbox), 0),
         coalesce(jsonb_object_agg(p.mailbox_id::text, p.today), '{}'::jsonb)
    into v_today, v_waiting, v_unread, v_archived, v_per
    from per p;

  select coalesce(jsonb_object_agg(space, n), '{}'::jsonb) into v_spaces
    from (
      select public.mail_space_internal(m.kind, m.sender_party_type) as space, count(*) as n
        from public.mail_messages m
        join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
       where m.tenant_id = v_tenant and m.archived_at is null
         and (v_wanted is null or m.mailbox_id = v_mailbox)
         and not (m.kind = 'promo' and m.received_at < now() - interval '7 days')
         and m.received_at > now() - interval '60 days'
       group by 1
    ) s;

  return jsonb_build_object('today', v_today, 'waiting', v_waiting, 'unread', v_unread,
    'archived', v_archived, 'spaces', v_spaces,
    'mailboxes', (select coalesce(jsonb_agg(jsonb_build_object(
        'address', mb.address, 'provider', mb.provider, 'last_synced_at', mb.last_synced_at,
        'error', mb.last_sync_error is not null,
        'today', coalesce((v_per->>mb.id::text)::integer, 0)) order by mb.address), '[]'::jsonb)
      from public.mail_mailboxes mb where mb.tenant_id = v_tenant and mb.is_active));
end;
$function$

;

CREATE OR REPLACE FUNCTION public.mail_inbox_v2(p_view text DEFAULT 'today'::text, p_space text DEFAULT NULL::text, p_query text DEFAULT NULL::text, p_limit integer DEFAULT 120, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_mailbox text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_tenant uuid := public.mail_require_staff_internal();
  v_limit integer := least(greatest(coalesce(p_limit, 120), 1), 300);
  v_query text := nullif(btrim(coalesce(p_query, '')), '');
  v_digits text := nullif(regexp_replace(coalesce(p_query, ''), '\D', '', 'g'), '');
  v_by_state boolean := coalesce(p_view in ('today', 'waiting'), false);
  v_result jsonb;
  v_mailbox uuid;
begin
  if nullif(btrim(coalesce(p_mailbox, '')), '') is not null then
    select mb.id into v_mailbox from public.mail_mailboxes mb
     where mb.tenant_id = v_tenant and mb.address = lower(btrim(p_mailbox)) and mb.is_active;
    if v_mailbox is null then return '[]'::jsonb; end if;
  end if;
  with base as (
    select m.id, m.kind, m.direction, m.received_at, m.archived_at,
           (m.read_at is null and not m.provider_read) as unread
      from public.mail_messages m
      join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
     where m.tenant_id = v_tenant
       and (v_mailbox is null or m.mailbox_id = v_mailbox)
       and (p_before is null or m.received_at < p_before)
       -- «Esperando» sólo mira lo que puede esperar: lo mandado y los reclamos.
       and (p_view is distinct from 'waiting'
            or (m.received_at > now() - interval '120 days' and (m.direction = 'out' or m.kind = 'claim')))
       -- «Para hoy» y «Esperando» miran el correo que puede pedir algo, todo
       -- el que haya: lo mismo que cuenta su número.
       and (not v_by_state
            or public.mail_state_matters_internal(m.kind, m.direction, m.received_at, m.archived_at))
       and (p_space is null or public.mail_space_internal(m.kind, m.sender_party_type) = p_space)
       and (v_query is null
            or m.search @@ websearch_to_tsquery('spanish'::regconfig, v_query)
            or m.subject ilike '%' || v_query || '%'
            or m.from_address ilike '%' || v_query || '%'
            or coalesce(m.sender_label, '') ilike '%' || v_query || '%'
            or (length(v_digits) >= 4 and (m.facts::text like '%' || v_digits || '%'
                  or regexp_replace(m.subject, '\D', '', 'g') like '%' || v_digits || '%'))
            or exists (select 1 from jsonb_array_elements(public.mail_links_json_internal(m.id)) lk
                        where lk->>'label' ilike '%' || v_query || '%'))
     order by m.received_at desc, m.id desc
     limit case when v_by_state then null else v_limit end
  ), picked as (
    select b.id, b.received_at
      from base b
     where public.mail_in_view_internal(p_view, b.kind, b.direction, b.received_at, b.archived_at, b.unread,
             case when v_by_state then public.mail_message_state_internal(b.id) end)
     order by b.received_at desc, b.id desc
     limit v_limit
  )
  select coalesce(jsonb_agg(public.mail_message_json_internal(p.id, false)
                            order by p.received_at desc, p.id desc), '[]'::jsonb)
    into v_result
    from picked p;
  return v_result;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.mail_morning_summary_internal(p_tenant uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_tenant uuid := p_tenant;
  v_result jsonb;
begin
  with base as materialized (
    select m.id, m.received_at, m.kind, m.direction, m.facts, m.archived_at,
           (m.read_at is null and not m.provider_read) as unread,
           case when public.mail_can_ask_internal(m.kind, m.direction)
                then public.mail_message_state_internal(m.id) end as st
      from public.mail_messages m
      join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
     where m.tenant_id = v_tenant and m.received_at > now() - interval '45 days'
  ), today as (
    select b.* from base b
     where public.mail_in_view_internal('today', b.kind, b.direction, b.received_at, b.archived_at, b.unread, b.st)
  ), amounts as (
    select b.*, case when coalesce(b.facts->>'amount', '') ~ '^[0-9]+(\.[0-9]+)?$'
                     then (b.facts->>'amount')::numeric end as amount
      from base b
     where b.kind = 'transfer'
  )
  select jsonb_build_object(
    'today', (select count(*) from today),
    'payments', (select count(*) from today where st->>'action' = 'register_payment'),
    'payments_since', (select min(received_at) from today where st->>'action' = 'register_payment'),
    'payments_amount', (select coalesce(sum(a.amount), 0) from amounts a
                         where public.mail_in_view_internal('today', a.kind, a.direction, a.received_at, a.archived_at, a.unread, a.st)),
    'invoices', (select count(*) from today where st->>'action' in ('register_purchase', 'register_expense')),
    'invoices_since', (select min(received_at) from today where st->>'action' in ('register_purchase', 'register_expense')),
    'statements', (select count(*) from today where st->>'action' = 'import_statement'),
    'statements_since', (select min(received_at) from today where st->>'action' = 'import_statement'),
    -- Un reclamo al que nos toca responder es un seguimiento, no un cliente:
    -- las líneas cuentan lo mismo que los grupos de «Para hoy».
    'customers', (select count(*) from today where st->>'action' = 'reply' and kind <> 'claim'),
    'customers_since', (select min(received_at) from today where st->>'action' = 'reply' and kind <> 'claim'),
    'follow_ups', (select count(*) from today where st->>'action' = 'remind' or kind = 'claim'),
    'follow_ups_since', (select min(received_at) from today where st->>'action' = 'remind' or kind = 'claim'),
    'reviews', (select count(*) from today where st->>'action' = 'reply_review'),
    'reviews_since', (select min(received_at) from today where st->>'action' = 'reply_review'),
    'security', (select count(*) from today where st->>'action' = 'review'),
    'security_since', (select min(received_at) from today where st->>'action' = 'review'),
    'transfers_24h', (select count(*) from amounts where received_at > now() - interval '24 hours'),
    'transfers_24h_amount', (select coalesce(sum(amount), 0) from amounts
                              where received_at > now() - interval '24 hours'),
    'transfers_24h_done', (select count(*) from amounts where received_at > now() - interval '24 hours'
                            and coalesce((st->>'done')::boolean, false)),
    'arrived_24h', (select count(*) from base where direction = 'in'
                     and received_at > now() - interval '24 hours' and kind not in ('promo', 'noise')),
    'archived_week', (select count(*) from base where direction = 'in'
                       and received_at > now() - interval '7 days' and kind in ('promo', 'noise'))
  ) into v_result;
  return v_result;
end;
$function$

;

delete from public.work_wakeups where worker = 'mail_states';

drop function if exists public.mail_states_settle_v1();
drop function if exists public.mail_states_next_due_internal(timestamptz);
drop function if exists public.mail_states_verify_due_internal(timestamptz);
drop function if exists public.mail_state_stale_from_mailbox();
drop function if exists public.mail_state_stale_from_mail();
drop function if exists public.mail_state_stale_from_row();
drop function if exists public.mail_state_related_internal(uuid, uuid, text, text, text, text[]);
drop function if exists public.mail_state_mark_stale_internal(uuid, uuid[], text[]);
drop function if exists public.mail_states_write_safely_internal(uuid[]);
drop function if exists public.mail_states_write_internal(uuid[]);
drop function if exists public.mail_message_list_state_internal(uuid, uuid, text, timestamptz);
drop function if exists public.mail_list_state_json_internal(boolean, text, boolean, timestamptz, integer);
drop function if exists public.mail_message_state_parts_internal(uuid);
drop type if exists public.mail_message_state_parts;
drop table if exists public.mail_message_states_pending;
drop table if exists public.mail_message_states;

revoke all on function public.mail_message_state_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.mail_morning_summary_internal(uuid) from public, anon, authenticated;
revoke all on function public.mail_inbox_v2(text, text, text, integer, timestamptz, text) from public, anon;
grant execute on function public.mail_inbox_v2(text, text, text, integer, timestamptz, text) to authenticated;
revoke all on function public.mail_counts_v2(text) from public, anon;
grant execute on function public.mail_counts_v2(text) to authenticated;

commit;
