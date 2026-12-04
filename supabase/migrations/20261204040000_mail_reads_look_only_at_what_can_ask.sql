-- El correo mira sólo lo que puede pedir algo.
--
-- El número de «Correo» en el menú lo pide cada ERP abierto cada 3 minutos
-- (cada minuto con la pantalla del correo abierta). Medido el 2026-12-04 con
-- `pg_stat_statements`: 0,46 s y 24.000 bloques por llamada, el 14 % de todo
-- el trabajo de la base, de noche y con el taller cerrado.
--
-- No era el número: era cómo se sacaba. Tres defectos, los tres de raíz:
--
-- 1. **El estado de cada correo se calculaba tres veces.** El contador pedía
--    el estado en una subconsulta y lo usaba en tres cuentas; Postgres mete
--    la subconsulta en cada uso, así que la función corría tres veces por
--    correo: 2.232 cálculos por llamada.
-- 2. **Se calculaba para todos los correos.** De los 744 de los últimos 120
--    días, 627 son promociones, avisos, pedidos y despachos: no pueden pedir
--    nada, y eso se sabe por su tipo, sin calcular nada. Sólo 117 pueden.
-- 3. **Se leía el correo entero para mirar seis campos.** La regla de las
--    listas y el armado de cada fila recibían la fila completa, y Postgres,
--    para pasarla, trae su texto y su índice de búsqueda (16 MB la tabla,
--    1,4 MB sin ellos).
--
-- Lo que cambia, sin cambiar ninguna respuesta:
--
-- * `mail_can_ask_internal`: el tipo de un correo dice si puede pedir algo.
--   Es la misma pregunta con que `mail_message_state_internal` decide qué
--   mirar, así que las dos no se pueden separar.
-- * `mail_state_matters_internal`: si para decidir «Para hoy» o «Esperando»
--   hace falta el estado de este correo (puede pedir algo, no está archivado
--   y cae en la ventana de alguna de las dos listas).
-- * El estado se calcula una vez, y sólo cuando importa. El contador, la
--   lista y el resumen de la mañana usan esa misma pregunta.
-- * La regla de las listas (`mail_in_view_internal`) recibe los seis campos
--   que mira, no la fila. El armado de cada correo (`mail_message_json_internal`)
--   recibe su id y lee lo que muestra; el texto, sólo en el detalle.
-- * «Para hoy» deja de mirar «los últimos 400 correos»: mira los que pueden
--   pedir algo, que es lo que cuenta su número. Con más de 400 correos en 45
--   días la lista habría mostrado menos que su número.
-- * Buscar el pago de una transferencia por su monto usa un índice en vez de
--   recorrer todos los pagos por cada correo.
--
-- La regla del dueño sigue igual: el estado de un botón nunca se guarda en el
-- correo, se calcula del registro cada vez. Se calcula menos veces, no menos
-- al día.
--
-- Las tres funciones de regla no llevan `set search_path` a propósito: una
-- función SQL con `set` no se puede incrustar en la consulta que la llama, y
-- se paga una llamada por correo. Sólo usan operadores del sistema, nadie de
-- afuera las puede ejecutar, y quienes las llaman fijan su propio
-- `search_path`.

begin;

-- ---------------------------------------------------------------------------
-- 1. Qué correo puede pedir algo
-- ---------------------------------------------------------------------------

-- Lo que mandamos puede esperar respuesta; lo que llega pide algo sólo si es
-- de estos tipos. Todo lo demás (promociones, ruido, pedidos a proveedor,
-- despachos, avisos de plataformas) nunca tiene un botón pendiente.
create or replace function public.mail_can_ask_internal(p_kind text, p_direction text)
returns boolean language sql immutable parallel safe
as $$
  select coalesce(p_direction = 'out'
      or p_kind in ('supplier_invoice', 'freight_invoice', 'service_invoice', 'statement',
                    'transfer', 'customer', 'claim', 'review', 'security'), false)
$$;

comment on function public.mail_can_ask_internal(text, text) is
  'Si un correo de este tipo y sentido puede pedir algo (tener un botón pendiente). mail_message_state_internal decide con esta misma pregunta, así que un correo que responde «no» aquí nunca es accionable. Sin set search_path a propósito: tiene que poder incrustarse en la consulta.';

-- «Para hoy» mira 45 días; «Esperando», 120, y sólo lo que puede esperar una
-- respuesta: lo mandado y los reclamos. Fuera de eso, o archivado, el estado
-- no cambia en qué lista está el correo.
create or replace function public.mail_state_matters_internal(
  p_kind text, p_direction text, p_received_at timestamptz, p_archived_at timestamptz
) returns boolean language sql stable parallel safe
as $$
  select p_archived_at is null
     and public.mail_can_ask_internal(p_kind, p_direction)
     and (p_received_at > now() - interval '45 days'
          or ((p_direction = 'out' or p_kind = 'claim')
              and p_received_at > now() - interval '120 days'))
$$;

comment on function public.mail_state_matters_internal(text, text, timestamptz, timestamptz) is
  'Si hace falta calcular el estado de un correo para saber si está en «Para hoy» o en «Esperando». Va junto a mail_in_view_internal: si una ventana cambia allá, cambia aquí (supabase/tests/mail_reads_only_what_can_ask.sql lo comprueba).';

-- ---------------------------------------------------------------------------
-- 2. El estado: la misma regla, leyendo sólo lo que mira
-- ---------------------------------------------------------------------------

create or replace function public.mail_message_state_internal(p_message_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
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
$$;

-- ---------------------------------------------------------------------------
-- 3. Una sola regla para la lista y su número, con los campos que mira
-- ---------------------------------------------------------------------------

-- «Para hoy»: lo que pide algo y nadie hizo. Un seguimiento entra sólo cuando
-- venció, o cuando el reclamo trae una novedad sin leer. `p_st` es el estado
-- del correo, o null cuando no hace falta (mail_state_matters_internal).
create or replace function public.mail_in_view_internal(
  p_view text, p_kind text, p_direction text, p_received_at timestamptz,
  p_archived_at timestamptz, p_unread boolean, p_st jsonb
) returns boolean language sql stable parallel safe
as $$
  select case p_view
    when 'today' then p_archived_at is null
      and p_received_at > now() - interval '45 days'
      and coalesce((p_st->>'actionable')::boolean, false)
      and not coalesce((p_st->>'done')::boolean, false)
      and case when p_st->>'action' = 'remind'
            then coalesce((p_st->>'overdue')::boolean, false)
                 or (p_direction = 'in' and coalesce(p_unread, false))
            else p_direction = 'in' end
    when 'waiting' then p_archived_at is null
      and p_received_at > now() - interval '120 days'
      and p_st->>'action' = 'remind'
      and coalesce((p_st->>'actionable')::boolean, false)
      and not coalesce((p_st->>'done')::boolean, false)
    when 'archived' then p_archived_at is not null
      or (p_kind = 'promo' and p_received_at < now() - interval '7 days')
    else p_archived_at is null and not (p_kind = 'promo' and p_received_at < now() - interval '7 days')
  end
$$;

comment on function public.mail_in_view_internal(text, text, text, timestamptz, timestamptz, boolean, jsonb) is
  'En qué lista del correo está un mensaje: today, waiting, archived o la bandeja. Recibe los campos que mira, no la fila: pasar la fila entera obliga a traer el texto del correo. La lista y su número usan esta misma regla.';

drop function if exists public.mail_in_view_internal(text, public.mail_messages, jsonb);

-- ---------------------------------------------------------------------------
-- 4. El correo como lo lee la app, por su id
-- ---------------------------------------------------------------------------

-- Lee las columnas que muestra. El texto sólo se trae en el detalle
-- (`p_with_body`); el índice de búsqueda, nunca.
create or replace function public.mail_message_json_internal(p_message_id uuid, p_with_body boolean)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', m.id,
    'mailbox', (select mb.address from public.mail_mailboxes mb where mb.id = m.mailbox_id),
    'provider', (select mb.provider from public.mail_mailboxes mb where mb.id = m.mailbox_id),
    'provider_message_id', m.provider_message_id,
    'provider_folder_id', m.provider_folder_id,
    'thread', m.provider_thread_id,
    'direction', m.direction,
    'from_address', m.from_address,
    'from_name', m.from_name,
    'to', to_jsonb(m.to_addresses),
    'subject', m.subject,
    'snippet', m.snippet,
    'body_text', case when p_with_body then m.body_text end,
    'has_attachments', m.has_attachments,
    'attachments', m.attachments,
    'received_at', m.received_at,
    'read', (m.read_at is not null or m.provider_read),
    'archived', (m.archived_at is not null or (m.kind = 'promo' and m.received_at < now() - interval '7 days')),
    'archive_reason', m.archive_reason,
    'kind', m.kind,
    'kind_source', m.kind_source,
    'space', public.mail_space_internal(m.kind, m.sender_party_type),
    'party_type', m.sender_party_type,
    'party_id', m.sender_party_id,
    'party_label', m.sender_label,
    'facts', m.facts,
    'case_key', m.case_key,
    'links', public.mail_links_json_internal(m.id),
    'state', public.mail_message_state_internal(m.id)
  ))
    from public.mail_messages m
   where m.id = p_message_id;
$$;

drop function if exists public.mail_message_json_internal(public.mail_messages, boolean);

create or replace function public.mail_message_v1(p_message_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.mail_require_staff_internal();
  v_id uuid;
  v_case_key text;
begin
  select msg.id, msg.case_key into v_id, v_case_key from public.mail_messages msg
    join public.mail_mailboxes mb on mb.id = msg.mailbox_id and mb.is_active
   where msg.id = p_message_id and msg.tenant_id = v_tenant;
  if not found then raise exception 'mail_not_found' using errcode = 'P0002'; end if;
  return public.mail_message_json_internal(v_id, true)
    || jsonb_build_object('case', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', x.id, 'subject', x.subject, 'received_at', x.received_at, 'kind', x.kind,
        'direction', x.direction, 'from_name', x.from_name) order by x.received_at), '[]'::jsonb)
        from public.mail_messages x
        join public.mail_mailboxes xb on xb.id = x.mailbox_id and xb.is_active
       where x.tenant_id = v_tenant and v_case_key is not null and x.case_key = v_case_key and x.id <> v_id));
end;
$$;

create or replace function public.mail_record_messages_v1(p_record_type text, p_record_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.mail_require_staff_internal();
begin
  return coalesce((
    select jsonb_agg(public.mail_message_json_internal(m.id, false) order by m.received_at desc, m.id desc)
      from public.mail_messages m
      join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
     where m.tenant_id = v_tenant
       and exists (select 1 from public.mail_message_links l
                    where l.message_id = m.id and l.record_type = p_record_type and l.record_id = p_record_id)
  ), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. La bandeja y sus conteos
-- ---------------------------------------------------------------------------

create or replace function public.mail_inbox_v2(
  p_view text default 'today',
  p_space text default null,
  p_query text default null,
  p_limit integer default 120,
  p_before timestamptz default null,
  p_mailbox text default null
) returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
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
$$;

create or replace function public.mail_counts_v2(p_mailbox text default null)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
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
$$;

-- ---------------------------------------------------------------------------
-- 6. El resumen de la mañana
-- ---------------------------------------------------------------------------

-- Lee el estado de lo que puede pedir algo, archivado o no: «transferencias
-- de las últimas 24 horas ya registradas» cuenta también las archivadas.
create or replace function public.mail_morning_summary_internal(p_tenant uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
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
$$;

-- ---------------------------------------------------------------------------
-- 7. El pago de una transferencia se busca por su monto
-- ---------------------------------------------------------------------------

-- El estado de un correo de transferencia busca un pago del mismo monto en
-- los días de alrededor. Sin esto recorría todos los pagos del taller por
-- cada correo (1.151 filas el 2026-12-04, y crece cada día).
create index if not exists idx_sales_payments_tenant_amount_date
  on public.sales_payments (tenant_id, amount, date)
  where deleted_at is null;

-- ---------------------------------------------------------------------------
-- 8. Acceso: igual que antes
-- ---------------------------------------------------------------------------

revoke all on function public.mail_can_ask_internal(text, text) from public, anon, authenticated;
revoke all on function public.mail_state_matters_internal(text, text, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public.mail_in_view_internal(text, text, text, timestamptz, timestamptz, boolean, jsonb) from public, anon, authenticated;
revoke all on function public.mail_message_json_internal(uuid, boolean) from public, anon, authenticated, service_role;
revoke all on function public.mail_message_state_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.mail_morning_summary_internal(uuid) from public, anon, authenticated;
revoke all on function public.mail_message_v1(uuid) from public, anon;
grant execute on function public.mail_message_v1(uuid) to authenticated;
revoke all on function public.mail_record_messages_v1(text, uuid) from public, anon;
grant execute on function public.mail_record_messages_v1(text, uuid) to authenticated;
revoke all on function public.mail_inbox_v2(text, text, text, integer, timestamptz, text) from public, anon;
grant execute on function public.mail_inbox_v2(text, text, text, integer, timestamptz, text) to authenticated;
revoke all on function public.mail_counts_v2(text) from public, anon;
grant execute on function public.mail_counts_v2(text) to authenticated;

commit;
