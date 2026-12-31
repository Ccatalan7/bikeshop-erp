select 1/(case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'apply_whatsapp_job_action') = 1 then 1 else 0 end) as hay_una_sola;
select 1/(case when (select (length(p.prosrc) - length(replace(p.prosrc, 'El trabajo está cancelado', ''))) / length('El trabajo está cancelado')
                       from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'apply_whatsapp_job_action') = 2 then 1 else 0 end) as los_dos_toques_lo_miran;
select 1/(case when (select p.prosecdef from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'apply_whatsapp_job_action') then 1 else 0 end) as sigue_con_sus_permisos;
