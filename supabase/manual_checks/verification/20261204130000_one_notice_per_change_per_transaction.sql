-- Read-back of 20261204130000.
-- * The first statement fails before the migration and passes after: the
--   memory exists, nobody outside calls it, and each of the three senders
--   asks it before it sends.
-- * The second runs the memory itself inside this read-only transaction (a
--   setting is not a write): a first notice is not a repeat, the same one
--   again is, another notice about the same row is not, and that one again
--   is.
-- * The third says what the migration must not have changed: the triggers
--   that send are the same ones, all enabled.

select 1 / (case when
  (select count(*) = 3
          and bool_and(p.prosecdef)
          and bool_and(position('public.notice_repeats_in_transaction_internal(' in p.prosrc) > 0)
          and bool_and(position('perform realtime.send(' in p.prosrc)
                       > position('public.notice_repeats_in_transaction_internal(' in p.prosrc))
     from pg_proc p
    where p.oid in (to_regprocedure('public.broadcast_table_changes()'),
                    to_regprocedure('public.broadcast_messaging_change()'),
                    to_regprocedure('public.broadcast_financial_projection_change()')))
  and
  (select not p.prosecdef
          and not has_function_privilege('anon', p.oid, 'execute')
          and not has_function_privilege('authenticated', p.oid, 'execute')
          and not has_function_privilege('service_role', p.oid, 'execute')
     from pg_proc p
    where p.oid = to_regprocedure('public.notice_repeats_in_transaction_internal(text,text)'))
then 1 else 0 end) as los_tres_que_avisan_preguntan_antes;

select 1 / (case when
  (select array[
            public.notice_repeats_in_transaction_internal('lectura de comprobación', 'update'),
            public.notice_repeats_in_transaction_internal('lectura de comprobación', 'update'),
            public.notice_repeats_in_transaction_internal('lectura de comprobación', 'delete'),
            public.notice_repeats_in_transaction_internal('lectura de comprobación', 'delete')
          ] = array[false, true, false, true])
then 1 else 0 end) as la_memoria_recuerda_el_ultimo_aviso;

select 1 / (case when
  (select count(*) filter (where t.tgfoid = to_regprocedure('public.broadcast_table_changes()')) = 60
          and count(*) filter (where t.tgfoid = to_regprocedure('public.broadcast_messaging_change()')) = 3
          and count(*) filter (where t.tgfoid = to_regprocedure('public.broadcast_financial_projection_change()')) = 16
          and bool_and(t.tgenabled = 'O')
     from pg_trigger t
    where not t.tgisinternal
      and t.tgfoid in (to_regprocedure('public.broadcast_table_changes()'),
                       to_regprocedure('public.broadcast_messaging_change()'),
                       to_regprocedure('public.broadcast_financial_projection_change()')))
then 1 else 0 end) as los_disparadores_son_los_mismos;
