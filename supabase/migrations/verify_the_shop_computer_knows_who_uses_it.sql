-- Falla antes de 20261231090000 y pasa después. Nada de esto contesta mientras `shift_session_mode` no diga 'on'.
select 1/(case when (select count(*) from pg_class c
                      where c.oid in (to_regclass('public.shop_computers'), to_regclass('public.person_phone_keys'), to_regclass('public.shop_sign_ins'),
                                      to_regclass('public.shop_computer_people'), to_regclass('public.shop_computer_events'))
                        and c.relrowsecurity) = 5 then 1 else 0 end) as tablas;
-- Las tablas no se leen ni se escriben directo: sólo por sus funciones.
select 1/(case when not exists (
                 select from (values ('public.shop_computers'), ('public.person_phone_keys'), ('public.shop_sign_ins'),
                                     ('public.shop_computer_people'), ('public.shop_computer_events')) t(name)
                   cross join (values ('anon'), ('authenticated'), ('service_role')) r(who)
                  where has_table_privilege(r.who, t.name, 'select') or has_table_privilege(r.who, t.name, 'insert')
                     or has_table_privilege(r.who, t.name, 'update') or has_table_privilege(r.who, t.name, 'delete')) then 1 else 0 end) as tablas_cerradas;
-- Cada función, sólo para quien la usa.
select 1/(case when (
  select bool_and(has_function_privilege('anon', f.signature, 'execute') = (f.who = 'computer')
              and has_function_privilege('authenticated', f.signature, 'execute') = (f.who in ('computer', 'person'))
              and has_function_privilege('service_role', f.signature, 'execute') = (f.who = 'service'))
    from (values
      ('public.shop_computer_v1(uuid,text)', 'computer'), ('public.shop_sign_in_ask_v1(uuid,text,uuid,text,text)', 'computer'),
      ('public.shop_sign_in_state_v1(uuid,text,uuid)', 'computer'), ('public.shop_clock_v1(uuid,text,uuid,text)', 'computer'),
      ('public.shop_computer_email_v1(uuid,text,uuid)', 'computer'), ('public.shop_computer_close_v1(uuid,text)', 'computer'), ('public.shop_computer_out_v1(uuid,text,uuid)', 'computer'),
      ('public.shop_computer_add_v1(uuid,text,text)', 'person'), ('public.shop_computer_entered_v1(uuid,text,text,uuid)', 'person'),
      ('public.shop_computer_confirmed_v1(uuid,text,uuid,text)', 'person'), ('public.shop_sign_in_v1(uuid)', 'person'),
      ('public.shop_sign_in_refuse_v1(uuid)', 'person'), ('public.shop_computers_v1()', 'person'),
      ('public.person_phone_key_remove_v1(uuid)', 'person'), ('public.shop_computer_remove_v1(uuid)', 'person'),
      ('public.shop_computer_name_v1(uuid,text)', 'person'),
      ('public.shop_sign_in_proof_v1(uuid,uuid)', 'service'), ('public.shop_sign_in_answer_v1(uuid,uuid,integer,uuid,bigint,jsonb,boolean)', 'service'),
      ('public.shop_sign_in_claim_v1(uuid,text,uuid,text)', 'service'), ('public.shop_sign_in_push_v1(uuid)', 'service'),
      ('public.shop_sign_in_rang_v1(uuid,integer)', 'service'),
      ('public.shop_computer_mine_internal(uuid,text)', 'nobody'), ('public.shop_computer_end_person_internal(uuid,text)', 'nobody'),
      ('public.shop_crew_json_internal(uuid,timestamptz)', 'nobody'), ('public.shop_computer_json_internal(uuid)', 'nobody'),
      ('public.shop_computer_keeps_internal(shop_computers,uuid)', 'nobody'), ('public.shop_open_around_internal(uuid,timestamptz)', 'nobody'),
      ('public.shop_account_works_internal(uuid,uuid)', 'nobody'), ('public.shift_session_on_internal(uuid)', 'nobody'),
      ('public.shop_account_entered_internal(uuid,uuid,uuid,timestamptz)', 'nobody'),
      ('public.shop_account_notice_internal(uuid,uuid,text,text,text)', 'nobody'), ('public.shop_sign_in_ring_internal(uuid,uuid)', 'nobody')
    ) f(signature, who)) then 1 else 0 end) as con_sus_permisos;
-- Quien marca su salida deja de estar a un toque, y el teléfono de esa persona se entera de que la esperan.
select 1/(case when exists (select from pg_trigger t where t.tgrelid = 'public.attendances'::regclass and t.tgname = 'shop_computer_someone_left' and t.tgenabled = 'O')
                and (select count(*) from pg_trigger t where t.tgrelid = to_regclass('public.shop_sign_ins') and t.tgname like 'table_changes_broadcast_%') = 2
               then 1 else 0 end) as disparadores;
select 1/(case when position('shop_account_entered_internal' in pg_get_functiondef('public.shop_person_at_internal(uuid,uuid,timestamptz,boolean)'::regprocedure)) > 0
                and position('shop_computer_events' in pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure)) > 0
               then 1 else 0 end) as quien_esta_y_respaldo;
-- Apagado: aplicarla no cambia nada en ningún taller.
select 1/(case when not exists (select from public.company_settings s where s.key = 'shift_session_mode' and lower(btrim(s.value)) = 'on') then 1 else 0 end) as apagado;
