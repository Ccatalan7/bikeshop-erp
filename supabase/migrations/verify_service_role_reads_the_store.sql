-- Read-back for 20261211093600_service_role_reads_the_store.sql.

-- A key that may read the shell may also read everything the shell reads.
select 1 / (case when
    has_function_privilege('service_role',
      'public.get_public_storefront_shell_v1(uuid)', 'EXECUTE')
    and has_function_privilege('service_role',
      'public.get_public_store_data(uuid)', 'EXECUTE')
    and has_function_privilege('service_role',
      'public.get_public_online_shipping_tiers(uuid)', 'EXECUTE')
  then 1 else 0 end) as service_role_reads_the_shell;

-- And PUBLIC still may not.
select 1 / (case when not has_function_privilege('public',
    'public.get_public_store_data(uuid)', 'EXECUTE')
  then 1 else 0 end) as public_may_not_read_the_store_data;
