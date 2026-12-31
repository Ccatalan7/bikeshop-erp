-- El examen de «una transferencia le pregunta al teléfono» (R-353) y «el aviso del banco anota el pago» (R-348): la regla contra todos los
-- avisos reales, sabiendo en cada momento sólo lo que se sabía, y comparada con lo que después anotó la gente. Lo que importa son
-- `otra_venta` y `pregunta_otra`: tienen que ser cero.
--
--   scripts/db/query.sh production --file scripts/db/bank_notice_exam.sql
--
-- Sólo lee, y no muestra nombres, montos ni números de venta. Mira cada aviso al llegar y a los tres minutos de cada venta que nació en
-- los cinco días siguientes, que es cuando puede calzar. Una venta se mira con el estado que tenía: si era un borrador, no se anota.
-- `sin_comprobar`: calzaba y el correo no trae el «sí» de quién lo mandó. Se corre antes de encenderlo y después de cambiar la regla.
-- `pregunta_…` es lo que se le propone a una persona con «Confirmar», también con un borrador; `revisa`, lo que suena sólo con «Revisar».
with notices as materialized (
  select m.tenant_id, m.id, m.received_at, public.clp_round((m.facts->>'amount')::numeric) as amount, m.facts->>'payer' as payer,
         split_part(m.from_address, '@', 2) as bank, m.sender_proof is not null as read,
         public.mail_sender_proven_internal(m.sender_proof, m.from_address) as proven
    from public.mail_messages m
    join public.mail_mailboxes box on box.id = m.mailbox_id and box.is_active
   where m.kind = 'transfer' and m.direction = 'in' and m.sender_party_type = 'bank' and m.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
), born as materialized (
  select n.id, sale.created_at + interval '181 seconds' as at
    from notices n
    join public.sales_invoices sale on sale.tenant_id = n.tenant_id and sale.total >= n.amount
     and sale.created_at > n.received_at - interval '3 minutes' and sale.created_at < n.received_at + interval '5 days'
    left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = sale.tenant_id
   where public.mail_names_match_internal(n.payer, coalesce(customer.name, sale.customer_name))
), looks as materialized (
  select n.id, moment.at, public.bank_notice_look_internal(n.tenant_id, public.bank_notice_of_mail_internal(n.tenant_id, n.id, moment.at), moment.at) as look
    from notices n cross join lateral (select n.received_at as at union select born.at from born where born.id = n.id) moment
), judged as materialized (
  -- El estado que tenía la venta en ese momento: el último que quedó escrito antes.
  select looks.id, looks.at, looks.look->>'state' as state, looks.look->>'reason' as reason, (looks.look->>'invoice_id')::uuid as sale_id,
         coalesce((
           select public.sales_invoice_is_unposted(operation.new_status) from public.inventory_accounting_operations operation
            where operation.document_type = 'sales_invoice' and operation.document_id = (looks.look->>'invoice_id')::uuid and operation.outcome = 'completed'
              and operation.new_status is not null and operation.started_at <= looks.at
            order by operation.started_at desc limit 1), false) as was_draft
    from looks
), decided as materialized (
  -- La primera respuesta que no sea «esperar» (o que no fuera un borrador); si no hubo, la última espera.
  select distinct on (judged.id) judged.id, judged.at, judged.sale_id, judged.was_draft,
         case when judged.was_draft then 'waiting' else judged.state end as state, case when judged.was_draft then 'draft' else judged.reason end as reason
    from judged
   order by judged.id, (judged.was_draft or judged.state = 'waiting' and judged.reason <> 'proof_unread'), judged.at
), asked as materialized (
  -- La primera vez que se propone una venta; si nunca, si al menos suena.
  select looks.id, (array_agg((looks.look->'ask'->>'invoice_id')::uuid order by looks.at) filter (where looks.look->'ask'->>'show' = 'confirm' and not looks.look->'ask' ? 'wait'))[1] as sale_id,
         bool_or(looks.look->'ask'->>'show' = 'review') as reviews
    from looks group by looks.id
), noted as materialized (
  select distinct on (n.id) n.id, payment.invoice_id, payment.created_at
    from notices n
    join public.sales_payments payment on payment.tenant_id = n.tenant_id and payment.amount = n.amount and payment.deleted_at is null
     and payment.date >= n.received_at - interval '3 days' and payment.date < n.received_at + interval '10 days'
    join public.sales_invoices sale on sale.id = payment.invoice_id and sale.tenant_id = n.tenant_id
    left join public.customers customer on customer.id = sale.customer_id and customer.tenant_id = sale.tenant_id
   where public.mail_names_match_internal(n.payer, coalesce(customer.name, sale.customer_name))
   order by n.id, abs(extract(epoch from payment.created_at - n.received_at))
), result as (
  select n.id, n.bank, n.proven, n.read, d.state, d.reason, d.at, d.sale_id, noted.invoice_id as by_hand, noted.created_at as by_hand_at,
         d.state = 'match' or d.reason in ('proof_unread', 'not_proven') as fits, asked.sale_id as asks, coalesce(asked.reviews, false) as reviews
    from notices n join decided d on d.id = n.id join asked on asked.id = n.id left join noted on noted.id = n.id
)
select coalesce(result.bank, 'TODOS') as banco, count(*) as avisos, count(*) filter (where proven) as comprobados, count(*) filter (where not read) as sin_leer,
       count(asks) as pregunta, count(*) filter (where asks = by_hand) as pregunta_misma, count(*) filter (where asks <> by_hand) as pregunta_otra,
       count(*) filter (where asks is null and reviews) as revisa, count(*) filter (where asks is null and not reviews) as no_suena,
       count(*) filter (where fits) as calzan, count(*) filter (where state = 'match') as anota, count(*) filter (where fits and state <> 'match') as sin_comprobar,
       count(*) filter (where fits and by_hand = sale_id) as misma_venta, count(*) filter (where fits and by_hand <> sale_id) as otra_venta,
       count(*) filter (where fits and by_hand is null) as nadie_lo_anoto,
       count(*) filter (where not fits and by_hand is not null) as los_anoto_la_gente,
       round(percentile_cont(0.5) within group (order by extract(epoch from by_hand_at - at) / 60) filter (where fits and by_hand = sale_id)) as minutos_antes_que_la_gente,
       string_agg(distinct reason, ', ') filter (where not fits) as por_que_no
  from result group by rollup (result.bank) order by result.bank nulls first;
