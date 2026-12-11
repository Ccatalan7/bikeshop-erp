-- Read-back for 20261211234500_catalog_note_hidden_reason.sql.

select 1 / (case when count(*) = 1 then 1 else 0 end) as the_form_notes_why
  from pg_proc p
 where p.oid = 'public.catalog_note_hidden_reason_v1(uuid,uuid,text)'::regprocedure
   and p.prosecdef
   and has_function_privilege('authenticated', p.oid, 'execute')
   and not has_function_privilege('anon', p.oid, 'execute')
   and pg_get_functiondef(p.oid) like '%catalog_assert_reader_v1(p_tenant_id)%'
   and pg_get_functiondef(p.oid) not like '%is_published = %';
