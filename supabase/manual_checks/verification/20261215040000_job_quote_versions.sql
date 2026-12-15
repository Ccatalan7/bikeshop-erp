-- Read-back de 20261215040000_job_quote_versions: cada select divide por cero
-- si falta lo que la migración deja.

-- 1. La tabla, con seguridad por fila y sin escrituras desde la app.
select 1 / (case when to_regclass('public.mechanic_job_quote_versions') is not null
  and (select relrowsecurity from pg_class where oid = 'public.mechanic_job_quote_versions'::regclass)
  and not has_table_privilege('authenticated', 'public.mechanic_job_quote_versions', 'INSERT')
  and not has_table_privilege('authenticated', 'public.mechanic_job_quote_versions', 'UPDATE')
  and not has_table_privilege('anon', 'public.mechanic_job_quote_versions', 'SELECT')
  then 1 else 0 end) as tabla_protegida;

-- 2. El aviso que sale anota su versión; el sí apunta a ella, salvo al
-- restaurar un respaldo.
select 1 / (case when exists (
    select 1 from pg_trigger
     where tgrelid = 'public.workshop_customer_notices'::regclass
       and tgname = 'trg_workshop_notices_quote_version' and not tgisinternal)
  and exists (
    select 1 from pg_trigger
     where tgrelid = 'public.mechanic_job_approvals'::regclass
       and tgname = 'trg_mechanic_job_approvals_quote_version'
       and pg_get_triggerdef(oid) like '%workshop_restore_effect_suppressed%')
  then 1 else 0 end) as disparadores;

-- 3. La lectura es del taller, no de cualquiera.
select 1 / (case when has_function_privilege('authenticated', 'public.mechanic_job_quote_versions_v1(uuid[])', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mechanic_job_quote_versions_v1(uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_record_quote_version_internal(uuid,uuid,uuid,uuid,uuid,timestamptz)', 'EXECUTE')
  then 1 else 0 end) as permisos;

-- 4. El respaldo las guarda y la restauración las trae antes del sí.
select 1 / (case when exists (select 1 from public.workshop_backup_scope_internal()
                               where table_name = 'mechanic_job_quote_versions')
  and (select max(ord) filter (where table_name = 'mechanic_job_quote_versions')
            < max(ord) filter (where table_name = 'mechanic_job_approvals')
         from public.workshop_restore_tables_internal())
  then 1 else 0 end) as respaldo;

-- 5. Cada presupuesto que salió cuenta su historia: todo trabajo con un
-- mensaje del presupuesto que no devolvió WhatsApp tiene su versión.
select 1 / (case when not exists (
    select 1
      from public.messages message
      join public.mechanic_jobs job
        on job.tenant_id = message.tenant_id
       and job.id::text = coalesce(message.metadata ->> 'job_id', message.metadata ->> 'jobId')
     where message.metadata ->> 'template_name' like 'taller\_presupuesto%'
       and coalesce(message.external_status, '') <> 'failed'
       and message.metadata ->> 'amount' ~ '^[0-9]+([.][0-9]+)?$'
       and not exists (
         select 1 from public.mechanic_job_quote_versions version
          where version.tenant_id = job.tenant_id
            and version.job_id = job.id))
  then 1 else 0 end) as historia_completa;

-- 6. Todo sí vigente de un presupuesto que ya tenía una versión apunta a ella.
select 1 / (case when not exists (
    select 1
      from public.mechanic_job_approvals approval
     where approval.scope = 'quote'
       and approval.undone_at is null
       and approval.quote_version_id is null
       and exists (
         select 1 from public.mechanic_job_quote_versions version
          where version.tenant_id = approval.tenant_id
            and version.job_id = approval.job_id
            and version.first_sent_at <= approval.approved_at))
  then 1 else 0 end) as si_con_version;
