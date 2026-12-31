-- Cada línea falla con «division by zero» si no quedó puesto.
select 1/(case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('bank_notice_push_v1', 'bank_notice_key_v1', 'bank_notice_confirm_v1', 'bank_notice_read_v1', 'bank_notice_answer_v1',
  'bank_notice_phone_link_v1', 'bank_notice_phone_unlink_v1', 'bank_notice_heard_v1')) = 8 then 1 else 0 end) as estan_las_ocho_puertas;
select 1/(case when (select string_agg(p.proname || ' ' || who, ',' order by p.proname, who) from pg_proc p, unnest(array['anon', 'authenticated', 'service_role']) who
  where p.pronamespace = 'public'::regnamespace and (p.proname like 'bank\_notice%' or p.proname = 'can_note_sales_payment_internal') and has_function_privilege(who, p.oid, 'execute'))
  = 'bank_notice_answer_v1 authenticated,bank_notice_confirm_v1 anon,bank_notice_heard_v1 anon,bank_notice_key_v1 service_role,bank_notice_phone_link_v1 authenticated,bank_notice_phone_unlink_v1 anon,bank_notice_push_v1 service_role,bank_notice_read_v1 authenticated' then 1 else 0 end) as cada_una_para_quien_la_llama;
select 1/(case when not exists (select 1 from unnest(array['bank_notice_payments', 'bank_notice_people', 'bank_notice_keys', 'bank_notice_phones']) t, unnest(array['anon', 'authenticated', 'service_role']) who where has_table_privilege(who, 'public.' || t, 'select'))
  then 1 else 0 end) as nadie_lee_las_tablas;
select 1/(case when not exists (select 1 from pg_trigger where tgname = 'bank_notice_queue') and to_regprocedure('public.bank_notice_look_internal(uuid,jsonb,timestamptz)') is not null and to_regprocedure('public.bank_notice_look_internal(uuid,uuid,timestamptz)') is null
  then 1 else 0 end) as una_sola_manera_de_entrar;
select 1/(case when not exists (select 1 from public.workshop_backup_policy_issues_internal()) then 1 else 0 end) as con_su_decision_en_el_respaldo;
-- Aplicarla no enciende nada: sin que alguien ponga `ask`, no suena ningún aviso.
select 1/(case when not exists (select 1 from public.bank_notice_payments where state = 'asked') and not exists (select 1 from public.bank_notice_people) then 1 else 0 end) as no_sono_nada;
