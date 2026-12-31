-- La conciliación sabe qué pago confirmó una persona (R-353).
--
-- Quien confirma una transferencia desde el teléfono, o elige su venta en «Revisar», dice de qué pago es ese aviso. El motor del banco lo
-- adivinaba: por el nombre del cliente, o porque la venta se anotó dentro de las dos horas. Con alguien que paga por otro y una respuesta
-- a la noche no calza ninguno de los dos, y al llegar la cartola preguntaba otra vez lo mismo.
--
-- Cada aviso lleva `payment_id` si de él salió un pago que sigue ahí. El motor sin publicar no lo mira y sigue como estaba. También va lo
-- que oyó un teléfono y no llegó por correo, y deja de ir el que alguien dijo que no es de una venta.
--
-- La regla está en lib/modules/accounting/bank_reconciliation/services/bank_transfer_notices.dart. Prueba:
-- supabase/tests/a_notice_rules_out_a_sale.sql y test/unit/bank_transfer_notices_test.dart; examen, tool/bank_engine/exam.dart confirmed.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231450000_the_statement_knows_what_was_confirmed.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_was text, p_is text)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
begin
  if (length(v_source) - length(replace(v_source, p_was, ''))) / length(p_was) <> 1 then
    raise exception 'patch_function: % no calza una vez con «%»', p_function, left(p_was, 80);
  end if;
  execute replace(v_source, p_was, p_is);
end;
$$;

select pg_temp.patch_function('public.bank_facts_internal(uuid,uuid)'::regprocedure,
$was$    'notices',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'amount',(m.facts->>'amount')::numeric,
        'payer',btrim(m.facts->>'payer'),'received_at',m.received_at,'bank_day',public.transfer_bank_day_internal(
          m.received_at at time zone (select coalesce(nullif(btrim(shop.timezone),''),'America/Santiago') from public.tenants shop where shop.id=t)))
        order by m.received_at,m.id)
      from public.mail_messages m where m.tenant_id=t and m.kind='transfer' and m.direction='in'
        and m.received_at>=(v_start-90)::timestamptz and m.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
        and btrim(coalesce(m.facts->>'payer',''))<>''),'[]'),
$was$,
$is$    'notices',coalesce((select jsonb_agg(jsonb_build_object('id',said.id,'amount',said.amount,'payer',said.payer,'received_at',said.at,
        'bank_day',public.transfer_bank_day_internal(said.at at time zone (select coalesce(nullif(btrim(shop.timezone),''),'America/Santiago') from public.tenants shop where shop.id=t)))
          ||case when paid.id is null then '{}' else jsonb_build_object('payment_id',paid.id) end order by said.at,said.id)
      from (
        select m.id,m.received_at as at,(m.facts->>'amount')::numeric as amount,coalesce(nullif(btrim(m.facts->>'payer'),''),n.heard->>'payer') as payer,n.state,n.reason,n.payment_id
          from public.mail_messages m left join public.bank_notice_payments n on n.tenant_id=t and n.message_id=m.id
          where m.tenant_id=t and m.kind='transfer' and m.direction='in' and m.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
        union all
        -- Lo que oyó un teléfono y no llegó por correo. Si no dice la cuenta puede ser plata de esa persona: va sólo si salió un pago.
        select n.id,n.received_at,(n.heard->>'amount')::numeric,n.heard->>'payer',n.state,n.reason,n.payment_id
          from public.bank_notice_payments n
          where n.tenant_id=t and n.message_id is null and n.heard->>'stop' is null and (n.heard->>'account'='ours' or n.state='noted')
      ) said
      left join public.sales_payments paid on paid.tenant_id=t and paid.id=said.payment_id and paid.deleted_at is null and said.state='noted'
      where said.payer is not null and said.at>=(v_start-90)::timestamptz and said.reason is distinct from 'not_a_sale'),'[]'),
$is$);

commit;
