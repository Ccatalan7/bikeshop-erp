-- Read-back of 20261209100000_workshop_notices_released_and_reminders.sql
-- (B6.1 «Puede retirarla» y B6.2 los recordatorios). Plain selects: each
-- 1/(case …) divides by zero, and so fails, when its promise does not hold.

-- Una fila por trabajo, tipo, canal y vez; y los tres tipos nuevos.
select 1/(case when exists (
  select 1 from pg_constraint c
   where c.conrelid = 'public.workshop_customer_notices'::regclass
     and c.conname = 'workshop_customer_notices_once'
     and pg_get_constraintdef(c.oid) = 'UNIQUE (tenant_id, job_id, kind, channel, occurrence)'
) then 1 else 0 end) as una_fila_por_vez;

select 1/(case when (
  select pg_get_constraintdef(c.oid) like '%released%quote_reminder%pickup_reminder%'
    from pg_constraint c
   where c.conrelid = 'public.workshop_customer_notices'::regclass
     and c.conname = 'workshop_customer_notices_kind'
) then 1 else 0 end) as los_tres_tipos_nuevos;

-- Lo de antes quedó en la vez 1.
select 1/(case when not exists (
  select 1 from public.workshop_customer_notices notice where notice.occurrence <> 1
     and notice.kind not in ('pickup_reminder')
) then 1 else 0 end) as lo_de_antes_es_la_vez_1;

-- Las funciones nuevas existen y nadie de afuera las llama.
select 1/(case when (
  select count(*) from pg_proc routine
   where routine.oid in (
     'public.workshop_notice_reminders_mode_internal(uuid)'::regprocedure,
     'public.workshop_notice_open_slot_internal(uuid,timestamptz)'::regprocedure,
     'public.workshop_notice_reminder_hold_internal(uuid,text,uuid,timestamptz)'::regprocedure,
     'public.workshop_notice_reminders_due_internal(uuid,timestamptz,timestamptz)'::regprocedure,
     'public.workshop_notice_remind_internal(uuid,timestamptz)'::regprocedure)
     and not has_function_privilege('anon', routine.oid, 'EXECUTE')
     and not has_function_privilege('authenticated', routine.oid, 'EXECUTE')
     and not exists (
       select 1 from aclexplode(coalesce(routine.proacl, acldefault('f', routine.proowner))) grant_row
        where grant_row.grantee = 0 and grant_row.privilege_type = 'EXECUTE')
) = 5 then 1 else 0 end) as cinco_funciones_cerradas;

-- La pasada arma «Puede retirarla» y los recordatorios; el despacho conoce
-- las tres plantillas; la revisión de Claude no ve la sombra.
select 1/(case when position('''released''' in pg_get_functiondef(
    'public.process_workshop_customer_notices_v1(timestamptz)'::regprocedure)) > 0
  and position('workshop_notice_remind_internal' in pg_get_functiondef(
    'public.process_workshop_customer_notices_v1(timestamptz)'::regprocedure)) > 0
then 1 else 0 end) as la_pasada_los_arma;

select 1/(case when position('taller_retiro_recordatorio_v1' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('taller_puede_retirar_v1' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('taller_presupuesto_recordatorio_v1' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
then 1 else 0 end) as el_despacho_los_manda;

select 1/(case when position('recordatorio de retiro' in pg_get_functiondef(
    'public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure)) > 0
  and position('is distinct from ''shadow''' in pg_get_functiondef(
    'public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure)) > 0
then 1 else 0 end) as la_revision_nombra_y_no_ve_la_sombra;

-- Sin fila, los recordatorios están en sombra en Viñabike.
select 1/(case when public.workshop_notice_reminders_mode_internal(
    '5443b130-cc28-45af-a420-cd500b288890') = 'shadow'
then 1 else 0 end) as en_sombra;

-- La hora abierta del taller: un sábado de noche pasa al lunes a las 10:30.
select 1/(case when public.workshop_notice_open_slot_internal(
    '5443b130-cc28-45af-a420-cd500b288890', '2026-12-12 20:00:00-03')
  = '2026-12-14 10:30:00-03'::timestamptz
then 1 else 0 end) as abre_el_lunes;
