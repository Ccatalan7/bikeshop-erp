-- Dos hechos que un pedido por transferencia dice antes de confirmarlo y de
-- entregarlo (dueño, 2026-12-23): un celular que nadie tiene, como 1000 1000,
-- y si el abono ya está en la cartola. Informan; confirma siempre la persona.
-- El reloj no confirma solo un pedido con el celular por confirmar.
begin;
set local lock_timeout = '5s';

-- De los 578 celulares de clientes sólo marca uno, 0000 0000, que es relleno
-- (medido el 2026-12-23). Un número de otro formato no se juzga.
create function public.phone_to_confirm_internal(p_phone text) returns boolean
language sql immutable set search_path = pg_catalog as $$
  select d ~ '^(56)?9\d{8}$' and (
           right(d, 8) ~ '^(\d{4})\1$'
        or right(d, 8) ~ '(\d\d)\1\1'
        or right(d, 8) ~ '(\d)\1{4}'
        or right(d, 8) ~ '012345|123456|234567|345678|456789|987654|876543|765432|654321|543210'
        or (select max(times) from (select count(*) as times from regexp_split_to_table(right(d, 8), '') c group by c) x) >= 6)
    from (select regexp_replace(coalesce(p_phone, ''), '\D', '', 'g') as d) phone
$$;

-- Hasta qué día llega la cartola de la cuenta de transferencias, y el primer
-- abono de ese monto que todavía no es de otra venta.
create function public.online_transfer_bank_internal(o public.online_orders) returns jsonb
language sql stable security definer set search_path = pg_catalog, public as $$
  with account as (
    select case when count(distinct pm.account_id) = 1 then (array_agg(pm.account_id))[1] end as id
      from public.payment_methods pm
     where pm.tenant_id = o.tenant_id and lower(pm.code) in ('transfer', 'bank_transfer', 'transferencia')
       and pm.is_active and pm.usage_scope in ('inbound', 'both')
  ), moves as (
    select x.id, x.booking_date, x.direction, x.amount
      from public.bank_statement_rows x
      join public.bank_statement_imports i on i.tenant_id = o.tenant_id and i.id = x.import_id
      join account a on a.id = i.erp_account_id
     where x.tenant_id = o.tenant_id
  )
  select jsonb_build_object(
    'through', (select max(m.booking_date) from moves m),
    'credit', (select min(m.booking_date) from moves m
                where m.direction = 'credit' and m.amount = o.total
                  and m.booking_date >= public.tenant_business_date(o.tenant_id, o.created_at)
                  and not exists (select from public.bank_reconciliation_allocations used
                                   where used.tenant_id = o.tenant_id and used.row_id = m.id)))
$$;
revoke all on function public.phone_to_confirm_internal(text), public.online_transfer_bank_internal(public.online_orders)
  from public, anon, authenticated, service_role;

do $patch$
declare spec record; src text;
begin
  for spec in select * from (values
    ('public.online_transfer_clock_may_internal(public.online_orders)',
     $old$  select public.online_transfer_short_internal(o, 1) = '[]'::jsonb$old$,
     $new$  select public.online_transfer_short_internal(o, 1) = '[]'::jsonb
     and not public.phone_to_confirm_internal(o.customer_phone)$new$),
    ('public.online_transfer_state_internal(public.online_orders)',
     $old$'review', mail is not null, 'review_mail_id', mail);$old$,
     $new$'review', mail is not null, 'review_mail_id', mail,
    'phone_to_confirm', public.phone_to_confirm_internal(o.customer_phone),
    'bank', public.online_transfer_bank_internal(o));$new$)
  ) as x(fn, anchor, replacement)
  loop
    src := pg_get_functiondef(spec.fn::regprocedure);
    if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
      raise exception 'Revisar % antes de agregar lo que hay que mirar', spec.fn;
    end if;
    execute replace(src, spec.anchor, spec.replacement);
  end loop;
end
$patch$;

commit;
