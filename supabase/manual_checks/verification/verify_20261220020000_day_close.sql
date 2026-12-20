-- Sólo lectura. Falla si falta una pieza, si cambió la definición instalada
-- o si se puede leer la foto con permisos distintos de los de Caja.
with expected(signature, digest) as (values
    ('public.agent_today_chats_internal(uuid,timestamptz)','8973e4aa2e28e6da380d2191b8e55a29'),
    ('public.agent_today_list_internal(uuid,uuid,timestamptz)','d5bb10ce64d0d200c56c6b0c307b09b3'),
    ('public.agent_today_title_internal(text,jsonb)','1ac33b242c84767456244694c1aaa98f'),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)','f12df810e5b241631e43ef0961ed67af'),
    ('public.agent_today_v1()','0a578f8b03797b3776efb46937603af0'),
    ('public.work_workers_internal()','7f61b6e4d3451fca1fb515cdaa9c92c9'),
    ('public.work_next_due_internal(text,timestamptz)','08f2d8dd2a51c49dabefc817c4a060b3'),
    ('public.work_run_internal(text)','40a2fd80383a129dfba36bfef8b4b7bf'),
    ('public.day_close_mode_internal(uuid)','22dc53bf662e94349f630ae4b52abe7e'),
    ('public.day_close_schedule_internal(uuid,date)','2d0ac33649c35d7fd1b12c906715be5d'),
    ('public.day_close_figures_internal(uuid,date)','239c3d9e9f9072f3c2ea9b4df23d53be'),
    ('public.day_close_cash_internal(uuid,timestamptz,timestamptz)','1748655acacf27195f85490e1efbc324'),
    ('public.day_close_plan_internal(timestamptz)','083c943467acba6a1e2693ffea5371f9'),
    ('public.day_close_next_due_internal(timestamptz)','4fb36cd8849146a374479625c6f2e7f9'),
    ('public.day_close_notice_internal(date,jsonb)','d6fa5a87a0dfea2baf53748fb16fd3ea'),
    ('public.day_close_run_internal(timestamptz)','f2f9b5f3379749b531bc5098eb4b1316'),
    ('public.day_close_wake_internal()','1705ec07fd7e91e4433ceee0c8e9136d'),
    ('public.day_close_pending_internal(uuid,date,timestamptz,timestamptz)','7efbe028860d226026ed9706c06cf392'),
    ('public.agent_today_closing_internal(uuid,date,timestamptz,jsonb)','95ae68e36e80d554c7aaaf1dd6c8afe8'),
    ('public.day_close_agenda_internal(uuid,date,timestamptz,jsonb,timestamptz)','60ba4fc6e311289f01521313eb4c3ac0'),
    ('public.agent_today_undelivered_internal(uuid,uuid,timestamptz)','5c9abfe054ad823f65436f96e4b3efc4'),
    ('public.agent_today_message_failed_internal(text,jsonb)','eb11f6f12454566504587d92918c4a49'),
    ('public.day_close_v1(date)','7f5792929339919b9056f58fcf0b2081')
), installed as (
  select e.*, p.* from expected e left join pg_proc p on p.oid=to_regprocedure(e.signature)
), wakeups(relation, trigger_name) as (values
    ('public.attendances','work_wake_day_close_attendances'),
    ('public.company_settings','work_wake_day_close_company_settings'),
    ('public.website_settings','work_wake_day_close_website_settings'),
    ('public.workshop_calendar_days','work_wake_day_close_workshop_calendar_days'),
    ('public.tenants','work_wake_day_close_tenants'),
    ('public.sales_payments','work_wake_day_close_sales_payments'),
    ('public.mechanic_jobs','work_wake_day_close_mechanic_jobs'),
    ('public.mechanic_job_status_transitions','work_wake_day_close_mechanic_job_status_transitions')
)
select 1 / ((
  not exists (select from installed where md5(prosrc) is distinct from digest)
  and not exists (
    select from installed i, unnest(array['anon','authenticated','service_role']) r
     where i.proname in ('day_close_mode_internal', 'day_close_schedule_internal', 'day_close_figures_internal', 'day_close_cash_internal', 'day_close_plan_internal', 'day_close_next_due_internal', 'day_close_notice_internal', 'day_close_run_internal', 'day_close_wake_internal', 'day_close_pending_internal', 'agent_today_closing_internal', 'day_close_agenda_internal', 'agent_today_undelivered_internal', 'agent_today_message_failed_internal')
       and has_function_privilege(r,i.oid,'execute'))
  and exists (select from installed where proname='day_close_v1' and provolatile='s' and prosecdef
             and has_function_privilege('authenticated',oid,'execute')
             and not has_function_privilege('anon',oid,'execute'))
  and exists (select from pg_class where oid='public.day_closes'::regclass and relrowsecurity)
  and not exists (select from unnest(array['anon','authenticated','service_role']) r,
                        unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE']) priv
                   where has_table_privilege(r,'public.day_closes',priv))
  and not exists (select from wakeups w where not exists (
    select from pg_trigger t where t.tgrelid=w.relation::regclass and t.tgname=w.trigger_name
      and t.tgenabled='O' and t.tgfoid='public.day_close_wake_internal()'::regprocedure))
  and 'day_close'=any(public.work_workers_internal())
  and exists (select from assistant_runtime.data_calculations_internal_v1() where name='day_close_v1')
)::int) as day_close;
