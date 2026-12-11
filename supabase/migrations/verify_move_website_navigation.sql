-- Read-back for 20261211080500_move_website_navigation.sql.

select 1 / (
  procedure_record.prosecdef
  and procedure_record.provolatile = 'v'
  and procedure_record.proconfig =
    array['search_path=pg_catalog, public, pg_temp']::text[]
  and has_function_privilege('authenticated', procedure_record.oid, 'EXECUTE')
  and not has_function_privilege('anon', procedure_record.oid, 'EXECUTE')
  and not has_function_privilege(
    'service_role', procedure_record.oid, 'EXECUTE'
  )
)::integer as menu_entries_move_in_one_write
from pg_proc as procedure_record
where procedure_record.oid =
  'public.move_website_navigation(uuid,uuid[],uuid,integer)'::regprocedure;
