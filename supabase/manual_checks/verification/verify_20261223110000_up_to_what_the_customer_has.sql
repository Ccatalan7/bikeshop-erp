-- Sólo lectura, después de 20261223110000. Un solo dueño del orden, y los dos que lo usan.
with order_owner(fn) as (values ('public.quote_work_order_internal(boolean,text,boolean,text)'::regprocedure))
select 1 / (case when
    not exists (select from order_owner cross join (values ('anon'), ('authenticated'), ('service_role')) who(role)
                 where has_function_privilege(who.role, order_owner.fn, 'execute'))
    and strpos(pg_get_functiondef('public.job_quote_kinds_internal(uuid,uuid,numeric)'::regprocedure), 'public.quote_work_order_internal(x.asked') > 0
    and strpos(pg_get_functiondef('public.job_quote_adjust_v1(uuid,uuid,jsonb)'::regprocedure), 'public.quote_work_order_internal(works.asked') > 0
    and strpos(pg_get_functiondef('public.job_quote_adjust_v1(uuid,uuid,jsonb)'::regprocedure), '''place'', needs.place') > 0
    -- Lo que pidió va antes que todo lo que no es vital, y un freno antes que una cadena.
    and public.quote_work_order_internal(true, 'later', false, 'cleaning') < public.quote_work_order_internal(false, 'soon', true, 'brakes')
    and public.quote_work_order_internal(false, 'vital', true, 'brakes') < public.quote_work_order_internal(false, 'vital', false, 'chain')
    and public.quote_work_order_internal(false, 'soon', false, 'chain') < public.quote_work_order_internal(false, 'later', true, 'brakes')
    and public.quote_work_order_internal(false, 'soon', false, 'chain') < public.quote_work_order_internal(false, 'soon', false, 'chainrings')
  then 1 else 0 end) as hasta_donde_alcanza;
