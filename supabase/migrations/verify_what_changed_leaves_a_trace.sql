-- Falla antes de 20261231170000 y pasa después.
select 1/(case when to_regclass('public.record_changes') is not null then 1 else 0 end) as esta_el_libro;
select 1/(case when (select count(*) from pg_trigger t where t.tgname = 'zz_record_change' and not t.tgisinternal and t.tgenabled = 'O') = 4
                and exists (select 1 from pg_trigger t where t.tgname = 'zz_sign_change' and t.tgrelid = 'public.record_changes'::regclass)
               then 1 else 0 end) as anotan_y_firman;
select 1/(case when not has_table_privilege('authenticated', 'public.record_changes', 'select')
                and not has_table_privilege('anon', 'public.record_changes', 'select')
                and not has_table_privilege('authenticated', 'public.record_changes', 'insert')
                and (select c.relrowsecurity from pg_class c where c.oid = 'public.record_changes'::regclass) then 1 else 0 end) as nadie_lo_lee_directo;
select 1/(case when exists (select 1 from public.workshop_backup_policy_internal() p where p.table_name = 'record_changes' and p.disposition = 'exclude')
                and not exists (select 1 from public.workshop_backup_policy_issues_internal()) then 1 else 0 end) as con_su_clase_de_respaldo;
