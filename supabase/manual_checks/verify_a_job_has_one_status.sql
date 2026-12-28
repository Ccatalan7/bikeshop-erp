-- Verifica 20261228060000_a_job_has_one_status.sql. Lo que falte falla con «division by zero».
select 1 / (count(*) = 0)::integer as every_job_says_one_status
  from public.mechanic_jobs job
  join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
 where job.status is distinct from upper(btrim(status.code));

select 1 / (count(*) = 1)::integer as the_base_keeps_it
  from pg_trigger trigger_row
 where trigger_row.tgrelid = 'public.mechanic_jobs'::regclass and trigger_row.tgname = 'trg_a_job_has_one_status'
   and trigger_row.tgenabled = 'O';
