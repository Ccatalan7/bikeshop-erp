-- Una transferencia que la conciliación ya unió a su pago no pide otro.
--
-- Medido el 2026-12-24: de 13 correos de transferencia que seguían pidiendo
-- «registrar el pago», 10 tenían su abono en el banco conciliado con un pago
-- de venta. La regla sólo miraba si el nombre de quien transfiere calza con
-- el cliente, y muchas veces paga otra persona (la pareja, el padre). La
-- conciliación (20 de diciembre) ya sabe la respuesta y el correo no se la
-- preguntaba.
--
-- Sigue en pie «nunca esconder algo que falta hacer» (dueño, 2026-11-06): el
-- monto solo no prueba nada. Se da por hecho cuando el abono se reconoce sin
-- duda (un solo abono de ese monto en esos días, un solo aviso de
-- transferencia de ese monto) y ese abono está unido a un pago vigente.
begin;

do $state$
declare
  src text := pg_get_functiondef('public.mail_message_state_parts_internal(uuid)'::regprocedure);
  anchor text := $a$  elsif m.kind = 'customer' and m.direction = 'in' then$a$;
begin
  if position('bank_reconciliation_allocations' in src) > 0 then return; end if;
  if (length(src) - length(replace(src, anchor, ''))) / length(anchor) <> 1 then
    raise exception 'Revisar mail_message_state_parts_internal';
  end if;
  execute replace(src, anchor, $new$    if not v_done and m.direction = 'in' and (m.facts->>'amount') is not null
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
  elsif m.kind = 'customer' and m.direction = 'in' then$new$);
end $state$;

-- El estado mira ahora otros avisos de transferencia: uno que llega, cambia
-- o se borra anota a los demás.
do $mail$
declare
  src text := pg_get_functiondef('public.mail_state_stale_from_mail()'::regprocedure);
  anchor text := E'  return null;\nend;';
begin
  if position($$array['transfer']$$ in src) > 0 then return; end if;
  if (length(src) - length(replace(src, anchor, ''))) / length(anchor) <> 1 then
    raise exception 'Revisar mail_state_stale_from_mail';
  end if;
  execute replace(src, anchor, $new$  if tg_op <> 'INSERT' and old.kind = 'transfer' then
    perform public.mail_state_mark_stale_internal(old.tenant_id, null, array['transfer']);
  end if;
  if tg_op <> 'DELETE' and new.kind = 'transfer'
     and (tg_op = 'INSERT' or old.kind is distinct from 'transfer' or old.tenant_id is distinct from new.tenant_id) then
    perform public.mail_state_mark_stale_internal(new.tenant_id, null, array['transfer']);
  end if;
  return null;
end;$new$);
end $mail$;

-- Y mira la conciliación: unir o soltar un abono anota las transferencias.
drop trigger if exists mail_state_stale_insert on public.bank_reconciliation_allocations;
create trigger mail_state_stale_insert after insert on public.bank_reconciliation_allocations
  for each row when (new.target_kind = 'sales_payment')
  execute function public.mail_state_stale_from_row('transfer');
drop trigger if exists mail_state_stale_delete on public.bank_reconciliation_allocations;
create trigger mail_state_stale_delete after delete on public.bank_reconciliation_allocations
  for each row when (old.target_kind = 'sales_payment')
  execute function public.mail_state_stale_from_row('transfer');

-- Una cartola que entra o se va puede traer un segundo abono del mismo monto.
drop trigger if exists mail_state_stale_write on public.bank_statement_imports;
create trigger mail_state_stale_write after insert or delete on public.bank_statement_imports
  for each row execute function public.mail_state_stale_from_row('statement', 'transfer');

-- Lo guardado con la regla anterior se recalcula en la próxima pasada.
select public.mail_state_mark_stale_internal(mb.tenant_id, null, array['transfer'])
  from (select distinct tenant_id from public.mail_mailboxes) mb;

commit;
