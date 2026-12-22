-- Sólo lectura, después de 20261222190000.
select 1 / (case when
      exists (select from pg_proc p where p.oid = to_regprocedure('public.bike_camera_shop_v1()') and p.prosecdef
                and md5(p.prosrc) = '0293d29f28e15ae218046902287d0dc2')
  and has_function_privilege('authenticated', 'public.bike_camera_shop_v1()', 'execute')
  and not has_function_privilege('anon', 'public.bike_camera_shop_v1()', 'execute')
  and (select mine.model = leader.model from public.claude_model_routes mine join public.claude_model_routes leader on leader.route = mine.follows
        where mine.route = 'bike_camera_look')
  then 1 else 0 end) as mira_la_pieza;
