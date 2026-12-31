-- Vuelta atrás de 20261231440000: saca de «Hoy» la transferencia por confirmar.
--   bash scripts/db/query.sh production --write --file supabase/manual_checks/recovery/rollback_20261231440000_today_shows_a_transfer_to_confirm.sql
-- El aviso del teléfono y su página siguen igual. La app que ya conoce la fila deja de recibirla, y no pasa nada más.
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

select pg_temp.patch_function('public.bank_notice_answer_internal(uuid,uuid,uuid,text,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$         set told = jsonb_build_object('show', 'review', 'why', 'refused', 'invoice_id', p_invoice_id, 'sound', false), told_at = clock_timestamp(), reason = 'refused ' || v_refused
$new$, $old$         set told = jsonb_build_object('show', 'review', 'why', 'refused', 'invoice_id', p_invoice_id, 'sound', false), reason = 'refused ' || v_refused
$old$)));
select pg_temp.patch_function('public.bank_notice_work_internal()'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$in ('waiting', 'asked', 'shadow') and (notice.look_at <= clock_timestamp() or notice.state = 'shadow')$new$, $old$in ('waiting', 'asked', 'shadow') and notice.look_at <= clock_timestamp()$old$),
  jsonb_build_array($new$order by notice.received_at, notice.id limit 60 for update skip locked$new$, $old$order by notice.received_at, notice.id limit 20 for update skip locked$old$)));
select pg_temp.patch_function('public.agent_today_cash_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$    from public.freight_to_record_internal(p_tenant_id) box

  union all
  -- Lo que avisó un banco y nadie ha dicho de qué venta es (20261231440000). Si cambia lo que dice, vuelve aunque la hayan dejado para después.
  select 'transfer_in:' || notice.id, 'transfer_in', 'first', 'shop', 20::numeric, notice.received_at, coalesce(notice.told_at, notice.asked_at),
         jsonb_strip_nulls(jsonb_build_object('transfer', jsonb_build_object(
           'id', notice.id, 'amount', card.said->'amount', 'payer', card.said->>'payer', 'words', card.said->>'words',
           'sure', nullif(card.said->>'show' = 'confirm', false), 'at', notice.received_at)))
    from public.bank_notice_payments notice
   cross join lateral (select public.bank_notice_card_internal(notice, notice.told) as said) card
   where notice.tenant_id = p_tenant_id and notice.state = 'asked'
     and (not notice.told ? 'private' or notice.heard->>'by' = p_actor::text)
$new$, $old$    from public.freight_to_record_internal(p_tenant_id) box
$old$)));
select pg_temp.patch_function('public.agent_today_kind_reaches_internal(text,jsonb,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$    when p_kind = 'transfer_in' then public.can_note_sales_payment_internal(p_role, p_permissions)
    when p_kind = 'stock_buy' then$new$, $old$    when p_kind = 'stock_buy' then$old$)));
select pg_temp.patch_function('public.agent_today_kind_reaches_me_internal(uuid,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$p_kind not in ('stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'transfer_in')$new$, $old$p_kind not in ('stock_buy', 'web_transfer', 'cash_count', 'freight_pay')$old$),
  jsonb_build_array($new$      or (p_kind = 'stock_buy' and p_tenant = any (public.rls_purchase_tenant_ids()))
      or (p_kind = 'transfer_in' and exists (select 1 from public.user_profiles person where person.user_id = auth.uid() and person.tenant_id = p_tenant and person.is_active
                                                and public.can_note_sales_payment_internal(person.role, person.permissions)))
$new$, $old$      or (p_kind = 'stock_buy' and p_tenant = any (public.rls_purchase_tenant_ids()))
$old$)));
select pg_temp.patch_function('public.agent_today_v1()'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$         and not (i.kind = 'transfer_in' and exists (select 1 from public.bank_notice_payments notice
                    where notice.tenant_id = v_tenant and 'transfer_in:' || notice.id = i.item_key and notice.state = 'asked'))
         and (i.kind not in ('task', 'tasks_old')
$new$, $old$         and (i.kind not in ('task', 'tasks_old')
$old$),
  jsonb_build_array($new$               when i.kind = 'visit' and i.snapshot->>'said' is null then 'moved'
               when i.kind = 'transfer_in' and not exists (select 1 from public.bank_notice_payments notice
                      where notice.tenant_id = v_tenant and 'transfer_in:' || notice.id = i.item_key and (notice.answer is not null or notice.payment_id is not null)) then 'moved'
$new$, $old$               when i.kind = 'visit' and i.snapshot->>'said' is null then 'moved'
$old$)));
select pg_temp.patch_function('public.agent_today_team_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$array['stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'transfer_in', 'owner']$new$, $old$array['stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'owner']$old$)));
select pg_temp.patch_function('public.agent_today_points_internal(text,text,text,numeric,jsonb,timestamptz,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$  elsif p_kind = 'transfer_in' then
    v_why := v_why || jsonb_build_object('c', 'unrecorded', 'p', case when (p_data#>>'{transfer,sure}')::boolean then 34 else 24 end, 'at', p_data#>>'{transfer,at}');
  elsif p_kind = 'task' then
$new$, $old$  elsif p_kind = 'task' then
$old$)));
select pg_temp.patch_function('public.agent_today_title_internal(text,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$      when 'freight_pay' then 'Flete por anotar'
      when 'transfer_in' then 'Transferencia de ' || coalesce(p_data#>>'{transfer,payer}', 'un cliente')
$new$, $old$      when 'freight_pay' then 'Flete por anotar'
$old$)));
select pg_temp.patch_function('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
      when 'transfer_in' then 'Confirmar la transferencia de ' || coalesce(p_data#>>'{transfer,payer}', 'un cliente')
$new$, $old$      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
$old$),
  jsonb_build_array($new$    case when p_kind = 'transfer_in' then concat_ws(' · ', public.agent_money_internal((p_data#>>'{transfer,amount}')::numeric), p_data#>>'{transfer,words}',
           'avisó el banco ' || public.agent_today_ago_internal((p_data#>>'{transfer,at}')::timestamptz, p_now, p_zone)) end,
    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
$new$, $old$    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
$old$)));
select pg_temp.patch_function('public.agent_today_done_by_internal(uuid,text,text,jsonb,timestamptz,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($new$     where p_kind = 'order_enter' and e.aspect = 'received' and e.at <= p_at
    union all
    select 3, null::jsonb, coalesce(notice.answered_by, receipt.created_by), coalesce(notice.answered_at, notice.decided_at), false
      from public.bank_notice_payments notice
      left join public.sales_payment_command_receipts receipt on receipt.tenant_id = p_tenant_id and receipt.payment_id = notice.payment_id
     where p_kind = 'transfer_in' and notice.tenant_id = p_tenant_id and notice.id = v_id and notice.decided_at <= p_at
       and coalesce(notice.answered_by, receipt.created_by) is not null
$new$, $old$     where p_kind = 'order_enter' and e.aspect = 'received' and e.at <= p_at
$old$)));

create or replace function public.bank_notice_ask_internal(p_row public.bank_notice_payments)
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
revoke all on function public.bank_notice_ask_internal(public.bank_notice_payments) from public, anon, authenticated, service_role;
drop trigger table_changes_broadcast_insert on public.bank_notice_payments;
drop trigger table_changes_broadcast_update on public.bank_notice_payments;
alter table public.bank_notice_payments drop column told_at;
commit;
