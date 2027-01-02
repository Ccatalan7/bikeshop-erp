-- Un cobro de WhatsApp se anota solo y como lo que es (R-401).
--
-- Meta cobra los mensajes de WhatsApp con la tarjeta del banco y manda un recibo por correo: cuántos dólares y de qué
-- días. En la cartola la línea dice sólo «FACEBK». El ERP recibía los dos y no los juntaba: los cuatro cobros de
-- septiembre a diciembre quedaron como «Publicidad en Facebook / Instagram», que el taller nunca ha comprado, y los cinco
-- recibos seguían pendientes en el correo.
--
-- 1. SE LEE. El recibo deja en los datos del correo el servicio, los dólares y los días (`facts.charge`). Sólo el formato
--    de `business.whatsapp.com`; si cambia, no dice nada y todo sigue como antes.
-- 2. SE JUNTA. Cuando la cartola trae el cargo, el gasto nace con el monto exacto del banco, en «Servicios Digitales» y
--    diciendo qué días paga. Tiene que haber una sola pareja posible: a lo más cinco días de diferencia y un dólar parecido
--    al del último cobro. El correo tiene que venir firmado por su dominio. Con dos posibles, o con un gasto de ese monto
--    ya anotado, no anota nada y decide el camino de siempre.
-- 3. SE CIERRA. Es una operación registrada, así que la cartola la calza sola y sin preguntar.
--
-- Va al preparar cada mirada del banco (`bank_prepare_internal`), sólo con la conciliación automática prendida. Si falla,
-- la mirada sigue igual.
--
-- Contrato: docs/architecture/bank-reconciliation-contract.md, «A charge with a mailed receipt»
-- Prueba: supabase/tests/a_card_charge_is_what_its_receipt_says.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20270101210000_a_card_charge_is_what_its_receipt_says.sql
begin;
set local lock_timeout = '3s';
set local statement_timeout = '60s';

do $guard$
declare
  v_old record;
begin
  for v_old in select * from (values
      ('bank_prepare_internal', '1ea30c15128bcfd8080e206de5071003'),
      ('mail_extract_facts_internal', '3ae8ff66a0403493e84287096d21a503'),
      ('mail_message_state_parts_internal', 'ccc0971473750053a17e01e759060557')) as known(name, body)
  loop
    if (select md5(prosrc) from pg_proc
         where pronamespace = 'public'::regnamespace and proname = v_old.name) is distinct from v_old.body then
      raise exception '% cambió desde que se escribió esta migración', v_old.name;
    end if;
  end loop;
end;
$guard$;

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;

-- Lo que dice el recibo ---------------------------------------------------------------------------------------
create function public.mail_service_charge_internal(p_body text, p_from text)
returns jsonb
language plpgsql
immutable
set search_path to 'pg_catalog'
as $$
declare
  v_body text := regexp_replace(translate(coalesce(p_body, ''), chr(160) || chr(8239), '  '), '\s+', ' ', 'g');
  v_months constant text[] := array['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  v_amount text[];
  v_days text[];
  v_usd numeric;
  v_first int;
  v_last int;
begin
  if lower(split_part(coalesce(p_from, ''), '@', 2)) <> 'business.whatsapp.com' then return null; end if;
  v_amount := regexp_match(v_body, 'Importe facturado\s*(?:US)?\$\s*(\d{1,3}(?:\.\d{3})*,\d{2}|\d+,\d{2}|\d+\.\d{2})(?!\d)', 'i');
  v_days := regexp_match(v_body, 'Intervalo de fechas\s*(\d{1,2}) ([a-z]{3})[a-z]*\.? (\d{4}),.{1,24}? - (\d{1,2}) ([a-z]{3})[a-z]*\.? (\d{4})', 'i');
  if v_amount is null or v_days is null then return null; end if;
  v_usd := case when v_amount[1] like '%,%' then replace(replace(v_amount[1], '.', ''), ',', '.') else v_amount[1] end::numeric;
  v_first := array_position(v_months, lower(v_days[2]));
  v_last := array_position(v_months, lower(v_days[5]));
  if v_usd <= 0 or v_first is null or v_last is null then return null; end if;
  return jsonb_build_object('service', 'WhatsApp', 'usd', v_usd,
    'from', make_date(v_days[3]::int, v_first, v_days[1]::int), 'to', make_date(v_days[6]::int, v_last, v_days[4]::int));
exception when others then
  -- Un día que no existe o un número roto: el correo se guarda igual.
  return null;
end;
$$;

create function public.service_charge_words_internal(p_charge jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select (p_charge->>'service') || ' del ' || said.first || ' al ' || said.last || ' ' || extract(year from (p_charge->>'to')::date)
         || ' · US$' || replace(to_char((p_charge->>'usd')::numeric, 'FM999999990.00'), '.', ',')
    from (select extract(day from (p_charge->>'from')::date) || ' ' || (m.names)[extract(month from (p_charge->>'from')::date)::int] as first,
                 extract(day from (p_charge->>'to')::date) || ' ' || (m.names)[extract(month from (p_charge->>'to')::date)::int] as last
            from (select array['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic']) m(names)) said
$$;

select pg_temp.patch_function('public.mail_extract_facts_internal(text,text,text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$  return v_facts;
end;$old$,
$new$  -- El recibo de un servicio que se cobra solo: cuánto y de qué días (20270101210000).
  if public.mail_service_charge_internal(p_body, p_from_address) is not null then
    v_facts := v_facts || jsonb_build_object('charge', public.mail_service_charge_internal(p_body, p_from_address));
  end if;

  return v_facts;
end;$new$)));

-- Un recibo que ya tiene su gasto está hecho ------------------------------------------------------------------
select pg_temp.patch_function((select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace
    and proname = 'mail_message_state_parts_internal'), jsonb_build_array(jsonb_build_array(
$old$    v_action := case when m.kind = 'supplier_invoice' then 'register_purchase' else 'register_expense' end;
    if v_folio is not null then$old$,
$new$    v_action := case when m.kind = 'supplier_invoice' then 'register_purchase' else 'register_expense' end;
    select e.id, e.created_at, e.created_by into v_row
      from public.mail_message_links l
      join public.expenses e on e.id = l.record_id and e.tenant_id = m.tenant_id
     where l.message_id = m.id and l.record_type = 'expense' and e.posting_status = 'posted'
     order by e.created_at desc limit 1;
    if found then
      v_done := true; v_at := v_row.created_at; v_who := v_row.created_by;
      v_text := 'Ya está en Gastos';
    elsif v_folio is not null then$new$)));

-- Anotarlo ----------------------------------------------------------------------------------------------------
-- El gasto de un recibo, con lo que de verdad descontó el banco. Lo usa la cartola, y quien sepa el monto antes que ella.
create function public.service_charge_note_internal(p_message_id uuid, p_account_id uuid, p_amount numeric, p_paid_on date)
returns public.expenses
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_mail public.mail_messages%rowtype;
  v_method public.payment_methods%rowtype;
  v_account public.accounts%rowtype;
  v_category uuid;
  v_zone text;
  v_expense public.expenses%rowtype;
begin
  select * into v_mail from public.mail_messages where id = p_message_id for update;
  if not found or not v_mail.facts ? 'charge' or coalesce(p_amount, 0) <= 0 then return null; end if;
  if not coalesce(public.mail_sender_proven_internal(v_mail.sender_proof, v_mail.from_address), false) then return null; end if;
  if exists (select 1 from public.mail_message_links l where l.message_id = v_mail.id and l.record_type = 'expense') then return null; end if;
  select category.id, category.default_account_id into v_category, v_account.id
    from public.expense_categories category
   where category.tenant_id = v_mail.tenant_id and lower(btrim(category.name)) = 'servicios digitales' and category.default_account_id is not null
   order by category.id limit 1;
  select * into v_account from public.accounts where tenant_id = v_mail.tenant_id and id = v_account.id and is_active;
  select * into v_method from public.payment_methods method
   where method.tenant_id = v_mail.tenant_id and method.account_id = p_account_id and method.is_active and method.usage_scope in ('outbound', 'both')
   order by method.code = 'card' desc, method.code, method.id limit 1;
  if v_account.id is null or v_method.id is null then return null; end if;
  select coalesce(nullif(btrim(shop.timezone), ''), 'America/Santiago') into v_zone from public.tenants shop where shop.id = v_mail.tenant_id;
  v_expense := public.post_paid_expense_internal(v_method, null, v_account, v_category, null, 'Meta', null, 'other', null, null,
    (p_paid_on + time '12:00') at time zone v_zone, p_amount, 0, public.service_charge_words_internal(v_mail.facts->'charge'));
  insert into public.mail_message_links (tenant_id, message_id, record_type, record_id, is_primary, source, confidence)
  values (v_mail.tenant_id, v_mail.id, 'expense', v_expense.id, true, 'document', 1);
  perform public.mail_state_mark_stale_internal(v_mail.tenant_id, array[v_mail.id], array['service_invoice']);
  return v_expense;
end;
$$;

-- Los cargos de la cartola que tienen su recibo. Devuelve cuántos anotó.
create function public.bank_note_service_charges_internal(t uuid, a uuid)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_zone text;
  v_rate numeric;
  v_pair record;
  v_expense public.expenses%rowtype;
  v_noted integer := 0;
begin
  if not exists (select 1 from public.mail_messages m where m.tenant_id = t and m.kind = 'service_invoice' and m.facts ? 'charge'
                   and not exists (select 1 from public.mail_message_links l where l.message_id = m.id and l.record_type = 'expense')) then
    return 0;
  end if;
  select coalesce(nullif(btrim(shop.timezone), ''), 'America/Santiago') into v_zone from public.tenants shop where shop.id = t;
  -- A cuánto salió el dólar en el último cobro anotado.
  select paid.total_amount / (m.facts->'charge'->>'usd')::numeric into v_rate
    from public.mail_message_links l
    join public.mail_messages m on m.id = l.message_id and m.tenant_id = t and m.facts ? 'charge'
    join public.expenses paid on paid.id = l.record_id and paid.tenant_id = t and paid.posting_status = 'posted'
   where l.tenant_id = t and l.record_type = 'expense'
   order by paid.issue_date desc limit 1;
  for v_pair in
    with receipt as (
      select m.id, (m.received_at at time zone v_zone)::date as day, (m.facts->'charge'->>'usd')::numeric as usd
        from public.mail_messages m
       where m.tenant_id = t and m.kind = 'service_invoice' and m.direction = 'in' and m.facts ? 'charge'
         and public.mail_sender_proven_internal(m.sender_proof, m.from_address)
         and not exists (select 1 from public.mail_message_links l where l.message_id = m.id and l.record_type = 'expense')
    ), charged as (
      select r.id, r.booking_date as day, r.amount
        from public.bank_statement_rows r
        join public.bank_statement_imports i on i.id = r.import_id and i.tenant_id = t and i.erp_account_id = a
        left join public.bank_reconciliation_row_decisions d on d.row_id = r.id
       where r.tenant_id = t and r.direction = 'debit' and r.description ~* '\m(facebk|whatsapp)\M'
         and coalesce(d.disposition, 'pending') = 'pending'
         and not public.bank_held_internal(t, a, r)
         and not (select x.is_settled from public.bank_statement_row_repeat_internal(t, r.id) x)
    ), pair as (
      select receipt.id as message_id, charged.day, charged.amount,
             count(*) over (partition by receipt.id) as charges, count(*) over (partition by charged.id) as receipts
        from receipt
        join charged on charged.day between receipt.day - 1 and receipt.day + 5
         and charged.amount / receipt.usd between coalesce(v_rate * 0.85, 500) and coalesce(v_rate * 1.15, 2000)
    )
    select * from pair where charges = 1 and receipts = 1 order by day, message_id
  loop
    -- Si alguien ya lo anotó, la cartola lo calza sola: no nace un segundo gasto.
    continue when exists (
      select 1 from public.expenses e
       where e.tenant_id = t and e.posting_status = 'posted' and e.total_amount = v_pair.amount
         and (e.issue_date at time zone v_zone)::date between v_pair.day - 5 and v_pair.day + 1);
    v_expense := public.service_charge_note_internal(v_pair.message_id, a, v_pair.amount, v_pair.day);
    if v_expense.id is not null then v_noted := v_noted + 1; end if;
  end loop;
  return v_noted;
exception when others then
  raise warning 'bank_note_service_charges_internal: % %', sqlstate, sqlerrm;
  return 0;
end;
$$;

select pg_temp.patch_function((select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace
    and proname = 'bank_prepare_internal'), jsonb_build_array(jsonb_build_array(
$old$  f:=public.bank_facts_internal(j.tenant_id,j.account_id);$old$,
$new$  -- Los cargos que tienen su recibo en el correo se anotan antes de mirar (20270101210000).
  if j.mode='on' then perform public.bank_note_service_charges_internal(j.tenant_id,j.account_id); end if;
  f:=public.bank_facts_internal(j.tenant_id,j.account_id);$new$)));

revoke all on function public.mail_service_charge_internal(text, text), public.service_charge_words_internal(jsonb),
  public.service_charge_note_internal(uuid, uuid, numeric, date), public.bank_note_service_charges_internal(uuid, uuid)
  from public, anon, authenticated;
comment on function public.service_charge_note_internal(uuid, uuid, numeric, date) is
  'El gasto de un cobro que avisó su recibo por correo, con lo que descontó el banco (20270101210000).';
comment on function public.bank_note_service_charges_internal(uuid, uuid) is
  'Anota los cargos de la cartola que tienen su recibo en el correo, antes de que la mire el motor (20270101210000).';

-- Los recibos que ya llegaron.
update public.mail_messages m
   set facts = m.facts || jsonb_build_object('charge', public.mail_service_charge_internal(m.body_text, m.from_address))
 where m.kind = 'service_invoice' and m.direction = 'in' and public.mail_service_charge_internal(m.body_text, m.from_address) is not null;

commit;
