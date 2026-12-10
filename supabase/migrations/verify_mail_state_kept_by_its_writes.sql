-- Read-back for 20261209234100_mail_state_kept_by_its_writes.sql.
-- Each check divides by zero when its object or its invariant is missing;
-- the select before it says what it looked at. Before the migration the
-- first one already fails (the tables do not exist).

-- Lo guardado y lo anotado: dos tablas que nadie de afuera lee ni escribe.
select 1 / (count(*) = 2)::integer as kept_tables_are_nobodys
from pg_class c
where c.oid in (to_regclass('public.mail_message_states'),
                to_regclass('public.mail_message_states_pending'))
  and c.relrowsecurity
  and not has_table_privilege('anon', c.oid, 'select, insert, update, delete')
  and not has_table_privilege('authenticated', c.oid, 'select, insert, update, delete')
  and not has_table_privilege('service_role', c.oid, 'select, insert, update, delete');

-- Las trece funciones nuevas son internas: sólo las llaman las lecturas del
-- correo, los disparadores y la pasada de cada minuto.
select 1 / (count(*) = 13)::integer as kept_functions_are_internal
from pg_proc p
where p.oid in (
    to_regprocedure('public.mail_message_state_parts_internal(uuid)'),
    to_regprocedure('public.mail_list_state_json_internal(boolean,text,boolean,timestamptz,integer)'),
    to_regprocedure('public.mail_message_list_state_internal(uuid,uuid,text,timestamptz)'),
    to_regprocedure('public.mail_states_write_internal(uuid[])'),
    to_regprocedure('public.mail_states_write_safely_internal(uuid[])'),
    to_regprocedure('public.mail_state_mark_stale_internal(uuid,uuid[],text[])'),
    to_regprocedure('public.mail_state_related_internal(uuid,uuid,text,text,text,text[])'),
    to_regprocedure('public.mail_state_stale_from_row()'),
    to_regprocedure('public.mail_state_stale_from_mail()'),
    to_regprocedure('public.mail_state_stale_from_mailbox()'),
    to_regprocedure('public.mail_states_verify_due_internal(timestamptz)'),
    to_regprocedure('public.mail_states_next_due_internal(timestamptz)'),
    to_regprocedure('public.mail_states_settle_v1()'))
  and not has_function_privilege('anon', p.oid, 'execute')
  and not has_function_privilege('authenticated', p.oid, 'execute')
  and not has_function_privilege('service_role', p.oid, 'execute');

-- El número, «Para hoy», «Esperando» y el resumen de la mañana deciden con lo
-- guardado; lo que se muestra de cada correo sale de las partes de la regla.
select 1 / (count(*) = 3)::integer as reads_decide_with_kept_state
from pg_proc p
where p.oid in ('public.mail_counts_v2(text)'::regprocedure,
                'public.mail_inbox_v2(text,text,text,integer,timestamptz,text)'::regprocedure,
                'public.mail_morning_summary_internal(uuid)'::regprocedure)
  and pg_get_functiondef(p.oid) like '%mail_message_list_state_internal(%'
  and pg_get_functiondef(p.oid) not like '%mail_message_state_internal(%';

select 1 / (
  position('changes_at' in pg_get_functiondef('public.mail_counts_v2(text)'::regprocedure)) > 0
  and position('mail_message_state_parts_internal(' in
               pg_get_functiondef('public.mail_message_state_internal(uuid)'::regprocedure)) > 0
)::integer as counts_tell_the_clock_and_the_shown_state_uses_the_parts;

-- Veinte avisos, por fila y después de la escritura, en las diez tablas que
-- el estado lee; y el correo y lo guardado avisan por el tema de la tienda.
select t.tgrelid::regclass as tabla, count(*) as avisos
from pg_trigger t
where not t.tgisinternal
  and t.tgfoid in (to_regprocedure('public.mail_state_stale_from_row()'),
                   to_regprocedure('public.mail_state_stale_from_mail()'),
                   to_regprocedure('public.mail_state_stale_from_mailbox()'))
group by 1
order by 1;

select 1 / (count(*) = 20 and count(distinct t.tgrelid) = 10)::integer as stale_signals_by_row_after_the_write
from pg_trigger t
where not t.tgisinternal
  and t.tgfoid in (to_regprocedure('public.mail_state_stale_from_row()'),
                   to_regprocedure('public.mail_state_stale_from_mail()'),
                   to_regprocedure('public.mail_state_stale_from_mailbox()'))
  and t.tgtype & 1 = 1
  and t.tgtype & 2 = 0;

select 1 / (
  position('notice_repeats_in_transaction_internal(' in
           pg_get_functiondef('public.mail_state_stale_from_mailbox()'::regprocedure))
  between 1 and position('perform realtime.send(' in
           pg_get_functiondef('public.mail_state_stale_from_mailbox()'::regprocedure))
)::integer as a_mailbox_turned_on_or_off_is_told_once;

select 1 / (count(*) = 6)::integer as mail_changes_are_told
from pg_trigger t
where not t.tgisinternal
  and t.tgrelid in ('public.mail_messages'::regclass, to_regclass('public.mail_message_states'))
  and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure;

-- El trabajador está en la pasada de cada minuto, con su rama y su reloj, y
-- «* * * * *» sigue siendo sólo vinabike_due_work.
select 1 / (
  'mail_states' = any (public.work_workers_internal())
  and position('mail_states_settle_v1()' in
               pg_get_functiondef('public.work_run_internal(text)'::regprocedure)) > 0
  and position('mail_states_next_due_internal(' in
               pg_get_functiondef('public.work_next_due_internal(text,timestamptz)'::regprocedure)) > 0
  and (select count(*) from cron.job where schedule = '* * * * *') = 1
)::integer as the_worker_is_on_the_list;

-- Con el correo real: todo lo que puede pedir algo en 120 días está guardado
-- (o anotado como viejo), y lo guardado es lo que calcula la regla.
with can_ask as (
  select m.id, m.tenant_id, m.kind
    from public.mail_messages m
   where m.received_at > now() - interval '120 days'
     and public.mail_can_ask_internal(m.kind, m.direction)
), judged as (
  select c.id,
         s.id is not null as kept,
         exists (select 1 from public.mail_message_states_pending p
                  where p.tenant_id = c.tenant_id
                    and (p.message_id = c.id or p.kind = c.kind)) as noted,
         (s.actionable, s.action, s.done, s.waiting_since, s.overdue_after_days)
           is not distinct from (x.actionable, x.action, x.done, x.waiting_since, x.overdue_after_days) as same
    from can_ask c
    left join public.mail_message_states s on s.id = c.id
   cross join lateral public.mail_message_state_parts_internal(c.id) x
)
select count(*) as can_ask,
       count(*) filter (where kept) as kept,
       count(*) filter (where noted) as noted,
       count(*) filter (where kept and not noted and not same) as apart
  from judged;

with can_ask as (
  select m.id, m.tenant_id, m.kind
    from public.mail_messages m
   where m.received_at > now() - interval '120 days'
     and public.mail_can_ask_internal(m.kind, m.direction)
), judged as (
  select c.id,
         s.id is not null as kept,
         exists (select 1 from public.mail_message_states_pending p
                  where p.tenant_id = c.tenant_id
                    and (p.message_id = c.id or p.kind = c.kind)) as noted,
         (s.actionable, s.action, s.done, s.waiting_since, s.overdue_after_days)
           is not distinct from (x.actionable, x.action, x.done, x.waiting_since, x.overdue_after_days) as same
    from can_ask c
    left join public.mail_message_states s on s.id = c.id
   cross join lateral public.mail_message_state_parts_internal(c.id) x
)
select 1 / (case when count(*) > 0
                  and count(*) filter (where not kept and not noted) = 0
                  and count(*) filter (where kept and not noted and not same) = 0
            then 1 else 0 end) as kept_state_is_the_rule
  from judged;

-- Como una persona del taller con correo: el número responde lo que responde
-- el camino largo (el estado calculado de cada correo, como lo ve la app, y
-- la regla de las listas). La cuenta sólo se nombra a esta lectura.
with staff as materialized (
  select p.tenant_id,
         set_config('request.jwt.claims',
                    json_build_object('sub', p.user_id, 'role', 'authenticated')::text, true) as claims
    from public.user_profiles p
   where p.role = 'admin' and coalesce(p.is_active, true)
     and exists (select 1 from public.mail_mailboxes mb where mb.tenant_id = p.tenant_id and mb.is_active)
   order by p.tenant_id, p.user_id
   limit 1
), counted as materialized (
  select s.tenant_id, public.mail_counts_v2() as c
    from staff s
   where s.claims is not null
), long_way as (
  select count(*) filter (where m.archived_at is null
           and m.received_at > now() - interval '45 days'
           and coalesce((x.st->>'actionable')::boolean, false)
           and not coalesce((x.st->>'done')::boolean, false)
           and case when x.st->>'action' = 'remind'
                 then coalesce((x.st->>'overdue')::boolean, false)
                      or (m.direction = 'in' and m.read_at is null and not m.provider_read)
                 else m.direction = 'in' end) as today,
         count(*) filter (where m.archived_at is null
           and x.st->>'action' = 'remind'
           and coalesce((x.st->>'actionable')::boolean, false)
           and not coalesce((x.st->>'done')::boolean, false)) as waiting,
         count(*) filter (where m.read_at is null and not m.provider_read and m.archived_at is null
           and m.direction = 'in' and m.kind not in ('promo', 'noise')) as unread,
         count(*) filter (where m.archived_at is not null
           or (m.kind = 'promo' and m.received_at < now() - interval '7 days')) as archived,
         count(*) as mails
    from counted k
    join public.mail_messages m on m.tenant_id = k.tenant_id
    join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
   cross join lateral (select public.mail_message_state_internal(m.id) as st offset 0) x
   where m.received_at > now() - interval '120 days'
)
select 1 / coalesce((
  select case when
    w.mails > 0
    and (k.c->>'today')::bigint = w.today
    and (k.c->>'waiting')::bigint = w.waiting
    and (k.c->>'unread')::bigint = w.unread
    and (k.c->>'archived')::bigint = w.archived
    and k.c ? 'changes_at'
  then 1 else 0 end
    from counted k cross join long_way w
), 0) as el_numero_da_lo_mismo_que_el_camino_largo;

-- Contar ya no busca el pago de ninguna transferencia: mientras nada esté
-- anotado como viejo, el número lee lo guardado (antes recorría el índice de
-- pagos por monto una vez por cada transferencia de «Para hoy»).
with staff as materialized (
  select p.tenant_id,
         set_config('request.jwt.claims',
                    json_build_object('sub', p.user_id, 'role', 'authenticated')::text, true) as claims
    from public.user_profiles p
   where p.role = 'admin' and coalesce(p.is_active, true)
     and exists (select 1 from public.mail_mailboxes mb where mb.tenant_id = p.tenant_id and mb.is_active)
   order by p.tenant_id, p.user_id
   limit 1
), before_count as materialized (
  select s.tenant_id,
         pg_stat_get_xact_numscans('public.idx_sales_payments_tenant_amount_date'::regclass) as n
    from staff s
   where s.claims is not null
), counted as materialized (
  select b.tenant_id, public.mail_counts_v2() as c
    from before_count b
), after_count as materialized (
  select k.tenant_id,
         pg_stat_get_xact_numscans('public.idx_sales_payments_tenant_amount_date'::regclass) as n
    from counted k
   where k.c is not null
)
select 1 / coalesce((
  select case when
    a.n - b.n = 0
    or exists (select 1 from public.mail_message_states_pending p where p.tenant_id = a.tenant_id)
  then 1 else 0 end
    from after_count a
    join before_count b on b.tenant_id = a.tenant_id
), 0) as contar_lee_lo_guardado;
