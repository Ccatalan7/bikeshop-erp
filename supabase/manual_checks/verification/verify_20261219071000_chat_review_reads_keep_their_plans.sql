-- 20261219071000. Sólo lectura. Una firma ausente o un permiso distinto falla la verificación.
select 1 / (count(*)=2 and bool_and(
       l.lanname='plpgsql' and md5(p.prosrc)=e.installed
       and p.prosecdef=e.definer and p.provolatile::text=e.volatility
       and p.proparallel::text=e.parallelism and p.proconfig is not distinct from array[e.path]
       and not has_function_privilege('anon',p.oid,'execute')
       and not has_function_privilege('authenticated',p.oid,'execute')
       and not has_function_privilege('service_role',p.oid,'execute')
     ))::int as chat_review_reads_keep_their_plans
  from (values
    ('public.chat_review_action_json_internal(public.chat_review_actions)', '24c6ddcc8073daad0f5208bb33ca3d35', true, 's', 'u', 'search_path=public, pg_temp'),
    ('public.chat_review_quoted_message_internal(uuid,uuid[],text)', 'c28ce1ba4ac7ae1bf43d5bbea7068bb3', true, 's', 'u', 'search_path=pg_catalog, public')
  ) e(fn,installed,definer,volatility,parallelism,path)
  join pg_proc p on p.oid=e.fn::regprocedure
  join pg_language l on l.oid=p.prolang;
