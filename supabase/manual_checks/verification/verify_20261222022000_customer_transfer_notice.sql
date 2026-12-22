-- El campo de Mi cuenta exige al titular y omite la cuenta bancaria.
select 1 / ((
  exists (select from pg_proc where oid='public.customer_transfer_notice(public.online_orders)'::regprocedure
      and prosecdef and provolatile='s' and prorettype='jsonb'::regtype
      and strpos(prosrc,'c.auth_user_id = auth.uid()') > 0
      and strpos(prosrc,'online_transfer_public_internal(stored)') > 0
      and strpos(prosrc,'transferDetails') = 0)
  and has_function_privilege('authenticated','public.customer_transfer_notice(public.online_orders)','EXECUTE')
  and not has_function_privilege('anon','public.customer_transfer_notice(public.online_orders)','EXECUTE')
) is true)::integer as customer_transfer_notice_installed;
