-- Una reseña ya respondida deja de pedir respuesta en Correo (R-196).
--
-- El aviso de Google («Ana left a review for Viñabike») quedaba en «Para hoy»
-- hasta que alguien lo marcara a mano, aunque la reseña ya tuviera su
-- respuesta: la regla no miraba las reseñas que el ERP lee todos los días. De
-- veinte avisos reales, diecinueve se reconocen por el nombre y la fecha.
--
-- Se vuelve a calcular cuando cambia una reseña, igual que un pago recalcula
-- el correo de su transferencia.

CREATE OR REPLACE FUNCTION public.mail_message_state_parts_internal(p_message_id uuid)
 RETURNS mail_message_state_parts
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
  r public.mail_message_state_parts;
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

  if m.direction='in' and m.kind='transfer' and exists (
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
  elsif not public.mail_can_ask_internal(m.kind, m.direction) then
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
    -- Importada es la que se leyó desde este correo, o la que un archivo
    -- bajado del banco cubre hasta su último día. Que se haya importado
    -- alguna después no prueba nada: las del correo son páginas seguidas, y
    -- traer diciembre daba por leído octubre (2026-12-17).
    select i.created_at, i.created_by into v_row
      from public.bank_statement_imports i
     where i.tenant_id = m.tenant_id
       and (i.source_metadata->>'mail_message_id' = m.id::text
            or (i.source_metadata->>'mail_message_id' is null
                and exists (
                  select 1 from public.bank_statement_rows x
                   where x.tenant_id = i.tenant_id and x.import_id = i.id
                     and x.booking_date <= public.mail_statement_until_internal(m.subject, m.received_at))
                and exists (
                  select 1 from public.bank_statement_rows x
                   where x.tenant_id = i.tenant_id and x.import_id = i.id
                     and x.booking_date >= public.mail_statement_until_internal(m.subject, m.received_at))))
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
    if not v_done and m.direction = 'in' and (m.facts->>'amount') is not null
       and not exists (
         select 1 from public.mail_messages twin
          where twin.tenant_id = m.tenant_id and twin.id <> m.id
            and twin.kind = 'transfer' and twin.direction = 'in'
            and twin.received_at between m.received_at - interval '5 days' and m.received_at + interval '5 days'
            and twin.facts->>'amount' = m.facts->>'amount') then
      -- El banco abona el mismo día o, si cae en fin de semana o feriado, el
      -- hábil que sigue.
      with credits as (
        select b.id
          from public.bank_statement_rows b
         where b.tenant_id = m.tenant_id and b.direction = 'credit'
           and b.amount = (m.facts->>'amount')::numeric
           and b.booking_date between public.tenant_business_date(m.tenant_id, m.received_at) - 1
                                  and public.tenant_business_date(m.tenant_id, m.received_at) + 4
      )
      select sp.created_at into v_row
        from credits
        join public.bank_reconciliation_allocations a
          on a.tenant_id = m.tenant_id and a.row_id = credits.id and a.target_kind = 'sales_payment'
        join public.sales_payments sp
          on sp.tenant_id = m.tenant_id and sp.id = a.target_id and sp.deleted_at is null
       where (select count(*) from credits) = 1
       order by sp.created_at limit 1;
      if found then
        v_done := true; v_at := v_row.created_at;
        v_text := 'Ya conciliado en el banco con su pago';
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
  elsif m.kind = 'review' then
    -- El aviso de Google trae sólo el primer nombre («Ana left a review for…»)
    -- y llega el mismo día o el siguiente. Respondida en Google, ya no pide
    -- nada; con más de 45 días, tampoco: contestarla a esa altura no aporta.
    -- «Review Business Profile policies» no es la reseña de nadie.
    v_text := btrim(regexp_replace(coalesce(m.subject, ''),
                '\s+(left a review|wrote a review|dej[oó] una (rese[nñ]a|opini[oó]n))\M.*$', '', 'i'));
    v_actionable := v_text <> btrim(coalesce(m.subject, ''))
                    and m.received_at > now() - interval '45 days';
    v_action := 'reply_review';
    select g.reply is not null, g.replied_at into v_done, v_at
      from public.google_reviews g
     where g.tenant_id = m.tenant_id
       and v_text <> ''
       and starts_with(public.mail_fold_internal(g.author_name || ' '),
                       public.mail_fold_internal(v_text) || ' ')
       and g.reviewed_at between m.received_at - interval '3 days' and m.received_at + interval '1 day'
     order by abs(extract(epoch from g.reviewed_at - m.received_at))
     limit 1;
    v_done := coalesce(v_done, false);
    v_at := case when v_done then v_at end;
    v_text := case when v_done then 'Respondida en Google' end;
  elsif m.kind in ('shipment', 'security', 'supplier_order', 'web_order') then
    v_actionable := m.kind = 'security';
    v_action := case m.kind when 'security' then 'review' else null end;
  end if;

  if not v_done and m.done_at is not null then
    v_done := true; v_at := m.done_at; v_who := m.done_by; v_text := 'Marcado como hecho';
  end if;

  r.tenant_id := m.tenant_id;
  r.actionable := v_actionable;
  r.action := v_action;
  r.done := v_done;
  r.done_text := v_text;
  r.done_at := v_at;
  r.done_by := v_who;
  r.waiting_since := v_since;
  r.overdue_after_days := v_days;
  r.remind_to := v_remind_to;
  return r;
end;
$function$;

drop trigger if exists mail_state_stale_write on public.google_reviews;
create trigger mail_state_stale_write
  after insert or delete on public.google_reviews
  for each row execute function public.mail_state_stale_from_row('review');

drop trigger if exists mail_state_stale_update on public.google_reviews;
create trigger mail_state_stale_update
  after update on public.google_reviews
  for each row
  when (old.tenant_id is distinct from new.tenant_id
     or old.author_name is distinct from new.author_name
     or old.reviewed_at is distinct from new.reviewed_at
     or (old.reply is null) is distinct from (new.reply is null))
  execute function public.mail_state_stale_from_row('review');

-- Los que ya estaban.
select public.mail_state_mark_stale_internal(t.tenant_id, null, array['review'])
  from (select distinct tenant_id from public.google_reviews) t;
