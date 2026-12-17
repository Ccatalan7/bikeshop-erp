-- Después de 20261218015000: está todo puesto y apagado. Sólo lee.
select 1 / (case when (select relrowsecurity from pg_class where oid = 'public.maintenance_reminders'::regclass)
                  and not has_table_privilege('authenticated', 'public.maintenance_reminders', 'insert, update, delete')
                  and has_table_privilege('authenticated', 'public.maintenance_reminders', 'select')
                  and not has_table_privilege('anon', 'public.maintenance_reminders', 'select') then 1 else 0 end) as se_lee_y_no_se_escribe_a_mano;

select 1 / (case when not exists (select 1 from public.company_settings where key = 'maintenance_reminder')
                  and not exists (select 1 from public.maintenance_reminders)
                  and not exists (select 1 from public.maintenance_due_internal(null, 'infinity')) then 1 else 0 end) as nace_apagado;

select 1 / (case when (select bool_and(not public.maintenance_reminder_on_internal(tenant.id, '56900000000')) from public.tenants tenant) then 1 else 0 end) as para_nadie;

select 1 / (case when exists (select 1 from pg_trigger where tgrelid = 'public.messages'::regclass and tgname = 'trg_messages_maintenance_answer' and tgenabled = 'O')
                  and exists (select 1 from pg_trigger where tgrelid = 'public.maintenance_reminders'::regclass and tgname = 'work_wake_maintenance') then 1 else 0 end) as escucha_la_respuesta;

select 1 / (case when pg_get_constraintdef((select oid from pg_constraint where conname = 'workshop_customer_notices_kind')) like '%maintenance_reminder%'
                  and to_regclass('public.workshop_customer_notices_message_idx') is not null then 1 else 0 end) as el_aviso_tiene_su_tipo;

-- Lo de siempre sigue saliendo igual: las mismas plantillas, y a nombre de quien hizo el cambio.
select 1 / (case when not exists (
    select 1 from public.tenants tenant
     where public.workshop_notice_template_v2_internal(tenant.id, 'delivered', 'bike', true) in ('taller_entregada_pdf_v3', 'taller_mantencion_v1')) then 1 else 0 end) as el_comprobante_no_cambia_solo;
select 1 / (case when not exists (
    select 1 from public.user_profiles profile
     where profile.is_active and public.workshop_notice_actor_internal(profile.tenant_id, profile.user_id, null) is distinct from profile.user_id) then 1 else 0 end) as a_nombre_de_quien_lo_hizo;

-- La frase se puede armar con las entregas de verdad.
select 1 / (case when not exists (
    select 1 from (
      select job.* from public.mechanic_jobs job
       where job.intake_kind = 'bike' and job.bike_id is not null and job.deleted_at is null
         and exists (select 1 from public.mechanic_job_delivery_events event where event.job_id = job.id and event.event_kind = 'delivered')
       order by job.created_at desc limit 25) job
     where public.maintenance_last_time_internal(job) !~ '^La última fue en [a-z]+( y (quedó pendiente|quedaron pendientes): .{3,})?$') then 1 else 0 end) as dice_cuando_fue_la_ultima;

select 1 / (case when public.maintenance_says_stop_internal('no me avisen más') and not public.maintenance_says_stop_internal('no me funciona el cambio') then 1 else 0 end) as entiende_un_no;
