-- Read-back of 20261209101000_pickup_reminders_each_on_its_own.sql: cada
-- recordatorio de retiro se mira solo. Plain selects: each 1/(case …) fails
-- when its promise does not hold.

select 1/(case when position('previous.occurrence' in pg_get_functiondef(
    'public.workshop_notice_reminders_due_internal(uuid,timestamptz,timestamptz)'::regprocedure)) = 0
  and position('Cada vez se mira sola' in pg_get_functiondef(
    'public.workshop_notice_reminders_due_internal(uuid,timestamptz,timestamptz)'::regprocedure)) > 0
then 1 else 0 end) as cada_vez_se_mira_sola;

select 1/(case when not has_function_privilege('anon',
    'public.workshop_notice_reminders_due_internal(uuid,timestamptz,timestamptz)'::regprocedure, 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.workshop_notice_reminders_due_internal(uuid,timestamptz,timestamptz)'::regprocedure, 'EXECUTE')
then 1 else 0 end) as sigue_cerrada;
