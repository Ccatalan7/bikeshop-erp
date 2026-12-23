-- Sólo lectura, después de 20261223160000. Con datos inventados: unas pastillas de $8.000 con $4.000 de
-- puesta valen $12.000 solas y $8.000 si en el mismo presupuesto se regula ese freno.
with items as (
  select '[{"slot":"pads:brakes:front","source":"sheet","key":"pads:brakes","part":"brakes","side":"front","service":false,"kinds":["recommended","complete"],"install":4000,"part_price":8000,"unit_price":8000},
           {"slot":"brake:brakes:front","source":"sheet","key":"brake:brakes","part":"brakes","side":"front","service":true,"kinds":["complete"],"unit_price":4000}]'::jsonb as list
), said as (
  select kind, public.quote_kind_applied_internal(list, kind, '{}', '{}', '{}') #>> '{0,unit_price}' as price,
         public.quote_kind_applied_internal(public.quote_kind_applied_internal(list, kind, '{}', '{}', '{}'), kind, '{}', '{}', '{}') #>> '{0,unit_price}' as again
    from items cross join unnest(array['recommended', 'complete']) kind
)
select 1 / (case when
    (select string_agg(kind || ' ' || price || ' ' || again, ', ' order by kind) from said) = 'complete 8000 8000, recommended 12000 12000'
    and (select public.quote_kind_applied_internal(list, 'complete', '{}', '{}', '{brake:brakes:front}') #>> '{0,unit_price}' from items) = '12000'
    and pg_get_functiondef('public.quote_plan_internal(uuid,jsonb,jsonb,jsonb,text,integer,boolean)'::regprocedure) ~ 'install_price_internal'
    and pg_get_functiondef('public.job_quote_works_internal(uuid,uuid,boolean)'::regprocedure) ~ 'brake_serviced_internal'
    and to_regprocedure('public.quote_kind_applied_internal(jsonb,text,text[],jsonb)') is null
    and has_function_privilege('authenticated', 'public.install_prices_v1()', 'execute')
    and not has_function_privilege('anon', 'public.set_install_price_v1(text,numeric)', 'execute')
  then 1 else 0 end) as puesto_en_su_precio;
