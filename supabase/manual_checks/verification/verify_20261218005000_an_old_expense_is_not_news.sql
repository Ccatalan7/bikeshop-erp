-- Los gastos viejos nacen leídos y los que ya estaban quedaron leídos
-- (20261218005000).
select 1 / case when pg_get_functiondef('public.create_expense_erp_notification()'::regprocedure)
    like '%interval ''3 days'' then now() end%' then 1 else 0 end as nacen_leidos;

select 1 / case when not exists (
    select 1 from public.erp_notifications notification
     where notification.type = 'expense_recorded' and notification.read_at is null
       and notification.occurred_at < notification.created_at - interval '3 days')
  then 1 else 0 end as ninguno_viejo_sin_leer;
