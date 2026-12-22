-- Sólo lectura, después de 20261222200000.
with esperadas (firma, huella, quien) as (values
  ('public.phone_link_person_internal(uuid,uuid)', '54bcc3238169321ad2daf4b587d722aa', null),
  ('public.phone_link_json_internal(public.phone_links)', '4b97aa968ab086fc35b635d29f42dbfa', null),
  ('public.phone_links_v1(uuid)', '10581f9d1e35bf3db1ffe9a9dd977d97', 'authenticated'),
  ('public.phone_link_offer_v1(uuid,text)', '83ad2f3fe44ab46d315a0aa43253f8ba', 'authenticated'),
  ('public.phone_link_v1(uuid)', '991325905f226ba909a11fb683677e22', 'authenticated'),
  ('public.phone_link_accept_v1(uuid,uuid,text,boolean)', 'a07d82a53e8cd6c454978806dbab07ac', 'authenticated'),
  ('public.phone_link_change_v1(uuid,boolean,boolean)', 'd2639b6bf7a39ed58bce6ee799a680d1', 'authenticated'),
  ('public.phone_handoff_start_v2(uuid,uuid,uuid,uuid,boolean,uuid,uuid)', 'be83d54f766010a35266ff3cf3b9a4d2', 'authenticated')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol
       where has_function_privilege(rol, p.oid, 'execute') is distinct from (rol = coalesce(e.quien, ''))))
    and exists (select from pg_class t where t.oid = 'public.phone_links'::regclass and t.relrowsecurity)
    and not has_table_privilege('authenticated', 'public.phone_links', 'select')
    and has_table_privilege('service_role', 'public.phone_links', 'select')
    and (select count(*) from information_schema.columns c
          where c.table_schema = 'public'
            and (c.table_name, c.column_name) in (('user_fcm_tokens', 'device_key'), ('phone_handoffs', 'link_id'))) = 2
    and (select count(*) from pg_trigger t where t.tgrelid = 'public.phone_links'::regclass and not t.tgisinternal) = 2
    and not exists (select from public.workshop_backup_policy_issues_internal())
  then 1 else 0 end) as se_vinculan
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);
