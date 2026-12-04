-- Read-back of 20261204100000. Each statement fails before the migration and
-- passes after:
-- * the list and the record of runs exist and are nobody's to read, write or
--   call;
-- * the forty-four signals are installed, by row, after the write, each
--   naming workers that exist, and none calls a function in its condition;
-- * one job a minute and the defense every five; the seven jobs it replaces
--   are gone and nothing else runs every minute;
-- * no worker with something unfinished is left without someone to wake it;
-- * the alarm of a slow database judges with fifteen starts.

select 1 / (case when
  (select count(*) = 2
          and bool_and(c.relrowsecurity)
          and bool_and(not has_table_privilege('anon', c.oid, 'select, insert, update, delete'))
          and bool_and(not has_table_privilege('authenticated', c.oid, 'select, insert, update, delete'))
          and bool_and(not has_table_privilege('service_role', c.oid, 'select, insert, update, delete'))
     from pg_class c
    where c.oid in (to_regclass('public.work_wakeups'), to_regclass('public.work_runs')))
  and (select count(*) = 15
          and bool_and(p.prosecdef or p.proname in ('work_workers_internal', 'workshop_notice_hours_at_internal'))
          and bool_and(not has_function_privilege('anon', p.oid, 'execute'))
          and bool_and(not has_function_privilege('authenticated', p.oid, 'execute'))
          and bool_and(not has_function_privilege('service_role', p.oid, 'execute'))
     from pg_proc p
    where p.oid in (
      to_regprocedure('public.work_wake_from_row()'),
      to_regprocedure('public.work_wake_supplier_settle()'),
      to_regprocedure('public.catalog_search_next_due_internal(timestamptz)'),
      to_regprocedure('public.whatsapp_outbox_next_due_internal(timestamptz)'),
      to_regprocedure('public.workshop_notice_hours_at_internal(timestamptz)'),
      to_regprocedure('public.workshop_notices_next_due_internal(timestamptz)'),
      to_regprocedure('public.supplier_orders_next_due_internal(timestamptz)'),
      to_regprocedure('public.transactional_email_next_due_internal(timestamptz)'),
      to_regprocedure('public.mercadopago_next_due_internal(timestamptz)'),
      to_regprocedure('public.storefront_publication_next_due_internal(timestamptz)'),
      to_regprocedure('public.work_workers_internal()'),
      to_regprocedure('public.work_run_internal(text)'),
      to_regprocedure('public.work_next_due_internal(text, timestamptz)'),
      to_regprocedure('public.run_due_work_v1()'),
      to_regprocedure('public.work_heartbeat_v1()')))
then 1 else 0 end) as la_lista_y_sus_funciones_son_de_nadie;

select 1 / (case when
  (select count(*) = 44
          and bool_and(t.tgenabled = 'O')
          and bool_and(t.tgtype & 1 = 1)
          and bool_and(t.tgtype & 2 = 0)
          and bool_and(pg_get_triggerdef(t.oid) !~* 'when \(.*\m(public|auth|extensions)\.')
     from pg_trigger t
    where not t.tgisinternal
      and t.tgname like 'work\_wake%'
      and t.tgfoid in (to_regprocedure('public.work_wake_from_row()'),
                       to_regprocedure('public.work_wake_supplier_settle()')))
  and (select count(*) = 0
     from pg_trigger t
    cross join lateral unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) as arg(worker)
    where not t.tgisinternal
      and t.tgfoid = to_regprocedure('public.work_wake_from_row()')
      and arg.worker <> ''
      and arg.worker <> all (public.work_workers_internal()))
  and (select count(distinct t.tgrelid) = 25
     from pg_trigger t
    where not t.tgisinternal
      and t.tgname like 'work\_wake%')
then 1 else 0 end) as cada_tabla_tiene_sus_avisos;

select 1 / (case when
  (select count(*) = 1
     from cron.job job
    where job.jobname = 'vinabike_due_work'
      and job.schedule = '* * * * *'
      and job.active
      and job.command = 'select public.run_due_work_v1();')
  and (select count(*) = 1
     from cron.job job
    where job.jobname = 'vinabike_due_work_heartbeat'
      and job.schedule = '3-59/5 * * * *'
      and job.active
      and job.command = 'select public.work_heartbeat_v1();')
  and (select count(*) = 0
     from cron.job job
    where job.jobname in (
      'catalog_search_documents_refresh',
      'vinabike_mercadopago_preference_worker',
      'vinabike_storefront_publication_dispatcher',
      'vinabike_supplier_order_dispatch',
      'vinabike_transactional_email_worker',
      'vinabike_whatsapp_outbox',
      'vinabike_workshop_customer_notices'))
  and (select count(*) = 1 from cron.job job where job.schedule = '* * * * *' and job.active)
then 1 else 0 end) as una_sola_tarea_por_minuto;

-- A worker with something unfinished has a wakeup no later than the time it
-- needs to look. Right after the migration that is the wakeup of the
-- installation; from the first pass on, the clock each worker leaves.
select 1 / (case when
  (select count(*) = 0
     from unnest(public.work_workers_internal()) as worker
    cross join lateral (
      select public.work_next_due_internal(worker, clock_timestamp()) as at
    ) due
    where due.at is not null
      and not exists (
        select 1
          from public.work_wakeups wakeup
         where wakeup.worker = worker
           and wakeup.due_at <= greatest(due.at, clock_timestamp())
      ))
then 1 else 0 end) as ningun_trabajo_quedo_sin_quien_lo_despierte;

select 1 / (case when
  public.database_strain_verdict_internal(15, 5, 7, 2)
  and not public.database_strain_verdict_internal(14, 14, 7, 7)
then 1 else 0 end) as la_alarma_juzga_con_quince;
