-- Sólo lectura. Un 1 confirma la definición, permisos y los doce avisos.
with rpc as (
  select p.* from pg_proc p
   where p.oid = to_regprocedure('public.inventory_catalog_page_v1(jsonb)')
), notices as (
  select t.* from pg_trigger t
   where t.tgrelid in ('public.product_set_components'::regclass,'public.product_categories'::regclass,
                       'public.product_brands'::regclass,'public.service_product_profile_mappings'::regclass)
     and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure
     and t.tgenabled = 'O' and t.tgnargs=0 and not t.tgisinternal
     and ((t.tgname = 'table_changes_broadcast_insert' and t.tgtype = 4 and t.tgnewtable='changed_rows')
       or (t.tgname = 'table_changes_broadcast_update' and t.tgtype = 16 and t.tgnewtable='changed_rows')
       or (t.tgname = 'table_changes_broadcast_delete' and t.tgtype = 8 and t.tgoldtable='changed_rows'))
)
select 1 / ((select count(*)=12 from notices) and exists (
  select from rpc where md5(prosrc)='42ed8e2d267eac3a53c739a9312adba9' and not prosecdef and provolatile='s'
    and prorettype='jsonb'::regtype and not proretset
    and proconfig=array['search_path=pg_catalog, public']
    and has_function_privilege('authenticated',oid,'execute')
    and not has_function_privilege('anon',oid,'execute')
    and not has_function_privilege('service_role',oid,'execute')
))::integer as inventory_catalog_page;
