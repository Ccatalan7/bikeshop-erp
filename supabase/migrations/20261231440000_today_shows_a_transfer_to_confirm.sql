-- «Hoy» muestra la transferencia que falta confirmar (R-353).
--
-- El aviso con «Confirmar» suena en los teléfonos. Quien está frente al computador del taller, o lo descartó sin querer, la ve en
-- «Hoy»: quién, cuánto y con qué venta calza, y al tocarla se abre su página. Es la misma tarjeta del aviso (`bank_notice_card_internal`),
-- así que dicen lo mismo. Le sale a quien puede cobrar; la que oyó un teléfono en una cuenta que no se sabe si es del taller, sólo a su
-- dueño, igual que el aviso.
--
-- La lista se entera al tiro de que llegó una o de que alguien la contestó: la tabla avisa como las demás. Por eso el trabajo de cada dos
-- minutos ya no escribe la fila cuando no hay nada nuevo: cada escritura haría que todos volvieran a leer «Hoy».
--
-- Prueba: supabase/tests/today_shows_a_transfer_to_confirm.sql. Contrato: docs/architecture/hoy-cada-fila.md.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231440000_today_shows_a_transfer_to_confirm.sql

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

-- 1. Desde cuándo dice lo que dice, y escribir sólo si cambió ---------------------------------------------------------------------------
alter table public.bank_notice_payments add column told_at timestamptz;

select pg_temp.patch_function('public.bank_notice_ask_internal(public.bank_notice_payments)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_next timestamptz := clock_timestamp() + case when p_row.received_at > clock_timestamp() - interval '3 hours' then interval '0' else interval '15 minutes' end;
$old$, ''),
  jsonb_build_array(
$old$    v_opens := v_shown ? 'private' and not v_ask ? 'private';
    update public.bank_notice_payments notice
       set state = 'asked', invoice_id = (v_ask->>'invoice_id')::uuid, payment_id = null, decided_at = null,
           reason = case when v_shown = v_ask then notice.reason else v_ask->>'why' end,
           -- Suena la primera vez, y cuando pasa de ser de uno a ser de todos.
           told = case when v_shown = v_ask then notice.told else v_ask || jsonb_build_object('sound', v_shown is null or v_opens) end,
           asked_at = coalesce(notice.asked_at, clock_timestamp()), look_at = v_next
     where notice.id = p_row.id;
$old$,
$new$    if p_row.state = 'asked' and v_shown = v_ask then
      return 'asked';
    end if;
    v_opens := v_shown ? 'private' and not v_ask ? 'private';
    update public.bank_notice_payments notice
       set state = 'asked', invoice_id = (v_ask->>'invoice_id')::uuid, payment_id = null, decided_at = null, reason = v_ask->>'why',
           -- Suena la primera vez, y cuando pasa de ser de uno a ser de todos.
           told = v_ask || jsonb_build_object('sound', v_shown is null or v_opens), told_at = clock_timestamp(), asked_at = coalesce(notice.asked_at, clock_timestamp())
     where notice.id = p_row.id;
$new$),
  jsonb_build_array(
$old$  update public.bank_notice_payments notice
     set look_at = v_next, reason = case when notice.state = 'asked' then notice.reason else v_look->>'reason' end,
         state = case when notice.state = 'asked' then 'asked' else 'waiting' end
   where notice.id = p_row.id;
$old$,
$new$  update public.bank_notice_payments notice
     set reason = v_look->>'reason', state = 'waiting'
   where notice.id = p_row.id and notice.state <> 'asked' and (notice.state <> 'waiting' or notice.reason is distinct from v_look->>'reason');
$new$)));

select pg_temp.patch_function('public.bank_notice_answer_internal(uuid,uuid,uuid,text,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$         set told = jsonb_build_object('show', 'review', 'why', 'refused', 'invoice_id', p_invoice_id, 'sound', false), reason = 'refused ' || v_refused
$old$,
$new$         set told = jsonb_build_object('show', 'review', 'why', 'refused', 'invoice_id', p_invoice_id, 'sound', false), told_at = clock_timestamp(), reason = 'refused ' || v_refused
$new$)));

-- Lo que se está preguntando ya no espera turno: se mira en cada corrida. Son dos por semana y cada mirada toma 15 ms. Tampoco lo que quedó
-- en shadow, al pasar a preguntar: la primera corrida lo pregunta.
select pg_temp.patch_function('public.bank_notice_work_internal()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$in ('waiting', 'asked', 'shadow') and notice.look_at <= clock_timestamp()$a$, $b$in ('waiting', 'asked', 'shadow') and (notice.look_at <= clock_timestamp() or notice.state = 'shadow')$b$),
  jsonb_build_array($a$order by notice.received_at, notice.id limit 20 for update skip locked$a$, $b$order by notice.received_at, notice.id limit 60 for update skip locked$b$)));

create trigger table_changes_broadcast_insert after insert on public.bank_notice_payments
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.bank_notice_payments
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

-- 2. La fila ---------------------------------------------------------------------------------------------------------------------------------
select pg_temp.patch_function('public.agent_today_cash_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    from public.freight_to_record_internal(p_tenant_id) box
$old$,
$new$    from public.freight_to_record_internal(p_tenant_id) box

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
$new$)));

select pg_temp.patch_function('public.agent_today_kind_reaches_internal(text,jsonb,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    when p_kind = 'stock_buy' then$old$,
$new$    when p_kind = 'transfer_in' then public.can_note_sales_payment_internal(p_role, p_permissions)
    when p_kind = 'stock_buy' then$new$)));

-- La misma pregunta, para quien mira.
select pg_temp.patch_function('public.agent_today_kind_reaches_me_internal(uuid,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$p_kind not in ('stock_buy', 'web_transfer', 'cash_count', 'freight_pay')$a$, $b$p_kind not in ('stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'transfer_in')$b$),
  jsonb_build_array(
$old$      or (p_kind = 'stock_buy' and p_tenant = any (public.rls_purchase_tenant_ids()))
$old$,
$new$      or (p_kind = 'stock_buy' and p_tenant = any (public.rls_purchase_tenant_ids()))
      or (p_kind = 'transfer_in' and exists (select 1 from public.user_profiles person where person.user_id = auth.uid() and person.tenant_id = p_tenant and person.is_active
                                                and public.can_note_sales_payment_internal(person.role, person.permissions)))
$new$)));

-- Lo que uno no ve no está hecho: la que es de una persona no sale en la lista de los demás. Y la que nadie contestó a tiempo dejó de
-- ser de hoy sin que nadie la hiciera.
select pg_temp.patch_function('public.agent_today_v1()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$         and (i.kind not in ('task', 'tasks_old')
$old$,
$new$         and not (i.kind = 'transfer_in' and exists (select 1 from public.bank_notice_payments notice
                    where notice.tenant_id = v_tenant and 'transfer_in:' || notice.id = i.item_key and notice.state = 'asked'))
         and (i.kind not in ('task', 'tasks_old')
$new$),
  jsonb_build_array(
$old$               when i.kind = 'visit' and i.snapshot->>'said' is null then 'moved'
$old$,
$new$               when i.kind = 'visit' and i.snapshot->>'said' is null then 'moved'
               when i.kind = 'transfer_in' and not exists (select 1 from public.bank_notice_payments notice
                      where notice.tenant_id = v_tenant and 'transfer_in:' || notice.id = i.item_key and (notice.answer is not null or notice.payment_id is not null)) then 'moved'
$new$)));

select pg_temp.patch_function('public.agent_today_team_internal(uuid,uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$array['stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'owner']$a$, $b$array['stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'transfer_in', 'owner']$b$)));

-- La plata ya entró y los libros no lo saben. La que calza es un toque.
select pg_temp.patch_function('public.agent_today_points_internal(text,text,text,numeric,jsonb,timestamptz,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  elsif p_kind = 'task' then
$old$,
$new$  elsif p_kind = 'transfer_in' then
    v_why := v_why || jsonb_build_object('c', 'unrecorded', 'p', case when (p_data#>>'{transfer,sure}')::boolean then 34 else 24 end, 'at', p_data#>>'{transfer,at}');
  elsif p_kind = 'task' then
$new$)));

select pg_temp.patch_function('public.agent_today_title_internal(text,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$      when 'freight_pay' then 'Flete por anotar'
$old$,
$new$      when 'freight_pay' then 'Flete por anotar'
      when 'transfer_in' then 'Transferencia de ' || coalesce(p_data#>>'{transfer,payer}', 'un cliente')
$new$)));

select pg_temp.patch_function('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
$old$,
$new$      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
      when 'transfer_in' then 'Confirmar la transferencia de ' || coalesce(p_data#>>'{transfer,payer}', 'un cliente')
$new$),
  jsonb_build_array(
$old$    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
$old$,
$new$    case when p_kind = 'transfer_in' then concat_ws(' · ', public.agent_money_internal((p_data#>>'{transfer,amount}')::numeric), p_data#>>'{transfer,words}',
           'avisó el banco ' || public.agent_today_ago_internal((p_data#>>'{transfer,at}')::timestamptz, p_now, p_zone)) end,
    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
$new$)));

-- Quién la contestó, o quién la cobró en el mesón.
select pg_temp.patch_function('public.agent_today_done_by_internal(uuid,text,text,jsonb,timestamptz,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$     where p_kind = 'order_enter' and e.aspect = 'received' and e.at <= p_at
$old$,
$new$     where p_kind = 'order_enter' and e.aspect = 'received' and e.at <= p_at
    union all
    select 3, null::jsonb, coalesce(notice.answered_by, receipt.created_by), coalesce(notice.answered_at, notice.decided_at), false
      from public.bank_notice_payments notice
      left join public.sales_payment_command_receipts receipt on receipt.tenant_id = p_tenant_id and receipt.payment_id = notice.payment_id
     where p_kind = 'transfer_in' and notice.tenant_id = p_tenant_id and notice.id = v_id and notice.decided_at <= p_at
       and coalesce(notice.answered_by, receipt.created_by) is not null
$new$)));

commit;
