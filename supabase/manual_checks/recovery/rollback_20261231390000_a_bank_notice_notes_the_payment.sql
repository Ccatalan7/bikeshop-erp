-- Vuelta atrás de 20261231390000_a_bank_notice_notes_the_payment.sql (R-348).
--
-- Antes que esto: `update public.company_settings set value = 'off' where key = 'bank_notice_payment_mode'` apaga el aviso sin tocar nada
-- más. Esto deja las cinco funciones como estaban el 30-12-2026 y quita lo nuevo. Los pagos que ya anotó un aviso se quedan: son
-- pagos como cualquiera, con su asiento, y se deshacen con «Deshacer pago».
begin;
set local lock_timeout = '3s';

drop trigger if exists bank_notice_queue on public.mail_messages;

CREATE OR REPLACE FUNCTION public.mail_upsert_messages_v1(p_mailbox_id uuid, p_messages jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_mailbox public.mail_mailboxes%rowtype;
  v_item jsonb;
  v_new integer := 0;
  v_updated integer := 0;
  v_id uuid;
  v_inserted boolean;
begin
  select * into v_mailbox from public.mail_mailboxes where id = p_mailbox_id;
  if not found then raise exception 'mail_mailbox_not_found' using errcode = 'P0002'; end if;
  if jsonb_typeof(p_messages) <> 'array' then raise exception 'mail_bad_payload' using errcode = '22023'; end if;

  for v_item in select * from jsonb_array_elements(p_messages) loop
    insert into public.mail_messages as mm (
      tenant_id, mailbox_id, provider_message_id, provider_thread_id, provider_folder_id,
      rfc_message_id, in_reply_to, reference_ids, direction, from_address, from_name,
      to_addresses, cc_addresses, subject, snippet, body_text, has_attachments, attachments,
      labels, provider_read, in_inbox, is_bulk, received_at
    ) values (
      v_mailbox.tenant_id, v_mailbox.id,
      v_item->>'provider_message_id',
      nullif(v_item->>'provider_thread_id', ''),
      nullif(v_item->>'provider_folder_id', ''),
      nullif(v_item->>'rfc_message_id', ''),
      nullif(v_item->>'in_reply_to', ''),
      coalesce(array(select jsonb_array_elements_text(coalesce(v_item->'reference_ids', '[]'::jsonb))), '{}'),
      coalesce(nullif(v_item->>'direction', ''), 'in'),
      lower(coalesce(v_item->>'from_address', '')),
      nullif(v_item->>'from_name', ''),
      coalesce(array(select lower(jsonb_array_elements_text(coalesce(v_item->'to_addresses', '[]'::jsonb)))), '{}'),
      coalesce(array(select lower(jsonb_array_elements_text(coalesce(v_item->'cc_addresses', '[]'::jsonb)))), '{}'),
      left(coalesce(v_item->>'subject', ''), 998),
      left(nullif(v_item->>'snippet', ''), 600),
      left(nullif(v_item->>'body_text', ''), 60000),
      coalesce((v_item->>'has_attachments')::boolean, false),
      coalesce(v_item->'attachments', '[]'::jsonb),
      coalesce(array(select jsonb_array_elements_text(coalesce(v_item->'labels', '[]'::jsonb))), '{}'),
      coalesce((v_item->>'provider_read')::boolean, false),
      coalesce((v_item->>'in_inbox')::boolean, true),
      coalesce((v_item->>'is_bulk')::boolean, false),
      coalesce((v_item->>'received_at')::timestamptz, now())
    )
    on conflict (mailbox_id, provider_message_id) do update
      set labels = excluded.labels,
          provider_read = excluded.provider_read,
          in_inbox = excluded.in_inbox,
          is_bulk = mm.is_bulk or excluded.is_bulk,
          provider_thread_id = coalesce(excluded.provider_thread_id, mm.provider_thread_id),
          body_text = coalesce(mm.body_text, excluded.body_text),
          attachments = case when jsonb_array_length(mm.attachments) = 0 then excluded.attachments else mm.attachments end,
          has_attachments = mm.has_attachments or excluded.has_attachments
    returning id, (xmax = 0) into v_id, v_inserted;
    if v_inserted then v_new := v_new + 1; else v_updated := v_updated + 1; end if;
  end loop;

  return jsonb_build_object('new', v_new, 'updated', v_updated);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.register_sales_payment_with_invoice_tax(p_invoice_id uuid, p_payment_method_id uuid, p_idempotency_key text, p_amount numeric, p_date timestamp with time zone, p_reference text, p_notes text, p_tax_treatment text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid;
  v_invoice public.sales_invoices%rowtype;
  v_existing public.sales_payments%rowtype;
  v_payment public.sales_payments%rowtype;
  v_receipt public.sales_payment_command_receipts%rowtype;
  v_key text := btrim(coalesce(p_idempotency_key, ''));
  v_reference text := nullif(btrim(coalesce(p_reference, '')), '');
  v_notes text := nullif(btrim(coalesce(p_notes, '')), '');
  v_amount numeric := public.clp_round(p_amount);
  v_existing_paid numeric := 0;
  v_status text;
  v_payload jsonb;
  v_payload_hash text;
  v_response jsonb;
  v_is_deposit boolean := false;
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
  perform public.assert_sales_payment_access(v_tenant);

  if p_tax_treatment not in ('no_tax', 'tax_included') then
    raise exception 'Tratamiento tributario inválido.';
  end if;
  if v_key = '' or length(v_key) > 128 then
    raise exception 'La clave idempotente del pago es obligatoria y admite hasta 128 caracteres.';
  end if;
  if v_amount <= 0 then
    raise exception 'El monto del pago debe ser mayor a cero.';
  end if;
  if p_date is null then
    raise exception 'La fecha del pago es obligatoria.';
  end if;
  if length(coalesce(v_reference, '')) > 512 then
    raise exception 'La referencia del pago admite hasta 512 caracteres.';
  end if;
  if length(coalesce(v_notes, '')) > 4000 then
    raise exception 'Las notas del pago admiten hasta 4000 caracteres.';
  end if;

  v_payload := jsonb_build_object(
    'invoice_id', p_invoice_id,
    'payment_method_id', p_payment_method_id,
    'amount_clp', v_amount,
    'date_epoch', extract(epoch from p_date),
    'reference', v_reference,
    'notes', v_notes,
    'tax_treatment', p_tax_treatment
  );
  v_payload_hash := encode(
    extensions.digest(v_payload::text, 'sha256'),
    'hex'
  );

  perform pg_advisory_xact_lock(
    hashtextextended(v_tenant::text || ':sales-payment:' || v_key, 0)
  );

  select * into v_receipt
    from public.sales_payment_command_receipts receipt
   where receipt.tenant_id = v_tenant
     and receipt.idempotency_key = v_key;
  if found then
    if v_receipt.payload_hash is distinct from v_payload_hash then
      raise exception 'La clave idempotente ya fue usada con otro contenido de pago.'
        using errcode = '23000';
    end if;
    return v_receipt.response_snapshot || jsonb_build_object('replayed', true);
  end if;

  select * into v_existing
    from public.sales_payments payment
   where payment.tenant_id = v_tenant
     and payment.idempotency_key = v_key;
  if found then
    if v_existing.invoice_id is distinct from p_invoice_id
       or v_existing.payment_method_id is distinct from p_payment_method_id
       or public.clp_round(v_existing.amount) is distinct from v_amount
       or v_existing.date is distinct from p_date
       or nullif(btrim(coalesce(v_existing.reference, '')), '')
            is distinct from v_reference
       or nullif(btrim(coalesce(v_existing.notes, '')), '')
            is distinct from v_notes
       or v_existing.tax_treatment is distinct from p_tax_treatment then
      raise exception 'La clave idempotente ya fue usada con otro contenido de pago.'
        using errcode = '23000';
    end if;

    v_response := jsonb_build_object(
      'payment', to_jsonb(v_existing),
      'invoice_id', v_existing.invoice_id,
      'replayed', false
    );
    insert into public.sales_payment_command_receipts(
      tenant_id, idempotency_key, payload_hash, payload_snapshot,
      response_snapshot, invoice_id, payment_id, created_by
    ) values (
      v_tenant, v_key, v_payload_hash, v_payload,
      v_response, v_existing.invoice_id, v_existing.id, v_actor
    );
    return v_response || jsonb_build_object('replayed', true);
  end if;

  select * into v_invoice
    from public.sales_invoices invoice
   where invoice.id = p_invoice_id
     and invoice.tenant_id = v_tenant
   for update;
  if not found then
    raise exception 'Factura no encontrada para el tenant activo.'
      using errcode = '42501';
  end if;

  if lower(v_invoice.status) in (
    'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada'
  ) then
    raise exception 'No se puede pagar una factura anulada.';
  end if;

  if not exists (
    select 1
      from public.payment_methods method
     where method.id = p_payment_method_id
       and method.tenant_id = v_tenant
       and coalesce(method.is_active, true)
  ) then
    raise exception 'Medio de pago no encontrado o inactivo para el tenant activo.';
  end if;

  select public.clp_round(coalesce(sum(payment.amount), 0))
    into v_existing_paid
    from public.sales_payments payment
   where payment.invoice_id = v_invoice.id
     and payment.tenant_id = v_tenant
     and payment.deleted_at is null;

  if v_amount > public.clp_round(
    greatest(v_invoice.total - v_existing_paid, 0)
  ) then
    raise exception 'El pago excede el saldo pendiente de la factura de venta.';
  end if;

  -- Antes de terminar el trabajo lo que entra es un abono: la factura sigue en
  -- borrador, sin venta ni stock, y la confirma «Terminar» o «Entregar».
  v_is_deposit := public.sales_payment_is_job_deposit_internal(v_tenant, v_invoice.id);

  v_status := case
    when v_is_deposit then v_invoice.status
    when lower(v_invoice.status) in (
      'draft', 'borrador', 'sent', 'enviado', 'enviada',
      'issued', 'emitido', 'emitida'
    ) then 'confirmed'
    else v_invoice.status
  end;

  perform set_config('app.inventory_idempotency_key', v_key, true);
  perform set_config('app.payment_tax_command', 'true', true);
  -- The document keeps the classification its first payment gave it: that is
  -- the default the next payment starts from, and what an unpaid balance is
  -- worth. It is no longer the authority over IVA already recognised, which
  -- lives on each payment row.
  -- Sólo si algo de ella cambia: tocarla rehace su asiento con el costo de hoy (20261231320000).
  update public.sales_invoices
     set tax_treatment = case
           when v_existing_paid > 0 then tax_treatment
           else p_tax_treatment
         end,
         status = v_status,
         updated_at = clock_timestamp()
   where id = v_invoice.id
     and (status is distinct from v_status
          or (v_existing_paid <= 0 and tax_treatment is distinct from p_tax_treatment));
  perform set_config('app.payment_tax_command', '', true);

  insert into public.sales_payments (
    tenant_id, invoice_id, invoice_reference, payment_method_id,
    idempotency_key, amount, date, reference, notes, tax_treatment
  ) values (
    v_tenant, v_invoice.id, v_invoice.invoice_number, p_payment_method_id,
    v_key, v_amount, p_date, v_reference, v_notes, p_tax_treatment
  ) returning * into v_payment;

  v_response := jsonb_build_object(
    'payment', to_jsonb(v_payment),
    'invoice_id', v_invoice.id,
    'deposit', v_is_deposit,
    'replayed', false
  );
  insert into public.sales_payment_command_receipts(
    tenant_id, idempotency_key, payload_hash, payload_snapshot,
    response_snapshot, invoice_id, payment_id, created_by
  ) values (
    v_tenant, v_key, v_payload_hash, v_payload,
    v_response, v_invoice.id, v_payment.id, v_actor
  );

  perform set_config('app.inventory_idempotency_key', '', true);
  return v_response;
exception
  when others then
    perform set_config('app.payment_tax_command', '', true);
    perform set_config('app.inventory_idempotency_key', '', true);
    raise;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.create_sales_payment_erp_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_body text;
  v_customer_name text;
  v_invoice_route text;
  v_is_restore boolean := false;
  v_is_void boolean := false;
  v_payment public.sales_payments%rowtype;
  v_payment_method text;
  v_recorded_by text;
  v_voided_at timestamp with time zone;
  v_voided_by text;
begin
  if TG_OP = 'DELETE' then
    v_payment := OLD;

    -- A later physical purge of an already soft-deleted row must not replace
    -- the original cancellation timestamp or actor.
    if OLD.deleted_at is not null then
      return OLD;
    end if;
    v_is_void := true;
  else
    v_payment := NEW;
  end if;

  if TG_OP = 'UPDATE' then
    v_is_void := OLD.deleted_at is null and NEW.deleted_at is not null;
    v_is_restore := OLD.deleted_at is not null and NEW.deleted_at is null;
  end if;

  v_invoice_route := '/sales/invoices/' || v_payment.invoice_id::text;

  if v_is_void then
    v_voided_at := coalesce(v_payment.deleted_at, clock_timestamp());
    v_voided_by := public.erp_actor_display_name(
      coalesce(v_payment.deleted_by, auth.uid()),
      v_payment.tenant_id
    );

    -- Reuse the immutable notification identity. Realtime consumers therefore
    -- replace the received row instead of rendering another apparent payment.
    update public.erp_notifications as existing
       set type = 'sales_payment_voided',
           title = 'Pago anulado',
           route = v_invoice_route,
           severity = 'warning',
           data = existing.data || jsonb_strip_nulls(
             jsonb_build_object(
               'is_voided', true,
               'voided_at', v_voided_at,
               'voided_by_name', v_voided_by
             )
           )
     where existing.tenant_id = v_payment.tenant_id
       and existing.type = 'sales_payment_received'
       and existing.entity_type = 'sales_payment'
       and existing.entity_id = v_payment.id;

    if found then
      if TG_OP = 'DELETE' then
        return OLD;
      end if;
      return NEW;
    end if;

    -- Compatibility fallback for a payment created before notification
    -- persistence was available. The cancellation still gets one truthful row.
    select method.name
      into v_payment_method
      from public.payment_methods method
     where method.tenant_id = v_payment.tenant_id
       and method.id = v_payment.payment_method_id;

    select invoice.customer_name
      into v_customer_name
      from public.sales_invoices invoice
     where invoice.tenant_id = v_payment.tenant_id
       and invoice.id = v_payment.invoice_id;

    v_body := coalesce(nullif(v_payment.invoice_reference, ''), 'Pago');
    if coalesce(v_payment.amount, 0) > 0 then
      v_body := v_body
        || ' · $'
        || replace(to_char(round(v_payment.amount), 'FM999,999,999,990'), ',', '.');
    end if;

    insert into public.erp_notifications as existing (
      tenant_id,
      type,
      title,
      body,
      route,
      entity_type,
      entity_id,
      severity,
      data,
      occurred_at
    ) values (
      v_payment.tenant_id,
      'sales_payment_voided',
      'Pago anulado',
      v_body,
      v_invoice_route,
      'sales_payment',
      v_payment.id,
      'warning',
      jsonb_strip_nulls(jsonb_build_object(
        'payment_id', v_payment.id,
        'invoice_id', v_payment.invoice_id,
        'invoice_reference', v_payment.invoice_reference,
        'amount', v_payment.amount,
        'payment_method', v_payment_method,
        'customer_name', v_customer_name,
        'recorded_at', v_payment.created_at,
        'payment_date', v_payment.date,
        'reference', v_payment.reference,
        'is_voided', true,
        'voided_at', v_voided_at,
        'voided_by_name', v_voided_by
      )),
      v_payment.date
    ) on conflict (tenant_id, type, entity_type, entity_id) do update
      set title = excluded.title,
          body = excluded.body,
          route = excluded.route,
          severity = excluded.severity,
          data = existing.data || excluded.data,
          occurred_at = excluded.occurred_at;

    if TG_OP = 'DELETE' then
      return OLD;
    end if;
    return NEW;
  end if;

  -- Inserts that already arrive soft-deleted are imports, not new receipts.
  if NEW.deleted_at is not null then
    return NEW;
  end if;

  if TG_OP = 'UPDATE'
     and not v_is_restore
     and NEW.date is not distinct from OLD.date then
    return NEW;
  end if;

  select method.name
    into v_payment_method
    from public.payment_methods method
   where method.tenant_id = NEW.tenant_id
     and method.id = NEW.payment_method_id;

  select invoice.customer_name
    into v_customer_name
    from public.sales_invoices invoice
   where invoice.tenant_id = NEW.tenant_id
     and invoice.id = NEW.invoice_id;

  v_recorded_by := public.erp_actor_display_name(auth.uid(), NEW.tenant_id);
  v_body := coalesce(nullif(NEW.invoice_reference, ''), 'Pago');
  if coalesce(NEW.amount, 0) > 0 then
    v_body := v_body
      || ' · $'
      || replace(to_char(round(NEW.amount), 'FM999,999,999,990'), ',', '.');
  end if;

  if v_is_restore then
    update public.erp_notifications as existing
       set type = 'sales_payment_received',
           title = 'Nuevo pago recibido',
           body = v_body,
           route = '/sales/payments',
           severity = 'success',
           data = (
             existing.data
               - 'is_voided'
               - 'voided_at'
               - 'voided_by_name'
           ) || jsonb_build_object('payment_date', NEW.date),
           occurred_at = NEW.date
     where existing.tenant_id = NEW.tenant_id
       and existing.type = 'sales_payment_voided'
       and existing.entity_type = 'sales_payment'
       and existing.entity_id = NEW.id;

    if found then
      return NEW;
    end if;
  end if;

  insert into public.erp_notifications as existing (
    tenant_id,
    type,
    title,
    body,
    route,
    entity_type,
    entity_id,
    severity,
    data,
    occurred_at
  ) values (
    NEW.tenant_id,
    'sales_payment_received',
    'Nuevo pago recibido',
    v_body,
    '/sales/payments',
    'sales_payment',
    NEW.id,
    'success',
    jsonb_build_object(
      'payment_id', NEW.id,
      'invoice_id', NEW.invoice_id,
      'invoice_reference', NEW.invoice_reference,
      'amount', NEW.amount,
      'payment_method', v_payment_method,
      'customer_name', v_customer_name,
      'recorded_by_name', v_recorded_by,
      'recorded_at', NEW.created_at,
      'payment_date', NEW.date,
      'reference', NEW.reference
    ),
    NEW.date
  ) on conflict (tenant_id, type, entity_type, entity_id) do update
    set occurred_at = excluded.occurred_at,
        data = existing.data
          || jsonb_build_object('payment_date', NEW.date);

  return NEW;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.finish_mail_sync_run_v1(p_run_id uuid, p_result jsonb, p_error text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  update public.mail_sync_runs
     set finished_at = clock_timestamp(), result = p_result, error = left(p_error, 1000)
   where id = p_run_id;
$function$
;

CREATE OR REPLACE FUNCTION public.agent_today_bank_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare t uuid:=p_tenant_id; today date;
begin
  if p_actor is null or auth.uid() is distinct from p_actor or public.user_tenant_id() is distinct from t
    or not public.can_manage_tenant_accounting(t) or public.bank_mode_internal(t)<>'on' then return; end if;
  today:=public.tenant_business_date(t,p_now);
  return query
    select 'bank_closed:'||i.id,'bank_closed','calm','owner',20::numeric,i.created_at,i.created_at,
      jsonb_build_object('title','Cartola leída','detail',concat_ws(' · ',n.moves||' movimientos',n.pending||' por aclarar'),
        'import_id',i.id,'from',i.source_metadata->>'period_from','to',i.source_metadata->>'period_to',
        'movements',n.moves,'pending',n.pending,'closed',jsonb_build_object('operation',n.operations,
          'cardDeposit',n.cards,'rule',n.rules,'person',n.people,'elsewhere',n.aliases))
    from public.bank_statement_imports i cross join lateral (
      select count(*) as moves,
        count(*) filter(where d.close_kind='operation') as operations,
        count(*) filter(where d.close_kind='cardDeposit') as cards,
        count(*) filter(where d.close_kind='rule') as rules,
        count(*) filter(where not d.automatic and d.disposition='reconciled') as people,
        count(*) filter(where coalesce(d.disposition,'pending')='pending' and not rep.is_settled) as pending,
        count(*) filter(where coalesce(d.disposition,'pending')='pending' and rep.is_settled) as aliases
      from public.bank_statement_rows r left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
      cross join lateral public.bank_statement_row_repeat_internal(t,r.id) rep where r.import_id=i.id
    ) n where i.tenant_id=t and i.automatic and public.tenant_business_date(t,i.created_at) between today-1 and today
  union all
    select 'bank_question:'||r.id||':'||(q->>'version'),'bank_question','calm','owner',21::numeric,r.created_at,r.created_at,
      q||jsonb_build_object('amount',r.amount,'direction',r.direction,'booking_date',r.booking_date,'import_id',r.import_id)
      from public.bank_questions_internal(t) q join public.bank_statement_rows r
        on r.id=(q->>'row_id')::uuid and r.tenant_id=t
  union all
    select 'bank_unread:'||j.id,'bank_unread','calm','owner',22::numeric,j.created_at,j.created_at,
      jsonb_build_object('title','Cartola por revisar','message_id',j.message_id,'reason',j.error_code,
        'detail',case j.error_code when 'sender_unknown' then 'Remitente sin confirmar'
          when 'previous_missing' then 'Falta la cartola anterior' when 'account_ambiguous' then 'Cuenta sin identificar'
          when 'pdf_key_required' then 'PDF protegido' when 'pdf_attachment' then 'Adjunto por revisar'
          when 'reader_balance' then 'Saldos sin cuadrar' when 'reader_balance_mismatch' then 'Saldos sin cuadrar'
          else 'Lectura pendiente' end)
      from public.bank_autopilot_jobs j where j.tenant_id=t and j.mode='on' and j.state='failed'
        and j.message_id is not null and not exists(select from public.bank_statement_imports i
          where i.tenant_id=t and i.source_metadata->>'mail_message_id'=j.message_id::text)
  union all
    select 'bank_commission:'||(c->>'row_id')||':'||(c->>'version'),'bank_commission','calm','owner',23::numeric,
      (c->>'booking_date')::timestamptz,(c->>'booking_date')::timestamptz,
      c||'{"options":[{"option":0,"label":"Anotar comisión"}]}'::jsonb from public.bank_commissions_internal(t) c;
end $function$
;

create function pg_temp.patch_function(p_function regprocedure, p_old text, p_new text)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
begin
  if (length(v_source) - length(replace(v_source, p_old, ''))) / length(p_old) <> 1 then
    raise exception 'patch_function: % no calza una vez con «%»', p_function, left(p_old, 80);
  end if;
  execute replace(v_source, p_old, p_new);
end;
$$;
select pg_temp.patch_function('public.workshop_backup_policy_internal()'::regprocedure, $a$'bank_notice_payments', 'bank_reconciliation_undos', 'bank_watch'$a$, $b$'bank_reconciliation_undos', 'bank_watch'$b$);

drop function public.bank_notice_missing_internal(uuid);
drop function public.bank_notice_work_internal();
drop function public.bank_notice_note_internal(uuid, uuid, uuid, numeric, timestamptz);
drop function public.bank_notice_already_noted_internal(uuid, uuid, numeric);
drop function public.sales_payment_note_internal(uuid, uuid, uuid, uuid, text, numeric, timestamptz, text, text, text);
drop function public.bank_notice_look_internal(uuid, uuid, timestamptz);
drop function public.bank_notice_account_internal(uuid, text);
drop function public.bank_notice_queue_internal();
drop function public.bank_notice_mode_internal(uuid);
drop table public.bank_notice_payments;
drop function public.mail_sender_proof_v1(uuid, jsonb);
drop function public.mail_notices_without_proof_v1(integer);
drop function public.mail_sender_proven_internal(jsonb, text);
alter table public.mail_messages drop column sender_proof;

notify pgrst, 'reload schema';
commit;
